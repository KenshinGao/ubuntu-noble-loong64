#!/usr/bin/env bash
# T62: copy the immutable T60 full systemd rootfs, add a formal local signed
# APT repository (/var/lib/apt/local-ubuntu-repo), its public keys, neutral
# apt sources, and a T62 apt smoke fixture.  No T60 originals are modified.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T60_ROOTFS="${T60_ROOTFS:-$REPO/data/processed/rootfs-m2-systemd-full-t60}"
T60_INITRAMFS="${T60_INITRAMFS:-$REPO/data/processed/m2-systemd-full-t60-initramfs.cpio.gz}"
APT_REPO_ROOT="${APT_REPO_ROOT:-$REPO/data/processed/ubuntu-noble-loong64-apt-repo}"
ROOTFS="${ROOTFS:-$REPO/data/processed/m3-apt-repo-rootfs}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m3-apt-repo-initramfs.cpio.gz}"
LOG="${LOG:-$REPO/reports/work/m3-apt-repo-rootfs.log}"
SMOKE_SRC="$REPO/scripts/test/m3-apt-smoke.sh"
REPO_DIR="$APT_REPO_ROOT/repo"
PUBLIC_KEY="$APT_REPO_ROOT/ubuntu-noble-loong64-archive-keyring.gpg"
UNRELATED_KEY="$APT_REPO_ROOT/ubuntu-noble-loong64-unrelated-keyring.gpg"

T60_STATUS_SHA_EXPECTED="dfe105fac63feb41fac537d74fc96f45fe7bf287aa7cbaee8dcff4afe12ab87c"
T60_INITRAMFS_SHA_EXPECTED="ad452161b7df5b9be4d5540a4377db8711c2e2712c864bc35183c4cb628c0b81"
ROOTFS_STATUS_SHA="$REPO/reports/work/m3-apt-repo-rootfs-status.sha256"
INITRAMFS_SHA="$REPO/reports/work/m3-apt-repo-initramfs.sha256"

case "$ROOTFS" in
  "$T60_ROOTFS"|"$T60_ROOTFS/"*|"$REPO/data/processed/rootfs-m2-systemd-full-t60"|"$REPO/data/processed/rootfs-m2-systemd-full-t60/"*)
    echo "ERROR: refusing to target the immutable T60 rootfs: $ROOTFS" >&2; exit 1 ;;
  "$REPO/data/processed/"*) : ;;
  *) echo "ERROR: ROOTFS must be under $REPO/data/processed: $ROOTFS" >&2; exit 1 ;;
esac
[ -d "$T60_ROOTFS" ] || { echo "ERROR: missing T60 rootfs: $T60_ROOTFS" >&2; exit 1; }
[ -f "$T60_INITRAMFS" ] || { echo "ERROR: missing T60 initramfs: $T60_INITRAMFS" >&2; exit 1; }
[ -d "$REPO_DIR" ] || { echo "ERROR: missing local APT repo: $REPO_DIR" >&2; exit 1; }
[ -f "$PUBLIC_KEY" ] || { echo "ERROR: missing public key: $PUBLIC_KEY" >&2; exit 1; }
[ -f "$UNRELATED_KEY" ] || { echo "ERROR: missing unrelated key: $UNRELATED_KEY" >&2; exit 1; }
[ -x "$SMOKE_SRC" ] || { echo "ERROR: missing T62 smoke source: $SMOKE_SRC" >&2; exit 1; }
if [ -e "$ROOTFS" ]; then
  echo "ERROR: T62 target already exists (preserve failed attempt): $ROOTFS" >&2
  exit 1
fi

mkdir -p "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1

t60_status_before="$(sha256sum "$T60_ROOTFS/var/lib/dpkg/status" | awk '{print $1}')"
t60_initramfs_before="$(sha256sum "$T60_INITRAMFS" | awk '{print $1}')"
echo "# M3 T62 signed local APT repository rootfs"
echo "date: $(date -Is)"
echo "t60_rootfs: $T60_ROOTFS"
echo "t60_rootfs_status_sha256_before: $t60_status_before"
echo "t60_initramfs_sha256_before: $t60_initramfs_before"
echo "repo_dir_source: $REPO_DIR"
echo "rootfs: $ROOTFS"
echo

