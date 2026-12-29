#!/usr/bin/env python3
"""T69: audit ELF architecture/content of all 140 T62 closure debs."""

import csv
import json
import os
import struct
import subprocess
import tarfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
PROVENANCE = os.path.join(ROOT, "reports/work/m3-repo-provenance.tsv")
OUT_TSV = os.path.join(ROOT, "reports/work/t69-closure-elf-audit.tsv")
FOREIGN_TSV = os.path.join(ROOT, "reports/work/t69-closure-elf-foreign.tsv")
SUMMARY = os.path.join(ROOT, "reports/work/t69-closure-elf-audit-summary.json")
MACHINES = {258: "LoongArch", 62: "x86-64", 3: "Intel 80386", 40: "ARM", 183: "AArch64"}
ELF_TYPES = {1: "REL", 2: "EXEC", 3: "DYN", 4: "CORE"}


def scan(deb_path):
    proc = subprocess.Popen(
        ["dpkg-deb", "--fsys-tarfile", deb_path],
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
                    found.append(
                        {
                            "file": member.name,
                            "machine": MACHINES.get(machine, str(machine)),
                            "e_machine": machine,
                            "type": ELF_TYPES.get(etype, str(etype)),
                        }
                    )
    finally:
        proc.stdout.close()
        proc.wait()
    return found


def main():
    provenance = list(csv.DictReader(open(PROVENANCE), delimiter="\t"))
    rows = []
    foreign_rows = []
    pkg_with_elf = 0
    pkg_with_foreign = 0
    foreign_pkgs = []
    for row in provenance:
        found = scan(os.path.join(ROOT, row["deb_path"]))
        if found:
            pkg_with_elf += 1
        has_foreign = any(item["e_machine"] != 258 for item in found)
        if has_foreign:
            pkg_with_foreign += 1
            foreign_pkgs.append(
                {
                    "package": row["package"],
                    "version": row["version"],
                    "architecture": row["architecture"],
                    "category": row["category"],
                }
            )
        for item in found:
            out = {
                "package": row["package"],
                "version": row["version"],
                "architecture": row["architecture"],
                "category": row["category"],
                "file": item["file"],
                "machine": item["machine"],
                "e_machine": item["e_machine"],
                "elf_type": item["type"],
                "is_loongarch": "yes" if item["e_machine"] == 258 else "no",
            }
            rows.append(out)
            if item["e_machine"] != 258:
                foreign_rows.append(out)
    fields = [
        "package",
        "version",
        "architecture",
        "category",
        "file",
        "machine",
        "e_machine",
        "elf_type",
        "is_loongarch",
    ]
    for path, data in [(OUT_TSV, rows), (FOREIGN_TSV, foreign_rows)]:
        with open(path, "w", newline="") as handle:
            writer = csv.DictWriter(handle, delimiter="\t", fieldnames=fields)
            writer.writeheader()
            writer.writerows(data)
    summary = {
        "debs": len(provenance),
        "elf_files": len(rows),
        "packages_with_elf": pkg_with_elf,
        "packages_with_non_loongarch_elf": pkg_with_foreign,
        "foreign_packages": foreign_pkgs,
    }
    with open(SUMMARY, "w") as handle:
        json.dump(summary, handle, indent=2, sort_keys=True)
    print(json.dumps(summary, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
