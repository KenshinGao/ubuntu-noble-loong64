#!/usr/bin/env python3
"""Fetch pinned Ubuntu Noble source packages into data/raw/w3/<source>/.

This is a build-time helper.  It downloads only source files into the workspace
and verifies the SHA256 values from the .dsc.  It never installs host packages.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
OUTROOT = REPO / "data" / "raw" / "w3"
MIRROR = "https://mirrors.aliyun.com/ubuntu"
DEFAULT_PROXY = os.environ.get("W3_PROXY", "http://192.0.2.11:7890")


def run(cmd: list[str]) -> str:
    return subprocess.check_output(cmd, text=True)


def apt_field(pkg: str, field: str) -> str:
    out = run(["apt-cache", "show", pkg])
    for para in out.split("\n\n"):
        if re.search(rf"^Package: {re.escape(pkg)}$", para, re.M):
            m = re.search(rf"^{field}: (.+)$", para, re.M)
            if m:
                return m.group(1).strip()
    raise RuntimeError(f"apt-cache show {pkg}: no {field}")


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def curl(url: str, dest: Path, proxy: str) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_name(dest.name + ".tmp")
    subprocess.run(
        ["curl", "-fsSL", "--max-time", "600", "-x", proxy, "-o", str(tmp), url],
        check=True,
    )
    tmp.replace(dest)


def fetch(source: str, binary: str, version: str | None, proxy: str) -> None:
    if not version:
        version = apt_field(binary, "Version")
    filename = apt_field(binary, "Filename")
    directory = filename.rsplit("/", 1)[0]
    # Debian source filenames never carry the binary epoch.
    srcver = version.split(":", 1)[-1]
    outdir = OUTROOT / source
    outdir.mkdir(parents=True, exist_ok=True)
    dsc_name = f"{source}_{srcver}.dsc"
    dsc = outdir / dsc_name
    dsc_url = f"{MIRROR}/{directory}/{dsc_name}"
    if not dsc.exists():
        print(f"fetch {dsc_url}")
        curl(dsc_url, dsc, proxy)
    text = dsc.read_text()
    # Parse Checksums-Sha256: entries, which list all source files.
    entries: list[tuple[str, str]] = []
    in_sha = False
    for line in text.splitlines():
        if line.startswith("Checksums-Sha256:"):
            in_sha = True
            continue
        if in_sha:
            if line.startswith(" ") and line.strip():
                parts = line.split()
                if len(parts) >= 3:
                    # Checksums-Sha256 lines are: <sha256> <size> <filename>
                    entries.append((parts[2], parts[0]))
            elif line and not line.startswith(" "):
                break
    if not entries:
        raise RuntimeError(f"{dsc}: no Checksums-Sha256 entries")
    for name, expected in entries:
        dest = outdir / name
        if dest.exists() and sha256(dest) == expected:
            print(f"ok     {dest}")
            continue
        print(f"fetch {MIRROR}/{directory}/{name}")
        curl(f"{MIRROR}/{directory}/{name}", dest, proxy)
        got = sha256(dest)
        if got != expected:
            raise RuntimeError(f"sha256 mismatch for {dest}: {got} != {expected}")
        print(f"ok     {dest}")
    print(f"source ready: {source} {srcver}")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("specs", nargs="+", help="source:binary[:version]")
    ap.add_argument("--proxy", default=DEFAULT_PROXY)
    args = ap.parse_args()
    for spec in args.specs:
        parts = spec.split(":")
        if len(parts) < 2:
            raise SystemExit(f"bad spec: {spec}")
        source, binary = parts[0], parts[1]
        version = parts[2] if len(parts) > 2 else None
        fetch(source, binary, version, args.proxy)
    return 0


if __name__ == "__main__":
    sys.exit(main())
