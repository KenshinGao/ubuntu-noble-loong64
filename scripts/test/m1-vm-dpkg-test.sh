#!/bin/sh
# M1-vm dpkg installation test.
#
# Runs inside the dedicated dpkg-test initramfs as root.  It installs the W3
# base-package set from /m1-debs layer by layer, recording every layer's exit
# status and the output of `dpkg --audit` after each layer.  It never uses
# --force-depends / --force-architecture, and it is non-interactive.
#
# Layer membership comes from /m1-debs/layers.tsv, which is generated from
# manifests/w3-dpkg-install-manifest.csv at initramfs build time:
#   <layer>\t<package>\t<deb path inside initramfs>

PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
DEBIAN_FRONTEND=noninteractive
export DEBIAN_FRONTEND
HOME=/root
export HOME
LC_ALL=C
export LC_ALL
PAGER=cat
export PAGER

# No maintainer script or dpkg prompt may block on stdin.  The layers file is
# read through a dedicated file descriptor, so dpkg cannot consume it.
exec </dev/null

TAB=$(printf '\t')
LAYERS_FILE=/m1-debs/layers.tsv
failures=0

log() {
    printf '%s\n' "$*"
}

count_installed() {
    /usr/bin/dpkg-query -W -f='${Status}\n' 2>/dev/null \
        | /usr/bin/grep -c 'install ok installed' || true
}

audit() {
    label="$1"
    out=$(/usr/bin/dpkg --audit 2>&1)
    rc=$?
    if [ -n "$out" ]; then
        log "M1_DPKG_AUDIT_OUTPUT label=$label"
        printf '%s\n' "$out"
        log "M1_DPKG_AUDIT_OUTPUT_END label=$label"
    else
        log "M1_DPKG_AUDIT_CLEAN label=$label"
    fi
    log "M1_DPKG_AUDIT_RC label=$label rc=$rc"
}

run_layer() {
    rl_layer="$1"
    shift
    log ""
    log "M1_DPKG_LAYER_START layer=$rl_layer count=$#"
    for rl_deb in "$@"; do
        log "M1_DPKG_LAYER_DEB layer=$rl_layer deb=$rl_deb"
    done
    log "M1_DPKG_LAYER_DPKG_OUTPUT_BEGIN layer=$rl_layer"
    /usr/bin/dpkg --force-confdef --force-confold -i "$@" </dev/null
    rl_rc=$?
    log "M1_DPKG_LAYER_DPKG_OUTPUT_END layer=$rl_layer"
    log "M1_DPKG_LAYER_RC layer=$rl_layer rc=$rl_rc"
    if [ "$rl_rc" -ne 0 ]; then
        failures=$((failures + 1))
        log "M1_DPKG_LAYER_FAILED layer=$rl_layer rc=$rl_rc"
    else
        log "M1_DPKG_LAYER_OK layer=$rl_layer"
    fi
    log "M1_DPKG_LAYER_INSTALLED layer=$rl_layer count=$(count_installed)"
    audit "layer=$rl_layer"
}

check_cmd() {
    label="$1"
    shift
    out=$("$@" 2>&1)
    rc=$?
    if [ "$rc" -eq 0 ]; then
        log "M1_DPKG_CHECK_OK=$label"
    else
        failures=$((failures + 1))
        log "M1_DPKG_CHECK_FAIL=$label rc=$rc"
    fi
    if [ -n "$out" ]; then
        printf '%s\n' "$out" | /usr/bin/sed "s/^/M1_DPKG_CHECK_OUT[$label] /"
    fi
}

log "M1_DPKG_START"
log "M1_DPKG_DATE=$(date -u +%Y-%m-%dT%H:%M:%SZ 2>&1)"
log "M1_DPKG_KERNEL=$(uname -srm 2>&1)"
log "M1_DPKG_UID=$(id -u 2>&1)"
log "M1_DPKG_PATH=$PATH"
log "M1_DPKG_DEBIAN_FRONTEND=$DEBIAN_FRONTEND"
log "M1_DPKG_CONFFILE_POLICY=--force-confdef --force-confold (keep preassembled config; no --force-depends/--force-architecture)"

