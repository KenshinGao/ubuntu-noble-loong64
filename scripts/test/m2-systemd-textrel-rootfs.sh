#!/usr/bin/env bash
# T52: assemble a dedicated systemd staging rootfs/initramfs from the PIE
# candidate systemd debs, without MemoryDenyWriteExecute=no drop-ins.
#
# - Copies data/processed/rootfs-w3-m2-closure to a NEW directory
#   data/processed/rootfs-w3-m2-systemd-t52; original rootfs directories,
#   accepted T49 staging outputs and T46/T52 build artifacts are never modified.
# - Extraction-only overlay (dpkg-deb -x): no maintainer scripts, no dpkg DB.
# - Uses the T52 PIE systemd candidate debs under data/processed/m2-t52/systemd
#   (all except libnss-mymachines, which needs unbuilt systemd-container),
#   T46 kmod/libkmod2, T46 dbus runtime set, util-linux+login (so the serial
#   getty has /sbin/agetty and /bin/login), and the runtime helpers they need.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BASE_ROOTFS="${BASE_ROOTFS:-$REPO/data/processed/rootfs-w3-m2-closure}"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-w3-m2-systemd-t52}"
INITRAMFS="${INITRAMFS:-$REPO/data/processed/m2-systemd-t52-initramfs.cpio.gz}"
LOG="${LOG:-$REPO/reports/work/m2-systemd-t52-rootfs.log}"
CHECK_PY="${CHECK_PY:-$REPO/scripts/test/m2-systemd-qemu-check.py}"
CLOSURE_MANIFEST="${CLOSURE_MANIFEST:-$REPO/reports/work/m2-systemd-t52-closure.tsv}"
INITRAMFS_SHA="${INITRAMFS_SHA:-$REPO/reports/work/m2-systemd-t52-initramfs.sha256}"
PKG_LIST_COPY="${PKG_LIST_COPY:-$REPO/reports/work/m2-systemd-t52-packages.tsv}"
W3="${W3:-$REPO/data/processed/w3-build}"
SYSTEMD_DEB_DIR="${SYSTEMD_DEB_DIR:-$REPO/data/processed/m2-t52/systemd}"
MACHINE_ID="${MACHINE_ID:-b7a4f2d1c3e59087654321abcdef1234}"

# Refuse to touch the protected source/staging rootfs directories.
for protected in \
  "$REPO/data/processed/rootfs-w3" \
  "$REPO/data/processed/rootfs-w3-boot" \
  "$REPO/data/processed/rootfs-w3-m2" \
  "$REPO/data/processed/rootfs-w3-m2-closure" \
  "$REPO/data/processed/rootfs-w3-m2-systemd" \
  "$REPO/data/processed/rootfs-w3-m2-apt"; do
  if [ "$ROOTFS" = "$protected" ]; then
    echo "ERROR: refusing to overwrite protected rootfs: $ROOTFS" >&2
    exit 1
  fi
done
case "$ROOTFS" in
  "$REPO/data/processed/"*) : ;;
  *) echo "ERROR: ROOTFS must be under $REPO/data/processed: $ROOTFS" >&2; exit 1 ;;
