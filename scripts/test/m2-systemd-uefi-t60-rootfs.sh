#!/usr/bin/env bash
# T60: build a new real-dpkg rootfs/initramfs from T57 (125 packages, stock
# chrony, no drop-in) plus the T59 full/non-stage1 UEFI systemd packages.
# All package installs use real dpkg maintainer scripts in a qemu-user chroot
# (same method as T55/T57).  T57 originals and accepted T52/T59 outputs are
# read-only inputs.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T57_ROOTFS="${T57_ROOTFS:-$REPO/data/processed/rootfs-m2-systemd-t48-dashpie}"
T57_INITRAMFS="${T57_INITRAMFS:-$REPO/data/processed/m2-systemd-dashpie-initramfs.cpio.gz}"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-m2-systemd-full-t60}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m2-systemd-full-t60-initramfs.cpio.gz}"
LOG="${LOG:-$REPO/reports/work/m2-systemd-uefi-rootfs-t60.log}"
T59_DIR="${T59_DIR:-$REPO/data/processed/m2-t59/systemd}"
SMOKE_SRC="$REPO/scripts/test/m2-systemd-uefi-t60-smoke.sh"
PLAN_PY="$REPO/scripts/test/m2-systemd-uefi-t60-plan.py"
QEMU_STATIC="${QEMU_STATIC:-/usr/bin/qemu-loongarch64-static}"
PLAN_LOG="$REPO/reports/work/m2-systemd-uefi-rootfs-t60-plan.log"
RUNTIME_LIST="$REPO/reports/work/m2-systemd-uefi-rootfs-t60-runtime-debs.txt"
T59_LIST="$REPO/reports/work/m2-systemd-uefi-rootfs-t60-t59-debs.txt"
EXPECTED_PACKAGES="$REPO/reports/work/m2-systemd-uefi-rootfs-t60-expected-packages.tsv"
EXPECTED_VERSIONS="$REPO/reports/work/m2-systemd-uefi-rootfs-t60-expected-versions.tsv"
DEBS_TSV="$REPO/reports/work/m2-systemd-uefi-rootfs-t60-debs.tsv"
FINAL_PACKAGES="$REPO/reports/work/m2-systemd-uefi-rootfs-t60-final-packages.tsv"
ROOTFS_STATUS_SHA="$REPO/reports/work/m2-systemd-uefi-rootfs-t60-status.sha256"
INITRAMFS_SHA="$REPO/reports/work/m2-systemd-uefi-rootfs-t60-initramfs.sha256"
AUDIT_LOG="$REPO/reports/work/m2-systemd-uefi-rootfs-t60-installed-audit.log"

T57_STATUS_SHA_EXPECTED="4ba296a12e83763a00fc204323ae82444de384fbf857e5aa91f332ffe1ead3f6"
T57_INITRAMFS_SHA_EXPECTED="1c434d2729036ba06360d3cde41efa7bbfb4da750b508d9c028c291226d33a4c"
EXPECTED_COUNT=140

for protected in \
  "$T57_ROOTFS" \
  "$REPO/data/processed/rootfs-m2-systemd-t48" \
  "$REPO/data/processed/rootfs-m2-systemd-t48-attempt1" \
  "$REPO/data/processed/rootfs-m2-systemd-t48-dashpie" \
  "$REPO/data/processed/rootfs-m2-systemd-t48-dashpie-attempt1" \
  "$REPO/data/processed/rootfs-w3-m2-systemd" \
  "$REPO/data/processed/rootfs-w3-m2-systemd-t52"; do
  if [ "$ROOTFS" = "$protected" ]; then
    echo "ERROR: refusing to overwrite protected rootfs: $ROOTFS" >&2
    exit 1
  fi
done
case "$ROOTFS" in
  "$REPO/data/processed/"*) : ;;
  *) echo "ERROR: ROOTFS must be under $REPO/data/processed: $ROOTFS" >&2; exit 1 ;;
