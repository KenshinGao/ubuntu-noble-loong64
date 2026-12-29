#!/usr/bin/env bash
# Build the M4 B2 minimal live Linux artifacts for QEMU testing:
#   - static /init, target init and power helper
#   - minimal live initramfs (only /init + /dev nodes; no casper/systemd)
#   - live rootfs (W3 runtime rootfs + installer tools + embedded W2/W3 debs
#     + prebuilt ESP image + kernel + optional modules)
#   - rootfs.squashfs (xz)
#
# No shared rootfs assembly scripts, target sysroots or other agents' files are
# modified; everything is assembled under data/processed/m4-live/.
#
# Env: M4_WITH_MODULES=1|0 (default 1), M4_JOBS (default 2),
#      M4_REBUILD_EFI=1 to force regenerating GRUB/ESP images.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$REPO/scripts/bootstrap/m4-env.sh"

OUT="${M4_LIVE_OUT:-$REPO/data/processed/m4-live}"
LOG="${M4_LIVE_LOG:-$REPO/reports/work/m4-live-rootfs.log}"
BASE_ROFS="${M4_BASE_ROOTFS:-$REPO/data/processed/rootfs-w3-boot}"
W3="$REPO/data/processed/w3-build"
KBUILD="$REPO/data/processed/kernel-build"
MANIFEST="${M4_DPKG_MANIFEST:-$REPO/manifests/w3-dpkg-install-manifest.csv}"
CROSS_CC="${CROSS_CC:-loongarch64-linux-gnu-gcc-13}"
JOBS="${M4_JOBS:-2}"
WITH_MODULES="${M4_WITH_MODULES:-1}"
ROOTFS="$OUT/rootfs"

mkdir -p "$OUT" "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1
echo "# M4 B2 minimal live rootfs / squashfs build"
echo "date: $(date -Is)"
echo "out: $OUT"
echo "base_rootfs: $BASE_ROFS"
echo "manifest: $MANIFEST"
echo "cross_cc: $CROSS_CC jobs: $JOBS with_modules: $WITH_MODULES"
echo

for p in "$BASE_ROFS/usr/bin/dpkg" "$BASE_ROFS/bin/sh" "$MANIFEST"; do
    [ -e "$p" ] || { echo "ERROR: missing prerequisite: $p" >&2; exit 1; }
done
command -v "$CROSS_CC" >/dev/null || { echo "ERROR: cross compiler not found: $CROSS_CC" >&2; exit 1; }
command -v mksquashfs >/dev/null || { echo "ERROR: mksquashfs not found" >&2; exit 1; }

# GRUB EFI + ESP image (target-esp.img is embedded in the live rootfs).
if [ ! -f "$OUT/target-esp.img" ] || [ "${M4_REBUILD_EFI:-0}" = 1 ]; then
    "$REPO/scripts/bootstrap/build-m4-grub-efi.sh"
fi
[ -f "$OUT/target-esp.img" ] || { echo "ERROR: target-esp.img missing" >&2; exit 1; }

echo
echo "## compile static LoongArch binaries"
for spec in \
    "m4-live-init:$REPO/scripts/bootstrap/m4-live-init.c" \
    "m4-target-init:$REPO/scripts/bootstrap/m4-target-init.c" \
    "m4-powerctl:$REPO/scripts/bootstrap/m4-powerctl.c"; do
    name="${spec%%:*}"
    src="${spec#*:}"
    "$CROSS_CC" -static -O2 -Wall -Wextra -Wno-format-truncation -o "$OUT/$name" "$src"
    ftype="$(file -b "$OUT/$name")"
    echo "$name: $ftype"
    case "$ftype" in
        *"statically linked"*) ;;
        *) echo "ERROR: $name is not statically linked" >&2; exit 1 ;;
    esac
    readelf -h "$OUT/$name" | grep -q 'LoongArch' || {
        echo "ERROR: $name is not a LoongArch ELF" >&2; exit 1; }
    echo "$name sha256: $(sha256sum "$OUT/$name" | cut -d' ' -f1)"
done
echo

echo "## minimal live initramfs"
STAGE="$OUT/initrd-root"
rm -rf -- "$STAGE"
mkdir -p "$STAGE/dev" "$STAGE/proc" "$STAGE/sys" "$STAGE/tmp" "$STAGE/run"
install -m 0755 "$OUT/m4-live-init" "$STAGE/init"
for spec in "console c 5 1" "null c 1 3" "zero c 1 5" "tty c 5 0" "random c 1 8" "urandom c 1 9"; do
    set -- $spec
    mknod -m 600 "$STAGE/dev/$1" "$2" "$3" "$4" 2>/dev/null || echo "WARN: mknod $1 skipped"
