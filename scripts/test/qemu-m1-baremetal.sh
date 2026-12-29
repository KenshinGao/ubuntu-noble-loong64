#!/usr/bin/env bash
# Local QEMU (TCG) validation of the M1-baremetal initramfs and its result-file
# mechanism.  This only proves the initramfs logic; the physical-machine test is
# done separately by kexec on the Loongson host.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
QEMU="${QEMU:-$REPO/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64}"
KERNEL="${KERNEL:-$REPO/data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m1-baremetal-initramfs.cpio.gz}"
RESULT_IMG="${RESULT_IMG:-$REPO/data/processed/m1-baremetal-result.img}"
LOG="${M1_BAREMETAL_QEMU_LOG:-$REPO/reports/work/m1-baremetal-qemu.log}"
RESULT_TXT="${M1_BAREMETAL_QEMU_RESULT:-$REPO/reports/work/m1-baremetal-qemu-result.txt}"
MEM="${MEM:-2G}"
TIMEOUT="${TIMEOUT:-240}"

for f in "$KERNEL" "$INITRAMFS"; do
    [ -f "$f" ] || { echo "ERROR: missing $f" >&2; exit 1; }
done
[ -x "$QEMU" ] || { echo "ERROR: QEMU not executable: $QEMU" >&2; exit 1; }
command -v truncate >/dev/null || { echo "ERROR: truncate not found" >&2; exit 1; }
command -v mkfs.ext4 >/dev/null || { echo "ERROR: mkfs.ext4 not found" >&2; exit 1; }
DEBUGFS="$(command -v debugfs || true)"
[ -n "$DEBUGFS" ] || { echo "ERROR: debugfs not found" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$RESULT_TXT")"
echo "# M1-baremetal local QEMU test" | tee "$LOG"
echo "date: $(date -Is)" | tee -a "$LOG"
echo "qemu: $QEMU" | tee -a "$LOG"
echo "kernel: $KERNEL" | tee -a "$LOG"
echo "initramfs: $INITRAMFS" | tee -a "$LOG"
echo "result_img: $RESULT_IMG" | tee -a "$LOG"
echo "timeout: ${TIMEOUT}s" | tee -a "$LOG"

rm -f "$RESULT_IMG"
truncate -s 64M "$RESULT_IMG"
mkfs.ext4 -q -F "$RESULT_IMG"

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
  -accel tcg \
  -m "$MEM" \
  -smp 1 \
  -kernel "$KERNEL" \
  -initrd "$INITRAMFS" \
  -append "console=ttyS0 rdinit=/m1-baremetal-init panic=10 m1.result_dev=/dev/vda" \
  -nographic \
  -no-reboot \
  -drive "file=$RESULT_IMG,format=raw,if=virtio" >> "$LOG" 2>&1 &
QEMU_PID=$!

deadline=$((SECONDS + TIMEOUT))
while [ "$SECONDS" -lt "$deadline" ]; do
    if grep -q "M1_BAREMETAL_DONE" "$LOG" 2>/dev/null; then
        break
    fi
    if ! kill -0 "$QEMU_PID" 2>/dev/null; then
        break
    fi
    sleep 1
done

if kill -0 "$QEMU_PID" 2>/dev/null; then
    # Give the init a moment to finish writing/rebooting after DONE.
    sleep 2
    kill "$QEMU_PID" 2>/dev/null || true
fi
wait "$QEMU_PID" 2>/dev/null
QEMU_RC=$?
QEMU_PID=""

if [ -n "$DEBUGFS" ] && [ -f "$RESULT_IMG" ]; then
    "$DEBUGFS" -R "cat m1-baremetal-result.txt" "$RESULT_IMG" > "$RESULT_TXT" 2>/dev/null || true
fi

ok=1
for m in M1_BAREMETAL_DONE; do
    grep -q "$m" "$LOG" 2>/dev/null || ok=0
done
for m in M1_BAREMETAL_SHELL_OK M1_BAREMETAL_GCC_OK M1_BAREMETAL_DONE "hello from M1 baremetal native gcc"; do
    grep -q "$m" "$RESULT_TXT" 2>/dev/null || ok=0
done

echo "qemu_rc=$QEMU_RC" | tee -a "$LOG"
echo "M1_BAREMETAL_RESULT_TXT=$RESULT_TXT" | tee -a "$LOG"
if [ "$ok" = 1 ]; then
    echo "M1_BAREMETAL_QEMU_OK" | tee -a "$LOG"
    exit 0
fi
echo "M1_BAREMETAL_QEMU_FAIL" | tee -a "$LOG"
exit 1
