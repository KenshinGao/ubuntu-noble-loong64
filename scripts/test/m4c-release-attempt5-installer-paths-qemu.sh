#!/usr/bin/env bash
# T94 local-only validation of the attempt-5 final installer paths that need no flag medium:
#   1) explicit GRUB automated entry (ubuntu.autoinstall=1, no QA verify service)
#   2) default Try entry with no flag / no autoinstall cmdline (must not install)
# No host/SSH/BMC/kexec, no product services added to the target, no edits to
# the attempt-5 release artifacts.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ISO="${M4C_T94_ISO:-$REPO/data/processed/release-final/ubuntu-24.04-live-server-loong64/ubuntu-24.04-live-server-loong64.iso}"
FW="${M4C_T94_FIRMWARE:-$REPO/data/processed/m4-grub/firmware-built/QEMU_EFI.fd}"
QEMU="${M4C_T94_QEMU:-$REPO/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64}"
TESTDIR="${M4C_T94_TESTDIR:-$REPO/data/processed/release-t94-test}"
LOGDIR="${M4C_T94_LOGDIR:-$REPO/reports/work/t94-attempt5-paths}"
INSPECT="$REPO/scripts/test/m4c-release-attempt5-target-inspect.sh"
REF_RELEASE_DIR="${M4C_T94_REF_RELEASE_DIR:-$REPO/data/processed/release-final/ubuntu-24.04-live-server-loong64}"
PHASE="${M4C_T94_PHASE:-all}"
RESET=0
TIMEOUT_INSTALL="${M4C_T94_TIMEOUT_INSTALL:-1500}"
TIMEOUT_TARGET="${M4C_T94_TIMEOUT_TARGET:-600}"

while [ $# -gt 0 ]; do
    case "$1" in
        --phase) PHASE="$2"; shift 2 ;;
        --reset-targets) RESET=1; shift ;;
        -h|--help)
            echo "usage: $0 [--phase all|auto-install|auto-target|try-live] [--reset-targets]"
            exit 0
            ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done

for p in "$QEMU" "$FW" "$ISO" "$INSPECT"; do
    [ -e "$p" ] || { echo "ERROR: missing prerequisite: $p" >&2; exit 1; }
done
[ -x "$QEMU" ] || { echo "ERROR: QEMU not executable: $QEMU" >&2; exit 1; }
[ -x "$INSPECT" ] || { echo "ERROR: inspection script not executable: $INSPECT" >&2; exit 1; }
mkdir -p "$TESTDIR" "$LOGDIR"

AUTO_TARGET="$TESTDIR/auto-target.img"
TRY_TARGET="$TESTDIR/try-target.img"
AUTO_INSTALL_LOG="$LOGDIR/t94-installer-paths-auto-install.log"
AUTO_INSTALL_RESULT="$LOGDIR/t94-installer-paths-auto-install-result.txt"
AUTO_TARGET_LOG="$LOGDIR/t94-installer-paths-auto-target-boot.log"
AUTO_TARGET_RESULT="$LOGDIR/t94-installer-paths-auto-target-result.txt"
AUTO_INSPECTION="$LOGDIR/t94-installer-paths-auto-target-inspection.txt"
TRY_LOG="$LOGDIR/t94-installer-paths-try-live.log"
TRY_RESULT="$LOGDIR/t94-installer-paths-try-live-result.txt"

LOG=""
CHECKLOG=""
RESULT=""
FAIL_COUNT=0

