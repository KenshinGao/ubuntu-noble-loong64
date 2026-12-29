#!/usr/bin/env python3
"""Resolve M3 release-repo source/version pairs to bounded local .dsc files.

Reads reports/work/m3-sources-inventory.tsv (source, version, dsc_path) and
searches only bounded local source locations:

  data/raw/w3, data/raw/w2, data/raw/work/buildfarm/sources,
  data/processed/w3-build

The inventory's source column may contain Debian-style ``Source: name
(source-version)`` parenthesized provenance, and its version column is the
binary package version (possibly with an epoch).  This script normalizes both,
parses the .dsc itself for Source/Version, validates every referenced source
file's presence/size/SHA256, and emits evidence TSVs.  It never fabricates a
missing source.
"""

import argparse
import csv
import glob
import hashlib
import os
import re
import sys

from debian import deb822

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

BOUNDED_DSC_GLOBS = [
    "data/raw/w3/*.dsc",
    "data/raw/w3/*/*.dsc",
    "data/raw/w3/*/*/*.dsc",
    "data/raw/w2/*.dsc",
    "data/raw/w2/*/*.dsc",
    "data/raw/work/buildfarm/sources/*.dsc",
    "data/raw/work/buildfarm/sources/*/*.dsc",
    "data/processed/w3-build/*.dsc",
    "data/processed/w3-build/*/*.dsc",
]


def strip_epoch(version: str) -> str:
    return version.split(":", 1)[-1]


def split_source_field(value: str):
    """Return (name, pinned_source_version_or_None)."""
    value = (value or "").strip()
    match = re.match(r"^(.*?)\s+\(([^()]*)\)$", value)
    if match:
        return match.group(1).strip(), match.group(2).strip()
    return value, None


def source_pool_prefix(source: str) -> str:
    """Debian/Ubuntu source pool prefix: libX -> libx, otherwise first letter."""
    return source[:4] if source.startswith("lib") else source[:1]


def hash_file(path: str, algorithm: str) -> str:
    digest = hashlib.new(algorithm)
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def parse_dsc(path: str):
    dsc = deb822.Dsc(open(path, "r", encoding="utf-8", errors="replace"))
    source, _ = split_source_field(dsc.get("Source", ""))
    version = (dsc.get("Version") or "").strip()
    if not source or not version:
        raise ValueError("empty Source/Version")
    return dsc, source, version


