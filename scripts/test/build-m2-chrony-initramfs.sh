#!/usr/bin/env bash
# Build the static M2 chrony test init and pack the staging rootfs into a
# dedicated initramfs.  Never touches data/processed/w3-initramfs.cpio.gz or
# the base rootfs-w3-boot.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-w3-m2}"
INIT_SRC="${INIT_SRC:-$REPO/scripts/test/m2-chrony-init.c}"
INIT="${INIT:-$REPO/data/processed/m2-chrony-init}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m2-chrony-initramfs.cpio.gz}"
LOG="${M2_CHRONY_INITRAMFS_LOG:-$REPO/reports/work/m2-chrony-initramfs.log}"
CROSS_CC="${CROSS_CC:-loongarch64-linux-gnu-gcc-13}"

mkdir -p "$(dirname "$LOG")" "$(dirname "$INITRAMFS")"
exec > >(tee "$LOG") 2>&1
echo "# M2 chrony initramfs build"
echo "date: $(date -Is)"
echo "rootfs: $ROOTFS"
echo "initramfs: $INITRAMFS"
echo
[ -d "$ROOTFS" ] || { echo "ERROR: missing staging rootfs: $ROOTFS" >&2; exit 1; }
[ -f "$INIT_SRC" ] || { echo "ERROR: missing init source: $INIT_SRC" >&2; exit 1; }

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
