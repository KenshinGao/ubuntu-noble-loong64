#!/usr/bin/env bash
# T67b: build-host integrity and consumability checks for the source-enabled
# M3 APT repository.  Uses only a temporary apt state directory; never installs
# host packages, never touches T62/T64/T63, and never runs QEMU.
set -euo pipefail
export LC_ALL=C

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUTROOT="${OUTROOT:-$REPO/data/processed/ubuntu-noble-loong64-apt-repo-release}"
T62_ROOT="${T62_ROOT:-$REPO/data/processed/ubuntu-noble-loong64-apt-repo}"
REPO_DIR="$OUTROOT/repo"
LOG="$REPO/reports/work/m3-sources-verify.log"
T62_PRESERVED_LOG="$REPO/reports/work/m3-sources-t62-preserved.log"
MANIFEST_LOG="$REPO/reports/work/m3-sources-manifest-verify.log"
DPKG_SCAN_LOG="$REPO/reports/work/m3-sources-dpkg-scansources.log"
APT_UPDATE_LOG="$REPO/reports/work/m3-sources-apt-update.log"
APT_SHOWSRC_LOG="$REPO/reports/work/m3-sources-apt-showsrc.log"
APT_SOURCE_LOG="$REPO/reports/work/m3-sources-apt-source.log"
APT_EXTRACT_LOG="$REPO/reports/work/m3-sources-apt-source-extract.log"

[ -d "$REPO_DIR/dists/noble" ] || { echo "ERROR: new repo missing: $REPO_DIR" >&2; exit 1; }
[ -d "$T62_ROOT/repo/dists/noble" ] || { echo "ERROR: T62 repo missing" >&2; exit 1; }
[ -f "$OUTROOT/ubuntu-noble-loong64-archive-keyring.gpg" ] || {
  echo "ERROR: archive keyring missing in new repo root" >&2; exit 1; }
for t in apt-get apt-cache dpkg-scansources dpkg-source sha256sum gpgv; do
  command -v "$t" >/dev/null || { echo "ERROR: missing host tool: $t" >&2; exit 1; }
done

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

mkdir -p "$TMP/etc/apt/sources.list.d" "$TMP/etc/apt/preferences.d" \
  "$TMP/var/lib/apt/lists/partial" "$TMP/var/cache/apt/archives/partial" \
  "$TMP/var/lib/dpkg" "$TMP/var/log/apt" "$TMP/src" "$TMP/src_extract"
: > "$TMP/var/lib/dpkg/status"

KEY="$OUTROOT/ubuntu-noble-loong64-archive-keyring.gpg"
cat > "$TMP/etc/apt/sources.list" <<EOF
deb [signed-by=$KEY] file:$REPO_DIR noble main
deb-src [signed-by=$KEY] file:$REPO_DIR noble main
EOF

APT_OPTS=(
  -o "Dir::Etc=$TMP/etc/apt"
  -o "Dir::State=$TMP/var/lib/apt"
  -o "Dir::Cache=$TMP/var/cache/apt"
  -o "Dir::Log=$TMP/var/log/apt"
  -o "Dir::State::status=$TMP/var/lib/dpkg/status"
  -o "APT::Architecture=loong64"
  -o "APT::Architectures::=loong64"
  -o "APT::Sandbox::User=root"
  -o "Acquire::Languages=none"
  -o "Acquire::Retries=0"
)

mkdir -p "$REPO/reports/work"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1

echo "# T67b source-enabled release repo verification"
echo "date: $(date -Is)"
echo "outroot: $OUTROOT"
echo "repo_dir: $REPO_DIR"
echo "temp_apt_root: $TMP"
echo

echo "== T62 original preservation (sha256sum -c of T62 SHA256SUMS) =="
( cd "$T62_ROOT" && sha256sum -c SHA256SUMS ) > "$T62_PRESERVED_LOG" 2>&1
tail -3 "$T62_PRESERVED_LOG"
echo "T62_SHA256SUMS_VERIFY_OK entries=$(wc -l < "$T62_PRESERVED_LOG")"
echo

echo "== new-repo outer manifest (sha256sum -c SHA256SUMS) =="
( cd "$OUTROOT" && sha256sum -c SHA256SUMS ) > "$MANIFEST_LOG" 2>&1
tail -3 "$MANIFEST_LOG"
echo "NEW_REPO_SHA256SUMS_VERIFY_OK entries=$(wc -l < "$MANIFEST_LOG")"
echo

echo "== gpgv result recorded by builder =="
[ "$(grep -c 'Good signature' "$OUTROOT/signature-verify.log")" = "2" ] || {
  echo "ERROR: expected two Good signature lines in signature-verify.log" >&2
  exit 1
}
echo "GPGV_GOOD_SIGNATURES=2 ($OUTROOT/signature-verify.log)"
echo

