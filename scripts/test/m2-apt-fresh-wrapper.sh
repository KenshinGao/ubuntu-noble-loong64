#!/bin/sh
# /m2-apt-verify.sh in the fresh-install initramfs: first install the full
# apt/gpgv closure from /m2-debs, then run the real verifier.  The static
# init runs this wrapper; the completion markers and exit code cover both
# stages.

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

log() {
    printf '%s\n' "$*"
}

if [ -r /m2-apt-guest-install.sh ]; then
    /bin/sh /m2-apt-guest-install.sh
    inst_rc=$?
else
    log "M2_APT_FRESH_INSTALL_ERROR=missing /m2-apt-guest-install.sh"
    inst_rc=127
fi
log "M2_APT_FRESH_INSTALL_RC=$inst_rc"

/bin/sh /m2-apt-verify-real.sh
verify_rc=$?
log "M2_APT_FRESH_VERIFY_RC=$verify_rc"

if [ "$inst_rc" -ne 0 ]; then
    exit 1
fi
exit "$verify_rc"
