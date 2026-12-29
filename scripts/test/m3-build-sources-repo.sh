#!/usr/bin/env bash
# T67b: build a source-enabled copy of the T62 signed APT repository.
#
# Reads the T62 repository (never modifies it), copies the 140 binary debs and
# public keyrings into a NEW repository tree, adds all resolved source pool
# files, generates dists/noble/main/source/Sources(.gz), regenerates formal
# Release metadata (no "local"), and signs InRelease/Release.gpg with the T62
# project key.  The private key stays in the gitignored .secrets directory.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUTROOT="${OUTROOT:-$REPO/data/processed/ubuntu-noble-loong64-apt-repo-release}"
T62_ROOT="${T62_ROOT:-$REPO/data/processed/ubuntu-noble-loong64-apt-repo}"
REPO_DIR="$OUTROOT/repo"
INVENTORY="$REPO/reports/work/m3-sources-inventory.tsv"
RESOLUTION="$REPO/reports/work/m3-sources-resolution.tsv"
FILES_TSV="$REPO/reports/work/m3-sources-pool-files.tsv"
MISSING_TSV="$REPO/reports/work/m3-sources-missing.tsv"
RESOLVER="$REPO/scripts/test/m3-resolve-sources.py"
VERIFY_PY="$REPO/scripts/test/m3-verify-sources-repo.py"
LOG="$REPO/reports/work/m3-sources-repo-build.log"
CHECK_LOG="$REPO/reports/work/m3-sources-metadata-check.log"
INTEGRITY_LOG="$REPO/reports/work/m3-sources-integrity.log"
APT_SOURCES_LOG="$REPO/reports/work/m3-sources-apt-ftparchive-sources.log"

KEYHOME="${M3_SIGNING_GNUPGHOME:-$REPO/.secrets/ubuntu-noble-loong64-archive-gnupg}"
PASSPHRASE_FILE="${M3_SIGNING_PASSPHRASE_FILE:-$KEYHOME/passphrase}"
KEY_FPR_FILE="$T62_ROOT/ubuntu-noble-loong64-archive-key-fingerprint.txt"
KEYRING_FILE="$T62_ROOT/ubuntu-noble-loong64-archive-keyring.gpg"
KEYRING_ASC="$T62_ROOT/ubuntu-noble-loong64-archive-keyring.asc"
UNRELATED_KEYRING="$T62_ROOT/ubuntu-noble-loong64-unrelated-keyring.gpg"
UNRELATED_ASC="$T62_ROOT/ubuntu-noble-loong64-unrelated-keyring.asc"
UNRELATED_FPR="$T62_ROOT/ubuntu-noble-loong64-unrelated-key-fingerprint.txt"

case "$OUTROOT" in
  "$REPO/data/processed/ubuntu-noble-loong64-apt-repo-release") ;;
  *) echo "ERROR: OUTROOT must be $REPO/data/processed/ubuntu-noble-loong64-apt-repo-release" >&2; exit 1 ;;
esac
if [ -e "$OUTROOT" ]; then
  echo "ERROR: output already exists (preserve it; choose a fresh destination): $OUTROOT" >&2
  exit 1
fi
case "$T62_ROOT" in
  "$REPO/data/processed/ubuntu-noble-loong64-apt-repo") ;;
  *) echo "ERROR: T62_ROOT must be $REPO/data/processed/ubuntu-noble-loong64-apt-repo" >&2; exit 1 ;;
esac
[ -d "$T62_ROOT/repo/dists/noble" ] || { echo "ERROR: T62 repo missing" >&2; exit 1; }
for f in "$INVENTORY" "$KEY_FPR_FILE" "$KEYRING_FILE" "$KEYRING_ASC" \
         "$UNRELATED_KEYRING" "$UNRELATED_ASC" "$UNRELATED_FPR"; do
  [ -f "$f" ] || { echo "ERROR: missing input: $f" >&2; exit 1; }
