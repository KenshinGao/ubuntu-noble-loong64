#!/usr/bin/env bash
# T61: boot the T60 full/UEFI systemd rootfs via real UEFI under local QEMU 9.1
# TCG, using the EDK2 source-build firmware fixture and either:
#   grub-esp          FAT32 ESP: GRUB 2.12 loong64-efi -> vmlinuz + T60 initrd
#   grub-iso          ISO9660/El Torito EFI -> GRUB -> vmlinuz + T60 initrd
#   systemd-boot-esp  FAT32 ESP: T59 systemd-boot 255.4 -> vmlinuz + T60 initrd
# Then validates the T60 in-guest smoke markers (systemd PID1, is-system-running,
# failed units, 140/140 dpkg, stock chrony active/no drop-in/MDWX, UEFI files).
# Offline smoke only: no SSH/BMC/kexec, no host packages, no physical firmware.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="${T61_OUT:-$REPO/data/processed/m2-systemd-uefi-t61}"
QEMU="${QEMU:-$REPO/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64}"
FIRMWARE="${T61_FIRMWARE:-$REPO/data/processed/m4-grub/firmware-built/QEMU_EFI.fd}"
KERNEL="${T61_KERNEL:-$OUT/boot/vmlinuz-6.8.0-163-generic}"
INITRD="${T61_INITRD:-$OUT/boot/initrd.img}"
MEM="${MEM:-2G}"
SMP="${SMP:-1}"
TIMEOUT="${TIMEOUT:-900}"
MODE="grub-esp"
IMAGE=""

usage() {
    echo "usage: $0 --mode <grub-esp|grub-iso|systemd-boot-esp> [--image PATH] [--timeout SEC]"
    exit 2
}
while [ $# -gt 0 ]; do
    case "$1" in
        --mode) MODE="${2:-}"; shift 2 ;;
        --image) IMAGE="$2"; shift 2 ;;
        --firmware) FIRMWARE="$2"; shift 2 ;;
        --timeout) TIMEOUT="$2"; shift 2 ;;
        -h|--help) usage ;;
        *) echo "unknown argument: $1" >&2; usage ;;
    esac
done
case "$MODE" in
    grub-esp) IMAGE="${IMAGE:-$OUT/grub-esp.img}" ;;
    grub-iso) IMAGE="${IMAGE:-$OUT/grub-iso.iso}" ;;
    systemd-boot-esp) IMAGE="${IMAGE:-$OUT/systemd-boot-esp.img}" ;;
    *) echo "unknown mode: $MODE" >&2; usage ;;
esac

mkdir -p "$REPO/reports/work"
LOG="${T61_QEMU_LOG:-$REPO/reports/work/m2-systemd-uefi-t61-$MODE.log}"
RESULT="${T61_QEMU_RESULT:-$REPO/reports/work/m2-systemd-uefi-t61-$MODE-result.txt}"
: > "$LOG"
: > "$RESULT"

log() { printf '%s\n' "$*" | tee -a "$RESULT"; }

for p in "$QEMU" "$FIRMWARE" "$IMAGE" "$KERNEL" "$INITRD"; do
    [ -e "$p" ] || { log "ERROR: missing prerequisite: $p"; log "M2_SYSTEMD_UEFI_T61_${MODE//-/_}_FAIL"; exit 1; }
done
[ -x "$QEMU" ] || { log "ERROR: QEMU not executable: $QEMU"; exit 1; }

log "M2_SYSTEMD_UEFI_T61_MODE=$MODE"
log "date: $(date -Is)"
log "qemu: $QEMU"
"$QEMU" --version 2>&1 | head -1 | tee -a "$LOG" | tee -a "$RESULT" >/dev/null
for spec in "firmware:$FIRMWARE" "image:$IMAGE" "kernel:$KERNEL" "initrd:$INITRD"; do
    key="${spec%%:*}" f="${spec#*:}"
    log "artifact_${key}_sha256=$(sha256sum "$f" | cut -d' ' -f1) path=$f"
done

