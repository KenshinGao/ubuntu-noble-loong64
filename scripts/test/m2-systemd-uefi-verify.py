#!/usr/bin/env python3
"""T59 verification/audit for the full non-stage1 UEFI systemd 255.4 build."""
import argparse
import hashlib
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]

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


def run(args, check=False):
    return subprocess.run(args, capture_output=True, text=True, check=check)


def sha256(path):
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def deb_field(deb, field):
    r = run(["dpkg-deb", "-f", str(deb), field])
    return r.stdout.strip() if r.returncode == 0 else ""


def count_non_dirs(deb):
    r = run(["dpkg-deb", "-c", str(deb)])
    if r.returncode != 0:
        return -1
    return sum(1 for line in r.stdout.splitlines() if line and not line.startswith("d"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("outroot", nargs="?", default=str(REPO / "data/processed/m2-t59/systemd"))
    ap.add_argument("--out-tsv", default=str(REPO / "reports/work/m2-systemd-uefi-artifacts.tsv"))
    args = ap.parse_args()

    out = Path(args.outroot)
    debs = sorted(out.glob("*.deb"))
    udebs = sorted(out.glob("*.udeb"))
    errors = []
    print(f"outroot={out}")
    print(f"deb_count={len(debs)} udeb_count={len(udebs)}")
    if len(debs) != 27:
        errors.append(f"expected 27 .deb packages, found {len(debs)}")
    if udebs:
        errors.append(f"unexpected udebs: {[d.name for d in udebs]}")

    meta = {}
    manifest_rows = []
    for deb in debs:
        pkg = deb_field(deb, "Package")
        ver = deb_field(deb, "Version")
        arch = deb_field(deb, "Architecture")
        depends = deb_field(deb, "Depends")
        predepends = deb_field(deb, "Pre-Depends")
        meta[pkg] = {
            "deb": deb,
            "version": ver,
            "arch": arch,
            "depends": depends,
            "predepends": predepends,
        }
        if "gir1.2-" in depends or "libgirepository" in depends or "gir:" in depends:
            errors.append(f"GIR dependency referenced by {pkg}: {depends}")
        if "gir1.2-" in predepends or "libgirepository" in predepends:
            errors.append(f"GIR pre-dependency referenced by {pkg}: {predepends}")
        manifest_rows.append(
            [
                deb.name,
                pkg,
                ver,
                arch,
                deb.stat().st_size,
                sha256(deb),
                count_non_dirs(deb),
                depends.replace("\n", " "),
                predepends.replace("\n", " "),
            ]
        )

    packages = set(meta)
    missing = sorted(EXPECTED_PACKAGES - packages)
    extra = sorted(packages - EXPECTED_PACKAGES)
    if missing:
        errors.append(f"missing expected packages: {missing}")
    if extra:
        errors.append(f"unexpected packages: {extra}")

    # Dependency audit for the key relationships and GIR avoidance.
    def requires(pkg, token):
        m = meta.get(pkg)
        if not m:
            errors.append(f"missing package for dependency check: {pkg}")
            return
        if token not in m["depends"] and token not in m["predepends"]:
            errors.append(f"{pkg} does not declare dependency on {token}")

    requires("libnss-mymachines", "systemd-container")
    requires("systemd-boot", "systemd-boot-efi")
    requires("systemd-ukify", "python3-pefile")
    if "systemd-container" not in packages:
        errors.append("systemd-container package missing")

    with tempfile.TemporaryDirectory(prefix="m2-t59-verify-") as td:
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
        for rel in textrel[:100]:
            print(f"ERROR: TEXTREL in {rel}", file=sys.stderr)
        if textrel:
            errors.append(f"TEXTREL found in {len(textrel)} ELF file(s)")
        if elf_count == 0:
            errors.append("no ELF files found")
        # T52/T56 PIE regression: all ELF in this build must be DYN/PIE.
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

    config = out / "src/obj-loongarch64-linux-gnu/config.h"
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

    cols = [
        "deb_file",
        "package",
        "version",
        "arch",
        "size_bytes",
        "sha256",
        "file_count",
        "depends",
        "pre_depends",
    ]
    tsv = Path(args.out_tsv)
    tsv.parent.mkdir(parents=True, exist_ok=True)
    with tsv.open("w") as f:
        f.write("\t".join(cols) + "\n")
        for row in manifest_rows:
            f.write("\t".join(str(x) for x in row) + "\n")
    print(f"manifest={tsv}")

    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        print("M2_SYSTEMD_UEFI_VERIFY=FAIL")
        return 1
    print("M2_SYSTEMD_UEFI_VERIFY=OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
