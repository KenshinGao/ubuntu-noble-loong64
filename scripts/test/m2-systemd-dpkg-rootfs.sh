#!/usr/bin/env bash
# T55: copy the T48 real-dpkg rootfs and install the T52 PIE systemd 255.4 +
# T46 kmod/dbus runtime through real dpkg/maintainer scripts, then build a
# systemd-bootable initramfs and T55 smoke fixtures.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BASE_ROOTFS="${BASE_ROOTFS:-$REPO/data/processed/m2-apt-chrony-t48-rootfs}"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-m2-systemd-t48}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m2-systemd-dpkg-initramfs.cpio.gz}"
LOG="${LOG:-$REPO/reports/work/m2-systemd-dpkg-rootfs.log}"
PLAN_PY="$REPO/scripts/test/m2-systemd-dpkg-plan.py"
SMOKE_SRC="$REPO/scripts/test/m2-systemd-dpkg-smoke.sh"
EXPERIMENTAL_AUDIT="$REPO/scripts/test/m2-apt-installed-audit.py"
INSTALL_LAYERS="$REPO/reports/work/m2-systemd-dpkg-install-layers.tsv"
LAYER_COUNTS="$REPO/reports/work/m2-systemd-dpkg-layer-counts.tsv"
EXPECTED_PACKAGES="$REPO/reports/work/m2-systemd-dpkg-expected-packages.tsv"
FINAL_MANIFEST="$REPO/reports/work/m2-systemd-dpkg-install-manifest.csv"
FINAL_PACKAGES="$REPO/reports/work/m2-systemd-dpkg-final-packages.tsv"
AUDIT_OUT="$REPO/reports/work/m2-systemd-dpkg-installed-audit.log"
INITRAMFS_SHA="$REPO/reports/work/m2-systemd-dpkg-initramfs.sha256"
ROOTFS_STATUS_SHA="$REPO/reports/work/m2-systemd-dpkg-rootfs-status.sha256"
QEMU_STATIC="${QEMU_STATIC:-/usr/bin/qemu-loongarch64-static}"
MACHINE_ID="${MACHINE_ID:-b7a4f2d1c3e59087654321abcdef1234}"
HOSTNAME_T55="${HOSTNAME_T55:-loong64-m2-systemd-dpkg}"
RESET_ROOTFS="${RESET_ROOTFS:-0}"

# Never write to the input/original artifacts.
for protected in \
  "$REPO/data/processed/m2-apt-chrony-t48-rootfs" \
  "$REPO/data/processed/m2-apt-chrony-t48-rootfs-attempt1" \
  "$REPO/data/processed/m2-apt-chrony-rootfs" \
  "$REPO/data/processed/m2-apt-rootfs" \
  "$REPO/data/processed/rootfs-w3-boot" \
  "$REPO/data/processed/rootfs-w3-m2-systemd-t52" \
  "$REPO/data/processed/rootfs-w3-m2-systemd" \
  "$REPO/data/processed/rootfs-w3-m2-closure"; do
  if [ "$ROOTFS" = "$protected" ]; then
    echo "ERROR: ROOTFS is a protected input/original directory: $ROOTFS" >&2
    exit 1
  fi
done
case "$ROOTFS" in
  "$REPO/data/processed/"*) : ;;
  *) echo "ERROR: ROOTFS must be under $REPO/data/processed: $ROOTFS" >&2; exit 1 ;;
esac
[ -d "$BASE_ROOTFS" ] || { echo "ERROR: missing T48 base rootfs: $BASE_ROOTFS" >&2; exit 1; }
[ -x "$QEMU_STATIC" ] || { echo "ERROR: missing qemu-user static: $QEMU_STATIC" >&2; exit 1; }
[ -f "$SMOKE_SRC" ] || { echo "ERROR: missing smoke source: $SMOKE_SRC" >&2; exit 1; }
[ -f "$PLAN_PY" ] || { echo "ERROR: missing plan script: $PLAN_PY" >&2; exit 1; }

