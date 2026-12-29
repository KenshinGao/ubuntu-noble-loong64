#!/bin/sh
# T62 target-side verification for the T60 full rootfs copy with a signed local
# APT repository.  Runs from m3-apt-smoke.service after multi-user boot.
# Deliberately non-fatal: records markers and exits 0.
exec >/dev/console 2>&1
export DEBIAN_FRONTEND=noninteractive

EXPECTED_PACKAGES=140

printf 'M2_SYSTEMD_QEMU_SMOKE_START\n'
printf 'M2_SYSTEMD_DPKG_SMOKE_START\n'
printf 'M2_SYSTEMD_DASH_SMOKE_START\n'
printf 'M2_SYSTEMD_UEFI_T60_SMOKE_START\n'
printf 'M3_APT_SMOKE_START\n'
printf 'M2_SYSTEMD_PID1_COMM=%s\n' "$(cat /proc/1/comm 2>/dev/null)"
printf 'M2_SYSTEMD_PID1_EXE=%s\n' "$(readlink /proc/1/exe 2>/dev/null)"
ver=$(/usr/lib/systemd/systemd --version 2>&1 | sed -n '1p')
printf 'M2_SYSTEMD_VERSION=%s\n' "$ver"
if /bin/sh -c 'exit 0' >/dev/null 2>&1; then
  printf 'M2_SYSTEMD_DASH_SH_OK=yes\n'
else
  printf 'M2_SYSTEMD_DASH_SH_OK=no\n'
fi

state=unknown
i=0
while [ "$i" -lt 120 ]; do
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

# ---------------------------------------------------------------------------
# Real dpkg database checks (T48 100 + T52 25 new packages = 125).
# ---------------------------------------------------------------------------
dpkg_total=$(dpkg-query -W -f='${Package}\n' 2>/dev/null | wc -l | tr -d ' ')
dpkg_installed=$(dpkg-query -W -f='${Status}\n' 2>/dev/null | grep -c '^install ok installed$')
printf 'M2_SYSTEMD_DPKG_PACKAGE_COUNT=%s\n' "$dpkg_total"
printf 'M2_SYSTEMD_DPKG_INSTALLED=%s\n' "$dpkg_installed"
printf 'M2_SYSTEMD_DPKG_EXPECTED=%s\n' "$EXPECTED_PACKAGES"
if [ "$dpkg_total" = "$EXPECTED_PACKAGES" ] && [ "$dpkg_installed" = "$EXPECTED_PACKAGES" ]; then
  printf 'M2_SYSTEMD_DPKG_COUNTS_OK=yes\n'
else
  printf 'M2_SYSTEMD_DPKG_COUNTS_OK=no\n'
fi

