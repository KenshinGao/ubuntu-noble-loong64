#!/usr/bin/env bash
# Run the M4 B2 QEMU acceptance tests **on the Loongson openEuler test host**
# through the repo SSH/SCP helpers (scripts/test/loongson-ssh.sh / -scp.sh).
#
# NOT executed by m4-live: the m4-live remit forbids SSH/use of the Loongson
# host.  This script is for lead/QA to run the already-built artifacts on the
# test host's QEMU 9.1 TCG build.  It does not build anything, install host
# packages, use the BMC or touch the host boot path.
#
# Usage:
#   scripts/test/m4-live-qemu-host.sh [mode ...]
# Default modes: squashfs iso-direct uefi-bootdisk uefi-iso install-direct uefi-install uefi-iso-install
# Env:
#   M4_HOST_DIR   remote directory (default /home/m1-vm/m4-live)
#   M4_HOST_QEMU  remote qemu-system-loongarch64 (default /home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64)
#   M4_LIVE_OUT   local artifacts directory (default data/processed/m4-live)
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="${M4_LIVE_OUT:-$REPO/data/processed/m4-live}"
SSH="$REPO/scripts/test/loongson-ssh.sh"
SCP="$REPO/scripts/test/loongson-scp.sh"
REMOTE_DIR="${M4_HOST_DIR:-/home/m1-vm/m4-live}"
REMOTE_QEMU="${M4_HOST_QEMU:-/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64}"
FW="$REPO/data/processed/tools/firmware/qemu-efi/usr/share/qemu-efi-loongarch64/QEMU_EFI.fd"
BUNDLE="$OUT/m4-live-host-bundle.tar"
LOG="$REPO/reports/work/m4-live-qemu-host.log"
REMOTE_LOGS_TAR="$REPO/reports/work/m4-live-host-logs.tar.gz"

MODES=("$@")
[ "${#MODES[@]}" -gt 0 ] || MODES=(squashfs iso-direct uefi-bootdisk uefi-iso install-direct uefi-install uefi-iso-install)

[ -x "$SSH" ] && [ -x "$SCP" ] || { echo "ERROR: missing SSH helpers" >&2; exit 1; }
[ -f "$FW" ] || { echo "ERROR: missing test-only EDK2 firmware: $FW" >&2; exit 1; }
[ -f "$OUT/m4-live-initramfs.cpio.gz" ] || { echo "ERROR: missing live initramfs" >&2; exit 1; }

echo "building upload bundle -> $BUNDLE"
declare -a HAVE=()
for f in m4-live-initramfs.cpio.gz vmlinux-6.8.0-163 vmlinuz-6.8.0-163-generic \
         m4-live.iso m4-live-qemu-boot.img m4-live-auto.iso m4-live-qemu-boot-auto.img m4-live-isoauto.iso m4-live-qemu-boot-isoauto.img; do
    [ -f "$OUT/$f" ] && HAVE+=("$f")
done
rm -f "$BUNDLE"
tar -C "$OUT" -cf "$BUNDLE" "${HAVE[@]}"
tar -C "$REPO" -rf "$BUNDLE" scripts/test/m4-qemu-live.sh
tar -C "$(dirname "$FW")" -rf "$BUNDLE" QEMU_EFI.fd
echo "bundle bytes: $(stat -c %s "$BUNDLE") files: ${HAVE[*]} + scripts/test/m4-qemu-live.sh + QEMU_EFI.fd"

mkdir -p "$(dirname "$LOG")"
"$SSH" "mkdir -p '$REMOTE_DIR'" >> "$LOG.ssh.stderr" 2>&1
"$SCP" "$BUNDLE" "root@192.0.2.133:$REMOTE_DIR/bundle.tar" >> "$LOG.ssh.stderr" 2>&1

remote_cmd="bash -s -- '$REMOTE_DIR' '$REMOTE_QEMU' '${MODES[*]}'"
"$SSH" "$remote_cmd" > "$LOG" 2>> "$LOG.ssh.stderr" <<'EOS'
set -u
REMOTE_DIR=$1; QEMU=$2; shift 2
MODES="$*"
mkdir -p "$REMOTE_DIR/bundle" "$REMOTE_DIR/logs" "$REMOTE_DIR/logs-notes"
tar -C "$REMOTE_DIR/bundle" -xf "$REMOTE_DIR/bundle.tar"
echo "# M4 live QEMU tests on Loongson test host"
echo "date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "host_arch=$(uname -m) host_kernel=$(uname -r)"
echo "qemu=$QEMU"
"$QEMU" --version 2>&1 | head -2
echo "modes=$MODES"
fail=0
for mode in $MODES; do
    suffix=""
    [ "$mode" = "uefi-install" ] && suffix="-auto"
    [ "$mode" = "uefi-iso-install" ] && suffix="-isoauto"
    if [ ! -f "$REMOTE_DIR/bundle/m4-live-qemu-boot${suffix}.img" ]; then
        echo "M4_HOST_SKIP mode=$mode reason=missing-bootdisk"
        fail=1
        continue
    fi
    echo
    echo "########## HOST mode=$mode suffix=${suffix:-none}"
    env QEMU="$QEMU" \
        M4_LIVE_OUT="$REMOTE_DIR/bundle" \
        M4_QEMU_RUNDIR="$REMOTE_DIR/logs" \
        M4_QEMU_FW="$REMOTE_DIR/bundle/QEMU_EFI.fd" \
        M4_SUFFIX="$suffix" \
        M4_TIMEOUT_LIVE=300 M4_TIMEOUT_UEFI=300 \
        M4_TIMEOUT_INSTALL=700 M4_TIMEOUT_TARGET=300 \
        bash "$REMOTE_DIR/bundle/scripts/test/m4-qemu-live.sh" --mode "$mode" || fail=1
done
echo
echo "M4_HOST_EXIT=$fail"
tar -C "$REMOTE_DIR" -czf "$REMOTE_DIR/m4-live-host-logs.tar.gz" logs
exit 0
EOS
ssh_rc=$?
if [ -s "$LOG.ssh.stderr" ]; then
    echo "--- ssh stderr (banner/errors) ---" >> "$LOG"
    cat "$LOG.ssh.stderr" >> "$LOG"
fi
echo "ssh_rc=$ssh_rc" >> "$LOG"
"$SCP" "root@192.0.2.133:$REMOTE_DIR/m4-live-host-logs.tar.gz" "$REMOTE_LOGS_TAR" >/dev/null 2>&1 || true

if [ "$ssh_rc" = 0 ] && grep -q 'M4_HOST_EXIT=0' "$LOG" && [ -s "$REMOTE_LOGS_TAR" ]; then
    echo "M4_LIVE_QEMU_HOST_OK" | tee -a "$LOG"
    exit 0
fi
echo "M4_LIVE_QEMU_HOST_FAILED" | tee -a "$LOG"
exit 1
