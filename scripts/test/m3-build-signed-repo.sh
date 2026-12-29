#!/usr/bin/env bash
# M3: build a signed local APT repository from the selected workspace-built
# Ubuntu Noble loong64 packages, with the private signing key kept in the
# gitignored workspace .secrets directory.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUTROOT="${OUTROOT:-$REPO/data/processed/ubuntu-noble-loong64-apt-repo}"
REPO_DIR="$OUTROOT/repo"
LOG="${M3_REPO_BUILD_LOG:-$REPO/reports/work/m3-signed-repo-build.log}"
SELECT_PY="$REPO/scripts/test/m3-select-repo-packages.py"
T55_MANIFEST="$REPO/reports/work/m2-systemd-dpkg-install-manifest.csv"
T60_DEBS="$REPO/reports/work/m2-systemd-uefi-rootfs-t60-debs.tsv"
T60_EXPECTED="$REPO/reports/work/m2-systemd-uefi-rootfs-t60-expected-versions.tsv"
T57_DASH="$REPO/data/processed/m2-t57/dash/dash_0.5.12-6ubuntu5_loong64.deb"
PROVENANCE="$REPO/reports/work/m3-repo-provenance.tsv"
MANIFEST="$REPO/reports/work/m3-signed-repo-files.sha256"

KEYHOME="${M3_SIGNING_GNUPGHOME:-$REPO/.secrets/ubuntu-noble-loong64-archive-gnupg}"
PASSPHRASE_FILE="${M3_SIGNING_PASSPHRASE_FILE:-$KEYHOME/passphrase}"
KEY_UID="Ubuntu 24.04 LTS loong64 Local Archive Signing Key <local-archive@loong64.invalid>"
WRONG_UID="Ubuntu 24.04 LTS loong64 Unrelated Test Key <unrelated@loong64.invalid>"

case "$OUTROOT" in
  "$REPO/data/processed/ubuntu-noble-loong64-apt-repo") ;;
  *) echo "ERROR: OUTROOT must be $REPO/data/processed/ubuntu-noble-loong64-apt-repo" >&2; exit 1 ;;
esac
if [ -e "$OUTROOT" ]; then
  echo "ERROR: output exists (preserve failed attempt; choose another OUTROOT): $OUTROOT" >&2
  exit 1
fi
case "$KEYHOME" in
  "$REPO/.secrets/"*) ;;
  *) echo "ERROR: private key home must be under gitignored .secrets: $KEYHOME" >&2; exit 1 ;;
esac
if ! git -C "$REPO" check-ignore -q "${KEYHOME#$REPO/}"; then
  echo "ERROR: private key path is not gitignored: ${KEYHOME#$REPO/}" >&2
  exit 1
fi
for f in "$SELECT_PY" "$T55_MANIFEST" "$T60_DEBS" "$T60_EXPECTED" "$T57_DASH"; do
  [ -f "$f" ] || { echo "ERROR: missing input: $f" >&2; exit 1; }
done
for t in apt-ftparchive gpg gpgv dpkg-deb gzip; do
  command -v "$t" >/dev/null || { echo "ERROR: missing host tool: $t" >&2; exit 1; }
done

mkdir -p "$(dirname "$LOG")" "$OUTROOT" "$REPO_DIR"
exec > >(tee "$LOG") 2>&1

echo "# M3 signed local APT repository build"
echo "date: $(date -Is)"
echo "outroot: $OUTROOT"
echo "repo_dir: $REPO_DIR"
echo "key_home: $KEYHOME"
echo "key_home_gitignored: yes"
echo "private_key_outside_repo: yes"
echo

echo "== signing key (private key remains outside repo) =="
mkdir -p "$KEYHOME"
chmod 700 "$KEYHOME"
if [ ! -s "$PASSPHRASE_FILE" ]; then
  if [ -n "$(GNUPGHOME="$KEYHOME" gpg --batch --with-colons --list-secret-keys 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}')" ]; then
    echo "ERROR: existing signing key but missing passphrase file: $PASSPHRASE_FILE" >&2
    exit 1
  fi
  ( umask 077; head -c 48 /dev/urandom | base64 > "$PASSPHRASE_FILE" )
fi
chmod 600 "$PASSPHRASE_FILE"

