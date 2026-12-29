#!/bin/sh
# real-hw-smoke.sh - read-only smoke checks to run INSIDE a booted
# LoongArch rootfs (real machine or chroot/QEMU system image).
#
# This is NOT the hardware inventory script (use scripts/test/collect-hardware.sh
# on the host) and NOT a QEMU user-mode test (use scripts/test/qemu-smoke.sh).
#
# Default mode is read-only: only the log directory and a temporary file under
# /tmp are written. The optional --test-deb/--allow-write mode modifies the
# running system (dpkg install/remove) and must only be used on a disposable
# test rootfs.
#
# STATUS: NOT verified on real LoongArch hardware.
# Version: 2026-12-26.1

set -u
LC_ALL=C
export LC_ALL

SCRIPT_VERSION="2026-12-26.1"
LOGDIR=""
TEST_DEB=""
ALLOW_WRITE=0

usage() {
    cat <<'EOF'
real-hw-smoke.sh - read-only smoke checks inside a booted LoongArch rootfs

Usage:
  sh real-hw-smoke.sh [--log-dir DIR] [--test-deb FILE --allow-write]

Options:
  --log-dir DIR    artifact directory (default: /tmp/qa-real-hw-smoke-<UTC>)
  --test-deb FILE  loong64 .deb to install and remove (requires --allow-write)
  --allow-write    permit dpkg install/remove of --test-deb (DISPOSABLE rootfs only)
  -h, --help

Checks: architecture, dpkg architecture, /etc/os-release, essential packages,
basic commands, /proc /sys /dev mounts, /tmp write, init, memory/CPU visibility,
network interfaces, dpkg database, optional NTP state.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --log-dir) [ $# -ge 2 ] || { echo "error: --log-dir needs a directory" >&2; exit 2; }; LOGDIR=$2; shift 2 ;;
        --test-deb) [ $# -ge 2 ] || { echo "error: --test-deb needs a file" >&2; exit 2; }; TEST_DEB=$2; shift 2 ;;
        --allow-write) ALLOW_WRITE=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "error: unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

have() { command -v "$1" >/dev/null 2>&1; }
TS=$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null || date +%Y%m%dT%H%M%S 2>/dev/null || echo unknown)
if [ -z "$LOGDIR" ]; then
    LOGDIR="${TMPDIR:-/tmp}/qa-real-hw-smoke-${TS}"
fi
if ! mkdir -p "$LOGDIR" 2>/dev/null; then
    echo "error: cannot create log directory: $LOGDIR" >&2
    exit 3
fi
LOGDIR=$(CDPATH= cd -- "$LOGDIR" && pwd) || exit 3
LOGFILE="$LOGDIR/real-hw-smoke.log"
RESULTS="$LOGDIR/results.tsv"
: > "$RESULTS"
printf 'id\tstatus\tdetail\n' >> "$RESULTS"

PASS_N=0; FAIL_N=0; SKIP_N=0
say() { printf '%s\n' "$*"; printf '%s\n' "$*" >> "$LOGFILE"; }
pass() { PASS_N=$((PASS_N + 1)); printf '%s\tPASS\t%s\n' "$1" "$2" >> "$RESULTS"; say "PASS  $1  $2"; }
fail() { FAIL_N=$((FAIL_N + 1)); printf '%s\tFAIL\t%s\n' "$1" "$2" >> "$RESULTS"; say "FAIL  $1  $2"; }
skip() { SKIP_N=$((SKIP_N + 1)); printf '%s\tSKIP\t%s\n' "$1" "$2" >> "$RESULTS"; say "SKIP  $1  $2"; }

RC=0
run_rc() {
    name=$1; shift
    f="$LOGDIR/$name.out"
    {
        printf '# CMD:'
        for a in "$@"; do printf ' %s' "$a"; done
        printf '\n'
        if have timeout; then timeout 60 "$@" 2>&1; else "$@" 2>&1; fi
        printf '\n# EXIT: %s\n' "$?"
    } > "$f" 2>&1
    RC=$(sed -n 's/^# EXIT: //p' "$f" | tail -n 1)
}
out_of() { sed -e '/^# CMD:/d' -e '/^# EXIT:/d' "$LOGDIR/$1.out" 2>/dev/null; }

