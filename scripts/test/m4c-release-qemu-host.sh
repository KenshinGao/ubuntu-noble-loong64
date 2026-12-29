#!/usr/bin/env bash
# Upload the attempt-5 final release artifacts to the Loongson openEuler test
# host and run the UEFI install + target reboot verification there.  NOT executed by
# the release work; lead/QA runs it.  No host package installs, BMC or host
# boot-path changes.
#
# Usage: scripts/test/m4c-release-qemu-host.sh
# Env: M4C_HOST_DIR (default /home/m1-vm/m4c-release-attempt5)
#      M4C_HOST_QEMU (default /home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64)
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="${M4C_RELEASE_DIR:-$REPO/data/processed/release-final/ubuntu-24.04-live-server-loong64}"
SSH="$REPO/scripts/test/loongson-ssh.sh"
SCP="$REPO/scripts/test/loongson-scp.sh"
REMOTE_DIR="${M4C_HOST_DIR:-/home/m1-vm/m4c-release-attempt5}"
REMOTE_QEMU="${M4C_HOST_QEMU:-/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64}"
FW="${M4C_FIRMWARE:-$REPO/data/processed/m4-grub/firmware-built/QEMU_EFI.fd}"
MANIFEST="$REPO/reports/work/m4c-release-artifacts.sha256"
HOST_MANIFEST="$REPO/reports/work/m4c-release-host-artifacts.sha256"
BUNDLE="${M4C_HOST_BUNDLE:-$REPO/reports/work/m4c-release-host-bundle-attempt5.tar.gz}"
LOG="$REPO/reports/work/m4c-release-host-attempt5.log"
STDERR="$LOG.ssh.stderr"
REMOTE_LOGS_TAR="$REPO/reports/work/m4c-release-host-logs-attempt5.tar.gz"
REF_STAGE="$REPO/reports/work/.m4c-host-ref"

[ -x "$SSH" ] && [ -x "$SCP" ] || { echo "ERROR: missing SSH helpers" >&2; exit 1; }
[ -f "$FW" ] || { echo "ERROR: missing firmware fixture: $FW" >&2; exit 1; }
[ -f "$MANIFEST" ] || { echo "ERROR: missing artifact manifest: $MANIFEST" >&2; exit 1; }
[ -f "$HOST_MANIFEST" ] || { echo "ERROR: missing host bundle manifest: $HOST_MANIFEST" >&2; exit 1; }
for f in \
    ubuntu-24.04-live-server-loong64.iso \
    ubuntu-24.04-live-server-loong64.esp.img \
    ubuntu-24.04-live-server-loong64.initrd \
    ubuntu-24.04-live-server-loong64-target-esp.img \
    test/ubuntu-autoinstall-flag.img; do
    [ -f "$OUT/$f" ] || { echo "ERROR: missing final artifact: $OUT/$f" >&2; exit 1; }
done

cleanup_ref() { rm -rf -- "$REF_STAGE"; }
trap cleanup_ref EXIT
rm -rf -- "$REF_STAGE"
for f in \
    rootfs/var/lib/dpkg/status \
    rootfs/usr/bin/locale-check \
    rootfs/var/lib/ubuntu-apt/repo/dists/noble/InRelease \
    rootfs/var/lib/ubuntu-apt/repo/dists/noble/main/binary-loong64/Packages \
    rootfs/var/lib/ubuntu-apt/repo/pool/main/b/base-files/base-files_13ubuntu10_loong64.deb \
    rootfs/usr/share/keyrings/ubuntu-noble-loong64-archive-keyring.gpg \
    config/grub.cfg; do
    [ -f "$OUT/$f" ] || { echo "ERROR: missing reference file: $OUT/$f" >&2; exit 1; }
    mkdir -p "$REF_STAGE/$(dirname "$f")"
    cp -a "$OUT/$f" "$REF_STAGE/$f"
done

echo "building upload bundle -> $BUNDLE"
rm -f "$BUNDLE"
tar -czf "$BUNDLE" \
    -C "$OUT" \
        ubuntu-24.04-live-server-loong64.iso \
        ubuntu-24.04-live-server-loong64.esp.img \
        ubuntu-24.04-live-server-loong64.initrd \
        ubuntu-24.04-live-server-loong64-target-esp.img \
        test/ubuntu-autoinstall-flag.img \
    -C "$REPO" scripts/test/m4c-release-qemu.sh \
        scripts/test/m4c-release-attempt5-installer-paths-qemu.sh \
        scripts/test/m4c-release-attempt5-target-inspect.sh \
    -C "$(dirname "$FW")" QEMU_EFI.fd \
    -C "$(dirname "$MANIFEST")" m4c-release-artifacts.sha256 \
    -C "$(dirname "$HOST_MANIFEST")" m4c-release-host-artifacts.sha256 \
    -C "$REPO/reports/work" .m4c-host-ref
