#!/usr/bin/env bash
# Build the release initramfs with zstd compression.
# The full-systemd rootfs plus embedded signed APT repository and installer
# payload is ~130 MB with gzip, which triggers an initrd placement overlap on
# the LoongArch kernel.  zstd produces ~103 MB and boots cleanly; the kernel
# has CONFIG_RD_ZSTD=y.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export RELEASE_OUT_BASE="${RELEASE_OUT_BASE:-$REPO/data/processed/release-final}"
. "$REPO/scripts/release/release-profile.env"
[ -d "$RELEASE_ROOTFS" ] || { echo "ERROR: release rootfs missing: $RELEASE_ROOTFS" >&2; exit 1; }
[ -e "$RELEASE_ROOTFS/sbin/init" ] || { echo "ERROR: release rootfs has no /sbin/init" >&2; exit 1; }
[ -e "$RELEASE_ROOTFS/usr/lib/systemd/systemd" ] || { echo "ERROR: release rootfs is not full systemd" >&2; exit 1; }
[ -e "$RELEASE_INITRD" ] && { echo "ERROR: initramfs already exists (refusing to overwrite): $RELEASE_INITRD" >&2; exit 1; }
command -v zstd >/dev/null || { echo "ERROR: zstd not installed" >&2; exit 1; }
mkdir -p "$(dirname "$RELEASE_INITRD")"
tmp="$(mktemp "$RELEASE_DIR/.initrd.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
( cd "$RELEASE_ROOTFS" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | zstd -19 -T0 -q -c ) > "$tmp"
mv "$tmp" "$RELEASE_INITRD"
trap - EXIT
echo "release_initrd=$RELEASE_INITRD"
echo "initrd_bytes=$(stat -c %s "$RELEASE_INITRD")"
echo "initrd_sha256=$(sha256sum "$RELEASE_INITRD" | cut -d' ' -f1)"
echo "RELEASE_INITRAMFS_ZSTD_BUILT=yes"