done
case "$KEYHOME" in
  "$REPO/.secrets/"*) ;;
  *) echo "ERROR: signing key home must be under gitignored .secrets" >&2; exit 1 ;;
esac
[ -d "$KEYHOME" ] || { echo "ERROR: signing key home missing: $KEYHOME" >&2; exit 1; }
[ -r "$PASSPHRASE_FILE" ] || { echo "ERROR: signing passphrase file unreadable" >&2; exit 1; }
for t in python3 apt-ftparchive gpg gpgv gzip sha256sum; do
  command -v "$t" >/dev/null || { echo "ERROR: missing host tool: $t" >&2; exit 1; }
done

mkdir -p "$REPO/reports/work"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1

echo "# T67b source-enabled release APT repo build"
echo "date: $(date -Is)"
echo "outroot: $OUTROOT"
echo "t62_root: $T62_ROOT"
echo "repo_dir: $REPO_DIR"
echo "key_home_gitignored_path: $KEYHOME"
echo "private_key_outside_repo: yes"
echo

echo "== source resolution (bounded local search; no fabrication) =="
python3 "$RESOLVER" \
  --inventory "$INVENTORY" \
  --resolution-out "$RESOLUTION" \
  --files-out "$FILES_TSV" \
  --missing-out "$MISSING_TSV"
if grep -q $'\tUNRESOLVED' "$RESOLUTION" || [ -s "$MISSING_TSV" ]; then
  # The header-only TSV is acceptable; any data row means a real gap.
  if [ "$(wc -l < "$MISSING_TSV")" -gt 1 ]; then
    echo "ERROR: unresolved sources present; see $MISSING_TSV" >&2
    exit 1
  fi
fi
echo

echo "== signing key and T62 public keyrings =="
key_fpr="$(tr -d '[:space:]' < "$KEY_FPR_FILE")"
[ -n "$key_fpr" ] || { echo "ERROR: empty key fingerprint" >&2; exit 1; }
secret_fpr="$(GNUPGHOME="$KEYHOME" gpg --batch --with-colons --list-secret-keys 2>/dev/null \
  | awk -F: '$1=="fpr"{print $10; exit}')"
[ "$secret_fpr" = "$key_fpr" ] || {
  echo "ERROR: signing key in key home does not match T62 archive fingerprint" >&2
  exit 1
}
echo "signing_key_fpr=$key_fpr"
echo "signing_key_matches_t62=yes"
echo "passphrase_file_present=yes (content never logged)"
echo

echo "== copy T62 repository and public keys (T62 original untouched) =="
mkdir -p "$OUTROOT"
cp -a "$T62_ROOT/repo" "$OUTROOT/repo"
for f in "$KEYRING_FILE" "$KEYRING_ASC" "$KEY_FPR_FILE" \
         "$UNRELATED_KEYRING" "$UNRELATED_ASC" "$UNRELATED_FPR"; do
  install -m 0644 "$f" "$OUTROOT/$(basename "$f")"
done
t62_debs="$(find "$T62_ROOT/repo/pool" -type f -name '*.deb' | wc -l)"
new_debs="$(find "$OUTROOT/repo/pool" -type f -name '*.deb' | wc -l)"
echo "t62_debs=$t62_debs copied_debs=$new_debs"
[ "$t62_debs" = "140" ] || { echo "ERROR: T62 expected 140 debs, got $t62_debs" >&2; exit 1; }
[ "$new_debs" = "140" ] || { echo "ERROR: copied repo expected 140 debs, got $new_debs" >&2; exit 1; }
for rel in \
  dists/noble/main/binary-loong64/Packages \
  dists/noble/main/binary-loong64/Packages.gz; do
  cmp -s "$T62_ROOT/repo/$rel" "$OUTROOT/repo/$rel" || {
    echo "ERROR: binary index changed during copy: $rel" >&2
    exit 1
  }
done
rm -f "$OUTROOT/repo/dists/noble/Release" \
      "$OUTROOT/repo/dists/noble/InRelease" \
      "$OUTROOT/repo/dists/noble/Release.gpg"
