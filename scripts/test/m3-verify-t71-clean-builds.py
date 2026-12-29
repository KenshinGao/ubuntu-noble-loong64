#!/usr/bin/env python3
"""T71: verify batch clean rebuilds against T62 reference debs."""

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
CLEAN_ROOT = os.path.join(ROOT, "data/processed/m3-t71-clean")
LOG_ROOT = os.path.join(ROOT, "reports/work")
MANIFEST = os.path.join(LOG_ROOT, "t71-clean-builds-manifest.tsv")
RESULTS = os.path.join(LOG_ROOT, "t71-clean-build-results.tsv")
SUMMARY = os.path.join(LOG_ROOT, "t71-clean-build-summary.json")

MACHINES = {258: "LoongArch", 62: "x86-64", 3: "Intel 80386", 40: "ARM", 183: "AArch64"}
ELF_TYPES = {1: "REL", 2: "EXEC", 3: "DYN", 4: "CORE"}

# Selected sources and their attempts/outdirs/logs.  The first libbsd attempt
# used T69's -I include style; the second used the earlier successful T53
# -isystem include style.
ATTEMPTS = [
    ("zlib", "1", "zlib", "t71-clean-zlib.log"),
    ("gmp", "1", "gmp", "t71-clean-gmp.log"),
    ("attr", "1", "attr", "t71-clean-attr.log"),
    ("libbsd", "1", "libbsd", "t71-clean-libbsd.log"),
    ("libbsd", "2-isystem", "libbsd-isystem2", "t71-clean-libbsd-isystem2.log"),
    ("diffutils", "1", "diffutils", "t71-clean-diffutils.log"),
]


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def parse_control_fields(path):
    text = subprocess.run(
        ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
    ).stdout
    fields = {}
    key = None
    for line in text.splitlines():
        if line and not line[0].isspace() and ": " in line:
            k, v = line.split(": ", 1)
            fields[k] = v
            key = k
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
        ["dpkg-deb", "--ctrl-tarfile", deb_path],
        capture_output=True,
        check=True,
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
    rows = []
    results = []
    summary = {
        "selected_sources": sorted({a[0] for a in ATTEMPTS}),
        "attempts": [],
        "clean_debs": 0,
        "matched_t62": 0,
        "extras": 0,
        "byte_identical": 0,
    }
    failure_notes = {
        ("zlib", "1"): (
            "FAILED_BUILD: contrib/minizip/.libs/minizip missing; fresh dsc "
            "debian/rules lacks the earlier W2 local rule adding CC, --host, "
            "--build and -Wl,-rpath-link for minizip"
        ),
        ("libbsd", "1"): (
            "FAILED_BUILD: setproctitle_ctor.c: setproctitle_init undeclared; "
            "setmode.c: S_ISTXT undeclared; T69 -I target include style"
        ),
        ("libbsd", "2-isystem"): (
            "SUCCESS using -isystem target-sysroot include style matching the "
            "earlier T53 retry; first attempt preserved separately"
        ),
    }
    for source, attempt, outdir, log_name in ATTEMPTS:
        log_path = os.path.join(LOG_ROOT, log_name)
        log_text = open(log_path, errors="replace").read() if os.path.isfile(log_path) else ""
        check_match = re.search(r"^check_rc=(\d+)", log_text, re.M)
        build_match = re.search(r"^build_rc=(\d+)", log_text, re.M)
        check_rc = int(check_match.group(1)) if check_match else -1
        build_rc = int(build_match.group(1)) if build_match else -1
        missing_match = re.search(r"Unmet build dependencies: (.*)", log_text)
        missing = missing_match.group(1).strip() if missing_match else ""
        deb_dir = os.path.join(CLEAN_ROOT, outdir)
        deb_paths = sorted(glob.glob(os.path.join(deb_dir, "*.deb")))
        result = (
            "SUCCESS"
            if build_rc == 0
            else "BLOCKED_BUILD_DEPS"
            if "Unmet build dependencies" in log_text
            else "FAILED_BUILD"
        )
        notes = failure_notes.get((source, attempt), "clean no-'-d' build")
        results.append(
            {
                "source": source,
                "attempt": attempt,
                "source_version": resolution.get(source, ""),
                "check_rc": check_rc,
                "build_rc": build_rc,
                "result": result,
                "artifacts": ";".join(os.path.relpath(p, ROOT) for p in deb_paths),
                "missing_build_deps": missing,
                "log": os.path.relpath(log_path, ROOT),
                "notes": notes,
            }
        )
        summary["attempts"].append(
            {
                "source": source,
                "attempt": attempt,
                "check_rc": check_rc,
                "build_rc": build_rc,
                "result": result,
                "artifacts": [os.path.relpath(p, ROOT) for p in deb_paths],
                "log": os.path.relpath(log_path, ROOT),
            }
        )
        for deb_path in deb_paths:
            fields = parse_control_fields(deb_path)
            pkg = fields.get("Package", "")
            ref = ref_by_pkg.get(pkg)
            ref_path = ref["deb_path"] if ref else ""
            clean_sha = sha256(deb_path)
            ref_sha = sha256(os.path.join(ROOT, ref_path)) if ref else ""
            clean_elf = scan_elf(deb_path)
            foreign = [
                "{}:{}".format(e["file"], e["machine"])
                for e in clean_elf
                if e["e_machine"] != 258
            ]
            if ref:
                ref_fields = parse_control_fields(os.path.join(ROOT, ref_path))
                diff_fields = sorted(
                    field
                    for field in set(ref_fields) | set(fields)
                    if ref_fields.get(field) != fields.get(field)
                )
                ref_elf = scan_elf(os.path.join(ROOT, ref_path))
                ref_foreign = [
                    "{}:{}".format(e["file"], e["machine"])
                    for e in ref_elf
                    if e["e_machine"] != 258
                ]
                list_match = "yes" if file_list(deb_path) == file_list(os.path.join(ROOT, ref_path)) else "no"
                summary["matched_t62"] += 1
            else:
                diff_fields = []
                ref_foreign = []
                ref_elf = []
                list_match = "n/a"
                summary["extras"] += 1
            identical = bool(ref and clean_sha == ref_sha)
            if identical:
                summary["byte_identical"] += 1
            summary["clean_debs"] += 1
            note_parts = []
            if not ref:
                note_parts.append("not in T62 closure")
            if identical:
                note_parts.append("byte-identical to reference")
            elif ref:
                note_parts.append("content/metadata differs from reference")
            if foreign:
                note_parts.append("clean non-LoongArch ELF: " + ",".join(foreign))
            if ref_foreign:
                note_parts.append("reference non-LoongArch ELF: " + ",".join(ref_foreign))
            if source == "libbsd" and attempt == "2-isystem":
                note_parts.append("attempt 2 used -isystem")
            rows.append(
                {
                    "source": source,
                    "attempt": attempt,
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
                    "reference_depends": parse_control_fields(os.path.join(ROOT, ref_path)).get("Depends", "") if ref else "",
                    "clean_shlibs": shlibs_of(deb_path).replace("\n", "; "),
                    "reference_shlibs": shlibs_of(os.path.join(ROOT, ref_path)).replace("\n", "; ") if ref else "",
                    "file_list_match": list_match,
                    "clean_elf_count": len(clean_elf),
                    "clean_elf_types": ",".join(sorted({e["type"] for e in clean_elf})),
                    "clean_non_loongarch_elf": ";".join(foreign),
                    "reference_elf_count": len(ref_elf),
                    "reference_elf_types": ",".join(sorted({e["type"] for e in ref_elf})),
                    "reference_non_loongarch_elf": ";".join(ref_foreign),
                    "notes": "; ".join(note_parts),
                }
            )

    fields = [
        "source",
        "attempt",
        "source_version",
        "package",
        "version",
        "architecture",
        "clean_deb_path",
        "sha256",
        "reference_deb_path",
        "reference_sha256",
        "byte_identical",
        "control_diff_fields",
        "clean_depends",
        "reference_depends",
        "clean_shlibs",
        "reference_shlibs",
        "file_list_match",
        "clean_elf_count",
        "clean_elf_types",
        "clean_non_loongarch_elf",
        "reference_elf_count",
        "reference_elf_types",
        "reference_non_loongarch_elf",
        "notes",
    ]
    with open(MANIFEST, "w", newline="") as handle:
        writer = csv.DictWriter(handle, delimiter="\t", fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)

    result_fields = [
        "source",
        "attempt",
        "source_version",
        "check_rc",
        "build_rc",
        "result",
        "artifacts",
        "missing_build_deps",
        "log",
        "notes",
    ]
    with open(RESULTS, "w", newline="") as handle:
        writer = csv.DictWriter(handle, delimiter="\t", fieldnames=result_fields)
        writer.writeheader()
        writer.writerows(results)

    summary["successful_attempts"] = sum(
        1 for attempt in summary["attempts"] if attempt["result"] == "SUCCESS"
    )
    summary["failed_attempts"] = sum(
        1 for attempt in summary["attempts"] if attempt["result"] == "FAILED_BUILD"
    )
    summary["blocked_build_dep_attempts"] = sum(
        1 for attempt in summary["attempts"] if attempt["result"] == "BLOCKED_BUILD_DEPS"
    )
    summary["successful_sources"] = sorted(
        {
            attempt["source"]
            for attempt in summary["attempts"]
            if attempt["result"] == "SUCCESS"
        }
    )
    with open(SUMMARY, "w") as handle:
        json.dump(summary, handle, indent=2, sort_keys=True)
    print(json.dumps(summary, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
