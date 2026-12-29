#!/usr/bin/env bash
# Build the GRUB LoongArch64 EFI standalone image and the FAT boot/ESP images
# used by the M4 B2 live ISO and QEMU boot fixture.
#
# Consumes m4-grub's build artifacts (module dir), never builds GRUB itself.
# Outputs under data/processed/m4-live/:
#   BOOTLOONGARCH64.EFI    monolithic GRUB EFI image (early config = early.cfg)
#   early.cfg              embedded early config (searches /boot/grub/grub.cfg,
#                          then /EFI/BOOT/grub.cfg)
#   grub-live.cfg          live menu (kernel/initrd paths + QEMU test cmdline)
#   efi-boot.img           16 MiB FAT16 El Torito EFI boot image (EFI + live cfg)
#   target-esp.img         64 MiB FAT16 ESP image (EFI only; copied to target disk)
#
# Env:
#   M4_GRUB_MODDIR   module dir (default data/processed/m4-grub/build-effi/grub-core)
#   M4_GRUB_MKIMAGE  grub-mkimage binary (default: host grub-mkimage; supports -O loongarch64-efi)
#   M4_AUTOINSTALL=1 M4_TARGET=/dev/vdb M4_REBOOT=1  add autoinstall cmdline to menu
#   M4_KERNEL_NAME (default vmlinuz-6.8.0-163-generic)
#   M4_INITRD_NAME (default initrd.img-m4-live)
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$REPO/scripts/bootstrap/m4-env.sh"

OUT="${M4_LIVE_OUT:-$REPO/data/processed/m4-live}"
LOG="${M4_GRUB_EFI_LOG:-$REPO/reports/work/m4-grub-efi.log}"
MODDIR="${M4_GRUB_MODDIR:-$REPO/data/processed/m4-grub/build-effi/grub-core}"
MKIMAGE="${M4_GRUB_MKIMAGE:-grub-mkimage}"
KERNEL_NAME="${M4_KERNEL_NAME:-vmlinuz-6.8.0-163-generic}"
INITRD_NAME="${M4_INITRD_NAME:-initrd.img-m4-live}"
AUTOINSTALL="${M4_AUTOINSTALL:-0}"
TARGET_DEV="${M4_TARGET:-/dev/vdb}"
REBOOT="${M4_REBOOT:-0}"
EXTRA_CMDLINE="${M4_GRUB_CMDLINE_EXTRA:-}"

mkdir -p "$OUT" "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1
echo "# M4 GRUB EFI / ESP image build"
echo "date: $(date -Is)"
echo "out: $OUT"
echo "grub_moddir: $MODDIR"
echo "grub_mkimage: $MKIMAGE"
echo "kernel_name: $KERNEL_NAME"
echo "autoinstall: $AUTOINSTALL target: $TARGET_DEV reboot: $REBOOT"
echo

for f in moddep.lst command.lst fs.lst partmap.lst linux.mod normal.mod iso9660.mod fat.mod; do
    [ -f "$MODDIR/$f" ] || { echo "ERROR: missing GRUB module dir file: $MODDIR/$f" >&2; exit 1; }
done
command -v "$MKIMAGE" >/dev/null || { echo "ERROR: grub-mkimage not found: $MKIMAGE" >&2; exit 1; }
command -v mkfs.fat >/dev/null || { echo "ERROR: mkfs.fat not found" >&2; exit 1; }
command -v mmd >/dev/null && command -v mcopy >/dev/null || { echo "ERROR: mtools not found (source m4-env.sh)" >&2; exit 1; }

echo "## early.cfg"
cat > "$OUT/early.cfg" <<'EOF'
insmod part_gpt
insmod part_msdos
insmod fat
insmod iso9660
insmod ext2
insmod search_fs_file
search --no-floppy --file --set=root /boot/grub/grub.cfg
configfile ($root)/boot/grub/grub.cfg
search --no-floppy --file --set=root /EFI/BOOT/grub.cfg
configfile ($root)/EFI/BOOT/grub.cfg
EOF
cat "$OUT/early.cfg"

echo
echo "## live grub.cfg"
CMD="console=ttyS0,115200 earlycon m4.live.media=auto"
if [ "$AUTOINSTALL" = 1 ]; then
    CMD="$CMD m4.autoinstall=1 m4.target=$TARGET_DEV"