if [ -e "$ROOTFS" ] && [ "$RESET_ROOTFS" != "1" ]; then
  echo "ERROR: target rootfs already exists (set RESET_ROOTFS=1 to replace): $ROOTFS" >&2
  exit 1
fi

mkdir -p "$(dirname "$LOG")" "$(dirname "$INITRAMFS")"
exec > >(tee "$LOG") 2>&1
echo "# M2 T55 real-dpkg + T52 PIE systemd rootfs/initramfs build"
echo "date: $(date -Is)"
echo "base_rootfs: $BASE_ROOTFS"
echo "rootfs: $ROOTFS"
echo "initramfs: $INITRAMFS"
echo "qemu_user_static: $QEMU_STATIC"
echo

echo "== T55 plan =="
python3 "$PLAN_PY"
echo

[ -f "$INSTALL_LAYERS" ] || { echo "ERROR: missing action layers: $INSTALL_LAYERS" >&2; exit 1; }
[ -f "$LAYER_COUNTS" ] || { echo "ERROR: missing layer counts: $LAYER_COUNTS" >&2; exit 1; }
[ -f "$EXPECTED_PACKAGES" ] || { echo "ERROR: missing expected packages: $EXPECTED_PACKAGES" >&2; exit 1; }
[ -f "$FINAL_MANIFEST" ] || { echo "ERROR: missing final manifest: $FINAL_MANIFEST" >&2; exit 1; }

base_count=$(grep -c '^Package:' "$BASE_ROOTFS/var/lib/dpkg/status")
base_status_sha=$(sha256sum "$BASE_ROOTFS/var/lib/dpkg/status" | cut -d' ' -f1)
echo "base_package_count=$base_count"
echo "base_status_sha256=$base_status_sha"
[ "$base_count" = "100" ] || { echo "ERROR: T48 base is not 100 packages" >&2; exit 1; }
if [ -e "$BASE_ROOTFS/m2-debs" ] || [ -e "$BASE_ROOTFS/m2-systemd-debs" ] || [ -e "$BASE_ROOTFS/usr/bin/qemu-loongarch64-static" ]; then
  echo "ERROR: T48 base rootfs has staging leftovers" >&2
  exit 1
fi
echo

echo "== copy T48 base rootfs -> T55 rootfs =="
if [ -e "$ROOTFS" ]; then
  echo "RESET_ROOTFS=1: removing target $ROOTFS"
  rm -rf "$ROOTFS"
fi
cp -a "$BASE_ROOTFS" "$ROOTFS"
echo "copied"
echo

run_qemu() {
  env -i \
    PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    HOME=/root LC_ALL=C PAGER=cat TMPDIR=/tmp \
    DEBIAN_FRONTEND=noninteractive \
    chroot "$ROOTFS" /usr/bin/qemu-loongarch64-static "$@"
}

echo "== stage 27 action debs and qemu-user =="
mkdir -p "$ROOTFS/m2-systemd-debs"
cp -a "$QEMU_STATIC" "$ROOTFS/usr/bin/qemu-loongarch64-static"
chmod 755 "$ROOTFS/usr/bin/qemu-loongarch64-static"
while IFS=$'\t' read -r layer package version arch sha deb_rel action origin; do
  [ -n "$layer" ] || continue
  case "$layer" in \#*) continue ;; esac
  src="$REPO/$deb_rel"
  [ -f "$src" ] || { echo "ERROR: missing action deb: $src" >&2; exit 1; }
  install -m 0644 "$src" "$ROOTFS/m2-systemd-debs/$(basename "$deb_rel")"
done < "$INSTALL_LAYERS"
staged_actions=$(find "$ROOTFS/m2-systemd-debs" -maxdepth 1 -type f -name '*.deb' | wc -l | tr -d ' ')
echo "staged_actions=$staged_actions"
[ "$staged_actions" = "27" ] || { echo "ERROR: expected 27 staged action debs" >&2; exit 1; }
echo

