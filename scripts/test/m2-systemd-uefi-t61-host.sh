#!/usr/bin/env bash
# T61 host QEMU runner: upload the new T61 UEFI artifacts + EDK2 source-test
# firmware + the T61 QEMU harness to the Loongson openEuler test host and run
# the same UEFI boot tests under the host's QEMU 9.1 TCG build.
#
# NOT executed by m4-live (no SSH/host use in this remit).  For lead/QA.
# The host has no xorriso/mtools/edk2; nothing is built there — artifacts are
# built on the x86 workspace and uploaded.
#
# Usage:
#   scripts/test/m2-systemd-uefi-t61-host.sh [mode ...]
# Default modes: grub-esp grub-iso
# Optional mode:  systemd-boot-esp (known local failure: initrd overlap; run to
#                 confirm the same blocker on the test host)
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="${T61_OUT:-$REPO/data/processed/m2-systemd-uefi-t61}"
SSH="$REPO/scripts/test/loongson-ssh.sh"
SCP="$REPO/scripts/test/loongson-scp.sh"
REMOTE_DIR="${T61_HOST_DIR:-/home/m1-vm/m2-systemd-uefi-t61}"
REMOTE_QEMU="${T61_HOST_QEMU:-/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64}"
FIRMWARE="${T61_FIRMWARE:-$REPO/data/processed/m4-grub/firmware-built/QEMU_EFI.fd}"
BUNDLE="$OUT/m2-systemd-uefi-t61-host-bundle.tar.gz"
LOG="$REPO/reports/work/m2-systemd-uefi-t61-host.log"
REMOTE_LOGS_TAR="$REPO/reports/work/m2-systemd-uefi-t61-host-logs.tar.gz"

MODES=("$@")
[ "${#MODES[@]}" -gt 0 ] || MODES=(grub-esp grub-iso)

[ -x "$SSH" ] && [ -x "$SCP" ] || { echo "ERROR: missing SSH helpers" >&2; exit 1; }
[ -f "$FIRMWARE" ] || { echo "ERROR: missing firmware fixture: $FIRMWARE" >&2; exit 1; }
for f in grub-esp.img grub-iso.iso systemd-boot-esp.img; do
    [ -f "$OUT/$f" ] || { echo "ERROR: missing artifact: $OUT/$f" >&2; exit 1; }
done

echo "building upload bundle -> $BUNDLE"
rm -f "$BUNDLE"
tar -czf "$BUNDLE" \
    -C "$OUT" grub-esp.img grub-iso.iso systemd-boot-esp.img boot EFI \
        m2-systemd-uefi-t61.env \
    -C "$REPO" scripts/test/m2-systemd-uefi-t61-qemu.sh \
    -C "$(dirname "$FIRMWARE")" QEMU_EFI.fd
echo "bundle bytes: $(stat -c %s "$BUNDLE")"

mkdir -p "$(dirname "$LOG")"
"$SSH" "mkdir -p '$REMOTE_DIR'" > "$LOG.ssh.stderr" 2>&1
"$SCP" "$BUNDLE" "root@192.0.2.133:$REMOTE_DIR/bundle.tar.gz" > "$LOG.ssh.stderr" 2>&1

remote_cmd="bash -s -- '$REMOTE_DIR' '$REMOTE_QEMU' '${MODES[*]}'"
"$SSH" "$remote_cmd" > "$LOG" 2>> "$LOG.ssh.stderr" <<'EOS'
set -u
REMOTE_DIR=$1; QEMU=$2; shift 2
MODES="$*"
mkdir -p "$REMOTE_DIR/bundle" "$REMOTE_DIR/logs"
tar -xzf "$REMOTE_DIR/bundle.tar.gz" -C "$REMOTE_DIR/bundle"
echo "# T61 UEFI systemd boot on Loongson test host"
echo "date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "host_arch=$(uname -m) host_kernel=$(uname -r)"
echo "qemu=$QEMU"
"$QEMU" --version 2>&1 | head -2
echo "modes=$MODES"
fail=0
for mode in $MODES; do
    echo
    echo "########## HOST mode=$mode"
    env QEMU="$QEMU" \
        T61_OUT="$REMOTE_DIR/bundle" \
        T61_FIRMWARE="$REMOTE_DIR/bundle/QEMU_EFI.fd" \
        T61_QEMU_LOG="$REMOTE_DIR/logs/m2-systemd-uefi-t61-$mode.log" \
        T61_QEMU_RESULT="$REMOTE_DIR/logs/m2-systemd-uefi-t61-$mode-result.txt" \
        TIMEOUT=1200 \
        bash "$REMOTE_DIR/bundle/scripts/test/m2-systemd-uefi-t61-qemu.sh" --mode "$mode" || fail=1
done
echo
echo "M2_SYSTEMD_UEFI_T61_HOST_EXIT=$fail"
tar -C "$REMOTE_DIR" -czf "$REMOTE_DIR/m2-systemd-uefi-t61-host-logs.tar.gz" logs
exit 0
EOS
ssh_rc=$?
if [ -s "$LOG.ssh.stderr" ]; then
    echo "--- ssh stderr (banner/errors) ---" >> "$LOG"
    cat "$LOG.ssh.stderr" >> "$LOG"
fi
echo "ssh_rc=$ssh_rc" >> "$LOG"
"$SCP" "root@192.0.2.133:$REMOTE_DIR/m2-systemd-uefi-t61-host-logs.tar.gz" "$REMOTE_LOGS_TAR" >/dev/null 2>&1 || true

if [ "$ssh_rc" = 0 ] && grep -q 'M2_SYSTEMD_UEFI_T61_HOST_EXIT=0' "$LOG" && [ -s "$REMOTE_LOGS_TAR" ]; then
    echo "M2_SYSTEMD_UEFI_T61_HOST_OK" | tee -a "$LOG"
    exit 0
fi
echo "M2_SYSTEMD_UEFI_T61_HOST_FAILED" | tee -a "$LOG"
exit 1
