#!/usr/bin/env bash
# M4 B2 live/installer QEMU test harness.
#
# QEMU-only acceptance harness (no physical install requirement).  Modes:
#   squashfs        direct kernel boot + live initrd + raw squashfs on /dev/vda
#   iso-direct      direct kernel boot + live initrd + ISO as /dev/vda (mounts
#                   iso9660 and loop-mounts /live/rootfs.squashfs)
#   install-direct  direct boot live (squashfs or iso; /dev/vda or vdb layout)
#                   + target disk /dev/vdb, autoinstall via embedded 38 debs,
#                   then direct-boot the installed target partition
#   uefi-bootdisk   EDK2 firmware -> GRUB EFI -> kernel/initrd -> live overlay
#                   using the GPT boot-disk fixture (ESP + raw squashfs part)
#   uefi-install    EDK2 + live boot disk (must be built with M4_AUTOINSTALL=1
#                   M4_TARGET=/dev/vdb M4_SUFFIX=-auto) + target disk -> install,
#                   then EDK2 + installed target disk -> M4_TARGET_BOOT_OK
#   uefi-iso-install EDK2 + ISO via virtio-scsi scsi-cd (must be built with
#                   M4_AUTOINSTALL=1 M4_TARGET=/dev/vda M4_SUFFIX=-isoauto) +
#                   target disk as /dev/vda -> install from the ISO itself,
#                   then EDK2 + installed target disk -> M4_TARGET_BOOT_OK
#   uefi-iso        EDK2 firmware + ISO via virtio-scsi scsi-cd -> live boot
#                   (probing whether EDK2 supports CD-ROM El Torito; QEMU
#                   loongarch virt sets no_cdrom=1 for -cdrom, so this may be
#                   unsupported by firmware/device; result is recorded, not fatal)
#
# All QEMU runs are TCG; logs under reports/work/m4-qemu-<mode>*.log.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="${M4_LIVE_OUT:-$REPO/data/processed/m4-live}"
QEMU="${QEMU:-$REPO/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64}"
FW="${M4_QEMU_FW:-$REPO/data/processed/tools/firmware/qemu-efi/usr/share/qemu-efi-loongarch64/QEMU_EFI.fd}"
VMLINUX="${M4_QEMU_VMLINUX:-$OUT/vmlinux-6.8.0-163}"
VMLINUZ="${M4_QEMU_VMLINUZ:-$OUT/vmlinuz-6.8.0-163-generic}"
INITRD="${M4_QEMU_INITRD:-$OUT/m4-live-initramfs.cpio.gz}"
SQUASHFS="${M4_QEMU_SQUASHFS:-$OUT/rootfs.squashfs}"
ISO="${M4_QEMU_ISO:-$OUT/m4-live${M4_SUFFIX:-}.iso}"
SUFFIX="${M4_SUFFIX:-}"
BOOTDISK="${M4_QEMU_BOOTDISK:-$OUT/m4-live-qemu-boot${SUFFIX}.img}"
TARGET_IMG="${M4_QEMU_TARGET_IMG:-$OUT/m4-qemu-target.img}"
TARGET_GIB="${M4_QEMU_TARGET_GIB:-2}"
MEM="${M4_QEMU_MEM:-2G}"
ACCEL="${M4_QEMU_ACCEL:-tcg}"
TIMEOUT_LIVE="${M4_TIMEOUT_LIVE:-120}"
TIMEOUT_UEFI="${M4_TIMEOUT_UEFI:-300}"
TIMEOUT_INSTALL="${M4_TIMEOUT_INSTALL:-300}"
TIMEOUT_TARGET="${M4_TIMEOUT_TARGET:-180}"
RUNDIR="${M4_QEMU_RUNDIR:-$REPO/reports/work}"
MODE=""

usage() {
    sed -n '2,30p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    echo "usage: $0 --mode <squashfs|iso-direct|install-direct|uefi-bootdisk|uefi-install|uefi-iso|uefi-iso-install> [--iso PATH] [--bootdisk PATH] [--target PATH]"
    exit 2
}

