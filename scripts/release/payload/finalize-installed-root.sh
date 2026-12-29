#!/bin/bash
# Finalize Ubuntu branding and the default GRUB entry of an installed
# full-systemd target root.  Runs from the live environment against a mounted
# target root; the target kernel must already be in /boot.
set -euo pipefail
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SELF_DIR/branding.env"

T=""
ROOT_PARTUUID=""
ROOT_UUID=""
ESP_UUID=""
while [ $# -gt 0 ]; do
    case "$1" in
        --target-root) T="$2"; shift 2 ;;
        --root-partuuid) ROOT_PARTUUID="$2"; shift 2 ;;
        --kernel-name) KERNEL_NAME="$2"; shift 2 ;;
        --root-uuid) ROOT_UUID="$2"; shift 2 ;;
        --esp-uuid) ESP_UUID="$2"; shift 2 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done
[ -n "$T" ] || { echo "ERROR: --target-root is required" >&2; exit 2; }
[ -n "$ROOT_PARTUUID" ] || { echo "ERROR: --root-partuuid is required" >&2; exit 2; }
[ -d "$T" ] || { echo "ERROR: target root not found: $T" >&2; exit 1; }
[[ "$ROOT_PARTUUID" =~ ^[0-9a-fA-F-]{36}$ ]] || { echo "ERROR: invalid root PARTUUID" >&2; exit 1; }
if [ ! -e "$T/usr/lib/systemd/systemd" ] && [ ! -e "$T/lib/systemd/systemd" ]; then
    echo "ERROR: target root is not a full systemd rootfs" >&2
    exit 1
fi
[ -f "$T/boot/$KERNEL_NAME" ] || { echo "ERROR: target kernel missing: /boot/$KERNEL_NAME" >&2; exit 1; }

# The installer itself is a live-medium component, not part of the target.
rm -rf -- "$T/usr/lib/ubuntu-installer"
rm -f -- "$T/usr/lib/systemd/system/ubuntu-installer.service"
rm -f -- "$T/etc/systemd/system/multi-user.target.wants/ubuntu-installer.service"

render() {
    local template="$1" out="$2"
    sed \
        -e "s|@UBUNTU_VERSION@|$UBUNTU_VERSION|g" \
        -e "s|@UBUNTU_LTS@|$UBUNTU_LTS|g" \
        -e "s|@UBUNTU_SERIES@|$UBUNTU_SERIES|g" \
        -e "s|@UBUNTU_CODENAME_TITLE@|$UBUNTU_CODENAME_TITLE|g" \
        -e "s|@UBUNTU_ANIMAL@|$UBUNTU_ANIMAL|g" \
        -e "s|@RELEASE_HOSTNAME@|$RELEASE_HOSTNAME|g" \
        -e "s|@GRUB_TIMEOUT@|$GRUB_TIMEOUT|g" \
        -e "s|@INSTALLED_GRUB_MENU_TITLE@|$INSTALLED_GRUB_MENU_TITLE|g" \
        -e "s|@INSTALLED_GRUB_MENU_ID@|$INSTALLED_GRUB_MENU_ID|g" \
        -e "s|@INSTALLED_KERNEL_CMDLINE@|$INSTALLED_KERNEL_CMDLINE|g" \
        -e "s|@KERNEL_NAME@|$KERNEL_NAME|g" \
        -e "s|@ROOT_PARTUUID@|$ROOT_PARTUUID|g" \
        "$SELF_DIR/templates/$template" > "$out.tmp"
    mv -- "$out.tmp" "$out"
}

printf '%s\n' "$RELEASE_HOSTNAME" > "$T/etc/hostname"
render hosts.in "$T/etc/hosts"
render issue.in "$T/etc/issue"
render issue.net.in "$T/etc/issue.net"
render os-release.in "$T/usr/lib/os-release"
if [ ! -L "$T/etc/os-release" ]; then
    render os-release.in "$T/etc/os-release"
fi

rm -f -- "$T/etc/machine-id"
: > "$T/etc/machine-id"
chmod 0444 "$T/etc/machine-id"
if [ -f "$T/var/lib/dbus/machine-id" ] && [ ! -L "$T/var/lib/dbus/machine-id" ]; then
    : > "$T/var/lib/dbus/machine-id"
    chmod 0444 "$T/var/lib/dbus/machine-id"
fi
rm -f -- "$T/var/lib/systemd/random-seed"

mkdir -p "$T/boot/grub" "$T/boot/efi"
render grub-installed.cfg.in "$T/boot/grub/grub.cfg"

if [ -n "$ROOT_UUID" ]; then
    {
        echo "# /etc/fstab: static file system information."
        echo "UUID=$ROOT_UUID / ext4 defaults 0 1"
    } > "$T/etc/fstab"
fi

# The ESP is used by the firmware/GRUB.  The target rootfs has no module tree
# and vfat is modular, so Linux does not mount the ESP by default.
echo "Target root branding and boot entry finalized."
