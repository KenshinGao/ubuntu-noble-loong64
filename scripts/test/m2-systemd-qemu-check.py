#!/usr/bin/env python3
"""T49 systemd staging rootfs dependency and ELF closure audit.

Reads the overlay package manifest written by
scripts/test/m2-systemd-qemu-rootfs.sh, checks:
  * Depends/Pre-Depends of every overlay package against the base rootfs
    package lists (W3 bootstrap, chrony, T41 closure helpers) plus the
    overlay itself/Provides;
  * NEEDED shared libraries and PT_INTERP of every ELF file in the resulting
    rootfs against basenames present anywhere in that rootfs.

This is a static check on the extracted staging rootfs, not a replacement for
real dpkg maintainer-script execution or boot testing.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import re
import subprocess
import sys
from pathlib import Path

# Same W3/base packages used by scripts/test/m2-closure-deps-check.py.
BASE_PACKAGES = {
    "base-files", "base-passwd", "dash", "bash", "coreutils", "dpkg",
    "diffutils", "findutils", "debianutils", "hostname", "mawk", "grep",
    "gzip", "sed", "tar", "ncurses-base", "ncurses-bin", "libtinfo6",
    "libncursesw6", "libncurses6", "libacl1", "libattr1", "libbz2-1.0",
    "bzip2", "attr", "acl", "libcap2", "libcap2-bin", "libcrypt1", "libmd0",
    "libselinux1", "libsepol2", "libzstd1", "libpcre2-8-0", "liblzma5",
    "xz-utils", "libc6", "libc-bin", "libgmp10", "libmpfr6", "libmpc3",
    "libisl23", "zlib1g", "libseccomp2",
}

BASE_MANIFESTS = (
    "etc/m2-chrony-staging-packages.txt",
    "etc/w3-bootstrap-inputs.txt",
    "etc/m2-closure-staging-packages.txt",
)


def field(deb: Path, name: str) -> str:
    out = subprocess.run(["dpkg-deb", "-f", str(deb), name],
                         capture_output=True, text=True)
    return out.stdout.strip() if out.returncode == 0 else ""


def dep_groups(text: str) -> list[list[str]]:
    groups = []
    for part in text.replace("\n", " ").split(","):
        part = part.strip()
        if not part:
            continue
        alts = []
        for a in part.split("|"):
            a = a.strip()
            if not a or a.startswith("${"):
                continue
            a = re.sub(r"\s*\(.*?\)", "", a)
            a = re.sub(r"\s*\[.*?\]", "", a)
            a = re.sub(r"\s*<.*?>", "", a)
            a = a.split(":")[0].strip()
            if a:
                alts.append(a)
        if alts:
            groups.append(alts)
    return groups


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--rootfs", required=True, type=Path)
    ap.add_argument("--base-rootfs", required=True, type=Path)
    ap.add_argument("--packages", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    args = ap.parse_args()

    rootfs = args.rootfs
    base = args.base_rootfs
    pkgfile = args.packages

    rows = []
    overlay: dict[str, dict] = {}
    for line in pkgfile.read_text().splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) != 5:
            raise SystemExit(f"bad package manifest line: {line!r}")
        pkg, ver, arch, digest, debname = parts
        deb = rootfs / debname if not debname.startswith("/") else Path(debname)
        # The manifest is copied into the rootfs; resolve a relative deb path
        # against the original repository root stored in the first comment.
        if not deb.exists():
            marker = "deb="
            raise SystemExit(f"manifest deb path missing: {debname}")
        m = {
            "pkg": pkg, "ver": ver, "arch": arch, "sha": digest,
            "deb": str(debname),
            "depends": field(deb, "Depends"),
            "pre": field(deb, "Pre-Depends"),
            "provides": field(deb, "Provides"),
        }
        if field(deb, "Package") != pkg:
            raise SystemExit(f"package mismatch for {debname}: {field(deb, 'Package')} != {pkg}")
        overlay[pkg] = m

    present = set(BASE_PACKAGES)
    for rel in BASE_MANIFESTS:
        p = base / rel
        if not p.exists():
            continue
        for line in p.read_text().splitlines():
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            present.add(line.split()[0])
    present.update(overlay)
    provided = {"awk"}  # mawk in the base rootfs
    for m in overlay.values():
        for group in dep_groups(m["provides"]):
            provided.update(group)

    gaps: dict[str, list[str]] = {}
    for pkg in sorted(overlay):
        m = overlay[pkg]
        unmet = []
        for txt in (m["depends"], m["pre"]):
            for alts in dep_groups(txt):
                if not any(a in present or a in provided for a in alts):
                    unmet.append(" | ".join(alts))
        gaps[pkg] = unmet
        rows.append({
            "group": "overlay",
            "package": pkg,
            "version": m["ver"],
            "architecture": m["arch"],
            "status": "in-rootfs-w3-m2-systemd",
            "deb": m["deb"],
            "sha256": m["sha"],
            "depends": m["depends"],
            "pre_depends": m["pre"],
            "missing_depends": "; ".join(unmet),
            "provides": m["provides"],
        })

    # ELF closure over every real ELF regular file in the staging rootfs.
    basenames: set[str] = set()
    for _, dirnames, filenames in os.walk(rootfs):
        basenames.update(dirnames)
        basenames.update(filenames)

    elf_count = 0
    missing_libs: set[str] = set()
    missing_interp: set[str] = set()
    elf_gaps: list[str] = []
    interp_gaps: list[str] = []
    for dirpath, _, filenames in os.walk(rootfs):
        for fn in filenames:
            path = Path(dirpath) / fn
            if path.is_symlink() or not path.is_file():
                continue
            try:
                with path.open("rb") as f:
                    if f.read(4) != b"\x7fELF":
                        continue
            except OSError:
                continue
            elf_count += 1
            try:
                d = subprocess.check_output(["readelf", "-d", str(path)],
                                            text=True, stderr=subprocess.DEVNULL)
                need = re.findall(r"Shared library: \[([^\]]+)\]", d)
                bad = [n for n in need if n not in basenames]
                if bad:
                    rel = path.relative_to(rootfs)
                    elf_gaps.append(f"{rel}: {', '.join(bad)}")
                    missing_libs.update(bad)
                l = subprocess.check_output(["readelf", "-l", str(path)],
                                            text=True, stderr=subprocess.DEVNULL)
                mm = re.search(r"Requesting program interpreter: ([^\]]+)\]", l)
                if mm and os.path.basename(mm.group(1)) not in basenames:
                    missing_interp.add(mm.group(1))
                    interp_gaps.append(f"{path.relative_to(rootfs)}: {mm.group(1)}")
            except (subprocess.CalledProcessError, OSError):
                continue

    args.out.parent.mkdir(parents=True, exist_ok=True)
    columns = ["group", "package", "version", "architecture", "status", "deb",
               "sha256", "depends", "pre_depends", "missing_depends", "provides"]
    with args.out.open("w") as f:
        f.write("\t".join(columns) + "\n")
        for r in rows:
            f.write("\t".join(r[c].replace("\t", " ") for c in columns) + "\n")

    incomplete = False
    print(f"overlay_packages={len(overlay)}")
    print(f"elf_files_checked={elf_count}")
    print(f"missing_elf_libs={len(missing_libs)} {sorted(missing_libs)}")
    print(f"missing_interpreter={len(missing_interp)} {sorted(missing_interp)}")
    for line in elf_gaps[:50]:
        print("ELF_GAP " + line)
    for line in interp_gaps[:50]:
        print("INTERP_GAP " + line)
    print("package_dependency_gaps:")
    any_gap = False
    for pkg in sorted(gaps):
        if gaps[pkg]:
            any_gap = True
            incomplete = True
            print(f"  {pkg}: {'; '.join(gaps[pkg])}")
    if not any_gap:
        print("  (none)")
    if missing_libs or missing_interp:
        incomplete = True
    print(f"manifest={args.out}")
    if incomplete:
        print("M2_SYSTEMD_ROOTFS_DEPS_CHECK=FAIL")
        return 1
    print("M2_SYSTEMD_ROOTFS_DEPS_CHECK=OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