echo "old_release_removed_from_copy=yes"
echo

echo "== stage 257 source pool files (81 .dsc + referenced tarballs/signatures) =="
python3 - "$REPO" "$OUTROOT/repo" "$FILES_TSV" <<'PY'
import csv
import hashlib
import os
import shutil
import sys

root, repo_dir, files_tsv = sys.argv[1:4]


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


copied = 0
present = 0
total_bytes = 0
with open(files_tsv, newline="", encoding="utf-8") as handle:
    for row in csv.DictReader(handle, delimiter="\t"):
        src = os.path.join(root, row["source_file_path"])
        dest = os.path.join(repo_dir, row["pool_directory"], row["file_name"])
        expected_sha = row["sha256"]
        expected_size = int(row["size"])
        total_bytes += expected_size
        if not os.path.isfile(src):
            raise SystemExit("ERROR: source file missing: {}".format(src))
        if os.path.exists(dest):
            if not os.path.isfile(dest) or sha256(dest) != expected_sha:
                raise SystemExit("ERROR: refused overwrite of different file: {}".format(dest))
            present += 1
            continue
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        shutil.copy2(src, dest)
        if os.path.getsize(dest) != expected_size or sha256(dest) != expected_sha:
            raise SystemExit("ERROR: copied source checksum mismatch: {}".format(dest))
        copied += 1
print(
    "source_pool_files_copied={} present={} total_bytes={}".format(
        copied, present, total_bytes
    )
)
PY
echo

echo "== generate Sources / Sources.gz =="
mkdir -p "$OUTROOT/repo/dists/noble/main/source"
( cd "$OUTROOT/repo" && apt-ftparchive sources pool > "$OUTROOT/repo/dists/noble/main/source/Sources" ) \
  2> "$APT_SOURCES_LOG"
gzip -9 -c "$OUTROOT/repo/dists/noble/main/source/Sources" \
  > "$OUTROOT/repo/dists/noble/main/source/Sources.gz"
expected_source_count="$(awk -F'\t' 'NR>1{print $1"\t"$2}' "$FILES_TSV" | sort -u | wc -l)"
actual_source_count="$(grep -c '^Package:' "$OUTROOT/repo/dists/noble/main/source/Sources")"
echo "expected_unique_source_count=$expected_source_count actual_Sources_stanzas=$actual_source_count"
[ "$expected_source_count" = "81" ] || { echo "ERROR: expected 81 unique sources, got $expected_source_count" >&2; exit 1; }
[ "$actual_source_count" = "$expected_source_count" ] || {
  echo "ERROR: Sources stanza count mismatch" >&2
  exit 1
}
echo "Sources_printf_bytes=$(wc -c < "$OUTROOT/repo/dists/noble/main/source/Sources")"
echo "Sources_gz_bytes=$(wc -c < "$OUTROOT/repo/dists/noble/main/source/Sources.gz")"
echo

echo "== generate formal Release (Origin Ubuntu / Label Ubuntu 24.04 LTS loong64 / no local) =="
RELEASE_TMP="$(mktemp "$OUTROOT/.Release.XXXXXX")"
(
  cd "$OUTROOT/repo"
  apt-ftparchive \
    -o APT::FTPArchive::Release::Origin="Ubuntu" \
    -o APT::FTPArchive::Release::Label="Ubuntu 24.04 LTS loong64" \
    -o APT::FTPArchive::Release::Suite="noble" \
    -o APT::FTPArchive::Release::Codename="noble" \
    -o APT::FTPArchive::Release::Architectures="loong64" \
    -o APT::FTPArchive::Release::Components="main" \
    -o APT::FTPArchive::Release::Description="Ubuntu 24.04 LTS loong64 APT archive" \
    release dists/noble > "$RELEASE_TMP"
)
mv "$RELEASE_TMP" "$OUTROOT/repo/dists/noble/Release"
chmod 0644 "$OUTROOT/repo/dists/noble/Release"
if grep -qE '^Description:.*[Ll]ocal' "$OUTROOT/repo/dists/noble/Release"; then
  echo "ERROR: Release Description still contains local" >&2
  exit 1