esac
[ -d "$T57_ROOTFS" ] || { echo "ERROR: missing T57 rootfs: $T57_ROOTFS" >&2; exit 1; }
[ -f "$T57_INITRAMFS" ] || { echo "ERROR: missing T57 initramfs: $T57_INITRAMFS" >&2; exit 1; }
[ -d "$T59_DIR" ] || { echo "ERROR: missing T59 output: $T59_DIR" >&2; exit 1; }
[ -x "$SMOKE_SRC" ] || { echo "ERROR: missing T60 smoke source: $SMOKE_SRC" >&2; exit 1; }
[ -f "$PLAN_PY" ] || { echo "ERROR: missing T60 plan script: $PLAN_PY" >&2; exit 1; }
[ -x "$QEMU_STATIC" ] || { echo "ERROR: missing qemu-user static: $QEMU_STATIC" >&2; exit 1; }
if [ -e "$ROOTFS" ]; then
  echo "ERROR: T60 target rootfs already exists (preserve failed attempt): $ROOTFS" >&2
  exit 1
fi

mkdir -p "$(dirname "$LOG")" "$(dirname "$INITRAMFS")"
exec > >(tee "$LOG") 2>&1

t57_status_before="$(sha256sum "$T57_ROOTFS/var/lib/dpkg/status" | awk '{print $1}')"
t57_initramfs_before="$(sha256sum "$T57_INITRAMFS" | awk '{print $1}')"
echo "# M2 T60 real-dpkg full/UEFI systemd rootfs/initramfs build"
echo "date: $(date -Is)"
echo "t57_rootfs: $T57_ROOTFS"
echo "t57_rootfs_status_sha256_before: $t57_status_before"
echo "t57_initramfs_sha256_before: $t57_initramfs_before"
echo "rootfs: $ROOTFS"
echo "initramfs: $INITRAMFS"
echo "t59_dir: $T59_DIR"
echo

[ "$t57_status_before" = "$T57_STATUS_SHA_EXPECTED" ] || {
  echo "ERROR: T57 status hash changed from expected: $t57_status_before" >&2; exit 1; }
[ "$t57_initramfs_before" = "$T57_INITRAMFS_SHA_EXPECTED" ] || {
  echo "ERROR: T57 initramfs hash changed from expected: $t57_initramfs_before" >&2; exit 1; }
for p in \
  etc/systemd/system/m2-systemd-dash-smoke.service \
  etc/systemd/system/multi-user.target.wants/m2-systemd-dash-smoke.service \
  usr/local/sbin/m2-systemd-dash-smoke.sh; do
  [ -e "$T57_ROOTFS/$p" ] || { echo "ERROR: T57 expected smoke fixture missing: $p" >&2; exit 1; }
done

echo "== T60 plan =="
set +e
python3 "$PLAN_PY" "$T57_ROOTFS" "$T59_DIR" "$REPO/reports/work" 2>&1 | tee "$PLAN_LOG"
plan_rc=${PIPESTATUS[0]}
set -e
if [ "$plan_rc" -ne 0 ]; then
  echo "ERROR: T60 plan failed rc=$plan_rc" >&2
  exit 1
fi
grep -q '^T60_PLAN_OK$' "$PLAN_LOG" || { echo "ERROR: T60_PLAN_OK missing" >&2; exit 1; }
grep -q '^T60_PLAN_UNRESOLVED=0$' "$PLAN_LOG" || { echo "ERROR: T60 unresolved deps" >&2; exit 1; }
[ "$(wc -l < "$EXPECTED_PACKAGES" | tr -d ' ')" = "$EXPECTED_COUNT" ] || {
  echo "ERROR: expected package file count mismatch" >&2; exit 1; }
[ "$(wc -l < "$T59_LIST" | tr -d ' ')" = "23" ] || { echo "ERROR: T59 deb list count != 23" >&2; exit 1; }
[ "$(wc -l < "$RUNTIME_LIST" | tr -d ' ')" = "7" ] || { echo "ERROR: runtime deb list count != 7" >&2; exit 1; }
echo

echo "== copy T57 rootfs -> T60 rootfs =="
cp -a "$T57_ROOTFS" "$ROOTFS"
echo "copied"
echo

echo "== remove T57 smoke fixture and stale expected file =="
rm -f \
  "$ROOTFS/etc/systemd/system/m2-systemd-dash-smoke.service" \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/m2-systemd-dash-smoke.service" \
  "$ROOTFS/usr/local/sbin/m2-systemd-dash-smoke.sh" \
  "$ROOTFS/etc/m2-systemd-dpkg-expected.tsv"
if find "$ROOTFS/etc/systemd/system" "$ROOTFS/usr/local/sbin" \
    \( -name 'm2-systemd-dash-smoke*' -o -name 'm2-systemd-dpkg-smoke*' \) \
    -print -quit 2>/dev/null | grep -q .; then
  echo "ERROR: old smoke fixture still present" >&2; exit 1
