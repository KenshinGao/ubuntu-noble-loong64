#!/usr/bin/env bash
# T61: build UEFI-bootable artifacts for the T60 full/UEFI systemd rootfs:
#   - grub-esp.img          GPT-less FAT32 ESP: GRUB 2.12 loong64-efi + kernel +
#                           T60 initramfs + /boot/grub/grub.cfg (GRUB boot path)
#   - grub-iso.iso          ISO9660/El Torito EFI image with the same payload
#   - systemd-boot-esp.img  FAT32 ESP with T59 systemd-boot (255.4) as the
#                           UEFI fallback loader + /loader/entries (attempt)
#
# All outputs go to a NEW directory (default data/processed/m2-systemd-uefi-t61);
# M4a/B2/T60/T59/T57 artifacts are only read, never modified.  The EDK2 source
# firmware (data/processed/m4-grub/firmware-built/QEMU_EFI.fd) is a test fixture
# (provenance decision is still open) and is not embedded in any image.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$REPO/scripts/bootstrap/m4-env.sh"

OUT="${T61_OUT:-$REPO/data/processed/m2-systemd-uefi-t61}"
LOG="${T61_BUILD_LOG:-$REPO/reports/work/m2-systemd-uefi-t61-build.log}"
T60_INITRAMFS="${T60_INITRAMFS:-$REPO/data/processed/m2-systemd-full-t60-initramfs.cpio.gz}"
KERNEL="${T61_KERNEL:-$REPO/data/processed/m4-live/vmlinuz-6.8.0-163-generic}"
GRUB_EFI="${T61_GRUB_EFI:-$REPO/data/processed/m4-live/BOOTLOONGARCH64.EFI}"
SYSTEMD_BOOT="${T61_SYSTEMD_BOOT:-$REPO/data/processed/rootfs-m2-systemd-full-t60/usr/lib/systemd/boot/efi/systemd-bootloongarch64.efi}"
FIRMWARE="${T61_FIRMWARE:-$REPO/data/processed/m4-grub/firmware-built/QEMU_EFI.fd}"
KERNEL_NAME="vmlinuz-6.8.0-163-generic"
INITRD_NAME="initrd.img"
CMDLINE="console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1 systemd.log_level=info"
ESP_KIB="${T61_ESP_KIB:-262144}"        # 256 MiB FAT32 (kernel 12 MiB + initrd 70 MiB)
EFI_IMG_KIB=16384                      # 16 MiB El Torito EFI FAT image
EPOCH="${SOURCE_DATE_EPOCH:-315532800}"

mkdir -p "$OUT" "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1
echo "# T61 UEFI systemd artifacts build"
echo "date: $(date -Is)"
echo "out: $OUT"
echo "t60_initramfs: $T60_INITRAMFS"
echo "kernel: $KERNEL"
echo "grub_efi: $GRUB_EFI"
echo "systemd_boot: $SYSTEMD_BOOT"
echo "firmware (test-only, not embedded): $FIRMWARE"
echo

for f in "$T60_INITRAMFS" "$KERNEL" "$GRUB_EFI" "$SYSTEMD_BOOT"; do
    [ -f "$f" ] || { echo "ERROR: missing input: $f" >&2; exit 1; }
done
command -v mkfs.fat >/dev/null || { echo "ERROR: mkfs.fat missing" >&2; exit 1; }
command -v mcopy >/dev/null || { echo "ERROR: mtools missing (m4-env)" >&2; exit 1; }
command -v xorriso >/dev/null || { echo "ERROR: xorriso missing (m4-env)" >&2; exit 1; }

echo "## input provenance"
sha256sum "$T60_INITRAMFS" "$KERNEL" "$GRUB_EFI" "$SYSTEMD_BOOT" "$FIRMWARE"
echo "t60_initramfs_bytes: $(stat -c %s "$T60_INITRAMFS")"
echo "kernel_bytes: $(stat -c %s "$KERNEL")"
file "$KERNEL" "$SYSTEMD_BOOT" "$GRUB_EFI"

