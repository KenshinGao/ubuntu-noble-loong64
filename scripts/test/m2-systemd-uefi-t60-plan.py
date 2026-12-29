#!/usr/bin/env python3
"""T60 plan for the new real-dpkg full/UEFI systemd rootfs.

Base: T57 rootfs 125 packages (stock chrony, no drop-in).
Add: T59 full/UEFI systemd packages (except known conflicts and ukify) plus
the runtime dependency closure from existing T53/T58 workspace debs.
"""
import collections
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
T57_ROOTFS = Path(sys.argv[1] if len(sys.argv) > 1 else REPO / "data/processed/rootfs-m2-systemd-t48-dashpie")
T59_DIR = Path(sys.argv[2] if len(sys.argv) > 2 else REPO / "data/processed/m2-t59/systemd")
OUTDIR = Path(sys.argv[3] if len(sys.argv) > 3 else REPO / "reports/work")
T57_FINAL_PACKAGES = T57_ROOTFS / "var/lib/dpkg/status"

EXCLUDED_T59 = {
    "systemd-standalone-sysusers": "Conflicts with systemd-sysusers (systemd)",
    "systemd-standalone-tmpfiles": "Conflicts with systemd-tmpfiles (systemd)",
    "systemd-timesyncd": "Conflicts with time-daemon (stock chrony)",
    "systemd-ukify": "requires python3/python3-pefile; T57 rootfs has no python3",
}


def parse_stanzas(text):
    out = []
    for chunk in text.split("\n\n"):
        if not chunk.strip():
            continue
        d = {}
        cur = None
        vals = []
        first = None
        for line in chunk.splitlines():
            if line[:1] in (" ", "\t") and cur:
                vals.append(line.strip())
            else:
                if cur is not None:
                    d[cur] = "\n".join([first] + vals)
                if ":" in line:
                    cur, val = line.split(":", 1)
                    first = val.strip()
                    vals = []
                else:
                    cur = None
                    first = None
                    vals = []
        if cur is not None:
            d[cur] = "\n".join([first] + vals)
        out.append(d)
    return out


def parse_deps(s):
    deps = []
    if not s:
        return deps
    for part in s.split(","):
        alts = []
        for alt in part.split("|"):
            m = re.match(r"\s*([A-Za-z0-9+_.:-]+)", alt)
            if m:
                alts.append(m.group(1).split(":")[0])
        if alts:
            deps.append(alts)
    return deps


def deb_metadata(path):
    fields = {}
    for field in ("Package", "Version", "Architecture", "Depends", "Pre-Depends", "Provides", "Conflicts", "Breaks"):
        r = subprocess.run(["dpkg-deb", "-f", str(path), field], capture_output=True, text=True)
        fields[field] = r.stdout.strip().replace("\n", " ") if r.returncode == 0 else ""
    return fields


