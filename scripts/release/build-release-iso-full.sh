#!/usr/bin/env bash
# Build the formal release-profile UEFI ISO/ESP from a prepared release rootfs.
#
# Default is dry-run: renders release configs, validates naming/branding, and
# prints the final artifact paths without creating an ISO.  Use --build only
# after the release rootfs/initramfs and installer decisions are final.
#
# Usage: build-release-iso.sh [--dry-run|--build]
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$REPO/scripts/release/release-profile.env"
# T64-owned live-menu label override; T63 profile/template files stay untouched.
. "$REPO/scripts/release/release-profile-full.env"

MODE="dry-run"
case "${1:-}" in
    --dry-run) MODE="dry-run" ;;
    --build) MODE="build" ;;
    -h|--help) echo "usage: $0 [--dry-run|--build]"; exit 0 ;;
    "") ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
esac

echo "# T63 release-profile ISO/ESP build (internal build driver)"
echo "mode=$MODE"
echo
echo "## release profile"
"$REPO/scripts/release/check-release-profile.sh"
echo

[ -d "$RELEASE_ROOTFS" ] || {
    echo "ERROR: release rootfs not found: $RELEASE_ROOTFS" >&2
    echo "Run scripts/release/prepare-release-rootfs.sh first." >&2
    exit 1
}

mkdir -p "$RELEASE_CONFIG_DIR"
render() {
    local template="$1" out="$2"
    python3 "$REPO/scripts/release/render-template.py" \
        "$REPO/scripts/release/templates/$template" > "$out.tmp"
    mv "$out.tmp" "$out"
}

render grub.cfg.full.in "$RELEASE_CONFIG_DIR/grub.cfg"
render loader.conf.in "$RELEASE_CONFIG_DIR/loader.conf"
render loader-entry.conf.in "$RELEASE_CONFIG_DIR/loader-entry.conf"
# Preview only: installed-target config, with a placeholder PARTUUID.  The
# final installer calls finalize-installed-root.sh with the real PARTUUID.
ROOT_PARTUUID="00000000-0000-0000-0000-000000000000" \
    python3 "$REPO/scripts/release/render-template.py" \
    "$REPO/scripts/release/templates/grub-installed.cfg.in" \
    > "$RELEASE_CONFIG_DIR/grub-installed.preview.cfg"

echo "## release config validation"
"$REPO/scripts/release/check-release-branding.sh" \
    --rootfs "$RELEASE_ROOTFS" \
    --file "$RELEASE_CONFIG_DIR/grub.cfg" \
    --file "$RELEASE_CONFIG_DIR/loader.conf" \
    --file "$RELEASE_CONFIG_DIR/loader-entry.conf" \
    --file "$RELEASE_CONFIG_DIR/grub-installed.preview.cfg"

echo
echo "## release output plan"
echo "RELEASE_NAME=$RELEASE_NAME"
echo "ISO_NAME=$ISO_NAME"
echo "ISO_VOLID=$ISO_VOLID"
echo "RELEASE_ISO=$RELEASE_ISO"
echo "RELEASE_ESP=$RELEASE_ESP"
echo "RELEASE_ROOTFS=$RELEASE_ROOTFS"
echo "RELEASE_INITRD=$RELEASE_INITRD"
echo "GRUB_MENU_TITLE=$GRUB_MENU_TITLE"
echo "INSTALLED_GRUB_MENU_TITLE=$INSTALLED_GRUB_MENU_TITLE"
echo "RELEASE_HOSTNAME=$RELEASE_HOSTNAME"
echo "ESP_FAT_LABEL=$ESP_FAT_LABEL"
echo "EFI_FAT_LABEL=$EFI_FAT_LABEL"
[ -e "$RELEASE_INITRD" ] && echo "release_initrd_exists=yes" || {
    echo "release_initrd_exists=no"
    echo "note: run scripts/release/build-release-initramfs.sh before --build"
}
echo "rendered_configs=$RELEASE_CONFIG_DIR"

if [ "$MODE" = "dry-run" ]; then
    echo "dry_run=yes (no ISO/ESP created)"
    echo "RELEASE_DRY_RUN_OK"
    exit 0
fi

echo
echo "## build release-profile ESP/ISO"
if [ -e "$RELEASE_ISO" ]; then
    echo "ERROR: release ISO already exists (refusing to overwrite): $RELEASE_ISO" >&2
    exit 1
fi
if [ -e "$RELEASE_ESP" ]; then
    echo "ERROR: release ESP already exists (refusing to overwrite): $RELEASE_ESP" >&2
    exit 1
fi
[ -e "$RELEASE_INITRD" ] || { echo "ERROR: release initramfs not found: $RELEASE_INITRD" >&2; exit 1; }
[ -e "$RELEASE_ROOTFS/sbin/init" ] || { echo "ERROR: release rootfs is missing /sbin/init" >&2; exit 1; }
[ -e "$RELEASE_ROOTFS/usr/lib/systemd/systemd" ] || { echo "ERROR: release rootfs is not full systemd" >&2; exit 1; }
[ -e "$RELEASE_KERNEL" ] || { echo "ERROR: kernel not found: $RELEASE_KERNEL" >&2; exit 1; }
[ -e "$RELEASE_GRUB_EFI" ] || { echo "ERROR: GRUB EFI not found: $RELEASE_GRUB_EFI" >&2; exit 1; }