esac
[ -d "$BASE_ROOTFS" ] || { echo "ERROR: missing base rootfs: $BASE_ROOTFS" >&2; exit 1; }
[ -d "$W3" ] || { echo "ERROR: missing W3 build tree: $W3" >&2; exit 1; }
[ -d "$SYSTEMD_DEB_DIR" ] || { echo "ERROR: missing candidate systemd deb dir: $SYSTEMD_DEB_DIR" >&2; exit 1; }
[ -f "$CHECK_PY" ] || { echo "ERROR: missing checker: $CHECK_PY" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$INITRAMFS")" "$(dirname "$CLOSURE_MANIFEST")"
exec > >(tee "$LOG") 2>&1
echo "# M2 T52 systemd staging rootfs build (PIE candidates; no MDWX drop-ins)"
echo "date: $(date -Is)"
echo "base_rootfs: $BASE_ROOTFS"
echo "rootfs: $ROOTFS"
echo "initramfs: $INITRAMFS"
echo "w3_build_tree: $W3"
echo "systemd_deb_dir: $SYSTEMD_DEB_DIR"
echo

DEBS=()
add_glob() {
  local pat="$1"
  local -a matches=( $pat )
  if [ "${#matches[@]}" -ne 1 ] || [ ! -f "${matches[0]}" ]; then
    echo "ERROR: expected exactly one existing .deb for: $pat" >&2
    echo "       matches: ${matches[*]:-<none>}" >&2
    exit 1
  fi
  DEBS+=("${matches[0]}")
}

echo "== collect overlay debs =="
# systemd 19-deb set minus libnss-mymachines (needs unbuilt systemd-container).
SYSTEMD_PKGS=(
  systemd libsystemd0 libudev1 libsystemd-shared libsystemd-dev libudev-dev
  systemd-dev systemd-oomd systemd-resolved systemd-sysv systemd-timesyncd
  systemd-standalone-sysusers systemd-standalone-tmpfiles
  libnss-myhostname libnss-resolve libnss-systemd libpam-systemd udev
)
for p in "${SYSTEMD_PKGS[@]}"; do
  add_glob "$SYSTEMD_DEB_DIR/${p}_*.deb"
done
add_glob "$W3/kmod/kmod_*.deb"
add_glob "$W3/kmod/libkmod2_*.deb"
for p in dbus dbus-bin dbus-daemon dbus-system-bus-common \
         dbus-session-bus-common dbus-user-session libdbus-1-3; do
  add_glob "$W3/dbus/${p}_*.deb"
done
for p in mount libfdisk1 libblkid1 libmount1 libsmartcols1 libuuid1; do
  add_glob "$W3/util-linux/${p}_*.deb"
done
add_glob "$W3/util-linux/util-linux_*.deb"
add_glob "$W3/shadow/login_*.deb"
add_glob "$W3/expat/libexpat1_*.deb"
add_glob "$W3/libgcrypt20/libgcrypt20_*.deb"
add_glob "$W3/libgpg-error/libgpg-error0_*.deb"
add_glob "$W3/pam/libpam-runtime_*.deb"

echo "overlay_deb_count=${#DEBS[@]}"
for deb in "${DEBS[@]}"; do
  echo "  $(basename "$deb")"
done
echo
echo "excluded: libnss-mymachines (requires systemd-container, not built under stage1)"
echo "excluded: libdbus-1-dev, libkmod-dev, dbus-x11 (not needed for runtime smoke)"
echo

echo "== copy base rootfs -> new staging rootfs =="
rm -rf "$ROOTFS"
cp -a "$BASE_ROOTFS" "$ROOTFS"
echo "copy done"
echo
echo "== extraction-only overlay =="
for deb in "${DEBS[@]}"; do
  dpkg-deb -x "$deb" "$ROOTFS"
done
echo "overlay extracted"
echo

# The inherited rootfs-w3-m2-closure contains one stray host x86-64 ELF
# (/usr/bin/locale-check) from the cross-runtime input; it is unusable in a
# LoongArch rootfs and is not needed at boot.  Remove it only from this new
# staging copy, never from the original rootfs.
if [ -f "$ROOTFS/usr/bin/locale-check" ] && file "$ROOTFS/usr/bin/locale-check" | grep -q 'x86-64'; then
  echo "removing stray x86-64 baseline ELF: /usr/bin/locale-check"
  rm -f "$ROOTFS/usr/bin/locale-check"
fi

echo "== configure systemd init/dirs/state =="
rm -f "$ROOTFS/init"
# /sbin is a symlink to usr/sbin in the base rootfs.  Make the init path an
# explicit symlink to the target systemd binary; also provide /init fallback.
ln -sfn /usr/lib/systemd/systemd "$ROOTFS/usr/sbin/init"
ln -s /sbin/init "$ROOTFS/init"
[ -L "$ROOTFS/sbin/init" ] || { echo "ERROR: /sbin/init is not a symlink" >&2; exit 1; }
[ "$(readlink "$ROOTFS/sbin/init")" = "/usr/lib/systemd/systemd" ] || {
  echo "ERROR: /sbin/init target is not /usr/lib/systemd/systemd: $(readlink "$ROOTFS/sbin/init")" >&2
  exit 1
}
[ -x "$ROOTFS/usr/lib/systemd/systemd" ] || { echo "ERROR: /usr/lib/systemd/systemd missing" >&2; exit 1; }
echo "init: /sbin/init -> $(readlink "$ROOTFS/sbin/init"); /init -> $(readlink "$ROOTFS/init")"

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
printf 'loong64-m2-systemd\n' > "$ROOTFS/etc/hostname"
ln -sfn /usr/lib/systemd/system/multi-user.target "$ROOTFS/etc/systemd/system/default.target"
echo "machine-id: $MACHINE_ID"

# Ensure /run/dbus exists even on a fresh boot where /run is a new tmpfs.
cat > "$ROOTFS/usr/lib/tmpfiles.d/m2-systemd-qemu.conf" <<'EOF'
d /run/dbus 0755 messagebus messagebus -
EOF

cat > "$ROOTFS/usr/local/sbin/m2-systemd-smoke.sh" <<'EOF'
#!/bin/sh
# T49 QEMU smoke marker collector.  This script runs from a Type=simple unit,
# so polling for is-system-running does not hold the multi-user boot job open.
exec >/dev/console 2>&1
printf 'M2_SYSTEMD_QEMU_SMOKE_START\n'
printf 'M2_SYSTEMD_PID1_COMM=%s\n' "$(cat /proc/1/comm 2>/dev/null)"
printf 'M2_SYSTEMD_PID1_EXE=%s\n' "$(readlink /proc/1/exe 2>/dev/null)"
ver=$(/usr/lib/systemd/systemd --version 2>&1 | sed -n '1p')
printf 'M2_SYSTEMD_VERSION=%s\n' "$ver"

state=unknown
i=0
while [ "$i" -lt 90 ]; do
  state=$(systemctl is-system-running 2>&1)
  case "$state" in
    running|degraded|maintenance) break ;;
  esac
  if [ "$state" != "starting" ]; then break; fi
  sleep 1
  i=$((i + 1))
