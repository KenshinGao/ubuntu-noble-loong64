#!/usr/bin/env bash
# T62: boot the T60 full systemd rootfs copy carrying a signed local APT
# repository, validate apt-get update from the signed file repo, chrony
# reinstall, stock chrony (no drop-in), dpkg audit, and wrong-key rejection.
# Offline x86-host smoke; no SSH/BMC/kexec, no host packages.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
QEMU="${QEMU:-$REPO/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64}"
KERNEL="${KERNEL:-$REPO/data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m3-apt-repo-initramfs.cpio.gz}"
LOG="${M3_APT_QEMU_LOG:-$REPO/reports/work/m3-apt-repo-qemu.log}"
MEM="${MEM:-2G}"
SMP="${SMP:-1}"
TIMEOUT="${TIMEOUT:-480}"

mkdir -p "$(dirname "$LOG")"
: > "$LOG"
echo "# M2 T62 signed local APT repository from-repo QEMU TCG smoke" | tee -a "$LOG"
echo "date: $(date -Is)" | tee -a "$LOG"
echo "qemu: $QEMU" | tee -a "$LOG"
echo "kernel: $KERNEL" | tee -a "$LOG"
echo "initramfs: $INITRAMFS" | tee -a "$LOG"
echo "mem: $MEM smp: $SMP timeout: ${TIMEOUT}s" | tee -a "$LOG"
if [ -x "$QEMU" ]; then
  "$QEMU" --version | head -1 | tee -a "$LOG"
fi
echo | tee -a "$LOG"

[ -x "$QEMU" ] || { echo "ERROR: QEMU 9.1 executable not found: $QEMU" | tee -a "$LOG"; exit 1; }
[ -f "$KERNEL" ] || { echo "ERROR: kernel not found: $KERNEL" | tee -a "$LOG"; exit 1; }
[ -f "$INITRAMFS" ] || { echo "ERROR: initramfs not found: $INITRAMFS" | tee -a "$LOG"; exit 1; }

QEMU_PID=""
cleanup() {
  if [ -n "${QEMU_PID:-}" ] && kill -0 "$QEMU_PID" 2>/dev/null; then
    kill "$QEMU_PID" 2>/dev/null || true
    for _ in 1 2 3 4 5; do
      kill -0 "$QEMU_PID" 2>/dev/null || break
      sleep 1
    done
    kill -9 "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

"$QEMU" \
  -accel tcg \
  -machine virt \
  -cpu la464 \
  -m "$MEM" \
  -smp "$SMP" \
  -kernel "$KERNEL" \
  -initrd "$INITRAMFS" \
  -append "console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1 systemd.log_level=info" \
  -nographic \
  -no-reboot >> "$LOG" 2>&1 &
QEMU_PID=$!

found=0
panicked=0
deadline=$((SECONDS + TIMEOUT))
while kill -0 "$QEMU_PID" 2>/dev/null; do
  if grep -q "M3_APT_QEMU_DONE" "$LOG" 2>/dev/null; then
    found=1
    break
  fi
  if grep -q "Kernel panic" "$LOG" 2>/dev/null; then
    panicked=1
    sleep 3
    break
  fi
  if [ "$SECONDS" -ge "$deadline" ]; then
    break
  fi
  sleep 1
done

if [ "$found" = 1 ]; then
  sleep 1
  cleanup
  rc=0
else
  if kill -0 "$QEMU_PID" 2>/dev/null; then
    if [ "$SECONDS" -ge "$deadline" ]; then rc=124; else rc=1; fi
    cleanup
  else
    wait "$QEMU_PID" 2>/dev/null
    rc=$?
  fi
fi
QEMU_PID=""

echo "qemu_rc=$rc" | tee -a "$LOG"
NORMALIZED="$(mktemp)"
trap 'rm -f "$NORMALIZED"' EXIT
tr '\r' '\n' < "$LOG" \
  | sed -E $'s/\x1b\\[[0-9;?]*[ -/]*[@-~]//g' \
  | tr -d '\033' > "$NORMALIZED"

marker_line() {
  local key="$1"
  grep -a -m1 -o "${key}=[^[:cntrl:]]*" "$NORMALIZED" 2>/dev/null | head -1 | cut -d= -f2-
}
marker_present() {
  local key="$1"
  grep -a -q "${key}=" "$NORMALIZED" 2>/dev/null
}

if grep -a -q "Kernel panic" "$NORMALIZED"; then
  panicked=1
fi
panic_marker=no
[ "$panicked" = 1 ] && panic_marker=yes
echo "kernel_panic=$panic_marker" | tee -a "$LOG"

fail=0
check_eq() {
  local group="$1" key="$2" want="$3" got
  got=$(marker_line "$key")
  echo "$key=$got" | tee -a "$LOG"
  if [ "$got" != "$want" ]; then
    echo "CHECK_FAIL[$group] $key expected=$want got=$got" | tee -a "$LOG"
    fail=$((fail + 1))
  fi
}
check_nonempty() {
  local group="$1" key="$2" got
  got=$(marker_line "$key")
  echo "$key=$got" | tee -a "$LOG"
  if [ -z "$got" ]; then
    echo "CHECK_FAIL[$group] $key missing" | tee -a "$LOG"
    fail=$((fail + 1))
  fi
}
check_nonzero() {
  local group="$1" key="$2" got
  got=$(marker_line "$key")
  echo "$key=$got" | tee -a "$LOG"
  case "$got" in
    ''|0) echo "CHECK_FAIL[$group] $key expected non-zero got=$got" | tee -a "$LOG"; fail=$((fail + 1)) ;;
  esac
}
check_contains() {
  local group="$1" key="$2" needle="$3" got
  got=$(marker_line "$key")
  echo "$key=$got" | tee -a "$LOG"
  case "$got" in
    *"$needle"*) ;;
    *) echo "CHECK_FAIL[$group] $key does not contain $needle (got=$got)" | tee -a "$LOG"; fail=$((fail + 1)) ;;
  esac
}

