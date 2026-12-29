#!/usr/bin/env bash
# Pack the prepared release rootfs as the release initramfs (same full-rootfs
# initramfs approach validated by T60/T61).  Does not modify the rootfs.
#
# Usage: build-release-initramfs.sh [--dry-run]
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$REPO/scripts/release/release-profile.env"

DRY=0
[ "${1:-}" = "--dry-run" ] && DRY=1

[ -d "$RELEASE_ROOTFS" ] || { echo "ERROR: release rootfs not found: $RELEASE_ROOTFS (run prepare-release-rootfs.sh first)" >&2; exit 1; }
[ -e "$RELEASE_ROOTFS/sbin/init" ] || { echo "ERROR: release rootfs has no /sbin/init" >&2; exit 1; }
[ -e "$RELEASE_ROOTFS/usr/lib/systemd/systemd" ] || { echo "ERROR: release rootfs is not a full systemd rootfs" >&2; exit 1; }

echo "release_rootfs=$RELEASE_ROOTFS"
echo "release_initrd=$RELEASE_INITRD"
echo "cpio: find . -print0 | cpio --null -o -H newc --owner=0:0 | gzip -n -9"
if [ "$DRY" = 1 ]; then
    echo "initrd_exists=$([ -e "$RELEASE_INITRD" ] && echo yes || echo no)"
    echo "RELEASE_INITRAMFS_DRY_RUN_OK"
    exit 0
fi
if [ -e "$RELEASE_INITRD" ]; then
    echo "ERROR: release initramfs already exists (refusing to overwrite): $RELEASE_INITRD" >&2
    exit 1
fi

mkdir -p "$(dirname "$RELEASE_INITRD")"
tmp="$(mktemp "$RELEASE_DIR/.initrd.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
( cd "$RELEASE_ROOTFS" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -n -9 ) > "$tmp"
mv "$tmp" "$RELEASE_INITRD"
trap - EXIT
echo "initrd_bytes=$(stat -c %s "$RELEASE_INITRD")"
echo "initrd_sha256=$(sha256sum "$RELEASE_INITRD" | cut -d' ' -f1)"
echo "RELEASE_INITRAMFS_BUILT=yes"
