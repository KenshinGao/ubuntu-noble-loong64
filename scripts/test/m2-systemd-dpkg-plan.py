#!/usr/bin/env python3
"""T55 plan: merge the T48 real-dpkg 100-package closure with the T52 PIE
systemd/kmod/dbus runtime set on top of T48.

Inputs (read-only):
  reports/work/m2-apt-chrony-t48-install-manifest.csv
  reports/work/m2-systemd-t52-packages.tsv

Outputs:
  reports/work/m2-systemd-dpkg-install-layers.tsv
  reports/work/m2-systemd-dpkg-layer-counts.tsv
  reports/work/m2-systemd-dpkg-install-manifest.csv  (final 125-package set)
  reports/work/m2-systemd-dpkg-expected-packages.tsv
"""

import csv
import hashlib
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
WORK = REPO / "reports" / "work"
T48_MANIFEST = WORK / "m2-apt-chrony-t48-install-manifest.csv"
T52_PACKAGES = WORK / "m2-systemd-t52-packages.tsv"
OUT_LAYERS = WORK / "m2-systemd-dpkg-install-layers.tsv"
OUT_LAYER_COUNTS = WORK / "m2-systemd-dpkg-layer-counts.tsv"
OUT_MANIFEST = WORK / "m2-systemd-dpkg-install-manifest.csv"
OUT_EXPECTED = WORK / "m2-systemd-dpkg-expected-packages.tsv"

# Real-dpkg action layers.  Every dependency across these 27 actions is in a
# strictly earlier layer (or already installed by T48).  L16 includes the two
# same-version T52 PIE library replacements, so it adds 6 unique packages.
LAYERS = {
    16: [
        "libsystemd0",
        "libudev1",
        "libexpat1",
        "libkmod2",
        "libfdisk1",
        "mount",
        "systemd-dev",
        "libnss-myhostname",
    ],
    17: [
        "kmod",
        "libsystemd-shared",
        "libsystemd-dev",
        "libudev-dev",
        "libdbus-1-3",
        "dbus-system-bus-common",
        "dbus-session-bus-common",
    ],
    18: ["systemd", "dbus-bin"],
    19: [
        "systemd-sysv",
        "systemd-oomd",
        "udev",
        "dbus-daemon",
    ],
    20: ["dbus", "libnss-systemd"],
    21: ["systemd-resolved", "libpam-systemd"],
    22: ["libnss-resolve", "dbus-user-session"],
}

REPLACEMENTS = {"libsystemd0", "libudev1"}
EXCLUDED = {
    # T52 was extraction-only and could hold these alongside systemd; a
    # coherent real-dpkg DB cannot.  systemd provides systemd-sysusers and
    # systemd-tmpfiles, which these standalone packages conflict with.
    "systemd-standalone-sysusers",
    "systemd-standalone-tmpfiles",
    # T48's chrony Provides time-daemon; systemd-timesyncd Conflicts it.
    "systemd-timesyncd",
}
SYSTEMD_SET = {
    "systemd",
    "libsystemd-shared",
    "libsystemd-dev",
    "libudev-dev",
    "systemd-dev",
    "systemd-oomd",
    "systemd-resolved",
    "systemd-sysv",
    "systemd-timesyncd",
    "systemd-standalone-sysusers",
    "systemd-standalone-tmpfiles",
    "libnss-myhostname",
    "libnss-resolve",
    "libnss-systemd",
    "libpam-systemd",
    "udev",
}
KMOD_SET = {"kmod", "libkmod2"}
DBUS_SET = {
    "dbus",
    "dbus-bin",
    "dbus-daemon",
    "dbus-system-bus-common",
    "dbus-session-bus-common",
    "dbus-user-session",
    "libdbus-1-3",
}


def die(msg: str) -> None:
    print(f"ERROR: {msg}", file=sys.stderr)
    raise SystemExit(1)


def deb_control(deb: Path, *fields: str) -> dict:
    out = subprocess.check_output(["dpkg-deb", "-f", str(deb), *fields], text=True)
    # dpkg-deb -f prints only the raw value when exactly one field is
    # requested, but prints "Field: value" lines for multiple fields.
    if len(fields) == 1 and not out.lstrip().startswith(fields[0] + ":"):
        return {fields[0]: " ".join(line.strip() for line in out.splitlines() if line.strip())}
    result = {}
    current = None
    for line in out.splitlines():
        if ":" in line and not line.startswith(" "):
            current, value = line.split(":", 1)
            result[current] = value.strip()
        elif current and line.startswith(" "):
            result[current] += " " + line.strip()
    return result


def rel_repo(path: Path) -> str:
    try:
        return str(path.resolve().relative_to(REPO.resolve()))
    except ValueError:
        return str(path.resolve())