echo "== core systemd checks ==" | tee -a "$LOG"
check_eq core M2_SYSTEMD_PID1_COMM systemd
check_eq core M2_SYSTEMD_PID1_EXE /usr/lib/systemd/systemd
check_contains core M2_SYSTEMD_VERSION 'systemd 255'
check_eq core M2_SYSTEMD_IS_SYSTEM_RUNNING running
check_eq core M2_SYSTEMD_DBUS_SOCKET yes
check_eq core M2_SYSTEMD_DBUS_SERVICE_STATE active
check_eq core M2_SYSTEMD_DBUS_SOCKET_STATE active
check_eq core M2_SYSTEMD_DBUS_PING_OK yes
check_eq core M2_SYSTEMD_UDEV_STATE active
check_eq core M2_SYSTEMD_MODULES_LOAD_STATE active
check_eq core M2_SYSTEMD_JOURNALD_STATE active
check_eq core M2_SYSTEMD_MODULES_LOAD_BINARY yes
check_eq core M2_SYSTEMD_KMOD_BINARY yes
check_eq core M2_SYSTEMD_KMOD_SERVICE_UNIT yes
check_eq core M2_SYSTEMD_KMOD_VERSION 'kmod version 31'
check_eq core M2_SYSTEMD_MESSAGEBUS_USER yes

echo "== real dpkg DB checks ==" | tee -a "$LOG"
check_eq dpkg M2_SYSTEMD_DPKG_PACKAGE_COUNT 140
check_eq dpkg M2_SYSTEMD_DPKG_INSTALLED 140
check_eq dpkg M2_SYSTEMD_DPKG_EXPECTED 140
check_eq dpkg M2_SYSTEMD_DPKG_COUNTS_OK yes
check_eq dpkg M2_SYSTEMD_DPKG_PACKAGE_LIST exact
check_eq dpkg M2_SYSTEMD_DPKG_AUDIT clean
check_eq dpkg M2_SYSTEMD_DPKG_CRC clean
check_eq dpkg M2_SYSTEMD_DPKG_SYSTEMD_VERSION 255.4-1ubuntu8.19
check_eq dpkg M2_SYSTEMD_DPKG_APT_VERSION 2.8.4ubuntu0.1
check_eq dpkg M2_SYSTEMD_DPKG_LIBPAM_RUNTIME_VERSION 1.5.3-5ubuntu5.7