fi
if [ "$REBOOT" = 1 ]; then
    CMD="$CMD m4.reboot=1"
fi
if [ -n "$EXTRA_CMDLINE" ]; then
    CMD="$CMD $EXTRA_CMDLINE"
fi
echo "live_kernel_cmdline: $CMD"
cat > "$OUT/grub-live.cfg" <<EOF
set timeout=2
set default=0
set pager=0
menuentry 'Ubuntu Noble loong64 live (M4 B2 QEMU milestone)' --id m4-live {
  echo 'M4_GRUB_LIVE_MENU_START'
  search --no-floppy --file --set=root /boot/$KERNEL_NAME
  echo 'M4_GRUB_LIVE_ROOT_SET'
  linux /boot/$KERNEL_NAME $CMD
  echo 'M4_GRUB_LIVE_LINUX_OK'
  initrd /boot/$INITRD_NAME
  echo 'M4_GRUB_LIVE_INITRD_OK'
  boot
}
EOF
cat "$OUT/grub-live.cfg"

echo
echo "## BOOTLOONGARCH64.EFI"
MODS=""
for m in normal configfile search search_fs_file search_fs_uuid search_label \
         part_gpt part_msdos fat iso9660 ext2 linux echo test cat boot sleep \
         serial terminal terminfo minicmd; do
    if [ -f "$MODDIR/$m.mod" ]; then
        MODS="$MODS $m"
    else
        echo "skip missing module: $m"
    fi
done
echo "modules:$MODS"
rm -f "$OUT/BOOTLOONGARCH64.EFI"
"$MKIMAGE" -O loongarch64-efi -d "$MODDIR" -p / -c "$OUT/early.cfg" \
    -o "$OUT/BOOTLOONGARCH64.EFI" $MODS
file "$OUT/BOOTLOONGARCH64.EFI"
case "$(file "$OUT/BOOTLOONGARCH64.EFI")" in
    *"PE32+ executable (EFI application) LoongArch 64-bit"*) ;;
    *) echo "ERROR: BOOTLOONGARCH64.EFI is not a LoongArch EFI application" >&2; exit 1 ;;
esac
echo "efi_bytes: $(stat -c %s "$OUT/BOOTLOONGARCH64.EFI")"
echo "efi_sha256: $(sha256sum "$OUT/BOOTLOONGARCH64.EFI" | cut -d' ' -f1)"

make_fat16() {
    local img="$1" kib="$2" label="$3" volid="$4"
    rm -f "$img"
    # --invariant + fixed volume id + SOURCE_DATE_EPOCH (m4-env.sh) make the
    # FAT images bit-reproducible.
    mkfs.fat --invariant -i "$volid" -C -F 16 -n "$label" "$img" "$kib" >/dev/null
    mmd -i "$img" ::/EFI
    mmd -i "$img" ::/EFI/BOOT
}

echo
echo "## efi-boot.img (16 MiB FAT16, El Torito EFI boot image)"
make_fat16 "$OUT/efi-boot.img" 16384 M4EFI 0x4d344546
mcopy -i "$OUT/efi-boot.img" "$OUT/BOOTLOONGARCH64.EFI" ::/EFI/BOOT/BOOTLOONGARCH64.EFI
mcopy -i "$OUT/efi-boot.img" "$OUT/grub-live.cfg" ::/EFI/BOOT/grub.cfg
mdir -i "$OUT/efi-boot.img" ::/EFI/BOOT
echo "efi_boot_img_bytes: $(stat -c %s "$OUT/efi-boot.img")"
echo "efi_boot_img_sha256: $(sha256sum "$OUT/efi-boot.img" | cut -d' ' -f1)"

echo
echo "## target-esp.img (64 MiB FAT16, target ESP; EFI only)"
make_fat16 "$OUT/target-esp.img" 65536 M4ESP 0x4d344553
mcopy -i "$OUT/target-esp.img" "$OUT/BOOTLOONGARCH64.EFI" ::/EFI/BOOT/BOOTLOONGARCH64.EFI
mdir -i "$OUT/target-esp.img" ::/EFI/BOOT
echo "target_esp_img_bytes: $(stat -c %s "$OUT/target-esp.img")"
echo "target_esp_img_sha256: $(sha256sum "$OUT/target-esp.img" | cut -d' ' -f1)"

echo
echo "M4_GRUB_EFI_BUILT=yes"
echo "DONE"
