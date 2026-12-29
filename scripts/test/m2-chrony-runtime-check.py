#!/usr/bin/env python3
"""Generate the M2 chrony runtime closure manifest and check the staging rootfs.

Checks:
  1. every ELF file from the staged debs has all NEEDED shared libraries
     present in data/processed/rootfs-w3-m2 (and its PT_INTERP exists);
  2. package-level Depends/Pre-Depends of every staged package are satisfied
     by package names present in the staging rootfs (base W3 runtime packages
     plus the M2 staged packages), reporting unmet dependencies;
  3. writes reports/work/m2-chrony-runtime-manifest.tsv including the
     packages that are still missing for a complete `dpkg -i` of chrony and
     for the full service/runtime.

This is an offline bookkeeping check; the QEMU runtime test is
scripts/test/qemu-m2-chrony.sh.
"""
from __future__ import annotations

import glob
import io
import os
import re
import subprocess
import sys
import tarfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
ROOTFS = REPO / "data/processed/rootfs-w3-m2"
W3 = REPO / "data/processed/w3-build"
MANIFEST = REPO / "reports/work/m2-chrony-runtime-manifest.tsv"

STAGED_PATTERNS = [
    "chrony/chrony_*.deb",
    "gnutls28/libgnutls30t64_*.deb",
    "gnutls28/libgnutls-dane0t64_*.deb",
    "nettle/libnettle8t64_*.deb",
    "nettle/libhogweed6t64_*.deb",
    "libunistring/libunistring5_*.deb",
    "libidn2/libidn2-0_*.deb",
    "libtasn1-6/libtasn1-6_*.deb",
    "p11-kit/libp11-kit0_*.deb",
    "unbound/libunbound8_*.deb",
    "libffi/libffi8_*.deb",
    "libedit/libedit2_*.deb",
    "libcap2/libcap2_*.deb",
    "libcap2/libcap2-bin_*.deb",
    "libbsd/libbsd0_*.deb",
    "libmd/libmd0_*.deb",
    "xxhash/libxxhash0_*.deb",
    "libevent/libevent-2.1-7t64_*.deb",
    "openssl/libssl3t64_*.deb",
    "libzstd/libzstd1_*.deb",
    "lz4/liblz4-1_*.deb",
    "xz-utils/liblzma5_*.deb",
    "bzip2/libbz2-1.0_*.deb",
    "adduser/adduser_*.deb",
    "ucf/ucf_*.deb",
    "init-system-helpers/init-system-helpers_*.deb",
    "tzdata/tzdata_*.deb",
    "tzdata/tzdata-legacy_*.deb",
    "iproute2/iproute2_*.deb",
    "libmnl/libmnl0_*.deb",
    "db5.3/libdb5.3t64_*.deb",
]

# Staged debs that come from W2 or the libseccomp build instead of w3-build.
EXTRA_STAGED_DEBS = [
    "data/processed/w2-build/target-libs/gmp/libgmp10_*.deb",
    "data/processed/w2-build/target-libs/zlib/zlib1g_*.deb",
    "data/processed/libseccomp-build/libseccomp2_*.deb",
]

AUX_PATTERNS = [
    "w3-build/init-system-helpers/init_1.66ubuntu1_loong64.deb",
    "w3-build/iproute2/iproute2-doc_*.deb",
    "w3-build/tzdata/tzdata-icu_*.deb",
    "w3-build/libmnl/libmnl-dev_*.deb",
]

HELPER_PKGS = {
    "adduser", "ucf", "init-system-helpers", "tzdata", "tzdata-legacy",
    "iproute2", "libmnl0", "libdb5.3t64",
}
HELPER_LIBS = {"libmnl0", "libdb5.3t64"}

# Packages present in the base runtime rootfs-w3-boot (from
# scripts/bootstrap/assemble-w3-rootfs.sh) or in the libseccomp build.
BASE_PACKAGES = {
    "base-files", "base-passwd", "dash", "bash", "coreutils", "dpkg",
    "diffutils", "findutils", "debianutils", "hostname", "mawk", "grep",
    "gzip", "sed", "tar", "ncurses-base", "ncurses-bin", "libtinfo6",
    "libncursesw6", "libncurses6", "libacl1", "libattr1", "libbz2-1.0",
    "bzip2", "attr", "acl", "libcap2", "libcap2-bin", "libcrypt1", "libmd0",
    "libselinux1", "libsepol2", "libzstd1", "libpcre2-8-0", "liblzma5",
    "xz-utils", "libc6", "libc-bin", "libgmp10", "libmpfr6", "libmpc3",
    "libisl23", "zlib1g", "libcap2-bin", "libseccomp2",
}

