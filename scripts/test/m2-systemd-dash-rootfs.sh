#!/usr/bin/env bash
# T57: copy the immutable T55 final rootfs, install the PIE/no-TEXTREL dash
# package with real dpkg, remove the T55 chrony ExecStart drop-in and the T55
# smoke fixture, add a T57 stock-chrony smoke, and pack a new initramfs.
# No T55/T48/T52 artifact is modified.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T55_ROOTFS="${T55_ROOTFS:-$REPO/data/processed/rootfs-m2-systemd-t48}"
T55_INITRAMFS="${T55_INITRAMFS:-$REPO/data/processed/m2-systemd-dpkg-initramfs.cpio.gz}"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-m2-systemd-t48-dashpie}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m2-systemd-dashpie-initramfs.cpio.gz}"
LOG="${LOG:-$REPO/reports/work/m2-systemd-dash-rootfs.log}"
DASH_DEB="${DASH_DEB:-$REPO/data/processed/m2-t57/dash/dash_0.5.12-6ubuntu5_loong64.deb}"
SMOKE_SRC="$REPO/scripts/test/m2-systemd-dash-smoke.sh"
AUDIT_PY="$REPO/scripts/test/m2-apt-installed-audit.py"
QEMU_STATIC="${QEMU_STATIC:-/usr/bin/qemu-loongarch64-static}"
EXPECTED_PACKAGES="$REPO/reports/work/m2-systemd-dpkg-expected-packages.tsv"
T55_FINAL_PACKAGES="$REPO/reports/work/m2-systemd-dpkg-final-packages.tsv"
T55_FINAL_MANIFEST="$REPO/reports/work/m2-systemd-dpkg-install-manifest.csv"
FINAL_PACKAGES="$REPO/reports/work/m2-systemd-dash-final-packages.tsv"
ROOTFS_STATUS_SHA="$REPO/reports/work/m2-systemd-dash-rootfs-status.sha256"
INITRAMFS_SHA="$REPO/reports/work/m2-systemd-dashpie-initramfs.sha256"
AUDIT_OUT="$REPO/reports/work/m2-systemd-dash-installed-audit.log"
ROOTFS_DIFF="$REPO/reports/work/m2-systemd-dash-rootfs-diff.txt"
PACKAGE_DIFF="$REPO/reports/work/m2-systemd-dash-package-diff.txt"
DIFF_PY="$REPO/scripts/test/m2-systemd-dash-rootfs-diff.py"

T55_STATUS_SHA_EXPECTED="a5d96af34280e1b53039640f695e835fff2d00649025bbb223cfc9e245790d4e"
T55_INITRAMFS_SHA_EXPECTED="7decf7c8286f43b02d0439c3629c6ab25fbfe38b80bfc8aaa64ebd6df900da12"

case "$ROOTFS" in
  "$T55_ROOTFS"|"$T55_ROOTFS/"*|"$REPO/data/processed/rootfs-m2-systemd-t48"|"$REPO/data/processed/rootfs-m2-systemd-t48/"*)
    echo "ERROR: refusing to target the immutable T55 rootfs: $ROOTFS" >&2; exit 1 ;;
  "$REPO/data/processed/"*) : ;;
  *) echo "ERROR: ROOTFS must be under $REPO/data/processed: $ROOTFS" >&2; exit 1 ;;
esac
[ -d "$T55_ROOTFS" ] || { echo "ERROR: missing T55 rootfs: $T55_ROOTFS" >&2; exit 1; }
[ -f "$T55_INITRAMFS" ] || { echo "ERROR: missing T55 initramfs: $T55_INITRAMFS" >&2; exit 1; }
[ -f "$DASH_DEB" ] || { echo "ERROR: missing PIE dash deb: $DASH_DEB" >&2; exit 1; }
[ -x "$SMOKE_SRC" ] || { echo "ERROR: missing T57 smoke source: $SMOKE_SRC" >&2; exit 1; }
[ -f "$DIFF_PY" ] || { echo "ERROR: missing rootfs diff helper: $DIFF_PY" >&2; exit 1; }
[ -x "$QEMU_STATIC" ] || { echo "ERROR: missing qemu-user static: $QEMU_STATIC" >&2; exit 1; }
[ -f "$T55_FINAL_PACKAGES" ] || { echo "ERROR: missing T55 final package list" >&2; exit 1; }
[ -f "$T55_FINAL_MANIFEST" ] || { echo "ERROR: missing T55 final manifest" >&2; exit 1; }
[ -f "$EXPECTED_PACKAGES" ] || { echo "ERROR: missing T55 expected package list" >&2; exit 1; }
if [ -e "$ROOTFS" ]; then
  echo "ERROR: T57 target already exists (preserve failed attempt): $ROOTFS" >&2
  exit 1
