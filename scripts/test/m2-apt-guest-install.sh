#!/bin/sh
# Install the M2 apt/gpgv closure inside a fresh initramfs (empty dpkg
# database).  Runs as /bin/sh /m2-apt-guest-install.sh from the static init's
# wrapper.  Packages are installed in the same 11 layers as the qemu-user
# staging-rootfs pass; no --force-depends / --force-architecture is used.

PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
HOME=/root
export HOME
LC_ALL=C
export LC_ALL
PAGER=cat
export PAGER
DEBIAN_FRONTEND=noninteractive
export DEBIAN_FRONTEND
exec </dev/null

TAB=$(printf '\t')
LAYERS=/m2-debs/layers.tsv
failures=0
audit_issues=0

log() {
    printf '%s\n' "$*"
}

count_installed() {
    /usr/bin/dpkg-query -W -f='${Status}\n' 2>/dev/null \
        | /usr/bin/grep -c 'install ok installed' || true
}

run_layer() {
    rl_layer="$1"
    shift
    log "M2_APT_LAYER_START layer=$rl_layer count=$#"
    for rl_deb in "$@"; do
        log "M2_APT_LAYER_DEB layer=$rl_layer deb=$rl_deb"
    done
    log "M2_APT_LAYER_DPKG_OUTPUT_BEGIN layer=$rl_layer"
    /usr/bin/dpkg --force-confdef --force-confold -i "$@" </dev/null
    rl_rc=$?
    log "M2_APT_LAYER_DPKG_OUTPUT_END layer=$rl_layer"
    log "M2_APT_LAYER_RC layer=$rl_layer rc=$rl_rc"
    if [ "$rl_rc" -ne 0 ]; then
        failures=$((failures + 1))
        log "M2_APT_LAYER_FAILED layer=$rl_layer rc=$rl_rc"
    else
        log "M2_APT_LAYER_OK layer=$rl_layer"
    fi
    if audit_out=$(/usr/bin/dpkg --audit 2>&1); then
        arc=0
    else
        arc=$?
    fi
    if [ -n "$audit_out" ] || [ "$arc" -ne 0 ]; then
        log "M2_APT_LAYER_AUDIT_OUTPUT layer=$rl_layer"
        printf '%s\n' "$audit_out"
        log "M2_APT_LAYER_AUDIT_RC layer=$rl_layer rc=$arc"
        audit_issues=$((audit_issues + 1))
    else
        log "M2_APT_LAYER_AUDIT_CLEAN layer=$rl_layer"
    fi
    log "M2_APT_LAYER_INSTALLED layer=$rl_layer count=$(count_installed)"
    if [ -f /etc/pam.d/common-auth ] \
        && [ -f /etc/pam.d/common-account ] \
        && [ -f /etc/pam.d/common-session ] \
        && [ -f /etc/pam.d/common-password ]; then
        log "M2_APT_PAM_COMMON_PRESENT layer=$rl_layer"
    fi
    if [ -x /usr/sbin/nologin ]; then
        log "M2_APT_NOLOGIN_PRESENT layer=$rl_layer"
    fi
    if [ -x /usr/bin/logger ]; then
        log "M2_APT_LOGGER_PRESENT layer=$rl_layer"
    fi
}

log "M2_APT_FRESH_INSTALL_START"
log "M2_APT_FRESH_INSTALL_KERNEL=$(/bin/uname -srm 2>&1)"
log "M2_APT_FRESH_INSTALL_ARCH=$(/usr/bin/dpkg --print-architecture 2>&1)"
log "M2_APT_FRESH_INSTALL_INITIAL_COUNT=$(count_installed)"
log "M2_APT_CONFFILE_POLICY=--force-confdef --force-confold (no --force-depends/--force-architecture)"

if [ ! -r "$LAYERS" ]; then
    log "M2_APT_FRESH_INSTALL_ERROR=missing $LAYERS"
    log "M2_APT_FRESH_INSTALL_FAILURES=1"
    exit 1
fi

exec 3< "$LAYERS"
cur_layer=""
layer_debs=""
while IFS="$TAB" read -r layer pkg debpath <&3; do
    [ -n "$layer" ] || continue
    if [ -n "$cur_layer" ] && [ "$layer" != "$cur_layer" ]; then
        run_layer "$cur_layer" $layer_debs
        layer_debs=""
    fi
    cur_layer="$layer"
    layer_debs="$layer_debs $debpath"
done
exec 3<&-
if [ -n "$cur_layer" ]; then
    run_layer "$cur_layer" $layer_debs
fi

log "M2_APT_FRESH_INSTALL_LAYER_FAILURES=$failures"
log "M2_APT_FRESH_INSTALL_AUDIT_ISSUES=$audit_issues"
total=$((failures + audit_issues))
log "M2_APT_FRESH_INSTALL_FAILURES=$total"
if [ "$total" -eq 0 ]; then
    log "M2_APT_FRESH_INSTALL_OK"
    exit 0
fi
log "M2_APT_FRESH_INSTALL_NOT_OK"
exit 1