done
# Minimal storage module for UEFI scsi-cd ISO boot: SCSI_VIRTIO is =m in
# the packaged 6.8 kernel while SCSI core/virtio-blk/iso9660 are built in.
# Pack it uncompressed so the tiny init can pass it to init_module().
MOD_DEB="$(ls "$KBUILD"/linux-loong-m1/linux-modules-*_loong64.deb 2>/dev/null | head -1)"
[ -n "$MOD_DEB" ] || { echo "ERROR: missing linux-modules deb for virtio_scsi.ko" >&2; exit 1; }
MOD_TMP="$(mktemp -d "$OUT/modtmp.XXXXXX")"
dpkg-deb -x "$MOD_DEB" "$MOD_TMP"
ZST_MOD="$(find "$MOD_TMP/lib/modules" -path '*/drivers/scsi/virtio_scsi.ko.zst' | head -1)"
[ -n "$ZST_MOD" ] || { echo "ERROR: virtio_scsi.ko.zst not in modules deb" >&2; exit 1; }
mkdir -p "$STAGE/modules"
zstd -dc "$ZST_MOD" > "$STAGE/modules/virtio_scsi.ko"
chmod 0644 "$STAGE/modules/virtio_scsi.ko"
rm -rf "$MOD_TMP"
file "$STAGE/modules/virtio_scsi.ko"
readelf -h "$STAGE/modules/virtio_scsi.ko" | grep -q 'LoongArch' || {
    echo "ERROR: virtio_scsi.ko is not LoongArch" >&2; exit 1; }
echo "initrd_module: virtio_scsi.ko bytes=$(stat -c %s "$STAGE/modules/virtio_scsi.ko")"
find "$STAGE" -exec touch -h -d @0 {} + 2>/dev/null || true
CPIO_REPRO=""
if cpio --help 2>&1 | grep -q -- '--reproducible'; then
    CPIO_REPRO="--reproducible"
fi
rm -f "$OUT/m4-live-initramfs.cpio.gz"
( cd "$STAGE" && find . -print0 | LC_ALL=C sort -z | \
    cpio --null -o -H newc --owner=0:0 $CPIO_REPRO 2>/dev/null | gzip -n -9 ) \
    > "$OUT/m4-live-initramfs.cpio.gz"
echo "initramfs_bytes: $(stat -c %s "$OUT/m4-live-initramfs.cpio.gz")"
echo "initramfs_sha256: $(sha256sum "$OUT/m4-live-initramfs.cpio.gz" | cut -d' ' -f1)"
echo "initramfs_listing:"; gzip -dc "$OUT/m4-live-initramfs.cpio.gz" | cpio -it 2>/dev/null | head -20
echo

echo "## assemble live rootfs"
case "$ROOTFS" in
    "$REPO"/data/processed/m4-live/rootfs) ;;
    *) echo "ERROR: refusing to remove unexpected rootfs path: $ROOTFS" >&2; exit 1 ;;
esac
rm -rf -- "$ROOTFS"
cp -a "$BASE_ROFS/." "$ROOTFS/"
rm -f "$ROOTFS/init"   # stale W3 boot-smoke init; not used as live PID1
echo "live rootfs files after base copy: $(find "$ROOTFS" | wc -l)"

# Installer tools (W3/W2 debs already built; no new package builds).
shopt -s nullglob
extract_extra() {
    local pattern="$1"
    local files=( $pattern )
    if [ "${#files[@]}" -eq 0 ]; then
        echo "ERROR: missing live-rootfs extra deb pattern: $pattern" >&2
        exit 1
    fi
    for f in "${files[@]}"; do
        dpkg-deb -x "$f" "$ROOTFS"
        echo "extra deb: $(basename "$f")"
    done
}
extract_extra "$W3/util-linux/util-linux_*.deb"
extract_extra "$W3/util-linux/mount_*.deb"
extract_extra "$W3/util-linux/libblkid1_*.deb"
extract_extra "$W3/util-linux/libmount1_*.deb"
extract_extra "$W3/util-linux/libsmartcols1_*.deb"
extract_extra "$W3/util-linux/libuuid1_*.deb"
extract_extra "$W3/util-linux/libfdisk1_*.deb"
extract_extra "$W3/util-linux/fdisk_*.deb"
extract_extra "$W3/readline/libreadline8t64_*.deb"
extract_extra "$W3/libcap-ng/libcap-ng0_*.deb"
extract_extra "$W3/e2fsprogs/e2fsprogs_*.deb"
extract_extra "$W3/e2fsprogs/logsave_*.deb"
extract_extra "$W3/e2fsprogs/libext2fs2t64_*.deb"
extract_extra "$W3/e2fsprogs/libcom-err2_*.deb"
extract_extra "$W3/e2fsprogs/libss2_*.deb"
shopt -u nullglob