fi

mkdir -p "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1

t55_status_before="$(sha256sum "$T55_ROOTFS/var/lib/dpkg/status" | awk '{print $1}')"
t55_initramfs_before="$(sha256sum "$T55_INITRAMFS" | awk '{print $1}')"
echo "# M2 T57 PIE dash + stock chrony rootfs build"
echo "date: $(date -Is)"
echo "t55_rootfs: $T55_ROOTFS"
echo "t55_rootfs_status_sha256_before: $t55_status_before"
echo "t55_initramfs_sha256_before: $t55_initramfs_before"
echo "rootfs: $ROOTFS"
echo "dash_deb: $DASH_DEB"
echo "dash_deb_sha256: $(sha256sum "$DASH_DEB" | awk '{print $1}')"
echo

[ "$t55_status_before" = "$T55_STATUS_SHA_EXPECTED" ] || {
  echo "ERROR: T55 status hash changed from expected: $t55_status_before" >&2; exit 1; }
[ "$t55_initramfs_before" = "$T55_INITRAMFS_SHA_EXPECTED" ] || {
  echo "ERROR: T55 initramfs hash changed from expected: $t55_initramfs_before" >&2; exit 1; }
for p in \
  etc/systemd/system/chrony.service.d/10-t55-direct-chronyd.conf \
  etc/systemd/system/m2-systemd-dpkg-smoke.service \
  usr/local/sbin/m2-systemd-dpkg-smoke.sh; do
  [ -e "$T55_ROOTFS/$p" ] || { echo "ERROR: T55 expected fixture missing: $p" >&2; exit 1; }
done

echo "== copy T55 final rootfs =="
cp -a "$T55_ROOTFS" "$ROOTFS"
echo "copied"
echo

echo "== remove T55-only chrony drop-in and T55 smoke fixture =="
rm -f "$ROOTFS/etc/systemd/system/chrony.service.d/10-t55-direct-chronyd.conf"
rmdir "$ROOTFS/etc/systemd/system/chrony.service.d" 2>/dev/null || true
rm -f \
  "$ROOTFS/etc/systemd/system/m2-systemd-dpkg-smoke.service" \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/m2-systemd-dpkg-smoke.service" \
  "$ROOTFS/usr/local/sbin/m2-systemd-dpkg-smoke.sh"
if [ -e "$ROOTFS/etc/systemd/system/chrony.service.d/10-t55-direct-chronyd.conf" ]; then
  echo "ERROR: T55 chrony drop-in still present" >&2; exit 1
fi
if [ -e "$ROOTFS/etc/systemd/system/m2-systemd-dpkg-smoke.service" ]; then
  echo "ERROR: T55 smoke service still present" >&2; exit 1
fi
echo "t55_dropin_removed=yes"
echo "t55_smoke_removed=yes"
echo

echo "== install PIE dash with real dpkg =="
mkdir -p "$ROOTFS/m2-t57-debs"
install -m 0644 "$DASH_DEB" "$ROOTFS/m2-t57-debs/$(basename "$DASH_DEB")"
cp -a "$QEMU_STATIC" "$ROOTFS/usr/bin/qemu-loongarch64-static"
chmod 755 "$ROOTFS/usr/bin/qemu-loongarch64-static"

