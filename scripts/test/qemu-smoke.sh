#!/bin/sh
# qemu-smoke.sh - QEMU user-mode smoke tests for LoongArch (loong64)
#
# Scope:
#   * qemu-loongarch64-static availability / version / -L support
#   * static and dynamic hello-world execution
#   * argv / env / exit-code propagation
#   * optional rootfs checks: ELF arch, dpkg status arch, dpkg exec
#   * optional chroot checks (basic commands, dpkg, .deb install/remove),
#     only when binfmt_misc is ALREADY registered and the caller opts in.
#
# This script is read-only with respect to the host: it writes only to the
# log directory (default: $TMPDIR/qa-qemu-smoke-<UTC>). It never registers
# binfmt, never installs packages and never modifies a rootfs unless
# --chroot is given (then it may copy a test .deb into <rootfs>/tmp).
#
# It does NOT verify kernel, boot, firmware, drivers or real hardware.
# A PASS here is NOT a real-machine compatibility result.
#
# Usage:
#   scripts/test/qemu-smoke.sh [options]
#
# Options:
#   --qemu PATH          qemu-loongarch64-static binary
#   --gcc PATH           cross gcc (loongarch64-linux-gnu-gcc-13 ...)
#   --cross-prefix PFX   e.g. loongarch64-linux-gnu-
#   --sysroot DIR        sysroot used for qemu -L (dynamic binaries)
#   --rootfs DIR         minimal loong64 rootfs (optional)
#   --test-deb FILE      loong64 .deb for chroot install/remove test
#   --log-dir DIR        artifact directory (default: /tmp/qa-qemu-smoke-<UTC>)
#   --chroot             enable chroot tests (requires root + registered binfmt)
#   -h, --help
#
# Environment:
#   QEMU_LOONGARCH64, CROSS_GCC, CROSS_PREFIX, CROSS_EXTRA_FLAGS,
#   CROSS_LD_LIBRARY_PATH, SYSROOT, ROOTFS, TEST_DEB, HELLO_STATIC
#
# CROSS_EXTRA_FLAGS is intentionally word-split, e.g. for a toolchain that was
# extracted from .deb files instead of installed:
#   CROSS_EXTRA_FLAGS="-B/tmp/x/usr/lib/gcc-cross/loongarch64-linux-gnu/13 \
#     -B/tmp/x/usr/libexec/gcc-cross/loongarch64-linux-gnu/13 \
#     -B/tmp/x/usr/bin -B/tmp/x/usr/lib/loongarch64-linux-gnu \
#     --sysroot=/tmp/x"
#   CROSS_LD_LIBRARY_PATH=/tmp/x/usr/lib/x86_64-linux-gnu
#
# STATUS: QEMU-only. NOT verified on real LoongArch hardware.
# Version: 2026-12-26.1

set -u
LC_ALL=C
export LC_ALL
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"

SCRIPT_VERSION="2026-12-26.1"
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)

QEMU_BIN=${QEMU_LOONGARCH64:-}
GCC=${CROSS_GCC:-}
CROSS_PREFIX=${CROSS_PREFIX:-}
CROSS_EXTRA_FLAGS=${CROSS_EXTRA_FLAGS:-}
CROSS_LD_LIBRARY_PATH=${CROSS_LD_LIBRARY_PATH:-}
SYSROOT=${SYSROOT:-}
ROOTFS=${ROOTFS:-}
TEST_DEB=${TEST_DEB:-}
HELLO_STATIC=${HELLO_STATIC:-}
LOGDIR=""
CHROOT=0

