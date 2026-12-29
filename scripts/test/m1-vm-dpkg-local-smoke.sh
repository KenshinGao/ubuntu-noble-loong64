#!/usr/bin/env bash
# Local x86-host QEMU/TCG smoke test of the M1-vm dpkg install initramfs.
#
# This is a developer smoke test only; it is not M1-vm acceptance.  The guest
# performs the dpkg installation itself.  QEMU has no ACPI poweroff with
# firmware-less direct boot, so the script terminates the VM after the
# M1_DPKG_DONE marker (and, briefly, for the init's own done marker).
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
QEMU="${QEMU:-$REPO/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64}"
KERNEL="${KERNEL:-$REPO/data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m1-vm-dpkg-initramfs.cpio.gz}"
LOG="${LOG:-$REPO/reports/work/m1-vm-dpkg-local-smoke.log}"
MEM="${MEM:-1024}"
CPU="${CPU:-la464}"
TIMEOUT="${TIMEOUT:-300}"

mkdir -p "$(dirname "$LOG")"
CR=$(printf '\r')
marker_found() {
    grep -qE "^$1${CR}?$" "$LOG" 2>/dev/null
}
{
    echo "# M1-vm dpkg install local QEMU/TCG smoke test"
    echo "started: $(date -Is)"
    echo "qemu: $QEMU"
    echo "qemu_version: $("$QEMU" --version 2>&1 | sed -n '1p')"
    echo "kernel: $KERNEL"
    echo "kernel_sha256: $(sha256sum "$KERNEL" | cut -d' ' -f1)"
    echo "initramfs: $INITRAMFS"
    echo "cpu: $CPU mem: ${MEM}M smp: 1 timeout: ${TIMEOUT}s accel: tcg"
    echo
} > "$LOG"

[ -x "$QEMU" ] || { echo "ERROR: qemu not executable: $QEMU" | tee -a "$LOG"; exit 1; }
[ -f "$KERNEL" ] || { echo "ERROR: kernel not found: $KERNEL" | tee -a "$LOG"; exit 1; }
[ -f "$INITRAMFS" ] || { echo "ERROR: initramfs not found: $INITRAMFS" | tee -a "$LOG"; exit 1; }
echo "initramfs_sha256: $(sha256sum "$INITRAMFS" | cut -d' ' -f1)" | tee -a "$LOG"
echo "initramfs_bytes: $(stat -c %s "$INITRAMFS")" | tee -a "$LOG"
echo | tee -a "$LOG"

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
    -accel tcg \
    -cpu "$CPU" \
    -m "$MEM" \
    -smp 1 \
    -kernel "$KERNEL" \
    -initrd "$INITRAMFS" \
    -append "console=ttyS0 rdinit=/init panic=-1" \
    -nographic \
    -no-reboot </dev/null >> "$LOG" 2>&1 &
QEMU_PID=$!
echo "qemu_started_pid=$QEMU_PID" | tee -a "$LOG"

found_done=0
deadline=$((SECONDS + TIMEOUT))
while kill -0 "$QEMU_PID" 2>/dev/null; do
    if marker_found M1_DPKG_DONE; then
        found_done=1
        break
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
        break
    fi
    sleep 1
done

if [ "$found_done" = 1 ]; then
    # Give /init a short grace period to print the test-script exit code and
    # its own completion marker before terminating QEMU.
    grace_deadline=$((SECONDS + 10))
    while [ "$SECONDS" -lt "$grace_deadline" ]; do
        if marker_found M1_DPKG_VM_INIT_DONE; then
            break
        fi
        kill -0 "$QEMU_PID" 2>/dev/null || break
        sleep 1
    done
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
        echo "qemu_timeout_or_still_running=yes" | tee -a "$LOG"
    else
        wait "$QEMU_PID" 2>/dev/null
        rc=$?
        echo "qemu_exit_before_marker_rc=$rc" | tee -a "$LOG"
    fi
fi
QEMU_PID=""
echo "qemu_rc=$rc" | tee -a "$LOG"
echo "finished: $(date -Is)" | tee -a "$LOG"
echo "wall_seconds=$SECONDS" | tee -a "$LOG"
echo | tee -a "$LOG"

echo "--- layer exit codes ---" | tee -a "$LOG"
grep '^M1_DPKG_LAYER_RC ' "$LOG" || true
echo "--- failed checks / layers / audit ---" | tee -a "$LOG"
grep -E '^M1_DPKG_(CHECK_FAIL|LAYER_FAILED|AUDIT_OUTPUT|FINAL_AUDIT)' "$LOG" || true
echo "--- markers ---" | tee -a "$LOG"
for marker in M1_DPKG_START M1_DPKG_PRINT_ARCHITECTURE M1_DPKG_INITIAL_DPKG_L_COUNT \
              M1_DPKG_DONE M1_DPKG_OK M1_DPKG_NOT_OK M1_DPKG_VM_INIT_START \
              M1_DPKG_VM_INIT_DONE M1_DPKG_VM_INIT_TEST_EXIT; do
    if grep -q "^${marker}" "$LOG"; then
        echo "${marker}_FOUND=yes" | tee -a "$LOG"
    else
        echo "${marker}_FOUND=no" | tee -a "$LOG"
    fi
done
grep '^M1_DPKG_FAILURES=' "$LOG" | tail -n 1 | tee -a "$LOG" || true

ok=0
if [ "$found_done" = 1 ] \
    && marker_found M1_DPKG_OK \
    && marker_found 'M1_DPKG_FAILURES=0' \
    && marker_found M1_DPKG_VM_INIT_DONE; then
    ok=1
fi
if [ "$ok" = 1 ]; then
    echo "M1_VM_DPKG_LOCAL_SMOKE_OK" | tee -a "$LOG"
    exit 0
fi
echo "M1_VM_DPKG_LOCAL_SMOKE_FAILED" | tee -a "$LOG"
exit 1
