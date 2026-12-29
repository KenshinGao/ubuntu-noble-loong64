#!/usr/bin/env bash
# Run helper binaries/scripts from the T41 closure staging rootfs under
# qemu-user inside a chroot (same approach as qemu-chroot-w3.sh).  This is a
# local x86 build-host smoke; final QEMU system test is the lead's job.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-w3-m2-closure}"
QEMU="${QEMU:-$(command -v qemu-loongarch64-static || true)}"
LOG="${QEMU_CLOSURE_CHROOT_LOG:-$REPO/reports/work/m2-closure-chroot.log}"

mkdir -p "$(dirname "$LOG")"
echo "# M2 closure qemu-user chroot test" | tee "$LOG"
echo "date: $(date -Is)" | tee -a "$LOG"
echo "rootfs: $ROOTFS" | tee -a "$LOG"
echo "qemu: $QEMU" | tee -a "$LOG"
echo | tee -a "$LOG"

[ -n "$QEMU" ] && [ -x "$QEMU" ] || { echo "ERROR: qemu-loongarch64-static not found" | tee -a "$LOG"; exit 1; }
[ -x "$ROOTFS/usr/bin/perl" ] || { echo "ERROR: rootfs perl missing: $ROOTFS" | tee -a "$LOG"; exit 1; }
install -D -m 0755 "$QEMU" "$ROOTFS/usr/bin/qemu-loongarch64-static"
trap 'rm -f "$ROOTFS/usr/bin/qemu-loongarch64-static"' EXIT

chroot "$ROOTFS" /usr/bin/qemu-loongarch64-static /bin/sh -c '
set -eu
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export LC_ALL=C
echo M2_CLOSURE_CHROOT_START

perl -v | sed -n "2p"
perl -e "print qq(perl_arch=\$^V\n)"
echo M2_PERL_OK

perl -MDebian::AdduserCommon -e "print qq(M2_ADDUSER_PERL_MODULE_OK\n)"

if /usr/sbin/useradd --help >/dev/null 2>&1; then echo M2_USERADD_OK; else echo M2_USERADD_FAIL; exit 1; fi
if /usr/bin/passwd --help >/dev/null 2>&1; then echo M2_PASSWD_OK; else echo M2_PASSWD_FAIL; exit 1; fi
if /usr/bin/chage --help >/dev/null 2>&1; then echo M2_CHAGE_OK; else echo M2_CHAGE_FAIL; exit 1; fi

if /usr/sbin/update-rc.d --help 2>&1 | grep -q "^usage: update-rc.d"; then echo M2_UPDATE_RCD_OK; else echo M2_UPDATE_RCD_FAIL; exit 1; fi
if /usr/bin/debconf --help 2>&1 | grep -q "^Usage: debconf"; then echo M2_DEBCONF_OK; else echo M2_DEBCONF_FAIL; exit 1; fi

if /bin/sh -c ". /usr/lib/lsb/init-functions; log_success_msg ok" >/dev/null 2>&1; then echo M2_LSB_INIT_FUNCTIONS_OK; else echo M2_LSB_INIT_FUNCTIONS_FAIL; exit 1; fi

if [ -x /usr/bin/sensible-editor ]; then echo M2_SENSIBLE_UTILS_OK; else echo M2_SENSIBLE_UTILS_FAIL; exit 1; fi

/usr/sbin/chronyd -v | grep -q "^chronyd (chrony) version 4.5" && echo M2_CHRONYD_OK
/usr/bin/chronyc -v | grep -q "^chronyc (chrony) version 4.5" && echo M2_CHRONYC_OK
/bin/ip -V | grep -q "^ip utility, iproute2-6.1.0" && echo M2_IPROUTE2_OK
dpkg --version | head -1
echo M2_CLOSURE_CHROOT_OK
' 2>&1 | tee -a "$LOG"
rc=${PIPESTATUS[0]}
echo "chroot_rc=$rc" | tee -a "$LOG"
exit "$rc"