usage() {
    cat <<'EOF'
qemu-smoke.sh - QEMU user-mode smoke tests for LoongArch (loong64)

Usage:
  scripts/test/qemu-smoke.sh [options]

Options:
  --qemu PATH          qemu-loongarch64-static binary
  --gcc PATH           cross gcc (loongarch64-linux-gnu-gcc-13 ...)
  --cross-prefix PFX   e.g. loongarch64-linux-gnu-
  --sysroot DIR        sysroot used for qemu -L (dynamic binaries)
  --rootfs DIR         minimal loong64 rootfs (optional)
  --test-deb FILE      loong64 .deb for chroot install/remove test
  --log-dir DIR        artifact directory (default: /tmp/qa-qemu-smoke-<UTC>)
  --chroot             enable chroot tests (root + pre-registered binfmt only)
  -h, --help           show this help

Without --gcc/--cross-prefix only the bundled static fixture is used.
Without --rootfs the dpkg/.deb tests are reported as SKIP, not PASS.
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --qemu) [ $# -ge 2 ] || { echo "error: --qemu needs a path" >&2; exit 2; }; QEMU_BIN=$2; shift 2 ;;
        --gcc) [ $# -ge 2 ] || { echo "error: --gcc needs a path" >&2; exit 2; }; GCC=$2; shift 2 ;;
        --cross-prefix) [ $# -ge 2 ] || { echo "error: --cross-prefix needs a value" >&2; exit 2; }; CROSS_PREFIX=$2; shift 2 ;;
        --sysroot) [ $# -ge 2 ] || { echo "error: --sysroot needs a directory" >&2; exit 2; }; SYSROOT=$2; shift 2 ;;
        --rootfs) [ $# -ge 2 ] || { echo "error: --rootfs needs a directory" >&2; exit 2; }; ROOTFS=$2; shift 2 ;;
        --test-deb) [ $# -ge 2 ] || { echo "error: --test-deb needs a file" >&2; exit 2; }; TEST_DEB=$2; shift 2 ;;
        --log-dir) [ $# -ge 2 ] || { echo "error: --log-dir needs a directory" >&2; exit 2; }; LOGDIR=$2; shift 2 ;;
        --chroot) CHROOT=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "error: unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

have() { command -v "$1" >/dev/null 2>&1; }
TS=$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null || date +%Y%m%dT%H%M%S 2>/dev/null || echo unknown)
if [ -z "$LOGDIR" ]; then
    LOGDIR="${TMPDIR:-/tmp}/qa-qemu-smoke-${TS}"
fi
if ! mkdir -p "$LOGDIR" 2>/dev/null; then
    echo "error: cannot create log directory: $LOGDIR" >&2
    exit 3
fi
LOGDIR=$(CDPATH= cd -- "$LOGDIR" && pwd) || exit 3
LOGFILE="$LOGDIR/qemu-smoke.log"
RESULTS="$LOGDIR/results.tsv"
: > "$RESULTS"
printf 'id\tstatus\tdetail\n' >> "$RESULTS"

PASS_N=0
FAIL_N=0
SKIP_N=0

say() {
    printf '%s\n' "$*"
    printf '%s\n' "$*" >> "$LOGFILE"
}
pass() { PASS_N=$((PASS_N + 1)); printf '%s\tPASS\t%s\n' "$1" "$2" >> "$RESULTS"; say "PASS  $1  $2"; }
fail() { FAIL_N=$((FAIL_N + 1)); printf '%s\tFAIL\t%s\n' "$1" "$2" >> "$RESULTS"; say "FAIL  $1  $2"; }
skip() { SKIP_N=$((SKIP_N + 1)); printf '%s\tSKIP\t%s\n' "$1" "$2" >> "$RESULTS"; say "SKIP  $1  $2"; }

RC=0
# run_rc NAME CMD [ARGS...] : capture output to LOGDIR/NAME.out, set RC
run_rc() {
    name=$1; shift
    f="$LOGDIR/$name.out"
    {
        printf '# CMD:'
        for a in "$@"; do printf ' %s' "$a"; done
        printf '\n'
        if have timeout; then
            timeout 120 "$@" 2>&1
        else
            "$@" 2>&1
        fi
        printf '\n# EXIT: %s\n' "$?"
    } > "$f" 2>&1
    RC=$(sed -n 's/^# EXIT: //p' "$f" | tail -n 1)
}

# output of a captured command without the header/trailer
out_of() {
    sed -e '/^# CMD:/d' -e '/^# EXIT:/d' "$LOGDIR/$1.out" 2>/dev/null
}

# compile_c NAME SRC OUT [EXTRA GCC ARGS...]
compile_c() {
    name=$1; src=$2; out=$3; shift 3
    f="$LOGDIR/$name.compile.out"
    {
        printf '# CMD: %s %s' "$GCC" "$CROSS_EXTRA_FLAGS"
        for a in "$@"; do printf ' %s' "$a"; done
        printf ' -o %s %s\n' "$out" "$src"
        if [ -n "$CROSS_LD_LIBRARY_PATH" ]; then
            LD_LIBRARY_PATH="${CROSS_LD_LIBRARY_PATH}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
                timeout 180 "$GCC" $CROSS_EXTRA_FLAGS "$@" -o "$out" "$src" 2>&1
        else
            timeout 180 "$GCC" $CROSS_EXTRA_FLAGS "$@" -o "$out" "$src" 2>&1
        fi
        printf '\n# EXIT: %s\n' "$?"
    } > "$f" 2>&1
    RC=$(sed -n 's/^# EXIT: //p' "$f" | tail -n 1)
}

