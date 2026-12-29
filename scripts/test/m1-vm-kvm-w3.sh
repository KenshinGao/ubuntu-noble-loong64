#!/usr/bin/env bash
# M1-vm boot smoke on the Loongson openEuler host:
# run Linux 6.8 loong64 + W3 initramfs inside a dedicated QEMU 9.1 VM using
# KVM.  The host root filesystem is not modified; all files live under
# /home/m1-vm on the host.  This is a VM test, not M1-baremetal acceptance.
# Default accel is tcg: the host's 5.10 openEuler LoongArch KVM lacks the
# CPUCFG2 device-attribute interface required by QEMU 9.1 (see
# docs/work/m1-vm.md and R20).  Use ACCEL=kvm after the host/QEMU mismatch
# is resolved.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SSH="$REPO/scripts/test/loongson-ssh.sh"
QEMU_REMOTE="${QEMU_REMOTE:-/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64}"
KERNEL_REMOTE="${KERNEL_REMOTE:-/home/m1-vm/artifacts/vmlinux}"
INITRD_REMOTE="${INITRD_REMOTE:-/home/m1-vm/artifacts/w3-initramfs.cpio.gz}"
CPU="${CPU:-la464}"
ACCEL="${ACCEL:-tcg}"
MEM="${MEM:-2G}"
SMP="${SMP:-1}"
TIMEOUT="${TIMEOUT:-120}"
REMOTE_LOG="${REMOTE_LOG:-/home/m1-vm/logs/m1-vm-${ACCEL}-w3.log}"
LOG="${LOG:-$REPO/reports/work/m1-vm-${ACCEL}-w3.log}"
mkdir -p "$(dirname "$LOG")"

remote_cmd="bash -s -- '$QEMU_REMOTE' '$KERNEL_REMOTE' '$INITRD_REMOTE' '$REMOTE_LOG' '$CPU' '$ACCEL' '$MEM' '$SMP' '$TIMEOUT'"
"$SSH" "$remote_cmd" > "$LOG" 2> "$LOG.ssh.stderr" <<'EOS'
set -u
QEMU=$1; KERNEL=$2; INITRD=$3; LOG=$4; CPU=$5; ACCEL=$6; MEM=$7; SMP=$8; TIMEOUT=$9
mkdir -p "$(dirname "$LOG")"
: > "$LOG"
{
  echo "# M1-vm boot on Loongson openEuler host (dedicated VM; host root not modified)"
  echo "date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "host_kernel=$(uname -r)"
  echo "host_arch=$(uname -m)"
  echo "qemu=$QEMU"
  echo "kernel=$KERNEL"
  echo "initrd=$INITRD"
  echo "cpu=$CPU accel=$ACCEL mem=$MEM smp=$SMP timeout_s=$TIMEOUT"
  "$QEMU" --version 2>&1
  echo "qemu_sha256=$(sha256sum "$QEMU" 2>/dev/null | cut -d' ' -f1)"
  echo "kvm_device=$(ls -l /dev/kvm 2>&1)"
} > "$LOG" 2>&1
if [ ! -x "$QEMU" ]; then
  echo "ERROR: qemu not executable: $QEMU" >> "$LOG"
  cat "$LOG"; exit 1
fi
if [ ! -f "$KERNEL" ] || [ ! -f "$INITRD" ]; then
  echo "ERROR: kernel or initramfs missing" >> "$LOG"
  cat "$LOG"; exit 1
fi
"$QEMU" \
  -machine virt \
  -accel "$ACCEL" \
  -cpu "$CPU" \
  -m "$MEM" -smp "$SMP" \
  -kernel "$KERNEL" -initrd "$INITRD" \
  -append "console=ttyS0 rdinit=/init panic=-1" \
  -nographic -no-reboot >> "$LOG" 2>&1 &
pid=$!
found=0
deadline=$(( $(date +%s) + TIMEOUT ))
while kill -0 "$pid" 2>/dev/null; do
  if grep -q 'W3_INIT_DONE' "$LOG" 2>/dev/null; then found=1; break; fi
  if [ "$(date +%s)" -ge "$deadline" ]; then break; fi
  sleep 1
done
if [ "$found" = 1 ]; then
  sleep 1
  kill "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null
  echo "qemu_terminated_after_marker=yes" >> "$LOG"
else
  if kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
    echo "qemu_timeout_or_still_running=yes" >> "$LOG"
  else
    wait "$pid" 2>/dev/null; rc=$?
    echo "qemu_exit_before_marker_rc=$rc" >> "$LOG"
  fi
fi
echo "W3_INIT_START_FOUND=$(grep -q W3_INIT_START "$LOG" && echo yes || echo no)" >> "$LOG"
echo "W3_SHELL_OK_FOUND=$(grep -q W3_SHELL_OK "$LOG" && echo yes || echo no)" >> "$LOG"
echo "W3_INIT_DONE_FOUND=$(grep -q W3_INIT_DONE "$LOG" && echo yes || echo no)" >> "$LOG"
cat "$LOG"
EOS
ssh_rc=$?
if [ -s "$LOG.ssh.stderr" ]; then
  echo "--- ssh stderr (banner/errors) ---" >> "$LOG"
  cat "$LOG.ssh.stderr" >> "$LOG"
fi
echo "ssh_rc=$ssh_rc" | tee -a "$LOG"
if grep -q '^W3_INIT_DONE_FOUND=yes' "$LOG" && grep -q '^W3_INIT_START_FOUND=yes' "$LOG" && grep -q '^W3_SHELL_OK_FOUND=yes' "$LOG"; then
  echo "M1_VM_${ACCEL^^}_W3_OK" | tee -a "$LOG"
  exit 0
fi
echo "M1_VM_${ACCEL^^}_W3_FAILED" | tee -a "$LOG"
[ "$ssh_rc" -ne 0 ] && exit "$ssh_rc"
exit 1
