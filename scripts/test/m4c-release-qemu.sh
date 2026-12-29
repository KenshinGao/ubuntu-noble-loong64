#!/usr/bin/env bash
# Local QEMU 9.1 TCG UEFI test of the full release ISO/installer and the
# installed full-systemd target.  Uses the EDK2 source firmware fixture.
# Two phases:
#   install: boot final ISO with target disk + UBUNTU_AUTO flag medium
#            -> installer writes full 140-package rootfs, ESP, kernel, GRUB
#   target:  boot the installed target disk only
#            -> target systemd reaches multi-user, verification service runs
#               (systemd/dpkg/chrony/apt/branding), then powers off
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RELEASE_DIR="${M4C_RELEASE_DIR:-$REPO/data/processed/release-final/ubuntu-24.04-live-server-loong64}"
ISO="${M4C_ISO:-$RELEASE_DIR/ubuntu-24.04-live-server-loong64.iso}"
TARGET_IMG="${M4C_TARGET_IMG:-$RELEASE_DIR/test/target.img}"
FLAG_IMG="${M4C_FLAG_IMG:-$RELEASE_DIR/test/ubuntu-autoinstall-flag.img}"
FIRMWARE="${M4C_FIRMWARE:-$REPO/data/processed/m4-grub/firmware-built/QEMU_EFI.fd}"
QEMU="${QEMU:-$REPO/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64}"
LOGDIR="${M4C_LOGDIR:-$REPO/reports/work}"
MEM="${M4C_MEM:-3G}"
PHASE="${M4C_PHASE:-all}"
TIMEOUT_INSTALL="${M4C_TIMEOUT_INSTALL:-1500}"
TIMEOUT_TARGET="${M4C_TIMEOUT_TARGET:-900}"
RESET_TARGET="${M4C_RESET_TARGET:-0}"
while [ $# -gt 0 ]; do
    case "$1" in
        --phase) PHASE="$2"; shift 2 ;;
        --reset-target) RESET_TARGET=1; shift ;;
        --timeout-install) TIMEOUT_INSTALL="$2"; shift 2 ;;
        --timeout-target) TIMEOUT_TARGET="$2"; shift 2 ;;
        -h|--help) echo "usage: $0 [--phase all|install|target] [--reset-target]"; exit 0 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done
mkdir -p "$LOGDIR" "$(dirname "$TARGET_IMG")"
trap 'rm -f "${NORM:-}"' EXIT
for p in "$QEMU" "$FIRMWARE" "$ISO" "$FLAG_IMG"; do
    [ -e "$p" ] || { echo "ERROR: missing prerequisite: $p" >&2; exit 1; }
done
[ -x "$QEMU" ] || { echo "ERROR: QEMU not executable: $QEMU" >&2; exit 1; }
if [ ! -e "$TARGET_IMG" ] || [ "$RESET_TARGET" = 1 ]; then
    rm -f "$TARGET_IMG"
    truncate -s 2G "$TARGET_IMG"
fi

COMMON=(-machine virt -cpu la464 -m "$MEM" -smp 1 -accel tcg -nographic -no-reboot -nic none -bios "$FIRMWARE")

run_qemu_phase() {
    local name="$1" log="$2" wait_marker="$3" timeout="$4"; shift 4
    : > "$log"
    {
        echo "# $name"
        echo "# date: $(date -Is)"
        echo "# qemu: $QEMU"
        echo "# firmware: $FIRMWARE sha256=$(sha256sum "$FIRMWARE" | cut -d' ' -f1)"
        echo "# args:"
        printf '# %q' "${COMMON[@]}" "$@"
        printf '\n\n'
    } >> "$log"
    "$QEMU" "${COMMON[@]}" "$@" >> "$log" 2>&1 &
    local qpid=$!
    local found=0 failed=0
    local deadline=$((SECONDS + timeout))
    while kill -0 "$qpid" 2>/dev/null; do
        if grep -a -q "$wait_marker" "$log" 2>/dev/null; then
            found=1
            break
        fi
        if grep -a -q 'Kernel panic' "$log" 2>/dev/null; then
            failed=1
            break
        fi
        if grep -a -q 'UBUNTU_INSTALLER_FAILED=' "$log" 2>/dev/null; then
            failed=1
            break
        fi
        if [ "$SECONDS" -ge "$deadline" ]; then
            break
        fi
        sleep 1
    done
    if [ "$found" != 1 ] && grep -a -q "$wait_marker" "$log" 2>/dev/null; then
        found=1
    fi
    if [ "$found" = 1 ]; then
        # Give systemd a chance to power off cleanly.
        local i=0
        while kill -0 "$qpid" 2>/dev/null && [ "$i" -lt 20 ]; do
            sleep 1
            i=$((i + 1))
        done
    fi
    if kill -0 "$qpid" 2>/dev/null; then
        kill "$qpid" 2>/dev/null || true
        sleep 1
        kill -9 "$qpid" 2>/dev/null || true
    fi
    wait "$qpid" 2>/dev/null
    echo "$found:$failed"
}