echo "== chrony checks ==" | tee -a "$LOG"
check_eq chrony M2_SYSTEMD_DPKG_CHRONY_STATUS 'install ok installed'
check_eq chrony M2_SYSTEMD_DPKG_CHRONY_VERSION 4.5-1ubuntu4.2
check_eq chrony M2_SYSTEMD_DPKG_CHRONY_ACCOUNT yes
check_eq chrony M2_SYSTEMD_DPKG_CHRONY_GROUP yes
check_eq chrony M2_SYSTEMD_DPKG_CHRONY_CONFIG yes
check_eq chrony M2_SYSTEMD_DPKG_CHRONY_KEYS yes
check_eq chrony M2_SYSTEMD_DASH_NO_T55_DROPIN yes
check_eq chrony M2_SYSTEMD_DASH_NO_CHRONY_DROPINS yes
check_eq chrony M2_SYSTEMD_DASH_CHRONY_STOCK_WRAPPER yes
check_eq chrony M2_SYSTEMD_DASH_SH_OK yes
check_eq chrony M2_SYSTEMD_DPKG_CHRONY_MDWX yes
check_eq chrony M2_SYSTEMD_DPKG_CHRONY_ENABLED enabled
check_eq chrony M2_SYSTEMD_DPKG_CHRONY_BOOT_STATE active
check_eq chrony M2_SYSTEMD_DPKG_CHRONY_SERVICE_STATE active
check_eq chrony M2_SYSTEMD_DPKG_CHRONY_START_RC 0
check_eq chrony M2_SYSTEMD_DPKG_CHRONYD_PRINT_RC 0

echo "== apt checks ==" | tee -a "$LOG"
check_eq apt M2_SYSTEMD_DPKG_APT_POLICY_RC 0
check_eq apt M2_SYSTEMD_DPKG_APT_SIMULATE_RC 0
check_eq apt M2_SYSTEMD_DPKG_APT_SIMULATE_CHECK_RC 0

echo "== T60 full/UEFI package and file checks ==" | tee -a "$LOG"
for key in \
  M2_SYSTEMD_UEFI_T60_SYSTEMD_CONTAINER_PACKAGE \
  M2_SYSTEMD_UEFI_T60_SYSTEMD_BOOT_PACKAGE \
  M2_SYSTEMD_UEFI_T60_SYSTEMD_BOOT_EFI_PACKAGE \
  M2_SYSTEMD_UEFI_T60_SYSTEMD_COREDUMP_PACKAGE \
  M2_SYSTEMD_UEFI_T60_SYSTEMD_HOMED_PACKAGE \
  M2_SYSTEMD_UEFI_T60_SYSTEMD_JOURNAL_REMOTE_PACKAGE \
  M2_SYSTEMD_UEFI_T60_SYSTEMD_USERDBD_PACKAGE \
  M2_SYSTEMD_UEFI_T60_LIBNSS_MYMACHINES_PACKAGE; do
  check_eq uefi "$key" yes
done
check_eq uefi M2_SYSTEMD_UEFI_T60_SYSTEMD_BOOT_EFI_FILE yes
check_eq uefi M2_SYSTEMD_UEFI_T60_LINUX_EFI_STUB_FILE yes
check_eq uefi M2_SYSTEMD_UEFI_T60_BOOT_EFI_FILES yes
check_eq uefi M2_SYSTEMD_UEFI_T60_CONTAINER_BINS yes
check_eq uefi M2_SYSTEMD_UEFI_T60_BOOTCTL_BIN yes
# Known blocker: systemd-ukify 255.4 is built by T59 but cannot be installed
# into this rootfs because T57 has no python3/python3-pefile target runtime.
check_eq uefi M2_SYSTEMD_UEFI_T60_UKIFY_PRESENT no
check_contains uefi M2_SYSTEMD_UEFI_T60_UKIFY_BLOCKER python3