# Fresh T61 output directory only (never touch M4/B2/T60 originals).
case "$OUT" in
    "$REPO"/data/processed/m2-systemd-uefi-t61) ;;
    *) echo "ERROR: refusing to rebuild unexpected OUT path: $OUT" >&2; exit 1 ;;
esac
rm -rf -- "$OUT"
mkdir -p "$OUT/boot/grub" "$OUT/EFI/BOOT"
cp "$KERNEL" "$OUT/boot/$KERNEL_NAME"
cp "$T60_INITRAMFS" "$OUT/boot/$INITRD_NAME"
cp "$GRUB_EFI" "$OUT/EFI/BOOT/BOOTLOONGARCH64.EFI"
BRUB_EFI_SHA="$(sha256sum "$OUT/EFI/BOOT/BOOTLOONGARCH64.EFI" | cut -d' ' -f1)"
KERNEL_SHA="$(sha256sum "$OUT/boot/$KERNEL_NAME" | cut -d' ' -f1)"
INITRD_SHA="$(sha256sum "$OUT/boot/$INITRD_NAME" | cut -d' ' -f1)"
echo "copied kernel_sha256=$KERNEL_SHA initrd_sha256=$INITRD_SHA grub_efi_sha256=$BRUB_EFI_SHA"

cat > "$OUT/boot/grub/grub.cfg" <<EOF
set timeout=0
set default=0
set pager=0
menuentry 'Ubuntu Noble loong64 T61 full systemd (GRUB UEFI, kernel+initramfs)' --id t61-grub {
  echo 'M2_SYSTEMD_UEFI_T61_GRUB_MENU_START'
  search --no-floppy --file --set=root /boot/$KERNEL_NAME
  echo 'M2_SYSTEMD_UEFI_T61_GRUB_ROOT_SET'
  echo "M2_SYSTEMD_UEFI_T61_GRUB_ROOT=\$root"
  linux /boot/$KERNEL_NAME $CMDLINE
  echo 'M2_SYSTEMD_UEFI_T61_GRUB_LINUX_OK'
  initrd /boot/$INITRD_NAME
  echo 'M2_SYSTEMD_UEFI_T61_GRUB_INITRD_OK'
  boot
}
EOF
cp "$OUT/boot/grub/grub.cfg" "$OUT/EFI/BOOT/grub.cfg"
echo "grub.cfg:"; cat "$OUT/boot/grub/grub.cfg"

# ---------------------------------------------------------------------------
# 1) GRUB ESP: FAT32 superfloppy image (EDK2 removable path /EFI/BOOT/BOOTLOONGARCH64.EFI)
# ---------------------------------------------------------------------------
echo
echo "## grub-esp.img"
ESP="$OUT/grub-esp.img"
rm -f "$ESP"
mkfs.fat --invariant -i 0x54363147 -C -F 32 -n T61GRUB "$ESP" "$ESP_KIB" >/dev/null
mmd -i "$ESP" ::/EFI
mmd -i "$ESP" ::/EFI/BOOT
mmd -i "$ESP" ::/boot
mmd -i "$ESP" ::/boot/grub
mcopy -i "$ESP" "$OUT/EFI/BOOT/BOOTLOONGARCH64.EFI" ::/EFI/BOOT/BOOTLOONGARCH64.EFI
mcopy -i "$ESP" "$OUT/boot/grub/grub.cfg" ::/boot/grub/grub.cfg
mcopy -i "$ESP" "$OUT/boot/grub/grub.cfg" ::/EFI/BOOT/grub.cfg
mcopy -i "$ESP" "$OUT/boot/$KERNEL_NAME" "::/boot/$KERNEL_NAME"
mcopy -i "$ESP" "$OUT/boot/$INITRD_NAME" "::/boot/$INITRD_NAME"
mdir -i "$ESP" ::/EFI/BOOT ::/boot ::/boot/grub | head -40
echo "grub_esp_bytes=$(stat -c %s "$ESP")"
echo "grub_esp_sha256=$(sha256sum "$ESP" | cut -d' ' -f1)"

