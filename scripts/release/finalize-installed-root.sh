#!/usr/bin/env bash
# Formalize branding and boot entry of a full-systemd installed target rootfs.
# This is a release-profile overlay for the final installer (not a replacement
# for installing packages).  It refuses a non-systemd prototype target.
#
# Usage:
#   finalize-installed-root.sh --target-root DIR --root-partuuid UUID
#       [--kernel-name NAME] [--root-uuid UUID] [--esp-uuid UUID] [--dry-run]
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$REPO/scripts/release/release-profile.env"
. "$REPO/scripts/release/forbidden-patterns.sh"

T=""
ROOT_PARTUUID=""
DRY=0
ROOT_UUID=""
ESP_UUID=""
while [ $# -gt 0 ]; do
    case "$1" in
        --target-root) T="$2"; shift 2 ;;
        --root-partuuid) ROOT_PARTUUID="$2"; shift 2 ;;
        --kernel-name) KERNEL_NAME="$2"; shift 2 ;;
        --root-uuid) ROOT_UUID="$2"; shift 2 ;;
        --esp-uuid) ESP_UUID="$2"; shift 2 ;;
        --dry-run) DRY=1; shift ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done

[ -n "$T" ] || { echo "ERROR: --target-root is required" >&2; exit 2; }
[ -n "$ROOT_PARTUUID" ] || { echo "ERROR: --root-partuuid is required" >&2; exit 2; }
[ -d "$T" ] || { echo "ERROR: target root not found: $T" >&2; exit 1; }
[[ "$ROOT_PARTUUID" =~ ^[0-9a-fA-F-]{36}$ ]] || { echo "ERROR: invalid --root-partuuid: $ROOT_PARTUUID" >&2; exit 1; }
if [ ! -e "$T/usr/lib/systemd/systemd" ] && [ ! -e "$T/lib/systemd/systemd" ]; then
    echo "ERROR: target root is not a full systemd rootfs (missing /usr/lib/systemd/systemd)." >&2
    echo "The B2 38-package prototype target uses /sbin/m4-target-init and is not a release target." >&2
    exit 1
fi
export ROOT_PARTUUID KERNEL_NAME

remove_path() {
    local p="$1"
    if [ -e "$p" ] || [ -L "$p" ]; then
        if [ "$DRY" = 1 ]; then
            echo "would_remove ${p#$T}"
        else
            rm -rf -- "$p"
            echo "removed ${p#$T}"
        fi
    fi
}

echo "## installed target branding/finalization"
echo "target_root=$T"
echo "root_partuuid=$ROOT_PARTUUID"
echo "kernel_name=$KERNEL_NAME"

for rel in \
    m4 m2-t60-debs m2-apt-verify.sh \
    etc/m4-live-release etc/m4-installed-by etc/m2-systemd-uefi-t60-expected.tsv \
    etc/m2-systemd-dpkg-install-manifest.csv etc/m2-apt-expected.tsv \
    etc/m2-apt-install-manifest.csv etc/w3-bootstrap-inputs.txt \
    etc/systemd/system/m2-systemd-uefi-t60-smoke.service \
    etc/systemd/system/multi-user.target.wants/m2-systemd-uefi-t60-smoke.service \
    usr/lib/tmpfiles.d/m2-systemd-dpkg.conf \
    usr/local/sbin/m2-systemd-uefi-t60-smoke.sh \
    sbin/m4-target-init sbin/m4-powerctl sbin/m4-installer sbin/m4-live-init \
    usr/sbin/m4-target-init usr/sbin/m4-powerctl usr/sbin/m4-installer usr/sbin/m4-live-init; do
    remove_path "$T/$rel"
done
if [ "$DRY" = 1 ]; then
    for d in etc usr/local/sbin usr/sbin usr/bin usr/lib/tmpfiles.d; do
        if [ -d "$T/$d" ]; then
            find "$T/$d" -maxdepth 2 \( -name 'm2-*' -o -name 'm4-*' -o -name 'w3-*' \) -print 2>/dev/null \
                | sed "s#^$T#would_remove #" || true
        fi
    done
