#!/usr/bin/env bash
# T73: fresh dsc + ordered local patch series + isolated no-'-d' build check.
# Writes only T73 outputs/logs; T69 target status is read-only.
#
# Usage: m3-clean-build-series.sh <source> <series-file> [outroot]
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SOURCE="${1:-}"
SERIES_IN="${2:-}"
OUTROOT="${3:-$REPO/data/processed/m3-t73-clean}"
[ -n "$SOURCE" ] && [ -n "$SERIES_IN" ] || {
  echo "usage: m3-clean-build-series.sh <source> <series-file> [outroot]" >&2
  exit 2
}
case "$SERIES_IN" in
  /*) SERIES_ABS="$SERIES_IN" ;;
  *) SERIES_ABS="$REPO/$SERIES_IN" ;;
esac

TARGET_STATUS="$REPO/reports/work/t69-target-dpkg-status.txt"
RESOLUTION="$REPO/reports/work/m3-sources-resolution.tsv"
TARGET_SYSROOT="$REPO/data/processed/w3-build/target-sysroot"
OUTDIR="$OUTROOT/$SOURCE"
LOG="$REPO/reports/work/t73-clean-${SOURCE}.log"

[ -f "$TARGET_STATUS" ] || { echo "ERROR: missing T69 target status: $TARGET_STATUS" >&2; exit 1; }
[ -f "$RESOLUTION" ] || { echo "ERROR: missing resolution manifest" >&2; exit 1; }
[ -f "$SERIES_ABS" ] || { echo "ERROR: missing series file: $SERIES_ABS" >&2; exit 1; }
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

echo "# T73 series clean build (no -d)"
echo "date: $(date -Is)"
echo "source: $SOURCE"
echo "source_version: $SRC_VERSION"
echo "dsc: $DSC"
echo "dsc_sha256: $(sha256sum "$REPO/$DSC" | awk '{print $1}')"
echo "series: ${SERIES_ABS#"$REPO"/}"
echo "series_sha256: $(sha256sum "$SERIES_ABS" | awk '{print $1}')"
echo "outdir: $OUTDIR"
echo "target_sysroot: $TARGET_SYSROOT"
echo "target_status: $TARGET_STATUS (T69, read-only)"
echo "command: dpkg-buildpackage --admindir=<temp-host+target-status> -a loong64 -b -uc -us -j2 (no -d)"
echo

ADM="$(mktemp -d "${TMPDIR:-/tmp}/t73-clean-admin.XXXXXX")"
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

echo "== apply ordered local patch series =="
SERIES_DIR="$(cd "$(dirname "$SERIES_ABS")" && pwd)"
patch_count=0
patch_failed=0
: > "$OUTDIR/t73-patches-applied.txt"
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%%#*}"
  while [[ "$line" == [[:space:]]* ]]; do line="${line#?}"; done
  while [[ "$line" == *[[:space:]] ]]; do line="${line%?}"; done
  [ -n "$line" ] || continue
  if [[ "$line" = /* ]]; then
    patch_path="$line"
  elif [ -f "$SERIES_DIR/$line" ]; then
    patch_path="$SERIES_DIR/$line"
  elif [ -f "$REPO/$line" ]; then
    patch_path="$REPO/$line"
  else
    echo "ERROR: series entry not found: $line" >&2
    exit 1
  fi
  patch_count=$((patch_count + 1))
  patch_sha="$(sha256sum "$patch_path" | awk '{print $1}')"
  echo "patch[$patch_count]: ${patch_path#"$REPO"/} sha256=$patch_sha"
  set +e
  ( cd "$OUTDIR/src" && patch -p1 --batch --forward < "$patch_path" )
  patch_rc=$?
  set -e
  echo "patch_rc[$patch_count]=$patch_rc"
  printf '%s\t%s\t%s\n' "$patch_count" "${patch_path#"$REPO"/}" "$patch_sha" >> "$OUTDIR/t73-patches-applied.txt"
  if [ "$patch_rc" -ne 0 ]; then
    echo "PATCH_FAILED entry=$patch_count path=${patch_path#"$REPO"/}"
    patch_failed=1
    break
  fi
done < "$SERIES_ABS"
echo "patch_count=$patch_count patch_failed=$patch_failed"
echo
if [ "$patch_failed" -ne 0 ]; then
  echo "T73_PATCH_FAILED source=$SOURCE series=${SERIES_ABS#"$REPO"/} patch_failed=1"
  printf 'source=%s dsc_version=%s series=%s patch_count=%s patch_failed=1\n' \
    "$SOURCE" "$SRC_VERSION" "${SERIES_ABS#"$REPO"/}" "$patch_count" \
    > "$OUTDIR/t73-build-status.txt"
  exit 1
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
export DEB_CPPFLAGS_APPEND="-I$TARGET_SYSROOT/usr/include -I$TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"
export DEB_LDFLAGS_APPEND="-L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"
export QEMU_LD_PREFIX="${QEMU_LD_PREFIX:-/usr/loongarch64-linux-gnu}"

echo "== dpkg-buildpackage (no -d, clean, full binary -b) =="
set +e
( cd "$OUTDIR/src" && dpkg-buildpackage --admindir="$ADM" -a loong64 -b -uc -us -j2 )
build_rc=$?
set -e
echo "build_rc=$build_rc"
echo

echo "== outputs =="
ls -l "$OUTDIR"/*.deb "$OUTDIR"/*.changes "$OUTDIR"/*.buildinfo 2>/dev/null || true
echo
echo "T73_CLEAN_BUILD source=$SOURCE dsc_version=$SRC_VERSION series=${SERIES_ABS#"$REPO"/} patch_count=$patch_count check_rc=$check_rc check_arch_only_rc=$check_arch_only_rc build_rc=$build_rc"
printf 'source=%s dsc_version=%s series=%s patch_count=%s check_rc=%s check_arch_only_rc=%s build_rc=%s\n' \
  "$SOURCE" "$SRC_VERSION" "${SERIES_ABS#"$REPO"/}" "$patch_count" "$check_rc" "$check_arch_only_rc" "$build_rc" \
  > "$OUTDIR/t73-build-status.txt"
if [ "$build_rc" -ne 0 ]; then
  exit "$build_rc"
fi
