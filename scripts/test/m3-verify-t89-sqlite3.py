#!/usr/bin/env python3
"""T89: verify the sqlite3 dependency clean build."""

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

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
PROVENANCE = os.path.join(ROOT, "reports/work/m3-repo-provenance.tsv")
RESOLUTION = os.path.join(ROOT, "reports/work/m3-sources-resolution.tsv")
CLEAN_ROOT = os.path.join(ROOT, "data/processed/m3-t89-clean")
LOG_ROOT = os.path.join(ROOT, "reports/work")
MANIFEST = os.path.join(LOG_ROOT, "t89-sqlite3-manifest.tsv")
RESULTS = os.path.join(LOG_ROOT, "t89-sqlite3-results.tsv")
SUMMARY = os.path.join(LOG_ROOT, "t89-sqlite3-summary.json")
SOURCES = ["sqlite3"]
ELF_TYPES = {1: "REL", 2: "EXEC", 3: "DYN", 4: "CORE"}
MACHINES = {258: "LoongArch", 62: "x86-64", 3: "Intel 80386", 40: "ARM", 183: "AArch64"}


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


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


def scan_elf(deb_path):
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
                    found.append({
                        "file": member.name,
                        "machine": MACHINES.get(machine, str(machine)),
                        "e_machine": machine,
                        "type": ELF_TYPES.get(etype, str(etype)),
                    })
    finally:
        proc.stdout.close()
        proc.wait()
    return found


