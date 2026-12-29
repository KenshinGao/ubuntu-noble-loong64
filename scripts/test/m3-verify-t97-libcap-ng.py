#!/usr/bin/env python3
"""T97: verify the nopython clean rebuild of libcap-ng against T62 refs."""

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
REPORTS = os.path.join(ROOT, "reports/work")
CLEAN_ROOT = os.path.join(ROOT, "data/processed/m3-t97-clean/libcap-ng")
REF_ROOT = os.path.join(ROOT, "data/processed/w3-build/libcap-ng")
PROVENANCE = os.path.join(REPORTS, "m3-repo-provenance.tsv")
RESOLUTION = os.path.join(REPORTS, "m3-sources-resolution.tsv")
STATUS_FILE = os.path.join(CLEAN_ROOT, "t97-build-status.txt")
SUMMARY = os.path.join(REPORTS, "t97-libcap-ng-summary.json")
DEB_MANIFEST = os.path.join(REPORTS, "t97-libcap-ng-builds-manifest.tsv")
DDEB_MANIFEST = os.path.join(REPORTS, "t97-libcap-ng-ddebs-manifest.tsv")
RESULTS = os.path.join(REPORTS, "t97-libcap-ng-results.tsv")

# Baseline before T97: the 52/81 clean candidate count and 53/81 arch-only
# Build-Depends-passing count recorded after T89/T90/T92 (with libcap-ng the
# only nonclean arch-only-passing source). T62 closure is 140 packages.
BASELINE_CLEAN_SOURCES = 52
BASELINE_CLEAN_DEBS = 150
BASELINE_T62_MATCHES = 65
ARCH_ONLY_PASSING = 53
TOTAL_SOURCES = 81
T62_CLOSURE_TOTAL = 140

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
                        "machine": MACHINES.get(machine, str(machine)),
                        "e_machine": machine,
                        "type": ELF_TYPES.get(etype, str(etype)),
                    })
    finally:
        proc.stdout.close()
        proc.wait()
    return found


