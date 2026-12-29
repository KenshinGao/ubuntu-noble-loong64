#!/usr/bin/env python3
"""Compute and record the M2 apt/gpgv dpkg install closure plan.

Reads the already-built .deb outputs under data/processed/w2-build and
w3-build, reuses the M1 base manifest as layers 1..5, adds the apt/gpgv
runtime closure as layers 6..11, and writes:

  reports/work/m2-apt-install-manifest.csv
  reports/work/m2-apt-install-layers.tsv
  reports/work/m2-apt-closure-audit.log

With --extended, it includes the T41 chrony/helper runtime package set plus
the T47 libpam-runtime/login/bsdutils helpers and util-linux (getopt for
ucf), and writes separate files:

  reports/work/m2-apt-chrony-install-manifest.csv
  reports/work/m2-apt-chrony-install-layers.tsv
  reports/work/m2-apt-chrony-closure-audit.log

--out-prefix PATH writes <PATH>-install-manifest.csv, <PATH>-install-layers.tsv
and <PATH>-closure-audit.log without touching the default outputs.

The script is read-only with respect to all artifact/build roots.  It does not
use host dpkg state and does not modify the shared target-sysroot.
"""
import csv
import datetime
import os
import re
import subprocess
import sys
from collections import Counter, defaultdict

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BASE_MANIFEST = os.path.join(REPO, "manifests", "w3-dpkg-install-manifest.csv")
DEB_ROOTS = [
    os.path.join(REPO, "data/processed/w2-build"),
    os.path.join(REPO, "data/processed/w3-build"),
    os.path.join(REPO, "data/processed/libseccomp-build"),
]
NEW_ROOTS = [
    "apt",
    "libapt-pkg6.0t64",
    "apt-utils",
    "libapt-pkg-dev",
    "gpgv",
    "ubuntu-keyring",
    "gcc-14-base",
    "libgcc-s1",
    "libstdc++6",
]
EXTRA_ROOTS = [
    "adduser",
    "chrony",
    "debconf",
    "init-system-helpers",
    "iproute2",
    "libaudit-common",
    "libaudit1",
    "libbsd0",
    "libcap-ng0",
    "libedit2",
    "libevent-2.1-7t64",
    "libgnutls-dane0t64",
    "libmnl0",
    "libpam-modules",
    "libpam-modules-bin",
    "libpam0g",
    "libseccomp2",
    "libssl3t64",
    "libunbound8",
    "passwd",
    "perl-base",
    "sensible-utils",
    "sysvinit-utils",
    "tzdata",
    "tzdata-legacy",
    "ucf",
    "libpam-runtime",
    "login",
    "bsdutils",
    "util-linux",
]
OUT_MANIFEST = os.path.join(REPO, "reports/work/m2-apt-install-manifest.csv")
OUT_LAYERS = os.path.join(REPO, "reports/work/m2-apt-install-layers.tsv")
OUT_AUDIT = os.path.join(REPO, "reports/work/m2-apt-closure-audit.log")
OUT_MANIFEST_EXT = os.path.join(REPO, "reports/work/m2-apt-chrony-install-manifest.csv")
OUT_LAYERS_EXT = os.path.join(REPO, "reports/work/m2-apt-chrony-install-layers.tsv")
OUT_AUDIT_EXT = os.path.join(REPO, "reports/work/m2-apt-chrony-closure-audit.log")


def run(*args):
    return subprocess.run(args, capture_output=True, text=True)


def deb_field(path, name):
    return run("dpkg-deb", "-f", path, name).stdout.strip()


def scan_debs():
    found = defaultdict(list)
    for root in DEB_ROOTS:
        if not os.path.isdir(root):
            continue
        for dirpath, _, names in os.walk(root):
            if "/src/" in dirpath or dirpath.endswith("/src"):
                continue
            for name in names:
                if not name.endswith(".deb") or name.endswith(".ddeb"):
                    continue
                path = os.path.join(dirpath, name)
                pkg = deb_field(path, "Package")
                if not pkg:
                    continue
                found[pkg].append(
                    (deb_field(path, "Version"), deb_field(path, "Architecture"), path)
                )
    return found


