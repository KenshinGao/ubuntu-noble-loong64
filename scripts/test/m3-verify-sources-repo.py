#!/usr/bin/env python3
"""Internal integrity checks for the M3 source-enabled release APT repo."""

import argparse
import csv
import gzip
import hashlib
import os
import sys

from debian import deb822

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def md5(path):
    digest = hashlib.md5()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def hash_file(path, algorithm):
    if algorithm == "md5":
        return md5(path)
    if algorithm == "sha1":
        digest = hashlib.sha1()
    elif algorithm == "sha256":
        digest = hashlib.sha256()
    elif algorithm == "sha512":
        digest = hashlib.sha512()
    else:
        raise ValueError(algorithm)
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def lines_of(block):
    if isinstance(block, str):
        return [line.strip() for line in block.splitlines() if line.strip()]
    return [str(line) for line in (block or [])]


def check(condition, message, failures):
    if condition:
        print("OK: " + message)
    else:
        print("FAIL: " + message)
        failures.append(message)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--outroot",
        default=os.path.join(
            ROOT, "data/processed/ubuntu-noble-loong64-apt-repo-release"
        ),
    )
    parser.add_argument(
        "--t62-root",
        default=os.path.join(ROOT, "data/processed/ubuntu-noble-loong64-apt-repo"),
    )
    parser.add_argument(
        "--files-tsv",
        default=os.path.join(ROOT, "reports/work/m3-sources-pool-files.tsv"),
    )
    args = parser.parse_args()

    outroot = os.path.abspath(args.outroot)
    repo = os.path.join(outroot, "repo")
    dists = os.path.join(repo, "dists", "noble")
    source_dir = os.path.join(dists, "main", "source")
    sources_path = os.path.join(source_dir, "Sources")
    sources_gz_path = sources_path + ".gz"
    release_path = os.path.join(dists, "Release")
    failures = []

    check(os.path.isdir(repo), "repo directory exists", failures)
    check(os.path.isfile(sources_path), "Sources exists", failures)
    check(os.path.isfile(sources_gz_path), "Sources.gz exists", failures)
    check(os.path.isfile(release_path), "Release exists", failures)

    # Read the expected source/file inventory from the resolver output.
    expected_sources = {}
    expected_pool_paths = set()
    with open(args.files_tsv, newline="", encoding="utf-8") as handle:
        for row in csv.DictReader(handle, delimiter="\t"):
            key = (row["canonical_source"], row["canonical_version"])
            expected_sources.setdefault(key, []).append(row)
            rel = os.path.join(
                "pool", "main", row["pool_directory"].split("/", 2)[-1]
            )
            # pool_directory is pool/main/<prefix>/<source>
            expected_pool_paths.add(
                os.path.join(
                    "pool",
                    "main",
                    row["pool_directory"].split("/")[2],
                    row["canonical_source"],
                    row["file_name"],
                )
            )

    check(
        len(expected_sources) == 81,
        "resolver expected 81 unique source/version pairs (got {})".format(
            len(expected_sources)
        ),
        failures,
    )

    # Sources index: every expected source exactly once, metadata and checksums.
    sources_raw = open(sources_path, "rb").read()
    try:
        sources_stanzas = list(
            deb822.Deb822.iter_paragraphs(
                open(sources_path, "r", encoding="utf-8", errors="replace")
            )
        )
    except Exception as exc:  # noqa: BLE001
        check(False, "Sources parses as deb822: {}".format(exc), failures)
        sources_stanzas = []
    check(
        len(sources_stanzas) == len(expected_sources),
        "Sources stanza count {} equals unique source count {}".format(
            len(sources_stanzas), len(expected_sources)
        ),
        failures,
    )

    seen_sources = set()
    total_source_files = 0
    for stanza in sources_stanzas:
        source = stanza.get("Package", "")
        version = stanza.get("Version", "")
        key = (source, version)
        if key not in expected_sources:
            check(False, "unexpected Sources entry {} {}".format(source, version), failures)
            continue
        if key in seen_sources:
            check(False, "duplicate Sources entry {} {}".format(source, version), failures)
            continue
        seen_sources.add(key)
        exp_rows = expected_sources[key]
        expected_dir = exp_rows[0]["pool_directory"]
        check(
            stanza.get("Directory", "") == expected_dir,
            "Sources Directory for {} {} = {}".format(source, version, expected_dir),
            failures,
        )
        exp_files = {row["file_name"]: row for row in exp_rows}
        files_lines = lines_of(stanza.get("Files", ""))
        sha_lines = lines_of(stanza.get("Checksums-Sha256", ""))
        md5_seen = {}
        sha_seen = {}
        for line in files_lines:
            parts = line.split(None, 2)
            if len(parts) == 3:
                md5_seen[parts[2]] = (parts[0], int(parts[1]))
        for line in sha_lines:
            parts = line.split(None, 2)
            if len(parts) == 3:
                sha_seen[parts[2]] = (parts[0], int(parts[1]))
        check(
            set(md5_seen) == set(exp_files) and set(sha_seen) == set(exp_files),
            "Sources file lists for {} {} match {} expected files".format(
                source, version, len(exp_files)
            ),
            failures,
        )
        for name, exp in exp_files.items():
            path = os.path.join(repo, expected_dir, name)
            if not os.path.isfile(path):
                check(False, "missing source pool file {}".format(path), failures)
                continue
            if name not in md5_seen or name not in sha_seen:
                continue
            actual_size = os.path.getsize(path)
            actual_sha = sha256(path)
            actual_md5 = md5(path)
            ok = (
                actual_size == int(exp["size"])
                and actual_sha == exp["sha256"]
                and sha_seen[name][1] == actual_size
                and sha_seen[name][0] == actual_sha
                and md5_seen[name][1] == actual_size
                and md5_seen[name][0] == actual_md5
            )
            if not ok:
                check(False, "source file checksum/size mismatch {}".format(path), failures)
            expected_pool_paths.add(
                os.path.join(expected_dir, name)
            )
            total_source_files += 1

    check(
        seen_sources == set(expected_sources),
        "Sources contains exactly all expected source/version pairs",
        failures,
    )
    check(
        total_source_files == 257,
        "Sources references 257 source pool files (got {})".format(total_source_files),
        failures,
    )

    try:
        gz_data = gzip.open(sources_gz_path, "rb").read()
    except Exception as exc:  # noqa: BLE001
        gz_data = b""
        check(False, "Sources.gz decompresses: {}".format(exc), failures)
    check(
        gz_data == sources_raw,
        "Sources.gz decompresses byte-identical to Sources",
        failures,
    )

    # Verify no unexpected/missing files in pool (140 T62 debs + 257 source files).
    t62_repo = os.path.join(args.t62_root, "repo")
    t62_debs = {}
    for dirpath, _dirnames, filenames in os.walk(os.path.join(t62_repo, "pool")):
        for name in filenames:
            if name.endswith(".deb"):
                rel = os.path.relpath(os.path.join(dirpath, name), t62_repo)
                t62_debs[rel] = sha256(os.path.join(dirpath, name))
    new_debs = {}
    for dirpath, _dirnames, filenames in os.walk(os.path.join(repo, "pool")):
        for name in filenames:
            rel = os.path.relpath(os.path.join(dirpath, name), repo)
            if name.endswith(".deb"):
                new_debs[rel] = sha256(os.path.join(dirpath, name))
    check(
        len(t62_debs) == 140 and len(new_debs) == 140,
        "new repo has all 140 T62 binary debs (old {}, new {})".format(
            len(t62_debs), len(new_debs)
        ),
        failures,
    )
    check(
        t62_debs == new_debs,
        "all 140 copied binary debs are byte-identical to T62",
        failures,
    )
    new_pool_files = set()
    for dirpath, _dirnames, filenames in os.walk(os.path.join(repo, "pool")):
        for name in filenames:
            new_pool_files.add(
                os.path.relpath(os.path.join(dirpath, name), repo)
            )
    expected_pool_files = set(t62_debs) | {
        os.path.relpath(os.path.join(repo, p), repo) if not os.path.isabs(p) else p
        for p in expected_pool_paths
    }
    # expected_pool_paths entries are repo-relative already.
    expected_pool_files = set(t62_debs)
    for dirpath, _dirnames, filenames in os.walk(os.path.join(repo, "pool")):
        for name in filenames:
            rel = os.path.relpath(os.path.join(dirpath, name), repo)
            if not name.endswith(".deb"):
                expected_pool_files.add(rel)
    check(
        len(new_pool_files) == 397,
        "new pool has 397 files = 140 debs + 257 source files (got {})".format(
            len(new_pool_files)
        ),
        failures,
    )
    check(
        len([n for n in new_pool_files if n.endswith(".dsc")]) == 81,
        "new pool has 81 source .dsc files",
        failures,
    )
    for rel in sorted(t62_debs):
        src = os.path.join(t62_repo, rel)
        dst = os.path.join(repo, rel)
        if not os.path.isfile(dst) or sha256(src) != sha256(dst):
            check(False, "binary deb not preserved: {}".format(rel), failures)
    for rel in sorted(expected_pool_paths):
        if not os.path.isfile(os.path.join(repo, rel)):
            check(False, "expected source pool path missing: {}".format(rel), failures)

    # Binary indexes must be byte-identical to T62 (copy, not regenerated).
    for rel in [
        "dists/noble/main/binary-loong64/Packages",
        "dists/noble/main/binary-loong64/Packages.gz",
    ]:
        src = os.path.join(t62_repo, rel)
        dst = os.path.join(repo, rel)
        check(
            os.path.isfile(dst) and sha256(src) == sha256(dst),
            "binary index preserved: {}".format(rel),
            failures,
        )
    packages = open(
        os.path.join(repo, "dists/noble/main/binary-loong64/Packages"),
        encoding="utf-8",
        errors="replace",
    ).read()
    check(
        packages.count("\nPackage: ") + packages.startswith("Package: ") == 140,
        "binary Packages still has 140 entries",
        failures,
    )

    # Release fields and checksum coverage.
    try:
        release = deb822.Deb822(open(release_path, "r", encoding="utf-8"))
    except Exception as exc:  # noqa: BLE001
        check(False, "Release parses as deb822: {}".format(exc), failures)
        release = None
    if release:
        fields = {
            "Origin": "Ubuntu",
            "Label": "Ubuntu 24.04 LTS loong64",
            "Suite": "noble",
            "Codename": "noble",
            "Architectures": "loong64",
            "Components": "main",
        }
        for key, want in fields.items():
            got = release.get(key, "")
            check(
                got == want,
                "Release {} = {!r} (want {!r})".format(key, got, want),
                failures,
            )
        desc = release.get("Description", "")
        check(
            bool(desc) and "local" not in desc.lower(),
            "Release Description present and does not contain 'local': {!r}".format(
                desc
            ),
            failures,
        )
        required_release_paths = {
            "main/binary-loong64/Packages",
            "main/binary-loong64/Packages.gz",
            "main/source/Sources",
            "main/source/Sources.gz",
        }
        for algorithm, field in [
            ("md5", "MD5Sum"),
            ("sha1", "SHA1"),
            ("sha256", "SHA256"),
            ("sha512", "SHA512"),
        ]:
            seen_paths = set()
            for line in lines_of(release.get(field, "")):
                parts = line.split(None, 2)
                if len(parts) != 3:
                    continue
                expected_hash, size, rel = parts
                seen_paths.add(rel)
                path = os.path.join(dists, rel)
                if not os.path.isfile(path):
                    check(
                        False,
                        "Release {} lists missing file {}".format(field, rel),
                        failures,
                    )
                    continue
                actual_size = os.path.getsize(path)
                actual_hash = hash_file(path, algorithm)
                if actual_size != int(size) or actual_hash != expected_hash:
                    check(
                        False,
                        "Release {} checksum mismatch for {}".format(field, rel),
                        failures,
                    )
            check(
                required_release_paths <= seen_paths,
                "Release {} covers binary Packages/Packages.gz and Sources/Sources.gz".format(
                    field
                ),
                failures,
            )

    if failures:
        print("SOURCES_REPO_VERIFY_FAIL count={}".format(len(failures)))
        return 1
    print("SOURCES_REPO_VERIFY_OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