echo "== real dpkg layer installs (L16-L22) =="
for layer in 16 17 18 19 20 21 22; do
  mapfile -t layer_targets < <(
    awk -F'\t' -v L="$layer" '
      $1 !~ /^#/ && $1 == L {
        n = split($6, a, "/")
        print "/m2-systemd-debs/" a[n]
      }' "$INSTALL_LAYERS"
  )
  [ "${#layer_targets[@]}" -gt 0 ] || { echo "ERROR: no actions for layer $layer" >&2; exit 1; }
  expected_after=$(awk -F'\t' -v L="$layer" '$1 == L {print $3}' "$LAYER_COUNTS")
  echo "M2_SYSTEMD_DPKG_LAYER_START layer=$layer count=${#layer_targets[@]} expected_installed_after=$expected_after"
  dpkg_out=$(mktemp)
  set +e
  run_qemu /usr/bin/dpkg --force-confdef --force-confold -i "${layer_targets[@]}" > "$dpkg_out" 2>&1
  rc=$?
  set -e
  sed 's/^/M2_SYSTEMD_DPKG_DPKG_OUT=/' "$dpkg_out"
  rm -f "$dpkg_out"
  echo "M2_SYSTEMD_DPKG_LAYER_RC layer=$layer rc=$rc"
  if [ "$rc" -ne 0 ]; then
    echo "M2_SYSTEMD_DPKG_LAYER_FAILED layer=$layer"
    echo "ERROR: dpkg layer $layer failed; staging left in $ROOTFS for diagnosis" >&2
    exit 1
  fi

  set +e
  audit_out=$(run_qemu /usr/bin/dpkg --audit 2>&1)
  audit_rc=$?
  crc_out=$(run_qemu /usr/bin/dpkg -C 2>&1)
  crc_rc=$?
  installed=$(run_qemu /usr/bin/dpkg-query -W -f='${Status}\n' 2>/dev/null | grep -c '^install ok installed$')
  set -e
  if [ "$audit_rc" -eq 0 ] && [ -z "$audit_out" ] && [ "$crc_rc" -eq 0 ] && [ -z "$crc_out" ]; then
    echo "M2_SYSTEMD_DPKG_LAYER_AUDIT_CLEAN layer=$layer yes"
  else
    echo "M2_SYSTEMD_DPKG_LAYER_AUDIT_CLEAN layer=$layer no"
    printf '%s\n' "$audit_out" | sed 's/^/M2_SYSTEMD_DPKG_AUDIT_OUT=/'
    printf '%s\n' "$crc_out" | sed 's/^/M2_SYSTEMD_DPKG_CRC_OUT=/'
    echo "ERROR: layer $layer audit not clean" >&2
    exit 1
  fi
  echo "M2_SYSTEMD_DPKG_LAYER_INSTALLED layer=$layer count=$installed expected=$expected_after"
  if [ "$installed" != "$expected_after" ]; then
    echo "ERROR: layer $layer installed count $installed != $expected_after" >&2
    exit 1
  fi
  echo
done

echo "== final real-dpkg database checks =="
set +e
final_audit_out=$(run_qemu /usr/bin/dpkg --audit 2>&1); final_audit_rc=$?
final_crc_out=$(run_qemu /usr/bin/dpkg -C 2>&1); final_crc_rc=$?
final_installed=$(run_qemu /usr/bin/dpkg-query -W -f='${Status}\n' 2>/dev/null | grep -c '^install ok installed$')
final_total=$(run_qemu /usr/bin/dpkg-query -W -f='${Package}\n' 2>/dev/null | wc -l | tr -d ' ')
run_qemu /usr/bin/dpkg-query -W -f='${Package}\t${Version}\t${Status}\n' 2>/dev/null | LC_ALL=C sort > "$FINAL_PACKAGES"
set -e
if [ "$final_audit_rc" -eq 0 ] && [ -z "$final_audit_out" ] && [ "$final_crc_rc" -eq 0 ] && [ -z "$final_crc_out" ]; then
  echo "M2_SYSTEMD_DPKG_DPKG_AUDIT=clean"
  echo "M2_SYSTEMD_DPKG_DPKG_CRC=clean"