[ "$t60_status_before" = "$T60_STATUS_SHA_EXPECTED" ] || {
  echo "ERROR: T60 status hash changed from expected: $t60_status_before" >&2; exit 1; }
[ "$t60_initramfs_before" = "$T60_INITRAMFS_SHA_EXPECTED" ] || {
  echo "ERROR: T60 initramfs hash changed from expected: $t60_initramfs_before" >&2; exit 1; }
for p in \
  etc/systemd/system/m2-systemd-uefi-t60-smoke.service \
  etc/systemd/system/multi-user.target.wants/m2-systemd-uefi-t60-smoke.service \
  usr/local/sbin/m2-systemd-uefi-t60-smoke.sh; do
  [ -e "$T60_ROOTFS/$p" ] || { echo "ERROR: T60 expected fixture missing: $p" >&2; exit 1; }
done
[ "$(grep -c '^Package:' "$T60_ROOTFS/var/lib/dpkg/status")" = "140" ] || {
  echo "ERROR: T60 rootfs is not 140 packages" >&2; exit 1; }

echo "== copy T60 rootfs =="
cp -a "$T60_ROOTFS" "$ROOTFS"

echo "== remove T60 smoke fixture =="
rm -f \
  "$ROOTFS/etc/systemd/system/m2-systemd-uefi-t60-smoke.service" \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/m2-systemd-uefi-t60-smoke.service" \
  "$ROOTFS/usr/local/sbin/m2-systemd-uefi-t60-smoke.sh"
echo "t60_smoke_removed=yes"
echo

echo "== add formal local signed APT repository =="
mkdir -p "$ROOTFS/var/lib/apt/local-ubuntu-repo"
cp -a "$REPO_DIR/." "$ROOTFS/var/lib/apt/local-ubuntu-repo/"
install -m 0644 "$PUBLIC_KEY" "$ROOTFS/etc/apt/keyrings/ubuntu-noble-loong64-archive.gpg"
install -m 0644 "$UNRELATED_KEY" "$ROOTFS/etc/apt/keyrings/ubuntu-noble-loong64-unrelated.gpg"
mkdir -p "$ROOTFS/etc/apt/sources.list.d" "$ROOTFS/etc/apt/ubuntu-local-empty.d"
rm -f "$ROOTFS/etc/apt/sources.list"
find "$ROOTFS/etc/apt/sources.list.d" -mindepth 1 -maxdepth 1 -type f -delete
cat > "$ROOTFS/etc/apt/sources.list" <<'EOF'
deb [signed-by=/etc/apt/keyrings/ubuntu-noble-loong64-archive.gpg] file:/var/lib/apt/local-ubuntu-repo noble main
EOF
cat > "$ROOTFS/etc/apt/ubuntu-local-unrelated.list" <<'EOF'
deb [signed-by=/etc/apt/keyrings/ubuntu-noble-loong64-unrelated.gpg] file:/var/lib/apt/local-ubuntu-repo noble main
EOF
cat > "$ROOTFS/etc/apt/apt.conf.d/99local-ubuntu-archive" <<'EOF'
Acquire::AllowInsecureRepositories "false";
Acquire::AllowDowngradeToInsecureRepositories "false";
APT::Get::AllowUnauthenticated "false";
EOF
rm -rf "$ROOTFS/var/lib/apt/lists" "$ROOTFS/var/lib/apt/lists-local-unrelated"
mkdir -p "$ROOTFS/var/lib/apt/lists" "$ROOTFS/var/lib/apt/lists-local-unrelated"
rm -f "$ROOTFS/var/cache/apt/archives/"*.deb
echo "apt_repo_path=/var/lib/apt/local-ubuntu-repo"
echo "apt_source_signed_by=/etc/apt/keyrings/ubuntu-noble-loong64-archive.gpg"
echo "apt_source_uri=file:/var/lib/apt/local-ubuntu-repo"
echo