fi
printf 'loong64-m2-systemd-full-t60\n' > "$ROOTFS/etc/hostname"
install -m 0644 "$EXPECTED_VERSIONS" "$ROOTFS/etc/m2-systemd-uefi-t60-expected.tsv"
[ "$(wc -l < "$ROOTFS/etc/m2-systemd-uefi-t60-expected.tsv" | tr -d ' ')" = "$EXPECTED_COUNT" ]
echo "t57_smoke_removed=yes"
echo "t60_expected_file_installed=yes"
echo

echo "== stage T60 debs and qemu-user =="
mkdir -p "$ROOTFS/m2-t60-debs"
runtime_targets=()
while IFS= read -r deb; do
  [ -f "$deb" ] || { echo "ERROR: missing runtime deb: $deb" >&2; exit 1; }
  install -m 0644 "$deb" "$ROOTFS/m2-t60-debs/$(basename "$deb")"
  runtime_targets+=("/m2-t60-debs/$(basename "$deb")")
done < "$RUNTIME_LIST"
t59_targets=()
while IFS= read -r deb; do
  [ -f "$deb" ] || { echo "ERROR: missing T59 deb: $deb" >&2; exit 1; }
  install -m 0644 "$deb" "$ROOTFS/m2-t60-debs/$(basename "$deb")"
  t59_targets+=("/m2-t60-debs/$(basename "$deb")")
done < "$T59_LIST"
cp -a "$QEMU_STATIC" "$ROOTFS/usr/bin/qemu-loongarch64-static"
chmod 755 "$ROOTFS/usr/bin/qemu-loongarch64-static"
echo "staged_runtime_debs=${#runtime_targets[@]} staged_t59_debs=${#t59_targets[@]}"
echo

run_qemu() {
  env -i \
    PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    HOME=/root LC_ALL=C PAGER=cat TMPDIR=/tmp \
    DEBIAN_FRONTEND=noninteractive \
    chroot "$ROOTFS" /usr/bin/qemu-loongarch64-static "$@"
}

echo "== real dpkg layer 1: runtime dependency packages (7) =="
dpkg_out="$(mktemp)"
set +e
run_qemu /usr/bin/dpkg --force-confdef --force-confold -i "${runtime_targets[@]}" > "$dpkg_out" 2>&1
runtime_rc=$?
set -e
sed 's/^/M2_SYSTEMD_UEFI_T60_RUNTIME_DPKG_OUT=/' "$dpkg_out"
rm -f "$dpkg_out"
echo "M2_SYSTEMD_UEFI_T60_RUNTIME_DPKG_RC=$runtime_rc"
if [ "$runtime_rc" -ne 0 ]; then
  echo "ERROR: runtime dpkg layer failed; staging retained in $ROOTFS" >&2
  exit 1
fi
set +e
runtime_audit=$(run_qemu /usr/bin/dpkg --audit 2>&1); runtime_audit_rc=$?
runtime_crc=$(run_qemu /usr/bin/dpkg -C 2>&1); runtime_crc_rc=$?
set -e
if [ "$runtime_audit_rc" -ne 0 ] || [ -n "$runtime_audit" ] || [ "$runtime_crc_rc" -ne 0 ] || [ -n "$runtime_crc" ]; then
  echo "ERROR: runtime layer dpkg audit/CRC not clean" >&2
  printf '%s\n' "$runtime_audit" "$runtime_crc" >&2
  exit 1
fi
echo "M2_SYSTEMD_UEFI_T60_RUNTIME_LAYER_AUDIT=clean"
echo

echo "== real dpkg layer 2: full/UEFI systemd packages (23) =="
dpkg_out="$(mktemp)"
set +e
run_qemu /usr/bin/dpkg --force-confdef --force-confold -i "${t59_targets[@]}" > "$dpkg_out" 2>&1
t59_rc=$?
set -e
sed 's/^/M2_SYSTEMD_UEFI_T60_T59_DPKG_OUT=/' "$dpkg_out"
rm -f "$dpkg_out"
echo "M2_SYSTEMD_UEFI_T60_T59_DPKG_RC=$t59_rc"
if [ "$t59_rc" -ne 0 ]; then
  echo "ERROR: T59 dpkg layer failed; staging retained in $ROOTFS" >&2
  exit 1
fi
echo

