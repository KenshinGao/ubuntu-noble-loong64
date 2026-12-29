#!/bin/sh
# M4 B2 live-rootfs init (runs inside the overlay root after m4-live-init.c).
#
# Prints serial markers for the QEMU-only M4b tests, then either drops to an
# interactive dash shell or (when m4.autoinstall=1 and m4.target=DEV are on the
# kernel command line) runs the minimal installer and powers off.
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
LC_ALL=C
export LC_ALL

log() {
    printf '%s\n' "$*"
}

getarg() {
    _key="$1"
    _val=""
    [ -r /proc/cmdline ] || return 0
    read -r _line < /proc/cmdline || true
    set -f
    for _t in $_line; do
        case "$_t" in
            "$_key"=*) _val="${_t#*=}"; break ;;
        esac
    done
    set +f
    printf '%s' "$_val"
}

log "M4_LIVE_INIT_OK"
log "M4_LIVE_BOOT_OK"
log "M4_LIVE_HOSTNAME=$(cat /etc/hostname 2>/dev/null || echo unknown)"
log "M4_LIVE_UNAME=$(uname -a)"
log "M4_LIVE_CMDLINE=$(cat /proc/cmdline 2>/dev/null || echo unavailable)"
log "M4_LIVE_MEDIA=${M4_LIVE_MEDIA:-unknown}"
log "M4_LIVE_SQUASHFS=${M4_LIVE_SQUASHFS:-unknown}"
if [ -r /etc/os-release ]; then
    while IFS= read -r _l; do
        log "M4_LIVE_OSREL=$_l"
    done < /etc/os-release
fi
if : > /root/.m4-live-rw 2>/dev/null; then
    log "M4_LIVE_RWROOT=yes"
else
    log "M4_LIVE_RWROOT=no"
fi
if [ -x /sbin/m4-installer ]; then
    log "M4_LIVE_INSTALLER_PRESENT=yes"
else
    log "M4_LIVE_INSTALLER_PRESENT=no"
fi

auto=$(getarg m4.autoinstall)
target=$(getarg m4.target)
esp=$(getarg m4.target.esp)
root=$(getarg m4.target.root)
if [ "$auto" = "1" ]; then
    log "M4_LIVE_AUTOINSTALL_START target=$target"
    if [ -z "$target" ]; then
        log "M4_LIVE_AUTOINSTALL_FAILED reason=no-target"
    elif [ ! -x /sbin/m4-installer ]; then
        log "M4_LIVE_AUTOINSTALL_FAILED reason=no-installer"
    else
        /sbin/m4-installer "$target" "$esp" "$root"
        rc=$?
        log "M4_LIVE_AUTOINSTALL_RC=$rc"
        if [ "$rc" -eq 0 ]; then
            log "M4_LIVE_AUTOINSTALL_OK"
            if [ "$(getarg m4.reboot)" = "1" ]; then
                /sbin/m4-powerctl reboot
            else
                /sbin/m4-powerctl poweroff
            fi
            log "M4_LIVE_AUTOINSTALL_POWEROFF_RETURNED"
        else
            log "M4_LIVE_AUTOINSTALL_FAILED rc=$rc"
        fi
    fi
    while :; do
        sleep 3600
    done
fi

log "M4_LIVE_SHELL_READY"
exec /bin/sh
