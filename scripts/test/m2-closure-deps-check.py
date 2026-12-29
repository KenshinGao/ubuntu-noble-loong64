#!/usr/bin/env python3
"""Verify the T41 closure helper overlay and write its manifest.

Checks against data/processed/rootfs-w3-m2-closure:
  * every ELF file from the overlay debs has all NEEDED shared libraries and
    its PT_INTERP present in the staging rootfs;
  * Depends/Pre-Depends of every overlay package are satisfied by packages in
    base rootfs-w3-m2 (old staging list + W3 base packages + cross runtime
    inputs) plus the T41 overlay packages / Provides.

Writes reports/work/m2-closure-deps-manifest.tsv.
"""
from __future__ import annotations

import glob
import hashlib
import io
import os
import re
import subprocess
import sys
import tarfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
ROOTFS = REPO / "data/processed/rootfs-w3-m2-closure"
OLD_ROOTFS = REPO / "data/processed/rootfs-w3-m2"
W3 = REPO / "data/processed/w3-build"
MANIFEST = REPO / "reports/work/m2-closure-deps-manifest.tsv"

STAGED_PATTERNS = [
    "shadow/passwd_*.deb",
    "pam/libpam0g_*.deb",
    "pam/libpam-modules_*.deb",
    "pam/libpam-modules-bin_*.deb",
    "audit/libaudit1_*.deb",
    "audit/libaudit-common_*.deb",
    "libcap-ng/libcap-ng0_*.deb",
    "perl/perl-base_*.deb",
    "debconf/debconf_*.deb",
    "sensible-utils/sensible-utils_*.deb",
    "sysvinit/sysvinit-utils_*.deb",
]
AUX_PATTERNS = [
    "shadow/login_*.deb", "shadow/uidmap_*.deb",
    "shadow/libsubid4_*.deb", "shadow/libsubid-dev_*.deb",
    "perl/perl_5*.deb", "perl/libperl5.38t64_*.deb",
    "perl/perl-debug_*.deb", "perl/libperl-dev_*.deb",
    "debconf/debconf-i18n_*.deb", "debconf/debconf-utils_*.deb",
    "debconf/python3-debconf_*.deb", "debconf/debconf-doc_*.deb",
]
GROUPS = {
    "passwd": "passwd",
    "libpam0g": "pam", "libpam-modules": "pam", "libpam-modules-bin": "pam",
    "libaudit1": "audit", "libaudit-common": "audit", "libcap-ng0": "audit",
    "perl-base": "perl", "debconf": "debconf",
    "sensible-utils": "sensible-utils", "sysvinit-utils": "sysvinit",
}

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


def one(pat: str) -> Path:
    ms = sorted(glob.glob(str(W3 / pat)))
    if len(ms) != 1:
        raise SystemExit(f"expected one deb for {pat}, got {ms}")
    return Path(ms[0])


def field(deb: Path, name: str) -> str:
    out = subprocess.run(["dpkg-deb", "-f", str(deb), name],
                         capture_output=True, text=True)
    return out.stdout.strip() if out.returncode == 0 else ""


def meta(deb: Path) -> dict[str, str]:
    return {
        "pkg": field(deb, "Package"), "ver": field(deb, "Version"),
        "arch": field(deb, "Architecture"), "depends": field(deb, "Depends"),
        "pre": field(deb, "Pre-Depends"), "provides": field(deb, "Provides"),
    }


