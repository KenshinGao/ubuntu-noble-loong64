#!/usr/bin/env python3
"""T88: verify the python3.12 dependency-chain debs, ELF, and blockers."""

import csv
import glob
import hashlib
import io
import json
import os
import re
import struct
import subprocess
import tarfile
import tempfile
import shutil

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
TARGET_STATUS = os.path.join(ROOT, "reports/work/t69-target-dpkg-status.txt")
T83_MANIFEST = os.path.join(ROOT, "reports/work/t83-builddeps-manifest.tsv")
REPORTS = os.path.join(ROOT, "reports/work")
T86_ROOT = os.path.join(ROOT, "data/processed/m3-t86-builddeps")
BUILD_ROOT = os.path.join(ROOT, "data/processed/m3-t88-builddeps")
MANIFEST = os.path.join(REPORTS, "t88-builddeps-manifest.tsv")
SUMMARY = os.path.join(REPORTS, "t88-builddeps-summary.json")
BLOCKED_AFTER = os.path.join(REPORTS, "t88-blocked-after.tsv")
CHECK_LOG = os.path.join(REPORTS, "t88-bddep-checks.log")
ELF_TYPES = {1: "REL", 2: "EXEC", 3: "DYN", 4: "CORE"}
MACHINES = {258: "LoongArch", 62: "x86-64", 3: "Intel 80386", 40: "ARM", 183: "AArch64"}


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def fields_of(path):
    text = subprocess.run(
        ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
    ).stdout
    fields = {}
    key = None
    for line in text.splitlines():
        if line and not line[0].isspace() and ": " in line:
            key, value = line.split(": ", 1)
            fields[key] = value
        elif line.startswith(" ") and key:
            fields[key] += "\n" + line
    return fields


