#!/usr/bin/env bash
# T49: boot the dedicated systemd staging initramfs under local QEMU 9.1 TCG.
# This is an offline x86-host TCG smoke test; it does not use the Loongson
# host, BMC, kexec, or any host package installation.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
QEMU="${QEMU:-$REPO/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64}"
KERNEL="${KERNEL:-$REPO/data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m2-systemd-initramfs.cpio.gz}"
LOG="${M2_SYSTEMD_QEMU_LOG:-$REPO/reports/work/m2-systemd-qemu.log}"
MEM="${MEM:-2G}"
SMP="${SMP:-1}"
TIMEOUT="${TIMEOUT:-420}"

mkdir -p "$(dirname "$LOG")"
: > "$LOG"
echo "# M2 T49 systemd QEMU TCG smoke" | tee -a "$LOG"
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
  if grep -q "M2_SYSTEMD_QEMU_DONE" "$LOG" 2>/dev/null; then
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
# Split CR progress lines and strip ANSI CSI/ESC sequences so markers can be
# parsed even when systemd status output or a getty prompt shares the line.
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

for key in M2_SYSTEMD_PID1_COMM M2_SYSTEMD_PID1_EXE M2_SYSTEMD_VERSION \
           M2_SYSTEMD_IS_SYSTEM_RUNNING M2_SYSTEMD_DBUS_SOCKET \
           M2_SYSTEMD_DBUS_SERVICE_STATE M2_SYSTEMD_DBUS_SOCKET_STATE \
           M2_SYSTEMD_UDEV_STATE M2_SYSTEMD_MODULES_LOAD_STATE \
           M2_SYSTEMD_KMOD_STATIC_NODES_STATE M2_SYSTEMD_JOURNALD_STATE \
           M2_SYSTEMD_SYSUSERS_STATE M2_SYSTEMD_TMPFILES_STATE \
           M2_SYSTEMD_MODULES_LOAD_BINARY M2_SYSTEMD_KMOD_BINARY \
           M2_SYSTEMD_KMOD_SERVICE_UNIT M2_SYSTEMD_KMOD_VERSION \
           M2_SYSTEMD_MESSAGEBUS_USER M2_SYSTEMD_DBUS_PING_OK \
           M2_SYSTEMD_DBUS_ID; do
  if marker_present "$key"; then
    echo "$key=$(marker_line "$key")" | tee -a "$LOG"
  else
    echo "${key}_MISSING=yes" | tee -a "$LOG"
  fi
done

# Extract failed-unit block (if emitted by the smoke script) for the report.
if grep -a -q "M2_SYSTEMD_FAILED_UNITS_BEGIN" "$NORMALIZED"; then
  echo "failed_units_summary:" | tee -a "$LOG"
  awk '/M2_SYSTEMD_FAILED_UNITS_BEGIN/{f=1;next} /M2_SYSTEMD_FAILED_UNITS_END/{f=0} f' "$NORMALIZED" \
    | tee -a "$LOG"
fi

core_ok=1
for key in M2_SYSTEMD_QEMU_SMOKE_START M2_SYSTEMD_QEMU_DONE; do
  if ! grep -a -q "${key}" "$NORMALIZED"; then
    echo "${key}_FOUND=no" | tee -a "$LOG"
    core_ok=0
  else
    echo "${key}_FOUND=yes" | tee -a "$LOG"
  fi
done
[ "$(marker_line M2_SYSTEMD_PID1_COMM)" = "systemd" ] || core_ok=0
[ -n "$(marker_line M2_SYSTEMD_VERSION)" ] || core_ok=0
[ "$panic_marker" = "no" ] || core_ok=0

dbus_ok=1
[ "$(marker_line M2_SYSTEMD_DBUS_SOCKET)" = "yes" ] || dbus_ok=0
[ "$(marker_line M2_SYSTEMD_DBUS_PING_OK)" = "yes" ] || dbus_ok=0

kmod_ok=1
[ "$(marker_line M2_SYSTEMD_MODULES_LOAD_BINARY)" = "yes" ] || kmod_ok=0
[ "$(marker_line M2_SYSTEMD_KMOD_BINARY)" = "yes" ] || kmod_ok=0
[ "$(marker_line M2_SYSTEMD_KMOD_SERVICE_UNIT)" = "yes" ] || kmod_ok=0

echo "core_markers_ok=$core_ok" | tee -a "$LOG"
echo "dbus_markers_ok=$dbus_ok" | tee -a "$LOG"
echo "kmod_markers_ok=$kmod_ok" | tee -a "$LOG"

if [ "$found" = 1 ] && [ "$rc" = 0 ] && [ "$core_ok" = 1 ] && [ "$dbus_ok" = 1 ] && [ "$kmod_ok" = 1 ]; then
  echo "M2_SYSTEMD_QEMU_OK" | tee -a "$LOG"
  exit 0
fi

if [ "$core_ok" = 1 ]; then
  echo "M2_SYSTEMD_QEMU_PARTIAL" | tee -a "$LOG"
else
  echo "M2_SYSTEMD_QEMU_FAIL" | tee -a "$LOG"
fi
exit 1