def read_t52() -> list[dict]:
    rows = []
    for line in T52_PACKAGES.read_text().splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) < 5:
            die(f"bad T52 package line: {line!r}")
        package, version, arch, sha, deb = fields[:5]
        deb_path = Path(deb)
        if not deb_path.is_absolute():
            deb_path = REPO / deb_path
        if not deb_path.is_file():
            die(f"missing T52 deb: {deb_path}")
        actual = hashlib.sha256(deb_path.read_bytes()).hexdigest()
        if actual != sha:
            die(f"sha mismatch for {deb_path}: {actual} != {sha}")
        rows.append(
            {
                "package": package,
                "version": version,
                "arch": arch,
                "sha256": sha,
                "deb": deb_path,
                "deb_rel": rel_repo(deb_path),
            }
        )
    if len(rows) != 39:
        die(f"expected 39 T52 overlay packages, got {len(rows)}")
    return rows


def origin_for(package: str, replacement: bool = False) -> str:
    if replacement:
        return "t52-systemd-pie"
    if package in KMOD_SET:
        return "t46-kmod"
    if package in DBUS_SET:
        return "t46-dbus"
    if package in SYSTEMD_SET:
        return "t52-systemd"
    return "t52-systemd-helper"


def rationale_for(package: str, replacement: bool = False) -> str:
    if replacement:
        return "T52 PIE 255.4 库；同版本重装以替换 T48 中 T46 旧库"
    if package in KMOD_SET:
        return "systemd-modules-load/udev 的 kmod 运行时；T46 构建产物"
    if package in DBUS_SET:
        return "systemd D-Bus 系统/会话总线运行时；T46 构建产物"
    if package in SYSTEMD_SET:
        return "T52 PIE systemd 255.4 stage1 运行时"
    if package in {"mount", "libfdisk1", "libexpat1"}:
        return "systemd/dbus 运行时依赖"
    return "T52 systemd/helper 运行时集合"


def make_t52_row(rec: dict, layer: int, action: str, replacement: bool = False) -> dict:
    ctl = deb_control(rec["deb"], "Pre-Depends", "Depends")
    return {
        "layer": str(layer),
        "package": rec["package"],
        "version": rec["version"],
        "architecture": rec["arch"],
        "deb_path": rec["deb_rel"],
        "pre_depends": ctl.get("Pre-Depends") or "-",
        "depends": ctl.get("Depends") or "-",
        "dependency_rationale": rationale_for(rec["package"], replacement),
        "origin": origin_for(rec["package"], replacement),
    }


def parse_relations(field: str):
    field = field.strip()
    if not field or field == "-":
        return []
    result = []
    for group in field.split(","):
        group = group.strip()
        if not group:
            continue
        choices = []
        for choice in group.split("|"):
            choice = choice.strip()
            m = re.match(
                r"^([A-Za-z0-9.+\-]+)(?::[A-Za-z0-9-]+)?\s*"
                r"(?:\(\s*([<>=]+)\s*([^)]+)\))?$",
                choice,
            )
            if not m:
                die(f"cannot parse dependency relation: {choice!r} in {field!r}")
            choices.append((m.group(1), m.group(2) or "", m.group(3) or ""))
        result.append(choices)
    return result


def ver_ok(have: str, op: str, want: str) -> bool:
    if not op:
        return True
    return subprocess.run(
        ["dpkg", "--compare-versions", have, op, want],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    ).returncode == 0