fi
grep -E '^(Origin|Label|Suite|Codename|Architectures|Components|Description):' \
  "$OUTROOT/repo/dists/noble/Release"
echo

echo "== sign InRelease and Release.gpg with T62 project key =="
GNUPGHOME="$KEYHOME" gpg --batch --no-tty --yes --pinentry-mode loopback \
  --passphrase-file "$PASSPHRASE_FILE" --local-user "$key_fpr" \
  --digest-algo SHA512 --clearsign \
  --output "$OUTROOT/repo/dists/noble/InRelease" \
  "$OUTROOT/repo/dists/noble/Release"
GNUPGHOME="$KEYHOME" gpg --batch --no-tty --yes --pinentry-mode loopback \
  --passphrase-file "$PASSPHRASE_FILE" --local-user "$key_fpr" \
  --digest-algo SHA512 --armor --detach-sign \
  --output "$OUTROOT/repo/dists/noble/Release.gpg" \
  "$OUTROOT/repo/dists/noble/Release"
echo

echo "== gpgv verification (T62 public keyring) =="
VERIFY_LOG="$OUTROOT/signature-verify.log"
: > "$VERIFY_LOG"
gpgv --keyring "$OUTROOT/ubuntu-noble-loong64-archive-keyring.gpg" \
  "$OUTROOT/repo/dists/noble/InRelease" >> "$VERIFY_LOG" 2>&1
gpgv --keyring "$OUTROOT/ubuntu-noble-loong64-archive-keyring.gpg" \
  "$OUTROOT/repo/dists/noble/Release.gpg" \
  "$OUTROOT/repo/dists/noble/Release" >> "$VERIFY_LOG" 2>&1
cat "$VERIFY_LOG"
echo

echo "== release metadata checker =="
APT_REPO_DIR="$OUTROOT/repo" \
  bash "$REPO/scripts/release/check-apt-release-metadata.sh" \
  "$OUTROOT/repo/dists/noble/Release" > "$CHECK_LOG" 2>&1
APT_REPO_DIR="$OUTROOT/repo" \
  bash "$REPO/scripts/release/check-apt-release-metadata.sh" \
  "$OUTROOT/repo/dists/noble/InRelease" >> "$CHECK_LOG" 2>&1
cat "$CHECK_LOG"
echo

echo "== internal integrity verification =="
if ! python3 "$VERIFY_PY" \
  --outroot "$OUTROOT" \
  --t62-root "$T62_ROOT" \
  --files-tsv "$FILES_TSV" > "$INTEGRITY_LOG" 2>&1; then
  tail -60 "$INTEGRITY_LOG"
  echo "ERROR: internal integrity verification failed" >&2
  exit 1
fi
tail -5 "$INTEGRITY_LOG"
echo

echo "== convenience top-level symlinks for the new repo root =="
ln -s repo/dists "$OUTROOT/dists"
ln -s repo/pool "$OUTROOT/pool"
echo "created: $OUTROOT/dists -> repo/dists, $OUTROOT/pool -> repo/pool"
echo

echo "== SHA256SUMS for the new tree (T62 manifest style; includes signature-verify.log) =="
(
  cd "$OUTROOT"
  find . -type f ! -name SHA256SUMS -print0 \
    | sort -z \
    | xargs -0 sha256sum
) > "$OUTROOT/SHA256SUMS"
cp "$OUTROOT/SHA256SUMS" "$REPO/reports/work/m3-sources-repo-files.sha256"
echo "sha256sums_entries=$(wc -l < "$OUTROOT/SHA256SUMS")"
echo

echo "T67B_SOURCES_REPO_BUILD_OK"
echo "report_repo=$OUTROOT"
echo "repo_dir=$REPO_DIR"
echo "build_log=$LOG"
echo "metadata_check_log=$CHECK_LOG"
echo "integrity_log=$INTEGRITY_LOG"