normlog() {
    tr '\r' '\n' < "$1" | perl -pe 's/\e\[[0-9;?]*[ -\/]*[@-~]//g' | tr -d '\033'
}
reset_result() {
    RESULT="$1"
    : > "$RESULT"
    FAIL_COUNT=0
}
add_result() {
    printf '%s\n' "$1" >> "$RESULT"
}
chk_present() {
    if grep -a -F -q -- "$1" "$CHECKLOG" 2>/dev/null; then
        add_result "CHECK_OK present: $1"
    else
        add_result "CHECK_FAIL missing: $1"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
}
chk_present_re() {
    if grep -a -q -- "$1" "$CHECKLOG" 2>/dev/null; then
        add_result "CHECK_OK present(re): $1"
    else
        add_result "CHECK_FAIL missing(re): $1"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
}
chk_absent() {
    if grep -a -F -q -- "$1" "$CHECKLOG" 2>/dev/null; then
        add_result "CHECK_FAIL present(unexpected): $1"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    else
        add_result "CHECK_OK absent: $1"
    fi
}
chk_absent_re() {
    if grep -a -q -- "$1" "$CHECKLOG" 2>/dev/null; then
        add_result "CHECK_FAIL present(unexpected re): $1"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    else
        add_result "CHECK_OK absent(re): $1"
    fi
}
chk_eq() {
    local key="$1" want="$2" got
    got="$(grep -a -m1 -o "$key=[^[:cntrl:]]*" "$CHECKLOG" 2>/dev/null | head -n 1 | cut -d= -f2- || true)"
    if [ "$got" = "$want" ]; then
        add_result "CHECK_OK $key=$got"
    else
        add_result "CHECK_FAIL $key expected=$want got=$got"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
}
chk_line_contains() {
    local pattern="$1" needle="$2" line
    line="$(grep -a -m1 "$pattern" "$CHECKLOG" 2>/dev/null || true)"
    if printf '%s' "$line" | grep -F -q -- "$needle"; then
        add_result "CHECK_OK line[$pattern] contains: $needle"
    else
        add_result "CHECK_FAIL line[$pattern] lacks: $needle (got: $line)"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
}
chk_line_absent() {
    local pattern="$1" needle="$2" line
    line="$(grep -a -m1 "$pattern" "$CHECKLOG" 2>/dev/null || true)"
    if [ -n "$line" ] && printf '%s' "$line" | grep -F -q -- "$needle"; then
        add_result "CHECK_FAIL line[$pattern] contains unexpected: $needle (got: $line)"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    else
        add_result "CHECK_OK line[$pattern] absent: $needle"
    fi
}
chk_field() {
    local file="$1" key="$2" want="$3"
    if grep -a -Fxq "$key=$want" "$file" 2>/dev/null; then
        add_result "CHECK_OK $key=$want"
    else
        add_result "CHECK_FAIL $key expected=$want (file=$file)"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
}
finish_result() {
    local ok_marker="$1" fail_marker="$2"
    add_result "checks_failed=$FAIL_COUNT"
    if [ "$FAIL_COUNT" -eq 0 ]; then
        add_result "$ok_marker"
        echo "$ok_marker"
        return 0
    fi
    add_result "$fail_marker"
    echo "$fail_marker"
    return 1
}

create_target() {
    local p="$1"
    if [ -e "$p" ]; then
        if [ "$RESET" = 1 ]; then
            rm -f -- "$p"
        else
            echo "ERROR: target image already exists (use --reset-targets): $p" >&2
            return 1
        fi
    fi
    truncate -s 2G "$p"
}