done
printf 'M2_SYSTEMD_IS_SYSTEM_RUNNING=%s\n' "$state"

j=0
while [ "$j" -lt 30 ]; do
  if [ -S /run/dbus/system_bus_socket ]; then break; fi
  sleep 1
  j=$((j + 1))
done
if [ -S /run/dbus/system_bus_socket ]; then
  printf 'M2_SYSTEMD_DBUS_SOCKET=yes\n'
else
  printf 'M2_SYSTEMD_DBUS_SOCKET=no\n'
fi
printf 'M2_SYSTEMD_DBUS_SERVICE_STATE=%s\n' "$(systemctl is-active dbus.service 2>&1)"
printf 'M2_SYSTEMD_DBUS_SOCKET_STATE=%s\n' "$(systemctl is-active dbus.socket 2>&1)"
printf 'M2_SYSTEMD_UDEV_STATE=%s\n' "$(systemctl is-active systemd-udevd.service 2>&1)"
printf 'M2_SYSTEMD_MODULES_LOAD_STATE=%s\n' "$(systemctl is-active systemd-modules-load.service 2>&1)"
printf 'M2_SYSTEMD_KMOD_STATIC_NODES_STATE=%s\n' "$(systemctl is-active kmod-static-nodes.service 2>&1)"
printf 'M2_SYSTEMD_JOURNALD_STATE=%s\n' "$(systemctl is-active systemd-journald.service 2>&1)"
printf 'M2_SYSTEMD_SYSUSERS_STATE=%s\n' "$(systemctl is-active systemd-sysusers.service 2>&1)"
printf 'M2_SYSTEMD_TMPFILES_STATE=%s\n' "$(systemctl is-active systemd-tmpfiles-setup.service 2>&1)"
if [ -x /usr/lib/systemd/systemd-modules-load ]; then
  printf 'M2_SYSTEMD_MODULES_LOAD_BINARY=yes\n'
else
  printf 'M2_SYSTEMD_MODULES_LOAD_BINARY=no\n'
fi
if [ -x /usr/bin/kmod ]; then
  printf 'M2_SYSTEMD_KMOD_BINARY=yes\n'
else
  printf 'M2_SYSTEMD_KMOD_BINARY=no\n'
fi
if [ -e /usr/lib/systemd/system/kmod.service ]; then
  printf 'M2_SYSTEMD_KMOD_SERVICE_UNIT=yes\n'
else
  printf 'M2_SYSTEMD_KMOD_SERVICE_UNIT=no\n'
fi
kver=$(/usr/bin/kmod --version 2>&1 | sed -n '1p')
printf 'M2_SYSTEMD_KMOD_VERSION=%s\n' "$kver"
if grep -q '^messagebus:' /etc/passwd 2>/dev/null; then
  printf 'M2_SYSTEMD_MESSAGEBUS_USER=yes\n'
else
  printf 'M2_SYSTEMD_MESSAGEBUS_USER=no\n'
fi
if dbus-send --system --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.GetId >/tmp/m2-dbus-ping.out 2>/tmp/m2-dbus-ping.err; then
  printf 'M2_SYSTEMD_DBUS_PING_OK=yes\n'
  printf 'M2_SYSTEMD_DBUS_ID=%s\n' "$(sed -n 's/.*string "\(.*\)"/\1/p' /tmp/m2-dbus-ping.out)"
else
  printf 'M2_SYSTEMD_DBUS_PING_OK=no\n'
  sed -n '1,5p' /tmp/m2-dbus-ping.err | sed 's/^/M2_SYSTEMD_DBUS_PING_ERR=/'
