#!/usr/bin/env bash
# Validate the resolved release naming/branding profile before any image build.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$REPO/scripts/release/release-profile.env"
. "$REPO/scripts/release/forbidden-patterns.sh"

fail=0
note() { printf '%s\n' "$*"; }
bad() { printf 'PROFILE_CHECK_FAIL: %s\n' "$*"; fail=$((fail + 1)); }
has_forbidden() { printf '%s\n' "$1" | grep -Eq "$RELEASE_FORBIDDEN_RE"; }
no_forbidden() {
    local name="$1" value="$2"
    if printf '%s\n' "$value" | grep -Eq "$RELEASE_FORBIDDEN_RE"; then
        bad "$name contains internal-only token: $value"
    fi
}

[[ "$UBUNTU_VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || bad "UBUNTU_VERSION is not 24.04[.point]: $UBUNTU_VERSION"
[[ "$RELEASE_NAME" =~ ^ubuntu-[0-9]+\.[0-9]+(\.[0-9]+)?-live-server-loong64$ ]] || bad "RELEASE_NAME is not ubuntu-<version>-live-server-loong64: $RELEASE_NAME"
[[ "$ISO_NAME" == "${RELEASE_NAME}.iso" ]] || bad "ISO_NAME must be RELEASE_NAME.iso: $ISO_NAME"
[[ "$ISO_VOLID" == "Ubuntu "* ]] || bad "ISO_VOLID must start with 'Ubuntu ': $ISO_VOLID"
[[ "${#ISO_VOLID}" -le 32 ]] || bad "ISO_VOLID exceeds 32 bytes: $ISO_VOLID"
[[ "$RELEASE_HOSTNAME" =~ ^[a-z][a-z0-9-]{0,62}$ ]] || bad "RELEASE_HOSTNAME invalid: $RELEASE_HOSTNAME"
[[ "$GRUB_TIMEOUT" =~ ^[0-9]+$ ]] || bad "GRUB_TIMEOUT is not an integer: $GRUB_TIMEOUT"
[[ "$ESP_FAT_LABEL" =~ ^[A-Z0-9_]{1,11}$ ]] || bad "ESP_FAT_LABEL invalid (<=11 uppercase): $ESP_FAT_LABEL"
[[ "$EFI_FAT_LABEL" =~ ^[A-Z0-9_]{1,11}$ ]] || bad "EFI_FAT_LABEL invalid (<=11 uppercase): $EFI_FAT_LABEL"
[[ -n "$GRUB_MENU_TITLE" && -n "$INSTALLED_GRUB_MENU_TITLE" ]] || bad "empty GRUB menu title"
[[ -n "$KERNEL_NAME" && -n "$INITRD_NAME" ]] || bad "empty kernel/initrd name"
[[ "$APT_ORIGIN" == "Ubuntu" ]] || bad "APT_ORIGIN must be Ubuntu: $APT_ORIGIN"
[[ "$APT_SUITE" == "$UBUNTU_SERIES" ]] || bad "APT_SUITE must match series: $APT_SUITE"
[[ "$APT_CODENAME" == "$UBUNTU_SERIES" ]] || bad "APT_CODENAME must match series: $APT_CODENAME"
[[ "$APT_ARCH" == "$UBUNTU_ARCH" ]] || bad "APT_ARCH must match arch: $APT_ARCH"
case "$APT_LABEL" in
    Ubuntu|"Ubuntu ${UBUNTU_VERSION} ${UBUNTU_LTS} ${UBUNTU_ARCH}") ;;
    *) bad "APT_LABEL must be Ubuntu or Ubuntu <version> LTS loong64: $APT_LABEL" ;;
esac

for spec in \
    "RELEASE_NAME:$RELEASE_NAME" "ISO_NAME:$ISO_NAME" "ISO_VOLID:$ISO_VOLID" \
    "RELEASE_HOSTNAME:$RELEASE_HOSTNAME" "GRUB_MENU_TITLE:$GRUB_MENU_TITLE" \
    "GRUB_MENU_ID:$GRUB_MENU_ID" "INSTALLED_GRUB_MENU_TITLE:$INSTALLED_GRUB_MENU_TITLE" \
    "INSTALLED_GRUB_MENU_ID:$INSTALLED_GRUB_MENU_ID" "LOADER_ENTRY_TITLE:$LOADER_ENTRY_TITLE" \
    "LOADER_ENTRY_FILE:$LOADER_ENTRY_FILE" "KERNEL_NAME:$KERNEL_NAME" \
    "INITRD_NAME:$INITRD_NAME" "ESP_FAT_LABEL:$ESP_FAT_LABEL" \
    "EFI_FAT_LABEL:$EFI_FAT_LABEL" "KERNEL_CMDLINE:$KERNEL_CMDLINE" \
    "INSTALLED_KERNEL_CMDLINE:$INSTALLED_KERNEL_CMDLINE" \
    "APT_ORIGIN:$APT_ORIGIN" "APT_LABEL:$APT_LABEL" "APT_SUITE:$APT_SUITE" \
    "APT_CODENAME:$APT_CODENAME" "APT_ARCH:$APT_ARCH"; do
    no_forbidden "${spec%%:*}" "${spec#*:}"
done

note "UBUNTU_VERSION=$UBUNTU_VERSION"
note "RELEASE_NAME=$RELEASE_NAME"
note "ISO_NAME=$ISO_NAME"
note "ISO_VOLID=$ISO_VOLID"
note "RELEASE_HOSTNAME=$RELEASE_HOSTNAME"
note "GRUB_MENU_TITLE=$GRUB_MENU_TITLE"
note "GRUB_MENU_ID=$GRUB_MENU_ID"
note "INSTALLED_GRUB_MENU_TITLE=$INSTALLED_GRUB_MENU_TITLE"
note "LOADER_ENTRY_TITLE=$LOADER_ENTRY_TITLE"
note "ESP_FAT_LABEL=$ESP_FAT_LABEL"
note "EFI_FAT_LABEL=$EFI_FAT_LABEL"
note "KERNEL_NAME=$KERNEL_NAME"
note "INITRD_NAME=$INITRD_NAME"
note "APT_ORIGIN=$APT_ORIGIN"
note "APT_LABEL=$APT_LABEL"
note "APT_SUITE=$APT_SUITE"
note "APT_CODENAME=$APT_CODENAME"
note "APT_ARCH=$APT_ARCH"
note "RELEASE_ROOTFS=$RELEASE_ROOTFS"
note "RELEASE_ISO=$RELEASE_ISO"
if [ "$fail" -ne 0 ]; then
    echo "RELEASE_PROFILE_FAIL count=$fail"
    exit 1
fi
echo "RELEASE_PROFILE_OK"
