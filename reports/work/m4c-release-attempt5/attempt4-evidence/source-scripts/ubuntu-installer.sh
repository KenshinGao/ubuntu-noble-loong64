#!/bin/bash
# Ubuntu Server automated installer for the full-systemd release rootfs.
# Runs from the live environment.  It is dormant unless the kernel command line
# carries ubuntu.autoinstall=1 or the attached medium carries the verification
# flag label UBUNTU_AUTO.
set -u
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
export PATH="$SELF_DIR/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export LD_LIBRARY_PATH="$SELF_DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export MKE2FS_CONFIG="$SELF_DIR/mke2fs.conf"

log() { printf '%s\n' "$*"; }
fail() {
    printf 'UBUNTU_INSTALLER_FAILED=%s\n' "$*"
    exit 1
}
getarg() {
    _key="$1"
    for _t in $(cat /proc/cmdline 2>/dev/null); do
        case "$_t" in
            "$_key"=*) printf '%s' "${_t#*=}"; return 0 ;;
        esac
    done
    return 0
}

udevadm settle 2>/dev/null || true

AUTO=0
VERIFY=0
[ "$(getarg ubuntu.autoinstall)" = "1" ] && AUTO=1
[ "$(getarg ubuntu.verify)" = "1" ] && VERIFY=1
FLAG_DEV="$(blkid -L UBUNTU_AUTO 2>/dev/null | head -n 1 || true)"
if [ -n "$FLAG_DEV" ]; then
    AUTO=1
    VERIFY=1
fi
[ "$AUTO" = "1" ] || exit 0

log "UBUNTU_INSTALLER_START"
log "UBUNTU_INSTALLER_MODE=auto"
log "UBUNTU_INSTALLER_VERIFY=$VERIFY"
if [ -n "$FLAG_DEV" ]; then
    log "UBUNTU_INSTALLER_TRIGGER=flag"
else
    log "UBUNTU_INSTALLER_TRIGGER=cmdline"
fi

# ---------------------------------------------------------------------------
# Select the target disk: explicit ubuntu.target=..., otherwise the first
# non-removable whole disk >= 1 GiB that is not the verification flag medium.
# ---------------------------------------------------------------------------
TARGET="$(getarg ubuntu.target)"
if [ -z "$TARGET" ]; then
    for d in /sys/block/*; do
        name="${d##*/}"
        case "$name" in
            loop*|ram*|sr*|zram*|dm-*|md*|nbd*|rbd*|fd*) continue ;;
        esac
        dev="/dev/$name"
        [ -b "$dev" ] || continue
        sectors="$(cat "$d/size" 2>/dev/null || echo 0)"
        [ "$sectors" -ge 2097152 ] || continue
        label="$(blkid -p -s LABEL -o value "$dev" 2>/dev/null | head -n 1 || true)"
        [ "$label" = "UBUNTU_AUTO" ] && continue
        if [ -n "$FLAG_DEV" ]; then
            fr="$(readlink -f "$FLAG_DEV" 2>/dev/null || echo "$FLAG_DEV")"
            dr="$(readlink -f "$dev" 2>/dev/null || echo "$dev")"
            [ "$fr" = "$dr" ] && continue
        fi
        TARGET="$dev"
        break
    done
