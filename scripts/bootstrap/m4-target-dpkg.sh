#!/bin/sh
# M4 B2 target dpkg install script, executed inside the freshly extracted target
# root via `chroot /target /bin/sh /m4/target-dpkg.sh`.
#
# Installs the 38 embedded W2/W3 loong64 packages layer by layer (the same set
# and order validated in the M1-vm dpkg test, manifests/w3-dpkg-install-manifest.csv),
# checks dpkg --audit after each layer, and never uses --force-depends /
# --force-architecture.  Logs M4_TARGET_DPKG_* markers to the serial console.
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
DEBIAN_FRONTEND=noninteractive
export DEBIAN_FRONTEND
PAGER=cat
export PAGER
LC_ALL=C
export LC_ALL
HOME=/root
export HOME
exec </dev/null

log() {
    printf '%s\n' "$*"
}

LAYERS_FILE=/m4/debs/layers.tsv
failures=0
TAB=$(printf '\t')

count_installed() {
    dpkg-query -W -f='${Status}\n' 2>/dev/null | grep -c 'install ok installed' || true
}

audit() {
    label="$1"
    out=$(dpkg --audit 2>&1)
    rc=$?
    if [ -n "$out" ]; then
        log "M4_TARGET_DPKG_AUDIT_OUTPUT label=$label"
        printf '%s\n' "$out"
        log "M4_TARGET_DPKG_AUDIT_OUTPUT_END label=$label"
        failures=$((failures + 1))
    else
        log "M4_TARGET_DPKG_AUDIT_CLEAN label=$label"
    fi
    log "M4_TARGET_DPKG_AUDIT_RC label=$label rc=$rc"
}

run_layer() {
    rl_layer="$1"
    shift
    log "M4_TARGET_DPKG_LAYER_START layer=$rl_layer count=$#"
    dpkg --force-confdef --force-confold -i "$@" </dev/null
    rl_rc=$?
    log "M4_TARGET_DPKG_LAYER_RC layer=$rl_layer rc=$rl_rc"
    if [ "$rl_rc" -ne 0 ]; then
        failures=$((failures + 1))
        log "M4_TARGET_DPKG_LAYER_FAILED layer=$rl_layer rc=$rl_rc"
    else
        log "M4_TARGET_DPKG_LAYER_OK layer=$rl_layer"
    fi
    log "M4_TARGET_DPKG_LAYER_INSTALLED layer=$rl_layer count=$(count_installed)"
    audit "layer=$rl_layer"
}

log "M4_TARGET_DPKG_START"
log "M4_TARGET_DPKG_KERNEL=$(uname -srm 2>&1)"
log "M4_TARGET_DPKG_ARCH=$(dpkg --print-architecture 2>&1)"
log "M4_TARGET_DPKG_PATH=$PATH"
log "M4_TARGET_DPKG_INITIAL_STATUS_BYTES=$(wc -c < /var/lib/dpkg/status 2>/dev/null || echo '?')"

if [ ! -r "$LAYERS_FILE" ]; then
    log "M4_TARGET_DPKG_FAILED reason=missing-layers"
    exit 1
fi
log "M4_TARGET_DPKG_LAYERS_BEGIN"
cat "$LAYERS_FILE"
log "M4_TARGET_DPKG_LAYERS_END"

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

log "M4_TARGET_DPKG_KEY_CHECKS_BEGIN"
for cmd in "/bin/sh -c 'echo M4_TARGET_SH_OK'" \
           "/bin/bash -c 'echo M4_TARGET_BASH_OK'" \
           "/usr/bin/dpkg --version" \
           "/usr/bin/awk 'BEGIN { print \"M4_TARGET_AWK_OK\" }'" \
           "/usr/bin/tar --version" \
           "/usr/bin/grep --version" \
           "/usr/sbin/ldconfig --version" \
           "/usr/bin/id -u"; do
    out=$(/bin/sh -c "$cmd" 2>&1)
    rc=$?
    if [ "$rc" -eq 0 ]; then
        log "M4_TARGET_DPKG_CHECK_OK cmd=$cmd"
    else
        log "M4_TARGET_DPKG_CHECK_FAIL cmd=$cmd rc=$rc"
        printf '%s\n' "$out"
        failures=$((failures + 1))
    fi
done
log "M4_TARGET_DPKG_KEY_CHECKS_END"

audit "final"
expected=$(wc -l < "$LAYERS_FILE")
installed=$(count_installed)
log "M4_TARGET_DPKG_EXPECTED_PACKAGES=$expected"
log "M4_TARGET_DPKG_INSTALLED_COUNT=$installed"
[ "$expected" = "$installed" ] || failures=$((failures + 1))
log "M4_TARGET_DPKG_FAILURES=$failures"
if [ "$failures" -eq 0 ]; then
    log "M4_TARGET_DPKG_OK"
    exit 0
fi
log "M4_TARGET_DPKG_NOT_OK"
exit 1