def main():
    if not T57_FINAL_PACKAGES.exists():
        print(f"ERROR: missing T57 status: {T57_FINAL_PACKAGES}", file=sys.stderr)
        return 1
    t57 = {}
    for d in parse_stanzas(T57_FINAL_PACKAGES.read_text()):
        if d.get("Package"):
            t57[d["Package"]] = d
    t57_names = set(t57)
    t57_provides = set()
    for d in t57.values():
        for alts in parse_deps(d.get("Provides", "")):
            t57_provides.update(alts)

    def sat(name):
        return name in t57_names or name in t57_provides

    t59 = {}
    for f in sorted(T59_DIR.glob("*.deb")):
        meta = deb_metadata(f)
        if meta["Package"]:
            meta["file"] = str(f)
            t59[meta["Package"]] = meta
    if len(t59) != 27:
        print(f"ERROR: expected 27 T59 systemd debs, found {len(t59)}", file=sys.stderr)
        return 1

    selected = {p for p in t59 if p not in EXCLUDED_T59}
    # Index existing workspace runtime debs.
    idx = collections.defaultdict(list)
    for base in (REPO / "data/processed/w3-build", REPO / "data/processed/m2-t57"):
        if not base.exists():
            continue
        for f in base.rglob("*.deb"):
            meta = deb_metadata(f)
            if meta["Package"]:
                idx[meta["Package"]].append((meta["Version"], str(f), meta))

    chosen = {}
    missing = collections.defaultdict(list)
    queue = list(selected)
    seen = set()
    while queue:
        p = queue.pop()
        if p in seen:
            continue
        seen.add(p)
        if p in selected:
            md = t59[p]
        elif p in chosen:
            md = chosen[p][2]
        else:
            continue
        for alts in parse_deps(md["Depends"]) + parse_deps(md["Pre-Depends"]):
            if any(sat(a) or a in selected or a in chosen for a in alts):
                continue
            cands = []
            for a in alts:
                if a in idx:
                    cands.append((a, sorted(idx[a])))
            if not cands:
                missing[p].append(" | ".join(alts))
                continue
            name, cand_list = cands[0]
            ver, path, meta = cand_list[0]
            chosen[name] = (ver, path, meta)
            queue.append(name)
    if missing:
        for p, reqs in missing.items():
            print(f"ERROR: unresolved dependencies for {p}: {reqs}", file=sys.stderr)
        return 1

    expected = {}
    for name, d in t57.items():
        expected[name] = (d.get("Version", ""), d.get("Status", "install ok installed"))
    for p in selected:
        expected[p] = (t59[p]["Version"], "install ok installed")
    for p, (ver, _path, _meta) in chosen.items():
        expected[p] = (ver, "install ok installed")

    OUTDIR.mkdir(parents=True, exist_ok=True)
    debs_tsv = OUTDIR / "m2-systemd-uefi-rootfs-t60-debs.tsv"
    with debs_tsv.open("w") as f:
        f.write("category\tpackage\tversion\tpath\n")
        for p in sorted(selected):
            f.write(f"t59\t{p}\t{t59[p]['Version']}\t{t59[p]['file']}\n")
        for p in sorted(chosen):
            f.write(f"runtime\t{p}\t{chosen[p][0]}\t{chosen[p][1]}\n")
    (OUTDIR / "m2-systemd-uefi-rootfs-t60-t59-debs.txt").write_text(
        "\n".join(sorted(t59[p]["file"] for p in selected)) + "\n"
    )
    (OUTDIR / "m2-systemd-uefi-rootfs-t60-runtime-debs.txt").write_text(
        "\n".join(sorted(chosen[p][1] for p in chosen)) + "\n"
    )
    expected_tsv = OUTDIR / "m2-systemd-uefi-rootfs-t60-expected-packages.tsv"
    expected_ver = OUTDIR / "m2-systemd-uefi-rootfs-t60-expected-versions.tsv"
    with expected_tsv.open("w") as f:
        for p in sorted(expected):
            ver, status = expected[p]
            f.write(f"{p}\t{ver}\t{status}\n")
    with expected_ver.open("w") as f:
        for p in sorted(expected):
            f.write(f"{p}\t{expected[p][0]}\n")

    new_t59 = sorted(p for p in selected if p not in t57_names)
    new_runtime = sorted(p for p in chosen if p not in t57_names)
    print(f"T60_PLAN_BASE_T57={len(t57_names)}")
    print(f"T60_PLAN_T59_INPUT={len(t59)} T60_PLAN_T59_SELECTED={len(selected)}")
    print(f"T60_PLAN_T59_NEW={len(new_t59)} {new_t59}")
    print(f"T60_PLAN_RUNTIME_ADDED={len(new_runtime)} {new_runtime}")
    print(f"T60_PLAN_EXPECTED_PACKAGES={len(expected)}")
    print(f"T60_PLAN_EXPECTED_FILE={expected_tsv}")
    print(f"T60_PLAN_EXPECTED_VERSIONS_FILE={expected_ver}")
    print(f"T60_PLAN_DEBS_FILE={debs_tsv}")
    for p, why in sorted(EXCLUDED_T59.items()):
        print(f"T60_PLAN_EXCLUDED={p}: {why}")
    print("T60_PLAN_UNRESOLVED=0")
    print("T60_PLAN_OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