if [ -f "$REPO/scripts/bootstrap/m4-env.sh" ]; then
    . "$REPO/scripts/bootstrap/m4-env.sh"
fi
export MTOOLS_SKIP_CHECK="${MTOOLS_SKIP_CHECK:-1}"
command -v mkfs.fat >/dev/null || { echo "ERROR: mkfs.fat missing" >&2; exit 1; }
command -v mcopy >/dev/null || { echo "ERROR: mtools missing" >&2; exit 1; }
command -v xorriso >/dev/null || { echo "ERROR: xorriso missing" >&2; exit 1; }

ESP_TMP="$RELEASE_DIR/.esp.$$.img"
ISO_TMP="$RELEASE_DIR/.iso.$$.iso"
cleanup() { rm -f "$ESP_TMP" "$ISO_TMP"; }
trap cleanup EXIT

echo "## release ESP (FAT32 256 MiB, label $ESP_FAT_LABEL)"
rm -f "$ESP_TMP"
mkfs.fat --invariant -i 0x55424e54 -C -F 32 -n "$ESP_FAT_LABEL" "$ESP_TMP" 262144 >/dev/null
mmd -i "$ESP_TMP" ::/EFI
mmd -i "$ESP_TMP" ::/EFI/BOOT
mmd -i "$ESP_TMP" ::/boot
mmd -i "$ESP_TMP" ::/boot/grub
mcopy -i "$ESP_TMP" "$RELEASE_GRUB_EFI" ::/EFI/BOOT/BOOTLOONGARCH64.EFI
mcopy -i "$ESP_TMP" "$RELEASE_CONFIG_DIR/grub.cfg" ::/boot/grub/grub.cfg
mcopy -i "$ESP_TMP" "$RELEASE_CONFIG_DIR/grub.cfg" ::/EFI/BOOT/grub.cfg
mcopy -i "$ESP_TMP" "$RELEASE_KERNEL" "::/boot/$KERNEL_NAME"
mcopy -i "$ESP_TMP" "$RELEASE_INITRD" "::/boot/$INITRD_NAME"
mv "$ESP_TMP" "$RELEASE_ESP"
trap - EXIT
echo "esp_bytes=$(stat -c %s "$RELEASE_ESP")"
echo "esp_sha256=$(sha256sum "$RELEASE_ESP" | cut -d' ' -f1)"

echo "## release ISO (ISO9660/El Torito EFI, volume label '$ISO_VOLID')"
EFI_IMG="$RELEASE_CONFIG_DIR/efi.img"
rm -f "$EFI_IMG"
mkfs.fat --invariant -i 0x55424e45 -C -F 16 -n "$EFI_FAT_LABEL" "$EFI_IMG" 16384 >/dev/null
mmd -i "$EFI_IMG" ::/EFI
mmd -i "$EFI_IMG" ::/EFI/BOOT
mcopy -i "$EFI_IMG" "$RELEASE_GRUB_EFI" ::/EFI/BOOT/BOOTLOONGARCH64.EFI
mcopy -i "$EFI_IMG" "$RELEASE_CONFIG_DIR/grub.cfg" ::/EFI/BOOT/grub.cfg

ISO_TREE="$RELEASE_DIR/iso-tree"
rm -rf "$ISO_TREE"
mkdir -p "$ISO_TREE/boot/grub" "$ISO_TREE/EFI/BOOT"
install -m 0644 "$RELEASE_KERNEL" "$ISO_TREE/boot/$KERNEL_NAME"
install -m 0644 "$RELEASE_INITRD" "$ISO_TREE/boot/$INITRD_NAME"
install -m 0644 "$RELEASE_CONFIG_DIR/grub.cfg" "$ISO_TREE/boot/grub/grub.cfg"
install -m 0644 "$RELEASE_CONFIG_DIR/grub.cfg" "$ISO_TREE/EFI/BOOT/grub.cfg"
install -m 0644 "$RELEASE_GRUB_EFI" "$ISO_TREE/EFI/BOOT/BOOTLOONGARCH64.EFI"
install -m 0644 "$EFI_IMG" "$ISO_TREE/boot/grub/efi.img"

ISO_ARGS=(-r -J -joliet-long -V "$ISO_VOLID")
if [ -n "${SOURCE_DATE_EPOCH:-}" ]; then
    MODDATE="$(date -u -d "@$SOURCE_DATE_EPOCH" +%Y%m%d%H%M%S00 2>/dev/null || true)"
    [ -n "$MODDATE" ] && ISO_ARGS+=(--modification-date="$MODDATE")
    find "$ISO_TREE" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} + 2>/dev/null || true
fi
xorriso -as mkisofs "${ISO_ARGS[@]}" \
    -e boot/grub/efi.img -no-emul-boot -isohybrid-gpt-basdat \
    -o "$ISO_TMP" "$ISO_TREE"
mv "$ISO_TMP" "$RELEASE_ISO"
trap - EXIT
echo "iso_bytes=$(stat -c %s "$RELEASE_ISO")"
echo "iso_sha256=$(sha256sum "$RELEASE_ISO" | cut -d' ' -f1)"
echo "iso_volid_actual=$(xorriso -indev "$RELEASE_ISO" -pvd_info 2>/dev/null | awk -F"'" '/^Volume id/ {print $2; exit}')"
echo "RELEASE_ESP_BUILT=yes $RELEASE_ESP"
echo "RELEASE_ISO_BUILT=yes $RELEASE_ISO"
