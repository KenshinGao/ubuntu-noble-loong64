#!/usr/bin/env bash
# Build the static W3 init and a runtime-only initramfs for qemu-system.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BOOTROOT="${BOOTROOT:-$REPO/data/processed/rootfs-w3-boot}"
INIT="${INIT:-$REPO/data/processed/w3-build/w3-init}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/w3-initramfs.cpio.gz}"
LOG="${INITRAMFS_LOG:-$REPO/reports/work/w3-initramfs.log}"
CROSS_CC="${CROSS_CC:-loongarch64-linux-gnu-gcc-13}"

mkdir -p "$(dirname "$LOG")" "$(dirname "$INITRAMFS")" "$REPO/data/processed/w3-build"
exec > >(tee "$LOG") 2>&1
echo "# W3 initramfs build"
echo "date: $(date -Is)"
echo "bootroot: $BOOTROOT"
echo "initramfs: $INITRAMFS"
echo

# Runtime-only rootfs for boot smoke tests.  The gcc-bearing rootfs is built
# separately for the chroot/native-compile check.
ROOTFS="$BOOTROOT" ROOTFS_LOG="$LOG.assemble" \
  "$REPO/scripts/bootstrap/assemble-w3-rootfs.sh" --runtime-only

echo
echo "## compile static init"
"$CROSS_CC" -static -O2 -o "$INIT" "$REPO/scripts/bootstrap/w3-init.c"
file "$INIT"
cp "$INIT" "$BOOTROOT/init"
chmod 755 "$BOOTROOT/init"

echo
echo "## build initramfs"
( cd "$BOOTROOT" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 ) > "$INITRAMFS"
ls -lh "$INITRAMFS"
echo "sha256: $(sha256sum "$INITRAMFS" | cut -d' ' -f1)"
echo "DONE"