def validate_files(dsc, dsc_path: str):
    """Return (entries, errors). entries include the dsc itself."""
    directory = os.path.dirname(dsc_path)
    files = dsc.get("Files") or []
    sha256_entries = dsc.get("Checksums-Sha256") or []
    sha_by_name = {}
    for entry in sha256_entries:
        if isinstance(entry, str):
            parts = entry.split()
            if len(parts) >= 3:
                sha_by_name[parts[2]] = parts[0]
        else:
            sha_by_name[entry.get("name", "")] = entry.get("sha256", "")

    entries = []
    errors = []
    for entry in files:
        if isinstance(entry, str):
            parts = entry.split()
            md5, size, name = (parts + ["", "", ""])[:3]
        else:
            md5 = entry.get("md5sum", "")
            size = entry.get("size", "")
            name = entry.get("name", "")
        source_path = os.path.join(directory, name)
        sha = sha256_entries and sha_by_name.get(name)
        if not os.path.isfile(source_path):
            errors.append(f"missing referenced file: {name}")
            continue
        actual_size = os.path.getsize(source_path)
        if str(actual_size) != str(size):
            errors.append(
                f"size mismatch: {name} expected {size} got {actual_size}"
            )
            continue
        if sha:
            actual_sha = hash_file(source_path, "sha256")
            if actual_sha.lower() != sha.lower():
                errors.append(
                    f"sha256 mismatch: {name} expected {sha} got {actual_sha}"
                )
                continue
        role = "other"
        if name.endswith(".asc"):
            role = "signature"
        elif ".orig." in name:
            role = "orig"
        elif ".debian." in name:
            role = "debian"
        entries.append(
            {
                "name": name,
                "role": role,
                "size": actual_size,
                "sha256": hash_file(source_path, "sha256"),
                "source_path": source_path,
            }
        )

    # The .dsc itself is also a pool file (its checksum is in Sources).
    dsc_name = os.path.basename(dsc_path)
    entries.append(
        {
            "name": dsc_name,
            "role": "dsc",
            "size": os.path.getsize(dsc_path),
            "sha256": hash_file(dsc_path, "sha256"),
            "source_path": dsc_path,
        }
    )
    return entries, errors


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--inventory",
        default=os.path.join(ROOT, "reports/work/m3-sources-inventory.tsv"),
    )
    parser.add_argument(
        "--resolution-out",
        default=os.path.join(ROOT, "reports/work/m3-sources-resolution.tsv"),
    )
    parser.add_argument(
        "--files-out",
        default=os.path.join(ROOT, "reports/work/m3-sources-pool-files.tsv"),
    )
    parser.add_argument(
        "--missing-out",
        default=os.path.join(ROOT, "reports/work/m3-sources-missing.tsv"),
    )
    args = parser.parse_args(argv)

    dsc_paths = set()
    for pattern in BOUNDED_DSC_GLOBS:
        for path in glob.glob(os.path.join(ROOT, pattern)):
            if os.path.isfile(path):
                dsc_paths.add(os.path.abspath(path))

    records = []
    parse_errors = []
    for path in sorted(dsc_paths):
        try:
            dsc, source, version = parse_dsc(path)
            records.append(
                {
                    "path": path,
                    "source": source,
                    "version": version,
                    "dsc": dsc,
                }
            )
        except Exception as exc:  # noqa: BLE001
            parse_errors.append((path, str(exc)))

    by_source = {}
    for record in records:
        by_source.setdefault(record["source"], []).append(record)

    with open(args.inventory, newline="", encoding="utf-8") as handle:
        inventory = list(csv.DictReader(handle, delimiter="\t"))

    canonical = {}
    resolution_rows = []
    missing_rows = []
    for row in inventory:
        raw_source = (row.get("source") or "").strip()
        binary_version = (row.get("version") or "").strip()
        inventory_path = (row.get("dsc_path") or "").strip()
        name, source_pin = split_source_field(raw_source)

        candidates = by_source.get(name, [])
        targets = []
        if source_pin:
            targets.append(source_pin)
        targets.extend([binary_version, strip_epoch(binary_version)])

        match = None
        for target in targets:
            for record in candidates:
                if record["version"] == target:
                    match = record
                    break
            if match:
                break
            for record in candidates:
                if strip_epoch(record["version"]) == strip_epoch(target):
                    match = record
                    break
            if match:
                break

        note = []
        if source_pin:
            note.append("normalized parenthesized Source")
        if not match and inventory_path and inventory_path != "MISSING":
            candidate_path = os.path.join(ROOT, inventory_path)
            if os.path.isfile(candidate_path):
                try:
                    dsc, dsource, dversion = parse_dsc(candidate_path)
                    if dsource == name:
                        match = {
                            "path": os.path.abspath(candidate_path),
                            "source": dsource,
                            "version": dversion,
                            "dsc": dsc,
                        }
                        note.append("matched inventory dsc_path")
                except Exception:  # noqa: BLE001
                    pass
        if not match:
            resolution_rows.append(
                {
                    "inventory_source": raw_source,
                    "inventory_version": binary_version,
                    "inventory_dsc_path": inventory_path,
                    "canonical_source": name,
                    "canonical_version": "",
                    "dsc_path": "",
                    "pool_directory": "",
                    "status": "UNRESOLVED",
                    "note": "no matching .dsc in bounded source roots",
                }
            )
            missing_rows.append(
                {
                    "source": raw_source,
                    "version": binary_version,
                    "dsc_path": inventory_path,
                    "reason": "no matching .dsc in bounded source roots",
                }
            )
            continue

        record = match
        key = (record["source"], record["version"])
        canonical.setdefault(key, record)
        if inventory_path == "MISSING":
            note.append("resolved from bounded dsc search")
        if record["path"].startswith(os.path.join(ROOT, "data/raw/w2/")):
            note.append("source under data/raw/w2")
        resolution_rows.append(
            {
                "inventory_source": raw_source,
                "inventory_version": binary_version,
                "inventory_dsc_path": inventory_path,
                "canonical_source": record["source"],
                "canonical_version": record["version"],
                "dsc_path": os.path.relpath(record["path"], ROOT),
                "pool_directory": "pool/main/{}/{}".format(
                    source_pool_prefix(record["source"]), record["source"]
                ),
                "status": "resolved",
                "note": "; ".join(dict.fromkeys(note)),
            }
        )

    # Validate all selected canonical sources; drop any with invalid files.
    file_rows = []
    missing_sources = []
    for (source, version), record in sorted(canonical.items()):
        try:
            entries, errors = validate_files(record["dsc"], record["path"])
        except Exception as exc:  # noqa: BLE001
            entries, errors = [], [f"file validation failed: {exc}"]
        if errors:
            missing_sources.append(
                {
                    "source": source,
                    "version": version,
                    "dsc_path": os.path.relpath(record["path"], ROOT),
                    "reason": "; ".join(errors),
                }
            )
            continue
        pool_rel = "pool/main/{}/{}".format(
            source_pool_prefix(source), source
        )
        for entry in entries:
            file_rows.append(
                {
                    "canonical_source": source,
                    "canonical_version": version,
                    "pool_directory": pool_rel,
                    "file_name": entry["name"],
                    "role": entry["role"],
                    "size": entry["size"],
                    "sha256": entry["sha256"],
                    "source_file_path": os.path.relpath(
                        entry["source_path"], ROOT
                    ),
                    "dsc_path": os.path.relpath(record["path"], ROOT),
                }
            )

    valid_sources = {row["canonical_source"] + "\0" + row["canonical_version"] for row in file_rows}
    valid_sources = {tuple(item.split("\0")) for item in valid_sources}

    resolution_fields = [
        "inventory_source",
        "inventory_version",
        "inventory_dsc_path",
        "canonical_source",
        "canonical_version",
        "dsc_path",
        "pool_directory",
        "status",
        "note",
    ]
    with open(args.resolution_out, "w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, delimiter="\t", fieldnames=resolution_fields)
        writer.writeheader()
        writer.writerows(resolution_rows)

    file_fields = [
        "canonical_source",
        "canonical_version",
        "pool_directory",
        "file_name",
        "role",
        "size",
        "sha256",
        "source_file_path",
        "dsc_path",
    ]
    with open(args.files_out, "w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, delimiter="\t", fieldnames=file_fields)
        writer.writeheader()
        writer.writerows(file_rows)

    all_missing = []
    for row in missing_rows:
        all_missing.append(
            {
                "source": row["source"],
                "version": row["version"],
                "dsc_path": row["dsc_path"],
                "reason": row["reason"],
            }
        )
    all_missing.extend(missing_sources)
    with open(args.missing_out, "w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(
            handle,
            delimiter="\t",
            fieldnames=["source", "version", "dsc_path", "reason"],
        )
        writer.writeheader()
        writer.writerows(all_missing)

    total_bytes = sum(int(row["size"]) for row in file_rows)
    print(
        "bounded_dsc_files={} parsed_ok={} parse_errors={}".format(
            len(dsc_paths), len(records), len(parse_errors)
        )
    )
    print(
        "inventory_rows={} resolved_rows={} unique_sources={} pool_files={} "
        "pool_bytes={} missing={}".format(
            len(inventory),
            sum(1 for row in resolution_rows if row["status"] == "resolved"),
            len(valid_sources),
            len(file_rows),
            total_bytes,
            len(all_missing),
        )
    )
    for source, version in sorted(valid_sources):
        pass
    if all_missing:
        for row in all_missing:
            print(
                "MISSING_SOURCE\t{}\t{}\t{}".format(
                    row["source"], row["version"], row["reason"]
                ),
                file=sys.stderr,
            )
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