def version_lt(a, b):
    return run("dpkg", "--compare-versions", a, "lt", b).returncode == 0


def compare(a, op, b):
    if not op:
        return True
    return run("dpkg", "--compare-versions", a, op, b).returncode == 0


def best_candidate(debs, pkg):
    cands = debs.get(pkg, [])
    if not cands:
        return None
    best = cands[0]
    for cand in cands[1:]:
        if version_lt(best[0], cand[0]):
            best = cand
    return best


def parse_deps(expr):
    """Return a list of dependency alternatives; each option is (name, op, ver)."""
    out = []
    if not expr or expr.strip() == "-":
        return out
    for alt in expr.split(","):
        alt = alt.strip()
        if not alt:
            continue
        opts = []
        for opt in alt.split("|"):
            opt = opt.strip()
            m = re.match(
                r"^([^\s:(]+)(?::[^\s(]+)?\s*(?:\((<<|<=|=|>=|>>)\s*([^)]+)\))?$",
                opt,
            )
            if not m:
                raise SystemExit("cannot parse dependency entry: %r" % opt)
            opts.append((m.group(1), m.group(2) or "", m.group(3) or ""))
        out.append(opts)
    return out


def main():
    args = sys.argv[1:]
    extended = "--extended" in args
    out_prefix = None
    if "--out-prefix" in args:
        idx = args.index("--out-prefix")
        if idx + 1 >= len(args):
            raise SystemExit("--out-prefix requires a path prefix")
        out_prefix = args[idx + 1]
    if not out_prefix:
        out_prefix = "reports/work/m2-apt-chrony" if extended else "reports/work/m2-apt"
    if not os.path.isabs(out_prefix):
        out_prefix = os.path.join(REPO, out_prefix)
    out_prefix = out_prefix.rstrip("/")
    out_manifest = out_prefix + "-install-manifest.csv"
    out_layers = out_prefix + "-install-layers.tsv"
    out_audit = out_prefix + "-closure-audit.log"
    roots = NEW_ROOTS + (EXTRA_ROOTS if extended else [])
    closure_label = "M2 apt/gpgv+chrony/helper closure" if extended else "M2 apt/gpgv closure"
    closure_origin = "m2-apt-chrony-closure" if extended else "m2-apt-closure"
    # Runtime ordering that is not expressed in control metadata:
    #   - the Perl scripts in debconf/adduser/ucf/init-system-helpers need
    #     /usr/bin/perl from perl-base before they are configured;
    #   - apt's postinst calls deb-systemd-helper (init-system-helpers), which
    #     is not a declared dependency of apt;
    #   - T47/T48 PAM/login/logger helpers must be usable before adduser/chfn:
    #     libpam-runtime -> login -> bsdutils -> adduser (chrony follows
    #     adduser through its declared Depends).
    synthetic = {}
    if extended:
        synthetic = {
            "debconf": ["perl-base"],
            "adduser": ["perl-base", "bsdutils"],
            "ucf": ["perl-base", "util-linux"],
            "init-system-helpers": ["perl-base"],
            "apt": ["init-system-helpers"],
            "bsdutils": ["login"],
        }

    debs = scan_debs()

    # Base M1 package set and its already-tested layers.
    with open(BASE_MANIFEST, newline="", encoding="utf-8") as fh:
        base_rows = list(csv.DictReader(fh))
    base_by_pkg = {r["package"]: r for r in base_rows}
    if len(base_by_pkg) != len(base_rows):
        raise SystemExit("duplicate package in M1 base manifest")

    selected = {}
    for r in base_rows:
        selected[r["package"]] = (r["version"], r["architecture"], r["deb_path"])
    base_packages = set(selected)

    for pkg in roots:
        cand = best_candidate(debs, pkg)
        if not cand:
            raise SystemExit("missing build target: %s" % pkg)
        selected[pkg] = cand

    # Virtual providers across every available candidate (read-only).
    provides = defaultdict(list)
    for pkg, cands in debs.items():
        for ver, arch, path in cands:
            for alt in deb_field(path, "Provides").split(","):
                alt = alt.strip()
                if not alt:
                    continue
                m = re.match(r"^([^\s(]+)(?:\s*\(\s*=\s*([^)]+)\))?", alt)
                if m:
                    provides[m.group(1)].append((pkg, m.group(2) or None))

    def provider_candidates(name):
        result = []
        if name in selected:
            result.append((name, selected[name][0], selected[name][2]))
        elif name in debs:
            cand = best_candidate(debs, name)
            result.append((name, cand[0], cand[2]))
        for pkg, pver in provides.get(name, []):
            if pkg in selected:
                result.append((pkg, pver or selected[pkg][0], selected[pkg][2]))
            elif pkg in debs:
                cand = best_candidate(debs, pkg)
                result.append((pkg, pver or cand[0], cand[2]))
        # de-duplicate by package name, keeping first
        seen = set()
        out = []
        for item in result:
            if item[0] in seen:
                continue
            seen.add(item[0])
            out.append(item)
        return out

    # Fixpoint closure: add a satisfying provider for every dependency option.
    missing = []
    version_problems = []
    changed = True
    while changed:
        changed = False
        for pkg, (ver, arch, path) in list(selected.items()):
            for field in ("Pre-Depends", "Depends"):
                for alt in parse_deps(deb_field(path, field)):
                    satisfied = False
                    avail = []
                    for name, op, bver in alt:
                        for provider, pver, ppath in provider_candidates(name):
                            ok = compare(pver, op, bver)
                            avail.append((name, provider, pver, op, bver, ok))
                            if ok:
                                satisfied = True
                                if provider not in selected:
                                    selected[provider] = (
                                        pver,
                                        deb_field(ppath, "Architecture"),
                                        ppath,
                                    )
                                    changed = True
                                break
                        if satisfied:
                            break
                    if not satisfied:
                        if avail and any(not item[5] for item in avail):
                            version_problems.append(
                                (pkg, field, " | ".join(f"{n} {o} {v}" for n, o, v in alt), avail)
                            )
                        else:
                            missing.append(
                                (pkg, field, " | ".join(f"{n} {o} {v}" for n, o, v in alt), avail)
                            )

    # Dependencies resolved to selected providers; used for layering and
    # reverse-dependency rationale.
    def resolved_dep_groups(pkg):
        ver, arch, path = selected[pkg]
        for field in ("Pre-Depends", "Depends"):
            for alt in parse_deps(deb_field(path, field)):
                yield field, alt

    def selected_providers(name, op, bver):
        out = []
        for pname, pver, ppath in provider_candidates(name):
            if pname not in selected:
                continue
            if compare(selected[pname][0] if pname != name else pver, op, bver):
                out.append(pname)
            elif pname != name and compare(pver, op, bver):
                out.append(pname)
        # de-duplicate
        return sorted(set(out))

    # Layer assignment for new packages: conservative strict ordering.  All
    # selected providers of a dependency must be in an earlier layer, with
    # base packages already occupying layers 1..5.
    layers = {r["package"]: int(r["layer"]) for r in base_rows}
    new_packages = sorted(set(selected) - base_packages)
    unresolved = set(new_packages)
    while unresolved:
        progressed = False
        for pkg in sorted(unresolved):
            req_layers = []
            ok = True
            for field, alt in resolved_dep_groups(pkg):
                best = None
                for name, op, bver in alt:
                    for provider in selected_providers(name, op, bver):
                        if provider == pkg or provider not in layers:
                            continue
                        provider_layer = layers[provider]
                        if best is None or provider_layer < best:
                            best = provider_layer
                if best is None:
                    ok = False
                    break
                req_layers.append(best)
            if ok:
                for prereq in synthetic.get(pkg, []):
                    if prereq not in selected or prereq not in layers:
                        ok = False
                        break
                    req_layers.append(layers[prereq])
            if ok:
                layers[pkg] = max([6] + [x + 1 for x in req_layers])
                unresolved.remove(pkg)
                progressed = True
        if not progressed:
            raise SystemExit("cannot layer packages (cycle or unresolved): %s" % sorted(unresolved))

    # Conflicts/Breaks against the selected package set.
    conflict_hits = []
    for pkg, (ver, arch, path) in selected.items():
        for field in ("Conflicts", "Breaks"):
            expr = deb_field(path, field)
            if not expr:
                continue
            for item in expr.split(","):
                item = item.strip()
                if not item:
                    continue
                for alt in item.split("|"):
                    alt = alt.strip()
                    m = re.match(
                        r"^([^\s(:]+)(?::[^\s(]+)?\s*(?:\((<<|<=|=|>=|>>)\s*([^)]+)\))?$",
                        alt,
                    )
                    if not m:
                        continue
                    name, op, bver = m.group(1), m.group(2) or "", m.group(3) or ""
                    if name in selected and compare(selected[name][0], op, bver):
                        conflict_hits.append((pkg, field, alt, name, selected[name][0]))
                    for provider, pver in provides.get(name, []):
                        if provider != pkg and provider in selected:
                            pv = pver or selected[provider][0]
                            if compare(pv, op, bver):
                                conflict_hits.append((pkg, field, alt, provider, pv))

    # Reverse dependency rationale.
    reverse = defaultdict(set)
    root_set = set(roots)
    for pkg in selected:
        for field, alt in resolved_dep_groups(pkg):
            for name, op, bver in alt:
                for provider in selected_providers(name, op, bver):
                    if provider != pkg:
                        reverse[provider].add(pkg)

    def rationale(pkg):
        if pkg in base_by_pkg:
            return base_by_pkg[pkg]["dependency_rationale"]
        deps = sorted(reverse.get(pkg, ()))
        text = closure_label
        if pkg in root_set:
            text += "; explicit test target"
        if deps:
            text += "; required by " + ", ".join(deps[:8])
            if len(deps) > 8:
                text += ", ..."
        return text

    # Write combined manifest.
    fieldnames = [
        "layer",
        "package",
        "version",
        "architecture",
        "deb_path",
        "pre_depends",
        "depends",
        "dependency_rationale",
        "origin",
    ]
    rows = []
    for pkg, (ver, arch, path) in selected.items():
        rel = os.path.relpath(path, REPO)
        if os.path.isabs(path):
            rel = os.path.relpath(path, REPO)
        is_base = pkg in base_packages
        rows.append(
            {
                "layer": layers[pkg],
                "package": pkg,
                "version": ver,
                "architecture": arch,
                "deb_path": rel,
                "pre_depends": deb_field(path, "Pre-Depends") or "-",
                "depends": deb_field(path, "Depends") or "-",
                "dependency_rationale": rationale(pkg),
                "origin": "m1-base" if is_base else closure_origin,
            }
        )
    rows.sort(key=lambda r: (int(r["layer"]), r["package"]))
    os.makedirs(os.path.dirname(out_manifest), exist_ok=True)
    with open(out_manifest, "w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)

    with open(out_layers, "w", encoding="utf-8") as fh:
        for row in rows:
            fh.write("%s\t%s\t%s\n" % (row["layer"], row["package"], row["deb_path"]))

    layer_counts = Counter(int(r["layer"]) for r in rows)
    arch_counts = Counter(r["architecture"] for r in rows)
    layer_members = defaultdict(list)
    for row in rows:
        layer_members[int(row["layer"])].append(row["package"])

    with open(out_audit, "w", encoding="utf-8") as fh:
        w = fh.write
        w("# M2 apt/gpgv dpkg install closure audit\n")
        w("date: %s\n" % datetime.datetime.now().astimezone().isoformat())
        w("mode: %s\n" % ("extended-chrony-helpers" if extended else "apt-gpgv-only"))
        w("base_manifest: %s\n" % os.path.relpath(BASE_MANIFEST, REPO))
        w("deb_roots: %s\n" % ", ".join(os.path.relpath(x, REPO) for x in DEB_ROOTS))
        w("metadata_source: dpkg-deb -f on selected .deb; dpkg --compare-versions for constraints\n")
        w("targets: %s\n" % ", ".join(roots))
        w("\n")
        w("packages_total: %d\n" % len(selected))
        w("base_packages: %d\n" % len(base_packages))
        w("new_packages: %d\n" % len(new_packages))
        w("layers: %s\n" % ", ".join("L%d=%d" % (k, layer_counts[k]) for k in sorted(layer_counts)))
        w("architectures: %s\n" % ", ".join("%s=%d" % (k, arch_counts[k]) for k in sorted(arch_counts)))
        w("\n## layer contents\n")
        for layer in sorted(layer_counts):
            w("L%d (%d): %s\n" % (layer, layer_counts[layer], " ".join(layer_members[layer])))
        w("\n## dependency closure\n")
        w("missing_dependency_alternatives: %d\n" % len(missing))
        for item in missing:
            w("  MISSING %s\n" % (item,))
        w("version_constraint_failures: %d\n" % len(version_problems))
        for item in version_problems:
            w("  VERSION %s\n" % (item,))
        w("conflicts_or_breaks_hits: %d\n" % len(conflict_hits))
        for item in conflict_hits:
            w("  CONFLICT %s\n" % (item,))
        w("\n## notes\n")
        w("- Base layers 1..5 are the M1 W3 dpkg-test base set and were already installed/validated in M1.\n")
        w("- New packages use layers >=6 with strict earlier-layer provider ordering (Pre-Depends and Depends).\n")
        if extended:
            w("- Extended mode includes the T41 chrony/helper runtime package set plus T47 libpam-runtime/login/bsdutils and util-linux (30 extra roots beyond the apt/gpgv closure).\n")
            w("- Synthetic runtime-order constraints (not declared in control): perl-base before debconf/adduser/ucf/init-system-helpers; init-system-helpers before apt; bsdutils after login; adduser after bsdutils; util-linux before ucf (ucf invokes getopt at runtime).\n")
            w("- apt's base-passwd|adduser alternative is satisfied by base-passwd; adduser is installed as a chrony helper path, not for apt.\n")
            w("- chrony postinst uses adduser/ucf/invoke-rc.d/update-rc.d/deb-systemd-helper; /sbin/init is absent and there is no systemd, so invoke-rc.d defaults to block (returns 0).\n")
        else:
            w("- apt's base-passwd|adduser alternative is satisfied by base-passwd; adduser is not required.\n")
            w("- chrony/helper packages are intentionally outside this apt/gpgv closure; see the report for the perl-base blocker.\n")
        w("- apt's Recommends: ca-certificates is not installed (not a hard dependency).\n")
        w("result: %s\n" % ("PASS" if not (missing or version_problems or conflict_hits) else "FAIL"))

    print("wrote", os.path.relpath(out_manifest, REPO))
    print("wrote", os.path.relpath(out_layers, REPO))
    print("wrote", os.path.relpath(out_audit, REPO))
    print("packages", len(selected), "base", len(base_packages), "new", len(new_packages))
    print("layers", dict(sorted(layer_counts.items())))
    print("missing", len(missing), "version_failures", len(version_problems), "conflicts", len(conflict_hits))
    print("result", "PASS" if not (missing or version_problems or conflict_hits) else "FAIL")
    return 0 if not (missing or version_problems or conflict_hits) else 1


if __name__ == "__main__":
    sys.exit(main())
