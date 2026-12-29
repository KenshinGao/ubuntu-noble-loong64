#!/bin/sh
# M4 B2 minimal installer, run inside the live rootfs as root.
#
#   m4-installer.sh TARGET_DEV [ESP_PART] [ROOT_PART]
#
# It creates a GPT disk with a 64 MiB ESP and an ext4 root partition, writes the
# prebuilt EFI System Partition image (GRUB LoongArch64 standalone), installs
# the embedded W2/W3 .deb set into the ext4 root via chroot dpkg (layered,
# --force-confdef --force-confold, no --force-depends), copies the kernel and
# the minimal m4-target-init, writes target /boot/grub/grub.cfg, and unmounts.
#
# QEMU-first milestone: the embedded .deb set is unsigned (not yet the M3
# signed local repository) and the target GRUB comes from a prebuilt ESP image,
# not from target-native grub-install (target grub-efi-loong64 is not built yet).
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
LC_ALL=C
export LC_ALL
DEBIAN_FRONTEND=noninteractive
export DEBIAN_FRONTEND

TARGET="${1:-}"
ESP_ARG="${2:-}"
ROOT_ARG="${3:-}"
M4DIR="${M4DIR:-/m4}"
DEBS_DIR="${M4_DEBS_DIR:-$M4DIR/debs}"
ESP_IMAGE="${M4_ESP_IMAGE:-$M4DIR/target-esp.img}"
TARGET_DPKG_SCRIPT="${M4_TARGET_DPKG_SCRIPT:-$M4DIR/target-dpkg.sh}"
T="${M4_TARGET_MOUNT:-/target}"
ESP_SECTORS="${M4_ESP_SECTORS:-131072}"   # 64 MiB
ESP_START=2048

log() {
    printf '%s\n' "$*"
}

fail() {
    log "M4_INSTALL_FAILED $*"
    exit 1
}

MOUNTED_T=0
BIND_DEV=0
BIND_SYS=0
BIND_PROC=0

cleanup() {
    if [ "$BIND_DEV" = 1 ]; then umount "$T/dev" 2>/dev/null || true; fi
    if [ "$BIND_SYS" = 1 ]; then umount "$T/sys" 2>/dev/null || true; fi
    if [ "$BIND_PROC" = 1 ]; then umount "$T/proc" 2>/dev/null || true; fi
    if [ "$MOUNTED_T" = 1 ]; then umount "$T" 2>/dev/null || true; fi
}
trap cleanup EXIT