fpr="$(GNUPGHOME="$KEYHOME" gpg --batch --with-colons --list-secret-keys 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}')"
if [ -z "$fpr" ]; then
  echo "M3_REPO_KEYGEN_START"
  GNUPGHOME="$KEYHOME" gpg --batch --no-tty --pinentry-mode loopback \
    --passphrase-file "$PASSPHRASE_FILE" \
    --quick-generate-key "$KEY_UID" rsa4096 sign 1y \
    > "$OUTROOT/keygen.log" 2>&1
  fpr="$(GNUPGHOME="$KEYHOME" gpg --batch --with-colons --list-secret-keys 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}')"
else
  echo "M3_REPO_KEY_REUSED=yes"
fi
[ -n "$fpr" ] || { echo "ERROR: no signing key fingerprint" >&2; exit 1; }
echo "M3_REPO_KEY_FINGERPRINT=$fpr"
GNUPGHOME="$KEYHOME" gpg --batch --armor --export "$fpr" > "$OUTROOT/ubuntu-noble-loong64-archive-keyring.asc"
GNUPGHOME="$KEYHOME" gpg --batch --export "$fpr" > "$OUTROOT/ubuntu-noble-loong64-archive-keyring.gpg"
printf '%s\n' "$fpr" > "$OUTROOT/ubuntu-noble-loong64-archive-key-fingerprint.txt"
chmod 644 "$OUTROOT/ubuntu-noble-loong64-archive-keyring.asc" "$OUTROOT/ubuntu-noble-loong64-archive-keyring.gpg" "$OUTROOT/ubuntu-noble-loong64-archive-key-fingerprint.txt"
if GNUPGHOME="$KEYHOME" gpg --batch --list-packets "$OUTROOT/ubuntu-noble-loong64-archive-keyring.gpg" 2>/dev/null | grep -q '^:secret key packet:'; then
  echo "ERROR: public key export contains a secret key packet" >&2
  exit 1
fi
echo

echo "== select and validate 140 package debs =="
python3 "$SELECT_PY" \
  --t55-manifest "$T55_MANIFEST" \
  --t60-debs "$T60_DEBS" \
  --t60-expected "$T60_EXPECTED" \
  --t57-dash-deb "$T57_DASH" \
  --repo-root "$REPO_DIR" \
  --provenance-out "$PROVENANCE"
echo

echo "== generate Packages/Packages.gz =="
mkdir -p "$REPO_DIR/dists/noble/main/binary-loong64"
( cd "$REPO_DIR" && apt-ftparchive packages pool > dists/noble/main/binary-loong64/Packages )
( cd "$REPO_DIR" && gzip -9 -c dists/noble/main/binary-loong64/Packages > dists/noble/main/binary-loong64/Packages.gz )
pkg_count="$(grep -c '^Package:' "$REPO_DIR/dists/noble/main/binary-loong64/Packages")"
echo "M3_REPO_PACKAGES_ENTRIES=$pkg_count"
[ "$pkg_count" = "140" ] || { echo "ERROR: Packages entry count $pkg_count != 140" >&2; exit 1; }
echo

echo "== generate Release =="
( cd "$REPO_DIR" && apt-ftparchive \
    -o APT::FTPArchive::Release::Origin="Ubuntu" \
    -o APT::FTPArchive::Release::Label="Ubuntu 24.04 LTS loong64" \
    -o APT::FTPArchive::Release::Suite="noble" \
    -o APT::FTPArchive::Release::Codename="noble" \
    -o APT::FTPArchive::Release::Architectures="loong64" \
    -o APT::FTPArchive::Release::Components="main" \
    -o APT::FTPArchive::Release::Description="Ubuntu 24.04 LTS loong64 local APT archive" \
    release dists/noble > dists/noble/Release )
if ! grep -q '^SHA256:' "$REPO_DIR/dists/noble/Release"; then
  echo "ERROR: Release has no SHA256 index" >&2
  exit 1
fi
echo "M3_REPO_RELEASE_SHA256_INDEX=yes"
echo

echo "== sign Release (InRelease + Release.gpg) =="
GNUPGHOME="$KEYHOME" gpg --batch --no-tty --yes --pinentry-mode loopback \
  --passphrase-file "$PASSPHRASE_FILE" --local-user "$fpr" --digest-algo SHA512 \
  --clearsign --output "$REPO_DIR/dists/noble/InRelease" "$REPO_DIR/dists/noble/Release"
