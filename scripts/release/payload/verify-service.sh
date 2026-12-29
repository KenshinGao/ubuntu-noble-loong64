#!/bin/sh
# Test-only release verification for an installed target.  Installed only when
# the installer is run in verification mode; not present in normal targets.
exec >/dev/console 2>&1

printf 'UBUNTU_TARGET_START\n'
printf 'UBUNTU_TARGET_HOSTNAME=%s\n' "$(cat /etc/hostname 2>/dev/null)"
printf 'UBUNTU_TARGET_CMDLINE=%s\n' "$(cat /proc/cmdline 2>/dev/null)"
printf 'UBUNTU_TARGET_OS_PRETTY=%s\n' "$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '\"')"
printf 'UBUNTU_TARGET_PID1_COMM=%s\n' "$(cat /proc/1/comm 2>/dev/null)"
printf 'UBUNTU_TARGET_PID1_EXE=%s\n' "$(readlink /proc/1/exe 2>/dev/null)"

state=unknown
i=0
while [ "$i" -lt 600 ]; do
    state=$(systemctl is-system-running 2>&1)
    case "$state" in
        starting|initializing)
            sleep 1
            i=$((i + 1))
            ;;
        *)
            break
            ;;
    esac
done
printf 'UBUNTU_TARGET_IS_SYSTEM_RUNNING=%s\n' "$state"

failed=$(systemctl --failed --no-pager --plain --no-legend 2>&1 | sed '/^[[:space:]]*$/d' | wc -l | tr -d ' ')
printf 'UBUNTU_TARGET_FAILED_UNIT_COUNT=%s\n' "$failed"

total=$(dpkg-query -W -f='${Package}\n' 2>/dev/null | wc -l | tr -d ' ')
installed=$(dpkg-query -W -f='${Status}\n' 2>/dev/null | grep -c '^install ok installed$' || true)
audit_out=$(dpkg --audit 2>&1); audit_rc=$?
crc_out=$(dpkg -C 2>&1); crc_rc=$?
audit=clean; [ "$audit_rc" -eq 0 ] && [ -z "$audit_out" ] || audit=failed
crc=clean; [ "$crc_rc" -eq 0 ] && [ -z "$crc_out" ] || crc=failed
printf 'UBUNTU_TARGET_DPKG_TOTAL=%s\n' "$total"
printf 'UBUNTU_TARGET_DPKG_INSTALLED=%s\n' "$installed"
printf 'UBUNTU_TARGET_DPKG_AUDIT=%s\n' "$audit"
printf 'UBUNTU_TARGET_DPKG_CRC=%s\n' "$crc"

printf 'UBUNTU_TARGET_CHRONY_STATUS=%s\n' "$(dpkg-query -W -f='${Status}' chrony 2>/dev/null)"
printf 'UBUNTU_TARGET_CHRONY_ACTIVE=%s\n' "$(systemctl is-active chrony.service 2>&1)"
dropins=$(find /etc/systemd/system/chrony.service.d -type f -name '*.conf' 2>/dev/null | wc -l | tr -d ' ')
printf 'UBUNTU_TARGET_CHRONY_DROPIN_COUNT=%s\n' "$dropins"
printf 'UBUNTU_TARGET_CHRONY_MDWX=%s\n' "$(systemctl show chrony.service -p MemoryDenyWriteExecute --value 2>/dev/null)"

apt_src=/etc/apt/sources.list.d/ubuntu.sources
if grep -q '^Signed-By: /usr/share/keyrings/ubuntu-noble-loong64-archive-keyring.gpg$' "$apt_src" 2>/dev/null \
   && ! grep -q 'trusted=yes' "$apt_src" 2>/dev/null; then
    printf 'UBUNTU_TARGET_APT_SOURCE_SIGNED_BY=yes\n'
else
    printf 'UBUNTU_TARGET_APT_SOURCE_SIGNED_BY=no\n'
fi

DEBIAN_FRONTEND=noninteractive apt-get update >/var/log/ubuntu-verify-apt-update.log 2>&1
apt_update_rc=$?
printf 'UBUNTU_TARGET_APT_UPDATE_RC=%s\n' "$apt_update_rc"
if [ "$apt_update_rc" -ne 0 ]; then
    tail -20 /var/log/ubuntu-verify-apt-update.log 2>/dev/null | sed 's/^/UBUNTU_TARGET_APT_UPDATE_ERR=/'
fi
policy=$(apt-cache policy chrony 2>/dev/null)
if printf '%s\n' "$policy" | grep -q 'file:/var/lib/ubuntu-apt/repo'; then
    printf 'UBUNTU_TARGET_APT_SIGNED=yes\n'
    printf 'UBUNTU_TARGET_APT_SOURCE=file:/var/lib/ubuntu-apt/repo\n'
else
    printf 'UBUNTU_TARGET_APT_SIGNED=no\n'
fi
DEBIAN_FRONTEND=noninteractive apt-get install --reinstall -y chrony >/var/log/ubuntu-verify-apt-reinstall.log 2>&1
apt_reinstall_rc=$?
printf 'UBUNTU_TARGET_APT_REINSTALL_RC=%s\n' "$apt_reinstall_rc"
if [ "$apt_reinstall_rc" -ne 0 ]; then
    tail -20 /var/log/ubuntu-verify-apt-reinstall.log 2>/dev/null | sed 's/^/UBUNTU_TARGET_APT_REINSTALL_ERR=/'
fi

total2=$(dpkg-query -W -f='${Package}\n' 2>/dev/null | wc -l | tr -d ' ')
installed2=$(dpkg-query -W -f='${Status}\n' 2>/dev/null | grep -c '^install ok installed$' || true)
audit2_out=$(dpkg --audit 2>&1); audit2_rc=$?
crc2_out=$(dpkg -C 2>&1); crc2_rc=$?
audit2=clean; [ "$audit2_rc" -eq 0 ] && [ -z "$audit2_out" ] || audit2=failed
crc2=clean; [ "$crc2_rc" -eq 0 ] && [ -z "$crc2_out" ] || crc2=failed
printf 'UBUNTU_TARGET_DPKG_TOTAL_AFTER=%s\n' "$total2"
printf 'UBUNTU_TARGET_DPKG_INSTALLED_AFTER=%s\n' "$installed2"
printf 'UBUNTU_TARGET_DPKG_AUDIT_AFTER=%s\n' "$audit2"
printf 'UBUNTU_TARGET_DPKG_CRC_AFTER=%s\n' "$crc2"

grub_title=$(sed -n "s/^menuentry '\([^']*\)'.*/\1/p" /boot/grub/grub.cfg 2>/dev/null | head -n 1)
printf 'UBUNTU_TARGET_GRUB_MENU_TITLE=%s\n' "$grub_title"
if [ ! -e /usr/lib/ubuntu-installer ] && [ ! -e /usr/lib/systemd/system/ubuntu-installer.service ]; then
    printf 'UBUNTU_TARGET_INSTALLER_PAYLOAD_ABSENT=yes\n'
else
    printf 'UBUNTU_TARGET_INSTALLER_PAYLOAD_ABSENT=no\n'
fi

state_final=$(systemctl is-system-running 2>&1)
printf 'UBUNTU_TARGET_IS_SYSTEM_RUNNING_FINAL=%s\n' "$state_final"
printf 'UBUNTU_TARGET_DONE\n'
sync
sleep 1
systemctl poweroff --force --no-block 2>/dev/null || poweroff -f 2>/dev/null || true
