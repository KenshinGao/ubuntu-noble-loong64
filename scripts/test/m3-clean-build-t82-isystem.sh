#!/usr/bin/env bash
# T82: fresh dsc, isolated no-'-d' arch-only (-B) clean build with -isystem
# target headers and T69's reconstructed host+target dpkg status.
#
# Usage: m3-clean-build-t82-isystem.sh <canonical-source> [outroot] [series]
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SOURCE="${1:-}"
OUTROOT="${2:-$REPO/data/processed/m3-t82-clean}"
SERIES="${3:-}"
[ -n "$SOURCE" ] || { echo "usage: m3-clean-build-t82-isystem.sh <source> [outroot] [series]" >&2; exit 2; }

TARGET_STATUS="$REPO/reports/work/t69-target-dpkg-status.txt"
RESOLUTION="$REPO/reports/work/m3-sources-resolution.tsv"
TARGET_SYSROOT="$REPO/data/processed/w3-build/target-sysroot"
OUTDIR="$OUTROOT/$SOURCE"
LOG="$REPO/reports/work/t82-clean-${SOURCE}.log"

[ -f "$TARGET_STATUS" ] || { echo "ERROR: missing T69 target status: $TARGET_STATUS" >&2; exit 1; }
[ -f "$RESOLUTION" ] || { echo "ERROR: missing resolution manifest" >&2; exit 1; }
[ -d "$TARGET_SYSROOT" ] || { echo "ERROR: missing target sysroot" >&2; exit 1; }
if [ -e "$OUTDIR" ]; then echo "ERROR: output already exists: $OUTDIR" >&2; exit 1; fi
if [ -e "$LOG" ]; then echo "ERROR: log already exists: $LOG" >&2; exit 1; fi

read -r DSC SRC_VERSION < <(
  python3 - "$RESOLUTION" "$SOURCE" <<'PY'
import csv, sys
resolution, source = sys.argv[1], sys.argv[2]
matches = [row for row in csv.DictReader(open(resolution), delimiter="\t")
           if row["canonical_source"] == source]
if len(matches) != 1:
    raise SystemExit("expected one resolution row for {}; got {}".format(source, len(matches)))
print(matches[0]["dsc_path"], matches[0]["canonical_version"])
PY
)
[ -f "$REPO/$DSC" ] || { echo "ERROR: dsc missing: $REPO/$DSC" >&2; exit 1; }

mkdir -p "$OUTROOT" "$OUTDIR" "$REPO/reports/work"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1

echo "# T82 arch-only clean build (no -d, -isystem target headers)"
echo "date: $(date -Is)"
echo "source: $SOURCE"
echo "source_version: $SRC_VERSION"
echo "dsc: $DSC"
echo "dsc_sha256: $(sha256sum "$REPO/$DSC" | awk '{print $1}')"
echo "outdir: $OUTDIR"
echo "target_sysroot: $TARGET_SYSROOT"
echo "target_status: $TARGET_STATUS (T69, read-only)"
echo "include_style: isystem"
echo "systemduserunitdir_env=${systemduserunitdir:-}"
echo "CROSS_COMPILE_env=${CROSS_COMPILE-<unset>}"
echo "series: ${SERIES:-none}"
echo "command: dpkg-buildpackage --admindir=<temp-host+target-status> -a loong64 -B -uc -us -j2 (no -d; arch-only)"
echo

ADM="$(mktemp -d "${TMPDIR:-/tmp}/t82-clean-admin.XXXXXX")"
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
echo "target_package_stanzas=$(grep -c '^Package:' "$TARGET_STATUS")"
echo

echo "== fresh source extraction =="
dpkg-source --no-check -x "$REPO/$DSC" "$OUTDIR/src"
echo

if [ -n "$SERIES" ]; then
  case "$SERIES" in
    /*) ;;
    *) SERIES="$REPO/$SERIES" ;;
  esac
  [ -f "$SERIES" ] || { echo "ERROR: patch series missing: $SERIES" >&2; exit 1; }
  echo "== apply governed patch series =="
  echo "series_file=$SERIES"
  echo "series_sha256=$(sha256sum "$SERIES" | awk '{print $1}')"
  while IFS= read -r raw_line; do
    line="${raw_line%%#*}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [ -n "$line" ] || continue
    if [[ "$line" = /* ]]; then
      patch_file="$line"
    elif [ -f "$(dirname "$SERIES")/$line" ]; then
      patch_file="$(dirname "$SERIES")/$line"
    else
      patch_file="$REPO/$line"
    fi
    [ -f "$patch_file" ] || { echo "ERROR: patch file missing: $patch_file" >&2; exit 1; }
    echo "applying_patch=$patch_file"
    echo "applying_patch_sha256=$(sha256sum "$patch_file" | awk '{print $1}')"
    ( cd "$OUTDIR/src" && patch -p1 --batch --forward < "$patch_file" )
    echo "patch_rc[$line]=$?"
  done < "$SERIES"
  echo
fi

echo "== dpkg-checkbuilddeps (full target+host status; profiles nocheck,nodoc) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P nocheck,nodoc debian/control )
check_rc=$?
set -e
echo "check_rc=$check_rc"
echo

echo "== dpkg-checkbuilddeps (arch-only -B; target+host status; profiles nocheck,nodoc) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P nocheck,nodoc -B debian/control )
check_arch_only_rc=$?
set -e
echo "check_arch_only_rc=$check_arch_only_rc"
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

echo "== dpkg-buildpackage (no -d, clean, arch-only binary -B) =="
set +e
( cd "$OUTDIR/src" && dpkg-buildpackage --admindir="$ADM" -a loong64 -B -uc -us -j2 )
build_rc=$?
set -e
echo "build_rc=$build_rc"
echo

echo "== outputs =="
ls -l "$OUTDIR"/*.deb "$OUTDIR"/*.changes "$OUTDIR"/*.buildinfo 2>/dev/null || true
echo
echo "T82_CLEAN_BUILD source=$SOURCE dsc_version=$SRC_VERSION check_rc=$check_rc check_arch_only_rc=$check_arch_only_rc build_rc=$build_rc include_style=isystem"
printf 'source=%s dsc_version=%s check_rc=%s check_arch_only_rc=%s build_rc=%s include_style=isystem\n' \
  "$SOURCE" "$SRC_VERSION" "$check_rc" "$check_arch_only_rc" "$build_rc" \
  > "$OUTDIR/t82-build-status.txt"
if [ "$build_rc" -ne 0 ]; then
  exit "$build_rc"
fi