fi
[ -n "$TARGET" ] || fail "no target disk found"
case "$TARGET" in
    /dev/*) ;;
    *) fail "invalid target path: $TARGET" ;;
esac
[ -b "$TARGET" ] || fail "target is not a block device: $TARGET"
log "UBUNTU_INSTALLER_TARGET=$TARGET"

case "$TARGET" in
    *[0-9]) PART_PREFIX="${TARGET}p" ;;
    *) PART_PREFIX="$TARGET" ;;
esac
ESP="${PART_PREFIX}1"
ROOT="${PART_PREFIX}2"

# The installer directory carries the tested target-ESP image and e2fsprogs.
[ -f "$SELF_DIR/target-esp.img" ] || fail "missing target ESP image"
[ -x "$SELF_DIR/bin/sfdisk" ] || fail "missing sfdisk payload"
[ -x "$SELF_DIR/bin/mkfs.ext4" ] || fail "missing mkfs.ext4 payload"

# ---------------------------------------------------------------------------
# Live APT source check (signature-enforcing).  Reinstall one package when
# verification mode is active; the flag medium / verification flag enables it.
# ---------------------------------------------------------------------------
if [ "$VERIFY" = "1" ]; then
    apt-get update > /run/ubuntu-installer-apt-update.log 2>&1
    rc=$?
    log "UBUNTU_INSTALLER_LIVE_APT_UPDATE_RC=$rc"
    if [ "$rc" -ne 0 ]; then
        tail -20 /run/ubuntu-installer-apt-update.log 2>/dev/null | sed 's/^/UBUNTU_INSTALLER_LIVE_APT_UPDATE_ERR=/'
        fail "live apt-get update failed"
    fi
    apt-get install --reinstall -y chrony > /run/ubuntu-installer-apt-reinstall.log 2>&1
    rc=$?
    log "UBUNTU_INSTALLER_LIVE_APT_REINSTALL_RC=$rc"
    if [ "$rc" -ne 0 ]; then
        tail -20 /run/ubuntu-installer-apt-reinstall.log 2>/dev/null | sed 's/^/UBUNTU_INSTALLER_LIVE_APT_REINSTALL_ERR=/'
        fail "live apt reinstall failed"
    fi
fi

# ---------------------------------------------------------------------------
# GPT: ESP 64 MiB at 1 MiB, root consumes the rest of the target disk.
# ---------------------------------------------------------------------------
"$SELF_DIR/bin/sfdisk" --quiet --wipe always --wipe-partitions always "$TARGET" <<'EOF'
label: gpt
unit: sectors
start=2048, size=131072, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="EFI System"
start=133120, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="root"
EOF
rc=$?
[ "$rc" -eq 0 ] || fail "sfdisk rc=$rc"

i=0
while [ ! -b "$ESP" ] || [ ! -b "$ROOT" ]; do
    i=$((i + 1))
    [ "$i" -gt 5 ] && blockdev --rereadpt "$TARGET" 2>/dev/null || true
    udevadm settle 2>/dev/null || true
    if [ "$i" -gt 30 ]; then
        fail "partition devices did not appear: $ESP $ROOT"
    fi
    sleep 1
done
log "UBUNTU_INSTALLER_PARTITIONS_OK esp=$ESP root=$ROOT"

dd if="$SELF_DIR/target-esp.img" of="$ESP" bs=1M conv=fsync status=none || fail "write ESP"
log "UBUNTU_INSTALLER_ESP_WRITTEN"

"$SELF_DIR/bin/mkfs.ext4" -F -q -L ubuntu-root "$ROOT" || fail "mkfs.ext4 root"
log "UBUNTU_INSTALLER_ROOT_FS_WRITTEN"

ROOT_UUID="$(blkid -s UUID -o value "$ROOT" 2>/dev/null | head -n 1 || true)"
ROOT_PARTUUID="$(blkid -s PARTUUID -o value "$ROOT" 2>/dev/null | head -n 1 || true)"
ESP_UUID="$(blkid -s UUID -o value "$ESP" 2>/dev/null | head -n 1 || true)"
[ -n "$ROOT_UUID" ] || fail "could not read root UUID"
[ -n "$ROOT_PARTUUID" ] || fail "could not read root PARTUUID"
log "UBUNTU_INSTALLER_ROOT_UUID=$ROOT_UUID"
log "UBUNTU_INSTALLER_ROOT_PARTUUID=$ROOT_PARTUUID"
log "UBUNTU_INSTALLER_ESP_UUID=${ESP_UUID:-unknown}"

mkdir -p /target
mount -t ext4 "$ROOT" /target || fail "mount target root"

# Copy the complete live rootfs, excluding the live-only virtual directories.
for e in /bin /boot /etc /home /lib /lib64 /media /mnt /opt /root /sbin /srv /usr /var \
         /init /bin.usr-is-merged /lib.usr-is-merged /sbin.usr-is-merged; do
    [ -e "$e" ] || continue
    cp -a "$e" /target/ || fail "copy rootfs $e"
done
mkdir -p /target/dev /target/proc /target/sys /target/run /target/tmp /target/boot/efi
chmod 0755 /target/dev /target/proc /target/sys /target/run
chmod 1777 /target/tmp
log "UBUNTU_INSTALLER_ROOTFS_COPIED"

KERNEL_NAME="$(basename "$(ls /boot/vmlinuz-* 2>/dev/null | head -n 1)")"
[ -n "$KERNEL_NAME" ] || fail "no /boot/vmlinuz-* in live rootfs"
[ -f "/target/boot/$KERNEL_NAME" ] || fail "target kernel missing: /boot/$KERNEL_NAME"

"$SELF_DIR/finalize-installed-root.sh" \
    --target-root /target \
    --root-partuuid "$ROOT_PARTUUID" \
    --kernel-name "$KERNEL_NAME" \
    --root-uuid "$ROOT_UUID" \
    --esp-uuid "${ESP_UUID:-}" || fail "target finalization failed"
log "UBUNTU_INSTALLER_FINALIZE_OK"

if [ "$VERIFY" = "1" ]; then
    mkdir -p /target/usr/lib/ubuntu-verify /target/etc/systemd/system/timers.target.wants
    install -m 0755 "$SELF_DIR/verify-service.sh" /target/usr/lib/ubuntu-verify/verify-service.sh
    install -m 0644 "$SELF_DIR/verify.service" /target/etc/systemd/system/ubuntu-release-verify.service
    install -m 0644 "$SELF_DIR/verify.timer" /target/etc/systemd/system/ubuntu-release-verify.timer
    ln -sfn ../ubuntu-release-verify.timer \
        /target/etc/systemd/system/timers.target.wants/ubuntu-release-verify.timer
    log "UBUNTU_INSTALLER_VERIFY_SERVICE_INSTALLED=yes"
else
    log "UBUNTU_INSTALLER_VERIFY_SERVICE_INSTALLED=no"
fi

sync
umount /target || fail "umount target"
sync
log "UBUNTU_INSTALLER_ROOTFS_UMOUNTED"
log "UBUNTU_INSTALLER_DONE"
sync
sleep 1
systemctl poweroff --force --no-block 2>/dev/null || poweroff -f 2>/dev/null || true
