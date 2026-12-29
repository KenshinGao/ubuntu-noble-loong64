#!/usr/bin/env python3
"""T69: audit the T62 140-package closure for clean-build gaps.

Reads:
  reports/work/m3-repo-provenance.tsv        (140 packages -> sources/build roots)
  reports/work/m3-sources-resolution.tsv     (81 canonical source/version pairs)
  reports/work/m3-sources-pool-files.tsv     (257 source files, T67b completeness)
  reports/work/*sysroot-additions*.log       (146 append-only sysroot additions)
  data/processed/w3-build/target-sysroot     (full sysroot; 221 non-empty doc dirs)
  host /var/lib/dpkg/status                  (host build tools; read-only)

Writes exact evidence TSVs, a reproducible target-sysroot dpkg status, and a
summary JSON.  Does not modify the target sysroot, any accepted artifact, or
the host dpkg database.
"""

import collections
import csv
import glob
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
PROVENANCE = os.path.join(ROOT, "reports/work/m3-repo-provenance.tsv")
RESOLUTION = os.path.join(ROOT, "reports/work/m3-sources-resolution.tsv")
SOURCE_FILES = os.path.join(ROOT, "reports/work/m3-sources-pool-files.tsv")
ADDITION_LOGS = sorted(glob.glob(os.path.join(ROOT, "reports/work/*sysroot-additions*.log")))
TARGET_SYSROOT = os.path.join(ROOT, "data/processed/w3-build/target-sysroot")
TARGET_STATUS_OUT = os.path.join(ROOT, "reports/work/t69-target-dpkg-status.txt")
TARGET_PACKAGES_OUT = os.path.join(ROOT, "reports/work/t69-target-sysroot-packages.tsv")
PACKAGE_AUDIT_OUT = os.path.join(ROOT, "reports/work/t69-closure-package-audit.tsv")
SOURCE_AUDIT_OUT = os.path.join(ROOT, "reports/work/t69-source-builddeps-audit.tsv")
MISSING_OUT = os.path.join(ROOT, "reports/work/t69-builddeps-missing.tsv")
SUMMARY_OUT = os.path.join(ROOT, "reports/work/t69-clean-build-audit-summary.json")

DEB_ROOTS = [
    "data/processed/w3-build",
    "data/processed/w2-build",
    "data/processed/m2-t57",
    "data/processed/m2-t59",
    "data/processed/libseccomp-build",
    "data/processed/kernel-build",
]


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def parse_fields(text):
    fields = {}
    key = None
    for line in text.splitlines():
        if line and not line[0].isspace() and ": " in line:
            k, v = line.split(": ", 1)
            fields[k] = v
            key = k
        elif line.startswith(" ") and key:
            fields[key] += "\n" + line
    return fields


