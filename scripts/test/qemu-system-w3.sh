#!/usr/bin/env bash
# Boot the W3 runtime initramfs with the cross-built Linux 6.8 loong64 kernel
# under qemu-system-loongarch64.  This is an offline VM smoke test, not hardware
# validation.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
QEMU="${QEMU:-qemu-system-loongarch64}"
KERNEL="${KERNEL:-$REPO/data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/w3-initramfs.cpio.gz}"
LOG="${QEMU_SYSTEM_LOG:-$REPO/reports/work/qemu-system-w3.log}"
MEM="${MEM:-2G}"
TIMEOUT="${TIMEOUT:-120}"

mkdir -p "$(dirname "$LOG")"
echo "# W3 qemu-system smoke test" | tee "$LOG"
echo "date: $(date -Is)" | tee -a "$LOG"
echo "qemu: $QEMU" | tee -a "$LOG"
echo "kernel: $KERNEL" | tee -a "$LOG"
echo "initramfs: $INITRAMFS" | tee -a "$LOG"
echo "timeout: ${TIMEOUT}s" | tee -a "$LOG"
echo | tee -a "$LOG"

[ -x "$(command -v "$QEMU")" ] || { echo "ERROR: $QEMU not found" | tee -a "$LOG"; exit 1; }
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
  if grep -q "W3_INIT_DONE" "$LOG"; then
    found=1
    break
  fi
  if [ "$SECONDS" -ge "$deadline" ]; then
    break
  fi
  sleep 1
done

if [ "$found" = 1 ]; then
  # Firmware-less QEMU direct boot has no ACPI poweroff, so /init halts the
  # kernel after printing W3_INIT_DONE.  Terminate the VM after capturing it.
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
if grep -q "W3_INIT_DONE" "$LOG"; then
  echo "W3_INIT_DONE_FOUND=yes" | tee -a "$LOG"
else
  echo "W3_INIT_DONE_FOUND=no" | tee -a "$LOG"
fi
if grep -q "W3_SHELL_OK" "$LOG"; then
  echo "W3_SHELL_OK_FOUND=yes" | tee -a "$LOG"
else
  echo "W3_SHELL_OK_FOUND=no" | tee -a "$LOG"
fi
exit "$rc"
