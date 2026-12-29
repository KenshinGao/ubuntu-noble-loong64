#!/usr/bin/env python3
"""T88: download and verify Ubuntu noble sources for python3.12 deps."""

import gzip
import hashlib
import os
import re
import shutil
import subprocess
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
META = os.path.join(ROOT, "data/raw/t86-sources/meta")
SRCROOT = os.path.join(ROOT, "data/raw/t88-sources")
REPORTS = os.path.join(ROOT, "reports/work")
ARCHIVE = "https://archive.ubuntu.com/ubuntu"
KEYRINGS = [
    "/usr/share/keyrings/ubuntu-archive-keyring.gpg",
    "/usr/share/keyrings/debian-keyring.gpg",
]

SELECTED = [
    ("gdbm", "noble", "main", "1.23-5.1build1"),
    ("bluez", "noble-updates", "main", "5.72-0ubuntu5.8"),
    ("libnsl", "noble", "main", "1.3.0-3build3"),
    ("sqlite3", "noble-updates", "main", "3.45.1-1ubuntu2.12"),
    ("gpm", "noble", "main", "1.20.7-11"),
    ("valgrind-if-available", "noble", "universe", "3.18.1-1-1"),
    ("libical3", "noble", "main", "3.0.17-1.1build3"),
    ("python-docutils", "noble", "main", "0.20.1+dfsg-3"),
    ("alsa-lib", "noble-updates", "main", "1.2.11-1ubuntu0.6"),
    ("ell", "noble", "universe", "0.64-1"),
    ("libtirpc", "noble", "main", "1.3.4+ds-1.1build1"),
    ("tcl8.6", "noble", "main", "8.6.14+dfsg-1build1"),
    ("lynx", "noble", "universe", "2.9.0rel.0-2build2"),
    ("brotli", "noble-updates", "main", "1.1.0-2ubuntu0.1"),
]


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def fetch(url, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    subprocess.run(
        ["curl", "-fsSL", url, "-o", path],
        check=True,
    )


def gpgv_detached(release_gpg, release, keyring):
    return subprocess.run(
        ["gpgv", "--keyring", keyring, release_gpg, release],
        capture_output=True, text=True,
    )


def verify_dsc(dsc_path):
    attempts = []
    for keyring in KEYRINGS:
        if not os.path.isfile(keyring):
            continue
        with tempfile.TemporaryDirectory(prefix="t86-gpg-") as home:
            proc = subprocess.run(
                [
                    "gpg", "--batch", "--verify", "--homedir", home,
                    "--no-default-keyring", "--keyring", keyring,
                    dsc_path,
                ],
                capture_output=True, text=True,
            )
            text = (proc.stderr + proc.stdout).strip ()
            attempts.append((keyring, proc.returncode, text))
            if proc.returncode == 0:
                return keyring, proc.returncode, text
    if attempts:
        keyring, rc, text = attempts[-1]
        return keyring, rc, " | ".join(
            line for line in text.splitlines() if line.strip()
        )
    return "", 1, "no existing database keyring available"


def parse_release_sha256(text):
    out = {}
    in_sha = False
    for line in text.splitlines():
        if line == "SHA256:":
            in_sha = True
            continue
        if in_sha:
            if not line.strip():
                break
            match = re.match(r"^ ([0-9a-f]{64}) +(\d+) ([^ ]+)$", line)
            if match:
                out[match.group(3)] = match.group(1)
    return out


def parse_sources(text):
    for stanza in text.strip("\n").split("\n\n"):
        fields = {}
        files = {}
        current = None
        for line in stanza.splitlines():
            if line and not line[0].isspace() and ":" in line:
                key, _, value = line.partition(":")
                key = key.strip()
                value = value.lstrip()
                if key in ("Files", "Checksums-Sha256"):
                    current = key
                    files.setdefault(key, [])
                    if value:
                        files[key].append(value)
                else:
                    current = None
                    fields.setdefault(key, value)
            elif line.startswith(" ") and current:
                files[current].append(line.strip())
        for entry in files.get("Checksums-Sha256", []):
            parts = entry.split()
            if len(parts) == 3:
                files.setdefault("sha256", {})[parts[2]] = {
                    "sha256": parts[0],
                    "size": int(parts[1]),
                }
        yield fields, files


def main():
    os.makedirs(META, exist_ok=True)
    release_rows = []
    source_rows = []
    file_rows = []
    index_cache = {}
    for pocket in ["noble", "noble-updates", "noble-security"]:
        pocket_dir = os.path.join(META, pocket)
        os.makedirs(pocket_dir, exist_ok=True)
        release_url = f"{ARCHIVE}/dists/{pocket}/Release"
        release_gpg_url = release_url + ".gpg"
        release_path = os.path.join(pocket_dir, "Release")
        release_gpg_path = os.path.join(pocket_dir, "Release.gpg")
        if not os.path.isfile(release_path):
            fetch(release_url, release_path)
        if not os.path.isfile(release_gpg_path):
            fetch(release_gpg_url, release_gpg_path)
        proc = gpgv_detached(release_gpg_path, release_path, KEYRINGS[0])
        release_text = open(release_path).read()
        release_hashes = parse_release_sha256(release_text)
        release_status = (proc.stderr + proc.stdout).strip()
        for comp in ["main", "universe"]:
            sources_url = (
                f"{ARCHIVE}/dists/{pocket}/{comp}/source/Sources.gz"
            )
            sources_path = os.path.join(pocket_dir, f"{comp}-Sources.gz")
            if not os.path.isfile(sources_path):
                fetch(sources_url, sources_path)
            key = f"{comp}/source/Sources.gz"
            expected = release_hashes.get(key, "")
            got = sha256(sources_path)
            if expected != got:
                raise SystemExit(
                    f"Sources checksum mismatch: {pocket}/{comp}: "
                    f"expected {expected} got {got}"
                )
            if (pocket, comp) not in index_cache:
                index_cache[(pocket, comp)] = gzip.open(
                    sources_path, "rt", errors="replace"
                ).read()
        release_rows.append({
            "pocket": pocket,
            "release_url": release_url,
            "release_sha256": sha256(release_path),
            "release_gpg_sha256": sha256(release_gpg_path),
            "gpgv_rc": proc.returncode,
            "gpgv_status": " | ".join(
                line.strip() for line in release_status.splitlines()
                if line.strip()
            ),
            "sources_sha256_verified": "yes",
        })
    index_data = {}
    for (pocket, comp), text in index_cache.items():
        for fields, files in parse_sources(text):
            name = fields.get("Package", "")
            version = fields.get("Version", "")
            index_data[(name, pocket, comp, version)] = (
                fields, files
            )
    for name, pocket, comp, version in SELECTED:
        key = (name, pocket, comp, version)
        if key not in index_data:
            raise SystemExit(f"selected source not in index: {key}")
        fields, files = index_data[key]
        directory = fields.get("Directory", "")
        sha_map = files.get("sha256", {})
        if not directory or not sha_map:
            raise SystemExit(f"missing Directory/Checksums-Sha256: {key}")
        local_dir = os.path.join(
            SRCROOT, name, version
        )
        os.makedirs(local_dir, exist_ok=True)
        dsc_name = f"{name}_{version}.dsc"
        dsc_path = os.path.join(local_dir, dsc_name)
        dsc_url = ""
        all_ok = True
        for filename, meta in sorted(sha_map.items()):
            url = f"{ARCHIVE}/{directory}/{filename}"
            path = os.path.join(local_dir, filename)
            if not os.path.isfile(path):
                fetch(url, path)
            got = sha256(path)
            ok = got == meta["sha256"]
            if not ok:
                all_ok = False
            if filename == dsc_name:
                dsc_url = url
            file_rows.append({
                "source": name,
                "version": version,
                "pocket": pocket,
                "component": comp,
                "url": url,
                "file": filename,
                "sha256": got,
                "size": meta["size"],
                "verified": "yes" if ok else "no",
                "source_index": f"{pocket}/{comp}/Sources.gz",
            })
        if not os.path.isfile(dsc_path):
            raise SystemExit(f"dsc missing after download: {dsc_path}")
        keyring, dsc_rc, dsc_status = verify_dsc(dsc_path)
        source_rows.append({
            "source": name,
            "version": version,
            "pocket": pocket,
            "component": comp,
            "directory": directory,
            "dsc_file": dsc_name,
            "dsc_url": dsc_url,
            "dsc_sha256": sha256(dsc_path),
            "dsc_gpg_rc": dsc_rc,
            "dsc_gpg_keyring": keyring,
            "dsc_gpg_status": " | ".join(
                line.strip() for line in dsc_status.splitlines()
                if line.strip()
            ),
            "all_files_verified": "yes" if all_ok else "no",
            "file_count": len(sha_map),
            "local_dir": os.path.relpath(local_dir, ROOT),
        })
    def write(path, rows, fields):
        import csv
        with open(path, "w", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t")
            writer.writeheader()
            writer.writerows(rows)
    write(
        os.path.join(REPORTS, "t88-release-verification.tsv"),
        release_rows,
        ["pocket", "release_url", "release_sha256", "release_gpg_sha256",
         "gpgv_rc", "gpgv_status", "sources_sha256_verified"],
    )
    write(
        os.path.join(REPORTS, "t88-source-manifest.tsv"),
        source_rows,
        ["source", "version", "pocket", "component", "directory", "dsc_file",
         "dsc_url", "dsc_sha256", "dsc_gpg_rc", "dsc_gpg_keyring",
         "dsc_gpg_status", "all_files_verified", "file_count", "local_dir"],
    )
    write(
        os.path.join(REPORTS, "t88-source-files.tsv"),
        file_rows,
        ["source", "version", "pocket", "component", "url", "file", "sha256",
         "size", "verified", "source_index"],
    )
    print("sources", len(source_rows), "files", len(file_rows))
    for row in release_rows:
        print("release", row["pocket"], "gpgv_rc", row["gpgv_rc"])
    for row in source_rows:
        print(row["source"], row["version"], "files_verified", row["all_files_verified"],
              "dsc_gpg_rc", row["dsc_gpg_rc"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
