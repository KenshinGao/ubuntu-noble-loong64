#!/usr/bin/env bash
# Build the M4 B2 QEMU-testable live ISO (UEFI El Torito via GRUB LoongArch64)
# and a QEMU-only GPT boot-disk fixture that mirrors the ISO payload.
#
# Outputs (data/processed/m4-live/):
#   m4-live${SUFFIX}.iso              ISO9660+Joliet with El Torito EFI boot
#   m4-live-qemu-boot${SUFFIX}.img    QEMU-only GPT disk: p1 ESP (GRUB+kernel+
#                                     initrd+grub.cfg), p2 raw rootfs.squashfs
#   esp-live.img                      64 MiB FAT16 ESP image used in the fixture
#
# Env:
#   M4_AUTOINSTALL=1 M4_TARGET=/dev/vdb M4_REBOOT=1 -> live grub cmdline
#   M4_SUFFIX=-auto   suffix for output names (autoinstall variants)
#   M4_REBUILD=1      rebuild live rootfs/squashfs first
#   M4_JOBS, M4_WITH_MODULES as in build-m4-live-rootfs.sh
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$REPO/scripts/bootstrap/m4-env.sh"

OUT="${M4_LIVE_OUT:-$REPO/data/processed/m4-live}"
LOG="${M4_ISO_LOG:-$REPO/reports/work/m4-live-iso.log}"
SUFFIX="${M4_SUFFIX:-}"
ISO="${M4_ISO_OUT:-$OUT/m4-live${SUFFIX}.iso}"
QDISK="${M4_QDISK_OUT:-$OUT/m4-live-qemu-boot${SUFFIX}.img}"
KERNEL_NAME="${M4_KERNEL_NAME:-vmlinuz-6.8.0-163-generic}"
INITRD_NAME="${M4_INITRD_NAME:-initrd.img-m4-live}"
JOBS="${M4_JOBS:-2}"

mkdir -p "$OUT" "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1
echo "# M4 B2 live ISO build"
echo "date: $(date -Is)"
echo "out: $OUT iso: $ISO qemu_boot_disk: $QDISK suffix: ${SUFFIX:-none}"
echo "autoinstall: ${M4_AUTOINSTALL:-0} target: ${M4_TARGET:-/dev/vdb} reboot: ${M4_REBOOT:-0}"
echo

need=("$OUT/rootfs.squashfs" "$OUT/m4-live-initramfs.cpio.gz" "$OUT/$KERNEL_NAME" "$OUT/vmlinux-6.8.0-163" "$OUT/target-esp.img")
missing=0
for p in "${need[@]}"; do
    [ -f "$p" ] || { echo "missing: $p"; missing=1; }
done
if [ "$missing" = 1 ] || [ "${M4_REBUILD:-0}" = 1 ]; then
    echo "## building live rootfs/squashfs first"
    "$REPO/scripts/bootstrap/build-m4-live-rootfs.sh"
fi
# Refresh grub-live.cfg / EFI / El Torito image with current cmdline env.
"$REPO/scripts/bootstrap/build-m4-grub-efi.sh"
[ -f "$OUT/grub-live.cfg" ] || { echo "ERROR: grub-live.cfg missing" >&2; exit 1; }

command -v xorriso >/dev/null || { echo "ERROR: xorriso missing" >&2; exit 1; }

echo
echo "## ISO9660 tree + El Torito EFI"
TREE="$OUT/iso-tree"
rm -rf -- "$TREE"
mkdir -p "$TREE/boot/grub" "$TREE/live"
install -m 0644 "$OUT/$KERNEL_NAME" "$TREE/boot/$KERNEL_NAME"
install -m 0644 "$OUT/m4-live-initramfs.cpio.gz" "$TREE/boot/$INITRD_NAME"
install -m 0644 "$OUT/grub-live.cfg" "$TREE/boot/grub/grub.cfg"
install -m 0644 "$OUT/rootfs.squashfs" "$TREE/live/rootfs.squashfs"
install -m 0644 "$OUT/efi-boot.img" "$TREE/boot/grub/efi.img"
install -m 0644 "$OUT/m4-live.env" "$TREE/live/m4-live.env"
# Also expose the ESP tree in the ISO9660 filesystem (USB-image convention;
# avoids xorriso's "no directory /EFI/BOOT" warning).
mkdir -p "$TREE/EFI/BOOT"
install -m 0644 "$OUT/BOOTLOONGARCH64.EFI" "$TREE/EFI/BOOT/BOOTLOONGARCH64.EFI"
install -m 0644 "$OUT/grub-live.cfg" "$TREE/EFI/BOOT/grub.cfg"
# Pin all ISO tree timestamps so the xorriso output is reproducible.
EPOCH="${SOURCE_DATE_EPOCH:-315532800}"
MODDATE="$(date -u -d "@$EPOCH" +%Y%m%d%H%M%S00)"
find "$TREE" -exec touch -h -d "@$EPOCH" {} +
find "$TREE" -type f -printf '%P %s\n' | sort