COMMON=(-machine virt -cpu la464 -m "$MEM" -smp "$SMP" -accel tcg -nographic -no-reboot -nic none -bios "$FIRMWARE")
if [ "$MODE" = grub-iso ]; then
    RUN_ARGS=("${COMMON[@]}" \
        -drive "if=none,id=cd0,media=cdrom,file=$IMAGE,format=raw" \
        -device virtio-scsi-pci,id=scsi0 \
        -device scsi-cd,drive=cd0,bus=scsi0.0)
else
    RUN_ARGS=("${COMMON[@]}" \
        -drive "if=none,id=hd0,file=$IMAGE,format=raw" \
        -device virtio-blk-pci,drive=hd0)
fi
{
    echo "# T61 UEFI systemd boot: mode=$MODE image=$IMAGE"
    echo "# date: $(date -Is)"
    echo "# qemu: $QEMU"
    printf '# args:'
    printf ' %q' "${RUN_ARGS[@]}"
    printf '\n\n'
} > "$LOG"

"$QEMU" "${RUN_ARGS[@]}" >> "$LOG" 2>&1 &
QPID=$!
found=0
panicked=0
deadline=$((SECONDS + TIMEOUT))
while kill -0 "$QPID" 2>/dev/null; do
    if grep -a -q 'M2_SYSTEMD_UEFI_T60_QEMU_DONE' "$LOG" 2>/dev/null; then
        found=1
        sleep 1
        break
    fi
    if grep -a -q 'Kernel panic' "$LOG" 2>/dev/null; then
        panicked=1
        sleep 3
        break
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
        break
    fi
    sleep 1
done
# QEMU can exit by itself right after printing the marker.
if [ "$found" != 1 ] && grep -a -q 'M2_SYSTEMD_UEFI_T60_QEMU_DONE' "$LOG" 2>/dev/null; then
    found=1
fi
if kill -0 "$QPID" 2>/dev/null; then
    kill "$QPID" 2>/dev/null || true
    sleep 1
    kill -9 "$QPID" 2>/dev/null || true
fi
wait "$QPID" 2>/dev/null
wait_rc=$?
# If the marker was observed and we terminated QEMU ourselves, the wait status
# is the signal status, not a boot failure.
qrc=$wait_rc
[ "$found" = 1 ] && qrc=0
log "qemu_wait_rc=$wait_rc qemu_rc=$qrc marker_found=$found kernel_panic=$panicked timeout=${TIMEOUT}s"

NORM="$(mktemp)"
trap 'rm -f "$NORM"' EXIT
tr '\r' '\n' < "$LOG" | sed -E $'s/\x1b\\[[0-9;?]*[ -/]*[@-~]//g' | tr -d '\033' > "$NORM"
if grep -a -q 'Kernel panic' "$NORM"; then panicked=1; fi
log "kernel_panic_after_norm=$panicked"

getkey() {
    grep -a -m1 -o "$1=[^[:cntrl:]]*" "$NORM" 2>/dev/null | head -1 | cut -d= -f2-
}
fail=0
check_eq() {
    local key="$1" want="$2" got
    got=$(getkey "$key")
    if [ "$got" = "$want" ]; then
        log "CHECK_OK $key=$got"
    else
        log "CHECK_FAIL $key expected=$want got=$got"
        fail=$((fail + 1))
    fi
}
check_contains() {
    local key="$1" needle="$2" got
    got=$(getkey "$key")
    case "$got" in
        *"$needle"*) log "CHECK_OK $key=$got" ;;
        *) log "CHECK_FAIL $key does not contain $needle (got=$got)"; fail=$((fail + 1)) ;;
    esac
}
check_present() {
    local marker="$1"
    if grep -a -q -- "$marker" "$NORM" 2>/dev/null; then
        log "CHECK_OK $marker"
    else
        log "CHECK_FAIL $marker missing"
        fail=$((fail + 1))
    fi
}

log "== systemd PID1 / state =="
check_eq M2_SYSTEMD_PID1_COMM systemd
check_eq M2_SYSTEMD_PID1_EXE /usr/lib/systemd/systemd
check_contains M2_SYSTEMD_VERSION 'systemd 255'
check_eq M2_SYSTEMD_IS_SYSTEM_RUNNING running
check_eq M2_SYSTEMD_IS_SYSTEM_RUNNING_FINAL running
check_eq M2_SYSTEMD_DPKG_FAILED_UNIT_COUNT 0
check_eq M2_SYSTEMD_DBUS_SOCKET yes
check_eq M2_SYSTEMD_DBUS_PING_OK yes