normlog() {
    tr '\r' '\n' < "$1" | sed -E $'s/\x1b\\[[0-9;?]*[ -/]*[@-~]//g' | tr -d '\033'
}
getkey() {
    local key="$1" norm="$2"
    grep -a -m1 -o "$key=[^[:cntrl:]]*" "$norm" 2>/dev/null | head -1 | cut -d= -f2-
}
check_eq() {
    local result="$1" key="$2" want="$3" got
    got="$(getkey "$key" "$NORM")"
    if [ "$got" = "$want" ]; then
        echo "CHECK_OK $key=$got" | tee -a "$result"
        return 0
    fi
    echo "CHECK_FAIL $key expected=$want got=$got" | tee -a "$result"
    return 1
}
check_present() {
    local result="$1" marker="$2"
    if grep -a -q -- "$marker" "$NORM" 2>/dev/null; then
        echo "CHECK_OK $marker" | tee -a "$result"
        return 0
    fi
    echo "CHECK_FAIL $marker missing" | tee -a "$result"
    return 1
}
check_contains() {
    local result="$1" key="$2" needle="$3" got
    got="$(getkey "$key" "$NORM")"
    case "$got" in
        *"$needle"*) echo "CHECK_OK $key contains $needle" | tee -a "$result"; return 0 ;;
        *) echo "CHECK_FAIL $key does not contain $needle got=$got" | tee -a "$result"; return 1 ;;
    esac
}

phase_install() {
    local log="$LOGDIR/m4c-release-install.log"
    local result="$LOGDIR/m4c-release-install-result.txt"
    : > "$result"
    echo "M4C_QEMU_PHASE=install" | tee -a "$result"
    echo "iso=$ISO sha256=$(sha256sum "$ISO" | cut -d' ' -f1)" | tee -a "$result"
    echo "target_image=$TARGET_IMG flag_image=$FLAG_IMG" | tee -a "$result"
    local status
    status="$(run_qemu_phase 'final ISO automated install' "$log" 'UBUNTU_INSTALLER_DONE' "$TIMEOUT_INSTALL" \
        -drive "if=none,id=cd0,media=cdrom,file=$ISO,format=raw" \
        -device virtio-scsi-pci,id=scsi0 -device scsi-cd,drive=cd0,bus=scsi0.0 \
        -drive "if=none,id=hd0,file=$TARGET_IMG,format=raw" -device virtio-blk-pci,drive=hd0 \
        -drive "if=none,id=hd1,file=$FLAG_IMG,format=raw,readonly=on" -device virtio-blk-pci,drive=hd1)"
    local found="${status%%:*}" failed="${status##*:}"
    NORM="$(mktemp)"
    normlog "$log" > "$NORM"
    echo "found=$found failed=$failed" | tee -a "$result"
    local fail=0
    check_present "$result" UBUNTU_INSTALLER_START || fail=$((fail + 1))
    check_contains "$result" UBUNTU_INSTALLER_MODE auto || fail=$((fail + 1))
    check_eq "$result" UBUNTU_INSTALLER_VERIFY 1 || fail=$((fail + 1))
    check_eq "$result" UBUNTU_INSTALLER_TARGET /dev/vda || fail=$((fail + 1))
    check_present "$result" UBUNTU_INSTALLER_PARTITIONS_OK || fail=$((fail + 1))
    check_present "$result" UBUNTU_INSTALLER_ESP_WRITTEN || fail=$((fail + 1))
    check_present "$result" UBUNTU_INSTALLER_ROOT_FS_WRITTEN || fail=$((fail + 1))
    check_present "$result" UBUNTU_INSTALLER_ROOTFS_COPIED || fail=$((fail + 1))
    check_present "$result" UBUNTU_INSTALLER_FINALIZE_OK || fail=$((fail + 1))
    check_eq "$result" UBUNTU_INSTALLER_VERIFY_SERVICE_INSTALLED yes || fail=$((fail + 1))
    check_eq "$result" UBUNTU_INSTALLER_LIVE_APT_UPDATE_RC 0 || fail=$((fail + 1))
    check_eq "$result" UBUNTU_INSTALLER_LIVE_APT_REINSTALL_RC 0 || fail=$((fail + 1))
    check_present "$result" UBUNTU_INSTALLER_ROOTFS_UMOUNTED || fail=$((fail + 1))
    check_present "$result" UBUNTU_INSTALLER_DONE || fail=$((fail + 1))
    if grep -a -q 'UBUNTU_INSTALLER_FAILED=' "$NORM" 2>/dev/null; then
        echo "CHECK_FAIL installer failure marker present" | tee -a "$result"
        fail=$((fail + 1))
    fi
    if [ "$found" != 1 ] || [ "$failed" != 0 ]; then
        echo "CHECK_FAIL phase status found=$found failed=$failed" | tee -a "$result"
        fail=$((fail + 1))
    fi
    echo "checks_failed=$fail" | tee -a "$result"
    if [ "$fail" -eq 0 ]; then
        echo "M4C_RELEASE_INSTALL_OK" | tee -a "$result"
        return 0
    fi
    echo "M4C_RELEASE_INSTALL_FAIL" | tee -a "$result"
    return 1
}

