#!/usr/bin/env bash
# T57: rebuild Ubuntu Noble dash 0.5.12-6ubuntu5 for loong64 with explicit
# PIE flags so /bin/dash (and /bin/sh via the usrmerge layout) is DYN with
# no DT_TEXTREL.  The existing W3 dash package is read-only and untouched.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUTROOT="${OUTROOT:-$REPO/data/processed/m2-t57/dash}"
LOG="${M2_T57_BUILD_LOG:-$REPO/reports/work/m2-systemd-dash-build.log}"
DSC="${DSC:-$REPO/data/raw/w3/dash/dash_0.5.12-6ubuntu5.dsc}"
TARGET_SYSROOT="${TARGET_SYSROOT:-$REPO/data/processed/w3-build/target-sysroot}"
ORIG_DEB="$REPO/data/processed/w3-build/dash/dash_0.5.12-6ubuntu5_loong64.deb"
ORIG_RULES="$REPO/data/processed/w3-build/dash/src/debian/rules"
SRC="$OUTROOT/src"

case "$OUTROOT" in
  "$REPO/data/processed/w3-build/dash"|"$REPO/data/processed/w3-build/dash/"*)
    echo "ERROR: refusing to overwrite original W3 dash output: $OUTROOT" >&2
    exit 1 ;;
  "$REPO/data/processed/m2-t57/"*) : ;;
  *) echo "ERROR: OUTROOT must be under $REPO/data/processed/m2-t57: $OUTROOT" >&2; exit 1 ;;
esac
[ -f "$DSC" ] || { echo "ERROR: missing dash dsc: $DSC" >&2; exit 1; }
[ -f "$ORIG_DEB" ] || { echo "ERROR: missing original dash deb: $ORIG_DEB" >&2; exit 1; }
[ -f "$REPO/data/processed/w3-build/target-sysroot/usr/lib/loongarch64-linux-gnu/libc.so" ] || {
  echo "ERROR: missing target sysroot: $TARGET_SYSROOT" >&2; exit 1; }
if [ -e "$OUTROOT" ]; then
  echo "ERROR: output already exists (preserve failed attempt; choose another OUTROOT): $OUTROOT" >&2
  exit 1
fi

mkdir -p "$(dirname "$LOG")" "$OUTROOT"
exec > >(tee "$LOG") 2>&1

orig_deb_sha="$(sha256sum "$ORIG_DEB" | awk '{print $1}')"
orig_rules_sha="$(sha256sum "$ORIG_RULES" | awk '{print $1}')"

echo "# M2 T57 PIE dash build"
echo "date: $(date -Is)"
echo "outroot: $OUTROOT"
echo "dsc: $DSC"
echo "target_sysroot: $TARGET_SYSROOT"
echo "original_dash_deb_sha256: $orig_deb_sha"
echo "original_rules_sha256: $orig_rules_sha"
echo

echo "== extract fresh dash source =="
dpkg-source -x "$DSC" "$SRC"
echo

echo "== PIE flags (dpkg-buildflags sees loong64 PIE as builtin; append explicit flags) =="
export PATH="$REPO/reports/work/toolchain-cross-bin:$PATH"
export TARGET_SYSROOT
export DEB_BUILD_PROFILES='nocheck nodoc'
export DEB_BUILD_OPTIONS='nocheck nodoc'
export DEB_CPPFLAGS_APPEND="-I$TARGET_SYSROOT/usr/include -I$TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"
export DEB_CFLAGS_APPEND='-fPIE'
export DEB_LDFLAGS_APPEND="-L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -pie"
export QEMU_LD_PREFIX="${QEMU_LD_PREFIX:-/usr/loongarch64-linux-gnu}"
echo "DEB_CFLAGS_APPEND=$DEB_CFLAGS_APPEND"
echo "DEB_LDFLAGS_APPEND=$DEB_LDFLAGS_APPEND"
echo "DEB_BUILD_PROFILES=$DEB_BUILD_PROFILES"
echo "DEB_BUILD_OPTIONS=$DEB_BUILD_OPTIONS"
echo

echo "== clean build (JOBS=2) =="
( cd "$SRC" && dpkg-buildpackage -a loong64 -d -b -uc -us -j2 )
echo

echo "== verify PIE flags appeared in build commands =="
compile_pie="$(grep -c -- 'loongarch64-linux-gnu-gcc .* -fPIE' "$LOG" || true)"
link_pie="$(grep -c -- 'loongarch64-linux-gnu-gcc .* -pie' "$LOG" || true)"
echo "compile_pie_lines=$compile_pie"
echo "link_pie_lines=$link_pie"
[ "$compile_pie" -gt 0 ] || { echo "ERROR: no -fPIE compile command found" >&2; exit 1; }
[ "$link_pie" -gt 0 ] || { echo "ERROR: no -pie link command found" >&2; exit 1; }
echo

echo "== verify deb and ELF =="
DASH_DEB="$OUTROOT/dash_0.5.12-6ubuntu5_loong64.deb"
[ -f "$DASH_DEB" ] || { echo "ERROR: missing built dash deb: $DASH_DEB" >&2; exit 1; }
sha256sum "$DASH_DEB"
VERIFY="$OUTROOT/verify-root"
rm -rf "$VERIFY"
dpkg-deb -x "$DASH_DEB" "$VERIFY"
DASH_BIN="$VERIFY/usr/bin/dash"
[ -f "$DASH_BIN" ] || { echo "ERROR: dash deb does not contain usr/bin/dash" >&2; exit 1; }
echo "--- ELF header"
readelf -h "$DASH_BIN" | grep -E 'Type:|Machine:'
echo "--- dynamic flags"
readelf -d "$DASH_BIN" | grep -E 'TEXTREL|FLAGS' || true
if readelf -d "$DASH_BIN" | grep -q 'TEXTREL'; then
  echo "ERROR: new dash still has TEXTREL" >&2
  exit 1
fi
if ! readelf -h "$DASH_BIN" | grep -q 'Type:.*DYN'; then
  echo "ERROR: new dash is not DYN/PIE" >&2
  exit 1
fi
echo "M2_SYSTEMD_DASH_ELF_TYPE=DYN"
echo "M2_SYSTEMD_DASH_TEXTREL=0"

echo "== verify source/packaging untouched and original artifacts unchanged =="
new_rules_sha="$(sha256sum "$SRC/debian/rules" | awk '{print $1}')"
echo "new_rules_sha256: $new_rules_sha"
[ "$new_rules_sha" = "$orig_rules_sha" ] || { echo "ERROR: debian/rules changed unexpectedly" >&2; exit 1; }
now_deb_sha="$(sha256sum "$ORIG_DEB" | awk '{print $1}')"
[ "$now_deb_sha" = "$orig_deb_sha" ] || { echo "ERROR: original W3 dash deb changed" >&2; exit 1; }
echo "ORIGINAL_DASH_DEB_UNCHANGED=yes"
echo "SOURCE_RULES_UNCHANGED=yes"
echo

echo "== artifacts =="
ls -lh "$OUTROOT"/dash_0.5.12-6ubuntu5_loong64.deb "$OUTROOT"/ash_0.5.12-6ubuntu5_all.deb "$OUTROOT"/dash-dbgsym_0.5.12-6ubuntu5_loong64.ddeb 2>/dev/null || true
echo "M2_SYSTEMD_DASH_BUILD_OK"