def scan_elf(path):
    proc = subprocess.Popen(
        ["dpkg-deb", "--fsys-tarfile", path],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    found = []
    try:
        with tarfile.open(fileobj=proc.stdout, mode="r|") as tf:
            for member in tf:
                if not member.isfile():
                    continue
                handle = tf.extractfile(member)
                header = handle.read(24) if handle else b""
                if len(header) >= 20 and header[:4] == b"\x7fELF":
                    endian = "<" if header[5] == 1 else ">"
                    machine = struct.unpack(endian + "H", header[18:20])[0]
                    etype = struct.unpack(endian + "H", header[16:18])[0]
                    found.append({
                        "file": member.name,
                        "e_machine": machine,
                        "machine": MACHINES.get(machine, str(machine)),
                        "type": ELF_TYPES.get(etype, str(etype)),
                    })
    finally:
        proc.stdout.close()
        proc.wait()
    return found


def merged_status_with_debs(debs):
    target_text = open(TARGET_STATUS).read()
    target_names = set(re.findall(r"^Package: (.+)$", target_text, re.M))
    host_text = open("/var/lib/dpkg/status", errors="replace").read()
    kept = []
    for stanza in host_text.strip("\n").split("\n\n"):
        if not stanza.strip():
            continue
        match = re.search(r"^Package: (.+)$", stanza, re.M)
        if match and match.group(1).strip() in target_names:
            continue
        kept.append(stanza)
    parts = ["\n\n".join(kept), target_text]
    t83 = list(csv.DictReader(open(T83_MANIFEST), delimiter="\t"))
    for row in t83:
        artifact = row.get("artifact", "").strip()
        if not artifact:
            continue
        path = artifact if artifact.startswith("/") else os.path.join(ROOT, artifact)
        control = subprocess.run(
            ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
        ).stdout.strip()
        parts.append("Status: install ok installed\n" + control)
    for path in sorted(debs):
        control = subprocess.run(
            ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
        ).stdout.strip()
        parts.append("Status: install ok installed\n" + control)
    return "\n\n".join(parts) + "\n"


def main():
    admin_debs = sorted(
        glob.glob(os.path.join(T86_ROOT, "*", "*.deb"))
        + glob.glob(os.path.join(BUILD_ROOT, "*", "*.deb"))
    )
    admin_debs = [p for p in admin_debs if os.path.isfile(p)]
    debs = sorted(glob.glob(os.path.join(BUILD_ROOT, "*", "*.deb")))
    debs = [p for p in debs if os.path.isfile(p)]
    admin = tempfile.mkdtemp(prefix="t88-verify-admin-")
    try:
        open(os.path.join(admin, "status"), "w").write(merged_status_with_debs(admin_debs))
        audit_rows = list(csv.DictReader(open(os.path.join(REPORTS, "t69-source-builddeps-audit.tsv")), delimiter="\t"))
        blocked_rows = []
        for row in audit_rows:
            if row["merged_arch_only_ok"] != "no":
                continue
            source = row["canonical_source"]
            proc = subprocess.run(
                ["dpkg-checkbuilddeps", "--admindir=" + admin, "-a", "loong64",
                 "-P", "nocheck,nodoc", "-B", "debian/control"],
                cwd=os.path.join(ROOT, row["source_tree"]),
                capture_output=True, text=True,
            )
            msg = (proc.stderr or proc.stdout).strip()
            blocked_rows.append({
                "source": source,
                "version": row["canonical_version"],
                "status": "passed" if proc.returncode == 0 else "blocked",
                "missing_or_conflict": msg.splitlines()[-1] if msg else "",
                "packages": row["packages"],
            })
        with open(BLOCKED_AFTER, "w", newline="") as handle:
            writer = csv.DictWriter(
                handle, delimiter="\t",
                fieldnames=["source", "version", "status", "missing_or_conflict", "packages"],
            )
            writer.writeheader()
            writer.writerows(blocked_rows)
        check_lines = ["T88 Build-Depends checks with host+T69+T83+T86+T88 temp admin"]
        for source in ["libcap-ng", "debconf", "tzdata"]:
            row = next(row for row in audit_rows if row["canonical_source"] == source)
            for label, flag in (("full", []), ("arch", ["-B"])):
                proc = subprocess.run(
                    ["dpkg-checkbuilddeps", "--admindir=" + admin, "-a", "loong64",
                     "-P", "nocheck,nodoc"] + flag + ["debian/control"],
                    cwd=os.path.join(ROOT, row["source_tree"]),
                    capture_output=True, text=True,
                )
                check_lines.append(
                    "{} {} rc={} {}".format(
                        source, label, proc.returncode,
                        (proc.stderr or proc.stdout).strip(),
                    )
                )
        open(CHECK_LOG, "w").write("\n".join(check_lines) + "\n")
        manifest = []
        total_elf = 0
        foreign_elf = 0
        for path in debs:
            fields = fields_of(path)
            source = os.path.basename(os.path.dirname(path))
            elf = scan_elf(path)
            foreign = [e for e in elf if e["e_machine"] != 258]
            total_elf += len(elf)
            foreign_elf += len(foreign)
            status_file = os.path.join(os.path.dirname(path), "t88-build-status.txt")
            status = open(status_file).read().strip() if os.path.isfile(status_file) else ""
            manifest.append({
                "source": source,
                "package": fields.get("Package", ""),
                "version": fields.get("Version", ""),
                "architecture": fields.get("Architecture", ""),
                "artifact": os.path.relpath(path, ROOT),
                "sha256": sha256(path),
                "elf_count": str(len(elf)),
                "elf_types": ",".join(sorted({e["type"] for e in elf})),
                "foreign_elf": ";".join(
                    "{}:{}".format(e["file"], e["machine"]) for e in foreign
                ),
                "build_status": status.replace("\n", "; "),
            })
        with open(MANIFEST, "w", newline="") as handle:
            writer = csv.DictWriter(
                handle, delimiter="\t",
                fieldnames=["source", "package", "version", "architecture",
                            "artifact", "sha256", "elf_count", "elf_types",
                            "foreign_elf", "build_status"],
            )
            writer.writeheader()
            writer.writerows(manifest)
        host_tool = os.path.join(T86_ROOT, "host-tools", "pkgconf", "bin", "pkgconf")
        summary = {
            "built_debs": len(debs),
            "elf_files": total_elf,
            "foreign_elf": foreign_elf,
            "host_pkgconf": {
                "path": os.path.relpath(host_tool, ROOT),
                "exists": os.path.isfile(host_tool),
                "sha256": sha256(host_tool) if os.path.isfile(host_tool) else "",
                "version": subprocess.run(
                    [host_tool, "--version"], capture_output=True, text=True
                ).stdout.strip() if os.path.isfile(host_tool) else "",
            },
            "blocked_sources_before": len(blocked_rows),
            "blocked_sources_after": sum(1 for row in blocked_rows if row["status"] == "blocked"),
            "unblocked_sources": [row["source"] for row in blocked_rows if row["status"] == "passed"],
        }
        open(SUMMARY, "w").write(json.dumps(summary, indent=2, sort_keys=True) + "\n")
        print(json.dumps(summary, indent=2, sort_keys=True))
    finally:
        shutil.rmtree(admin)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