while [ $# -gt 0 ]; do
    case "$1" in
        --mode) MODE="${2:-}"; shift 2 ;;
        --iso) ISO="$2"; shift 2 ;;
        --bootdisk) BOOTDISK="$2"; shift 2 ;;
        --target) TARGET_IMG="$2"; shift 2 ;;
        --qemu) QEMU="$2"; shift 2 ;;
        --fw) FW="$2"; shift 2 ;;
        -h|--help) usage ;;
        *) echo "unknown argument: $1" >&2; usage ;;
    esac
done
[ -n "$MODE" ] || usage

mkdir -p "$RUNDIR" "$OUT"
PREFIX="$RUNDIR/m4-qemu-$MODE"
RESULT="$PREFIX-result.txt"
: > "$RESULT"

log() {
    printf '%s\n' "$*" | tee -a "$RESULT"
}

log "M4_QEMU_MODE=$MODE"
{
    for spec in "vmlinux:$VMLINUX" "vmlinuz:$VMLINUZ" "initrd:$INITRD" \
                "squashfs:$SQUASHFS" "iso:$ISO" "bootdisk:$BOOTDISK" "firmware:$FW"; do
        key="${spec%%:*}"
        f="${spec#*:}"
        [ -f "$f" ] && log "M4_QEMU_ARTIFACT ${key}_sha256=$(sha256sum "$f" | cut -d' ' -f1) path=$f"
    done
} || true

for p in "$QEMU" "$VMLINUX" "$INITRD"; do
    [ -e "$p" ] || { log "ERROR: missing prerequisite: $p"; log "M4_QEMU_${MODE}_FAILED"; exit 1; }
done
[ -x "$QEMU" ] || { log "ERROR: QEMU not executable: $QEMU"; log "M4_QEMU_${MODE}_FAILED"; exit 1; }

# run_vm TAG PRIMARY_MARKER TIMEOUT_SECONDS -- qemu args...
run_vm() {
    local tag="$1" marker="$2" tmo="$3"
    shift 3
    [ "${1:-}" = "--" ] && shift
    local logf="$PREFIX-$tag.log"
    local metaf="$logf.meta"
    local pid start found=0
    : > "$logf"
    {
        echo "# M4 QEMU run tag=$tag timeout=${tmo}s"
        echo "# date: $(date -Is)"
        echo "# qemu: $QEMU"
        printf '# args:'
        printf ' %q' "$@"
        printf '\n'
    } >> "$metaf"
    "$QEMU" "$@" >> "$logf" 2>&1 &
    pid=$!
    start=$SECONDS
    while kill -0 "$pid" 2>/dev/null; do
        if grep -qE "$marker" "$logf" 2>/dev/null; then
            found=1
            sleep 1
            break
        fi
        if [ $((SECONDS - start)) -ge "$tmo" ]; then
            break
        fi
        sleep 1
    done
    # QEMU may exit by itself right after printing the marker (ACPI poweroff
    # under EDK2); inspect the log once more before deciding it was missed.
    if [ "$found" != 1 ] && grep -qE "$marker" "$logf" 2>/dev/null; then
        found=1
    fi
    if kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null || true
        sleep 1
        kill -9 "$pid" 2>/dev/null || true
    fi
    wait "$pid" 2>/dev/null
    LAST_LOG="$logf"
    LAST_FOUND="$found"
    log "run tag=$tag marker=$marker found=$found elapsed=$((SECONDS - start))s log=$logf"
    if [ "$found" != 1 ]; then
        log "--- tail of $logf ---"
        tail -30 "$logf" | tee -a "$RESULT"
    fi
}

check_all() {
    local logf="$1"; shift
    local missing=0 pat
    for pat in "$@"; do
        if grep -qE -- "$pat" "$logf" 2>/dev/null; then
            log "check OK: $pat ($(basename "$logf"))"
        else
            log "check MISSING: $pat ($(basename "$logf"))"
            missing=$((missing + 1))
        fi
    done
    return "$missing"
}