# Virtual packages provided by base packages (for dependency resolution).
PROVIDES = {"mawk": {"awk"}}


def run(cmd: list[str]) -> str:
    return subprocess.check_output(cmd, text=True)


def field(deb: Path, name: str) -> str:
    out = subprocess.run(["dpkg-deb", "-f", str(deb), name],
                         capture_output=True, text=True)
    return out.stdout.strip() if out.returncode == 0 else ""


def meta(deb: Path) -> dict[str, str]:
    return {
        "pkg": field(deb, "Package"),
        "ver": field(deb, "Version"),
        "arch": field(deb, "Architecture"),
        "depends": field(deb, "Depends"),
        "pre": field(deb, "Pre-Depends"),
    }


def sha256(path: Path) -> str:
    import hashlib
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def one(pattern: str) -> Path:
    matches = sorted(glob.glob(pattern))
    if len(matches) != 1:
        raise SystemExit(f"expected exactly one deb for {pattern}, got {matches}")
    return Path(matches[0])


def dep_groups(text: str) -> list[list[str]]:
    groups: list[list[str]] = []
    for part in text.split(","):
        part = part.strip()
        if not part:
            continue
        alts: list[str] = []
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


def member_paths(deb: Path):
    data = subprocess.check_output(["dpkg-deb", "--fsys-tarfile", str(deb)])
    with tarfile.open(fileobj=io.BytesIO(data)) as tf:
        for m in tf.getmembers():
            name = m.name
            while name.startswith("./"):
                name = name[2:]
            if name:
                yield m, name