say "real-hw-smoke.sh version ${SCRIPT_VERSION}"
say "UTC: ${TS}"
say "host: $(uname -a 2>/dev/null || echo unknown)"
say "user: $(id 2>/dev/null || echo unknown)"
say "NOTE: run only after booting the target rootfs. Results are not verified until"
say "      reviewed by qa-hw-eng and recorded in docs/work/qa-hardware.md."

# H1: architecture
ARCH=$(uname -m 2>/dev/null || true)
if [ "$ARCH" = "loongarch64" ]; then
    pass "H1-host-arch" "uname -m = $ARCH"
else
    fail "H1-host-arch" "uname -m = ${ARCH:-unknown}; expected loongarch64"
fi

# H2: dpkg architecture
if have dpkg; then
    run_rc dpkg-arch dpkg --print-architecture
    if [ "$RC" = 0 ] && out_of dpkg-arch | grep -q '^loong64$'; then
        pass "H2-dpkg-arch" "dpkg --print-architecture = loong64"
    else
        fail "H2-dpkg-arch" "rc=$RC; output=$(out_of dpkg-arch | head -n 1)"
    fi
else
    fail "H2-dpkg-arch" "dpkg not found"
fi

# H3: os-release
if [ -r /etc/os-release ]; then
    OS=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release | tr -d '"' | head -n 1)
    if [ -n "$OS" ]; then
        pass "H3-os-release" "$OS"
    else
        fail "H3-os-release" "PRETTY_NAME empty"
    fi
else
    fail "H3-os-release" "/etc/os-release missing"
fi

# H4: essential packages (core subset of manifests/minimal-rootfs-packages.csv)
ESSENTIAL="base-files base-passwd bash bsdutils coreutils dash debconf debianutils diffutils dpkg e2fsprogs findutils gcc-14-base grep gzip hostname init-system-helpers login mawk mount ncurses-base ncurses-bin passwd perl-base procps sed sensible-utils sysvinit-utils tar util-linux zlib1g"
if have dpkg-query; then
    missing=""
    for p in $ESSENTIAL; do
        st=$(dpkg-query -W -f='${Status}' "$p" 2>/dev/null || true)
        case "$st" in
            *"install ok installed"*) ;;
            *) missing="$missing $p" ;;
        esac
    done
    if [ -z "$missing" ]; then
        pass "H4-essential-packages" "all core essential packages installed"
    else
        fail "H4-essential-packages" "missing:$missing"
    fi
else
    fail "H4-essential-packages" "dpkg-query not found"
fi

# H5: basic commands (required for M1 rootfs)
missing=""
for c in sh ls cat cp mv rm mkdir grep sed tar gzip dpkg dpkg-deb mount umount; do
    have "$c" || missing="$missing $c"
done
if [ -z "$missing" ]; then
    pass "H5-basic-commands" "required basic commands present"
else
    fail "H5-basic-commands" "missing:$missing"
fi

# H6: optional commands (reported, not fatal)
opt_present=""; opt_missing=""
for c in awk ip ss ping ssh systemctl journalctl timedatectl chronyc ntpq; do
    if have "$c"; then opt_present="$opt_present $c"; else opt_missing="$opt_missing $c"; fi
done
if [ -z "$opt_missing" ]; then
    pass "H6-optional-commands" "present:$opt_present"
else
    skip "H6-optional-commands" "present:${opt_present:- none}; missing:$opt_missing"
fi

# H7: /proc /sys /dev mounted
missing=""
for m in /proc /sys /dev; do
    grep -q " $m " /proc/mounts 2>/dev/null || missing="$missing $m"
done
if [ -z "$missing" ]; then
    pass "H7-pseudo-fs" "/proc /sys /dev mounted"
else
    fail "H7-pseudo-fs" "not mounted:$missing"
fi

# H8: /tmp writable
TMPF="/tmp/qa-smoke-write-$$"
if ( : > "$TMPF" ) 2>/dev/null; then
    rm -f "$TMPF" 2>/dev/null
    pass "H8-tmp-writable" "/tmp writable"
