#!/usr/bin/env python3
"""T83: record build-dependency artifacts, apt check, and remaining blockers."""

import csv
import hashlib
import os
import re
import shutil
import subprocess
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
TARGET_STATUS = os.path.join(ROOT, "reports/work/t69-target-dpkg-status.txt")
HOST_STATUS = "/var/lib/dpkg/status"
T72_AUDIT = os.path.join(ROOT, "reports/work/t72-provenance-audit.tsv")
BUILD = os.path.join(ROOT, "data/processed/m3-t83-builddeps")
MANIFEST = os.path.join(ROOT, "reports/work/t83-builddeps-manifest.tsv")
AVAILABILITY = os.path.join(ROOT, "reports/work/t83-builddeps-availability.tsv")
BLOCKED_AFTER = os.path.join(ROOT, "reports/work/t83-blocked-after.tsv")
APT_LOG = os.path.join(ROOT, "reports/work/t83-apt-check.log")

ARTIFACTS = [
    {
        "source": "db-defaults",
        "artifact": "data/processed/m3-t83-builddeps/db-defaults/libdb-dev_5.3.21ubuntu2_loong64.deb",
        "provenance": "T83 fresh dsc build (-B, no -d)",
        "reference": "data/processed/w3-build/db-defaults/libdb-dev_5.3.21ubuntu2_loong64.deb",
        "notes": "provides libdb-dev; T62 reference exists",
    },
    {
        "source": "db-defaults",
        "artifact": "data/processed/m3-t83-builddeps/db-defaults/libdb++-dev_5.3.21ubuntu2_loong64.deb",
        "provenance": "T83 fresh dsc build (-B, no -d)",
        "reference": "data/processed/w3-build/db-defaults/libdb++-dev_5.3.21ubuntu2_loong64.deb",
        "notes": "extra package from db-defaults; not a top missing dep",
    },
    {
        "source": "triehash",
        "artifact": "data/processed/m3-t83-builddeps/triehash/triehash_0.3-3_all.deb",
        "provenance": "T83 fresh dsc build (-A, no -d)",
        "reference": "",
        "notes": "provides triehash (arch:all); no T62 reference artifact",
    },
    {
        "source": "libgpg-error",
        "artifact": "data/processed/m3-t83-builddeps/acquired/gpgrt-tools_1.47-3build2.1_loong64.deb",
        "provenance": "acquired clean T81 artifact",
        "reference": "data/processed/w3-build/libgpg-error/gpgrt-tools_1.47-3build2.1_loong64.deb",
        "notes": "already clean-built in T81; not rebuilt in T83",
    },
    {
        "source": "python-pyelftools",
        "artifact": "data/processed/m3-t83-builddeps/acquired/python3-pyelftools_0.30-1_all.deb",
        "provenance": "acquired existing T62 artifact",
        "reference": "data/processed/w3-build/python-pyelftools/python3-pyelftools_0.30-1_all.deb",
        "notes": "source preflight blocked by missing python3; not clean-rebuilt",
    },
]