def file_list(path):
    proc = subprocess.Popen(
        ["dpkg-deb", "--fsys-tarfile", path],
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


def shlibs_of(path):
    proc = subprocess.run(
        ["dpkg-deb", "--ctrl-tarfile", path], capture_output=True, check=True
    )
    try:
        with tarfile.open(fileobj=io.BytesIO(proc.stdout)) as tf:
            member = tf.extractfile("./shlibs")
            return member.read().decode("utf-8", "replace").strip() if member else ""
    except KeyError:
        return ""


def parse_status(path):
    values = {}
    for line in open(path, errors="replace"):
        if "=" in line:
            key, value = line.rstrip("\n").split("=", 1)
            values[key] = value
    return values


def compare_package(source, clean_path, ref_path, closure, provenance, resolution_version, kind):
    fields = fields_of(clean_path)
    pkg = fields.get("Package", "")
    ref_fields = fields_of(ref_path) if ref_path else {}
    ref_closure = closure.get(pkg) if kind == "deb" and ref_path else None
    if ref_path:
        ref_closure_path = ref_closure["deb_path"] if ref_closure else ""
        diff_fields = sorted(
            field for field in set(ref_fields) | set(fields)
            if ref_fields.get(field) != fields.get(field)
        )
        ref_elf = scan_elf(ref_path)
        ref_foreign = [
            "{}:{}".format(e["file"], e["machine"])
            for e in ref_elf if e["e_machine"] != 258
        ]
        list_match = "yes" if file_list(clean_path) == file_list(ref_path) else "no"
        clean_shlibs = shlibs_of(clean_path)
        ref_shlibs = shlibs_of(ref_path)
        shlibs_match = "yes" if clean_shlibs == ref_shlibs else "no"
        byte_identical = "yes" if sha256(clean_path) == sha256(ref_path) else "no"
        ref_sha = sha256(ref_path)
    else:
        ref_closure_path = ""
        diff_fields = []
        ref_elf = []
        ref_foreign = []
        list_match = "n/a"
        clean_shlibs = shlibs_of(clean_path)
        ref_shlibs = ""
        shlibs_match = "n/a"
        byte_identical = "no"
        ref_sha = ""
    clean_elf = scan_elf(clean_path)
    foreign = [
        "{}:{}".format(e["file"], e["machine"])
        for e in clean_elf if e["e_machine"] != 258
    ]
    row = {
        "source": source,
        "source_version": resolution_version,
        "kind": kind,
        "package": pkg,
        "version": fields.get("Version", ""),
        "architecture": fields.get("Architecture", ""),
        "clean_path": os.path.relpath(clean_path, ROOT),
        "sha256": sha256(clean_path),
        "reference_path": ref_closure_path or (os.path.relpath(ref_path, ROOT) if ref_path else ""),
        "reference_sha256": ref_sha,
        "byte_identical": byte_identical,
        "in_t62_closure": "yes" if ref_closure else "no",
        "t62_closure_match": "yes" if ref_closure else "no",
        "file_list_match": list_match,
        "shlibs_match": shlibs_match,
        "control_diff_fields": ",".join(diff_fields),
        "clean_shlibs": clean_shlibs.replace("\n", "; "),
        "reference_shlibs": ref_shlibs.replace("\n", "; "),
        "clean_elf_count": len(clean_elf),
        "clean_elf_types": ",".join(sorted({e["type"] for e in clean_elf})),
        "clean_non_loongarch_elf": ";".join(foreign),
        "reference_elf_count": len(ref_elf),
        "reference_elf_types": ",".join(sorted({e["type"] for e in ref_elf})),
        "reference_non_loongarch_elf": ";".join(ref_foreign),
    }
    notes = []
    if kind == "deb" and not ref_closure:
        notes.append("not in T62 140-package closure")
    if byte_identical == "yes":
        notes.append("byte-identical to T62 reference")
    elif ref_path:
        notes.append("differs from T62 reference")
    if foreign:
        notes.append("clean non-LoongArch ELF")
    if clean_shlibs != ref_shlibs:
        notes.append("shlibs differ")
    row["notes"] = "; ".join(notes) or "clean output"
    return row


def main():
    provenance_rows = list(csv.DictReader(open(PROVENANCE), delimiter="\t"))
    closure = {row["package"]: row for row in provenance_rows if row.get("source") == "libcap-ng"}
    resolution = {
        row["canonical_source"]: row["canonical_version"]
        for row in csv.DictReader(open(RESOLUTION), delimiter="\t")
    }
    status = parse_status(STATUS_FILE)
    # The config.log is not key:value formatted, so re-check the exact result.
    config_text = open(os.path.join(CLEAN_ROOT, "src/build-pydummy/config.log"), errors="replace").read()
    python_bindings_no = bool(
        re.search(r"checking whether to create python3 bindings.*\n.*result: no", config_text)
    )
    deb_refs = {}
    ddeb_refs = {}
    for path in sorted(glob.glob(os.path.join(REF_ROOT, "*.deb"))):
        deb_refs[fields_of(path).get("Package", "")] = path
    for path in sorted(glob.glob(os.path.join(REF_ROOT, "*.ddeb"))):
        ddeb_refs[fields_of(path).get("Package", "")] = path

    deb_manifest = []
    for path in sorted(glob.glob(os.path.join(CLEAN_ROOT, "*.deb"))):
        pkg = fields_of(path).get("Package", "")
        row = compare_package(
            "libcap-ng", path, deb_refs.get(pkg), closure, provenance_rows,
            resolution.get("libcap-ng", ""), "deb",
        )
        deb_manifest.append(row)
    ddeb_manifest = []
    for path in sorted(glob.glob(os.path.join(CLEAN_ROOT, "*.ddeb"))):
        pkg = fields_of(path).get("Package", "")
        row = compare_package(
            "libcap-ng", path, ddeb_refs.get(pkg), closure, provenance_rows,
            resolution.get("libcap-ng", ""), "ddeb",
        )
        ddeb_manifest.append(row)

    clean_debs = len(deb_manifest)
    clean_ddebs = len(ddeb_manifest)
    closure_matches = sum(1 for row in deb_manifest if row["t62_closure_match"] == "yes")
    byte_identical_debs = sum(1 for row in deb_manifest if row["byte_identical"] == "yes")
    byte_identical_ddebs = sum(1 for row in ddeb_manifest if row["byte_identical"] == "yes")
    all_elf = sum(row["clean_elf_count"] for row in deb_manifest) + sum(
        row["clean_elf_count"] for row in ddeb_manifest
    )
    foreign_elf = sum(
        1 for row in deb_manifest + ddeb_manifest
        for token in (row["clean_non_loongarch_elf"].split(";") if row["clean_non_loongarch_elf"] else [])
        if token
    )
    python_packages = [
        row["package"] for row in deb_manifest + ddeb_manifest
        if row["package"].startswith("python3-")
    ]
    build_rc = int(status.get("build_rc", "-1"))
    check_rc = int(status.get("check_rc", "-1"))
    check_arch_only_rc = int(status.get("check_arch_only_rc", "-1"))
    success = (
        build_rc == 0 and check_rc == 0 and check_arch_only_rc == 0
        and not python_packages and python_bindings_no
    )
    clean_sources = BASELINE_CLEAN_SOURCES + (1 if success else 0)
    clean_debs_total = BASELINE_CLEAN_DEBS + (clean_debs if success else 0)
    t62_matches = BASELINE_T62_MATCHES + (closure_matches if success else 0)
    arch_only_clean = ARCH_ONLY_PASSING if success else ARCH_ONLY_PASSING - 1

    result = {
        "source": "libcap-ng",
        "source_version": resolution.get("libcap-ng", ""),
        "profiles": status.get("profiles", ""),
        "profile_source": status.get("profile_source", ""),
        "governed_options_manifest": status.get("governed_options_manifest", ""),
        "governed_options_sha256": status.get("governed_options_sha256", ""),
        "series": status.get("series", ""),
        "series_sha256": status.get("series_sha256", ""),
        "patched_debian_rules_sha256": status.get("patched_debian_rules_sha256", ""),
        "check_rc": check_rc,
        "check_arch_only_rc": check_arch_only_rc,
        "build_rc": build_rc,
        "build_result": "SUCCESS" if success else "FAILED",
        "python_bindings_configured_no": "yes" if python_bindings_no else "no",
        "python_packages_present": ",".join(python_packages) or "none",
        "clean_debs": clean_debs,
        "clean_ddebs": clean_ddebs,
        "t62_closure_matches": closure_matches,
        "byte_identical_debs": byte_identical_debs,
        "byte_identical_ddebs": byte_identical_ddebs,
        "elf_files": all_elf,
        "foreign_elf": foreign_elf,
        "include_style": status.get("include_style", ""),
        "baseline_clean_candidate_sources": BASELINE_CLEAN_SOURCES,
        "clean_candidate_sources": clean_sources,
        "total_sources": TOTAL_SOURCES,
        "baseline_clean_candidate_debs": BASELINE_CLEAN_DEBS,
        "clean_candidate_debs": clean_debs_total,
        "baseline_t62_matches": BASELINE_T62_MATCHES,
        "t62_matches": t62_matches,
        "t62_closure_total": T62_CLOSURE_TOTAL,
        "arch_only_builddeps_passing": ARCH_ONLY_PASSING,
        "arch_only_clean_after": arch_only_clean,
        "arch_only_clean_all": "yes" if arch_only_clean == ARCH_ONLY_PASSING else "no",
    }

    def write_tsv(path, rows, fields):
        with open(path, "w", newline="") as handle:
            writer = csv.DictWriter(handle, delimiter="\t", fieldnames=fields)
            writer.writeheader()
            writer.writerows(rows)

    fields = [
        "source", "source_version", "kind", "package", "version", "architecture",
        "clean_path", "sha256", "reference_path", "reference_sha256",
        "byte_identical", "in_t62_closure", "t62_closure_match",
        "file_list_match", "shlibs_match", "control_diff_fields",
        "clean_shlibs", "reference_shlibs", "clean_elf_count",
        "clean_elf_types", "clean_non_loongarch_elf", "reference_elf_count",
        "reference_elf_types", "reference_non_loongarch_elf", "notes",
    ]
    write_tsv(DEB_MANIFEST, deb_manifest, fields)
    write_tsv(DDEB_MANIFEST, ddeb_manifest, fields)
    write_tsv(RESULTS, [{
        "source": result["source"],
        "source_version": result["source_version"],
        "profiles": result["profiles"],
        "governed_options_manifest": result["governed_options_manifest"],
        "governed_options_sha256": result["governed_options_sha256"],
        "check_rc": result["check_rc"],
        "check_arch_only_rc": result["check_arch_only_rc"],
        "build_rc": result["build_rc"],
        "build_result": result["build_result"],
        "python_bindings_configured_no": result["python_bindings_configured_no"],
        "python_packages_present": result["python_packages_present"],
        "clean_debs": result["clean_debs"],
        "clean_ddebs": result["clean_ddebs"],
        "t62_closure_matches": result["t62_closure_matches"],
        "byte_identical_debs": result["byte_identical_debs"],
        "byte_identical_ddebs": result["byte_identical_ddebs"],
        "elf_files": result["elf_files"],
        "foreign_elf": result["foreign_elf"],
        "clean_candidate_sources": "{} / {}".format(result["clean_candidate_sources"], result["total_sources"]),
        "clean_candidate_debs": result["clean_candidate_debs"],
        "t62_matches": "{} / {}".format(result["t62_matches"], result["t62_closure_total"]),
        "arch_only_clean": "{}/{}".format(result["arch_only_clean_after"], result["arch_only_builddeps_passing"]),
    }], [
        "source", "source_version", "profiles", "governed_options_manifest",
        "governed_options_sha256", "check_rc", "check_arch_only_rc", "build_rc",
        "build_result", "python_bindings_configured_no", "python_packages_present",
        "clean_debs", "clean_ddebs", "t62_closure_matches",
        "byte_identical_debs", "byte_identical_ddebs", "elf_files", "foreign_elf",
        "clean_candidate_sources", "clean_candidate_debs", "t62_matches",
        "arch_only_clean",
    ])
    with open(SUMMARY, "w") as handle:
        json.dump(result, handle, indent=2, sort_keys=True)
    print(json.dumps(result, indent=2, sort_keys=True))
    return 0 if success else 1


if __name__ == "__main__":
    raise SystemExit(main())
