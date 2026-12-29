#!/usr/bin/env bash
# T60: reproducible test for the shared dpkg-shlibdeps/dh_shlibdeps /lib
# search-path fix.  Builds a tiny LoongArch binary with NEEDED
# libcryptsetup.so.12 (which lives in target sysroot /lib/loongarch64-linux-gnu)
# and verifies that the shared wrapper resolves it while the old search paths
# (without /lib) fail.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
S="${TARGET_SYSROOT:-$REPO/data/processed/w3-build/target-sysroot}"
LOG="${M2_SHLIBDEPS_TEST_LOG:-$REPO/reports/work/m2-systemd-shlibdeps-path-test.log}"
TOOLBIN="$REPO/reports/work/toolchain-cross-bin"
SHARED_WRAPPER="$TOOLBIN/dpkg-shlibdeps"
TARGET_SHILIBS="$TOOLBIN/target-shlibs.local"

[ -d "$S/lib/loongarch64-linux-gnu" ] || { echo "ERROR: missing $S/lib/loongarch64-linux-gnu" >&2; exit 1; }
[ -f "$TARGET_SHILIBS" ] || { echo "ERROR: missing $TARGET_SHILIBS" >&2; exit 1; }
[ -x "$SHARED_WRAPPER" ] || { echo "ERROR: missing shared wrapper: $SHARED_WRAPPER" >&2; exit 1; }
mkdir -p "$(dirname "$LOG")"

tmp="$(mktemp -d /tmp/m2-t60-shlibdeps.XXXXXX)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/debian"
cat > "$tmp/debian/control" <<'EOF'
Source: shlibdeps-test
Maintainer: test <test@example.com>

Package: shlibdeps-test
Architecture: any
Depends: ${shlibs:Depends}
EOF
cat > "$tmp/cryptsetup-need.c" <<'EOF'
int main(void) { return 0; }
EOF

export TARGET_SYSROOT="$S"
export PATH="$TOOLBIN:$PATH"

CC="$TOOLBIN/loongarch64-linux-gnu-gcc"
"$CC" "$tmp/cryptsetup-need.c" -o "$tmp/cryptsetup-need" \
  -Wl,--no-as-needed \
  -L"$S/lib/loongarch64-linux-gnu" \
  -L"$S/usr/lib/loongarch64-linux-gnu" \
  -Wl,-rpath-link,"$S/lib/loongarch64-linux-gnu" \
  -Wl,-rpath-link,"$S/usr/lib/loongarch64-linux-gnu" \
  -lcryptsetup

needed="$(readelf -d "$tmp/cryptsetup-need" | grep NEEDED | grep 'libcryptsetup.so.12' || true)"
if [ -z "$needed" ]; then
  echo "ERROR: test binary does not have NEEDED libcryptsetup.so.12" >&2
  exit 1
fi

# A caller shlibs file with only the new library entry; the shared wrapper
# must merge its target-shlibs.local fallback for libc/other dependencies.
cat > "$tmp/caller.shlibs" <<'EOF'
libcryptsetup 12 libcryptsetup12 (>= 2:2.7.0)
EOF
cat "$tmp/caller.shlibs" "$TARGET_SHILIBS" > "$tmp/merged.shlibs"

old_rc=0
( cd "$tmp" && /usr/bin/dpkg-shlibdeps -O -L"$tmp/merged.shlibs" \
  -l"$S/usr/lib/loongarch64-linux-gnu" \
  -l/usr/loongarch64-linux-gnu/lib \
  "$tmp/cryptsetup-need" ) > "$tmp/old.out" 2> "$tmp/old.err" || old_rc=$?

new_rc=0
( cd "$tmp" && /usr/bin/dpkg-shlibdeps -O -L"$tmp/merged.shlibs" \
  -l"$S/usr/lib/loongarch64-linux-gnu" \
  -l"$S/lib/loongarch64-linux-gnu" \
  -l/usr/loongarch64-linux-gnu/lib \
  "$tmp/cryptsetup-need" ) > "$tmp/new.out" 2> "$tmp/new.err" || new_rc=$?

wrap_rc=0
( cd "$tmp" && "$SHARED_WRAPPER" -O -L"$tmp/caller.shlibs" \
  "$tmp/cryptsetup-need" ) > "$tmp/wrap.out" 2> "$tmp/wrap.err" || wrap_rc=$?

echo "old_path_rc=$old_rc (expected non-zero)" | tee "$LOG"
echo "new_path_rc=$new_rc (expected 0)" | tee -a "$LOG"
echo "shared_wrapper_rc=$wrap_rc (expected 0)" | tee -a "$LOG"
echo "--- shared wrapper output ---" | tee -a "$LOG"
cat "$tmp/wrap.out" | tee -a "$LOG"
if [ "$wrap_rc" -eq 0 ] && grep -q 'libcryptsetup12' "$tmp/wrap.out"; then
  echo "SHARED_WRAPPER_RESOLVED_LIBCRYPTSETUP=yes" | tee -a "$LOG"
else
  echo "ERROR: shared wrapper did not resolve libcryptsetup12" | tee -a "$LOG"
  cat "$tmp/wrap.err" | tee -a "$LOG"
  exit 1
fi
if [ "$old_rc" -eq 0 ]; then
  echo "ERROR: old search paths unexpectedly resolved libcryptsetup (test not discriminative)" | tee -a "$LOG"
  exit 1
fi
if [ "$new_rc" -ne 0 ]; then
  echo "ERROR: direct new path did not resolve libcryptsetup" | tee -a "$LOG"
  cat "$tmp/new.err" | tee -a "$LOG"
  exit 1
fi
echo "M2_SYSTEMD_SHLIBDEPS_PATH_TEST=OK" | tee -a "$LOG"