check_none() {
    local logf="$1"; shift
    local bad=0 pat
    for pat in "$@"; do
        if grep -qE -- "$pat" "$logf" 2>/dev/null; then
            log "check UNEXPECTED: $pat ($(basename "$logf"))"
            bad=$((bad + 1))
        fi
    done
    return "$bad"
}

COMMON=(-machine virt -cpu la464 -m "$MEM" -smp 1 -accel "$ACCEL" -nographic -no-reboot -nic none)
FW_ARGS=()
if [ -f "$FW" ]; then
    FW_ARGS=(-bios "$FW")
fi

# Make a fresh sparse target disk (never reuse an installed one for install runs).
fresh_target() {
    rm -f "$TARGET_IMG"
    truncate -s "${TARGET_GIB}G" "$TARGET_IMG" || { log "ERROR: truncate target failed"; return 1; }
    log "target_image: $TARGET_IMG size=$(stat -c %s "$TARGET_IMG")"
}

direct_live_args() {
    # $1 = live source drive spec ("squashfs:<path>" or "iso:<path>"), $2 = append cmdline
    local src_kind="${1%%:*}" src_path="${1#*:}" append="$2"
    DIRECT_ARGS=("${COMMON[@]}" -kernel "$VMLINUX" -initrd "$INITRD" -append "$append")
    if [ "$src_kind" = "squashfs" ]; then
        DIRECT_ARGS+=(-drive "file=$src_path,format=raw,if=virtio,readonly=on")
    else
        DIRECT_ARGS+=(-drive "file=$src_path,format=raw,if=virtio,readonly=on")
    fi
}

boot_target_direct() {
    local partuuid="$1" logtag="$2"
    local append="root=PARTUUID=$partuuid rw console=ttyS0 init=/sbin/m4-target-init m4.target.poweroff=1 panic=-1"
    local args=("${COMMON[@]}" -kernel "$VMLINUX" -append "$append" -drive "file=$TARGET_IMG,format=raw,if=virtio")
    run_vm "$logtag" "M4_TARGET_INIT_DONE" "$TIMEOUT_TARGET" -- "${args[@]}"
    if [ "$LAST_FOUND" = 1 ] && grep -q "M4_TARGET_BOOT_OK" "$LAST_LOG"; then
        return 0
    fi
    # Fallback: device-name root (only if PARTUUID did not resolve).
    if [ "$partuuid" != "DEV" ]; then
        log "WARN: PARTUUID boot did not reach M4_TARGET_INIT_DONE; retrying root=/dev/vda2"
        append="root=/dev/vda2 rw console=ttyS0 init=/sbin/m4-target-init m4.target.poweroff=1 panic=-1"
        args=("${COMMON[@]}" -kernel "$VMLINUX" -append "$append" -drive "file=$TARGET_IMG,format=raw,if=virtio")
        run_vm "$logtag-dev" "M4_TARGET_INIT_DONE" "$TIMEOUT_TARGET" -- "${args[@]}"
        [ "$LAST_FOUND" = 1 ] && grep -q "M4_TARGET_BOOT_OK" "$LAST_LOG"
        return $?
    fi
    return 1
}

finish() {
    local rc="$1" mode="$2"
    if [ "$rc" = 0 ]; then
        log "M4_QEMU_${mode}_OK"
        exit 0
    fi
    log "M4_QEMU_${mode}_FAILED"
    exit 1
}

