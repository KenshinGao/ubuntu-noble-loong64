#!/usr/bin/env bash
# Build the release target-ESP image used by the installer (64 MiB FAT16,
# removable-path GRUB EFI only, formal FAT label).  No historical artifacts
# are read for writing; the GRUB EFI is read from the release profile source.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export RELEASE_OUT_BASE="${RELEASE_OUT_BASE:-$REPO/data/processed/release-final}"
. "$REPO/scripts/release/release-profile.env"
. "$REPO/scripts/bootstrap/m4-env.sh"
export MTOOLS_SKIP_CHECK="${MTOOLS_SKIP_CHECK:-1}"

OUT="${TARGET_ESP_OUT:-$RELEASE_DIR/${RELEASE_NAME}-target-esp.img}"
[ -f "$RELEASE_GRUB_EFI" ] || { echo "ERROR: missing GRUB EFI: $RELEASE_GRUB_EFI" >&2; exit 1; }
if [ -e "$OUT" ]; then
    echo "ERROR: target ESP image already exists (refusing to overwrite): $OUT" >&2
    exit 1
fi
mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"
mkfs.fat --invariant -i 0x55425554 -C -F 16 -n "$ESP_FAT_LABEL" "$OUT" 65536 >/dev/null
mmd -i "$OUT" ::/EFI
mmd -i "$OUT" ::/EFI/BOOT
mcopy -i "$OUT" "$RELEASE_GRUB_EFI" ::/EFI/BOOT/BOOTLOONGARCH64.EFI
echo "target_esp=$OUT"
echo "target_esp_bytes=$(stat -c %s "$OUT")"
echo "target_esp_sha256=$(sha256sum "$OUT" | cut -d' ' -f1)"
echo "target_esp_fat_label=$ESP_FAT_LABEL"
echo "RELEASE_TARGET_ESP_OK"