# Availability rows for the top/requested blockers. Frequencies are computed
# from T69's merged_arch_only rows below.
AVAIL = [
    ("pkgconf", "pkgconf", "no source dsc", "absent; host pkgconf amd64 Multi-Arch: same; target sysroot has no pkgconf", "blocked"),
    ("libpython3-all-dev", "python3-defaults", "no source dsc", "absent; target python3 absent; host native does not satisfy target", "blocked"),
    ("python3-all-dev:any", "python3-defaults", "no source dsc", "absent; target python3 absent; host native does not satisfy target", "blocked"),
    ("libdb-dev", "db-defaults", "data/raw/w3/db-defaults", "absent; target libdb5.3-dev present; db.h/db_185.h present", "built T83"),
    ("autoconf-archive", "autoconf-archive", "no source dsc", "absent; host not installed", "blocked"),
    ("libldap2-dev", "openldap", "no source dsc", "absent", "blocked"),
    ("libkrb5-dev", "krb5", "no source dsc", "absent", "blocked"),
    ("dh-apparmor", "apparmor", "data/raw/w3/apparmor", "absent; source build is recursive-blocked (pkgconf/autoconf-archive/libpython3)", "blocked recursive"),
    ("libnghttp2-dev", "nghttp2", "no source dsc", "absent", "blocked"),
    ("systemtap-sdt-dev", "systemtap", "no source dsc", "absent", "blocked"),
    ("xsltproc", "libxslt", "no source dsc", "absent", "blocked"),
    ("triehash", "triehash", "data/raw/w3/triehash", "absent; source available", "built T83"),
    ("gpgrt-tools", "libgpg-error", "data/raw/w3/libgpg-error", "absent; source available", "acquired clean T81 artifact"),
    ("python3-pyelftools", "python-pyelftools", "data/raw/w3/python-pyelftools", "absent; source preflight missing python3", "acquired existing T62 artifact; not clean"),
    ("libsqlite3-dev", "sqlite3", "no source dsc", "absent; host libsqlite3-dev amd64 only; target sysroot lacks sqlite3.h", "blocked"),
    ("libusb-1.0-0-dev", "libusb-1.0", "no source dsc", "absent; host not installed; target sysroot lacks libusb headers", "blocked"),
]


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def fields(path):
    out = subprocess.run(["dpkg-deb", "-f", path], capture_output=True, text=True, check=True).stdout
    result = {}
    for line in out.splitlines():
        if ": " in line and not line[0].isspace():
            key, value = line.split(": ", 1)
            result[key] = value
    return result


def merged_status():
    target_text = open(TARGET_STATUS).read()
    target_names = set(re.findall(r"^Package: (.+)$", target_text, re.M))
    host_text = open(HOST_STATUS, errors="replace").read()
    kept = []
    for stanza in host_text.strip("\n").split("\n\n"):
        if not stanza.strip():
            continue
        match = re.search(r"^Package: (.+)$", stanza, re.M)
        if match and match.group(1).strip() in target_names:
            continue
        kept.append(stanza)
    return "\n\n".join(kept) + "\n\n" + target_text


def add_deb_stanza(status_text, deb_path):
    control = subprocess.run(
        ["dpkg-deb", "-f", deb_path], capture_output=True, text=True, check=True
    ).stdout.strip()
    return status_text + "\n\nStatus: install ok installed\n" + control


def missing_text(proc):
    text = (proc.stderr or proc.stdout or "").strip()
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    return lines[-1] if lines else ""