pkg_list=missing_expected_file
if [ -r /etc/m2-systemd-uefi-t60-expected.tsv ]; then
  dpkg-query -W -f='${Package}\t${Version}\n' 2>/dev/null | sort >/tmp/m2-dpkg-actual.tsv
  stats=$(awk -F'\t' '
    NR==FNR { want[$1]=$2; next }
    { act[$1]=$2 }
    END {
      missing=0; mismatch=0; extra=0
      for (p in want) {
        if (!(p in act)) missing++
        else if (act[p] != want[p]) mismatch++
      }
      for (p in act) if (!(p in want)) extra++
      print missing, mismatch, extra
    }' /etc/m2-systemd-uefi-t60-expected.tsv /tmp/m2-dpkg-actual.tsv)
  set -- $stats
  pkg_missing=${1:-x}
  pkg_mismatch=${2:-x}
  pkg_extra=${3:-x}
  printf 'M2_SYSTEMD_DPKG_PACKAGE_MISSING=%s\n' "$pkg_missing"
  printf 'M2_SYSTEMD_DPKG_PACKAGE_MISMATCH=%s\n' "$pkg_mismatch"
  printf 'M2_SYSTEMD_DPKG_PACKAGE_EXTRA=%s\n' "$pkg_extra"
  if [ "$pkg_missing" = 0 ] && [ "$pkg_mismatch" = 0 ] && [ "$pkg_extra" = 0 ]; then
    pkg_list=exact
  else
    pkg_list=mismatch
  fi
fi
printf 'M2_SYSTEMD_DPKG_PACKAGE_LIST=%s\n' "$pkg_list"

audit_out=$(dpkg --audit 2>&1)
audit_rc=$?
if [ "$audit_rc" -eq 0 ] && [ -z "$audit_out" ]; then
  printf 'M2_SYSTEMD_DPKG_AUDIT=clean\n'
else
  printf 'M2_SYSTEMD_DPKG_AUDIT=not_clean rc=%s\n' "$audit_rc"
  printf '%s\n' "$audit_out" | sed -n '1,30p' | sed 's/^/M2_SYSTEMD_DPKG_AUDIT_OUT=/'
fi
crc_out=$(dpkg -C 2>&1)
crc_rc=$?
if [ "$crc_rc" -eq 0 ] && [ -z "$crc_out" ]; then
  printf 'M2_SYSTEMD_DPKG_CRC=clean\n'
else
  printf 'M2_SYSTEMD_DPKG_CRC=not_clean rc=%s\n' "$crc_rc"
  printf '%s\n' "$crc_out" | sed -n '1,30p' | sed 's/^/M2_SYSTEMD_DPKG_CRC_OUT=/'
fi

printf 'M2_SYSTEMD_DPKG_SYSTEMD_VERSION=%s\n' "$(dpkg-query -W -f='${Version}' systemd 2>/dev/null)"
printf 'M2_SYSTEMD_DPKG_CHRONY_STATUS=%s\n' "$(dpkg-query -W -f='${Status}' chrony 2>/dev/null)"
printf 'M2_SYSTEMD_DPKG_CHRONY_VERSION=%s\n' "$(dpkg-query -W -f='${Version}' chrony 2>/dev/null)"
printf 'M2_SYSTEMD_DPKG_APT_VERSION=%s\n' "$(dpkg-query -W -f='${Version}' apt 2>/dev/null)"
printf 'M2_SYSTEMD_DPKG_LIBPAM_RUNTIME_VERSION=%s\n' "$(dpkg-query -W -f='${Version}' libpam-runtime 2>/dev/null)"

# ---------------------------------------------------------------------------
# Chrony package/account/config/service checks.
# ---------------------------------------------------------------------------
if grep -q '^_chrony:' /etc/passwd 2>/dev/null; then
  printf 'M2_SYSTEMD_DPKG_CHRONY_ACCOUNT=yes\n'
else
  printf 'M2_SYSTEMD_DPKG_CHRONY_ACCOUNT=no\n'
fi
if grep -q '^_chrony:' /etc/group 2>/dev/null; then
  printf 'M2_SYSTEMD_DPKG_CHRONY_GROUP=yes\n'
else
  printf 'M2_SYSTEMD_DPKG_CHRONY_GROUP=no\n'
fi
if [ -r /etc/chrony/chrony.conf ]; then
  printf 'M2_SYSTEMD_DPKG_CHRONY_CONFIG=yes\n'
else
  printf 'M2_SYSTEMD_DPKG_CHRONY_CONFIG=no\n'
fi
if [ -r /etc/chrony/chrony.keys ]; then
  printf 'M2_SYSTEMD_DPKG_CHRONY_KEYS=yes\n'
else
  printf 'M2_SYSTEMD_DPKG_CHRONY_KEYS=no\n'
fi
if [ -d /var/lib/chrony ]; then
  printf 'M2_SYSTEMD_DPKG_CHRONY_STATE_DIR=yes\n'
else
  printf 'M2_SYSTEMD_DPKG_CHRONY_STATE_DIR=no\n'
fi
# T57: the T55 direct-exec drop-in, and every other chrony drop-in, must be
# absent; stock chrony.service must still be using its packaged shell wrapper.
if [ -e /etc/systemd/system/chrony.service.d/10-t55-direct-chronyd.conf ]; then
  printf 'M2_SYSTEMD_DASH_NO_T55_DROPIN=no\n'
else
  printf 'M2_SYSTEMD_DASH_NO_T55_DROPIN=yes\n'
fi
chrony_dropins=0
for f in /etc/systemd/system/chrony.service.d/*.conf /usr/lib/systemd/system/chrony.service.d/*.conf; do
  [ -e "$f" ] || continue
  chrony_dropins=$((chrony_dropins + 1))
done
if [ "$chrony_dropins" -eq 0 ]; then
  printf 'M2_SYSTEMD_DASH_NO_CHRONY_DROPINS=yes\n'
else
  printf 'M2_SYSTEMD_DASH_NO_CHRONY_DROPINS=no\n'
fi
chrony_exec=$(systemctl show chrony.service -p ExecStart --value 2>/dev/null)
case "$chrony_exec" in
  *chronyd-starter.sh*) printf 'M2_SYSTEMD_DASH_CHRONY_STOCK_WRAPPER=yes\n' ;;
  *) printf 'M2_SYSTEMD_DASH_CHRONY_STOCK_WRAPPER=no\n' ;;
esac
printf 'M2_SYSTEMD_DASH_CHRONY_EXEC_START=%s\n' "$chrony_exec"
printf 'M2_SYSTEMD_DPKG_CHRONY_MDWX=%s\n' "$(systemctl show chrony.service -p MemoryDenyWriteExecute --value 2>/dev/null)"
chronyd_print_rc=0
/usr/sbin/chronyd -p >/tmp/m2-chronyd-print.out 2>&1 || chronyd_print_rc=$?
printf 'M2_SYSTEMD_DPKG_CHRONYD_PRINT_RC=%s\n' "$chronyd_print_rc"

chrony_enabled=$(systemctl is-enabled chrony.service 2>&1)
printf 'M2_SYSTEMD_DPKG_CHRONY_ENABLED=%s\n' "$chrony_enabled"

chrony_state=$(systemctl is-active chrony.service 2>&1)
j=0
while [ "$j" -lt 20 ]; do
  case "$chrony_state" in active|failed|inactive) break ;; esac
  sleep 1
  j=$((j + 1))
  chrony_state=$(systemctl is-active chrony.service 2>&1)
done
chrony_boot_state=$chrony_state
chrony_start_rc=0
if [ "$chrony_state" != "active" ]; then
  timeout 20 systemctl start chrony.service >/tmp/m2-chrony-start.out 2>&1 || chrony_start_rc=$?
  j=0
  while [ "$j" -lt 20 ]; do
    chrony_state=$(systemctl is-active chrony.service 2>&1)
    case "$chrony_state" in active|failed|inactive) break ;; esac
    sleep 1
    j=$((j + 1))
  done
fi
printf 'M2_SYSTEMD_DPKG_CHRONY_BOOT_STATE=%s\n' "$chrony_boot_state"
printf 'M2_SYSTEMD_DPKG_CHRONY_START_RC=%s\n' "$chrony_start_rc"
printf 'M2_SYSTEMD_DPKG_CHRONY_SERVICE_STATE=%s\n' "$chrony_state"
if [ -d /var/log/chrony ]; then
  printf 'M2_SYSTEMD_DPKG_CHRONY_LOG_DIR=yes\n'
else
  printf 'M2_SYSTEMD_DPKG_CHRONY_LOG_DIR=no\n'
fi
if [ -d /run/chrony ]; then
  printf 'M2_SYSTEMD_DPKG_CHRONY_RUN_DIR=yes\n'
else
  printf 'M2_SYSTEMD_DPKG_CHRONY_RUN_DIR=no\n'
fi
if [ "$chrony_state" != "active" ]; then
  systemctl status chrony.service --no-pager --full 2>&1 | sed -n '1,80p' | sed 's/^/M2_SYSTEMD_DPKG_CHRONY_STATUS_OUT=/'
  journalctl -b -u chrony.service --no-pager -n 40 2>&1 | sed -n '1,80p' | sed 's/^/M2_SYSTEMD_DPKG_CHRONY_JOURNAL=/'
fi

chrony_tracking_rc=1
if [ "$chrony_state" = "active" ]; then
  if [ -S /run/chrony/chronyd.sock ]; then
    timeout 10 /usr/bin/chronyc -h /run/chrony/chronyd.sock tracking >/tmp/m2-chronyc-tracking.out 2>&1
    chrony_tracking_rc=$?
  else
    timeout 10 /usr/bin/chronyc tracking >/tmp/m2-chronyc-tracking.out 2>&1
    chrony_tracking_rc=$?
  fi
fi
printf 'M2_SYSTEMD_DPKG_CHRONY_TRACKING_RC=%s\n' "$chrony_tracking_rc"
sed -n '1,20p' /tmp/m2-chronyc-tracking.out 2>/dev/null | sed 's/^/M2_SYSTEMD_DPKG_CHRONY_TRACKING_OUT=/'

# ---------------------------------------------------------------------------
# T62: signed local APT repository, apt-get update, package reinstall and a
# negative wrong-key check.  The user-visible repo is a neutral local archive
# path with formal Ubuntu metadata; task IDs only appear in these internal
# marker names/logs.
# ---------------------------------------------------------------------------
printf 'M3_APT_REPO_TEST_BEGIN\n'
if date -u -s '2026-12-28 12:00:00' >/tmp/m3-date-set.out 2>&1; then
  printf 'M3_APT_CLOCK_SET=yes\n'
else
  printf 'M3_APT_CLOCK_SET=no\n'
  sed -n '1,5p' /tmp/m3-date-set.out | sed 's/^/M3_APT_CLOCK_SET_ERR=/'
fi
printf 'M3_APT_GUEST_DATE=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
if grep -Fq '[signed-by=/etc/apt/keyrings/ubuntu-noble-loong64-archive.gpg] file:/var/lib/apt/local-ubuntu-repo noble main' /etc/apt/sources.list 2>/dev/null; then
  printf 'M3_APT_SOURCE_SIGNED_BY=yes\n'
else
  printf 'M3_APT_SOURCE_SIGNED_BY=no\n'
fi
if grep -Rqs 'trusted=yes' /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null; then
  printf 'M3_APT_NO_TRUSTED_YES=no\n'
else
  printf 'M3_APT_NO_TRUSTED_YES=yes\n'
fi

rm -rf /var/cache/apt/archives/*.deb 2>/dev/null || true
apt-get clean >/tmp/m3-apt-clean.out 2>&1 || true
apt_update_out=$(timeout 90 apt-get update 2>&1)
apt_update_rc=$?
printf 'M3_APT_UPDATE_RC=%s\n' "$apt_update_rc"
printf '%s\n' "$apt_update_out" | sed -n '1,40p' | sed 's/^/M3_APT_UPDATE=/'
if printf '%s\n' "$apt_update_out" | grep -q 'file:/var/lib/apt/local-ubuntu-repo noble.*InRelease'; then
  printf 'M3_APT_UPDATE_LOCAL_INRELEASE=yes\n'
else
  printf 'M3_APT_UPDATE_LOCAL_INRELEASE=no\n'
fi

m3_policy_out=$(timeout 30 apt-cache policy chrony 2>&1)
m3_policy_rc=$?
printf 'M3_APT_POLICY_RC=%s\n' "$m3_policy_rc"
printf '%s\n' "$m3_policy_out" | sed -n '1,30p' | sed 's/^/M3_APT_POLICY=/'
if printf '%s\n' "$m3_policy_out" | grep -q 'file:/var/lib/apt/local-ubuntu-repo'; then
  printf 'M3_APT_POLICY_LOCAL=yes\n'
else
  printf 'M3_APT_POLICY_LOCAL=no\n'
fi

m3_install_out=$(timeout 120 apt-get install --reinstall -y chrony 2>&1)
m3_install_rc=$?
printf 'M3_APT_REINSTALL_RC=%s\n' "$m3_install_rc"
printf '%s\n' "$m3_install_out" | sed -n '1,80p' | sed 's/^/M3_APT_REINSTALL=/'
if printf '%s\n' "$m3_install_out" | grep -q 'Get:.*file:/var/lib/apt/local-ubuntu-repo'; then
  printf 'M3_APT_REINSTALL_FETCH_LOCAL=yes\n'
else
  printf 'M3_APT_REINSTALL_FETCH_LOCAL=no\n'
fi
if printf '%s\n' "$m3_install_out" | grep -q 'Setting up chrony'; then
  printf 'M3_APT_REINSTALL_DPKG_SETUP=yes\n'
else
  printf 'M3_APT_REINSTALL_DPKG_SETUP=no\n'
fi
if grep -q 'Commandline: apt-get install --reinstall -y chrony' /var/log/apt/history.log 2>/dev/null; then
  printf 'M3_APT_HISTORY_REINSTALL=yes\n'
else
  printf 'M3_APT_HISTORY_REINSTALL=no\n'
fi

m3_count_after=$(dpkg-query -W -f='${Package}\n' 2>/dev/null | wc -l | tr -d ' ')
m3_installed_after=$(dpkg-query -W -f='${Status}\n' 2>/dev/null | grep -c '^install ok installed$')
printf 'M3_APT_PACKAGE_COUNT_AFTER=%s\n' "$m3_count_after"
printf 'M3_APT_INSTALLED_AFTER=%s\n' "$m3_installed_after"
if [ "$m3_count_after" = "140" ] && [ "$m3_installed_after" = "140" ]; then
  printf 'M3_APT_COUNTS_AFTER_OK=yes\n'
else
  printf 'M3_APT_COUNTS_AFTER_OK=no\n'
fi
m3_pkg_list=missing_expected_file
if [ -r /etc/m2-systemd-uefi-t60-expected.tsv ]; then
  dpkg-query -W -f='${Package}\t${Version}\n' 2>/dev/null | sort >/tmp/m3-pkg-actual.tsv
  m3_stats=$(awk -F'\t' '
    NR==FNR { want[$1]=$2; next }
    { act[$1]=$2 }
    END {
      missing=0; mismatch=0; extra=0
      for (p in want) {
        if (!(p in act)) missing++
        else if (act[p] != want[p]) mismatch++
      }
      for (p in act) if (!(p in want)) extra++
      print missing, mismatch, extra
    }' /etc/m2-systemd-uefi-t60-expected.tsv /tmp/m3-pkg-actual.tsv)
  set -- $m3_stats
  m3_missing=${1:-x}; m3_mismatch=${2:-x}; m3_extra=${3:-x}
  if [ "$m3_missing" = 0 ] && [ "$m3_mismatch" = 0 ] && [ "$m3_extra" = 0 ]; then
    m3_pkg_list=exact
  else
    m3_pkg_list=mismatch
  fi
fi
printf 'M3_APT_PACKAGE_LIST_AFTER=%s\n' "$m3_pkg_list"
m3_audit=$(dpkg --audit 2>&1); m3_audit_rc=$?
if [ "$m3_audit_rc" -eq 0 ] && [ -z "$m3_audit" ]; then
  printf 'M3_APT_DPKG_AUDIT=clean\n'
else
  printf 'M3_APT_DPKG_AUDIT=not_clean rc=%s\n' "$m3_audit_rc"
  printf '%s\n' "$m3_audit" | sed -n '1,30p' | sed 's/^/M3_APT_DPKG_AUDIT_OUT=/'
fi
m3_crc=$(dpkg -C 2>&1); m3_crc_rc=$?
if [ "$m3_crc_rc" -eq 0 ] && [ -z "$m3_crc" ]; then
  printf 'M3_APT_DPKG_CRC=clean\n'
else
  printf 'M3_APT_DPKG_CRC=not_clean rc=%s\n' "$m3_crc_rc"
  printf '%s\n' "$m3_crc" | sed -n '1,30p' | sed 's/^/M3_APT_DPKG_CRC_OUT=/'
fi

# Stock chrony status after the chrony package reinstall.
m3_chrony_state=$(systemctl is-active chrony.service 2>&1)
j=0
while [ "$j" -lt 20 ]; do
  case "$m3_chrony_state" in active|failed|inactive) break ;; esac
  sleep 1
  j=$((j + 1))
  m3_chrony_state=$(systemctl is-active chrony.service 2>&1)
done
printf 'M3_APT_CHRONY_SERVICE_STATE=%s\n' "$m3_chrony_state"
printf 'M3_APT_CHRONY_ENABLED=%s\n' "$(systemctl is-enabled chrony.service 2>&1)"
printf 'M3_APT_CHRONY_MDWX=%s\n' "$(systemctl show chrony.service -p MemoryDenyWriteExecute --value 2>/dev/null)"
m3_chrony_exec=$(systemctl show chrony.service -p ExecStart --value 2>/dev/null)
case "$m3_chrony_exec" in
  *chronyd-starter.sh*) printf 'M3_APT_CHRONY_STOCK_WRAPPER=yes\n' ;;
  *) printf 'M3_APT_CHRONY_STOCK_WRAPPER=no\n' ;;
esac
m3_dropins=0
for f in /etc/systemd/system/chrony.service.d/*.conf /usr/lib/systemd/system/chrony.service.d/*.conf; do
  [ -e "$f" ] || continue
  m3_dropins=$((m3_dropins + 1))
done
if [ "$m3_dropins" -eq 0 ]; then
  printf 'M3_APT_NO_CHRONY_DROPIN=yes\n'
else
  printf 'M3_APT_NO_CHRONY_DROPIN=no\n'
fi

# Negative test: a correct-signature repository checked with an unrelated key
# must be rejected.  Use separate apt lists and source parts.
rm -rf /var/lib/apt/lists-local-unrelated
mkdir -p /var/lib/apt/lists-local-unrelated
m3_wrong_out=$(timeout 60 apt-get \
  -o Dir::Etc::sourcelist=/etc/apt/ubuntu-local-unrelated.list \
  -o Dir::Etc::sourceparts=/etc/apt/ubuntu-local-empty.d \
  -o Dir::State::lists=/var/lib/apt/lists-local-unrelated \
  -o APT::Get::List-Cleanup=0 update 2>&1)
m3_wrong_rc=$?
printf 'M3_APT_WRONG_KEY_RC=%s\n' "$m3_wrong_rc"
printf '%s\n' "$m3_wrong_out" | sed -n '1,40p' | sed 's/^/M3_APT_WRONG_KEY_OUT=/'
m3_wrong_rejected=no
if [ "$m3_wrong_rc" -ne 0 ] && printf '%s\n' "$m3_wrong_out" | grep -Eq 'NO_PUBKEY|not signed|invalid signature|could not be verified|couldn.t be verified'; then
  m3_wrong_rejected=yes
fi
printf 'M3_APT_WRONG_KEY_REJECTED=%s\n' "$m3_wrong_rejected"
if printf '%s\n' "$m3_wrong_out" | grep -q 'NO_PUBKEY'; then
  printf 'M3_APT_WRONG_KEY_NO_PUBKEY=yes\n'
else
  printf 'M3_APT_WRONG_KEY_NO_PUBKEY=no\n'
fi

printf 'M3_APT_HISTORY_BEGIN\n'
tail -n 40 /var/log/apt/history.log 2>/dev/null | sed 's/^/M3_APT_HISTORY=/'
printf 'M3_APT_HISTORY_END\n'
printf 'M3_APT_REPO_TEST_END\n'

# ---------------------------------------------------------------------------
# apt-cache policy and apt-get --simulate in the same rootfs.
# ---------------------------------------------------------------------------
policy_out=$(apt-cache policy apt 2>&1)
policy_rc=$?
printf 'M2_SYSTEMD_DPKG_APT_POLICY_RC=%s\n' "$policy_rc"
printf '%s\n' "$policy_out" | sed -n '1,30p' | sed 's/^/M2_SYSTEMD_DPKG_APT_POLICY=/'

sim_out=$(timeout 30 apt-get --simulate install chrony 2>&1)
sim_rc=$?
printf 'M2_SYSTEMD_DPKG_APT_SIMULATE_RC=%s\n' "$sim_rc"
printf '%s\n' "$sim_out" | sed -n '1,30p' | sed 's/^/M2_SYSTEMD_DPKG_APT_SIMULATE=/'

check_out=$(timeout 30 apt-get --simulate check 2>&1)
check_rc=$?
printf 'M2_SYSTEMD_DPKG_APT_SIMULATE_CHECK_RC=%s\n' "$check_rc"
printf '%s\n' "$check_out" | sed -n '1,20p' | sed 's/^/M2_SYSTEMD_DPKG_APT_SIMULATE_CHECK=/'

# ---------------------------------------------------------------------------
# No T49 console drop-ins / MemoryDenyWriteExecute=no allowed.
# ---------------------------------------------------------------------------
if grep -R -q 'MemoryDenyWriteExecute=no' /etc/systemd/system /usr/lib/systemd/system 2>/dev/null; then
  printf 'M2_SYSTEMD_DPKG_NO_MDWX_OFF=no\n'
else
  printf 'M2_SYSTEMD_DPKG_NO_MDWX_OFF=yes\n'
fi
console_dropins=0
for f in /etc/systemd/system/*.d/*.conf /etc/systemd/system/*/*.d/*.conf /usr/lib/systemd/system/*.d/*.conf; do
  [ -e "$f" ] || continue
  case "$f" in *t49-console.conf) console_dropins=$((console_dropins + 1)) ;; esac
done
if [ "$console_dropins" -eq 0 ]; then
  printf 'M2_SYSTEMD_DPKG_NO_T49_CONSOLE_DROPINS=yes\n'
else
  printf 'M2_SYSTEMD_DPKG_NO_T49_CONSOLE_DROPINS=no\n'
fi

# ---------------------------------------------------------------------------
# T60 full/UEFI package and file presence.
# ---------------------------------------------------------------------------
for pkg in systemd-container systemd-boot systemd-boot-efi systemd-coredump \
           systemd-homed systemd-journal-remote systemd-userdbd libnss-mymachines; do
  st=$(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null)
  key=$(printf '%s' "$pkg" | tr '-' '_' | tr '[:lower:]' '[:upper:]')
  if [ "$st" = "install ok installed" ]; then
    printf 'M2_SYSTEMD_UEFI_T60_%s_PACKAGE=yes\n' "$key"
  else
    printf 'M2_SYSTEMD_UEFI_T60_%s_PACKAGE=no\n' "$key"
  fi
done

if [ -s /usr/lib/systemd/boot/efi/systemd-bootloongarch64.efi ]; then
  printf 'M2_SYSTEMD_UEFI_T60_SYSTEMD_BOOT_EFI_FILE=yes\n'
else
  printf 'M2_SYSTEMD_UEFI_T60_SYSTEMD_BOOT_EFI_FILE=no\n'
fi
if [ -s /usr/lib/systemd/boot/efi/linuxloongarch64.efi.stub ]; then
  printf 'M2_SYSTEMD_UEFI_T60_LINUX_EFI_STUB_FILE=yes\n'
else
  printf 'M2_SYSTEMD_UEFI_T60_LINUX_EFI_STUB_FILE=no\n'
fi
if [ -s /usr/lib/systemd/boot/efi/systemd-bootloongarch64.efi ] && \
   [ -s /usr/lib/systemd/boot/efi/linuxloongarch64.efi.stub ]; then
  printf 'M2_SYSTEMD_UEFI_T60_BOOT_EFI_FILES=yes\n'
else
  printf 'M2_SYSTEMD_UEFI_T60_BOOT_EFI_FILES=no\n'
fi
if [ -x /usr/bin/machinectl ] && [ -x /usr/bin/systemd-nspawn ]; then
  printf 'M2_SYSTEMD_UEFI_T60_CONTAINER_BINS=yes\n'
else
  printf 'M2_SYSTEMD_UEFI_T60_CONTAINER_BINS=no\n'
fi
if [ -x /usr/bin/bootctl ]; then
  printf 'M2_SYSTEMD_UEFI_T60_BOOTCTL_BIN=yes\n'
else
  printf 'M2_SYSTEMD_UEFI_T60_BOOTCTL_BIN=no\n'
fi

ukify_present=no
if [ -e /usr/bin/ukify ] || [ -e /usr/lib/systemd/ukify ]; then ukify_present=yes; fi
if dpkg-query -W -f='${Status}' systemd-ukify 2>/dev/null | grep -q 'install ok installed'; then
  ukify_present=yes
fi
printf 'M2_SYSTEMD_UEFI_T60_UKIFY_PRESENT=%s\n' "$ukify_present"
printf 'M2_SYSTEMD_UEFI_T60_UKIFY_BLOCKER=python3-python3-pefile-missing\n'

failed=$(systemctl --failed --no-pager --plain --no-legend 2>&1)
failed_count=$(printf '%s\n' "$failed" | sed '/^[[:space:]]*$/d' | wc -l | tr -d ' ')
printf 'M2_SYSTEMD_DPKG_FAILED_UNIT_COUNT=%s\n' "$failed_count"
printf 'M2_SYSTEMD_FAILED_UNITS_BEGIN\n'
printf '%s\n' "$failed"
printf 'M2_SYSTEMD_FAILED_UNITS_END\n'
printf 'M2_SYSTEMD_IS_SYSTEM_RUNNING_FINAL=%s\n' "$(systemctl is-system-running 2>&1)"
printf 'M2_SYSTEMD_QEMU_DONE\n'
printf 'M2_SYSTEMD_DASH_QEMU_DONE\n'
printf 'M2_SYSTEMD_UEFI_T60_QEMU_DONE\n'
printf 'M3_APT_QEMU_DONE\n'
sync 2>/dev/null || true
exit 0