[ -n "$TARGET" ] || fail "no target device (set m4.target=/dev/... on the kernel cmdline)"
case "$TARGET" in
    /dev/*) ;;
    *) fail "target must be an absolute /dev path: $TARGET" ;;
esac
[ -b "$TARGET" ] || fail "target is not a block device: $TARGET"
[ -f "$ESP_IMAGE" ] || fail "missing prebuilt ESP image: $ESP_IMAGE"
[ -f "$TARGET_DPKG_SCRIPT" ] || fail "missing target dpkg script: $TARGET_DPKG_SCRIPT"
[ -d "$DEBS_DIR" ] || fail "missing embedded deb dir: $DEBS_DIR"

# Never install onto the live boot media itself (or one of its partitions).
if [ -n "${M4_LIVE_MEDIA:-}" ] && [ -b "${M4_LIVE_MEDIA}" ]; then
    live_real=$(readlink -f "${M4_LIVE_MEDIA}")
    target_real=$(readlink -f "$TARGET")
    [ "$live_real" = "$target_real" ] && fail "target equals live media device ($TARGET)"
fi
if [ -r "/sys/class/block/$(basename "$TARGET")/partition" ]; then
    fail "target must be a whole disk, not a partition: $TARGET"
fi

sectors=$(blockdev --getsz "$TARGET" 2>/dev/null || echo 0)
[ "$sectors" -ge 2097152 ] || fail "target too small (<1 GiB): $sectors sectors"

case "$TARGET" in
    *[0-9]) DEF_ESP="${TARGET}p1"; DEF_ROOT="${TARGET}p2" ;;
    *)      DEF_ESP="${TARGET}1";  DEF_ROOT="${TARGET}2" ;;
esac
ESP="${ESP_ARG:-$DEF_ESP}"
ROOT="${ROOT_ARG:-$DEF_ROOT}"

log "M4_INSTALL_START target=$TARGET esp=$ESP root=$ROOT sectors=$sectors"
log "M4_INSTALL_LIVE_MEDIA=${M4_LIVE_MEDIA:-unknown}"
log "M4_INSTALL_ESP_IMAGE=$ESP_IMAGE size=$(stat -c %s "$ESP_IMAGE" 2>/dev/null || echo 0)"

# --- GPT partition table: p1 ESP 64 MiB at 1 MiB, p2 root to end of disk -----
sfdisk --quiet --wipe always --wipe-partitions always "$TARGET" <<EOF
label: gpt
unit: sectors
start=$ESP_START, size=$ESP_SECTORS, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="EFI System"
start=$((ESP_START + ESP_SECTORS)), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="root"
EOF
rc=$?
log "M4_INSTALL_SFDISK_RC=$rc"
[ "$rc" -eq 0 ] || fail "sfdisk rc=$rc"

i=0
while [ ! -b "$ESP" ] || [ ! -b "$ROOT" ]; do
    i=$((i + 1))
    if [ "$i" -gt 5 ]; then
        blockdev --rereadpt "$TARGET" 2>/dev/null || true
    fi
    [ "$i" -gt 20 ] && fail "partition devices did not appear: $ESP $ROOT"
    sleep 1
done
log "M4_INSTALL_PARTITIONS_OK esp=$ESP root=$ROOT"

# --- ESP: write the prebuilt FAT image (same bytes every build) ---------------
dd if="$ESP_IMAGE" of="$ESP" bs=1M conv=fsync status=none || fail "dd ESP image to $ESP"
log "M4_INSTALL_ESP_WRITTEN"

# --- root filesystem ---------------------------------------------------------
mkfs.ext4 -F -q -L ubuntu-root "$ROOT" || fail "mkfs.ext4 $ROOT"
ROOT_UUID=$(blkid -s UUID -o value "$ROOT" 2>/dev/null || true)
ROOT_PARTUUID=$(blkid -s PARTUUID -o value "$ROOT" 2>/dev/null || true)
ESP_UUID=$(blkid -s UUID -o value "$ESP" 2>/dev/null || true)
[ -n "$ROOT_UUID" ] || fail "could not read root UUID"
log "M4_INSTALL_ROOT_UUID=$ROOT_UUID"
log "M4_INSTALL_ROOT_PARTUUID=$ROOT_PARTUUID"
log "M4_INSTALL_ESP_UUID=$ESP_UUID"
if [ -n "$ROOT_PARTUUID" ]; then
    ROOT_BOOTARG="root=PARTUUID=$ROOT_PARTUUID"
else
    ROOT_BOOTARG="root=/dev/vda2"
fi

mkdir -p "$T" || fail "mkdir $T"
mount -t ext4 -o rw "$ROOT" "$T" || fail "mount $ROOT on $T"
MOUNTED_T=1
mkdir -p "$T"/proc "$T"/sys "$T"/dev "$T"/tmp "$T"/run "$T"/mnt "$T"/root "$T"/home \
    "$T"/boot/grub "$T"/etc/ld.so.conf.d "$T"/etc/default \
    "$T"/var/log "$T"/var/tmp "$T"/var/cache "$T"/var/lib/dpkg/info \
    "$T"/var/lib/dpkg/updates "$T"/var/lib/dpkg/triggers \
    "$T"/var/lib/dpkg/alternatives "$T"/var/lib/dpkg/parts \
    "$T"/usr/lib/loongarch64-linux-gnu "$T"/usr/sbin "$T"/usr/bin
chmod 1777 "$T/tmp" "$T/var/tmp"
: > "$T/var/lib/dpkg/status"
: > "$T/var/lib/dpkg/available"

# --- stage embedded packages, layer list and target scripts -------------------
mkdir -p "$T/m4/debs"
cp -a "$DEBS_DIR"/. "$T/m4/debs/" || fail "copy embedded debs"
cp "$TARGET_DPKG_SCRIPT" "$T/m4/target-dpkg.sh" || fail "copy target-dpkg.sh"
cp /sbin/m4-target-init "$T/m4/m4-target-init" || fail "copy m4-target-init"
cp /sbin/m4-powerctl "$T/m4/m4-powerctl" 2>/dev/null || true

# Pre-extract every package with dpkg-deb -x so the target has /bin/sh, libc,
# dpkg and coreutils before the chrooted dpkg creates the real dpkg database.
# (Same bootstrap idea as assemble-w3-rootfs.sh and the M1-vm dpkg test.)
for deb in "$DEBS_DIR"/*.deb; do
    [ -f "$deb" ] || continue
    dpkg-deb -x "$deb" "$T" || fail "dpkg-deb -x $deb"
done
log "M4_INSTALL_PREEXTRACT_OK"

# Bootstrap runtime libs from the live rootfs (documented W2/W3 bootstrap
# inputs; the target dpkg database only records the 38 embedded packages).
if [ -d /usr/lib/loongarch64-linux-gnu ]; then
    cp -a /usr/lib/loongarch64-linux-gnu/. "$T/usr/lib/loongarch64-linux-gnu/" \
        || fail "copy runtime libs"
fi

# Seed target /etc before chroot dpkg (mirrors assemble-w3-rootfs.sh).
[ -r "$T/usr/share/base-passwd/passwd.master" ] && \
    cp "$T/usr/share/base-passwd/passwd.master" "$T/etc/passwd"
[ -r "$T/usr/share/base-passwd/group.master" ] && \
    cp "$T/usr/share/base-passwd/group.master" "$T/etc/group"
printf 'root:*:20000:0:99999:7:::\n' > "$T/etc/shadow"
chmod 640 "$T/etc/shadow"
printf 'noble-loong64\n' > "$T/etc/hostname"
cat > "$T/etc/hosts" <<'EOF'
127.0.0.1 localhost
127.0.1.1 noble-loong64
::1 localhost ip6-localhost ip6-loopback
EOF
cat > "$T/etc/nsswitch.conf" <<'EOF'
passwd: files
group: files
shadow: files
hosts: files dns
networks: files
protocols: db files
services: db files
ethers: db files
rpc: db files
netgroup: nis
EOF
cat > "$T/etc/shells" <<'EOF'
/bin/sh
/usr/bin/sh
/bin/bash
/usr/bin/bash
/usr/bin/dash
EOF
cat > "$T/etc/resolv.conf" <<'EOF'
nameserver 203.0.113.3
nameserver 1.1.1.1
EOF
printf '/usr/local/lib\n' > "$T/etc/ld.so.conf"
printf '/usr/lib/loongarch64-linux-gnu\n' > "$T/etc/ld.so.conf.d/loong64.conf"
ln -sfn /proc/self/mounts "$T/etc/mtab"
{
    printf '# /etc/fstab (M4 B2 QEMU milestone)\n'
    printf 'UUID=%s / ext4 defaults 0 1\n' "$ROOT_UUID"
    if [ -n "$ESP_UUID" ]; then
        printf 'UUID=%s /boot/efi vfat umask=0077 0 2\n' "$ESP_UUID"
    fi
} > "$T/etc/fstab"
{
    printf 'M4 B2 minimal installer (embedded W2/W3 loong64 debs)\n'
    printf 'target=%s\n' "$TARGET"
    printf 'root_uuid=%s\n' "$ROOT_UUID"
    printf 'root_partuuid=%s\n' "$ROOT_PARTUUID"
    printf 'esp_uuid=%s\n' "$ESP_UUID"
    printf 'installed_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo unknown)"
    printf 'note=QEMU-only milestone; not signed-repo, not target grub-install, not systemd\n'
} > "$T/etc/m4-installed-by"

# Kernel and modules from the live rootfs (modules optional).
KERNEL=""
for f in /boot/vmlinuz-*; do
    [ -f "$f" ] && KERNEL="$f"
done
[ -n "$KERNEL" ] || fail "no /boot/vmlinuz-* in live rootfs"
KNAME=$(basename "$KERNEL")
cp "$KERNEL" "$T/boot/$KNAME" || fail "copy kernel to target"
if [ -d /lib/modules ]; then
    mkdir -p "$T/lib/modules"
    cp -a /lib/modules/. "$T/lib/modules/" || fail "copy modules to target"
    log "M4_INSTALL_MODULES=yes"
else
    log "M4_INSTALL_MODULES=no"
fi

# --- install packages into the target via chrooted dpkg ----------------------
mount -t proc proc "$T/proc" || fail "mount target /proc"
BIND_PROC=1
mount -t sysfs sysfs "$T/sys" || fail "mount target /sys"
BIND_SYS=1
mount --bind /dev "$T/dev" || fail "bind target /dev"
BIND_DEV=1

log "M4_INSTALL_CHROOT_DPKG_START"
chroot "$T" /bin/sh /m4/target-dpkg.sh
dpkg_rc=$?
log "M4_INSTALL_CHROOT_DPKG_RC=$dpkg_rc"

umount "$T/dev" 2>/dev/null || true
BIND_DEV=0
umount "$T/sys" 2>/dev/null || true
BIND_SYS=0
umount "$T/proc" 2>/dev/null || true
BIND_PROC=0
[ "$dpkg_rc" -eq 0 ] || fail "target dpkg failed rc=$dpkg_rc"

# --- target init + kernel + GRUB config --------------------------------------
install -m 0755 "$T/m4/m4-target-init" "$T/sbin/m4-target-init" || fail "install m4-target-init"
if [ -f "$T/m4/m4-powerctl" ]; then
    install -m 0755 "$T/m4/m4-powerctl" "$T/sbin/m4-powerctl" || fail "install m4-powerctl"
fi
rm -rf "$T/m4"
cat > "$T/boot/grub/grub.cfg" <<EOF
set timeout=0
set default=0
set pager=0
menuentry 'Ubuntu Noble loong64 (installed via M4 B2)' {
  search --no-floppy --file --set=root /boot/$KNAME
  echo 'M4_TARGET_GRUB_LINUX_START'
  linux /boot/$KNAME $ROOT_BOOTARG rw console=ttyS0 init=/sbin/m4-target-init m4.target.poweroff=1
  echo 'M4_TARGET_GRUB_LINUX_OK'
  boot
}
EOF
log "M4_INSTALL_TARGET_GRUB_CFG=/boot/grub/grub.cfg"
log "M4_INSTALL_TARGET_KERNEL=/boot/$KNAME"
log "M4_INSTALL_TARGET_BOOTARG=$ROOT_BOOTARG"

sync
umount "$T" || fail "umount target"
MOUNTED_T=0
sync
log "M4_INSTALL_DONE"
log "M4_INSTALL_ROOT_UUID=$ROOT_UUID"
log "M4_INSTALL_ROOT_PARTUUID=$ROOT_PARTUUID"
log "M4_INSTALL_OK"
exit 0
