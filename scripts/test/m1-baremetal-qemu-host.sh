#!/usr/bin/env bash
# Run the M1-baremetal initramfs under QEMU 9.1 TCG **on the Loongson test
# machine** (not on the x86 build host).  This is QEMU validation only: it does
# not execute kexec, modify the host boot path, or use BMC.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SSH="$REPO/scripts/test/loongson-ssh.sh"
SCP="$REPO/scripts/test/loongson-scp.sh"
QEMU_REMOTE="${QEMU_REMOTE:-/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64}"
KERNEL_REMOTE="${KERNEL_REMOTE:-/home/m1-vm/artifacts/vmlinux}"
INITRD_REMOTE="${INITRD_REMOTE:-/home/m1-vm/artifacts/m1-baremetal-initramfs.cpio.gz}"
RESULT_IMG_REMOTE="${RESULT_IMG_REMOTE:-/home/m1-vm/m1-baremetal-result-qemu.img}"
REMOTE_LOG="${REMOTE_LOG:-/home/m1-vm/logs/m1-baremetal-qemu-host.log}"
REMOTE_RESULT="${REMOTE_RESULT:-/home/m1-vm/logs/m1-baremetal-qemu-host-result.txt}"
CPU="${CPU:-la464}"
ACCEL="${ACCEL:-tcg}"
MEM="${MEM:-2G}"
SMP="${SMP:-1}"
TIMEOUT="${TIMEOUT:-240}"
LOG="${LOG:-$REPO/reports/work/m1-baremetal-qemu-host.log}"
LOCAL_RESULT="${LOCAL_RESULT:-$REPO/reports/work/m1-baremetal-qemu-host-result.txt}"

mkdir -p "$(dirname "$LOG")" "$(dirname "$LOCAL_RESULT")"
rm -f "$LOCAL_RESULT" "$LOG.ssh.stderr"

remote_cmd="bash -s -- '$QEMU_REMOTE' '$KERNEL_REMOTE' '$INITRD_REMOTE' '$RESULT_IMG_REMOTE' '$REMOTE_LOG' '$REMOTE_RESULT' '$CPU' '$ACCEL' '$MEM' '$SMP' '$TIMEOUT'"
"$SSH" "$remote_cmd" > "$LOG" 2> "$LOG.ssh.stderr" <<'EOS'
set -u
QEMU=$1; KERNEL=$2; INITRD=$3; RESULT_IMG=$4; LOG=$5; RESULT=$6
CPU=$7; ACCEL=$8; MEM=$9; SMP=${10}; TIMEOUT=${11}
mkdir -p "$(dirname "$LOG")" "$(dirname "$RESULT")"
: > "$LOG"; rm -f "$RESULT" "$RESULT_IMG"
{
  echo "# M1-baremetal initramfs on Loongson QEMU 9.1 (TCG; no BMC, no kexec)"
  echo "date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "host_kernel=$(uname -r)"
  echo "host_arch=$(uname -m)"
  echo "qemu=$QEMU"
  echo "kernel=$KERNEL"
  echo "initrd=$INITRD"
  echo "result_img=$RESULT_IMG"
  echo "cpu=$CPU accel=$ACCEL mem=$MEM smp=$SMP timeout_s=$TIMEOUT"
  "$QEMU" --version 2>&1 | head -2
  echo "initrd_sha256=$(sha256sum "$INITRD" 2>/dev/null | cut -d' ' -f1)"
  echo "kernel_sha256=$(sha256sum "$KERNEL" 2>/dev/null | cut -d' ' -f1)"
} > "$LOG" 2>&1

if [ ! -x "$QEMU" ] || [ ! -f "$KERNEL" ] || [ ! -f "$INITRD" ]; then
  echo "ERROR: missing QEMU/kernel/initrd" >> "$LOG"
  cat "$LOG"
  exit 1
fi
if ! command -v mkfs.ext4 >/dev/null || ! command -v debugfs >/dev/null; then
  echo "ERROR: mkfs.ext4 or debugfs missing on host" >> "$LOG"
  cat "$LOG"
  exit 1
fi

truncate -s 64M "$RESULT_IMG" || exit 1
mkfs.ext4 -q -F "$RESULT_IMG" >> "$LOG" 2>&1 || exit 1

"$QEMU" \
  -machine virt \
  -accel "$ACCEL" \
  -cpu "$CPU" \
  -m "$MEM" -smp "$SMP" \
  -kernel "$KERNEL" -initrd "$INITRD" \
  -append "console=ttyS0 rdinit=/m1-baremetal-init panic=10 m1.result_dev=/dev/vda" \
  -nographic -no-reboot \
  -drive "file=$RESULT_IMG,format=raw,if=virtio" >> "$LOG" 2>&1 &
pid=$!
found=0
deadline=$(( $(date +%s) + TIMEOUT ))
while kill -0 "$pid" 2>/dev/null; do
  if grep -q 'M1_BAREMETAL_DONE' "$LOG" 2>/dev/null; then found=1; break; fi
  if [ "$(date +%s)" -ge "$deadline" ]; then break; fi
  sleep 1
done
if [ "$found" = 1 ]; then
  sleep 2
  kill "$pid" 2>/dev/null || true
fi
if kill -0 "$pid" 2>/dev/null; then
  kill "$pid" 2>/dev/null || true
fi
wait "$pid" 2>/dev/null
qrc=$?
echo "qemu_exit_rc=$qrc marker_found=$found" >> "$LOG"
if [ -f "$RESULT_IMG" ]; then
  /sbin/debugfs -R "cat m1-baremetal-result.txt" "$RESULT_IMG" > "$RESULT" 2>/dev/null || true
fi
echo "M1_BAREMETAL_DONE_FOUND=$(grep -q M1_BAREMETAL_DONE "$LOG" && echo yes || echo no)" >> "$LOG"
echo "M1_BAREMETAL_GCC_OK_FOUND=$(grep -q M1_BAREMETAL_GCC_OK "$RESULT" 2>/dev/null && echo yes || echo no)" >> "$LOG"
echo "M1_BAREMETAL_RESULT_BYTES=$(wc -c < "$RESULT" 2>/dev/null || echo 0)" >> "$LOG"
cat "$LOG"
EOS
ssh_rc=$?
if [ -s "$LOG.ssh.stderr" ]; then
  echo "--- ssh stderr (banner/errors) ---" >> "$LOG"
  cat "$LOG.ssh.stderr" >> "$LOG"
fi
echo "ssh_rc=$ssh_rc" >> "$LOG"

"$SCP" "root@192.0.2.133:$REMOTE_RESULT" "$LOCAL_RESULT" >/dev/null 2>&1 || true
ok=1
grep -q 'M1_BAREMETAL_DONE_FOUND=yes' "$LOG" || ok=0
grep -q 'M1_BAREMETAL_GCC_OK_FOUND=yes' "$LOG" || ok=0
grep -q 'M1_BAREMETAL_GCC_OK' "$LOCAL_RESULT" 2>/dev/null || ok=0
grep -q 'hello from M1 baremetal native gcc' "$LOCAL_RESULT" 2>/dev/null || ok=0
if [ "$ok" = 1 ] && [ "$ssh_rc" = 0 ]; then
  echo "M1_BAREMETAL_QEMU_HOST_OK" | tee -a "$LOG"
  exit 0
fi
echo "M1_BAREMETAL_QEMU_HOST_FAILED" | tee -a "$LOG"
exit 1