else
  echo "M2_SYSTEMD_DPKG_DPKG_AUDIT=not_clean"
  echo "M2_SYSTEMD_DPKG_DPKG_CRC=not_clean"
  printf '%s\n' "$final_audit_out" | sed 's/^/M2_SYSTEMD_DPKG_AUDIT_OUT=/'
  printf '%s\n' "$final_crc_out" | sed 's/^/M2_SYSTEMD_DPKG_CRC_OUT=/'
  exit 1
fi
echo "M2_SYSTEMD_DPKG_FINAL_COUNT=$final_total"
echo "M2_SYSTEMD_DPKG_FINAL_INSTALLED=$final_installed"
echo "M2_SYSTEMD_DPKG_FINAL_PACKAGES_FILE=$FINAL_PACKAGES"
[ "$final_total" = "125" ] || { echo "ERROR: final package count $final_total != 125" >&2; exit 1; }
[ "$final_installed" = "125" ] || { echo "ERROR: final installed count $final_installed != 125" >&2; exit 1; }

python3 - "$EXPECTED_PACKAGES" "$FINAL_PACKAGES" <<'PY'
import sys
expected_path, actual_path = sys.argv[1], sys.argv[2]
expected = {}
for line in open(expected_path):
    if not line.strip():
        continue
    p, v = line.rstrip("\n").split("\t", 1)
    expected[p] = v
actual = {}
bad = 0
for line in open(actual_path):
    if not line.strip():
        continue
    p, v, status = line.rstrip("\n").split("\t", 2)
    actual[p] = (v, status)
    if status != "install ok installed":
        bad += 1
missing = sorted(set(expected) - set(actual))
extra = sorted(set(actual) - set(expected))
mismatch = sorted(p for p in expected if p in actual and actual[p][0] != expected[p])
print(f"expected_packages={len(expected)} actual_packages={len(actual)} status_bad={bad}")
print(f"missing_packages={len(missing)} {missing[:10]}")
print(f"extra_packages={len(extra)} {extra[:10]}")
print(f"version_mismatches={len(mismatch)} {mismatch[:10]}")
if missing or extra or mismatch or bad or len(expected) != 125:
    sys.exit(1)
print("M2_SYSTEMD_DPKG_DB_MATCH=yes")
PY
echo "M2_SYSTEMD_DPKG_DB_OK"
echo

echo "== remove staging/qemu-user; final rootfs must be clean =="
rm -rf "$ROOTFS/m2-systemd-debs"
rm -f "$ROOTFS/usr/bin/qemu-loongarch64-static"
if [ -d "$ROOTFS/m2-systemd-debs" ] || [ -e "$ROOTFS/m2-systemd-debs" ] || [ -e "$ROOTFS/usr/bin/qemu-loongarch64-static" ]; then
  echo "ERROR: staging left in final rootfs" >&2
  exit 1
fi
if [ -e "$ROOTFS/m2-debs" ]; then
  echo "ERROR: inherited m2-debs in final rootfs" >&2
  exit 1
fi
echo "staging_remaining=0"
echo

echo "== T48 ELF/package audit on the 125-package merged rootfs =="
set +e
M2_APT_MANIFEST="$FINAL_MANIFEST" \
M2_APT_ROOTFS="$ROOTFS" \
M2_APT_AUDIT_OUT="$AUDIT_OUT" \
python3 "$EXPERIMENTAL_AUDIT"
audit_rc=$?
set -e
echo "M2_SYSTEMD_DPKG_T48_AUDIT_RC=$audit_rc"
if [ "$audit_rc" -eq 0 ]; then
  echo "M2_SYSTEMD_DPKG_T48_AUDIT=PASS"
else
  echo "M2_SYSTEMD_DPKG_T48_AUDIT=FAIL_OR_WARN"
fi
echo

echo "== systemd fixtures =="
if [ -L "$ROOTFS/usr/sbin/init" ]; then
  echo "systemd_sysv_init_link=$(readlink "$ROOTFS/usr/sbin/init")"