say "qemu-smoke.sh version ${SCRIPT_VERSION}"
say "UTC: ${TS}"
say "repo: ${REPO_ROOT}"
say "log dir: ${LOGDIR}"
say "host: $(uname -a 2>/dev/null || echo unknown)"
say "host arch: $(uname -m 2>/dev/null || echo unknown)"
say "NOTE: QEMU user-mode only; NOT a real-hardware compatibility result."

# ---------------------------------------------------------------- Q1 qemu
if [ -z "$QEMU_BIN" ]; then
    for cand in \
        "$REPO_ROOT/data/processed/tools/qemu/usr/bin/qemu-loongarch64-static" \
        "$(command -v qemu-loongarch64-static 2>/dev/null || true)" \
        "$(command -v qemu-loongarch64 2>/dev/null || true)"; do
        if [ -n "$cand" ] && [ -x "$cand" ]; then
            QEMU_BIN=$cand
            break
        fi
    done
fi
if [ -n "$QEMU_BIN" ] && [ -x "$QEMU_BIN" ]; then
    QEMU_STATIC=unknown
    if have file; then
        file "$QEMU_BIN" > "$LOGDIR/qemu-file.out" 2>&1
        if grep -q -E 'statically linked|static-pie linked' "$LOGDIR/qemu-file.out" 2>/dev/null; then
            QEMU_STATIC=yes
        else
            QEMU_STATIC=no
        fi
    fi
    pass "Q1-qemu-present" "path=$QEMU_BIN static=$QEMU_STATIC"
else
    QEMU_BIN=""
    fail "Q1-qemu-present" "qemu-loongarch64-static not found (set --qemu or extract data/raw/debs/qemu-user-static.deb to data/processed/tools/qemu/)"
fi

if [ -n "$QEMU_BIN" ]; then
    run_rc qemu-version "$QEMU_BIN" --version
    if [ "$RC" = 0 ] && out_of qemu-version | grep -q 'qemu-loongarch64'; then
        pass "Q2-qemu-version" "$(out_of qemu-version | head -n 1)"
    else
        fail "Q2-qemu-version" "rc=$RC; see qemu-version.out"
    fi

    run_rc qemu-help "$QEMU_BIN" --help
    if [ "$RC" = 0 ] && out_of qemu-help | grep -q -E '(-L path|QEMU_LD_PREFIX)'; then
        pass "Q3-qemu-help-L" "--help lists -L / QEMU_LD_PREFIX"
    else
        fail "Q3-qemu-help-L" "rc=$RC; -L option not found in help"
    fi
else
    skip "Q2-qemu-version" "qemu missing"
    skip "Q3-qemu-help-L" "qemu missing"
fi

# ---------------------------------------------------------------- fixtures
FIXTURES="$REPO_ROOT/tests/m1/fixtures"
HELLO_FIXTURE="$FIXTURES/hello-static.loong64"
EXIT42_FIXTURE="$FIXTURES/exit42-static.loong64"

# Q4: bundled libc-free static hello (works with no cross toolchain)
if [ -n "$QEMU_BIN" ] && [ -f "$HELLO_FIXTURE" ]; then
    run_rc hello-static-fixture "$QEMU_BIN" "$HELLO_FIXTURE"
    if [ "$RC" = 0 ] && out_of hello-static-fixture | grep -q '^hello loong64$'; then
        pass "Q4-static-hello-fixture" "bundled libc-free static fixture ran"
    else
        fail "Q4-static-hello-fixture" "rc=$RC; output=$(out_of hello-static-fixture | head -n 1)"
    fi
else
    skip "Q4-static-hello-fixture" "qemu or fixture missing"
fi

# Q5: exit code propagation
if [ -n "$QEMU_BIN" ] && [ -f "$EXIT42_FIXTURE" ]; then
    run_rc exit42-fixture "$QEMU_BIN" "$EXIT42_FIXTURE"
    if [ "$RC" = 42 ]; then
        pass "Q5-exit-code" "fixture exited 42 (qemu propagated status)"
    else
        fail "Q5-exit-code" "expected 42, got rc=$RC"
    fi