case "$MODE" in
squashfs|iso-direct)
    if [ ! -f "$SQUASHFS" ] || [ ! -f "$ISO" ]; then
        log "ERROR: missing squashfs/ISO artifacts"; finish 1 "$MODE"
    fi
    if [ "$MODE" = squashfs ]; then
        SRC="squashfs:$SQUASHFS"
    else
        SRC="iso:$ISO"
    fi
    direct_live_args "$SRC" "console=ttyS0 rdinit=/init panic=-1 m4.live.media=auto"
    run_vm live "M4_LIVE_SHELL_READY" "$TIMEOUT_LIVE" -- "${DIRECT_ARGS[@]}"
    rc=1
    if [ "$LAST_FOUND" = 1 ] && \
       check_all "$LAST_LOG" "M4_LIVE_INIT_START" "M4_LIVE_ROOT_READY" "M4_LIVE_INIT_OK" "M4_LIVE_BOOT_OK" "M4_LIVE_SHELL_READY"; then
        rc=0
    fi
    fin=$(grep -c "M4_LIVE_INIT_FAILED" "$LAST_LOG" || true)
    [ "$fin" = 0 ] || { log "found M4_LIVE_INIT_FAILED"; rc=1; }
    if [ "$MODE" = iso-direct ]; then
        grep -q "M4_LIVE_SQUASHFS=/media/live/rootfs.squashfs" "$LAST_LOG" \
            && log "check OK: ISO9660 loop-mounted /live/rootfs.squashfs" \
            || { log "check MISSING: ISO9660 loop mount marker"; rc=1; }
    fi
    finish "$rc" "$MODE"
    ;;

install-direct)
    if [ ! -f "$VMLINUX" ] || [ ! -f "$INITRD" ]; then
        log "ERROR: missing direct boot artifacts"; finish 1 "$MODE"
    fi
    SRC_KIND="${M4_INSTALL_SRC:-squashfs}"
    if [ "$SRC_KIND" = iso ]; then
        SRC="iso:$ISO"
    else
        SRC="squashfs:$SQUASHFS"
    fi
    [ -f "${SRC#*:}" ] || { log "ERROR: missing live source: $SRC"; finish 1 "$MODE"; }
    INSTALL_LOG="$PREFIX-install.log"
    if [ "${M4_REUSE_INSTALL:-0}" = 1 ] && [ -f "$TARGET_IMG" ] && \
       [ -f "$INSTALL_LOG" ] && grep -q "M4_INSTALL_OK" "$INSTALL_LOG"; then
        log "reusing existing install target/log (M4_REUSE_INSTALL=1): $INSTALL_LOG"
        LAST_LOG="$INSTALL_LOG"
        LAST_FOUND=1
    else
        fresh_target || finish 1 "$MODE"
        direct_live_args "$SRC" "console=ttyS0 rdinit=/init panic=-1 m4.live.media=auto m4.autoinstall=1 m4.target=/dev/vdb"
        DIRECT_ARGS+=(-drive "file=$TARGET_IMG,format=raw,if=virtio")
        run_vm install "M4_INSTALL_OK|M4_INSTALL_FAILED|M4_LIVE_AUTOINSTALL_FAILED" "$TIMEOUT_INSTALL" -- "${DIRECT_ARGS[@]}"
    fi
    rc=0
    if [ "$LAST_FOUND" != 1 ] || ! grep -q "M4_INSTALL_OK" "$LAST_LOG"; then
        rc=1
    fi
    check_all "$LAST_LOG" \
        "M4_INSTALL_START" "M4_INSTALL_PARTITIONS_OK" "M4_INSTALL_ESP_WRITTEN" \
        "M4_INSTALL_CHROOT_DPKG_START" "M4_TARGET_DPKG_LAYER_OK layer=1" \
        "M4_TARGET_DPKG_LAYER_OK layer=5" "M4_TARGET_DPKG_OK" \
        "M4_TARGET_DPKG_INSTALLED_COUNT=38" "M4_INSTALL_OK" || rc=1
    check_none "$LAST_LOG" "M4_INSTALL_FAILED" "M4_TARGET_DPKG_NOT_OK" "M4_TARGET_DPKG_LAYER_FAILED" || rc=1
    partuuid=$(sed -n 's/^M4_INSTALL_ROOT_PARTUUID=//p' "$LAST_LOG" | tail -1)
    rootuuid=$(sed -n 's/^M4_INSTALL_ROOT_UUID=//p' "$LAST_LOG" | tail -1)
    log "install_root_uuid=${rootuuid:-EMPTY} install_root_partuuid=${partuuid:-EMPTY}"
    if [ "$rc" = 1 ]; then
        finish 1 "$MODE"
    fi
    if [ -n "$partuuid" ]; then
        boot_target_direct "$partuuid" target || rc=1
    else
        boot_target_direct DEV target || rc=1
    fi
    if [ "$rc" = 0 ]; then
        check_all "$LAST_LOG" "M4_TARGET_INIT_START" "M4_TARGET_BOOT_OK" "M4_TARGET_SH_OK" \
            "M4_TARGET_SHELL_DONE" "M4_TARGET_INIT_DONE" "target=/dev/vdb" \
            "M4_TARGET_KERNEL=6.8.12" || rc=1
    fi
    finish "$rc" "$MODE"
    ;;