# ---------------------------------------------------------------------------
# 2) GRUB ISO: ISO9660 + El Torito EFI (16 MiB FAT16 efi.img) with same payload
# ---------------------------------------------------------------------------
echo
echo "## grub-iso.iso"
ISO="$OUT/grub-iso.iso"
EFI_IMG="$OUT/efi.img"
rm -f "$EFI_IMG"
mkfs.fat --invariant -i 0x54363145 -C -F 16 -n T61EFI "$EFI_IMG" "$EFI_IMG_KIB" >/dev/null
mmd -i "$EFI_IMG" ::/EFI
mmd -i "$EFI_IMG" ::/EFI/BOOT
mcopy -i "$EFI_IMG" "$OUT/EFI/BOOT/BOOTLOONGARCH64.EFI" ::/EFI/BOOT/BOOTLOONGARCH64.EFI
mcopy -i "$EFI_IMG" "$OUT/EFI/BOOT/grub.cfg" ::/EFI/BOOT/grub.cfg
ISO_TREE="$OUT/iso-tree"
rm -rf -- "$ISO_TREE"
mkdir -p "$ISO_TREE/boot/grub" "$ISO_TREE/EFI/BOOT"
cp "$OUT/boot/$KERNEL_NAME" "$ISO_TREE/boot/$KERNEL_NAME"
cp "$OUT/boot/$INITRD_NAME" "$ISO_TREE/boot/$INITRD_NAME"
cp "$OUT/boot/grub/grub.cfg" "$ISO_TREE/boot/grub/grub.cfg"
cp "$OUT/EFI/BOOT/BOOTLOONGARCH64.EFI" "$ISO_TREE/EFI/BOOT/BOOTLOONGARCH64.EFI"
cp "$OUT/EFI/BOOT/grub.cfg" "$ISO_TREE/EFI/BOOT/grub.cfg"
cp "$EFI_IMG" "$ISO_TREE/boot/grub/efi.img"
MODDATE="$(date -u -d "@$EPOCH" +%Y%m%d%H%M%S00)"
find "$ISO_TREE" -exec touch -h -d "@$EPOCH" {} +
rm -f "$ISO"
xorriso -as mkisofs -r -J -joliet-long -V "T61_SYSTEMD" \
    --modification-date="$MODDATE" \
    -e boot/grub/efi.img -no-emul-boot -isohybrid-gpt-basdat \
    -o "$ISO" "$ISO_TREE"
echo "iso_bytes=$(stat -c %s "$ISO")"
echo "iso_sha256=$(sha256sum "$ISO" | cut -d' ' -f1)"
xorriso -indev "$ISO" -report_el_torito plain 2>&1 | sed -n '1,20p' || true