run_qemu() {
  env -i \
    PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    HOME=/root LC_ALL=C PAGER=cat TMPDIR=/tmp \
    DEBIAN_FRONTEND=noninteractive \
    chroot "$ROOTFS" /usr/bin/qemu-loongarch64-static "$@"
}

dpkg_out="$(mktemp)"
set +e
run_qemu /usr/bin/dpkg --force-confdef --force-confold -i \
  "/m2-t57-debs/$(basename "$DASH_DEB")" > "$dpkg_out" 2>&1
dpkg_rc=$?
set -e
sed 's/^/M2_SYSTEMD_DASH_DPKG_OUT=/' "$dpkg_out"
rm -f "$dpkg_out"
echo "M2_SYSTEMD_DASH_DPKG_INSTALL_RC=$dpkg_rc"
if [ "$dpkg_rc" -ne 0 ]; then
  echo "ERROR: PIE dash dpkg install failed; staging retained for diagnosis" >&2
  exit 1
fi
echo

echo "== real dpkg DB and package-set checks =="
set +e
audit_out=$(run_qemu /usr/bin/dpkg --audit 2>&1); audit_rc=$?
crc_out=$(run_qemu /usr/bin/dpkg -C 2>&1); crc_rc=$?
set -e
if [ "$audit_rc" -eq 0 ] && [ -z "$audit_out" ] && [ "$crc_rc" -eq 0 ] && [ -z "$crc_out" ]; then
  echo "M2_SYSTEMD_DASH_DPKG_AUDIT=clean"
  echo "M2_SYSTEMD_DASH_DPKG_CRC=clean"
else
  echo "M2_SYSTEMD_DASH_DPKG_AUDIT=not_clean"
  echo "M2_SYSTEMD_DASH_DPKG_CRC=not_clean"
  printf '%s\n' "$audit_out" | sed 's/^/M2_SYSTEMD_DASH_AUDIT_OUT=/'
  printf '%s\n' "$crc_out" | sed 's/^/M2_SYSTEMD_DASH_CRC_OUT=/'
  exit 1
fi
total=$(run_qemu /usr/bin/dpkg-query -W -f='${Package}\n' 2>/dev/null | wc -l | tr -d ' ')
installed=$(run_qemu /usr/bin/dpkg-query -W -f='${Status}\n' 2>/dev/null | grep -c '^install ok installed$')
echo "M2_SYSTEMD_DASH_PACKAGE_COUNT=$total"
echo "M2_SYSTEMD_DASH_PACKAGE_INSTALLED=$installed"
[ "$total" = "125" ] || { echo "ERROR: package count $total != 125" >&2; exit 1; }
[ "$installed" = "125" ] || { echo "ERROR: installed count $installed != 125" >&2; exit 1; }
run_qemu /usr/bin/dpkg-query -W -f='${Package}\t${Version}\t${Status}\n' 2>/dev/null \
  | LC_ALL=C sort > "$FINAL_PACKAGES"
if cmp -s "$T55_FINAL_PACKAGES" "$FINAL_PACKAGES"; then
  echo "M2_SYSTEMD_DASH_PACKAGE_SET_DIFF=none"
else
  echo "M2_SYSTEMD_DASH_PACKAGE_SET_DIFF=present"
  diff -u "$T55_FINAL_PACKAGES" "$FINAL_PACKAGES" | sed -n '1,80p'
  exit 1
fi
diff -u "$T55_FINAL_PACKAGES" "$FINAL_PACKAGES" > "$PACKAGE_DIFF" || true
echo "dash_version=$(run_qemu /usr/bin/dpkg-query -W -f='${Version}' dash 2>/dev/null)"
echo "dash_status=$(run_qemu /usr/bin/dpkg-query -W -f='${Status}' dash 2>/dev/null)"
echo

echo "== PIE dash shell/ELF checks =="
sh_link="$(readlink "$ROOTFS/bin/sh" || true)"
echo "bin_sh_symlink=$sh_link"
[ "$sh_link" = "dash" ] || { echo "ERROR: /bin/sh is not the dash symlink" >&2; exit 1; }
sh_out="$(run_qemu /bin/sh -c 'printf M2_T57_DASH_SH_OK' 2>&1)"
echo "M2_SYSTEMD_DASH_SH_EXEC_OUT=$sh_out"
if [ "$sh_out" != "M2_T57_DASH_SH_OK" ]; then
  echo "ERROR: new /bin/sh failed under qemu-user" >&2; exit 1