def main() -> int:
    staged = [one(str(W3 / p)) for p in STAGED_PATTERNS]
    staged += [one(str(REPO / p)) for p in EXTRA_STAGED_DEBS]
    metas = {m["pkg"]: m for m in (meta(d) for d in staged)}
    by_pkg = {meta(d)["pkg"]: d for d in staged}

    # Cross-check with the package list recorded in the staging rootfs.
    list_file = ROOTFS / "etc/m2-chrony-staging-packages.txt"
    listed = []
    for line in list_file.read_text().splitlines():
        if line.startswith("#") or not line.strip():
            continue
        listed.append(line.split()[0])
    if set(listed) != set(metas):
        raise SystemExit(f"staging list mismatch: {sorted(set(listed) ^ set(metas))}")

    present = set(metas) | BASE_PACKAGES
    provided_names: set[str] = set()
    for names in PROVIDES.values():
        provided_names.update(names)
    for m in metas.values():
        p = field(by_pkg[m["pkg"]], "Provides")
        for item in dep_groups(p):
            provided_names.update(item)

    rows: list[dict[str, str]] = []
    missing_deps: dict[str, list[str]] = {}
    for pkg in sorted(metas):
        m = metas[pkg]
        unmet: list[str] = []
        for txt in (m["depends"], m["pre"]):
            for alts in dep_groups(txt):
                if not any(a in present or a in provided_names for a in alts):
                    unmet.append(" | ".join(alts))
        missing_deps[pkg] = unmet
        if pkg == "chrony":
            group = "chrony"
        elif pkg in HELPER_LIBS:
            group = "helper-lib"
        elif pkg in HELPER_PKGS:
            group = "helper"
        else:
            group = "runtime-lib"
        rows.append({
            "group": group, "package": pkg, "version": m["ver"],
            "architecture": m["arch"], "status": "in-rootfs-w3-m2",
            "deb": str(by_pkg[pkg].relative_to(REPO)),
            "sha256": sha256(by_pkg[pkg]),
            "depends": m["depends"], "pre_depends": m["pre"],
            "missing_depends": "; ".join(unmet),
            "notes": "",
        })

    # Optional helper outputs that were built but intentionally not staged.
    for pat in AUX_PATTERNS:
        for p in sorted(glob.glob(str(REPO / "data/processed" / pat))):
            deb = Path(p)
            m = meta(deb)
            rows.append({
                "group": "helper-aux", "package": m["pkg"], "version": m["ver"],
                "architecture": m["arch"], "status": "built-not-in-rootfs",
                "deb": str(deb.relative_to(REPO)), "sha256": sha256(deb),
                "depends": m["depends"], "pre_depends": m["pre"],
                "missing_depends": "", "notes": "optional/auxiliary build output",
            })

    # Missing runtime pieces for a complete dpkg -i and full service.
    missing_rows = [
        ("passwd (shadow)", "1:4.13+dfsg1-4ubuntu3.4", "loong64",
         "shadow source fetched (data/raw/w3/shadow) but not built",
         "adduser Depends: passwd; provides useradd/groupadd/passwd used by "
         "adduser to create the _chrony account in chrony postinst"),
        ("perl-base (perl)", "5.38.2-3.2ubuntu0.9", "loong64",
         "perl source fetched (data/raw/w3/perl) but not built",
         "provides /usr/bin/perl; shebang interpreter for adduser, ucfq, "
         "update-rc.d, deb-systemd-helper, deb-systemd-invoke (all invoked "
         "by chrony postinst/helper scripts); no declared dependency in the "
         "built helper control files"),
        ("debconf", "1.5.86ubuntu1", "all",
         "debconf source fetched (data/raw/w3/debconf) but not built",
         "Provides debconf-2.0; Depends of tzdata, ucf and iproute2 "
         "(debconf (>= 0.5) | debconf-2.0)"),
        ("sensible-utils", "(not fetched)", "all",
         "source not fetched/built",
         "ucf Depends: sensible-utils"),
        ("sysvinit-utils", "3.08-6ubuntu3", "loong64",
         "source not fetched/built",
         "provides /usr/lib/lsb/init-functions (and lsb-base 11.6 depends on "
         "it); sourced by /etc/init.d/chrony for the service script"),
        ("systemd", "255.4-1ubuntu8.19", "loong64",
         "only seccomp-stage systemd debs built (19), not integrated into "
         "this rootfs; rootfs boots the static test init",
         "chrony.service/chrony-wait.service/chrony-dnssrv@ units are in "
         "the chrony package; full systemd-managed service is not available; "
         "kmod/dbus bootstrap crops remain"),
    ]
    for pkg, ver, arch, where, note in missing_rows:
        rows.append({
            "group": "missing", "package": pkg, "version": ver,
            "architecture": arch, "status": "missing",
            "deb": where, "sha256": "", "depends": "", "pre_depends": "",
            "missing_depends": "", "notes": note,
        })

    # ELF NEEDED / interpreter check against the staging rootfs.
    basenames: set[str] = set()
    for dirpath, dirnames, filenames in os.walk(ROOTFS):
        basenames.update(dirnames)
        basenames.update(filenames)
    elf_count = 0
    missing_libs: set[str] = set()
    elfs_with_missing: list[str] = []
    interp_missing: set[str] = set()
    for deb in staged:
        for mem, name in member_paths(deb):
            if not mem.isfile():
                continue
            path = ROOTFS / name
            try:
                with path.open("rb") as f:
                    magic = f.read(4)
            except OSError:
                continue
            if magic != b"\x7fELF":
                continue
            elf_count += 1
            out = run(["readelf", "-d", str(path)])
            needed = re.findall(r"Shared library: \[([^\]]+)\]", out)
            bad = [n for n in needed if n not in basenames]
            if bad:
                elfs_with_missing.append(f"{name}: {', '.join(bad)}")
                missing_libs.update(bad)
            iout = run(["readelf", "-l", str(path)])
            m = re.search(r"Requesting program interpreter: ([^\]]+)\]", iout)
            if m:
                interp = os.path.basename(m.group(1))
                if interp not in basenames:
                    interp_missing.add(m.group(1))

    columns = ["group", "package", "version", "architecture", "status", "deb",
               "sha256", "depends", "pre_depends", "missing_depends", "notes"]
    MANIFEST.parent.mkdir(parents=True, exist_ok=True)
    with MANIFEST.open("w") as f:
        f.write("\t".join(columns) + "\n")
        for r in rows:
            f.write("\t".join(r[c].replace("\t", " ") for c in columns) + "\n")

    print(f"rootfs: {ROOTFS}")
    print(f"staged_debs: {len(staged)}")
    print(f"staged_packages: {', '.join(sorted(metas))}")
    print(f"elf_files_checked: {elf_count}")
    print(f"missing_elf_libs: {len(missing_libs)} {sorted(missing_libs)}")
    print(f"missing_interpreter: {len(interp_missing)} {sorted(interp_missing)}")
    if elfs_with_missing:
        for line in elfs_with_missing:
            print("ELF_GAP " + line)
    print("package_dependency_gaps:")
    gaps = False
    for pkg in sorted(missing_deps):
        if missing_deps[pkg]:
            gaps = True
            print(f"  {pkg}: {'; '.join(missing_deps[pkg])}")
    if not gaps:
        print("  (none)")
    print(f"manifest: {MANIFEST.relative_to(REPO)}")
    if missing_libs or interp_missing or gaps:
        print("CLOSURE_CHECK=INCOMPLETE")
        return 1
    print("CLOSURE_CHECK=OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