else
  echo "ERROR: systemd-sysv did not provide /usr/sbin/init" >&2
  exit 1
fi
if [ ! -e "$ROOTFS/usr/lib/systemd/systemd" ]; then
  echo "ERROR: /usr/lib/systemd/systemd missing" >&2
  exit 1
fi
rm -f "$ROOTFS/init"
ln -s /sbin/init "$ROOTFS/init"
for d in \
  etc/systemd/system \
  etc/systemd/system/multi-user.target.wants \
  etc/dbus-1 \
  etc/dbus-1/system.d \
  etc/dbus-1/session.d \
  run/dbus \
  var/lib/dbus \
  usr/local/sbin \
  usr/lib/tmpfiles.d; do
  mkdir -p "$ROOTFS/$d"
done
printf '%s\n' "$MACHINE_ID" > "$ROOTFS/etc/machine-id"
chmod 0444 "$ROOTFS/etc/machine-id"
rm -f "$ROOTFS/var/lib/dbus/machine-id"
ln -s /etc/machine-id "$ROOTFS/var/lib/dbus/machine-id"
printf '%s\n' "$HOSTNAME_T55" > "$ROOTFS/etc/hostname"
ln -sfn /usr/lib/systemd/system/multi-user.target "$ROOTFS/etc/systemd/system/default.target"
cat > "$ROOTFS/usr/lib/tmpfiles.d/m2-systemd-dpkg.conf" <<'EOF'
d /run/dbus 0755 messagebus messagebus -
EOF

install -m 0755 "$SMOKE_SRC" "$ROOTFS/usr/local/sbin/m2-systemd-dpkg-smoke.sh"
install -m 0644 "$EXPECTED_PACKAGES" "$ROOTFS/etc/m2-systemd-dpkg-expected.tsv"
install -m 0644 "$FINAL_MANIFEST" "$ROOTFS/etc/m2-systemd-dpkg-install-manifest.csv"

cat > "$ROOTFS/etc/systemd/system/m2-systemd-dpkg-smoke.service" <<'EOF'
[Unit]
Description=M2 T55 real-dpkg + systemd integration smoke markers
Wants=dbus.service dbus.socket systemd-udevd.service systemd-modules-load.service
After=chrony.service dbus.service dbus.socket systemd-udevd.service systemd-modules-load.service

[Service]
Type=simple
ExecStart=/usr/local/sbin/m2-systemd-dpkg-smoke.sh
StandardOutput=append:/dev/console
StandardError=append:/dev/console

[Install]
WantedBy=multi-user.target
EOF
ln -sfn ../m2-systemd-dpkg-smoke.service \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/m2-systemd-dpkg-smoke.service"

# The stock chrony.service ExecStart uses /bin/sh.  This loong64 dash has
# DT_TEXTREL and cannot be loaded under the unit's stock memory-write-execute
# policy.  Invoke chronyd directly (it has no TEXTREL); retain the unit's
# memory policy unchanged.  No console drop-in is added.
mkdir -p "$ROOTFS/etc/systemd/system/chrony.service.d"
cat > "$ROOTFS/etc/systemd/system/chrony.service.d/10-t55-direct-chronyd.conf" <<'EOF'
# T55: avoid the non-PIE dash shell wrapper while keeping the stock memory
# write/execute restriction in chrony.service enabled.
[Service]
ExecStart=
ExecStart=!/usr/sbin/chronyd $DAEMON_OPTS
EOF
echo "M2_SYSTEMD_DPKG_CHRONY_EXEC_DROPIN=yes"

if find "$ROOTFS/etc/systemd/system" "$ROOTFS/usr/lib/systemd/system" \
  -name 't49-console.conf' -print -quit 2>/dev/null | grep -q .; then
  echo "ERROR: a t49-console.conf drop-in exists in the T55 rootfs" >&2
  exit 1
fi
if grep -R -q 'MemoryDenyWriteExecute=no' \
  "$ROOTFS/etc/systemd/system" "$ROOTFS/usr/lib/systemd/system" 2>/dev/null; then
  echo "ERROR: MemoryDenyWriteExecute=no exists in the T55 rootfs" >&2
  exit 1