run_auto_install() {
    create_target "$AUTO_TARGET" || return 1
    LOG="$AUTO_INSTALL_LOG"
    reset_result "$AUTO_INSTALL_RESULT"
    add_result "M4C_T94_PHASE=auto-install"
    add_result "iso=$ISO"
    add_result "iso_sha256=$(sha256sum "$ISO" | cut -d' ' -f1)"
    add_result "firmware=$FW"
    add_result "target=$AUTO_TARGET"
    add_result "flag_medium=none"
    add_result "menu_selection=serial FIFO: ArrowDown then Enter at first GRUB menu"
    : > "$LOG"
    {
        echo "# T94 explicit automated GRUB entry, no flag medium"
        echo "# date: $(date -Is)"
        echo "# iso: $ISO sha256=$(sha256sum "$ISO" | cut -d' ' -f1)"
        echo "# firmware: $FW sha256=$(sha256sum "$FW" | cut -d' ' -f1)"
        echo "# target: $AUTO_TARGET"
        echo "# flag: none"
        echo "# serial input: FIFO, ArrowDown+Enter after GRUB menu appears"
        echo
    } >> "$LOG"

    local fifo="$TESTDIR/serial-input.fifo"
    rm -f -- "$fifo"
    mkfifo "$fifo"
    "$QEMU" -machine virt -cpu la464 -m 3G -smp 1 -accel tcg -nographic \
        -no-reboot -nic none -bios "$FW" \
        -drive "if=none,id=cd0,media=cdrom,file=$ISO,format=raw" \
        -device virtio-scsi-pci,id=scsi0 -device scsi-cd,drive=cd0,bus=scsi0.0 \
        -drive "if=none,id=hd0,file=$AUTO_TARGET,format=raw" \
        -device virtio-blk-pci,drive=hd0 \
        < "$fifo" >> "$LOG" 2>&1 &
    local qpid=$!
    (
        exec 3>"$fifo"
        i=0
        while [ "$i" -lt 600 ]; do
            if grep -a -q 'Try Ubuntu Server' "$LOG" 2>/dev/null; then
                sleep 0.4
                printf '\033[B' >&3
                sleep 0.2
                printf '\r' >&3
                break
            fi
            kill -0 "$qpid" 2>/dev/null || break
            sleep 0.1
            i=$((i + 1))
        done
        while kill -0 "$qpid" 2>/dev/null; do sleep 1; done
    ) &
    local writer=$!

    local found=0 failed=0 deadline=$((SECONDS + TIMEOUT_INSTALL))
    while kill -0 "$qpid" 2>/dev/null; do
        if grep -a -q 'UBUNTU_INSTALLER_DONE' "$LOG" 2>/dev/null; then
            found=1
            break
        fi
        if grep -a -q 'UBUNTU_INSTALLER_FAILED=' "$LOG" 2>/dev/null; then
            failed=1
            break
        fi
        if grep -a -q 'Kernel panic' "$LOG" 2>/dev/null; then
            failed=1
            break
        fi
        if grep -a -q 'Booting.*Try Ubuntu Server' "$LOG" 2>/dev/null; then
            failed=1
            break
        fi
        if [ "$SECONDS" -ge "$deadline" ]; then
            break
        fi
        sleep 1
    done
    if [ "$found" != 1 ] && grep -a -q 'UBUNTU_INSTALLER_DONE' "$LOG" 2>/dev/null; then
        found=1
    fi
    if [ "$found" = 1 ]; then
        local i=0
        while kill -0 "$qpid" 2>/dev/null && [ "$i" -lt 30 ]; do
            sleep 1
            i=$((i + 1))
        done
    fi
    kill "$qpid" 2>/dev/null || true
    sleep 1
    kill -9 "$qpid" 2>/dev/null || true
    wait "$qpid" 2>/dev/null || true
    kill "$writer" 2>/dev/null || true
    wait "$writer" 2>/dev/null || true
    rm -f -- "$fifo"
    add_result "found=$found failed=$failed"
    add_result "log=$LOG"
    local normfile
    normfile="$(mktemp)"
    normlog "$LOG" > "$normfile"
    CHECKLOG="$normfile"
    if [ "$found" = 1 ] && [ "$failed" = 0 ]; then
        add_result "CHECK_OK installer phase completed"
    else
        add_result "CHECK_FAIL installer phase found=$found failed=$failed"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi

    chk_present '*Install Ubuntu Server (automated)'
    chk_line_contains 'Kernel command line:' 'ubuntu.autoinstall=1'
    chk_present 'UBUNTU_INSTALLER_START'
    chk_eq 'UBUNTU_INSTALLER_MODE' auto
    chk_eq 'UBUNTU_INSTALLER_TRIGGER' cmdline
    chk_eq 'UBUNTU_INSTALLER_TARGET' /dev/vda
    chk_present 'UBUNTU_INSTALLER_PARTITIONS_OK'
    chk_present 'UBUNTU_INSTALLER_ESP_WRITTEN'
    chk_present 'UBUNTU_INSTALLER_ROOT_FS_WRITTEN'
    chk_present 'UBUNTU_INSTALLER_ROOTFS_COPIED'
    chk_present 'UBUNTU_INSTALLER_FINALIZE_OK'
    chk_absent 'UBUNTU_INSTALLER_VERIFY'
    chk_absent 'VERIFY_SERVICE'
    chk_absent 'ubuntu-release-verify'
    chk_present 'UBUNTU_INSTALLER_ROOTFS_UMOUNTED'
    chk_present 'UBUNTU_INSTALLER_DONE'
    chk_absent 'UBUNTU_INSTALLER_LIVE_APT_UPDATE_RC'
    chk_absent 'UBUNTU_INSTALLER_LIVE_APT_REINSTALL_RC'
    chk_absent 'UBUNTU_INSTALLER_FAILED='
    chk_absent 'Kernel panic'
    chk_absent_re 'Booting.*Try Ubuntu Server'

    rm -f "$normfile"
    finish_result M4C_T94_AUTO_INSTALL_OK M4C_T94_AUTO_INSTALL_FAIL
}