# Guest scripts and static helpers.
mkdir -p "$ROOTFS/m4/debs" "$ROOTFS/sbin"
install -m 0755 "$REPO/scripts/bootstrap/m4-live-init.sh" "$ROOTFS/sbin/m4-live-init"
install -m 0755 "$REPO/scripts/bootstrap/m4-installer.sh" "$ROOTFS/sbin/m4-installer"
install -m 0755 "$REPO/scripts/bootstrap/m4-target-dpkg.sh" "$ROOTFS/m4/target-dpkg.sh"
install -m 0755 "$OUT/m4-target-init" "$ROOTFS/sbin/m4-target-init"
install -m 0755 "$OUT/m4-powerctl" "$ROOTFS/sbin/m4-powerctl"
install -m 0644 "$OUT/target-esp.img" "$ROOTFS/m4/target-esp.img"

echo
echo "## stage embedded 38-package target set and layers.tsv (manifest-driven)"
python3 - "$REPO" "$MANIFEST" "$ROOTFS/m4/debs" <<'PY'
import csv, os, shutil, subprocess, sys
repo, manifest, dest = sys.argv[1:4]
with open(manifest, newline="", encoding="utf-8") as fh:
    rows = list(csv.DictReader(fh))
if not rows:
    sys.exit("empty manifest")
last = 0
lines = []
for r in rows:
    layer = int(r["layer"])
    pkg = r["package"].strip()
    ver = r["version"].strip()
    arch = r["architecture"].strip()
    src = os.path.join(repo, r["deb_path"].strip())
    if not os.path.isfile(src):
        sys.exit(f"manifest deb missing: {src}")
    d_pkg = subprocess.run(["dpkg-deb", "-f", src, "Package"], check=True, capture_output=True, text=True).stdout.strip()
    d_ver = subprocess.run(["dpkg-deb", "-f", src, "Version"], check=True, capture_output=True, text=True).stdout.strip()
    d_arch = subprocess.run(["dpkg-deb", "-f", src, "Architecture"], check=True, capture_output=True, text=True).stdout.strip()
    if (d_pkg, d_ver, d_arch) != (pkg, ver, arch):
        sys.exit(f"manifest mismatch for {src}: {(pkg, ver, arch)} != {(d_pkg, d_ver, d_arch)}")
    if layer < last:
        sys.exit("manifest layers are not ascending")
    last = layer
    base = os.path.basename(src)
    shutil.copy2(src, os.path.join(dest, base))
    lines.append(f"{layer}\t{pkg}\t/m4/debs/{base}")