rm -f "$ISO"
xorriso -as mkisofs \
    -r -J -joliet-long -V "M4_LIVE" \
    --modification-date="$MODDATE" \
    -e boot/grub/efi.img -no-emul-boot \
    -isohybrid-gpt-basdat \
    -o "$ISO" "$TREE"
echo "iso_bytes: $(stat -c %s "$ISO")"
echo "iso_sha256: $(sha256sum "$ISO" | cut -d' ' -f1)"

echo
echo "## ISO El Torito / system area verification"
xorriso -indev "$ISO" -report_el_torito plain -report_system_area plain 2>&1 | head -80 || true

echo
echo "## QEMU-only UEFI boot-disk fixture (ESP + raw squashfs partition)"
ESP_LIVE="$OUT/esp-live${SUFFIX}.img"
rm -f "$ESP_LIVE"
mkfs.fat --invariant -i 0x4d344c49 -C -F 16 -n M4LIVE "$ESP_LIVE" 65536 >/dev/null
mmd -i "$ESP_LIVE" ::/EFI
mmd -i "$ESP_LIVE" ::/EFI/BOOT
mmd -i "$ESP_LIVE" ::/boot
mmd -i "$ESP_LIVE" ::/boot/grub
mcopy -i "$ESP_LIVE" "$OUT/BOOTLOONGARCH64.EFI" ::/EFI/BOOT/BOOTLOONGARCH64.EFI
mcopy -i "$ESP_LIVE" "$OUT/grub-live.cfg" ::/EFI/BOOT/grub.cfg
mcopy -i "$ESP_LIVE" "$OUT/grub-live.cfg" ::/boot/grub/grub.cfg
mcopy -i "$ESP_LIVE" "$OUT/$KERNEL_NAME" "::/boot/$KERNEL_NAME"
mcopy -i "$ESP_LIVE" "$OUT/m4-live-initramfs.cpio.gz" "::/boot/$INITRD_NAME"
echo "esp_live entries:"; mdir -i "$ESP_LIVE" ::/EFI/BOOT ::/boot

SQ_BYTES="$(stat -c %s "$OUT/rootfs.squashfs")"
ESP_START_SECTORS=2048
ESP_SECTORS=131072
ROOT_START_SECTORS=$((ESP_START_SECTORS + ESP_SECTORS))
ROOT_OFFSET_MIB=$((ROOT_START_SECTORS * 512 / 1048576))
TOTAL_MIB=$(( (ROOT_OFFSET_MIB * 1024 * 1024 + SQ_BYTES + 2 * 1024 * 1024 + 1048575) / 1048576 ))
rm -f "$QDISK"
truncate -s "${TOTAL_MIB}M" "$QDISK"
sfdisk --quiet "$QDISK" <<EOF
label: gpt
label-id: 4D34564C-4956-4544-8000-000000000001
unit: sectors
start=$ESP_START_SECTORS, size=$ESP_SECTORS, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, uuid=4D34564C-4956-4544-8000-000000000002, name="EFI System"
start=$ROOT_START_SECTORS, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, uuid=4D34564C-4956-4544-8000-000000000003, name="live-rootfs"
EOF
dd if="$ESP_LIVE" of="$QDISK" bs=1M seek=1 conv=notrunc,fsync status=none
dd if="$OUT/rootfs.squashfs" of="$QDISK" bs=1M seek="$ROOT_OFFSET_MIB" conv=notrunc,fsync status=none
echo "qemu_boot_disk_bytes: $(stat -c %s "$QDISK")"
echo "qemu_boot_disk_root_offset_sectors: $ROOT_START_SECTORS ($ROOT_OFFSET_MIB MiB)"
echo "qemu_boot_disk_sha256: $(sha256sum "$QDISK" | cut -d' ' -f1)"
sfdisk --dump "$QDISK" | head -12 || true

{
    echo "# M4 B2 ISO artifacts"
    echo "iso=$ISO"
    echo "iso_bytes=$(stat -c %s "$ISO")"
    echo "iso_sha256=$(sha256sum "$ISO" | cut -d' ' -f1)"
    echo "qemu_boot_disk=$QDISK"
    echo "qemu_boot_disk_bytes=$(stat -c %s "$QDISK")"
    echo "qemu_boot_disk_sha256=$(sha256sum "$QDISK" | cut -d' ' -f1)"
    echo "esp_live=$ESP_LIVE"
    echo "esp_live_sha256=$(sha256sum "$ESP_LIVE" | cut -d' ' -f1)"
    echo "grub_live_cfg=$(sha256sum "$OUT/grub-live.cfg" | cut -d' ' -f1)"
    echo "autoinstall=${M4_AUTOINSTALL:-0} target=${M4_TARGET:-/dev/vdb} reboot=${M4_REBOOT:-0}"
    echo "note=QEMU-only milestone; ISO tested in QEMU on Loongson host, no physical install requirement"
} > "$OUT/m4-iso${SUFFIX}.env"
echo
cat "$OUT/m4-iso${SUFFIX}.env"
echo
echo "M4_ISO_BUILT=yes"
echo "DONE"