run_auto_target() {
    [ -e "$AUTO_TARGET" ] || { echo "ERROR: auto target missing: $AUTO_TARGET" >&2; return 1; }
    LOG="$AUTO_TARGET_LOG"
    reset_result "$AUTO_TARGET_RESULT"
    add_result "M4C_T94_PHASE=auto-target"
    add_result "target=$AUTO_TARGET"
    add_result "verify_service=absent (expected; VERIFY=0 install)"
    add_result "target_serial_input=none (no credentials; observe boot/console only)"
    : > "$LOG"
    {
        echo "# T94 installed target boot (no verify service)"
        echo "# date: $(date -Is)"
        echo "# target: $AUTO_TARGET"
        echo "# serial input: none"
        echo
    } >> "$LOG"
    "$QEMU" -machine virt -cpu la464 -m 3G -smp 1 -accel tcg -nographic \
        -no-reboot -nic none -bios "$FW" \
        -drive "if=none,id=hd0,file=$AUTO_TARGET,format=raw" \
        -device virtio-blk-pci,drive=hd0 \
        < /dev/null >> "$LOG" 2>&1 &
    local qpid=$!
    local seen_login=0 failed=0 deadline=$((SECONDS + TIMEOUT_TARGET))
    while kill -0 "$qpid" 2>/dev/null; do
        if grep -a -q 'ubuntu-server login:' "$LOG" 2>/dev/null; then
            seen_login=1
            break
        fi
        if grep -a -q 'Kernel panic' "$LOG" 2>/dev/null; then
            failed=1
            break
        fi
        if [ "$SECONDS" -ge "$deadline" ]; then
            break
        fi
        sleep 1
    done
    [ "$seen_login" = 1 ] && sleep 5
    kill "$qpid" 2>/dev/null || true
    sleep 1
    kill -9 "$qpid" 2>/dev/null || true
    wait "$qpid" 2>/dev/null || true
    add_result "seen_login=$seen_login failed=$failed"
    add_result "log=$LOG"
    local normfile
    normfile="$(mktemp)"
    normlog "$LOG" > "$normfile"
    CHECKLOG="$normfile"
    if [ "$seen_login" = 1 ] && [ "$failed" = 0 ]; then
        add_result "CHECK_OK target boot reached login prompt"
    else
        add_result "CHECK_FAIL target boot seen_login=$seen_login failed=$failed"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi

    chk_present_re 'Booting.*Ubuntu Server'
    chk_line_contains 'Kernel command line:' 'root=PARTUUID='
    chk_line_absent 'Kernel command line:' 'ubuntu.autoinstall'
    chk_present 'Run /sbin/init'
    chk_present 'systemd[1]:'
    chk_present 'Reached target multi-user.target'
    chk_present 'ubuntu-server login:'
    chk_present 'Started chrony.service'
    chk_absent 'UBUNTU_TARGET_'
    chk_absent 'UBUNTU_INSTALLER_'
    chk_absent 'Kernel panic'
    chk_absent 'Failed to start'
    chk_absent 'Failed with result'

    if M4C_T94_REF_RELEASE_DIR="$REF_RELEASE_DIR" "$INSPECT" "$AUTO_TARGET" "$AUTO_INSPECTION" >/dev/null 2>&1; then
        add_result "inspection=$AUTO_INSPECTION"
    else
        add_result "CHECK_FAIL inspection command failed"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
    if [ -f "$AUTO_INSPECTION" ]; then
        chk_field "$AUTO_INSPECTION" DPKG_PACKAGE_COUNT 140
        chk_field "$AUTO_INSPECTION" DPKG_INSTALLED_STATUS_COUNT 140
        chk_field "$AUTO_INSPECTION" DPKG_OTHER_STATUS_COUNT 0
        chk_field "$AUTO_INSPECTION" DPKG_STATUS_MATCHES_RELEASE yes
        chk_field "$AUTO_INSPECTION" FSTAB_ROOT_LINE yes
        chk_field "$AUTO_INSPECTION" FSTAB_ESP_PRESENT no
        chk_field "$AUTO_INSPECTION" GRUB_MENU_UBUNTU_SERVER yes
        chk_field "$AUTO_INSPECTION" GRUB_ROOT_PARTUUID yes
        chk_field "$AUTO_INSPECTION" GRUB_INITRD_PRESENT no
        chk_field "$AUTO_INSPECTION" CHRONY_DROPIN_DIR_PRESENT absent
        chk_field "$AUTO_INSPECTION" VERIFY_SERVICE_PRESENT absent
        chk_field "$AUTO_INSPECTION" VERIFY_TIMER_PRESENT absent
        chk_field "$AUTO_INSPECTION" VERIFY_SERVICE_WANT_PRESENT absent
        chk_field "$AUTO_INSPECTION" VERIFY_TIMER_WANT_PRESENT absent
        chk_field "$AUTO_INSPECTION" VERIFY_PAYLOAD_PRESENT absent
        chk_field "$AUTO_INSPECTION" INSTALLER_PAYLOAD_PRESENT absent
        chk_field "$AUTO_INSPECTION" INSTALLER_UNIT_PRESENT absent
        chk_field "$AUTO_INSPECTION" INSTALLER_WANT_PRESENT absent
        chk_field "$AUTO_INSPECTION" TARGET_BASE_FILES_VERSION 13ubuntu10
        chk_field "$AUTO_INSPECTION" TARGET_BASE_FILES_STATUS 'install ok installed'
        chk_field "$AUTO_INSPECTION" TARGET_BASE_FILES_INSTALLED_SIZE 423
        chk_field "$AUTO_INSPECTION" TARGET_LOCALE_CHECK_MACHINE 258
        chk_field "$AUTO_INSPECTION" TARGET_LOCALE_CHECK_SHA256 37fab5452a998298332e47d701608dd24a688e9e9b225aaf79be472ef1ff555b
        chk_field "$AUTO_INSPECTION" TARGET_LOCALE_CHECK_LOONGARCH yes
        chk_field "$AUTO_INSPECTION" TARGET_LOCALE_CHECK_MATCHES_RELEASE yes
        chk_field "$AUTO_INSPECTION" TARGET_REPO_BASE_FILES_POOL_SHA256 2c01360b1cc3fb25ede62f190b8cf4253cf9b9183e7feda2868f2713db9f7f6f
        chk_field "$AUTO_INSPECTION" TARGET_REPO_BASE_FILES_POOL_MATCHES_CLEAN yes
        chk_field "$AUTO_INSPECTION" TARGET_REPO_PACKAGES_BASE_FILES_SHA256 2c01360b1cc3fb25ede62f190b8cf4253cf9b9183e7feda2868f2713db9f7f6f
        chk_field "$AUTO_INSPECTION" TARGET_REPO_BASE_FILES_PACKAGES_MATCHES_CLEAN yes
        chk_field "$AUTO_INSPECTION" TARGET_REPO_PACKAGES_MATCHES_RELEASE yes
        chk_field "$AUTO_INSPECTION" TARGET_REPO_INRELEASE_SIGNATURE good
        chk_field "$AUTO_INSPECTION" TARGET_REPO_INRELEASE_MATCHES_RELEASE yes
        chk_field "$AUTO_INSPECTION" TARGET_RDUMP_OK yes
        chk_field "$AUTO_INSPECTION" TARGET_FOREIGN_ELF_COUNT 0
        chk_field "$AUTO_INSPECTION" TARGET_HOSTNAME ubuntu-server
        chk_field "$AUTO_INSPECTION" TARGET_OS_PRETTY 'Ubuntu 24.04 LTS'
        chk_field "$AUTO_INSPECTION" TARGET_ISSUE_UBUNTU yes
        chk_field "$AUTO_INSPECTION" TARGET_REPO_RELEASE_DESCRIPTION 'Ubuntu 24.04 LTS loong64 APT archive'
        chk_field "$AUTO_INSPECTION" TARGET_REPO_RELEASE_DESCRIPTION_NO_LOCAL yes
        chk_field "$AUTO_INSPECTION" TARGET_INTERNAL_LABEL_PATH_COUNT 0
        chk_field "$AUTO_INSPECTION" TARGET_INTERNAL_LABEL_CONTENT_COUNT 0
    fi
    add_result "DPKG_AUDIT_NOTE=offline dpkg status inspection only; no console credentials and no product test service added"

    rm -f "$normfile"
    finish_result M4C_T94_AUTO_TARGET_OK M4C_T94_AUTO_TARGET_FAIL
}

