#!/usr/bin/env bash
# Boot the dedicated M2 chrony staging initramfs under qemu-system-loongarch64.
# This is a local x86 build-host smoke test; final QEMU-on-Loongson-host
# validation is run by the lead from the artifacts referenced in the report.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
QEMU="${QEMU:-$REPO/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64}"
KERNEL="${KERNEL:-$REPO/data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m2-chrony-initramfs.cpio.gz}"
LOG="${QEMU_M2_CHRONY_LOG:-$REPO/reports/work/m2-chrony-qemu.log}"
MEM="${MEM:-2G}"
TIMEOUT="${TIMEOUT:-120}"

mkdir -p "$(dirname "$LOG")"
echo "# M2 chrony qemu-system test" | tee "$LOG"
echo "date: $(date -Is)" | tee -a "$LOG"
echo "qemu: $QEMU" | tee -a "$LOG"
echo "kernel: $KERNEL" | tee -a "$LOG"
echo "initramfs: $INITRAMFS" | tee -a "$LOG"
echo "timeout: ${TIMEOUT}s" | tee -a "$LOG"
echo | tee -a "$LOG"

[ -x "$QEMU" ] || { echo "ERROR: $QEMU not found" | tee -a "$LOG"; exit 1; }
[ -f "$KERNEL" ] || { echo "ERROR: kernel not found: $KERNEL" | tee -a "$LOG"; exit 1; }
[ -f "$INITRAMFS" ] || { echo "ERROR: initramfs not found: $INITRAMFS" | tee -a "$LOG"; exit 1; }

QEMU_PID=""
cleanup() {
  if [ -n "${QEMU_PID:-}" ] && kill -0 "$QEMU_PID" 2>/dev/null; then
    kill "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

"$QEMU" \
  -machine virt \
  -cpu la464 \
  -m "$MEM" \
  -smp 1 \
  -kernel "$KERNEL" \
  -initrd "$INITRAMFS" \
  -append "console=ttyS0 rdinit=/init panic=-1" \
  -nographic \
  -no-reboot >> "$LOG" 2>&1 &
QEMU_PID=$!

found=0
deadline=$((SECONDS + TIMEOUT))
while kill -0 "$QEMU_PID" 2>/dev/null; do
  if grep -q "M2_CHRONY_INIT_DONE" "$LOG"; then
    found=1
    break
  fi
  if [ "$SECONDS" -ge "$deadline" ]; then
    break
  fi
  sleep 1
done

if [ "$found" = 1 ]; then
  sleep 1
  kill "$QEMU_PID" 2>/dev/null || true
  wait "$QEMU_PID" 2>/dev/null || true
  rc=0
  echo "qemu_terminated_after_marker=yes" | tee -a "$LOG"
else
  if kill -0 "$QEMU_PID" 2>/dev/null; then
    kill "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
    rc=124
  else
    wait "$QEMU_PID" 2>/dev/null
    rc=$?
  fi
fi
QEMU_PID=""

echo "qemu_rc=$rc" | tee -a "$LOG"
CRLF_STRIPPED="$(mktemp)"
tr -d '\r' < "$LOG" > "$CRLF_STRIPPED"
all_ok=1
for m in M2_CHRONY_INIT_START M2_CHRONYD_VERSION_OK M2_CHRONYC_VERSION_OK \
         M2_CHRONYD_START_OK M2_CHRONYC_TRACKING_OK M2_CHRONYC_TRACKING_NO_DNS_OK \
         M2_CHRONYC_SOURCES_OK M2_IPROUTE2_VERSION_OK M2_CHRONY_INIT_DONE; do
  if grep -qx "$m" "$CRLF_STRIPPED"; then
    echo "${m}=yes" | tee -a "$LOG"
  else
    echo "${m}=no" | tee -a "$LOG"
    all_ok=0
  fi
done
rm -f "$CRLF_STRIPPED"
echo "M2_CHRONY_QEMU_ALL_MARKERS_OK=$all_ok" | tee -a "$LOG"
if [ "$rc" = 0 ] && [ "$all_ok" = 1 ]; then
  echo "M2_CHRONY_QEMU_OK" | tee -a "$LOG"
  exit 0
fi
echo "M2_CHRONY_QEMU_FAIL" | tee -a "$LOG"
[ "$rc" != 0 ] || rc=1
exit "$rc"