echo "bundle bytes: $(stat -c %s "$BUNDLE")"

: > "$STDERR"
"$SSH" "mkdir -p '$REMOTE_DIR'" >> "$STDERR" 2>&1
"$SCP" "$BUNDLE" "root@192.0.2.133:$REMOTE_DIR/bundle.tar.gz" >> "$STDERR" 2>&1

remote_cmd="bash -s -- '$REMOTE_DIR' '$REMOTE_QEMU'"
"$SSH" "$remote_cmd" > "$LOG" 2>> "$STDERR" <<'EOS'
set -u
REMOTE_DIR=$1; QEMU=$2
B="$REMOTE_DIR/bundle"
L="$REMOTE_DIR/logs"
mkdir -p "$B" "$L"
tar -xzf "$REMOTE_DIR/bundle.tar.gz" -C "$B"
rm -f "$REMOTE_DIR/target.img"
truncate -s 2G "$REMOTE_DIR/target.img"
echo "# final release QEMU test on Loongson test host"
echo "date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "host_arch=$(uname -m) host_kernel=$(uname -r)"
echo "qemu=$QEMU"
"$QEMU" --version 2>&1 | head -2
echo "artifacts:"
ls -lh "$B/ubuntu-24.04-live-server-loong64.iso" "$B/ubuntu-24.04-live-server-loong64-target-esp.img" "$B/test/ubuntu-autoinstall-flag.img"
echo "bundle manifest:"
( cd "$B" && sha256sum -c m4c-release-host-artifacts.sha256 ) 2>&1 | tail -20 || true
echo
echo "########## HOST attempt-5 installer-paths phase (no verify service)"
M4C_T94_ISO="$B/ubuntu-24.04-live-server-loong64.iso" \
M4C_T94_FIRMWARE="$B/QEMU_EFI.fd" \
M4C_T94_QEMU="$QEMU" \
M4C_T94_TESTDIR="$REMOTE_DIR/test" \
M4C_T94_LOGDIR="$L" \
M4C_T94_REF_RELEASE_DIR="$B/.m4c-host-ref" \
M4C_T96_REF_RELEASE_DIR="$B/.m4c-host-ref" \
M4C_T94_PHASE=all \
M4C_T94_TIMEOUT_INSTALL=1800 \
M4C_T94_TIMEOUT_TARGET=1200 \
bash "$B/scripts/test/m4c-release-attempt5-installer-paths-qemu.sh"
rc1=$?
echo "paths_rc=$rc1"
echo
if [ "$rc1" = 0 ]; then
    echo "M4C_RELEASE_QEMU_OK"
    echo "M4C_RELEASE_HOST_OK"
    host_rc=0
else
    echo "M4C_RELEASE_HOST_FAIL"
    host_rc=1
fi
echo "M4C_HOST_EXIT=$host_rc"
tar -C "$REMOTE_DIR" -czf "$REMOTE_DIR/m4c-release-host-logs.tar.gz" logs
exit 0
EOS
ssh_rc=$?
if [ -s "$STDERR" ]; then
    echo "--- ssh stderr (banner/errors) ---" >> "$LOG"
    cat "$STDERR" >> "$LOG"
fi
echo "ssh_rc=$ssh_rc" >> "$LOG"
"$SCP" "root@192.0.2.133:$REMOTE_DIR/m4c-release-host-logs.tar.gz" "$REMOTE_LOGS_TAR" >/dev/null 2>&1 || true

if [ "$ssh_rc" = 0 ] && grep -q 'M4C_HOST_EXIT=0' "$LOG" && grep -q 'M4C_RELEASE_QEMU_OK' "$LOG" && [ -s "$REMOTE_LOGS_TAR" ]; then
    echo "M4C_RELEASE_QEMU_HOST_OK" | tee -a "$LOG"
    exit 0
fi
echo "M4C_RELEASE_QEMU_HOST_FAILED" | tee -a "$LOG"
exit 1
