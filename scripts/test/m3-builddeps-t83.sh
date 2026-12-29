#!/usr/bin/env bash
# T83: isolated clean build for a missing build-dependency source package.
# Usage: m3-builddeps-t83.sh <source> <dsc-path> [outroot] [build-flag]
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SOURCE="${1:-}"
DSC_ARG="${2:-}"
OUTROOT="${3:-$REPO/data/processed/m3-t83-builddeps}"
BUILD_FLAG="${4:--B}"
[ -n "$SOURCE" ] && [ -n "$DSC_ARG" ] || {
  echo "usage: m3-builddeps-t83.sh <source> <dsc-path> [outroot] [build-flag]" >&2
  exit 2
}

TARGET_STATUS="$REPO/reports/work/t69-target-dpkg-status.txt"
TARGET_SYSROOT="$REPO/data/processed/w3-build/target-sysroot"
case "$DSC_ARG" in /*) DSC="$DSC_ARG" ;; *) DSC="$REPO/$DSC_ARG" ;; esac
OUTDIR="$OUTROOT/$SOURCE"
LOG="$REPO/reports/work/t83-builddep-${SOURCE}.log"

[ -f "$TARGET_STATUS" ] || { echo "ERROR: missing target status" >&2; exit 1; }
[ -f "$DSC" ] || { echo "ERROR: missing dsc: $DSC" >&2; exit 1; }
[ -d "$TARGET_SYSROOT" ] || { echo "ERROR: missing target sysroot" >&2; exit 1; }
[ -e "$OUTDIR" ] && { echo "ERROR: output exists: $OUTDIR" >&2; exit 1; }
[ -e "$LOG" ] && { echo "ERROR: log exists: $LOG" >&2; exit 1; }

mkdir -p "$OUTROOT" "$OUTDIR" "$REPO/reports/work"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1

echo "# T83 build-dependency clean build"
echo "date: $(date -Is)"
echo "source: $SOURCE"
echo "dsc: $DSC"
echo "dsc_sha256: $(sha256sum "$DSC" | awk '{print $1}')"
echo "outdir: $OUTDIR"
echo "build_flag: $BUILD_FLAG"
echo "target_sysroot: $TARGET_SYSROOT"
echo "target_status: $TARGET_STATUS (T69, read-only)"
echo "include_style: isystem"
echo "command: dpkg-buildpackage --admindir=<temp> -a loong64 $BUILD_FLAG -uc -us -j2 (no -d)"
echo

ADM="$(mktemp -d "${TMPDIR:-/tmp}/t83-builddep-admin.XXXXXX")"
trap 'rm -rf "$ADM"' EXIT
python3 - "$TARGET_STATUS" "$ADM/status" <<'PY'
import re, sys
target_text = open(sys.argv[1]).read()
target_names = set(re.findall(r"^Package: (.+)$", target_text, re.M))
host_text = open("/var/lib/dpkg/status", errors="replace").read()
kept = []
for stanza in host_text.strip("\n").split("\n\n"):
    if not stanza.strip():
        continue
    match = re.search(r"^Package: (.+)$", stanza, re.M)
    if match and match.group(1).strip() in target_names:
        continue
    kept.append(stanza)
open(sys.argv[2], "w").write("\n\n".join(kept) + "\n\n" + target_text)
PY
echo "temporary_dpkg_admindir_has_host_and_target_packages=yes"
echo

echo "== fresh source extraction =="
dpkg-source --no-check -x "$DSC" "$OUTDIR/src"
echo

echo "== dpkg-checkbuilddeps (full; profiles nocheck,nodoc) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P nocheck,nodoc debian/control )
check_rc=$?
set -e
echo "check_rc=$check_rc"
echo

echo "== dpkg-checkbuilddeps ($BUILD_FLAG; profiles nocheck,nodoc) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P nocheck,nodoc "$BUILD_FLAG" debian/control )
mode_check_rc=$?
set -e
echo "mode_check_rc=$mode_check_rc"
echo

export PATH="$REPO/reports/work/toolchain-cross-bin:$PATH"
export TARGET_SYSROOT
export CC="${CC:-loongarch64-linux-gnu-gcc}"
export CXX="${CXX:-loongarch64-linux-gnu-g++}"
export DEB_BUILD_PROFILES="nocheck nodoc"
export DEB_BUILD_OPTIONS="nocheck nodoc"
export DEB_CPPFLAGS_APPEND="-isystem $TARGET_SYSROOT/usr/include -isystem $TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"
export DEB_LDFLAGS_APPEND="-L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"
export QEMU_LD_PREFIX="${QEMU_LD_PREFIX:-/usr/loongarch64-linux-gnu}"

echo "== dpkg-buildpackage $BUILD_FLAG (no -d) =="
set +e
( cd "$OUTDIR/src" && dpkg-buildpackage --admindir="$ADM" -a loong64 "$BUILD_FLAG" -uc -us -j2 )
build_rc=$?
set -e
echo "build_rc=$build_rc"
echo

echo "== outputs =="
ls -l "$OUTDIR"/*.deb "$OUTDIR"/*.changes "$OUTDIR"/*.buildinfo 2>/dev/null || true
echo
echo "T83_BUILD_DEP source=$SOURCE dsc_version=$(dpkg-parsechangelog --show-field Version -l "$OUTDIR/src/debian/changelog" 2>/dev/null || echo unknown) build_flag=$BUILD_FLAG check_rc=$check_rc mode_check_rc=$mode_check_rc build_rc=$build_rc"
printf 'source=%s build_flag=%s check_rc=%s mode_check_rc=%s build_rc=%s\n' \
  "$SOURCE" "$BUILD_FLAG" "$check_rc" "$mode_check_rc" "$build_rc" \
  > "$OUTDIR/t83-build-status.txt"
exit "$build_rc"