else
    fail "H8-tmp-writable" "cannot write /tmp"
fi

# H9: init
INIT=$(cat /proc/1/comm 2>/dev/null || true)
if [ -n "$INIT" ]; then
    pass "H9-init" "PID 1 = $INIT"
else
    fail "H9-init" "cannot read /proc/1/comm"
fi

# H10: memory and CPU visibility
MEM=$(sed -n 's/^MemTotal:[[:space:]]*//p' /proc/meminfo 2>/dev/null | head -n 1)
CPUS=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || true)
[ -n "$CPUS" ] || CPUS=0
if [ -n "$MEM" ] && [ "$CPUS" -gt 0 ] 2>/dev/null; then
    pass "H10-mem-cpu" "MemTotal=$MEM; processors=$CPUS"
else
    fail "H10-mem-cpu" "MemTotal='${MEM:-}' processors=${CPUS}"
fi

# H11: network interfaces
IFACES=""
if [ -d /sys/class/net ]; then
    for d in /sys/class/net/*; do
        [ -e "$d" ] || continue
        n=${d##*/}
        [ "$n" = lo ] && continue
        IFACES="$IFACES $n"
    done
fi
if [ -n "$IFACES" ]; then
    pass "H11-network-ifaces" "non-lo interfaces:$IFACES"
else
    fail "H11-network-ifaces" "no non-lo network interface in /sys/class/net"
fi

# H12: dpkg database readable
if have dpkg; then
    run_rc dpkg-list dpkg -l
    if [ "$RC" = 0 ]; then
        n=$(out_of dpkg-list | grep -c '^ii' || true)
        pass "H12-dpkg-db" "dpkg -l rc=0, installed entries=$n"
    else
        fail "H12-dpkg-db" "dpkg -l rc=$RC"
    fi
else
    fail "H12-dpkg-db" "dpkg not found"
fi

# H13: optional NTP state
if have timedatectl; then
    NTP=$(timedatectl show -p NTPSynchronized --value 2>/dev/null || true)
    if [ "$NTP" = "yes" ]; then
        pass "H13-ntp" "NTPSynchronized=yes"
    else
        skip "H13-ntp" "NTPSynchronized=${NTP:-unknown}"
    fi
else
    skip "H13-ntp" "timedatectl not available"
fi

# H14: optional .deb install/remove (destructive, opt-in)
if [ "$ALLOW_WRITE" -ne 1 ]; then
    skip "H14-deb-install-remove" "not requested (--allow-write)"
elif [ -z "$TEST_DEB" ] || [ ! -f "$TEST_DEB" ]; then
    skip "H14-deb-install-remove" "no --test-deb file"
elif [ "$(id -u 2>/dev/null || echo 1)" -ne 0 ]; then
    skip "H14-deb-install-remove" "requires root"
elif ! have dpkg-deb; then
    skip "H14-deb-install-remove" "dpkg-deb not available"
else
    PKG=$(dpkg-deb -f "$TEST_DEB" Package 2>/dev/null | head -n 1)
    if [ -z "$PKG" ]; then
        skip "H14-deb-install-remove" "cannot read Package from $TEST_DEB"
    else
        run_rc deb-install dpkg -i "$TEST_DEB"
        if [ "$RC" = 0 ]; then
            run_rc deb-remove dpkg -r "$PKG"
            if [ "$RC" = 0 ]; then
                pass "H14-deb-install-remove" "installed and removed $PKG"
            else
                fail "H14-deb-install-remove" "remove failed rc=$RC"
            fi
        else
            fail "H14-deb-install-remove" "install failed rc=$RC"
        fi
    fi
fi

TOTAL=$((PASS_N + FAIL_N + SKIP_N))
say ""
say "SUMMARY pass=${PASS_N} fail=${FAIL_N} skip=${SKIP_N} total=${TOTAL}"
say "results: ${RESULTS}"
say "artifacts: ${LOGDIR}"
say "NOTE: review manually; not valid until recorded in docs/work/qa-hardware.md."
if [ "$FAIL_N" -gt 0 ]; then
    exit 1
fi
exit 0
