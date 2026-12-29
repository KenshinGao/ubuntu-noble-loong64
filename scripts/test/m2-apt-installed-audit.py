#!/usr/bin/env python3
"""Audit the installed M2 apt/gpgv staging rootfs (read-only).

Checks the real /var/lib/dpkg/status against the manifest, then scans every
ELF file shipped by the manifest packages and verifies that all NEEDED
sonames are provided by files of the same installed package set.  This is a
stronger shlib-closure check than dpkg's declared dependencies alone.
"""
import csv
import datetime
import os
import subprocess
import sys
from collections import defaultdict

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MANIFEST = os.environ.get(
    "M2_APT_MANIFEST", os.path.join(REPO, "reports/work/m2-apt-install-manifest.csv")
)
ROOTFS = os.environ.get(
    "M2_APT_ROOTFS", os.path.join(REPO, "data/processed/m2-apt-rootfs")
)
STATUS = os.path.join(ROOTFS, "var/lib/dpkg/status")
OUT = os.environ.get(
    "M2_APT_AUDIT_OUT", os.path.join(REPO, "reports/work/m2-apt-installed-audit.log")
)


def parse_status(path):
    packages = {}
    with open(path, encoding="utf-8", errors="replace") as fh:
        data = fh.read()
    for block in data.split("\n\n"):
        if not block.strip():
            continue
        fields = {}
        key = None
        for line in block.splitlines():
            if line[:1] in (" ", "\t") and key is not None:
                fields[key] += "\n" + line
                continue
            if ":" in line:
                key, value = line.split(":", 1)
                fields[key] = value.strip()
        if "Package" in fields:
            packages[fields["Package"]] = fields
    return packages


def deb_files(path):
    out = subprocess.run(["dpkg-deb", "-c", path], capture_output=True, text=True).stdout
    files = []
    for line in out.splitlines():
        parts = line.split(maxsplit=5)
        if len(parts) < 6:
            continue
        rel = parts[5].split(" -> ")[0].split(" link to ")[0]
        if rel.startswith("./"):
            rel = rel[2:]
        files.append(rel)
    return files


def is_elf(path):
    try:
        with open(path, "rb") as fh:
            return fh.read(4) == b"\x7fELF"
    except OSError:
        return False


def needed_libs(path):
    out = subprocess.run(["readelf", "-d", path], capture_output=True, text=True).stdout
    result = []
    for line in out.splitlines():
        if "(NEEDED)" in line and "[" in line and "]" in line:
            result.append(line.split("[", 1)[1].split("]", 1)[0])
    return result