echo "== real dpkg final DB checks =="
set +e
audit_out=$(run_qemu /usr/bin/dpkg --audit 2>&1); audit_rc=$?
crc_out=$(run_qemu /usr/bin/dpkg -C 2>&1); crc_rc=$?
set -e
{
  echo "audit_rc=$audit_rc"
  printf '%s\n' "$audit_out"
  echo "crc_rc=$crc_rc"
  printf '%s\n' "$crc_out"
} > "$AUDIT_LOG"
if [ "$audit_rc" -eq 0 ] && [ -z "$audit_out" ] && [ "$crc_rc" -eq 0 ] && [ -z "$crc_out" ]; then
  echo "M2_SYSTEMD_UEFI_T60_DPKG_AUDIT=clean"
  echo "M2_SYSTEMD_UEFI_T60_DPKG_CRC=clean"
else
  echo "ERROR: final dpkg audit/CRC not clean" >&2
  printf '%s\n' "$audit_out" "$crc_out" >&2
  exit 1
fi
total=$(run_qemu /usr/bin/dpkg-query -W -f='${Package}\n' 2>/dev/null | wc -l | tr -d ' ')
installed=$(run_qemu /usr/bin/dpkg-query -W -f='${Status}\n' 2>/dev/null | grep -c '^install ok installed$' || true)
echo "M2_SYSTEMD_UEFI_T60_PACKAGE_COUNT=$total"
echo "M2_SYSTEMD_UEFI_T60_PACKAGE_INSTALLED=$installed"
echo "M2_SYSTEMD_UEFI_T60_PACKAGE_EXPECTED=$EXPECTED_COUNT"
if [ "$total" != "$EXPECTED_COUNT" ] || [ "$installed" != "$EXPECTED_COUNT" ]; then
  echo "ERROR: package counts total=$total installed=$installed expected=$EXPECTED_COUNT" >&2
  exit 1
fi
echo "M2_SYSTEMD_UEFI_T60_PACKAGE_COUNTS_OK=yes"
run_qemu /usr/bin/dpkg-query -W -f='${Package}\t${Version}\t${Status}\n' 2>/dev/null \
  | LC_ALL=C sort > "$FINAL_PACKAGES"
if cmp -s "$EXPECTED_PACKAGES" "$FINAL_PACKAGES"; then
  echo "M2_SYSTEMD_UEFI_T60_PACKAGE_LIST=exact"
else
  echo "M2_SYSTEMD_UEFI_T60_PACKAGE_LIST=mismatch"
  diff -u "$EXPECTED_PACKAGES" "$FINAL_PACKAGES" | sed -n '1,100p'
  echo "ERROR: final package list differs from plan" >&2
  exit 1
fi
for p in systemd-ukify systemd-timesyncd systemd-standalone-sysusers systemd-standalone-tmpfiles; do
  st=$(run_qemu /usr/bin/dpkg-query -W -f='${Status}' "$p" 2>/dev/null || true)
  echo "M2_SYSTEMD_UEFI_T60_EXCLUDED_${p}=${st:-not-installed}"
done
echo

echo "== remove staging qemu-user and T60 debs =="
rm -rf "$ROOTFS/m2-t60-debs"
rm -f "$ROOTFS/usr/bin/qemu-loongarch64-static"
[ ! -e "$ROOTFS/m2-t60-debs" ] && [ ! -e "$ROOTFS/usr/bin/qemu-loongarch64-static" ]
echo "staging_remaining=0"
echo

echo "== T60 full/UEFI file checks =="
for f in \
  usr/lib/systemd/systemd \
  usr/lib/systemd/boot/efi/systemd-bootloongarch64.efi \
  usr/lib/systemd/boot/efi/linuxloongarch64.efi.stub \
  usr/bin/machinectl \
  usr/bin/systemd-nspawn \
  usr/bin/bootctl \
  usr/lib/loongarch64-linux-gnu/libnss_mymachines.so.2; do
  if [ -s "$ROOTFS/$f" ]; then
    echo "T60_FILE $f=present"
  else
    echo "ERROR: expected T60 file missing: $f" >&2
    exit 1
  fi
done
if [ -e "$ROOTFS/usr/lib/systemd/boot/efi/systemd-bootloongarch64.efi" ]; then
  file "$ROOTFS/usr/lib/systemd/boot/efi/systemd-bootloongarch64.efi" \
       "$ROOTFS/usr/lib/systemd/boot/efi/linuxloongarch64.efi.stub"