GNUPGHOME="$KEYHOME" gpg --batch --no-tty --yes --pinentry-mode loopback \
  --passphrase-file "$PASSPHRASE_FILE" --local-user "$fpr" --digest-algo SHA512 \
  --armor --detach-sign --output "$REPO_DIR/dists/noble/Release.gpg" "$REPO_DIR/dists/noble/Release"
[ -s "$REPO_DIR/dists/noble/InRelease" ] && [ -s "$REPO_DIR/dists/noble/Release.gpg" ]
echo "M3_REPO_INRELEASE_PRESENT=yes"
echo "M3_REPO_RELEASEGPG_PRESENT=yes"
echo

echo "== verify signatures with the exported public key =="
gpgv --keyring "$OUTROOT/ubuntu-noble-loong64-archive-keyring.gpg" \
  "$REPO_DIR/dists/noble/InRelease" > "$OUTROOT/signature-verify.log" 2>&1
gpgv --keyring "$OUTROOT/ubuntu-noble-loong64-archive-keyring.gpg" \
  "$REPO_DIR/dists/noble/Release.gpg" "$REPO_DIR/dists/noble/Release" >> "$OUTROOT/signature-verify.log" 2>&1
cat "$OUTROOT/signature-verify.log"
echo "M3_REPO_INRELEASE_SIGNATURE_VERIFY=PASS"
echo "M3_REPO_RELEASEGPG_SIGNATURE_VERIFY=PASS"
echo

echo "== generate an unrelated wrong public key for negative apt testing =="
WRONG_HOME="$(mktemp -d)"
trap 'rm -rf "$WRONG_HOME"' EXIT
chmod 700 "$WRONG_HOME"
( umask 077; head -c 32 /dev/urandom | base64 > "$WRONG_HOME/pass" )
chmod 600 "$WRONG_HOME/pass"
GNUPGHOME="$WRONG_HOME" gpg --batch --no-tty --pinentry-mode loopback \
  --passphrase-file "$WRONG_HOME/pass" --quick-generate-key "$WRONG_UID" rsa2048 sign 1d \
  > "$OUTROOT/wrong-keygen.log" 2>&1
wrong_fpr="$(GNUPGHOME="$WRONG_HOME" gpg --batch --with-colons --list-secret-keys 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}')"
[ -n "$wrong_fpr" ] || { echo "ERROR: no wrong key fingerprint" >&2; exit 1; }
GNUPGHOME="$WRONG_HOME" gpg --batch --export "$wrong_fpr" > "$OUTROOT/ubuntu-noble-loong64-unrelated-keyring.gpg"
GNUPGHOME="$WRONG_HOME" gpg --batch --armor --export "$wrong_fpr" > "$OUTROOT/ubuntu-noble-loong64-unrelated-keyring.asc"
printf '%s\n' "$wrong_fpr" > "$OUTROOT/ubuntu-noble-loong64-unrelated-key-fingerprint.txt"
chmod 644 "$OUTROOT/ubuntu-noble-loong64-unrelated-keyring.gpg" "$OUTROOT/ubuntu-noble-loong64-unrelated-keyring.asc" "$OUTROOT/ubuntu-noble-loong64-unrelated-key-fingerprint.txt"
rm -rf "$WRONG_HOME"
trap - EXIT
echo "M3_REPO_WRONG_KEY_FINGERPRINT=$wrong_fpr"
echo "M3_REPO_WRONG_KEY_PUBLIC_ONLY=yes"
echo

echo "== manifests =="
( cd "$OUTROOT" && find . -type f ! -name 'SHA256SUMS' ! -name 'keygen.log' ! -name 'wrong-keygen.log' -print0 | sort -z | xargs -0 sha256sum ) > "$OUTROOT/SHA256SUMS"
cp "$OUTROOT/SHA256SUMS" "$MANIFEST"
echo "M3_REPO_MANIFEST=$MANIFEST"
echo "M3_REPO_SHA256SUMS_SHA256=$(sha256sum "$OUTROOT/SHA256SUMS" | awk '{print $1}')"
echo "M3_REPO_SOURCE_INDEX=absent"
echo "M3_REPO_DEB_SIGNING=none (Release/InRelease repository metadata signed)"
echo
echo "M3_REPO_BUILD_OK"