fi
echo "M2_SYSTEMD_DASH_SH_OK=yes"
dash_bin_sha="$(sha256sum "$ROOTFS/usr/bin/dash" | awk '{print $1}')"
echo "M2_SYSTEMD_DASH_DASH_BIN_SHA256=$dash_bin_sha"
if readelf -h "$ROOTFS/usr/bin/dash" | grep -q 'Type:.*DYN'; then
  echo "M2_SYSTEMD_DASH_ELF_TYPE=DYN"
else
  echo "M2_SYSTEMD_DASH_ELF_TYPE=not_DYN"
  exit 1
fi
textrel=$(readelf -d "$ROOTFS/usr/bin/dash" 2>/dev/null | grep -c TEXTREL || true)
echo "M2_SYSTEMD_DASH_TEXTREL_COUNT=$textrel"
[ "$textrel" = "0" ] || { echo "ERROR: PIE dash still has TEXTREL" >&2; exit 1; }
if [ -f "$REPO/data/processed/m2-t57/dash/verify-root/usr/bin/dash" ]; then
  if cmp -s "$ROOTFS/usr/bin/dash" "$REPO/data/processed/m2-t57/dash/verify-root/usr/bin/dash"; then
    echo "M2_SYSTEMD_DASH_BINARY_MATCHES_BUILT=yes"
  else
    echo "ERROR: installed dash differs from built candidate" >&2; exit 1
  fi
fi
echo

echo "== remove staging qemu-user and dash deb =="
rm -rf "$ROOTFS/m2-t57-debs"
rm -f "$ROOTFS/usr/bin/qemu-loongarch64-static"
[ ! -e "$ROOTFS/m2-t57-debs" ] && [ ! -e "$ROOTFS/usr/bin/qemu-loongarch64-static" ]
echo "staging_remaining=0"
echo

echo "== install T57 stock-chrony smoke fixture =="
install -m 0755 "$SMOKE_SRC" "$ROOTFS/usr/local/sbin/m2-systemd-dash-smoke.sh"
cat > "$ROOTFS/etc/systemd/system/m2-systemd-dash-smoke.service" <<'EOF'
[Unit]
Description=M2 T57 PIE dash + stock chrony smoke markers
Wants=dbus.service dbus.socket systemd-udevd.service systemd-modules-load.service
After=chrony.service dbus.service dbus.socket systemd-udevd.service systemd-modules-load.service

[Service]
Type=simple
ExecStart=/usr/local/sbin/m2-systemd-dash-smoke.sh
StandardOutput=append:/dev/console
StandardError=append:/dev/console

[Install]
WantedBy=multi-user.target
EOF
ln -sfn ../m2-systemd-dash-smoke.service \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/m2-systemd-dash-smoke.service"
echo "t57_smoke_service_installed=yes"
echo

echo "== stock chrony / policy static checks =="
chrony_unit="$ROOTFS/usr/lib/systemd/system/chrony.service"
[ -f "$chrony_unit" ] || { echo "ERROR: stock chrony.service missing" >&2; exit 1; }
grep -q '^MemoryDenyWriteExecute=yes$' "$chrony_unit" || {
  echo "ERROR: stock chrony.service lacks MemoryDenyWriteExecute=yes" >&2; exit 1; }
grep -q '^ExecStart=!/usr/lib/systemd/scripts/chronyd-starter.sh' "$chrony_unit" || {
  echo "ERROR: stock chrony.service ExecStart changed" >&2; exit 1; }
chrony_dropins=$(find "$ROOTFS/etc/systemd/system" "$ROOTFS/usr/lib/systemd/system" \
  -path '*chrony.service.d/*.conf' -type f -print 2>/dev/null | wc -l | tr -d ' ')