log "== real dpkg 140/140 =="
check_eq M2_SYSTEMD_DPKG_PACKAGE_COUNT 140
check_eq M2_SYSTEMD_DPKG_INSTALLED 140
check_eq M2_SYSTEMD_DPKG_EXPECTED 140
check_eq M2_SYSTEMD_DPKG_COUNTS_OK yes
check_eq M2_SYSTEMD_DPKG_PACKAGE_LIST exact
check_eq M2_SYSTEMD_DPKG_AUDIT clean
check_eq M2_SYSTEMD_DPKG_CRC clean

log "== stock chrony active, no drop-in, MDWX=yes =="
check_eq M2_SYSTEMD_DPKG_CHRONY_STATUS 'install ok installed'
check_eq M2_SYSTEMD_DASH_NO_CHRONY_DROPINS yes
check_eq M2_SYSTEMD_DASH_NO_T55_DROPIN yes
check_eq M2_SYSTEMD_DASH_CHRONY_STOCK_WRAPPER yes
check_eq M2_SYSTEMD_DPKG_CHRONY_MDWX yes
check_eq M2_SYSTEMD_DPKG_CHRONY_ENABLED enabled
check_eq M2_SYSTEMD_DPKG_CHRONY_BOOT_STATE active
check_eq M2_SYSTEMD_DPKG_CHRONY_SERVICE_STATE active
check_eq M2_SYSTEMD_DPKG_CHRONY_START_RC 0

log "== UEFI / systemd-boot files =="
check_eq M2_SYSTEMD_UEFI_T60_SYSTEMD_BOOT_EFI_FILE yes
check_eq M2_SYSTEMD_UEFI_T60_LINUX_EFI_STUB_FILE yes
check_eq M2_SYSTEMD_UEFI_T60_BOOT_EFI_FILES yes
check_eq M2_SYSTEMD_UEFI_T60_BOOTCTL_BIN yes
check_eq M2_SYSTEMD_UEFI_T60_SYSTEMD_BOOT_PACKAGE yes
check_eq M2_SYSTEMD_UEFI_T60_SYSTEMD_BOOT_EFI_PACKAGE yes
check_eq M2_SYSTEMD_UEFI_T60_SYSTEMD_CONTAINER_PACKAGE yes
check_eq M2_SYSTEMD_UEFI_T60_SYSTEMD_COREDUMP_PACKAGE yes

if [ "$MODE" = grub-esp ] || [ "$MODE" = grub-iso ]; then
    log "== GRUB chain markers =="
    check_present M2_SYSTEMD_UEFI_T61_GRUB_MENU_START
    check_present M2_SYSTEMD_UEFI_T61_GRUB_ROOT_SET
    check_present M2_SYSTEMD_UEFI_T61_GRUB_LINUX_OK
    check_present M2_SYSTEMD_UEFI_T61_GRUB_INITRD_OK
fi
check_present M2_SYSTEMD_UEFI_T60_QEMU_DONE
# Bootloader evidence in the raw log (not a pass/fail gate, just recorded).
for pat in 'GNU GRUB' 'systemd-boot' 'Loading Linux' 'EFI stub' 'UEFI Misc Device' 'UEFI QEMU QEMU CD-ROM'; do
    c=$(grep -a -c -- "$pat" "$NORM" 2>/dev/null || true)
    log "bootlog_contains[$pat]=$c"
done

log "== final =="
log "checks_failed=$fail"
if [ "$found" = 1 ] && [ "$qrc" = 0 ] && [ "$panicked" = 0 ] && [ "$fail" = 0 ]; then
    log "M2_SYSTEMD_UEFI_T61_${MODE//-/_}_OK"
    exit 0
fi
log "M2_SYSTEMD_UEFI_T61_${MODE//-/_}_FAIL"
exit 1