# ---------------------------------------------------------------------------
# 3) systemd-boot attempt: FAT32 ESP with T59 systemd-boot + loader entries
# ---------------------------------------------------------------------------
echo
echo "## systemd-boot-esp.img"
SB_ESP="$OUT/systemd-boot-esp.img"
rm -f "$SB_ESP"
mkfs.fat --invariant -i 0x54363153 -C -F 32 -n T61SBOOT "$SB_ESP" "$ESP_KIB" >/dev/null
mmd -i "$SB_ESP" ::/EFI
mmd -i "$SB_ESP" ::/EFI/BOOT
mmd -i "$SB_ESP" ::/EFI/systemd
mmd -i "$SB_ESP" ::/loader
mmd -i "$SB_ESP" ::/loader/entries
mmd -i "$SB_ESP" ::/boot
mcopy -i "$SB_ESP" "$SYSTEMD_BOOT" ::/EFI/BOOT/BOOTLOONGARCH64.EFI
mcopy -i "$SB_ESP" "$SYSTEMD_BOOT" ::/EFI/systemd/systemd-bootloongarch64.efi
mcopy -i "$SB_ESP" "$OUT/boot/$KERNEL_NAME" "::/boot/$KERNEL_NAME"
mcopy -i "$SB_ESP" "$OUT/boot/$INITRD_NAME" "::/boot/$INITRD_NAME"
cat > "$OUT/loader.conf" <<EOF
default t61.conf
timeout 0
editor no
console-mode keep
EOF
cat > "$OUT/loader-entry.conf" <<EOF
title Ubuntu Noble loong64 T61 systemd-boot (kernel+initramfs)
linux /boot/$KERNEL_NAME
initrd /boot/$INITRD_NAME
options $CMDLINE
EOF
mcopy -i "$SB_ESP" "$OUT/loader.conf" ::/loader/loader.conf
mcopy -i "$SB_ESP" "$OUT/loader-entry.conf" ::/loader/entries/t61.conf
mdir -i "$SB_ESP" ::/EFI/BOOT ::/EFI/systemd ::/loader ::/loader/entries ::/boot | head -50
echo "systemd_boot_esp_bytes=$(stat -c %s "$SB_ESP")"
echo "systemd_boot_esp_sha256=$(sha256sum "$SB_ESP" | cut -d' ' -f1)"

# ---------------------------------------------------------------------------
# 4) manifest
# ---------------------------------------------------------------------------
sha256sum "$T60_INITRAMFS" "$KERNEL" "$GRUB_EFI" "$SYSTEMD_BOOT" "$FIRMWARE" > "$OUT/inputs.sha256"

{
    echo "# T61 UEFI-bootable artifacts (data/processed/m2-systemd-uefi-t61; gitignored)"
    echo "format=m2-systemd-uefi-t61"
    echo "kernel=$KERNEL_NAME"
    echo "kernel_sha256=$KERNEL_SHA"
    echo "initrd=$INITRD_NAME"
    echo "initrd_sha256=$INITRD_SHA"
    echo "initrd_source=T60 full systemd initramfs (69,852,457 B, copied verbatim)"
    echo "grub_efi_sha256=$BRUB_EFI_SHA"
    echo "grub_efi_source=$GRUB_EFI (M4a/B2; not rebuilt)"
    echo "grub_esp=grub-esp.img"
    echo "grub_esp_bytes=$(stat -c %s "$ESP")"
    echo "grub_esp_sha256=$(sha256sum "$ESP" | cut -d' ' -f1)"
    echo "grub_iso=grub-iso.iso"
    echo "grub_iso_bytes=$(stat -c %s "$ISO")"
    echo "grub_iso_sha256=$(sha256sum "$ISO" | cut -d' ' -f1)"
    echo "systemd_boot_esp=systemd-boot-esp.img"
    echo "systemd_boot_esp_bytes=$(stat -c %s "$SB_ESP")"
    echo "systemd_boot_esp_sha256=$(sha256sum "$SB_ESP" | cut -d' ' -f1)"
    echo "systemd_boot_efi_sha256=$(sha256sum "$SYSTEMD_BOOT" | cut -d' ' -f1)"
    echo "systemd_boot_efi_source=$SYSTEMD_BOOT (T60 rootfs / T59 deb)"
    echo "firmware_test_only=$FIRMWARE"
    echo "firmware_sha256=$(sha256sum "$FIRMWARE" | cut -d' ' -f1)"
    echo "cmdline=$CMDLINE"
    echo "note=QEMU-only UEFI boot test artifacts; firmware test epoch 2025.02 Debian edk2 source build; no Secure Boot"
} > "$OUT/m2-systemd-uefi-t61.env"
echo
cat "$OUT/m2-systemd-uefi-t61.env"
echo
echo "M2_SYSTEMD_UEFI_T61_ARTIFACTS_BUILT=yes"
echo "DONE"
