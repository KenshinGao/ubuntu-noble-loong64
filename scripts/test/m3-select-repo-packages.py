#!/usr/bin/env python3
"""Assemble and validate the 140-package T60 closure for the M3 apt repo.

The selected .debs are:
  * 109 T57 non-systemd packages (T55 manifest minus T59 systemd names),
  * the T57 PIE dash .deb (replacing T55's old dash .deb),
  * the 23 T59 full/UEFI systemd debs installed by T60,
  * the 7 T53/T58 runtime debs installed by T60.

Every selected deb is copied into pool/main/, metadata is read with dpkg-deb,
and package/version is checked against the T60 expected list.
"""
import argparse
import csv
import hashlib
import os
import shutil
import subprocess
import sys
from collections import Counter
from pathlib import Path


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def deb_field(path, name):
    cp = subprocess.run(
        ["dpkg-deb", "-f", str(path), name],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if cp.returncode != 0:
        if name in ("Source", "Maintainer"):
            return ""
        raise RuntimeError(f"dpkg-deb -f {path} {name} failed: {cp.stderr.strip()}")
    return cp.stdout.strip()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--t55-manifest", required=True)
    ap.add_argument("--t60-debs", required=True)
    ap.add_argument("--t60-expected", required=True)
    ap.add_argument("--t57-dash-deb", required=True)
    ap.add_argument("--repo-root", required=True)
    ap.add_argument("--provenance-out", required=True)
    args = ap.parse_args()

    workspace = Path.cwd().resolve()
    t55_manifest = Path(args.t55_manifest)
    t60_debs = Path(args.t60_debs)
    t60_expected = Path(args.t60_expected)
    t57_dash = Path(args.t57_dash_deb).resolve()
    repo_root = Path(args.repo_root).resolve()
    provenance_out = Path(args.provenance_out)
    if not str(repo_root).startswith(str(workspace / "data" / "processed")):
        raise SystemExit(f"repo root outside data/processed: {repo_root}")
    repo_root.mkdir(parents=True, exist_ok=True)

    expected = {}
    for line in t60_expected.read_text().splitlines():
        if line.strip():
            p, v = line.split("\t")[:2]
            expected[p] = v
    t60 = list(csv.DictReader(t60_debs.open(), delimiter="\t"))
    t59_names = {r["package"] for r in t60 if r["category"] == "t59"}
    t55 = list(csv.DictReader(t55_manifest.open()))

    selected = {}
    for r in t55:
        if r["package"] in t59_names:
            continue
        p = r["package"]
        if p in selected:
            raise SystemExit(f"duplicate T57 package: {p}")
        selected[p] = {
            "version": r["version"],
            "category": "t57-base",
            "origin": r["origin"],
            "deb_path": Path(r["deb_path"]).resolve(),
        }
    if "dash" not in selected:
        raise SystemExit("T57 base set missing dash")
    selected["dash"]["deb_path"] = t57_dash
    selected["dash"]["category"] = "t57-dash-pie"

    for r in t60:
        p = r["package"]
        if p in selected:
            raise SystemExit(f"T60 package collides with T57 selection: {p}")
        raw = r["path"]
        src = Path(raw)
        if not src.is_absolute():
            src = workspace / src
        selected[p] = {
            "version": r["version"],
            "category": r["category"],
            "origin": f"t60-{r['category']}",
            "deb_path": src.resolve(),
        }

    missing = sorted(set(expected) - set(selected))
    extra = sorted(set(selected) - set(expected))
    if missing or extra or len(selected) != 140:
        raise SystemExit(f"package selection mismatch: have={len(selected)} expected={len(expected)} missing={missing[:5]} extra={extra[:5]}")

    for p in sorted(selected):
        if selected[p]["version"] != expected[p]:
            raise SystemExit(
                f"version mismatch for {p}: selected={selected[p]['version']} expected={expected[p]}"
            )

    archived = []
    for i, (p, meta) in enumerate(sorted(selected.items()), 1):
        src = meta["deb_path"]
        if not src.is_file():
            raise SystemExit(f"missing deb for {p}: {src}")
        try:
            rel = src.relative_to(workspace)
        except ValueError:
            raise SystemExit(f"deb outside workspace for {p}: {src}")
        if not str(rel).startswith("data/processed/"):
            raise SystemExit(f"deb not under data/processed for {p}: {rel}")

        pkg = deb_field(src, "Package")
        ver = deb_field(src, "Version")
        arch = deb_field(src, "Architecture")
        maint = deb_field(src, "Maintainer")
        source = deb_field(src, "Source") or p
        if pkg != p or ver != expected[p]:
            raise SystemExit(
                f"deb metadata mismatch for {p}: package={pkg} version={ver} path={src}"
            )
        if arch not in ("loong64", "all"):
            raise SystemExit(f"unexpected architecture for {p}: {arch}")

        dest_dir = repo_root / "pool" / "main" / p[0] / p
        dest_dir.mkdir(parents=True, exist_ok=True)
        dest = dest_dir / src.name
        if dest.exists():
            raise SystemExit(f"duplicate pool destination: {dest}")
        shutil.copy2(src, dest)
        archived.append(
            {
                "package": p,
                "version": ver,
                "architecture": arch,
                "category": meta["category"],
                "origin": meta["origin"],
                "maintainer": maint,
                "source": source,
                "deb_path": str(rel),
                "repo_path": str(dest.relative_to(repo_root)),
                "sha256": sha256(dest),
            }
        )

    provenance_out.parent.mkdir(parents=True, exist_ok=True)
    cols = [
        "package",
        "version",
        "architecture",
        "category",
        "origin",
        "maintainer",
        "source",
        "deb_path",
        "repo_path",
        "sha256",
    ]
    with provenance_out.open("w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=cols, delimiter="\t", lineterminator="\n")
        w.writeheader()
        w.writerows(sorted(archived, key=lambda x: x["package"]))

    categories = Counter(x["category"] for x in archived)
    arches = Counter(x["architecture"] for x in archived)
    origins = Counter(x["origin"] for x in archived)
    non_ubuntu = [x for x in archived if "ubuntu" not in x["maintainer"].lower()]

    print(f"M3_REPO_SELECTED={len(archived)}")
    for k in sorted(categories):
        print(f"M3_REPO_CATEGORY_{k.replace('-', '_')}={categories[k]}")
    for k in sorted(arches):
        print(f"M3_REPO_ARCH_{k}={arches[k]}")
    for k in sorted(origins):
        print(f"M3_REPO_ORIGIN_{k.replace('-', '_')}={origins[k]}")
    print(f"M3_REPO_NON_UBUNTU_MAINTAINER_PACKAGES={len(non_ubuntu)}")
    for x in non_ubuntu:
        print(
            "M3_REPO_NON_UBUNTU_MAINTAINER="
            f"{x['package']}|{x['version']}|{x['maintainer']}"
        )
    print(f"M3_REPO_PROVENANCE={provenance_out}")
    print("M3_REPO_SELECT_OK")


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print(f"ERROR: {e}", file=sys.stderr)
        raise
