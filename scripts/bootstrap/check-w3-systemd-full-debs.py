#!/usr/bin/env python3
"""T60 post-build regression check for the W3 full/non-stage1 UEFI systemd build.

Checks the full 27-deb package set, 154 ELF files with 0 DT_TEXTREL and all
DYN/PIE, key systemd/bootctl/machinectl binaries, UEFI PE32+ files, and the
full/UEFI config.h feature set.  The stage1 T56 checker remains
check-w3-systemd-debs.py and is not changed.
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

EXPECTED_PACKAGES = {
    "systemd",
    "systemd-sysv",
    "systemd-container",
    "systemd-journal-remote",
    "systemd-coredump",
    "systemd-timesyncd",
    "libpam-systemd",
    "libnss-myhostname",
    "libnss-mymachines",
    "libnss-resolve",
    "libnss-systemd",
    "libsystemd0",
    "libsystemd-dev",
    "libsystemd-shared",
    "udev",
    "libudev1",
    "libudev-dev",
    "systemd-standalone-sysusers",
    "systemd-standalone-tmpfiles",
    "systemd-oomd",
    "systemd-userdbd",
    "systemd-homed",
    "systemd-boot",
    "systemd-boot-efi",
    "systemd-ukify",
    "systemd-resolved",
    "systemd-dev",
}

KEY_BINARIES = (
    "usr/lib/systemd/systemd",
    "usr/lib/systemd/systemd-journald",
    "usr/lib/systemd/systemd-logind",
    "usr/bin/udevadm",
    "usr/lib/systemd/systemd-resolved",
    "usr/bin/systemd-analyze",
    "usr/bin/bootctl",
    "usr/bin/machinectl",
)

UEFI_FILES = (
    "usr/lib/systemd/boot/efi/systemd-bootloongarch64.efi",
    "usr/lib/systemd/boot/efi/linuxloongarch64.efi.stub",
)

REQUIRED_FEATURES = {
    "ENABLE_BOOTLOADER": "1",
    "ENABLE_POLKIT": "1",
    "HAVE_SECCOMP": "1",
    "HAVE_KMOD": "1",
    "HAVE_DBUS": "1",
    "HAVE_APPARMOR": "1",
    "HAVE_LIBIPTC": "1",
    "HAVE_LIBCRYPTSETUP": "1",
    "HAVE_LIBCRYPTSETUP_PLUGINS": "1",
    "HAVE_LIBCURL": "1",
    "HAVE_MICROHTTPD": "1",
    "HAVE_ELFUTILS": "1",
    "HAVE_TPM2": "1",
    "HAVE_LIBFIDO2": "1",
    "HAVE_QRENCODE": "1",
    "HAVE_OPENSSL": "1",
    "HAVE_P11KIT": "1",
    "HAVE_PCRE2": "1",
    "HAVE_AUDIT": "1",
    "HAVE_LIBIDN2": "1",
    "HAVE_SELINUX": "1",
    "HAVE_ACL": "1",
    "HAVE_GCRYPT": "1",
}

EXPECTED_ELF_COUNT = 154


def run(args):
    return subprocess.run(args, capture_output=True, text=True, check=False)


def main():
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} <full-systemd-deb-output-dir>", file=sys.stderr)
        return 2
    deb_dir = Path(sys.argv[1])
    errors = []
    print(f"deb_dir={deb_dir}")
    if not deb_dir.is_dir():
        print(f"ERROR: deb directory does not exist: {deb_dir}", file=sys.stderr)
        print("M2_SYSTEMD_FULL_BUILD_REGRESSION=FAIL")
        return 1

    debs = sorted(deb_dir.glob("*.deb"))
    print(f"deb_count={len(debs)}")
    if len(debs) != 27:
        errors.append(f"expected 27 .deb files, found {len(debs)}")

    packages = set()
    metadata = {}
    for deb in debs:
        r = run(["dpkg-deb", "-f", str(deb), "Package", "Depends", "Pre-Depends"])
        if r.returncode != 0:
            errors.append(f"dpkg-deb -f failed for {deb.name}: {r.stderr.strip()}")
            continue
        fields = {}
        cur = None
        for line in r.stdout.splitlines():
            if ": " in line:
                cur, val = line.split(": ", 1)
                fields[cur] = val.strip()
            elif cur and line.startswith((" ", "\t")):
                fields[cur] = fields.get(cur, "") + " " + line.strip()
        pkg = fields.get("Package", "")
        if pkg:
            packages.add(pkg)
            metadata[pkg] = (fields.get("Depends", ""), fields.get("Pre-Depends", ""))
    missing = sorted(EXPECTED_PACKAGES - packages)
    extra = sorted(packages - EXPECTED_PACKAGES)
    if missing:
        errors.append(f"missing expected packages: {missing}")
    if extra:
        errors.append(f"unexpected packages: {extra}")

    def requires(pkg, token):
        if pkg not in metadata:
            errors.append(f"missing package for dependency check: {pkg}")
            return
        deps, predeps = metadata[pkg]
        if token not in deps and token not in predeps:
            errors.append(f"{pkg} does not declare dependency on {token}")

    requires("libnss-mymachines", "systemd-container")
    requires("systemd-boot", "systemd-boot-efi")
    requires("systemd-ukify", "python3-pefile")
    for pkg, (deps, predeps) in metadata.items():
        if "gir1.2-" in deps or "libgirepository" in deps or "gir:" in deps:
            errors.append(f"GIR dependency referenced by {pkg}: {deps}")
        if "gir1.2-" in predeps or "libgirepository" in predeps:
            errors.append(f"GIR pre-dependency referenced by {pkg}: {predeps}")

    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        print("M2_SYSTEMD_FULL_BUILD_REGRESSION=FAIL")
        return 1

    with tempfile.TemporaryDirectory(prefix="m2-t60-systemd-full-check-") as td:
        root = Path(td)
        for deb in debs:
            r = run(["dpkg-deb", "-x", str(deb), str(root)])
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
                h = run(["readelf", "-h", str(p)])
                d = run(["readelf", "-d", str(p)])
                if h.returncode != 0:
                    errors.append(f"readelf -h failed for {rel}")
                    continue
                if d.returncode != 0:
                    errors.append(f"readelf -d failed for {rel}")
                m = re.search(r"^\s*Type:\s+(.+?)\s*$", h.stdout, re.M)
                typ = m.group(1) if m else "?"
                key = typ.split()[0] if typ != "?" else "?"
                types[key] = types.get(key, 0) + 1
                if "TEXTREL" in d.stdout:
                    textrel.append(rel)

        print(f"elf_files_checked={elf_count}")
        print(f"textrel_count={len(textrel)}")
        print(f"elf_types={types}")
        if elf_count != EXPECTED_ELF_COUNT:
            errors.append(f"expected {EXPECTED_ELF_COUNT} ELF files, found {elf_count}")
        for rel in textrel[:100]:
            print(f"ERROR: TEXTREL in {rel}", file=sys.stderr)
        if textrel:
            errors.append(f"TEXTREL found in {len(textrel)} ELF file(s)")
        non_dyn = {k: v for k, v in types.items() if k != "DYN"}
        if non_dyn:
            errors.append(f"non-DYN ELF types found: {non_dyn}")

        for rel in KEY_BINARIES:
            p = root / rel
            if not p.exists():
                errors.append(f"key binary missing: {rel}")
                continue
            h = run(["readelf", "-h", str(p)])
            m = re.search(r"^\s*Type:\s+(.+?)\s*$", h.stdout, re.M)
            typ = m.group(1) if m else "?"
            print(f"KEY_BINARY {rel}: Type: {typ}")
            if "DYN" not in typ or "Position-Independent Executable" not in typ:
                errors.append(f"key binary is not DYN/PIE: {rel} ({typ})")

        for rel in UEFI_FILES:
            p = root / rel
            if not p.exists():
                errors.append(f"UEFI file missing: {rel}")
                continue
            r = run(["file", "-b", str(p)])
            desc = r.stdout.strip()
            print(f"UEFI_FILE {rel}: {desc}")
            if "PE32+" not in desc or "LoongArch" not in desc:
                errors.append(f"UEFI file is not PE32+ LoongArch: {rel}: {desc}")

    config = deb_dir / "src/obj-loongarch64-linux-gnu/config.h"
    print(f"config_h={config}")
    if not config.exists():
        errors.append(f"config.h missing: {config}")
    else:
        text = config.read_text()
        for macro, expected in sorted(REQUIRED_FEATURES.items()):
            m = re.search(rf"^#define\s+{re.escape(macro)}\s+(\S+)", text, re.M)
            actual = m.group(1) if m else "<missing>"
            print(f"FEATURE {macro}={actual}")
            if actual != expected:
                errors.append(f"feature {macro}={actual}, expected {expected}")

    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        print("M2_SYSTEMD_FULL_BUILD_REGRESSION=FAIL")
        return 1
    print("M2_SYSTEMD_FULL_BUILD_REGRESSION=OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