fi
echo "M2_SYSTEMD_DPKG_NO_MDWX_OFF=yes"
echo "M2_SYSTEMD_DPKG_NO_T49_CONSOLE_DROPINS=yes"
echo "machine_id=$MACHINE_ID hostname=$HOSTNAME_T55"
echo "default_target=$(readlink "$ROOTFS/etc/systemd/system/default.target")"

echo "== core unit / enable-link checks =="
for u in \
  usr/lib/systemd/system/dbus.service \
  usr/lib/systemd/system/dbus.socket \
  usr/lib/systemd/system/systemd-udevd.service \
  usr/lib/systemd/system/systemd-modules-load.service \
  usr/lib/systemd/system/systemd-journald.service \
  usr/lib/systemd/system/systemd-sysusers.service \
  usr/lib/systemd/system/systemd-tmpfiles-setup.service \
  usr/lib/systemd/system/kmod-static-nodes.service; do
  if [ -e "$ROOTFS/$u" ] || [ -L "$ROOTFS/$u" ]; then
    echo "unit_present $u"
  else
    echo "unit_MISSING $u"
  fi
done
for link in \
  usr/lib/systemd/system/multi-user.target.wants/dbus.service \
  usr/lib/systemd/system/sockets.target.wants/dbus.socket \
  usr/lib/systemd/system/sysinit.target.wants/systemd-udevd.service \
  usr/lib/systemd/system/sysinit.target.wants/systemd-modules-load.service \
  usr/lib/systemd/system/sysinit.target.wants/kmod-static-nodes.service \
  usr/lib/systemd/system/sysinit.target.wants/systemd-sysusers.service \
  usr/lib/systemd/system/sysinit.target.wants/systemd-tmpfiles-setup.service \
  etc/systemd/system/multi-user.target.wants/chrony.service \
  etc/systemd/system/timers.target.wants/apt-daily.timer \
  etc/systemd/system/timers.target.wants/apt-daily-upgrade.timer; do
  if [ -L "$ROOTFS/$link" ] || [ -e "$ROOTFS/$link" ]; then
    echo "enable_link_present $link"
  else
    echo "enable_link_MISSING $link"
  fi
done
echo

echo "== readelf PIE check (T52) =="
if readelf -h "$ROOTFS/usr/lib/systemd/systemd" | grep -q 'Type:.*DYN'; then
  echo "M2_SYSTEMD_DPKG_SYSTEMD_PIE=yes"
else
  echo "M2_SYSTEMD_DPKG_SYSTEMD_PIE=no"
fi
textrel=$(readelf -d "$ROOTFS/usr/lib/systemd/systemd" 2>/dev/null | grep -c TEXTREL || true)
echo "M2_SYSTEMD_DPKG_SYSTEMD_TEXTREL_COUNT=$textrel"
echo

echo "== pack initramfs =="
rm -f "$INITRAMFS"
( cd "$ROOTFS" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 ) > "$INITRAMFS"
ls -lh "$INITRAMFS"
sha256sum "$INITRAMFS" | tee "$INITRAMFS_SHA"
sha256sum "$ROOTFS/var/lib/dpkg/status" | tee "$ROOTFS_STATUS_SHA"
echo "initramfs_bytes=$(stat -c %s "$INITRAMFS")"
echo "rootfs_size=$(du -sh "$ROOTFS" | cut -f1)"
echo "rootfs_package_count=$(grep -c '^Package:' "$ROOTFS/var/lib/dpkg/status")"

final_base_status_sha=$(sha256sum "$BASE_ROOTFS/var/lib/dpkg/status" | cut -d' ' -f1)
if [ "$final_base_status_sha" != "$base_status_sha" ]; then
  echo "ERROR: T48 base status changed during T55" >&2
  exit 1
fi
echo "t48_base_untouched=yes"
echo "M2_SYSTEMD_DPKG_ROOTFS_BUILD_OK"