uefi-bootdisk|uefi-iso|uefi-install|uefi-iso-install)
    [ -f "$FW" ] || { log "ERROR: missing EDK2 firmware: $FW"; finish 1 "$MODE"; }
    if [ "$MODE" = uefi-iso ]; then
        [ -f "$ISO" ] || { log "ERROR: missing ISO: $ISO"; finish 1 "$MODE"; }
        # QEMU loongarch virt has no_cdrom=1; try a user-created virtio-scsi CD-ROM.
        args=("${COMMON[@]}" "${FW_ARGS[@]}" \
            -drive "if=none,id=cd0,media=cdrom,file=$ISO,format=raw" \
            -device virtio-scsi-pci,id=scsi0 \
            -device scsi-cd,drive=cd0,bus=scsi0.0)
        run_vm live "M4_LIVE_SHELL_READY|M4_LIVE_INIT_FAILED|BdsDxe: failed" "$TIMEOUT_UEFI" -- "${args[@]}"
        rc=1
        if [ "$LAST_FOUND" = 1 ] && \
           check_all "$LAST_LOG" "M4_GRUB_LIVE_MENU_START" "M4_GRUB_LIVE_LINUX_OK" \
               "M4_GRUB_LIVE_INITRD_OK" "M4_LIVE_INIT_OK" "M4_LIVE_BOOT_OK"; then
            rc=0
        fi
        finish "$rc" "$MODE"
    fi
    if [ "$MODE" != uefi-iso-install ] && [ ! -f "$BOOTDISK" ]; then
        log "ERROR: missing QEMU boot disk: $BOOTDISK (build with M4_AUTOINSTALL=1 M4_TARGET=/dev/vdb M4_SUFFIX=-auto for uefi-install)"
        finish 1 "$MODE"
    fi
    if [ "$MODE" = uefi-bootdisk ]; then
        args=("${COMMON[@]}" "${FW_ARGS[@]}" -drive "file=$BOOTDISK,format=raw,if=virtio,readonly=on")
        run_vm live "M4_LIVE_SHELL_READY|M4_LIVE_INIT_FAILED|BdsDxe: failed" "$TIMEOUT_UEFI" -- "${args[@]}"
        rc=1
        if [ "$LAST_FOUND" = 1 ] && \
           check_all "$LAST_LOG" "M4_GRUB_LIVE_MENU_START" "M4_GRUB_LIVE_LINUX_OK" \
               "M4_GRUB_LIVE_INITRD_OK" "M4_LIVE_INIT_OK" "M4_LIVE_BOOT_OK"; then
            rc=0
        fi
        finish "$rc" "$MODE"
    fi
    # uefi-install: first run live boot disk builds autoinstall target /dev/vdb.
    INSTALL_LOG="$PREFIX-install.log"
    if [ "${M4_REUSE_INSTALL:-0}" = 1 ] && [ -f "$TARGET_IMG" ] && \
       [ -f "$INSTALL_LOG" ] && grep -q "M4_INSTALL_OK" "$INSTALL_LOG" && \
       ! grep -q "M4_INSTALL_FAILED" "$INSTALL_LOG"; then
        log "reusing existing UEFI install target/log (M4_REUSE_INSTALL=1): $INSTALL_LOG"
        LAST_LOG="$INSTALL_LOG"
        LAST_FOUND=1
    else
        fresh_target || finish 1 "$MODE"
        if [ "$MODE" = uefi-iso-install ]; then
            [ -f "$ISO" ] || { log "ERROR: missing autoinstall ISO: $ISO"; finish 1 "$MODE"; }
            # CD-ROM (scsi-cd) for firmware El Torito boot; target virtio disk
            # is /dev/vda, so this ISO variant must use M4_TARGET=/dev/vda.
            args=("${COMMON[@]}" "${FW_ARGS[@]}" \
                -drive "if=none,id=cd0,media=cdrom,file=$ISO,format=raw" \
                -device virtio-scsi-pci,id=scsi0 \
                -device scsi-cd,drive=cd0,bus=scsi0.0 \
                -drive "file=$TARGET_IMG,format=raw,if=virtio")
        else
            args=("${COMMON[@]}" "${FW_ARGS[@]}" \
                -drive "file=$BOOTDISK,format=raw,if=virtio,readonly=on" \
                -drive "file=$TARGET_IMG,format=raw,if=virtio")
        fi
        run_vm install "M4_INSTALL_OK|M4_INSTALL_FAILED|M4_LIVE_AUTOINSTALL_FAILED|BdsDxe: failed" "$TIMEOUT_INSTALL" -- "${args[@]}"
    fi
    rc=0
    if [ "$LAST_FOUND" != 1 ] || ! grep -q "M4_INSTALL_OK" "$LAST_LOG"; then
        rc=1
    fi
    check_all "$LAST_LOG" "M4_GRUB_LIVE_MENU_START" "M4_INSTALL_START" "M4_TARGET_DPKG_OK" \
        "M4_TARGET_DPKG_INSTALLED_COUNT=38" "M4_INSTALL_OK" || rc=1
    if [ "$MODE" = uefi-iso-install ]; then
        check_all "$LAST_LOG" "M4_GRUB_LIVE_LINUX_OK" "M4_GRUB_LIVE_INITRD_OK" \
            "M4_LIVE_MODULE_LOADED=/modules/virtio_scsi.ko" \
            "M4_LIVE_SQUASHFS=/media/live/rootfs.squashfs" "M4_LIVE_BOOT_OK" || rc=1
    fi
    check_none "$LAST_LOG" "M4_INSTALL_FAILED" "M4_TARGET_DPKG_NOT_OK" "M4_TARGET_DPKG_LAYER_FAILED" || rc=1
    partuuid=$(sed -n 's/^M4_INSTALL_ROOT_PARTUUID=//p' "$LAST_LOG" | tail -1)
    rootuuid=$(sed -n 's/^M4_INSTALL_ROOT_UUID=//p' "$LAST_LOG" | tail -1)
    log "install_root_uuid=${rootuuid:-EMPTY} install_root_partuuid=${partuuid:-EMPTY}"
    if [ "$rc" = 1 ]; then
        finish 1 "$MODE"
    fi
    # Second run: EDK2 + installed target disk only (no ISO/boot disk), GRUB reads
    # /boot/grub/grub.cfg from the installed ext4 root.
    args=("${COMMON[@]}" "${FW_ARGS[@]}" -drive "file=$TARGET_IMG,format=raw,if=virtio")
    run_vm target "M4_TARGET_INIT_DONE|BdsDxe: failed" "$TIMEOUT_TARGET" -- "${args[@]}"
    rc=0
    if [ "$LAST_FOUND" != 1 ] || ! grep -q "M4_TARGET_BOOT_OK" "$LAST_LOG"; then
        rc=1
    fi
    check_all "$LAST_LOG" "M4_TARGET_GRUB_LINUX_START" "M4_TARGET_GRUB_LINUX_OK" \
        "M4_TARGET_INIT_START" "M4_TARGET_BOOT_OK" "M4_TARGET_SH_OK" "M4_TARGET_INIT_DONE" \
        "$([ "$MODE" = uefi-iso-install ] && echo 'target=/dev/vda' || echo 'target=/dev/vdb')" || rc=1
    finish "$rc" "$MODE"
    ;;

*)
    log "ERROR: unknown mode: $MODE"
    exit 2
    ;;
esac