fi
printf 'M2_SYSTEMD_FAILED_UNITS_BEGIN\n'
systemctl --failed --no-pager --plain --no-legend 2>&1
printf 'M2_SYSTEMD_FAILED_UNITS_END\n'
printf 'M2_SYSTEMD_QEMU_DONE\n'
sync 2>/dev/null || true
EOF
chmod 755 "$ROOTFS/usr/local/sbin/m2-systemd-smoke.sh"

cat > "$ROOTFS/etc/systemd/system/m2-systemd-smoke.service" <<'EOF'
[Unit]
Description=M2 T49 systemd QEMU smoke markers
Wants=dbus.service dbus.socket systemd-udevd.service systemd-modules-load.service
After=dbus.service dbus.socket systemd-udevd.service systemd-modules-load.service

[Service]
Type=simple
ExecStart=/usr/local/sbin/m2-systemd-smoke.sh
StandardOutput=append:/dev/console
StandardError=append:/dev/console

[Install]
WantedBy=multi-user.target
EOF
ln -sfn ../m2-systemd-smoke.service \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/m2-systemd-smoke.service"

# T52 intentionally installs NO MemoryDenyWriteExecute=no (or console) drop-ins:
# the PIE rebuilt systemd binaries must start journald/udevd/logind with their
# stock MemoryDenyWriteExecute=yes security policy.
echo "smoke unit: /etc/systemd/system/m2-systemd-smoke.service"
for u in dbus.service dbus.socket systemd-udevd.service systemd-modules-load.service \
         kmod-static-nodes.service systemd-sysusers.service systemd-tmpfiles-setup.service \
         systemd-journald.service; do
  if [ -e "$ROOTFS/usr/lib/systemd/system/$u" ]; then
    echo "unit_present $u"
  else
    echo "unit_MISSING $u"
  fi
done
for link in \
  "$ROOTFS/usr/lib/systemd/system/multi-user.target.wants/dbus.service" \
  "$ROOTFS/usr/lib/systemd/system/sockets.target.wants/dbus.socket" \
  "$ROOTFS/usr/lib/systemd/system/sysinit.target.wants/systemd-udevd.service" \
  "$ROOTFS/usr/lib/systemd/system/sysinit.target.wants/systemd-modules-load.service" \
  "$ROOTFS/usr/lib/systemd/system/sysinit.target.wants/kmod-static-nodes.service" \
  "$ROOTFS/usr/lib/systemd/system/sysinit.target.wants/systemd-sysusers.service" \
  "$ROOTFS/usr/lib/systemd/system/sysinit.target.wants/systemd-tmpfiles-setup.service"; do
  if [ -L "$link" ] || [ -e "$link" ]; then
    echo "enable_link_present ${link#"$ROOTFS"}"
  else
    echo "enable_link_MISSING ${link#"$ROOTFS"}"
  fi
done
echo

echo "== write overlay package manifest =="
PKG_MANIFEST="$ROOTFS/etc/m2-systemd-staging-packages.txt"
{
  echo "# M2 T49 systemd staging rootfs overlay packages (dpkg-deb -x; no dpkg database)"
  echo "# base_rootfs: $BASE_ROOTFS"
  echo "# format: package<TAB>version<TAB>arch<TAB>sha256<TAB>source_deb"
  for deb in "${DEBS[@]}"; do
    pkg=$(dpkg-deb -f "$deb" Package)
    ver=$(dpkg-deb -f "$deb" Version)
    arch=$(dpkg-deb -f "$deb" Architecture)
    sha=$(sha256sum "$deb" | cut -d' ' -f1)
    printf '%s\t%s\t%s\t%s\t%s\n' "$pkg" "$ver" "$arch" "$sha" "$deb"
  done
  echo "# excluded: libnss-mymachines (Depends: systemd-container, not built in stage1)"
} > "$PKG_MANIFEST"
cp "$PKG_MANIFEST" "$PKG_LIST_COPY"
echo "packages: ${#DEBS[@]}; manifest: $PKG_MANIFEST"
echo

echo "== static dependency + ELF closure audit =="
python3 "$CHECK_PY" \
  --rootfs "$ROOTFS" \
  --base-rootfs "$BASE_ROOTFS" \
  --packages "$PKG_MANIFEST" \
  --out "$CLOSURE_MANIFEST"
echo

echo "== build initramfs =="
( cd "$ROOTFS" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 ) > "$INITRAMFS"
ls -lh "$INITRAMFS"
sha256sum "$INITRAMFS" | tee "$INITRAMFS_SHA"
echo "initramfs_bytes=$(stat -c %s "$INITRAMFS")"
echo "ROOTFS_SIZE=$(du -sh "$ROOTFS" | cut -f1)"
echo "M2_SYSTEMD_ROOTFS_BUILD_OK"