else
    skip "Q5-exit-code" "qemu or fixture missing"
fi

# Q6: libc static hello with argv/env (needs cross gcc)
if [ -z "$GCC" ] && [ -n "$CROSS_PREFIX" ]; then
    if have "${CROSS_PREFIX}gcc"; then
        GCC=$(command -v "${CROSS_PREFIX}gcc")
    fi
fi
if [ -z "$GCC" ]; then
    for cand in loongarch64-linux-gnu-gcc-13 loongarch64-linux-gnu-gcc; do
        if have "$cand"; then
            GCC=$(command -v "$cand")
            break
        fi
    done
fi
if [ -n "$GCC" ] && [ ! -x "$GCC" ]; then
    GCC=$(command -v "$GCC" 2>/dev/null || true)
fi

if [ -n "$GCC" ] && [ -x "$GCC" ]; then
    say "cross gcc: $GCC"
    if [ -f "$FIXTURES/hello.c" ]; then
        compile_c hello-static-libc "$FIXTURES/hello.c" "$LOGDIR/hello-static-libc.loong64" -static -O2
        if [ "$RC" = 0 ] && [ -x "$LOGDIR/hello-static-libc.loong64" ]; then
            if [ -n "$QEMU_BIN" ]; then
                run_rc hello-static-libc env QA_MARKER=qa-env "$QEMU_BIN" "$LOGDIR/hello-static-libc.loong64" qa-arg
                if [ "$RC" = 0 ] && \
                   out_of hello-static-libc | grep -q '^hello loong64$' && \
                   out_of hello-static-libc | grep -q '^argc=2$' && \
                   out_of hello-static-libc | grep -q '^argv\[1\]=qa-arg$' && \
                   out_of hello-static-libc | grep -q '^env QA_MARKER=qa-env$'; then
                    pass "Q6-libc-static-hello" "static libc hello: argv/env/output ok"
                else
                    fail "Q6-libc-static-hello" "rc=$RC; see hello-static-libc.out"
                fi
            else
                skip "Q6-libc-static-hello" "qemu missing"
            fi
        else
            fail "Q6-libc-static-hello" "compile failed rc=$RC; see hello-static-libc.compile.out"
        fi
    else
        skip "Q6-libc-static-hello" "fixture hello.c missing"
    fi

    # Q7: dynamic libc hello with -L sysroot
    SYSROOT_USE="$SYSROOT"
    [ -n "$SYSROOT_USE" ] || SYSROOT_USE="$ROOTFS"
    if [ -z "$SYSROOT_USE" ] && [ -d /usr/loongarch64-linux-gnu ]; then
        SYSROOT_USE=/usr/loongarch64-linux-gnu
    fi
    if [ -n "$SYSROOT_USE" ] && [ -d "$SYSROOT_USE" ]; then
        compile_c hello-dynamic "$FIXTURES/hello.c" "$LOGDIR/hello-dynamic.loong64" -O2
        if [ "$RC" = 0 ] && [ -x "$LOGDIR/hello-dynamic.loong64" ]; then
            if [ -n "$QEMU_BIN" ]; then
                run_rc hello-dynamic env QA_MARKER=qa-env "$QEMU_BIN" -L "$SYSROOT_USE" "$LOGDIR/hello-dynamic.loong64" qa-arg
                if [ "$RC" = 0 ] && \
                   out_of hello-dynamic | grep -q '^hello loong64$' && \
                   out_of hello-dynamic | grep -q '^argc=2$' && \
                   out_of hello-dynamic | grep -q '^env QA_MARKER=qa-env$'; then
                    pass "Q7-libc-dynamic-hello" "-L $SYSROOT_USE; argv/env/output ok"
                else
                    fail "Q7-libc-dynamic-hello" "rc=$RC; see hello-dynamic.out"
                fi
            else
                skip "Q7-libc-dynamic-hello" "qemu missing"
            fi
        else
            fail "Q7-libc-dynamic-hello" "compile failed rc=$RC; see hello-dynamic.compile.out"
        fi
    else
        skip "Q7-libc-dynamic-hello" "no sysroot (-L) found; set --sysroot or --rootfs"
    fi