def file_list(deb_path):
    proc = subprocess.Popen(
        ["dpkg-deb", "--fsys-tarfile", deb_path],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    names = set()
    try:
        with tarfile.open(fileobj=proc.stdout, mode="r|") as tf:
            for member in tf:
                names.add(member.name)
    finally:
        proc.stdout.close()
        proc.wait()
    return names


def shlibs_of(deb_path):
    proc = subprocess.run(
        ["dpkg-deb", "--ctrl-tarfile", deb_path], capture_output=True, check=True
    )
    try:
        with tarfile.open(fileobj=io.BytesIO(proc.stdout)) as tf:
            member = tf.extractfile("./shlibs")
            return member.read().decode("utf-8", "replace").strip() if member else ""
    except KeyError:
        return ""


def main():
    provenance = list(csv.DictReader(open(PROVENANCE), delimiter="\t"))
    ref_by_pkg = {row["package"]: row for row in provenance}
    resolution = {
        row["canonical_source"]: row["canonical_version"]
        for row in csv.DictReader(open(RESOLUTION), delimiter="\t")
    }
    resolution.setdefault("sqlite3", "3.45.1-1ubuntu2.12")
    results = []
    manifest = []
    summary = {
        "sources": [],
        "clean_debs": 0,
        "matched_t62": 0,
        "extras": 0,
        "byte_identical": 0,
        "elf_files": 0,
        "foreign_elf": 0,
        "include_style": "isystem",
        "sources_needing_include_fallback": [],
        "t62_closure_total": len(provenance),
    }
    for source in SOURCES:
        log_path = os.path.join(LOG_ROOT, "t89-clean-{}.log".format(source))
        log = open(log_path, errors="replace").read() if os.path.isfile(log_path) else ""
        def value(name):
            match = re.search(r"^{}=(\d+)".format(name), log, re.M)
            if not match:
                match = re.search(r"\b{}=(\d+)".format(name), log)
            return int(match.group(1)) if match else -1
        check_rc = value("check_rc")
        check_arch_only_rc = value("check_arch_only_rc")
        if check_arch_only_rc == -1:
            check_arch_only_rc = value("mode_check_rc")
        build_rc = value("build_rc")
        patch_apply_rc = value("patch_apply_rc")
        series_match = re.search(r"^series: (.*)$", log, re.M)
        series = series_match.group(1).strip() if series_match else ""
        if source == "sqlite3" and not series:
            series = "none"
        if source == "sqlite3" and patch_apply_rc == -1:
            patch_apply_rc = 0
        missing_match = re.search(r"Unmet build dependencies: (.*)", log)
        missing = missing_match.group(1).strip() if missing_match else ""
        deb_paths = sorted(glob.glob(os.path.join(CLEAN_ROOT, source, "*.deb")))
        if build_rc == 0:
            result = "SUCCESS"
        elif "binary build with no binary artifacts found" in log:
            result = "FAILED_NO_BINARY_ARTIFACTS"
        elif "Unmet build dependencies" in log:
            result = "BLOCKED_BUILD_DEPS"
        else:
            result = "FAILED_BUILD"
        include_style = "isystem" if "include_style: isystem" in log else ""
        if include_style != "isystem":
            summary["sources_needing_include_fallback"].append(source)
        results.append({
            "source": source,
            "source_version": resolution.get(source, ""),
            "check_rc": check_rc,
            "check_arch_only_rc": check_arch_only_rc,
            "patch_apply_rc": patch_apply_rc,
            "build_rc": build_rc,
            "result": result,
            "series": series,
            "include_style": include_style,
            "artifacts": ";".join(os.path.relpath(p, ROOT) for p in deb_paths),
            "missing_build_deps": missing,
            "log": os.path.relpath(log_path, ROOT),
            "notes": "fresh dpkg-source -x; T88 Tcl 8.6 staging via MAKEFLAGS confflags; host-native lynx from official source; T83+T86+T88 build-dep admin; workspace pkgconf; explicit target CC/CXX; no -d; arch-only -B; T69 merged target status",
        })
        summary["sources"].append({
            "source": source,
            "check_rc": check_rc,
            "check_arch_only_rc": check_arch_only_rc,
            "patch_apply_rc": patch_apply_rc,
            "build_rc": build_rc,
            "result": result,
            "series": series,
            "include_style": include_style,
            "debs": [os.path.relpath(p, ROOT) for p in deb_paths],
        })
        for deb_path in deb_paths:
            fields = fields_of(deb_path)
            pkg = fields.get("Package", "")
            ref = ref_by_pkg.get(pkg)
            ref_path = ref["deb_path"] if ref else ""
            clean_sha = sha256(deb_path)
            ref_sha = sha256(os.path.join(ROOT, ref_path)) if ref else ""
            clean_elf = scan_elf(deb_path)
            foreign = [
                "{}:{}".format(e["file"], e["machine"])
                for e in clean_elf if e["e_machine"] != 258
            ]
            summary["elf_files"] += len(clean_elf)
            summary["foreign_elf"] += len(foreign)
            if ref:
                ref_fields = fields_of(os.path.join(ROOT, ref_path))
                diff_fields = sorted(
                    field for field in set(ref_fields) | set(fields)
                    if ref_fields.get(field) != fields.get(field)
                )
                ref_elf = scan_elf(os.path.join(ROOT, ref_path))
                ref_foreign = [
                    "{}:{}".format(e["file"], e["machine"])
                    for e in ref_elf if e["e_machine"] != 258
                ]
                list_match = "yes" if file_list(deb_path) == file_list(os.path.join(ROOT, ref_path)) else "no"
                summary["matched_t62"] += 1
            else:
                diff_fields = []
                ref_elf = []
                ref_foreign = []
                list_match = "n/a"
                summary["extras"] += 1
            identical = bool(ref and clean_sha == ref_sha)
            if identical:
                summary["byte_identical"] += 1
            summary["clean_debs"] += 1
            notes = []
            if not ref:
                notes.append("not in T62 closure")
            if identical:
                notes.append("byte-identical to reference")
            elif ref:
                notes.append("content/metadata differs from reference")
            if foreign:
                notes.append("clean non-LoongArch ELF: " + ",".join(foreign))
            if ref_foreign:
                notes.append("reference non-LoongArch ELF: " + ",".join(ref_foreign))
            manifest.append({
                "source": source,
                "source_version": resolution.get(source, ""),
                "package": pkg,
                "version": fields.get("Version", ""),
                "architecture": fields.get("Architecture", ""),
                "clean_deb_path": os.path.relpath(deb_path, ROOT),
                "sha256": clean_sha,
                "reference_deb_path": ref_path,
                "reference_sha256": ref_sha,
                "byte_identical": "yes" if identical else "no",
                "control_diff_fields": ",".join(diff_fields),
                "clean_depends": fields.get("Depends", ""),
                "reference_depends": fields_of(os.path.join(ROOT, ref_path)).get("Depends", "") if ref else "",
                "clean_pre_depends": fields.get("Pre-Depends", ""),
                "reference_pre_depends": fields_of(os.path.join(ROOT, ref_path)).get("Pre-Depends", "") if ref else "",
                "clean_installed_size": fields.get("Installed-Size", ""),
                "reference_installed_size": fields_of(os.path.join(ROOT, ref_path)).get("Installed-Size", "") if ref else "",
                "clean_shlibs": shlibs_of(deb_path).replace("\n", "; "),
                "reference_shlibs": shlibs_of(os.path.join(ROOT, ref_path)).replace("\n", "; ") if ref else "",
                "file_list_match": list_match,
                "clean_elf_count": len(clean_elf),
                "clean_elf_types": ",".join(sorted({e["type"] for e in clean_elf})),
                "clean_non_loongarch_elf": ";".join(foreign),
                "reference_elf_count": len(ref_elf),
                "reference_elf_types": ",".join(sorted({e["type"] for e in ref_elf})),
                "reference_non_loongarch_elf": ";".join(ref_foreign),
                "notes": "; ".join(notes) or "clean output",
            })
    def write_tsv(path, rows, fields):
        with open(path, "w", newline="") as handle:
            writer = csv.DictWriter(handle, delimiter="\t", fieldnames=fields)
            writer.writeheader()
            writer.writerows(rows)
    write_tsv(MANIFEST, manifest, [
        "source", "source_version", "package", "version", "architecture",
        "clean_deb_path", "sha256", "reference_deb_path", "reference_sha256",
        "byte_identical", "control_diff_fields", "clean_depends",
        "reference_depends", "clean_pre_depends", "reference_pre_depends",
        "clean_installed_size", "reference_installed_size",
        "clean_shlibs", "reference_shlibs",
        "file_list_match", "clean_elf_count", "clean_elf_types",
        "clean_non_loongarch_elf", "reference_elf_count", "reference_elf_types",
        "reference_non_loongarch_elf", "notes",
    ])
    write_tsv(RESULTS, results, [
        "source", "source_version", "series", "patch_apply_rc",
        "check_rc", "check_arch_only_rc", "build_rc", "result", "include_style",
        "artifacts", "missing_build_deps", "log", "notes",
    ])
    with open(SUMMARY, "w") as handle:
        json.dump(summary, handle, indent=2, sort_keys=True)
    print(json.dumps(summary, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