echo "== independent dpkg-scansources parse of source pool =="
dpkg-scansources "$REPO_DIR/pool" > "$TMP/dpkg-scansources.out" 2> "$TMP/dpkg-scansources.err"
scan_count="$(grep -c '^Package:' "$TMP/dpkg-scansources.out")"
{
  echo "dpkg_scansources_stanzas=$scan_count"
  echo "expected=81"
  echo "--- stderr ---"
  head -20 "$TMP/dpkg-scansources.err"
} > "$DPKG_SCAN_LOG"
cat "$DPKG_SCAN_LOG"
[ "$scan_count" = "81" ] || { echo "ERROR: dpkg-scansources count mismatch" >&2; exit 1; }
echo

echo "== temporary apt update (file: repo, temp state, signed-by copied keyring) =="
apt-get "${APT_OPTS[@]}" update > "$APT_UPDATE_LOG" 2>&1
cat "$APT_UPDATE_LOG"
grep -q 'noble/main Sources' "$APT_UPDATE_LOG" || {
  echo "ERROR: apt update did not fetch Sources" >&2; exit 1; }
grep -q 'noble/main loong64 Packages' "$APT_UPDATE_LOG" || {
  echo "ERROR: apt update did not fetch Packages" >&2; exit 1; }
echo "APT_UPDATE_OK"
echo

echo "== apt-cache showsrc (normal, signed-dsc, epoch, parenthesized Source cases) =="
apt-cache "${APT_OPTS[@]}" showsrc acl gmp lvm2 util-linux db5.3 zlib \
  > "$APT_SHOWSRC_LOG" 2>&1
for line in \
  'Package: acl' 'Version: 2.3.2-1build1.1' 'Directory: pool/main/a/acl' \
  'Package: gmp' 'Version: 2:6.3.0+dfsg-2ubuntu6.1' 'Directory: pool/main/g/gmp' \
  'Package: lvm2' 'Version: 2.03.16-3ubuntu3.2' 'Directory: pool/main/l/lvm2' \
  'Package: util-linux' 'Version: 2.39.3-9ubuntu6.7' 'Directory: pool/main/u/util-linux' \
  'Package: db5.3' 'Version: 5.3.28+dfsg2-7' 'Directory: pool/main/d/db5.3' \
  'Package: zlib' 'Version: 1:1.3.dfsg-3.1ubuntu2.3' 'Directory: pool/main/z/zlib'; do
  grep -Fqx "$line" "$APT_SHOWSRC_LOG" || {
    echo "ERROR: showsrc missing expected line: $line" >&2
    exit 1
  }
done
echo "APT_SHOWSRC_OK (acl, db5.3, gmp, lvm2, util-linux, zlib)"
echo

echo "== apt-get source --download-only (multiple source cases, temp cwd) =="
: > "$APT_SOURCE_LOG"
for pkg in acl db5.3 gmp lvm2 util-linux; do
  echo "### apt-get source --download-only $pkg" >> "$APT_SOURCE_LOG"
  if ! ( cd "$TMP/src" && apt-get "${APT_OPTS[@]}" source --download-only "$pkg" ) >> "$APT_SOURCE_LOG" 2>&1; then
    tail -60 "$APT_SOURCE_LOG"
    echo "ERROR: apt-get source --download-only failed for $pkg" >&2
    exit 1
  fi
  echo "APT_SOURCE_DOWNLOAD_OK $pkg"
done
echo

echo "== apt-get source full extraction (acl, temp cwd; no host install) =="
( cd "$TMP/src_extract" && apt-get "${APT_OPTS[@]}" source acl ) > "$APT_EXTRACT_LOG" 2>&1
[ -d "$TMP/src_extract/acl-2.3.2" ] || {
  echo "ERROR: acl source tree was not extracted" >&2; exit 1; }
grep -q 'dpkg-source: info: extracting acl' "$APT_EXTRACT_LOG" || {
  echo "ERROR: dpkg-source extraction line missing" >&2; exit 1; }
tail -8 "$APT_EXTRACT_LOG"
echo "APT_SOURCE_EXTRACT_OK acl-2.3.2"
echo

echo "T67B_SOURCES_REPO_VERIFY_OK"
echo "verify_log=$LOG"
echo "apt_update_log=$APT_UPDATE_LOG"
echo "apt_showsrc_log=$APT_SHOWSRC_LOG"
echo "apt_source_log=$APT_SOURCE_LOG"
echo "apt_source_extract_log=$APT_EXTRACT_LOG"
echo "t62_preserved_log=$T62_PRESERVED_LOG"
echo "manifest_verify_log=$MANIFEST_LOG"
echo "dpkg_scansources_log=$DPKG_SCAN_LOG"
