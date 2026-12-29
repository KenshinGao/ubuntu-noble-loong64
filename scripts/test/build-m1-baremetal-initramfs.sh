#!/usr/bin/env bash
# Build the static M1-baremetal init and an initramfs based on the full W3 rootfs
# (including gcc-13).  The init writes its result to /dev/sda2 on bare metal.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-w3}"
INIT="${INIT:-$REPO/data/processed/m1-baremetal-init}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m1-baremetal-initramfs.cpio.gz}"
LOG="${INITRAMFS_LOG:-$REPO/reports/work/m1-baremetal-initramfs.log}"
CROSS_CC="${CROSS_CC:-loongarch64-linux-gnu-gcc-13}"

[ -x "$ROOTFS/usr/bin/gcc-13" ] || {
    echo "ERROR: $ROOTFS/usr/bin/gcc-13 not found; build rootfs-w3 first" >&2
    exit 1
}

mkdir -p "$(dirname "$LOG")" "$(dirname "$INITRAMFS")" "$(dirname "$INIT")"
exec > >(tee "$LOG") 2>&1
echo "# M1-baremetal initramfs build"
echo "date: $(date -Is)"
echo "rootfs: $ROOTFS"
echo "initramfs: $INITRAMFS"
echo

echo "## compile static init"
"$CROSS_CC" -static -O2 -o "$INIT" "$REPO/scripts/test/m1-baremetal-init.c"
file "$INIT"
ls -l "$INIT"

echo
echo "## stage rootfs + init"
STAGING="$(mktemp -d "$REPO/data/processed/m1-baremetal-rootfs.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
cp -al "$ROOTFS"/. "$STAGING"/
install -m 0755 "$INIT" "$STAGING/m1-baremetal-init"

echo
echo "## build initramfs"
( cd "$STAGING" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 ) > "$INITRAMFS"
ls -lh "$INITRAMFS"
sha256sum "$INITRAMFS"
echo "DONE"
