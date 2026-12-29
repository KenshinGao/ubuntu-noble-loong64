#!/usr/bin/env bash
# M4a: boot the project-built loongarch64-efi GRUB chain under QEMU 9.1 TCG.
#
# Firmware is UEFI (EDK2 OvmfPkg/LoongArchVirt).  This test is a QEMU-only
# smoke test; it does NOT use kexec, BMC, the network or any Loongson host.
# The firmware file and ESP image are inputs, not project repository payloads.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
QEMU="${QEMU:-$REPO/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64}"
[ -x "$QEMU" ] || QEMU="${QEMU_FALLBACK:-qemu-system-loongarch64}"
FIRMWARE="${FIRMWARE:-$REPO/data/processed/m4-grub/tools/edk2-fw/usr/share/qemu-efi-loongarch64/QEMU_EFI.fd}"
ESP="${ESP:-$REPO/data/processed/m4-grub/artifacts/esp-monolithic.img}"
LOG="${LOG:-$REPO/reports/work/m4-grub-qemu-uefi.log}"
MEM="${MEM:-2G}"
TIMEOUT="${TIMEOUT:-180}"

mkdir -p "$(dirname "$LOG")"
: > "$LOG"
echo "# M4a GRUB loongarch64-efi QEMU/UEFI smoke test" | tee -a "$LOG"
echo "date: $(date -Is)" | tee -a "$LOG"
echo "qemu: $QEMU" | tee -a "$LOG"
echo "firmware: $FIRMWARE" | tee -a "$LOG"
echo "esp: $ESP" | tee -a "$LOG"
echo "timeout: ${TIMEOUT}s" | tee -a "$LOG"
echo | tee -a "$LOG"

for f in "$QEMU" "$FIRMWARE" "$ESP"; do
  if [ ! -e "$f" ]; then
    echo "ERROR: missing input: $f" | tee -a "$LOG"
    exit 2
  fi
done

# sha256sum only when available; test inputs are recorded for the report.
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum "$FIRMWARE" "$ESP" | tee -a "$LOG"
fi

QEMU_PID=""
cleanup() {
  if [ -n "${QEMU_PID:-}" ] && kill -0 "$QEMU_PID" 2>/dev/null; then
    kill "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

# -drive if=none + virtio-blk-pci is the path verified on QEMU 9.1 (the
# LoongArch virt machine has no CD-ROM and no built-in firmware; -bios loads
# EDK2 and the ESP is an ordinary raw virtio block device).
"$QEMU" \
  -machine virt \
  -cpu la464 \
  -m "$MEM" \
  -smp 1 \
  -bios "$FIRMWARE" \
  -drive "if=none,id=hd0,file=$ESP,format=raw" \
  -device virtio-blk-pci,drive=hd0 \
  -nographic -no-reboot -nic none >> "$LOG" 2>&1 &
QEMU_PID=$!

deadline=$((SECONDS + TIMEOUT))
while kill -0 "$QEMU_PID" 2>/dev/null; do
  if grep -aq "W3_INIT_DONE" "$LOG"; then
    # The W3 /init requests ACPI poweroff; give firmware a moment to exit.
    sleep 2
    if kill -0 "$QEMU_PID" 2>/dev/null; then
      kill "$QEMU_PID" 2>/dev/null || true
    fi
    break
  fi
  if [ "$SECONDS" -ge "$deadline" ]; then
    break
  fi
  sleep 1
done

if kill -0 "$QEMU_PID" 2>/dev/null; then
  kill "$QEMU_PID" 2>/dev/null || true
fi
wait "$QEMU_PID" 2>/dev/null
qemu_rc=$?
QEMU_PID=""

markers="M4_GRUB_MENU_START M4_GRUB_ROOT_SET M4_GRUB_LINUX_OK M4_GRUB_INITRD_OK M4_GRUB_BOOTING W3_INIT_START W3_SHELL_OK W3_INIT_DONE"
missing=0
for m in $markers; do
  if grep -aq "$m" "$LOG"; then
    echo "${m}_FOUND=yes" | tee -a "$LOG"
  else
    echo "${m}_FOUND=no" | tee -a "$LOG"
    missing=$((missing + 1))
  fi
done
if grep -aq "GNU GRUB  version 2.12" "$LOG"; then
  echo "GRUB_2_12_BANNER_FOUND=yes" | tee -a "$LOG"
else
  echo "GRUB_2_12_BANNER_FOUND=no" | tee -a "$LOG"
  missing=$((missing + 1))
fi
if grep -aq "EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID device path" "$LOG"; then
  echo "EFI_STUB_LOADFILE2_INITRD_FOUND=yes" | tee -a "$LOG"
else
  echo "EFI_STUB_LOADFILE2_INITRD_FOUND=no" | tee -a "$LOG"
  missing=$((missing + 1))
fi

echo "qemu_rc=$qemu_rc" | tee -a "$LOG"
if [ "$missing" -eq 0 ]; then
  echo "M4_GRUB_QEMU_OK" | tee -a "$LOG"
  exit 0
fi
echo "M4_GRUB_QEMU_FAIL missing=$missing" | tee -a "$LOG"
exit 1