arch=$(/usr/bin/dpkg --print-architecture 2>&1)
arch_rc=$?
log "M1_DPKG_PRINT_ARCHITECTURE=$arch"
log "M1_DPKG_PRINT_ARCHITECTURE_RC=$arch_rc"
if [ "$arch_rc" -ne 0 ]; then
    failures=$((failures + 1))
fi

log "M1_DPKG_INITIAL_DPKG_L_COUNT=$(count_installed)"
log "M1_DPKG_INITIAL_STATUS_BYTES=$(wc -c < /var/lib/dpkg/status 2>/dev/null || echo '?')"
log "M1_DPKG_INITIAL_DPKG_L_BEGIN"
/usr/bin/dpkg --no-pager -l
log "M1_DPKG_INITIAL_DPKG_L_END"

if [ ! -r "$LAYERS_FILE" ]; then
    log "M1_DPKG_ERROR=/m1-debs/layers.tsv missing"
    log "M1_DPKG_DONE"
    log "M1_DPKG_FAILURES=1"
    exit 1
fi

log "M1_DPKG_LAYERS_BEGIN"
/usr/bin/cat "$LAYERS_FILE"
log "M1_DPKG_LAYERS_END"

exec 3< "$LAYERS_FILE"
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

log ""
log "M1_DPKG_KEY_CHECKS_BEGIN"
check_cmd sh /bin/sh -c 'echo M1_DPKG_SH_OK'
check_cmd ls /bin/ls -l /bin/sh
check_cmd dpkg_version /usr/bin/dpkg --version
check_cmd dpkg_arch /usr/bin/dpkg --print-architecture
check_cmd awk_exists /usr/bin/test -x /usr/bin/awk
check_cmd awk /usr/bin/awk 'BEGIN { print "M1_DPKG_AWK_OK" }'
check_cmd dash /usr/bin/dash -c 'echo M1_DPKG_DASH_OK'
check_cmd bash /bin/bash -c 'echo M1_DPKG_BASH_OK'
check_cmd tar /usr/bin/tar --version
check_cmd grep /usr/bin/grep --version
check_cmd gzip /usr/bin/gzip --version
check_cmd sed /usr/bin/sed --version
check_cmd diff /usr/bin/diff --version
check_cmd find /usr/bin/find --version
check_cmd hostname /usr/bin/hostname
check_cmd which_exists /usr/bin/test -x /usr/bin/which
check_cmd which /usr/bin/which ls
check_cmd ldconfig /sbin/ldconfig --version
check_cmd id /usr/bin/id -u
check_cmd xz /usr/bin/xz --version
log "M1_DPKG_KEY_CHECKS_END"

log ""
log "M1_DPKG_FINAL_AUDIT_BEGIN"
audit_out=$(/usr/bin/dpkg --audit 2>&1)
audit_rc=$?
log "M1_DPKG_FINAL_AUDIT_RC=$audit_rc"
if [ -n "$audit_out" ]; then
    printf '%s\n' "$audit_out"
    log "M1_DPKG_FINAL_AUDIT_OUTPUT_END"
    failures=$((failures + 1))
else
    log "M1_DPKG_FINAL_AUDIT_CLEAN"
fi
if [ "$audit_rc" -ne 0 ]; then
    failures=$((failures + 1))
fi
log "M1_DPKG_FINAL_AUDIT_END"

expected=$(wc -l < "$LAYERS_FILE" 2>/dev/null || echo '?')
installed=$(count_installed)
log "M1_DPKG_EXPECTED_PACKAGES=$expected"
log "M1_DPKG_FINAL_INSTALLED_COUNT=$installed"
if [ "$expected" != "$installed" ]; then
    failures=$((failures + 1))
    log "M1_DPKG_COUNT_MISMATCH expected=$expected installed=$installed"
fi

log "M1_DPKG_FINAL_DPKG_L_BEGIN"
/usr/bin/dpkg --no-pager -l
log "M1_DPKG_FINAL_DPKG_L_END"

log ""
log "M1_DPKG_DONE"
log "M1_DPKG_FAILURES=$failures"
if [ "$failures" -eq 0 ]; then
    log "M1_DPKG_OK"
    exit 0
fi
log "M1_DPKG_NOT_OK"
exit 1
