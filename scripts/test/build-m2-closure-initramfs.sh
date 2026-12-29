#!/usr/bin/env bash
# Build the T41 closure test init and pack rootfs-w3-m2-closure into
# data/processed/m2-closure-initramfs.cpio.gz.  Never touches the original
# w3-initramfs.cpio.gz, m2-chrony-initramfs.cpio.gz or rootfs-w3-m2.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-w3-m2-closure}"
INIT_SRC="${INIT_SRC:-$REPO/scripts/test/m2-closure-init.c}"
INIT="${INIT:-$REPO/data/processed/m2-closure-init}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m2-closure-initramfs.cpio.gz}"
LOG="${M2_CLOSURE_INITRAMFS_LOG:-$REPO/reports/work/m2-closure-initramfs.log}"
CROSS_CC="${CROSS_CC:-loongarch64-linux-gnu-gcc-13}"

mkdir -p "$(dirname "$LOG")" "$(dirname "$INITRAMFS")"
exec > >(tee "$LOG") 2>&1
echo "# M2 closure initramfs build"
echo "date: $(date -Is)"
echo "rootfs: $ROOTFS"
echo "initramfs: $INITRAMFS"
echo
[ -d "$ROOTFS" ] || { echo "ERROR: missing closure rootfs: $ROOTFS" >&2; exit 1; }
[ -f "$INIT_SRC" ] || { echo "ERROR: missing init source: $INIT_SRC" >&2; exit 1; }
[ ! -e "$ROOTFS/usr/bin/qemu-loongarch64-static" ] || {
  echo "ERROR: temporary qemu-user binary still in rootfs: $ROOTFS/usr/bin/qemu-loongarch64-static" >&2
  exit 1
}

echo "## compile static init"
"$CROSS_CC" -static -O2 -Wall -Wextra -o "$INIT" "$INIT_SRC"
file "$INIT"
cp "$INIT" "$ROOTFS/init"
chmod 755 "$ROOTFS/init"

echo
echo "## build initramfs"
( cd "$ROOTFS" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 ) > "$INITRAMFS"
ls -lh "$INITRAMFS"
echo "sha256: $(sha256sum "$INITRAMFS" | cut -d' ' -f1)"
echo "DONE"