echo "M2_SYSTEMD_DASH_CHRONY_DROPIN_COUNT=$chrony_dropins"
[ "$chrony_dropins" = "0" ] || { echo "ERROR: a chrony drop-in remains in T57 rootfs" >&2; exit 1; }
echo "M2_SYSTEMD_DASH_NO_CHRONY_DROPINS=yes"
echo "M2_SYSTEMD_DASH_STOCK_CHRONY_UNIT=yes"
if find "$ROOTFS/etc/systemd/system" "$ROOTFS/usr/lib/systemd/system" \
  -name 't49-console.conf' -print -quit 2>/dev/null | grep -q .; then
  echo "ERROR: t49-console.conf exists" >&2; exit 1
fi
if grep -R -q 'MemoryDenyWriteExecute=no' \
  "$ROOTFS/etc/systemd/system" "$ROOTFS/usr/lib/systemd/system" 2>/dev/null; then
  echo "ERROR: MemoryDenyWriteExecute=no exists" >&2; exit 1
fi
echo "M2_SYSTEMD_DPKG_NO_MDWX_OFF=yes"
echo "M2_SYSTEMD_DPKG_NO_T49_CONSOLE_DROPINS=yes"
echo

echo "== T55 package/ELF audit on T57 rootfs =="
set +e
M2_APT_MANIFEST="$T55_FINAL_MANIFEST" \
M2_APT_ROOTFS="$ROOTFS" \
M2_APT_AUDIT_OUT="$AUDIT_OUT" \
python3 "$AUDIT_PY"
audit_rc=$?
set -e
echo "M2_SYSTEMD_DASH_INSTALLED_AUDIT_RC=$audit_rc"
if [ "$audit_rc" -eq 0 ]; then
  echo "M2_SYSTEMD_DASH_INSTALLED_AUDIT=PASS"
else
  echo "M2_SYSTEMD_DASH_INSTALLED_AUDIT=FAIL_OR_WARN"
fi
echo

echo "== rootfs diff vs T55 final =="
set +e
python3 "$DIFF_PY" "$T55_ROOTFS" "$ROOTFS" > "$ROOTFS_DIFF"
diff_rc=$?
set -e
echo "M2_SYSTEMD_DASH_ROOTFS_DIFF_RC=$diff_rc"
if [ "$diff_rc" -ne 0 ]; then
  echo "ERROR: rootfs manifest diff failed with rc=$diff_rc" >&2; exit 1
fi
echo "rootfs_diff_lines=$(wc -l < "$ROOTFS_DIFF" | tr -d ' ')"
sed -n '1,80p' "$ROOTFS_DIFF"
echo

echo "== pack T57 initramfs =="
rm -f "$INITRAMFS"
( cd "$ROOTFS" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 ) > "$INITRAMFS"
ls -lh "$INITRAMFS"
sha256sum "$INITRAMFS" | tee "$INITRAMFS_SHA"
sha256sum "$ROOTFS/var/lib/dpkg/status" | tee "$ROOTFS_STATUS_SHA"
echo "initramfs_bytes=$(stat -c %s "$INITRAMFS")"
echo "rootfs_size=$(du -sh "$ROOTFS" | cut -f1)"
echo "rootfs_package_count=$(grep -c '^Package:' "$ROOTFS/var/lib/dpkg/status")"
echo "M2_SYSTEMD_DASH_ROOTFS_DIFF_SHA256=$(sha256sum "$ROOTFS_DIFF" | awk '{print $1}')"
echo

t55_status_after="$(sha256sum "$T55_ROOTFS/var/lib/dpkg/status" | awk '{print $1}')"
t55_initramfs_after="$(sha256sum "$T55_INITRAMFS" | awk '{print $1}')"
if [ "$t55_status_after" != "$t55_status_before" ] || [ "$t55_initramfs_after" != "$t55_initramfs_before" ]; then
  echo "ERROR: T55 inputs changed during T57 build" >&2; exit 1
fi
echo "M2_SYSTEMD_DASH_T55_UNTOUCHED=yes"
echo "M2_SYSTEMD_DASH_ROOTFS_BUILD_OK"
