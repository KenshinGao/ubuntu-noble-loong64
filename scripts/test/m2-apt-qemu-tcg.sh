#!/usr/bin/env bash
# Local QEMU 9.1 / TCG verification of the installed M2 apt/gpgv rootfs
# initramfs.  The guest verifies its real dpkg database and the apt/gpgv
# closure; it does not install packages again.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
QEMU="${QEMU:-$REPO/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64}"
KERNEL="${KERNEL:-$REPO/data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m2-apt-initramfs.cpio.gz}"
LOG="${LOG:-$REPO/reports/work/m2-apt-qemu-tcg.log}"
MEM="${MEM:-1024}"
CPU="${CPU:-la464}"
TIMEOUT="${TIMEOUT:-300}"

mkdir -p "$(dirname "$LOG")"
CR=$(printf '\r')
marker_found() {
    grep -qE "^$1${CR}?$" "$LOG" 2>/dev/null
}

{
    echo "# M2 apt/gpgv installed-rootfs QEMU 9.1 TCG verification"
    echo "started: $(date -Is)"
    echo "qemu: $QEMU"
    echo "qemu_version: $("$QEMU" --version 2>&1 | sed -n '1p')"
    echo "kernel: $KERNEL"
    echo "kernel_sha256: $(sha256sum "$KERNEL" | cut -d' ' -f1)"
    echo "initramfs: $INITRAMFS"
    echo "initramfs_sha256: $(sha256sum "$INITRAMFS" | cut -d' ' -f1)"
    echo "initramfs_bytes: $(stat -c %s "$INITRAMFS")"
    echo "cpu: $CPU mem: ${MEM}M smp: 1 timeout: ${TIMEOUT}s accel: tcg"
    echo
} > "$LOG"

[ -x "$QEMU" ] || { echo "ERROR: qemu not executable: $QEMU" | tee -a "$LOG"; exit 1; }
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
    if marker_found M2_APT_VM_INIT_DONE; then
        found_done=1
        break
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
        break
    fi
    sleep 1
done

if [ "$found_done" = 1 ]; then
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

echo "--- verification summary (CR stripped) ---" | tee -a "$LOG"
grep -a -E '^M2_APT_(VM_INIT_START|VERIFY_START|VERSION_|VERIFY_FAILURES=|VERIFY_OK|VERIFY_FAILED|VERIFY_DONE|VM_INIT_TEST_EXIT=|VM_INIT_DONE|CHECK_OK|CHECK_FAIL|LAYER_START|LAYER_RC|LAYER_INSTALLED|LAYER_AUDIT_CLEAN|LAYER_AUDIT_OUTPUT|LAYER_AUDIT_RC|PAM_COMMON_PRESENT|NOLOGIN_PRESENT|LOGGER_PRESENT|EXPECTED_PACKAGES=|INSTALLED_PACKAGES=|PACKAGE_CHECKED=|FRESH_)' "$LOG" \
    | tr -d '\r' | tee -a "$LOG" || true
echo "--- marker presence ---" | tee -a "$LOG"
for marker in M2_APT_VM_INIT_START M2_APT_VERIFY_START M2_APT_VERIFY_DONE \
              M2_APT_VERIFY_OK M2_APT_VERIFY_FAILED M2_APT_VM_INIT_DONE; do
    if marker_found "$marker"; then
        echo "${marker}_FOUND=yes" | tee -a "$LOG"
    else
        echo "${marker}_FOUND=no" | tee -a "$LOG"
    fi
done

ok=0
if [ "$found_done" = 1 ] \
    && marker_found M2_APT_VERIFY_OK \
    && marker_found M2_APT_VM_INIT_DONE \
    && marker_found 'M2_APT_VM_INIT_TEST_EXIT=0'; then
    ok=1
fi
if [ "$ok" = 1 ]; then
    echo "M2_APT_QEMU_TCG_OK" | tee -a "$LOG"
    exit 0
fi
echo "M2_APT_QEMU_TCG_FAILED" | tee -a "$LOG"
exit 1