def main():
    status_text = merged_status()
    for item in ARTIFACTS:
        status_text = add_deb_stanza(status_text, os.path.join(ROOT, item["artifact"]))
    admin = tempfile.mkdtemp(prefix="t83-admin-")
    try:
        open(os.path.join(admin, "status"), "w").write(status_text)
        apt_tree = os.path.join(ROOT, "data/processed/w3-build/apt/src")
        log_lines = []
        for mode, flag in (("full", []), ("arch", ["-B"])):
            proc = subprocess.run(
                ["dpkg-checkbuilddeps", "--admindir=" + admin, "-a", "loong64",
                 "-P", "nocheck,nodoc"] + flag + ["debian/control"],
                cwd=apt_tree, capture_output=True, text=True,
            )
            log_lines.append("apt {} rc={}".format(mode, proc.returncode))
            if proc.stderr.strip():
                log_lines.append(proc.stderr.strip())
            if proc.stdout.strip():
                log_lines.append(proc.stdout.strip())
        open(APT_LOG, "w").write("\n".join(log_lines) + "\n")

        audit_rows = list(csv.DictReader(open(os.path.join(ROOT, "reports/work/t69-source-builddeps-audit.tsv")), delimiter="\t"))
        t72 = {
            row["canonical_source"]: row
            for row in csv.DictReader(open(T72_AUDIT), delimiter="\t")
        }
        blocked_rows = []
        for row in audit_rows:
            if row["merged_arch_only_ok"] != "no":
                continue
            source = row["canonical_source"]
            tree = row["source_tree"]
            proc = subprocess.run(
                ["dpkg-checkbuilddeps", "--admindir=" + admin, "-a", "loong64",
                 "-P", "nocheck,nodoc", "-B", "debian/control"],
                cwd=os.path.join(ROOT, tree), capture_output=True, text=True,
            )
            blocked_rows.append({
                "source": source,
                "version": row["canonical_version"],
                "status": "passed" if proc.returncode == 0 else "blocked",
                "missing_or_conflict": missing_text(proc),
                "packages": row["packages"],
                "T72_rules_diff": t72.get(source, {}).get("rules_diff", ""),
                "T72_local_patch_files": t72.get(source, {}).get("local_patch_files", ""),
                "patchdir": "yes" if os.path.isdir(os.path.join(ROOT, "patches", source)) else "no",
            })
        with open(BLOCKED_AFTER, "w", newline="") as handle:
            writer = csv.DictWriter(
                handle, delimiter="\t",
                fieldnames=[
                    "source", "version", "status", "missing_or_conflict", "packages",
                    "T72_rules_diff", "T72_local_patch_files", "patchdir",
                ],
            )
            writer.writeheader()
            writer.writerows(blocked_rows)

        # frequencies from T69 merged arch-only missing entries
        missing_rows = list(csv.DictReader(open(os.path.join(ROOT, "reports/work/t69-builddeps-missing.tsv")), delimiter="\t"))
        freq = {}
        for row in missing_rows:
            if row["mode"] != "merged_arch_only" or row["kind"] != "unmet_build_depends":
                continue
            for package in re.findall(
                r"([A-Za-z0-9][A-Za-z0-9+.-]*(?::[A-Za-z0-9-]+)?)(?:\s*\([^)]*\))?",
                row["entries"],
            ):
                freq[package] = freq.get(package, 0) + 1
        with open(AVAILABILITY, "w", newline="") as handle:
            writer = csv.writer(handle, delimiter="\t")
            writer.writerow(["missing_package", "frequency_original", "source_package", "source_availability", "target_status_sysroot", "decision"])
            for package, source, source_avail, target_status, decision in AVAIL:
                writer.writerow([package, freq.get(package, 0), source, source_avail, target_status, decision])

        with open(MANIFEST, "w", newline="") as handle:
            writer = csv.DictWriter(
                handle, delimiter="\t",
                fieldnames=[
                    "package", "version", "architecture", "source", "artifact",
                    "sha256", "provenance", "reference", "reference_sha256",
                    "reference_byte_identical", "notes",
                ],
            )
            writer.writeheader()
            for item in ARTIFACTS:
                artifact = os.path.join(ROOT, item["artifact"])
                f = fields(artifact)
                ref = item["reference"]
                ref_path = os.path.join(ROOT, ref) if ref else ""
                writer.writerow({
                    "package": f.get("Package", ""),
                    "version": f.get("Version", ""),
                    "architecture": f.get("Architecture", ""),
                    "source": item["source"],
                    "artifact": item["artifact"],
                    "sha256": sha256(artifact),
                    "provenance": item["provenance"],
                    "reference": ref,
                    "reference_sha256": sha256(ref_path) if ref and os.path.isfile(ref_path) else "",
                    "reference_byte_identical": (
                        "yes" if ref_path and os.path.isfile(ref_path)
                        and sha256(artifact) == sha256(ref_path) else
                        ("no" if ref_path and os.path.isfile(ref_path) else "n/a")
                    ),
                    "notes": item["notes"],
                })
        print("apt_log", open(APT_LOG).read().strip())
        print("blocked_source_rows", len(blocked_rows),
              "passed", [r["source"] for r in blocked_rows if r["status"] == "passed"])
        print("availability_rows", len(AVAIL), "manifest_rows", len(ARTIFACTS))
    finally:
        shutil.rmtree(admin)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
