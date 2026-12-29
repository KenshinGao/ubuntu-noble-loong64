#!/usr/bin/env python3
"""T90: fetch official noble helper binary packages for tzdata's indep deps."""

import csv
import gzip
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
META = os.path.join(ROOT, "data/raw/t86-sources/meta")
RELEASE = os.path.join(META, "noble/Release")
OUT = os.path.join(ROOT, "data/raw/t90-bins/noble/universe/binary-amd64")
REPORTS = os.path.join(ROOT, "reports/work")
ARCHIVE = "https://archive.ubuntu.com/ubuntu/"
REL_PATH = "universe/binary-amd64/Packages.gz"
TARGETS = {"python3-natsort", "python3-polib"}


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def download(url, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with urllib.request.urlopen(url, timeout=120) as response, open(path, "wb") as handle:
        shutil.copyfileobj(response, handle)


def release_checksum():
    section = None
    for line in open(RELEASE):
        if line and not line[0].isspace():
            section = line.split(":", 1)[0]
            continue
        if section != "SHA256" or not line.strip():
            continue
        parts = line.split()
        if len(parts) >= 3 and parts[2] == REL_PATH:
            return parts[0], int(parts[1])
    raise SystemExit("could not find SHA256 Release entry for " + REL_PATH)


def main():
    expected_sha, expected_size = release_checksum()
    packages_path = os.path.join(OUT, "Packages.gz")
    download(ARCHIVE + "dists/noble/" + REL_PATH, packages_path)
    actual_sha = sha256(packages_path)
    if actual_sha != expected_sha or os.path.getsize(packages_path) != expected_size:
        raise SystemExit("Packages.gz does not match signed Release checksum")
    text = gzip.open(packages_path, "rt", errors="replace").read()
    found = {}
    for stanza in text.strip().split("\n\n"):
        fields = {}
        for line in stanza.splitlines():
            if line and not line[0].isspace() and ":" in line:
                key, _, value = line.partition(":")
                fields[key.strip()] = value.strip()
        if fields.get("Package") in TARGETS:
            found[fields["Package"]] = fields
    if set(found) != TARGETS:
        raise SystemExit("missing binary package(s): " + ",".join(sorted(TARGETS - set(found))))

    gpgv = ""
    for row in csv.DictReader(open(os.path.join(REPORTS, "t90-release-verification.tsv")), delimiter="\t"):
        if row["pocket"] == "noble":
            gpgv = row.get("gpgv_rc", "")
            release_sha = row.get("release_sha256", "")
    rows = []
    for name in sorted(TARGETS):
        fields = found[name]
        filename = os.path.basename(fields["Filename"])
        path = os.path.join(OUT, filename)
        download(ARCHIVE + fields["Filename"], path)
        if sha256(path) != fields["SHA256"] or str(os.path.getsize(path)) != fields["Size"]:
            raise SystemExit("binary package SHA/size mismatch: " + name)
        source = fields.get("Source", "")
        source_name = re.split(r"[ (]", source, maxsplit=1)[0] if source else ""
        source_version = ""
        if source:
            match = re.search(r"\(([^)]+)\)", source)
            source_version = match.group(1) if match else fields.get("Version", "")
        rows.append({
            "binary_package": name,
            "version": fields.get("Version", ""),
            "architecture": fields.get("Architecture", ""),
            "filename": filename,
            "url": ARCHIVE + fields["Filename"],
            "sha256": fields.get("SHA256", ""),
            "size": fields.get("Size", ""),
            "depends": fields.get("Depends", ""),
            "source_package": source_name,
            "source_version": source_version,
            "release": "noble",
            "release_sha256": release_sha,
            "release_gpgv_rc": gpgv,
            "packages_index": REL_PATH,
            "packages_index_sha256": expected_sha,
            "packages_index_size": str(expected_size),
        })
    manifest = os.path.join(REPORTS, "t90-binary-manifest.tsv")
    with open(manifest, "w", newline="") as handle:
        writer = csv.DictWriter(handle, delimiter="\t", fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    print("binary_packages", len(rows), "packages_index_sha256", expected_sha)
    for row in rows:
        print(row["binary_package"], row["version"], row["architecture"], row["sha256"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