else
    find "$T/etc" -maxdepth 1 \( -name 'm2-*' -o -name 'm4-*' -o -name 'w3-*' \) -print -delete 2>/dev/null || true
    find "$T" -maxdepth 1 -name 'm2-*' -print -delete 2>/dev/null || true
    find "$T/etc/systemd/system" -maxdepth 2 \( -name 'm2-*' -o -name 'm4-*' \) -print -delete 2>/dev/null || true
    find "$T/usr/local/sbin" "$T/usr/lib/tmpfiles.d" -maxdepth 1 \( -name 'm2-*' -o -name 'm4-*' \) -print -delete 2>/dev/null || true
fi

render() {
    local template="$1" out="$2"
    python3 "$REPO/scripts/release/render-template.py" \
        "$REPO/scripts/release/templates/$template" > "$out.tmp"
    mv "$out.tmp" "$out"
}

if [ "$DRY" = 1 ]; then
    echo "would_set_hostname=$RELEASE_HOSTNAME"
    echo "would_render /etc/hosts /etc/os-release /etc/issue /etc/issue.net"
    echo "would_set_empty /etc/machine-id"
    GRUB_TMP="$(mktemp)"
    trap 'rm -f "$GRUB_TMP"' EXIT
    python3 "$REPO/scripts/release/render-template.py" \
        "$REPO/scripts/release/templates/grub-installed.cfg.in" > "$GRUB_TMP"
    "$REPO/scripts/release/check-release-branding.sh" --file "$GRUB_TMP"
    echo "--- target GRUB preview ---"
    cat "$GRUB_TMP"
    if [ -n "$ROOT_UUID" ]; then
        echo "would_write_fstab root_uuid=$ROOT_UUID esp_uuid=${ESP_UUID:-none}"
    fi
    echo "INSTALLED_ROOT_DRY_RUN_OK"
    exit 0
fi

printf '%s\n' "$RELEASE_HOSTNAME" > "$T/etc/hostname"
render hosts.in "$T/etc/hosts"
render issue.in "$T/etc/issue"
render issue.net.in "$T/etc/issue.net"
render os-release.in "$T/usr/lib/os-release"
if [ -L "$T/etc/os-release" ]; then
    :
else
    render os-release.in "$T/etc/os-release"
fi
rm -f "$T/etc/machine-id"
: > "$T/etc/machine-id"
chmod 0444 "$T/etc/machine-id"
if [ -f "$T/var/lib/dbus/machine-id" ] && [ ! -L "$T/var/lib/dbus/machine-id" ]; then
    : > "$T/var/lib/dbus/machine-id"
    chmod 0444 "$T/var/lib/dbus/machine-id"
fi
rm -f "$T/var/lib/systemd/random-seed"

mkdir -p "$T/boot/grub"
render grub-installed.cfg.in "$T/boot/grub/grub.cfg"
if [ -n "$ROOT_UUID" ]; then
    {
        echo "# /etc/fstab: static file system information."
        echo "UUID=$ROOT_UUID / ext4 defaults 0 1"
        if [ -n "$ESP_UUID" ]; then
            echo "UUID=$ESP_UUID /boot/efi vfat umask=0077 0 2"
        fi
    } > "$T/etc/fstab"
else
    if [ -f "$T/etc/fstab" ] && grep -qE "$RELEASE_FORBIDDEN_RE" "$T/etc/fstab" 2>/dev/null; then
        echo "ERROR: target /etc/fstab still contains internal token; pass --root-uuid/--esp-uuid so it can be rewritten" >&2
        exit 1
    fi
fi

echo "## post-finalize branding verification"
"$REPO/scripts/release/check-release-branding.sh" \
    --rootfs "$T" --file "$T/boot/grub/grub.cfg"
echo "INSTALLED_ROOT_FINALIZED=yes"
echo "installed_grub_cfg=$T/boot/grub/grub.cfg"