echo "== policy / constraint checks ==" | tee -a "$LOG"
check_eq policy M2_SYSTEMD_DPKG_NO_MDWX_OFF yes
check_eq policy M2_SYSTEMD_DPKG_NO_T49_CONSOLE_DROPINS yes
check_eq policy M2_SYSTEMD_DPKG_FAILED_UNIT_COUNT 0
check_eq policy M2_SYSTEMD_IS_SYSTEM_RUNNING_FINAL running

echo "== signed local APT repository / from-repo checks ==" | tee -a "$LOG"
check_eq repo M3_APT_SOURCE_SIGNED_BY yes
check_eq repo M3_APT_NO_TRUSTED_YES yes
check_eq repo M3_APT_CLOCK_SET yes
check_eq repo M3_APT_UPDATE_RC 0
check_eq repo M3_APT_UPDATE_LOCAL_INRELEASE yes
check_eq repo M3_APT_POLICY_RC 0
check_eq repo M3_APT_POLICY_LOCAL yes
check_eq repo M3_APT_REINSTALL_RC 0
check_eq repo M3_APT_REINSTALL_FETCH_LOCAL yes
check_eq repo M3_APT_REINSTALL_DPKG_SETUP yes
check_eq repo M3_APT_HISTORY_REINSTALL yes
check_eq repo M3_APT_PACKAGE_COUNT_AFTER 140
check_eq repo M3_APT_INSTALLED_AFTER 140
check_eq repo M3_APT_COUNTS_AFTER_OK yes
check_eq repo M3_APT_PACKAGE_LIST_AFTER exact
check_eq repo M3_APT_DPKG_AUDIT clean
check_eq repo M3_APT_DPKG_CRC clean
check_eq repo M3_APT_CHRONY_SERVICE_STATE active
check_eq repo M3_APT_CHRONY_ENABLED enabled
check_eq repo M3_APT_CHRONY_MDWX yes
check_eq repo M3_APT_CHRONY_STOCK_WRAPPER yes
check_eq repo M3_APT_NO_CHRONY_DROPIN yes
check_eq repo M3_APT_WRONG_KEY_REJECTED yes
check_eq repo M3_APT_WRONG_KEY_NO_PUBKEY yes
check_nonzero repo M3_APT_WRONG_KEY_RC

if grep -a -q "M2_SYSTEMD_FAILED_UNITS_BEGIN" "$NORMALIZED"; then
  echo "failed_units_summary:" | tee -a "$LOG"
  awk '/M2_SYSTEMD_FAILED_UNITS_BEGIN/{f=1;next} /M2_SYSTEMD_FAILED_UNITS_END/{f=0} f' "$NORMALIZED" \
    | tee -a "$LOG"
fi
if marker_present M2_SYSTEMD_DPKG_CHRONY_STATUS_OUT; then
  echo "chrony_status_output:" | tee -a "$LOG"
  grep -a 'M2_SYSTEMD_DPKG_CHRONY_STATUS_OUT=' "$NORMALIZED" | sed 's/^[^=]*=//' | tee -a "$LOG"
fi
if marker_present M2_SYSTEMD_DPKG_CHRONY_JOURNAL; then
  echo "chrony_journal_tail:" | tee -a "$LOG"
  grep -a 'M2_SYSTEMD_DPKG_CHRONY_JOURNAL=' "$NORMALIZED" | sed 's/^[^=]*=//' | tee -a "$LOG"
fi

echo "checks_failed=$fail" | tee -a "$LOG"
if [ "$found" = 1 ] && [ "$rc" = 0 ] && [ "$panic_marker" = no ] && [ "$fail" = 0 ]; then
  echo "M3_APT_QEMU_OK" | tee -a "$LOG"
  exit 0
fi
echo "M3_APT_QEMU_FAIL" | tee -a "$LOG"
exit 1