def main() -> None:
    t48_rows = list(csv.DictReader(T48_MANIFEST.open(newline="")))
    if len(t48_rows) != 100:
        die(f"expected 100 T48 packages, got {len(t48_rows)}")
    t48 = {r["package"]: r for r in t48_rows}
    t52_rows = read_t52()
    t52 = {r["package"]: r for r in t52_rows}

    actions = {}
    for layer, packages in LAYERS.items():
        for package in packages:
            if package in actions:
                die(f"package in multiple action layers: {package}")
            if package not in t52:
                die(f"action package missing from T52 set: {package}")
            actions[package] = layer
    if len(actions) != 27:
        die(f"expected 27 install actions, got {len(actions)}")
    if set(actions) != (set(t52) - set(t48) - EXCLUDED) | REPLACEMENTS:
        die("action set is not exactly (T52 - T48) union replacements")
    if not REPLACEMENTS <= set(t52):
        die("replacements missing from T52 set")
    for name, rec in t52.items():
        if name in t48 and name not in REPLACEMENTS:
            if t48[name]["version"] != rec["version"]:
                die(f"T48/T52 overlap version differs for {name}")

    final_rows = []
    for row in t48_rows:
        name = row["package"]
        if name in REPLACEMENTS:
            rec = t52[name]
            final_rows.append(make_t52_row(rec, actions[name], "replace", True))
        else:
            final_rows.append(dict(row))
    for name, rec in t52.items():
        if name not in t48:
            if name in EXCLUDED:
                continue
            final_rows.append(make_t52_row(rec, actions[name], "new", False))

    final_names = {r["package"] for r in final_rows}
    if len(final_rows) != 125 or len(final_names) != 125:
        die(f"expected 125 unique final packages, got rows={len(final_rows)} names={len(final_names)}")
    if not set(t48) <= final_names:
        die("T48 package missing from final set")
    if not (set(t52) - EXCLUDED) <= final_names:
        die("real-dpkg-compatible T52 package missing from final set")
    if final_names - set(t48) - (set(t52) - EXCLUDED):
        die("unexpected package in final set")

    action_rows = []
    for layer, packages in LAYERS.items():
        for package in packages:
            rec = t52[package]
            action_rows.append(
                {
                    "layer": str(layer),
                    "package": package,
                    "version": rec["version"],
                    "arch": rec["arch"],
                    "sha256": rec["sha256"],
                    "deb_path": rec["deb_rel"],
                    "action": "replace" if package in REPLACEMENTS else "new",
                    "origin": origin_for(package, package in REPLACEMENTS),
                }
            )

    # Package-level dependency check for all 27 actions against the final
    # T48+T52 package/version set and T52 Provides (including dbus virtuals).
    final_versions = {r["package"]: r["version"] for r in final_rows}
    provides = {}
    for rec in t52_rows:
        provided = deb_control(rec["deb"], "Provides").get("Provides", "")
        if provided and provided != "-":
            for group in parse_relations(provided):
                for name, op, want in group:
                    provides.setdefault(name, []).append(
                        (rec["package"], want if op else rec["version"])
                    )
    missing = []
    for rec in t52_rows:
        if rec["package"] not in actions:
            continue
        ctl = deb_control(rec["deb"], "Pre-Depends", "Depends")
        for field in ("Pre-Depends", "Depends"):
            for group in parse_relations(ctl.get(field, "")):
                satisfied = False
                for name, op, want in group:
                    if name in final_versions:
                        if ver_ok(final_versions[name], op, want):
                            satisfied = True
                            break
                    for _, pver in provides.get(name, []):
                        if ver_ok(pver, op, want):
                            satisfied = True
                            break
                    if satisfied:
                        break
                if not satisfied:
                    missing.append((rec["package"], field, group))
    if missing:
        for package, field, group in missing:
            print(f"MISSING_DEP {package} {field} {group}", file=sys.stderr)
        die("action dependency closure is not satisfied")

    # Cumulative unique installed counts after each action layer.
    cumulative = len(t48)
    layer_counts = []
    for layer, packages in LAYERS.items():
        new_unique = [p for p in packages if p not in t48]
        cumulative += len(new_unique)
        layer_counts.append((layer, len(packages), cumulative))
    if cumulative != 125:
        die(f"layer count cumulative mismatch: {cumulative}")

    OUT_LAYERS.write_text(
        "# layer\tpackage\tversion\tarch\tsha256\tdeb_path\taction\torigin\n"
        + "".join(
            "\t".join(str(r[k]) for k in (
                "layer", "package", "version", "arch", "sha256", "deb_path", "action", "origin"
            )) + "\n"
            for r in action_rows
        )
    )
    OUT_LAYER_COUNTS.write_text(
        "# layer\tactions\texpected_installed_after\n"
        + "".join(f"{layer}\t{count}\t{cum}\n" for layer, count, cum in layer_counts)
    )
    with OUT_MANIFEST.open("w", newline="") as f:
        writer = csv.DictWriter(
            f,
            fieldnames=[
                "layer", "package", "version", "architecture", "deb_path",
                "pre_depends", "depends", "dependency_rationale", "origin",
            ],
            lineterminator="\r\n",
        )
        writer.writeheader()
        for row in sorted(final_rows, key=lambda r: (int(r["layer"]), r["package"])):
            writer.writerow(row)
    OUT_EXPECTED.write_text(
        "".join(f"{r['package']}\t{r['version']}\n" for r in sorted(final_rows, key=lambda r: r["package"]))
    )

    print("T52 TSV packages: 39 (18 systemd minus libnss-mymachines, 2 kmod, 7 dbus, 12 helpers)")
    print(
        "T52 real-dpkg-compatible: 36 (excluded 3: "
        + ", ".join(sorted(EXCLUDED))
        + ")"
    )
    print("T48 packages: 100")
    print(
        f"install actions: {len(actions)} "
        f"({len(actions) - len(REPLACEMENTS)} new + 2 same-version PIE replacements)"
    )
    print("overlap kept from T48: 9")
    print(f"final package set: {len(final_rows)}")
    print("action layers:", ", ".join(f"L{l}={sum(1 for r in action_rows if r['layer']==str(l))}" for l in LAYERS))
    print("layer cumulative counts:", ", ".join(f"L{l}->{cum}" for l, _, cum in layer_counts))
    print(
        f"dependency closure: {len(actions)} actions, 0 missing "
        "(T48+T52 package/provides/version check)"
    )
    print("final manifest:", rel_repo(OUT_MANIFEST))
    print("action layers:", rel_repo(OUT_LAYERS))
    print("expected packages:", rel_repo(OUT_EXPECTED))
    print("M2_SYSTEMD_DPKG_PLAN_OK")


if __name__ == "__main__":
    main()
