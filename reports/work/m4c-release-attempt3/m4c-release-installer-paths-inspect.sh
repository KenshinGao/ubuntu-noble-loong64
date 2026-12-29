#!/usr/bin/env bash
# Read-only inspection of an installed T64 target image for T65:
# fstab, GRUB, dpkg database, stock chrony drop-ins, and absence of
# installer/verify payload and units.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMG="${1:-}"
OUT="${2:-}"
if [ -z "$IMG" ] || [ -z "$OUT" ]; then
    echo "usage: $0 <target-image> <output-file>" >&2
    exit 2
fi
[ -f "$IMG" ] || { echo "ERROR: target image missing: $IMG" >&2; exit 1; }
command -v losetup >/dev/null || { echo "ERROR: losetup missing" >&2; exit 1; }
command -v debugfs >/dev/null || { echo "ERROR: debugfs missing" >&2; exit 1; }

TMP="$(mktemp -d)"
LOOP=""
cleanup() {
    [ -n "$LOOP" ] && losetup -d "$LOOP" 2>/dev/null || true
    rm -rf -- "$TMP"
}
trap cleanup EXIT
LOOP="$(losetup -r -P --find --show "$IMG")" || { echo "ERROR: losetup failed" >&2; exit 1; }
ROOT="${LOOP}p2"
[ -b "$ROOT" ] || ROOT="${LOOP}2"
[ -b "$ROOT" ] || { echo "ERROR: target root partition device missing" >&2; exit 1; }

REF_STATUS="$REPO/data/processed/release-final/ubuntu-24.04-live-server-loong64/rootfs/var/lib/dpkg/status"
STATUS_FILE="$TMP/dpkg-status"
debugfs -R "dump /var/lib/dpkg/status $STATUS_FILE" "$ROOT" >/dev/null 2>&1 || true

fstab="$(debugfs -R 'cat /etc/fstab' "$ROOT" 2>/dev/null || true)"
grub="$(debugfs -R 'cat /boot/grub/grub.cfg' "$ROOT" 2>/dev/null || true)"

state() {
    local p="$1"
    if debugfs -R "stat $p" "$ROOT" 2>&1 | grep -q 'File not found'; then
        echo absent
    else
        echo present
    fi
}

pkg_count=0
installed_count=0
other_count=0
status_sha="missing"
if [ -s "$STATUS_FILE" ]; then
    pkg_count="$(grep -c '^Package:' "$STATUS_FILE" || true)"
    installed_count="$(grep -c '^Status: install ok installed$' "$STATUS_FILE" || true)"
    other_count="$(grep '^Status:' "$STATUS_FILE" | grep -vc '^Status: install ok installed$' || true)"
    status_sha="$(sha256sum "$STATUS_FILE" | cut -d' ' -f1)"
fi
ref_sha="missing"
[ -f "$REF_STATUS" ] && ref_sha="$(sha256sum "$REF_STATUS" | cut -d' ' -f1)"
matches=no
[ "$status_sha" = "$ref_sha" ] && [ "$status_sha" != "missing" ] && matches=yes

fstab_root=no
printf '%s\n' "$fstab" | grep -q '^UUID=.* / ext4' && fstab_root=yes
fstab_esp=no
printf '%s\n' "$fstab" | grep -q ' /boot/efi ' && fstab_esp=yes
grub_menu=no
printf '%s\n' "$grub" | grep -q "menuentry 'Ubuntu Server'" && grub_menu=yes
grub_partuuid=no
printf '%s\n' "$grub" | grep -q 'root=PARTUUID=' && grub_partuuid=yes
grub_initrd=no
printf '%s\n' "$grub" | grep -q '^[[:space:]]*initrd ' && grub_initrd=yes

chrony_dropin_dir="$(state /etc/systemd/system/chrony.service.d)"
verify_service="$(state /etc/systemd/system/ubuntu-release-verify.service)"
verify_timer="$(state /etc/systemd/system/ubuntu-release-verify.timer)"
verify_service_want="$(state /etc/systemd/system/multi-user.target.wants/ubuntu-release-verify.service)"
verify_timer_want="$(state /etc/systemd/system/timers.target.wants/ubuntu-release-verify.timer)"
verify_payload="$(state /usr/lib/ubuntu-verify)"
installer_payload="$(state /usr/lib/ubuntu-installer)"
installer_unit="$(state /usr/lib/systemd/system/ubuntu-installer.service)"
installer_want="$(state /etc/systemd/system/multi-user.target.wants/ubuntu-installer.service)"

{
    echo "# T65 target disk inspection"
    echo "TARGET_IMAGE=$IMG"
    echo "TARGET_IMAGE_BYTES=$(stat -c %s "$IMG")"
    echo "DPKG_PACKAGE_COUNT=$pkg_count"
    echo "DPKG_INSTALLED_STATUS_COUNT=$installed_count"
    echo "DPKG_OTHER_STATUS_COUNT=$other_count"
    echo "DPKG_STATUS_SHA256=$status_sha"
    echo "RELEASE_STATUS_SHA256=$ref_sha"
    echo "DPKG_STATUS_MATCHES_RELEASE=$matches"
    echo "FSTAB_ROOT_LINE=$fstab_root"
    echo "FSTAB_ESP_PRESENT=$fstab_esp"
    echo "GRUB_MENU_UBUNTU_SERVER=$grub_menu"
    echo "GRUB_ROOT_PARTUUID=$grub_partuuid"
    echo "GRUB_INITRD_PRESENT=$grub_initrd"
    echo "CHRONY_DROPIN_DIR_PRESENT=$chrony_dropin_dir"
    echo "VERIFY_SERVICE_PRESENT=$verify_service"
    echo "VERIFY_TIMER_PRESENT=$verify_timer"
    echo "VERIFY_SERVICE_WANT_PRESENT=$verify_service_want"
    echo "VERIFY_TIMER_WANT_PRESENT=$verify_timer_want"
    echo "VERIFY_PAYLOAD_PRESENT=$verify_payload"
    echo "INSTALLER_PAYLOAD_PRESENT=$installer_payload"
    echo "INSTALLER_UNIT_PRESENT=$installer_unit"
    echo "INSTALLER_WANT_PRESENT=$installer_want"
    echo
    echo "## /etc/fstab"
    printf '%s\n' "$fstab"
    echo
    echo "## /boot/grub/grub.cfg"
    printf '%s\n' "$grub"
    echo
    echo "## /var/lib/dpkg/status (counts above; full file not copied to report)"
    echo "package_count=$pkg_count installed_status_count=$installed_count other_status_count=$other_count"
    echo
    echo "## /var/lib/dpkg/updates"
    debugfs -R 'ls -l /var/lib/dpkg/updates' "$ROOT" 2>&1 || true
    echo
    echo "## key path states"
    for p in \
        /etc/systemd/system/chrony.service.d \
        /etc/systemd/system/ubuntu-release-verify.service \
        /etc/systemd/system/ubuntu-release-verify.timer \
        /etc/systemd/system/timers.target.wants/ubuntu-release-verify.timer \
        /etc/systemd/system/multi-user.target.wants/ubuntu-release-verify.service \
        /usr/lib/ubuntu-verify \
        /usr/lib/ubuntu-installer \
        /usr/lib/systemd/system/ubuntu-installer.service \
        /etc/systemd/system/multi-user.target.wants/ubuntu-installer.service; do
        printf '%s %s\n' "$(state "$p")" "$p"
    done
} > "$OUT"

cat "$OUT"