with open(os.path.join(dest, "layers.tsv"), "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
print(f"embedded_debs: {len(rows)}")
print(f"layers: {last}")
PY

echo
echo "## kernel + optional modules from already-built kernel debs"
TMP="$(mktemp -d "$OUT/kernel.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
KERNEL_DEB="$(ls "$KBUILD"/linux-loong-m1/linux-image-*_loong64.deb 2>/dev/null | head -1)"
[ -n "$KERNEL_DEB" ] || { echo "ERROR: linux-image deb missing" >&2; exit 1; }
dpkg-deb -x "$KERNEL_DEB" "$TMP/image"
KERNEL_FILE="$(ls "$TMP"/image/boot/vmlinuz-* 2>/dev/null | head -1)"
[ -n "$KERNEL_FILE" ] || { echo "ERROR: kernel vmlinuz missing in image deb" >&2; exit 1; }
KERNEL_NAME="$(basename "$KERNEL_FILE")"
mkdir -p "$ROOTFS/boot"
install -m 0644 "$KERNEL_FILE" "$ROOTFS/boot/$KERNEL_NAME"
install -m 0644 "$KERNEL_FILE" "$OUT/$KERNEL_NAME"
echo "kernel_name: $KERNEL_NAME"
echo "kernel_sha256: $(sha256sum "$OUT/$KERNEL_NAME" | cut -d' ' -f1)"

VMLINUX="${M4_VMLINUX:-$KBUILD/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux}"
if [ -f "$VMLINUX" ]; then
    install -m 0644 "$VMLINUX" "$OUT/vmlinux-6.8.0-163"
    echo "vmlinux_copy: $OUT/vmlinux-6.8.0-163 sha256 $(sha256sum "$OUT/vmlinux-6.8.0-163" | cut -d' ' -f1)"
else
    echo "WARN: vmlinux ELF not found at $VMLINUX; direct-kernel QEMU tests need qemu_vmlinux"
fi

if [ "$WITH_MODULES" = 1 ]; then
    MOD_DEB="$(ls "$KBUILD"/linux-loong-m1/linux-modules-*_loong64.deb 2>/dev/null | head -1)"
    [ -n "$MOD_DEB" ] || { echo "ERROR: linux-modules deb missing" >&2; exit 1; }
    dpkg-deb -x "$MOD_DEB" "$TMP/modules"
    mkdir -p "$ROOTFS/usr/lib/modules"
    cp -a "$TMP"/modules/lib/modules/. "$ROOTFS/usr/lib/modules/"
    echo "modules: $(basename "$MOD_DEB") -> $ROOTFS/usr/lib/modules ($(du -sh "$ROOTFS/usr/lib/modules" | cut -f1))"
else
    echo "modules: skipped (M4_WITH_MODULES=0); live init uses built-in ext4/squashfs/overlay/iso9660/loop/virtio"
fi

# Basic live identity (values only; no time-dependent content).
printf 'm4-live\n' > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" <<'EOF'
127.0.0.1 localhost
127.0.1.1 m4-live
::1 localhost ip6-localhost ip6-loopback
EOF
cat > "$ROOTFS/etc/m4-live-release" <<EOF
M4_LIVE_RELEASE=m4-live-b2-prototype
M4_LIVE_KERNEL=$KERNEL_NAME
M4_LIVE_INITRAMFS_INIT=m4-live-init.c (custom overlayfs switch_root; casper not used)
M4_LIVE_TARGET_DEBS=38 embedded unsigned W2/W3 .debs (see /m4/debs/layers.tsv)
EOF

echo
echo "## build squashfs"
rm -f "$OUT/rootfs.squashfs"
# mksquashfs refuses SOURCE_DATE_EPOCH together with explicit timestamp
# options; unset it here and pin every timestamp explicitly (1980-01-01Z).
env -u SOURCE_DATE_EPOCH mksquashfs "$ROOTFS" "$OUT/rootfs.squashfs" \
    -noappend -comp xz -b 256K -all-root -processors "$JOBS" \
    -mkfs-time 315532800 -all-time 315532800 -no-progress -quiet
echo "squashfs_bytes: $(stat -c %s "$OUT/rootfs.squashfs")"
echo "squashfs_sha256: $(sha256sum "$OUT/rootfs.squashfs" | cut -d' ' -f1)"
unsquashfs -s "$OUT/rootfs.squashfs" | head -20

{
    echo "# M4 B2 live-build artifacts (data/processed/m4-live; gitignored)"
    echo "format=m4-live-b2-prototype"
    echo "kernel_name=$KERNEL_NAME"
    echo "kernel_sha256=$(sha256sum "$OUT/$KERNEL_NAME" | cut -d' ' -f1)"
    echo "initrd=m4-live-initramfs.cpio.gz"
    echo "initrd_sha256=$(sha256sum "$OUT/m4-live-initramfs.cpio.gz" | cut -d' ' -f1)"
    echo "squashfs=rootfs.squashfs"
    echo "squashfs_bytes=$(stat -c %s "$OUT/rootfs.squashfs")"
    echo "squashfs_sha256=$(sha256sum "$OUT/rootfs.squashfs" | cut -d' ' -f1)"
    echo "grub_efi=BOOTLOONGARCH64.EFI"
    echo "grub_efi_sha256=$(sha256sum "$OUT/BOOTLOONGARCH64.EFI" 2>/dev/null | cut -d' ' -f1)"
    echo "target_esp_image=target-esp.img"
    echo "target_esp_sha256=$(sha256sum "$OUT/target-esp.img" | cut -d' ' -f1)"
    echo "initrd_init=m4-live-init.c (custom; casper not used)"
    echo "target_debs=38 embedded W2/W3 debs, unsigned, layers in /m4/debs/layers.tsv"
} > "$OUT/m4-live.env"
echo
cat "$OUT/m4-live.env"
echo
echo "M4_LIVE_ROOTFS_BUILT=yes"
echo "DONE"