else
    skip "Q6-libc-static-hello" "cross gcc not found (set --gcc or CROSS_GCC); bundled fixture still tested"
    skip "Q7-libc-dynamic-hello" "cross gcc not found"
fi

# ---------------------------------------------------------------- rootfs
ROOTFS_DPKG=""
if [ -n "$ROOTFS" ]; then
    if [ ! -d "$ROOTFS" ]; then
        fail "Q8-rootfs-present" "not a directory: $ROOTFS"
    else
        pass "Q8-rootfs-present" "$ROOTFS"
        for p in "$ROOTFS/usr/bin/dpkg" "$ROOTFS/bin/dpkg"; do
            if [ -f "$p" ]; then ROOTFS_DPKG=$p; break; fi
        done
        # Q9: ELF architecture of a rootfs binary
        if [ -n "$ROOTFS_DPKG" ]; then
            if have file; then
                file "$ROOTFS_DPKG" > "$LOGDIR/rootfs-dpkg-file.out" 2>&1
                if grep -q 'LoongArch' "$LOGDIR/rootfs-dpkg-file.out"; then
                    pass "Q9-rootfs-elf-arch" "dpkg is a LoongArch ELF: $(cat "$LOGDIR/rootfs-dpkg-file.out")"
                else
                    fail "Q9-rootfs-elf-arch" "dpkg is not LoongArch: $(cat "$LOGDIR/rootfs-dpkg-file.out")"
                fi
            else
                skip "Q9-rootfs-elf-arch" "file command missing"
            fi
        else
            skip "Q9-rootfs-elf-arch" "no /usr/bin/dpkg or /bin/dpkg in rootfs"
        fi
        # Q10: dpkg status Architecture values
        if [ -r "$ROOTFS/var/lib/dpkg/status" ]; then
            grep '^Architecture:' "$ROOTFS/var/lib/dpkg/status" | awk '{print $2}' | sort | uniq -c > "$LOGDIR/rootfs-dpkg-arch-counts.txt"
            bad=$(grep -v -E ' (loong64|all)$' "$LOGDIR/rootfs-dpkg-arch-counts.txt" || true)
            total=$(grep -c '^Architecture:' "$ROOTFS/var/lib/dpkg/status" || true)
            if [ "${total:-0}" -gt 0 ] && [ -z "$bad" ]; then
                pass "Q10-rootfs-dpkg-status-arch" "$total packages, all Architecture loong64/all"
            else
                fail "Q10-rootfs-dpkg-status-arch" "unexpected Architecture values: $(printf '%s' "$bad" | tr '\n' ';')"
            fi
        else
            skip "Q10-rootfs-dpkg-status-arch" "rootfs/var/lib/dpkg/status missing (rootfs not built yet?)"
        fi
        # Q11: run rootfs dpkg under qemu -L (not chrooted; status check above is authoritative)
        if [ -n "$ROOTFS_DPKG" ] && [ -n "$QEMU_BIN" ]; then
            run_rc rootfs-dpkg-exec "$QEMU_BIN" -L "$ROOTFS" "$ROOTFS_DPKG" --print-architecture
            if [ "$RC" = 0 ] && out_of rootfs-dpkg-exec | grep -q '^loong64$'; then
                pass "Q11-rootfs-dpkg-exec" "qemu -L; output loong64 (not chrooted)"
            else
                fail "Q11-rootfs-dpkg-exec" "rc=$RC; output=$(out_of rootfs-dpkg-exec | head -n 1)"
            fi
        else
            skip "Q11-rootfs-dpkg-exec" "rootfs dpkg or qemu missing"
        fi
    fi
else
    skip "Q8-rootfs-present" "no --rootfs given"
    skip "Q9-rootfs-elf-arch" "no --rootfs given"
    skip "Q10-rootfs-dpkg-status-arch" "no --rootfs given"
    skip "Q11-rootfs-dpkg-exec" "no --rootfs given"
fi

# ---------------------------------------------------------------- chroot (opt-in)
BINFMT_OK=0
if [ -r /proc/sys/fs/binfmt_misc/qemu-loongarch64 ]; then
    if grep -q '^enabled' /proc/sys/fs/binfmt_misc/qemu-loongarch64 2>/dev/null; then
        BINFMT_OK=1
    fi
fi