def sha256(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def dep_groups(text: str) -> list[list[str]]:
    groups = []
    for part in text.split(","):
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


def main() -> int:
    staged = [one(p) for p in STAGED_PATTERNS]
    metas = {m["pkg"]: m for m in (meta(d) for d in staged)}
    by_pkg = {meta(d)["pkg"]: d for d in staged}

    listed = []
    for line in (ROOTFS / "etc/m2-closure-staging-packages.txt").read_text().splitlines():
        if line and not line.startswith("#"):
            listed.append(line.split()[0])
    if set(listed) != set(metas):
        raise SystemExit(f"closure staging list mismatch: {sorted(set(listed) ^ set(metas))}")

    present = set(BASE_PACKAGES) | set(metas)
    for line in (OLD_ROOTFS / "etc/m2-chrony-staging-packages.txt").read_text().splitlines():
        if line and not line.startswith("#"):
            present.add(line.split()[0])
    for line in (OLD_ROOTFS / "etc/w3-bootstrap-inputs.txt").read_text().splitlines():
        if line and not line.startswith("#"):
            present.add(line.split()[0])
    provided = {"awk"}  # mawk in the base rootfs
    for m in metas.values():
        for g in dep_groups(m["provides"]):
            provided.update(g)

    rows = []
    gaps = {}
    for pkg in sorted(metas):
        m = metas[pkg]
        unmet = []
        for txt in (m["depends"], m["pre"]):
            for alts in dep_groups(txt):
                if not any(a in present or a in provided for a in alts):
                    unmet.append(" | ".join(alts))
        gaps[pkg] = unmet
        rows.append({
            "group": GROUPS.get(pkg, "overlay"), "package": pkg,
            "version": m["ver"], "architecture": m["arch"],
            "status": "in-rootfs-w3-m2-closure",
            "deb": str(by_pkg[pkg].relative_to(REPO)), "sha256": sha256(by_pkg[pkg]),
            "depends": m["depends"], "pre_depends": m["pre"],
            "missing_depends": "; ".join(unmet), "notes": "",
        })

    # Auxiliary outputs built but intentionally not staged.
    for pat in AUX_PATTERNS:
        for p in sorted(glob.glob(str(W3 / pat))):
            deb = Path(p)
            m = meta(deb)
            rows.append({
                "group": "aux", "package": m["pkg"], "version": m["ver"],
                "architecture": m["arch"], "status": "built-not-in-rootfs",
                "deb": str(deb.relative_to(REPO)), "sha256": sha256(deb),
                "depends": m["depends"], "pre_depends": m["pre"],
                "missing_depends": "", "notes": "optional/auxiliary build output",
            })

    remaining = [
        ("libpam-runtime", "1.5.3-5ubuntu5.7", "loong64", "not-built",
         "not built in the W3 pam stage-1 build; not a declared dependency of "
         "passwd. /etc/pam.d/passwd includes common-password, which "
         "libpam-runtime provides, so actual PAM password changes need it; "
         "chrony/adduser/useradd and --help do not."),
        ("perl-modules-5.38", "5.38.2-3.2ubuntu0.9", "all", "not-built",
         "arch-all package skipped by W3_ARCH_ONLY for the perl build; not "
         "needed by perl-base or the closure helpers."),
        ("systemd", "255.4-1ubuntu8.19", "loong64", "not-integrated",
         "rootfs boots the static test init; chrony.service units not "
         "exercised; real dpkg install/service test in a dedicated VM and "
         "systemd integration remain."),
    ]
    for pkg, ver, arch, status, note in remaining:
        rows.append({
            "group": "remaining", "package": pkg, "version": ver,
            "architecture": arch, "status": status, "deb": "", "sha256": "",
            "depends": "", "pre_depends": "", "missing_depends": "",
            "notes": note,
        })

    basenames: set[str] = set()
    for _, dirnames, filenames in os.walk(ROOTFS):
        basenames.update(dirnames)
        basenames.update(filenames)
    elf_count = 0
    missing_libs: set[str] = set()
    missing_interp: set[str] = set()
    elf_gaps = []
    for deb in staged:
        data = subprocess.check_output(["dpkg-deb", "--fsys-tarfile", str(deb)])
        with tarfile.open(fileobj=io.BytesIO(data)) as tf:
            for m in tf.getmembers():
                if not m.isfile():
                    continue
                name = m.name
                while name.startswith("./"):
                    name = name[2:]
                path = ROOTFS / name
                try:
                    with path.open("rb") as f:
                        magic = f.read(4)
                except OSError:
                    continue
                if magic != b"\x7fELF":
                    continue
                elf_count += 1
                d = subprocess.check_output(["readelf", "-d", str(path)], text=True)
                need = re.findall(r"Shared library: \[([^\]]+)\]", d)
                bad = [n for n in need if n not in basenames]
                if bad:
                    elf_gaps.append(f"{name}: {', '.join(bad)}")
                    missing_libs.update(bad)
                l = subprocess.check_output(["readelf", "-l", str(path)], text=True)
                mm = re.search(r"Requesting program interpreter: ([^\]]+)\]", l)
                if mm and os.path.basename(mm.group(1)) not in basenames:
                    missing_interp.add(mm.group(1))

    columns = ["group", "package", "version", "architecture", "status", "deb",
               "sha256", "depends", "pre_depends", "missing_depends", "notes"]
    MANIFEST.parent.mkdir(parents=True, exist_ok=True)
    with MANIFEST.open("w") as f:
        f.write("\t".join(columns) + "\n")
        for r in rows:
            f.write("\t".join(r[c].replace("\t", " ") for c in columns) + "\n")

    print(f"rootfs: {ROOTFS}")
    print(f"overlay_packages: {len(staged)}")
    print(f"elf_files_checked: {elf_count}")
    print(f"missing_elf_libs: {len(missing_libs)} {sorted(missing_libs)}")
    print(f"missing_interpreter: {len(missing_interp)} {sorted(missing_interp)}")
    for line in elf_gaps:
        print("ELF_GAP " + line)
    print("package_dependency_gaps:")
    any_gap = False
    for pkg in sorted(gaps):
        if gaps[pkg]:
            any_gap = True
            print(f"  {pkg}: {'; '.join(gaps[pkg])}")
    if not any_gap:
        print("  (none)")
    print(f"manifest: {MANIFEST.relative_to(REPO)}")
    if any_gap or missing_libs or missing_interp:
        print("CLOSURE_DEPS_CHECK=INCOMPLETE")
        return 1
    print("CLOSURE_DEPS_CHECK=OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