run_try_live() {
    create_target "$TRY_TARGET" || return 1
    LOG="$TRY_LOG"
    reset_result "$TRY_RESULT"
    add_result "M4C_T94_PHASE=try-live"
    add_result "iso=$ISO"
    add_result "iso_sha256=$(sha256sum "$ISO" | cut -d' ' -f1)"
    add_result "target=$TRY_TARGET"
    add_result "flag_medium=none"
    add_result "serial_input=none (default entry)"
    : > "$LOG"
    {
        echo "# T94 default GRUB entry, no flag medium, no autoinstall cmdline"
        echo "# date: $(date -Is)"
        echo "# iso: $ISO sha256=$(sha256sum "$ISO" | cut -d' ' -f1)"
        echo "# target: $TRY_TARGET"
        echo "# flag: none"
        echo "# serial input: none"
        echo
    } >> "$LOG"
    "$QEMU" -machine virt -cpu la464 -m 3G -smp 1 -accel tcg -nographic \
        -no-reboot -nic none -bios "$FW" \
        -drive "if=none,id=cd0,media=cdrom,file=$ISO,format=raw" \
        -device virtio-scsi-pci,id=scsi0 -device scsi-cd,drive=cd0,bus=scsi0.0 \
        -drive "if=none,id=hd0,file=$TRY_TARGET,format=raw" \
        -device virtio-blk-pci,drive=hd0 \
        < /dev/null >> "$LOG" 2>&1 &
    local qpid=$!
    local seen_login=0 failed=0 deadline=$((SECONDS + TIMEOUT_TARGET))
    while kill -0 "$qpid" 2>/dev/null; do
        if grep -a -q 'ubuntu-server login:' "$LOG" 2>/dev/null; then
            seen_login=1
            break
        fi
        if grep -a -q 'Kernel panic' "$LOG" 2>/dev/null; then
            failed=1
            break
        fi
        if [ "$SECONDS" -ge "$deadline" ]; then
            break
        fi
        sleep 1
    done
    [ "$seen_login" = 1 ] && sleep 5
    kill "$qpid" 2>/dev/null || true
    sleep 1
    kill -9 "$qpid" 2>/dev/null || true
    wait "$qpid" 2>/dev/null || true
    add_result "seen_login=$seen_login failed=$failed"
    add_result "log=$LOG"
    local normfile
    normfile="$(mktemp)"
    normlog "$LOG" > "$normfile"
    CHECKLOG="$normfile"
    if [ "$seen_login" = 1 ] && [ "$failed" = 0 ]; then
        add_result "CHECK_OK live boot reached login prompt"
    else
        add_result "CHECK_FAIL live boot seen_login=$seen_login failed=$failed"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi

    chk_present_re 'Booting.*Try Ubuntu Server'
    chk_line_contains 'Kernel command line:' 'systemd.unit=multi-user.target'
    chk_line_absent 'Kernel command line:' 'ubuntu.autoinstall'
    chk_present 'Run /sbin/init'
    chk_present 'Reached target multi-user.target'
    chk_present 'ubuntu-server login:'
    chk_absent 'UBUNTU_INSTALLER_'
    chk_absent 'UBUNTU_TARGET_'
    chk_absent 'Kernel panic'
    chk_absent 'Failed to start'
    chk_absent 'Failed with result'

    local size nonzero blkid_out cfg
    size="$(stat -c %s "$TRY_TARGET")"
    nonzero="$(dd if="$TRY_TARGET" bs=1M count=1 status=none | tr -d '\000' | wc -c | tr -d ' ')"
    blkid_out="$(blkid -p "$TRY_TARGET" 2>/dev/null || true)"
    add_result "TRY_TARGET_BYTES=$size"
    add_result "TRY_TARGET_FIRST_MIB_NONZERO_BYTES=$nonzero"
    add_result "TRY_TARGET_BLKID=${blkid_out:-none}"
    if [ "$size" = "2147483648" ] && [ "$nonzero" = "0" ] && [ -z "$blkid_out" ]; then
        add_result "CHECK_OK target disk untouched (no GPT/filesystem/partition data)"
    else
        add_result "CHECK_FAIL target disk was modified"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
    cfg="$REF_RELEASE_DIR/config/grub.cfg"
    if [ -f "$cfg" ]; then
        add_result "GRUB_CONFIG_TIMEOUT=$(grep -m1 '^set timeout=' "$cfg" || true)"
        add_result "GRUB_CONFIG_DEFAULT=$(grep -m1 '^set default=' "$cfg" || true)"
        add_result "GRUB_CONFIG_MENU_ENTRIES=$(grep -c '^menuentry ' "$cfg" || true)"
        first_label="$(sed -n "s/^menuentry '\([^']*\)'.*/\1/p" "$cfg" | sed -n 1p)"
        second_label="$(sed -n "s/^menuentry '\([^']*\)'.*/\1/p" "$cfg" | sed -n 2p)"
        add_result "GRUB_CONFIG_FIRST_MENU_TITLE=$first_label"
        add_result "GRUB_CONFIG_SECOND_MENU_TITLE=$second_label"
        if [ "$first_label" = "Try Ubuntu Server" ]; then
            add_result "CHECK_OK first menu title is Try Ubuntu Server"
        else
            add_result "CHECK_FAIL first menu title expected=Try Ubuntu Server got=$first_label"
            FAIL_COUNT=$((FAIL_COUNT + 1))
        fi
        if [ "$second_label" = "Install Ubuntu Server (automated)" ]; then
            add_result "CHECK_OK second menu title is Install Ubuntu Server (automated)"
        else
            add_result "CHECK_FAIL second menu title expected=Install Ubuntu Server (automated) got=$second_label"
            FAIL_COUNT=$((FAIL_COUNT + 1))
        fi
    fi
    rm -f "$normfile"
    finish_result M4C_T94_TRY_LIVE_OK M4C_T94_TRY_LIVE_FAIL
}

overall=0
case "$PHASE" in
    auto-install)
        run_auto_install || overall=1
        ;;
    auto-target)
        run_auto_target || overall=1
        ;;
    try-live)
        run_try_live || overall=1
        ;;
    all)
        run_auto_install || overall=1
        run_auto_target || overall=1
        run_try_live || overall=1
        ;;
    *)
        echo "ERROR: invalid phase: $PHASE" >&2
        exit 2
        ;;
esac
if [ "$overall" -eq 0 ]; then
    echo "M4C_T94_INSTALLER_PATHS_OK"
    exit 0
fi
echo "M4C_T94_INSTALLER_PATHS_FAIL"
exit 1