phase_target() {
    local log="$LOGDIR/m4c-release-target.log"
    local result="$LOGDIR/m4c-release-target-result.txt"
    : > "$result"
    echo "M4C_QEMU_PHASE=target" | tee -a "$result"
    echo "target_image=$TARGET_IMG" | tee -a "$result"
    local status
    status="$(run_qemu_phase 'installed full-systemd target boot' "$log" 'UBUNTU_TARGET_DONE' "$TIMEOUT_TARGET" \
        -drive "if=none,id=hd0,file=$TARGET_IMG,format=raw" -device virtio-blk-pci,drive=hd0)"
    local found="${status%%:*}" failed="${status##*:}"
    NORM="$(mktemp)"
    normlog "$log" > "$NORM"
    echo "found=$found failed=$failed" | tee -a "$result"
    local fail=0
    check_present "$result" UBUNTU_TARGET_START || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_PID1_COMM systemd || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_PID1_EXE /usr/lib/systemd/systemd || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_IS_SYSTEM_RUNNING running || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_IS_SYSTEM_RUNNING_FINAL running || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_FAILED_UNIT_COUNT 0 || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_DPKG_TOTAL 140 || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_DPKG_INSTALLED 140 || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_DPKG_AUDIT clean || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_DPKG_CRC clean || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_DPKG_TOTAL_AFTER 140 || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_DPKG_INSTALLED_AFTER 140 || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_DPKG_AUDIT_AFTER clean || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_DPKG_CRC_AFTER clean || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_CHRONY_STATUS 'install ok installed' || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_CHRONY_ACTIVE active || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_CHRONY_DROPIN_COUNT 0 || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_CHRONY_MDWX yes || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_APT_SOURCE_SIGNED_BY yes || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_APT_UPDATE_RC 0 || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_APT_SIGNED yes || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_APT_SOURCE file:/var/lib/ubuntu-apt/repo || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_APT_REINSTALL_RC 0 || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_HOSTNAME ubuntu-server || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_OS_PRETTY 'Ubuntu 24.04 LTS' || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_GRUB_MENU_TITLE 'Ubuntu Server' || fail=$((fail + 1))
    check_eq "$result" UBUNTU_TARGET_INSTALLER_PAYLOAD_ABSENT yes || fail=$((fail + 1))
    check_contains "$result" UBUNTU_TARGET_CMDLINE 'root=PARTUUID=' || fail=$((fail + 1))
    check_present "$result" UBUNTU_TARGET_DONE || fail=$((fail + 1))
    if [ "$found" != 1 ] || [ "$failed" != 0 ]; then
        echo "CHECK_FAIL phase status found=$found failed=$failed" | tee -a "$result"
        fail=$((fail + 1))
    fi
    echo "checks_failed=$fail" | tee -a "$result"
    if [ "$fail" -eq 0 ]; then
        echo "M4C_RELEASE_TARGET_OK" | tee -a "$result"
        return 0
    fi
    echo "M4C_RELEASE_TARGET_FAIL" | tee -a "$result"
    return 1
}

overall=0
if [ "$PHASE" = all ] || [ "$PHASE" = install ]; then
    phase_install || overall=1
fi
if [ "$PHASE" = all ] || [ "$PHASE" = target ]; then
    phase_target || overall=1
fi
if [ "$overall" -eq 0 ]; then
    echo "M4C_RELEASE_QEMU_OK"
    exit 0
fi
echo "M4C_RELEASE_QEMU_FAIL"
exit 1