echo "== install T62 apt smoke fixture =="
install -m 0755 "$SMOKE_SRC" "$ROOTFS/usr/local/sbin/m3-apt-smoke.sh"
cat > "$ROOTFS/etc/systemd/system/m3-apt-smoke.service" <<'EOF'
[Unit]
Description=Local apt archive validation markers
Wants=dbus.service dbus.socket systemd-udevd.service systemd-modules-load.service
After=chrony.service dbus.service dbus.socket systemd-udevd.service systemd-modules-load.service

[Service]
Type=simple
ExecStart=/usr/local/sbin/m3-apt-smoke.sh
StandardOutput=append:/dev/console
StandardError=append:/dev/console

[Install]
WantedBy=multi-user.target
EOF
ln -sfn ../m3-apt-smoke.service \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/m3-apt-smoke.service"
echo "t62_smoke_service_installed=yes"
echo

echo "== static checks =="
[ "$(grep -c '^Package:' "$ROOTFS/var/lib/dpkg/status")" = "140" ] || {
  echo "ERROR: copied rootfs package count is not 140" >&2; exit 1; }
[ "$(grep -c '^Package:' "$ROOTFS/var/lib/apt/local-ubuntu-repo/dists/noble/main/binary-loong64/Packages")" = "140" ] || {
  echo "ERROR: repo Packages count is not 140" >&2; exit 1; }
[ ! -e "$ROOTFS/etc/systemd/system/m2-systemd-uefi-t60-smoke.service" ] || {
  echo "ERROR: T60 smoke service remains" >&2; exit 1; }
[ ! -e "$ROOTFS/m3-signed-repo" ] || { echo "ERROR: private/work repo direction copied" >&2; exit 1; }
if find "$ROOTFS" -path '*private-keys-v1.d*' -print -quit 2>/dev/null | grep -q .; then
  echo "ERROR: private GPG key material found in T62 rootfs" >&2
  exit 1
fi
if grep -R -q 'trusted=yes' "$ROOTFS/etc/apt/sources.list" "$ROOTFS/etc/apt/sources.list.d" 2>/dev/null; then
  echo "ERROR: trusted=yes appears in apt sources" >&2; exit 1
fi
echo "M3_APT_ROOTFS_PACKAGE_COUNT=140"
echo "M3_APT_ROOTFS_REPO_PACKAGES=140"
echo "M3_APT_ROOTFS_REPO_PATH=/var/lib/apt/local-ubuntu-repo"
echo "M3_APT_ROOTFS_SOURCE_SIGNED_BY=yes"
echo "M3_APT_ROOTFS_NO_TRUSTED_YES=yes"
echo "M3_APT_ROOTFS_PRIVATE_KEY_ABSENT=yes"
echo

echo "== pack T62 initramfs =="
rm -f "$INITRAMFS"
( cd "$ROOTFS" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 ) > "$INITRAMFS"
sha256sum "$INITRAMFS" | tee "$INITRAMFS_SHA"
sha256sum "$ROOTFS/var/lib/dpkg/status" | tee "$ROOTFS_STATUS_SHA"
echo "initramfs_bytes=$(stat -c %s "$INITRAMFS")"
echo "rootfs_size=$(du -sh "$ROOTFS" | cut -f1)"
echo "rootfs_package_count=$(grep -c '^Package:' "$ROOTFS/var/lib/dpkg/status")"

t60_status_after="$(sha256sum "$T60_ROOTFS/var/lib/dpkg/status" | awk '{print $1}')"
t60_initramfs_after="$(sha256sum "$T60_INITRAMFS" | awk '{print $1}')"
if [ "$t60_status_after" != "$t60_status_before" ] || [ "$t60_initramfs_after" != "$t60_initramfs_before" ]; then
  echo "ERROR: T60 inputs changed during T62 build" >&2; exit 1
fi
echo "M3_APT_T60_UNTOUCHED=yes"
echo "M3_APT_ROOTFS_BUILD_OK"