if [ "$CHROOT" -ne 1 ]; then
    skip "Q12-chroot-basic-commands" "not requested (--chroot); requires root + binfmt_misc"
    skip "Q13-chroot-dpkg-arch" "not requested (--chroot); requires root + binfmt_misc"
    skip "Q14-chroot-deb-install-remove" "not requested (--chroot); requires root + binfmt_misc + --test-deb"
elif [ -z "$ROOTFS" ] || [ ! -d "$ROOTFS" ]; then
    skip "Q12-chroot-basic-commands" "no --rootfs"
    skip "Q13-chroot-dpkg-arch" "no --rootfs"
    skip "Q14-chroot-deb-install-remove" "no --rootfs"
elif [ "$(id -u 2>/dev/null || echo 1)" -ne 0 ]; then
    skip "Q12-chroot-basic-commands" "chroot requires root"
    skip "Q13-chroot-dpkg-arch" "chroot requires root"
    skip "Q14-chroot-deb-install-remove" "chroot requires root"
elif [ "$BINFMT_OK" -ne 1 ]; then
    skip "Q12-chroot-basic-commands" "binfmt_misc qemu-loongarch64 not enabled; NOT registered automatically"
    skip "Q13-chroot-dpkg-arch" "binfmt_misc qemu-loongarch64 not enabled; NOT registered automatically"
    skip "Q14-chroot-deb-install-remove" "binfmt_misc qemu-loongarch64 not enabled; NOT registered automatically"
else
    run_rc chroot-basic chroot "$ROOTFS" /bin/sh -c 'echo qa-ok; uname -m'
    if [ "$RC" = 0 ] && out_of chroot-basic | grep -q '^qa-ok$' && out_of chroot-basic | grep -q 'loongarch64'; then
        pass "Q12-chroot-basic-commands" "sh/uname ran in chroot"
    else
        fail "Q12-chroot-basic-commands" "rc=$RC; see chroot-basic.out"
    fi

    run_rc chroot-dpkg chroot "$ROOTFS" dpkg --print-architecture
    if [ "$RC" = 0 ] && out_of chroot-dpkg | grep -q '^loong64$'; then
        pass "Q13-chroot-dpkg-arch" "dpkg --print-architecture = loong64"
    else
        fail "Q13-chroot-dpkg-arch" "rc=$RC; see chroot-dpkg.out"
    fi

    if [ -n "$TEST_DEB" ] && [ -f "$TEST_DEB" ]; then
        if have dpkg-deb; then
            PKG=$(dpkg-deb -f "$TEST_DEB" Package 2>/dev/null | head -n 1)
            if [ -n "$PKG" ]; then
                [ -d "$ROOTFS/tmp" ] || mkdir -p "$ROOTFS/tmp" 2>/dev/null
                cp "$TEST_DEB" "$ROOTFS/tmp/qa-test.deb" 2>/dev/null
                run_rc chroot-deb-install chroot "$ROOTFS" dpkg -i /tmp/qa-test.deb
                if [ "$RC" = 0 ]; then
                    run_rc chroot-deb-remove chroot "$ROOTFS" dpkg -r "$PKG"
                    if [ "$RC" = 0 ]; then
                        pass "Q14-chroot-deb-install-remove" "installed and removed $PKG"
                    else
                        fail "Q14-chroot-deb-install-remove" "remove failed rc=$RC; see chroot-deb-remove.out"
                    fi
                else
                    fail "Q14-chroot-deb-install-remove" "install failed rc=$RC; see chroot-deb-install.out"
                fi
                rm -f "$ROOTFS/tmp/qa-test.deb" 2>/dev/null
            else
                skip "Q14-chroot-deb-install-remove" "cannot read Package from $TEST_DEB"
            fi
        else
            skip "Q14-chroot-deb-install-remove" "dpkg-deb missing on host"
        fi
    else
        skip "Q14-chroot-deb-install-remove" "no --test-deb given"
    fi
fi

# ---------------------------------------------------------------- summary
TOTAL=$((PASS_N + FAIL_N + SKIP_N))
say ""
say "SUMMARY pass=${PASS_N} fail=${FAIL_N} skip=${SKIP_N} total=${TOTAL}"
say "results: ${RESULTS}"
say "artifacts: ${LOGDIR}"
say "NOTE: QEMU user-mode smoke test only. Real-machine compatibility is NOT verified."

if [ "$FAIL_N" -gt 0 ]; then
    exit 1
fi
exit 0