def main():
    with open(MANIFEST, newline="", encoding="utf-8") as fh:
        rows = list(csv.DictReader(fh))
    expected = {r["package"]: r for r in rows}
    installed = parse_status(STATUS)

    problems = []
    missing_pkgs = sorted(set(expected) - set(installed))
    extra_pkgs = sorted(set(installed) - set(expected))
    bad_status = []
    bad_version = []
    for pkg, row in sorted(expected.items()):
        st = installed.get(pkg)
        if not st:
            continue
        if st.get("Status") != "install ok installed":
            bad_status.append((pkg, st.get("Status")))
        if st.get("Version") != row["version"]:
            bad_version.append((pkg, row["version"], st.get("Version")))

    if missing_pkgs:
        problems.append("missing packages: %d" % len(missing_pkgs))
    if extra_pkgs:
        problems.append("unexpected extra installed packages: %d" % len(extra_pkgs))
    if bad_status:
        problems.append("non-installed package statuses: %d" % len(bad_status))
    if bad_version:
        problems.append("version mismatches: %d" % len(bad_version))

    file_map = {}
    for row in rows:
        deb = os.path.join(REPO, row["deb_path"])
        for rel in deb_files(deb):
            file_map[rel] = row["package"]

    coverage = defaultdict(set)
    missing_files = []
    for rel, pkg in file_map.items():
        full = os.path.join(ROOTFS, rel)
        if os.path.exists(full):
            coverage[os.path.basename(rel)].add(pkg)
        else:
            missing_files.append((pkg, rel))

    unresolved = defaultdict(set)
    elf_files = 0
    elf_by_pkg = defaultdict(int)
    for rel, pkg in sorted(file_map.items()):
        full = os.path.join(ROOTFS, rel)
        # Do not follow symlink entries: an absolute symlink such as
        # sbin/ip -> /bin/ip would otherwise be resolved by the host kernel
        # against the host rootfs (x86) instead of this target rootfs.  The
        # real target files are present in the package file lists and are
        # scanned under their own paths.
        if os.path.islink(full):
            continue
        if not os.path.isfile(full) or not is_elf(full):
            continue
        elf_files += 1
        elf_by_pkg[pkg] += 1
        for soname in needed_libs(full):
            if soname not in coverage:
                unresolved[soname].add((pkg, rel))

    if unresolved:
        problems.append("unresolved NEEDED sonames: %d" % len(unresolved))

    with open(OUT, "w", encoding="utf-8") as fh:
        w = fh.write
        w("# M2 apt/gpgv installed-rootfs audit\n")
        w("date: %s\n" % datetime.datetime.now().astimezone().isoformat())
        w("rootfs: %s\n" % os.path.relpath(ROOTFS, REPO))
        w("manifest: %s\n" % os.path.relpath(MANIFEST, REPO))
        w("status_bytes: %d\n" % os.path.getsize(STATUS))
        w("manifest_packages: %d\n" % len(expected))
        w("installed_packages_in_status: %d\n" % len(installed))
        w("\n## dpkg database\n")
        w("missing_packages: %d %s\n" % (len(missing_pkgs), missing_pkgs))
        w("extra_installed_packages: %d %s\n" % (len(extra_pkgs), extra_pkgs))
        w("non_installed_statuses: %d %s\n" % (len(bad_status), bad_status))
        w("version_mismatches: %d %s\n" % (len(bad_version), bad_version))
        w("\n## package file set\n")
        w("manifest_package_files: %d\n" % len(file_map))
        w("existing_manifest_package_files: %d\n" % sum(1 for r in file_map if os.path.exists(os.path.join(ROOTFS, r))))
        w("missing_manifest_package_files: %d\n" % len(missing_files))
        for pkg, rel in missing_files[:40]:
            w("  MISSING_FILE %s %s\n" % (pkg, rel))
        w("\n## ELF NEEDED closure\n")
        w("elf_files_scanned: %d\n" % elf_files)
        w("covered_sonames: %d\n" % len(coverage))
        w("unresolved_needed_sonames: %d\n" % len(unresolved))
        for soname, users in sorted(unresolved.items()):
            w("  UNRESOLVED %s <- %s\n" % (soname, sorted(users)[:8]))
        w("\n## key package versions\n")
        for pkg in ("dpkg", "libc6", "gcc-14-base", "libgcc-s1", "libstdc++6",
                    "gpgv", "ubuntu-keyring", "libapt-pkg6.0t64", "apt", "apt-utils",
                    "libapt-pkg-dev", "libgnutls30t64", "libsystemd0"):
            if pkg in installed:
                w("%s: %s (%s)\n" % (pkg, installed[pkg].get("Version"), installed[pkg].get("Architecture")))
        w("\n## result\n")
        if problems:
            for p in problems:
                w("PROBLEM: %s\n" % p)
            w("result: FAIL\n")
        else:
            w("result: PASS\n")
    print("wrote", os.path.relpath(OUT, REPO))
    print("manifest_packages", len(expected), "installed", len(installed),
          "elf_files", elf_files, "unresolved", len(unresolved), "problems", len(problems))
    if problems:
        for p in problems:
            print("PROBLEM", p)
        return 1
    print("result PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