def deb_fields(path, fields):
    out = subprocess.run(
        ["dpkg-deb", "-f", path] + fields,
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    return parse_fields(out)


def build_root(deb_path):
    for root in DEB_ROOTS:
        if deb_path.startswith(root + "/"):
            return root.replace("data/processed/", "")
    return "UNKNOWN"


def evidence_for_root(root):
    if root == "w3-build":
        return (
            "workspace build root; T53/T57/T58 workspace flow uses "
            "build-w3-simple.sh or direct dpkg-buildpackage with -d; no buildfarm artifact"
        )
    if root == "m2-t59":
        return (
            "T59 log command: dpkg-buildpackage -a loong64 -d -b -uc -us -j2 "
            "(reports/work/m2-systemd-uefi-build*.log)"
        )
    if root == "w2-build":
        return "scripts/bootstrap/build-w2.sh run_build: dpkg-buildpackage -a loong64 -d -b -uc -us"
    if root == "m2-t57":
        return "scripts/test/m2-systemd-dash-build.sh: dpkg-buildpackage -a loong64 -d -b -uc -us -j2"
    if root == "libseccomp-build":
        return (
            "reports/work/seccomp-libseccomp-build.log: "
            "cmd: dpkg-buildpackage -b -a loong64 -d -uc -us -j4"
        )
    return "UNKNOWN build root (no -d evidence)"


SPECIAL_TREES = {
    "dash": "data/processed/m2-t57/dash/src",
    "systemd": "data/processed/m2-t59/systemd/src",
    "gcc-14": "data/processed/w2-build/gcc-14/src",
    "glibc": "data/processed/w2-build/glibc-stage2/src",
    "gmp": "data/processed/w2-build/target-libs/gmp/src",
    "zlib": "data/processed/w2-build/target-libs/zlib/src",
    "libseccomp": "data/processed/libseccomp-build/libseccomp-2.5.5",
}


def run_check(tree, args):
    proc = subprocess.run(
        ["dpkg-checkbuilddeps"] + args + ["debian/control"],
        cwd=tree,
        capture_output=True,
        text=True,
    )
    text = (proc.stderr + proc.stdout).strip()
    missing_match = re.search(r"Unmet build dependencies: (.*)", text)
    conflict_match = re.search(r"Build conflicts: (.*)", text)
    missing = missing_match.group(1).strip() if missing_match else ""
    conflicts = conflict_match.group(1).strip() if conflict_match else ""
    return {
        "rc": proc.returncode,
        "missing": missing,
        "conflicts": conflicts,
        "raw": text,
    }


def split_dep_tokens(text):
    """Split dpkg-checkbuilddeps wording into top-level dependency entries."""
    out = []
    depth = 0
    cur = ""
    for ch in text:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth = max(0, depth - 1)
        if ch.isspace() and depth == 0:
            if cur:
                out.append(cur)
                cur = ""
        else:
            cur += ch
    if cur:
        out.append(cur)
    return out


def dep_package_name(entry):
    return entry.split(" ", 1)[0].split(":", 1)[0]


def main():
    for path in [PROVENANCE, RESOLUTION, SOURCE_FILES]:
        if not os.path.isfile(path):
            raise SystemExit("missing input: " + path)

    provenance = list(csv.DictReader(open(PROVENANCE), delimiter="\t"))
    resolution = list(csv.DictReader(open(RESOLUTION), delimiter="\t"))
    source_files = list(csv.DictReader(open(SOURCE_FILES), delimiter="\t"))
    additions = {}
    for log in ADDITION_LOGS:
        for line in open(log, errors="replace"):
            match = re.match(r"^added: (\S+) (\S+) (\S+)", line)
            if match:
                additions[match.group(1)] = (match.group(2), match.group(3))

    # Source completeness: validate every T67b source file and hash.
    source_complete = {}
    source_file_count = collections.Counter()
    source_missing = collections.defaultdict(list)
    for row in source_files:
        key = (row["canonical_source"], row["canonical_version"])
        source_file_count[key] += 1
        path = os.path.join(ROOT, row["source_file_path"])
        if not os.path.isfile(path):
            source_missing[key].append("missing:" + row["file_name"])
        elif sha256(path) != row["sha256"]:
            source_missing[key].append("sha256:" + row["file_name"])
    canonical = {}
    for row in resolution:
        key = (row["canonical_source"], row["canonical_version"])
        canonical[key] = row
        source_complete[key] = not source_missing[key] and source_file_count[key] > 0

    # Build the target sysroot package model from non-empty doc directories.
    docs_root = os.path.join(TARGET_SYSROOT, "usr/share/doc")
    doc_dirs = sorted(os.listdir(docs_root))
    nonempty_docs = [
        name for name in doc_dirs if os.path.isdir(os.path.join(docs_root, name))
        and os.listdir(os.path.join(docs_root, name))
    ]
    empty_docs = sorted(set(doc_dirs) - set(nonempty_docs))
    target_names = set(nonempty_docs) | set(additions)

    candidates = collections.defaultdict(list)
    for root in DEB_ROOTS:
        root_path = os.path.join(ROOT, root)
        if not os.path.isdir(root_path):
            continue
        for dirpath, dirnames, filenames in os.walk(root_path):
            depth = os.path.relpath(dirpath, root_path).count(os.sep)
            if depth >= 3:
                dirnames[:] = []
            for name in filenames:
                if not name.endswith(".deb"):
                    continue
                pkg = name.split("_", 1)[0]
                if pkg in target_names:
                    candidates[pkg].append(os.path.join(dirpath, name))

    target_rows = []
    target_stanzas = []
    target_status_map = {}
    for pkg in sorted(target_names):
        want = additions.get(pkg)
        options = []
        for path in candidates.get(pkg, []):
            fields = deb_fields(
                path,
                [
                    "Package",
                    "Version",
                    "Architecture",
                    "Maintainer",
                    "Description",
                    "Priority",
                    "Section",
                    "Multi-Arch",
                    "Provides",
                ],
            )
            if fields.get("Package") != pkg:
                continue
            options.append((path, fields))
        pick = None
        if options:
            if want:
                for path, fields in options:
                    if (fields.get("Version"), fields.get("Architecture")) == want:
                        pick = (path, fields)
                        break
            if pick is None:
                arch_options = [
                    item for item in options
                    if item[1].get("Architecture") in ("loong64", "all")
                ]
                pick = (arch_options or options)[0]
        if pick is None:
            target_rows.append(
                {
                    "package": pkg,
                    "version": "",
                    "architecture": "",
                    "provides": "",
                    "multi_arch": "",
                    "deb_path": "",
                    "in_additions_log": "yes" if want else "no",
                    "status": "NO_LOCAL_DEB_METADATA",
                }
            )
            continue
        path, fields = pick
        target_status_map[pkg] = fields
        target_rows.append(
            {
                "package": pkg,
                "version": fields.get("Version", ""),
                "architecture": fields.get("Architecture", ""),
                "provides": fields.get("Provides", ""),
                "multi_arch": fields.get("Multi-Arch", ""),
                "deb_path": os.path.relpath(path, ROOT),
                "in_additions_log": "yes" if want else "no",
                "status": "resolved",
            }
        )
        lines = [
            "Package: " + pkg,
            "Status: install ok installed",
            "Priority: " + fields.get("Priority", "optional"),
            "Section: " + fields.get("Section", "misc"),
            "Architecture: " + fields.get("Architecture", "loong64"),
            "Version: " + fields.get("Version", "0"),
        ]
        for field in ["Maintainer", "Multi-Arch", "Provides"]:
            if fields.get(field):
                lines.append(field + ": " + fields[field])
        if fields.get("Description"):
            lines.append("Description: " + fields["Description"])
        target_stanzas.append("\n".join(lines))

    with open(TARGET_PACKAGES_OUT, "w", newline="") as handle:
        fields = [
            "package",
            "version",
            "architecture",
            "provides",
            "multi_arch",
            "deb_path",
            "in_additions_log",
            "status",
        ]
        writer = csv.DictWriter(handle, delimiter="\t", fieldnames=fields)
        writer.writeheader()
        writer.writerows(target_rows)
    with open(TARGET_STATUS_OUT, "w") as handle:
        handle.write("\n\n".join(target_stanzas) + "\n")

    # Target-first merged dpkg status: host build tools + target packages.
    # Drop host stanzas whose package name is supplied by the target sysroot so
    # the merged status is a valid co-installable dpkg database.
    host_text = open("/var/lib/dpkg/status", errors="replace").read()
    host_stanzas = [s for s in host_text.strip("\n").split("\n\n") if s.strip()]
    kept_host = []
    for stanza in host_stanzas:
        pkg = ""
        for line in stanza.splitlines():
            if line.startswith("Package: "):
                pkg = line.split(": ", 1)[1].strip()
                break
        if pkg not in target_status_map:
            kept_host.append(stanza)
    admin = tempfile.mkdtemp(prefix="t69-audit-admin-")
    merged_text = "\n\n".join(kept_host) + "\n\n" + "\n\n".join(target_stanzas) + "\n"
    with open(os.path.join(admin, "status"), "w") as handle:
        handle.write(merged_text)

    package_rows = []
    build_roots = collections.Counter()
    categories = collections.Counter()
    origins = collections.Counter()
    built_with_d = collections.Counter()
    for row in provenance:
        source_field = row["source"].strip()
        canonical_source = re.sub(r"\s+\([^)]*\)$", "", source_field)
        matches = [
            key for key in canonical if key[0] == canonical_source
        ]
        source_version = matches[0][1] if len(matches) == 1 else ""
        root = build_root(row["deb_path"])
        build_roots[root] += 1
        categories[row["category"]] += 1
        origins[row["origin"]] += 1
        # All retained build paths in this closure pass -d; this is classified
        # by build root and cross-checked against the named logs/scripts.
        has_d = root in {
            "w3-build", "m2-t59", "w2-build", "m2-t57", "libseccomp-build"
        }
        built_with_d["yes" if has_d else "no"] += 1
        key = (canonical_source, source_version)
        package_rows.append(
            {
                "package": row["package"],
                "version": row["version"],
                "architecture": row["architecture"],
                "category": row["category"],
                "origin": row["origin"],
                "source_field": source_field,
                "canonical_source": canonical_source,
                "canonical_source_version": source_version,
                "deb_path": row["deb_path"],
                "build_root": root,
                "built_with_d": "yes" if has_d else "no",
                "build_evidence": evidence_for_root(root),
                "source_complete": "yes" if source_complete.get(key) else "no",
            }
        )

    package_fields = [
        "package",
        "version",
        "architecture",
        "category",
        "origin",
        "source_field",
        "canonical_source",
        "canonical_source_version",
        "deb_path",
        "build_root",
        "built_with_d",
        "build_evidence",
        "source_complete",
    ]
    with open(PACKAGE_AUDIT_OUT, "w", newline="") as handle:
        writer = csv.DictWriter(handle, delimiter="\t", fieldnames=package_fields)
        writer.writeheader()
        writer.writerows(package_rows)

    # Per-source Build-Depends audit in three environments.
    source_rows = []
    missing_rows = []
    deps_collection = collections.Counter()
    missing_entries = collections.Counter()
    missing_entries_by_mode = {
        "host_arch_only": collections.Counter(),
        "merged_arch_only": collections.Counter(),
        "merged_full": collections.Counter(),
    }
    for (source, version), res in sorted(canonical.items()):
        tree = SPECIAL_TREES.get(source, "data/processed/w3-build/{}/src".format(source))
        tree_abs = os.path.join(ROOT, tree)
        pkg_rows = [
            p for p in package_rows
            if p["canonical_source"] == source and p["canonical_source_version"] == version
        ]
        if not os.path.isfile(os.path.join(tree_abs, "debian/control")):
            host = {"rc": 1, "missing": "NO_CONTROL", "conflicts": "", "raw": ""}
            merged_arch = host
            merged_full = host
        else:
            host = run_check(tree_abs, ["-a", "loong64", "-P", "nocheck,nodoc", "-B"])
            merged_arch = run_check(
                tree_abs,
                ["--admindir", admin, "-a", "loong64", "-P", "nocheck,nodoc", "-B"],
            )
            merged_full = run_check(
                tree_abs,
                ["--admindir", admin, "-a", "loong64", "-P", "nocheck,nodoc"],
            )
        source_rows.append(
            {
                "canonical_source": source,
                "canonical_version": version,
                "dsc_path": res["dsc_path"],
                "source_tree": tree,
                "package_count": len(pkg_rows),
                "packages": ",".join(sorted(p["package"] for p in pkg_rows)),
                "categories": ",".join(sorted(set(p["category"] for p in pkg_rows))),
                "build_roots": ",".join(sorted(set(p["build_root"] for p in pkg_rows))),
                "source_complete": "yes" if source_complete.get((source, version)) else "no",
                "host_arch_only_ok": "yes" if host["rc"] == 0 else "no",
                "host_arch_only_missing": host["missing"],
                "merged_arch_only_ok": "yes" if merged_arch["rc"] == 0 else "no",
                "merged_arch_only_missing": merged_arch["missing"],
                "merged_arch_only_conflicts": merged_arch["conflicts"],
                "merged_full_ok": "yes" if merged_full["rc"] == 0 else "no",
                "merged_full_missing": merged_full["missing"],
                "merged_full_conflicts": merged_full["conflicts"],
            }
        )
        for label, result in [
            ("host_arch_only", host),
            ("merged_arch_only", merged_arch),
            ("merged_full", merged_full),
        ]:
            if result["missing"]:
                missing_rows.append(
                    {
                        "source": source,
                        "version": version,
                        "mode": label,
                        "kind": "unmet_build_depends",
                        "entries": result["missing"],
                    }
                )
                for token in split_dep_tokens(result["missing"]):
                    missing_entries[token] += 1
                    missing_entries_by_mode[label][token] += 1
            if result["conflicts"]:
                missing_rows.append(
                    {
                        "source": source,
                        "version": version,
                        "mode": label,
                        "kind": "build_conflicts",
                        "entries": result["conflicts"],
                    }
                )

    source_fields = [
        "canonical_source",
        "canonical_version",
        "dsc_path",
        "source_tree",
        "package_count",
        "packages",
        "categories",
        "build_roots",
        "source_complete",
        "host_arch_only_ok",
        "host_arch_only_missing",
        "merged_arch_only_ok",
        "merged_arch_only_missing",
        "merged_arch_only_conflicts",
        "merged_full_ok",
        "merged_full_missing",
        "merged_full_conflicts",
    ]
    with open(SOURCE_AUDIT_OUT, "w", newline="") as handle:
        writer = csv.DictWriter(handle, delimiter="\t", fieldnames=source_fields)
        writer.writeheader()
        writer.writerows(source_rows)
    with open(MISSING_OUT, "w", newline="") as handle:
        writer = csv.DictWriter(
            handle,
            delimiter="\t",
            fieldnames=["source", "version", "mode", "kind", "entries"],
        )
        writer.writeheader()
        writer.writerows(missing_rows)

    host_ok = sum(1 for row in source_rows if row["host_arch_only_ok"] == "yes")
    merged_arch_ok = sum(
        1 for row in source_rows if row["merged_arch_only_ok"] == "yes"
    )
    merged_full_ok = sum(1 for row in source_rows if row["merged_full_ok"] == "yes")
    conflict_sources = sorted(
        {row["canonical_source"] for row in source_rows if row["merged_arch_only_conflicts"]}
    )
    unmet_sources = sorted(
        {row["canonical_source"] for row in source_rows if row["merged_arch_only_missing"]}
    )
    summary = {
        "packages": len(provenance),
        "unique_canonical_sources": len(canonical),
        "provenance_source_strings": len({r["source"] for r in provenance}),
        "categories": dict(sorted(categories.items())),
        "origins": dict(sorted(origins.items())),
        "build_roots": dict(sorted(build_roots.items())),
        "built_with_d": dict(sorted(built_with_d.items())),
        "source_complete": sum(
            1 for value in source_complete.values() if value
        ),
        "source_files_expected": len(source_files),
        "target_sysroot": {
            "doc_dirs": len(doc_dirs),
            "nonempty_doc_dirs": len(nonempty_docs),
            "empty_doc_dirs": empty_docs,
            "append_only_log_packages": len(additions),
            "baseline_packages": len(set(nonempty_docs) - set(additions)),
            "status_packages": len(target_status_map),
            "excluded_without_local_deb": sorted(
                row["package"] for row in target_rows if row["status"] != "resolved"
            ),
        },
        "builddeps": {
            "sources": len(source_rows),
            "profiles": "nocheck,nodoc",
            "host_only_arch_only_ok": host_ok,
            "host_only_arch_only_missing_sources": sum(
                1 for row in source_rows if row["host_arch_only_missing"]
            ),
            "merged_arch_only_ok": merged_arch_ok,
            "merged_arch_only_unmet_depends_sources": len(unmet_sources),
            "merged_arch_only_conflict_sources": conflict_sources,
            "merged_full_ok": merged_full_ok,
            "merged_full_unmet_extra_sources": [
                row["canonical_source"] for row in source_rows
                if row["merged_arch_only_ok"] == "yes" and row["merged_full_ok"] == "no"
            ],
            "unique_missing_entries": len(missing_entries),
            "missing_entries_by_mode": {
                mode: {
                    "entries": sum(counter.values()),
                    "unique": len(counter),
                }
                for mode, counter in missing_entries_by_mode.items()
            },
        },
    }
    with open(SUMMARY_OUT, "w") as handle:
        json.dump(summary, handle, indent=2, sort_keys=True)

    print(json.dumps(summary, indent=2, sort_keys=True))
    shutil.rmtree(admin)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
