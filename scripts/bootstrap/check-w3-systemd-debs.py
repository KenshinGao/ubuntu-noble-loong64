#!/usr/bin/env python3
"""T56 post-build regression check for the W3 systemd 255.4 build.

Reuses the T52 verifier logic: require the 19 expected systemd .deb packages,
reject any ELF with DT_TEXTREL, and require key binaries to be PIE/DYN.
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

EXPECTED_PACKAGES = {
    "libnss-myhostname",
    "libnss-mymachines",
    "libnss-resolve",
    "libnss-systemd",
    "libpam-systemd",
    "libsystemd0",
    "libsystemd-dev",
    "libsystemd-shared",
    "libudev1",
    "libudev-dev",
    "systemd",
    "systemd-dev",
    "systemd-oomd",
    "systemd-resolved",
    "systemd-standalone-sysusers",
    "systemd-standalone-tmpfiles",
    "systemd-sysv",
    "systemd-timesyncd",
    "udev",
}

KEY_BINARIES = (
    "usr/lib/systemd/systemd",
    "usr/lib/systemd/systemd-journald",
    "usr/lib/systemd/systemd-logind",
    "usr/bin/udevadm",
    "usr/lib/systemd/systemd-resolved",
    "usr/bin/systemd-analyze",
)


def readelf(path, *args):
    return subprocess.run(
        ["readelf", *args, str(path)],
        capture_output=True,
        text=True,
        check=False,
    )


def main():
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} <systemd-deb-output-dir>", file=sys.stderr)
        return 2
    deb_dir = Path(sys.argv[1])
    print(f"deb_dir={deb_dir}")
    if not deb_dir.is_dir():
        print(f"ERROR: deb directory does not exist: {deb_dir}", file=sys.stderr)
        print("M2_SYSTEMD_BUILD_REGRESSION=FAIL")
        return 1

    errors = []
    debs = sorted(deb_dir.glob("*.deb"))
    print(f"deb_count={len(debs)}")
    if len(debs) != 19:
        errors.append(f"expected 19 .deb files, found {len(debs)}")

    packages = set()
    for deb in debs:
        r = subprocess.run(
            ["dpkg-deb", "-f", str(deb), "Package"],
            capture_output=True,
            text=True,
            check=False,
        )
        if r.returncode != 0:
            errors.append(f"dpkg-deb -f failed for {deb.name}: {r.stderr.strip()}")
            continue
        packages.add(r.stdout.strip())
    missing = sorted(EXPECTED_PACKAGES - packages)
    extra = sorted(packages - EXPECTED_PACKAGES)
    if missing:
        errors.append(f"missing expected packages: {missing}")
    if extra:
        errors.append(f"unexpected packages: {extra}")

    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        print("M2_SYSTEMD_BUILD_REGRESSION=FAIL")
        return 1

    with tempfile.TemporaryDirectory(prefix="m2-t56-systemd-check-") as td:
        root = Path(td)
        for deb in debs:
            r = subprocess.run(
                ["dpkg-deb", "-x", str(deb), str(root)],
                capture_output=True,
                text=True,
                check=False,
            )
            if r.returncode != 0:
                errors.append(f"dpkg-deb -x failed for {deb.name}: {r.stderr.strip()}")

        elf_count = 0
        textrel = []
        types = {}
        for dirpath, _, fns in os.walk(root):
            for fn in fns:
                p = Path(dirpath) / fn
                if p.is_symlink() or not p.is_file():
                    continue
                try:
                    with p.open("rb") as f:
                        if f.read(4) != b"\x7fELF":
                            continue
                except OSError:
                    continue
                elf_count += 1
                rel = str(p.relative_to(root))
                h = readelf(p, "-h")
                d = readelf(p, "-d")
                if h.returncode != 0:
                    errors.append(f"readelf -h failed for {rel}: {h.stderr.strip()}")
                    continue
                if d.returncode != 0:
                    errors.append(f"readelf -d failed for {rel}: {d.stderr.strip()}")
                m = re.search(r"^\s*Type:\s+(.+?)\s*$", h.stdout, re.M)
                type_line = m.group(1) if m else "?"
                key = type_line.split()[0] if type_line != "?" else "?"
                types[key] = types.get(key, 0) + 1
                if "TEXTREL" in d.stdout:
                    textrel.append(rel)

        print(f"elf_files_checked={elf_count}")
        print(f"textrel_count={len(textrel)}")
        print(f"elf_types={types}")
        for rel in textrel[:100]:
            print(f"ERROR: TEXTREL in {rel}", file=sys.stderr)
        if textrel:
            errors.append(f"TEXTREL found in {len(textrel)} ELF file(s)")
        if elf_count == 0:
            errors.append("no ELF files found in the extracted debs")

        for rel in KEY_BINARIES:
            p = root / rel
            if not p.exists():
                errors.append(f"key binary missing: {rel}")
                continue
            h = readelf(p, "-h")
            m = re.search(r"^\s*Type:\s+(.+?)\s*$", h.stdout, re.M)
            type_line = m.group(1) if m else "?"
            print(f"KEY_BINARY {rel}: Type: {type_line}")
            if "DYN" not in type_line or "Position-Independent Executable" not in type_line:
                errors.append(f"key binary is not DYN/PIE: {rel} ({type_line})")

    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        print("M2_SYSTEMD_BUILD_REGRESSION=FAIL")
        return 1
    print("M2_SYSTEMD_BUILD_REGRESSION=OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