fi
if [ -e "$ROOTFS/usr/bin/ukify" ] || [ -e "$ROOTFS/usr/lib/systemd/ukify" ] || \
   grep -q '^Package: systemd-ukify$' "$ROOTFS/var/lib/dpkg/status"; then
  echo "ERROR: systemd-ukify unexpectedly present in rootfs" >&2
  exit 1
fi
echo "M2_SYSTEMD_UEFI_T60_UKIFY_PRESENT=no (blocked by missing python3/python3-pefile)"
echo "M2_SYSTEMD_UEFI_T60_T59_DEB_PRESENT=$(test -f "$T59_DIR/systemd-ukify_255.4-1ubuntu8.19_all.deb" && echo yes || echo no)"
echo

t57_status_after="$(sha256sum "$T57_ROOTFS/var/lib/dpkg/status" | awk '{print $1}')"
t57_initramfs_after="$(sha256sum "$T57_INITRAMFS" | awk '{print $1}')"
if [ "$t57_status_after" != "$t57_status_before" ] || [ "$t57_initramfs_after" != "$t57_initramfs_before" ]; then
  echo "ERROR: T57 input changed during T60 build" >&2
  exit 1
fi
echo "M2_SYSTEMD_UEFI_T60_T57_UNTOUCHED=yes"
echo

echo "== install T60 smoke fixture =="
install -m 0755 "$SMOKE_SRC" "$ROOTFS/usr/local/sbin/m2-systemd-uefi-t60-smoke.sh"
cat > "$ROOTFS/etc/systemd/system/m2-systemd-uefi-t60-smoke.service" <<'EOF'
[Unit]
Description=M2 T60 full/UEFI systemd rootfs smoke markers
Wants=dbus.service dbus.socket systemd-udevd.service systemd-modules-load.service
After=chrony.service dbus.service dbus.socket systemd-udevd.service systemd-modules-load.service

[Service]
Type=simple
ExecStart=/usr/local/sbin/m2-systemd-uefi-t60-smoke.sh
StandardOutput=append:/dev/console
StandardError=append:/dev/console

[Install]
WantedBy=multi-user.target
EOF
ln -sfn ../m2-systemd-uefi-t60-smoke.service \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/m2-systemd-uefi-t60-smoke.service"
echo "t60_smoke_service_installed=yes"
echo

echo "== stock chrony/drop-in static checks =="
chrony_unit="$ROOTFS/usr/lib/systemd/system/chrony.service"
grep -q '^MemoryDenyWriteExecute=yes$' "$chrony_unit" || { echo "ERROR: stock chrony unit changed" >&2; exit 1; }
grep -q '^ExecStart=!/usr/lib/systemd/scripts/chronyd-starter.sh' "$chrony_unit" || { echo "ERROR: stock chrony ExecStart changed" >&2; exit 1; }
chrony_dropins=$(find "$ROOTFS/etc/systemd/system" "$ROOTFS/usr/lib/systemd/system" \
  -path '*chrony.service.d/*.conf' -type f -print 2>/dev/null | wc -l | tr -d ' ')
echo "M2_SYSTEMD_UEFI_T60_CHRONY_DROPIN_COUNT=$chrony_dropins"
[ "$chrony_dropins" = "0" ] || { echo "ERROR: chrony drop-in present" >&2; exit 1; }
if grep -R -q 'MemoryDenyWriteExecute=no' \
  "$ROOTFS/etc/systemd/system" "$ROOTFS/usr/lib/systemd/system" 2>/dev/null; then
  echo "ERROR: MemoryDenyWriteExecute=no present" >&2; exit 1
fi
echo "M2_SYSTEMD_UEFI_T60_NO_MDWX_OFF=yes"
echo

echo "== pack T60 initramfs =="
rm -f "$INITRAMFS"
( cd "$ROOTFS" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 ) > "$INITRAMFS"
ls -lh "$INITRAMFS"
sha256sum "$INITRAMFS" | tee "$INITRAMFS_SHA"
sha256sum "$ROOTFS/var/lib/dpkg/status" | tee "$ROOTFS_STATUS_SHA"
echo "initramfs_bytes=$(stat -c %s "$INITRAMFS")"
echo "rootfs_size=$(du -sh "$ROOTFS" | cut -f1)"
echo "rootfs_package_count=$(grep -c '^Package:' "$ROOTFS/var/lib/dpkg/status")"
echo "M2_SYSTEMD_UEFI_T60_ROOTFS_BUILD_OK"
