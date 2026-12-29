#!/usr/bin/env bash
# T72: isolated fresh-dsc no-'-d' clean build with one explicit workspace patch.
# Writes only T72 outputs/logs; reads T69 target status read-only.
#
# Usage: m3-clean-build-patched.sh <source> <patch-file> [outroot]
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SOURCE="${1:-}"
PATCH_IN="${2:-}"
OUTROOT="${3:-$REPO/data/processed/m3-t72-clean}"
[ -n "$SOURCE" ] && [ -n "$PATCH_IN" ] || {
  echo "usage: m3-clean-build-patched.sh <source> <patch-file> [outroot]" >&2
  exit 2
}
case "$PATCH_IN" in
  /*) PATCH="$PATCH_IN" ;;
  *) PATCH="$REPO/$PATCH_IN" ;;
esac

TARGET_STATUS="$REPO/reports/work/t69-target-dpkg-status.txt"
RESOLUTION="$REPO/reports/work/m3-sources-resolution.tsv"
TARGET_SYSROOT="$REPO/data/processed/w3-build/target-sysroot"
OUTDIR="$OUTROOT/$SOURCE"
LOG="$REPO/reports/work/t72-clean-${SOURCE}.log"

[ -f "$TARGET_STATUS" ] || { echo "ERROR: missing T69 target status: $TARGET_STATUS" >&2; exit 1; }
[ -f "$RESOLUTION" ] || { echo "ERROR: missing resolution manifest" >&2; exit 1; }
[ -f "$PATCH" ] || { echo "ERROR: missing patch: $PATCH" >&2; exit 1; }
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

echo "# T72 patched clean build (no -d)"
echo "date: $(date -Is)"
echo "source: $SOURCE"
echo "source_version: $SRC_VERSION"
echo "dsc: $DSC"
echo "dsc_sha256: $(sha256sum "$REPO/$DSC" | awk '{print $1}')"
echo "patch: ${PATCH#"$REPO"/}"
echo "patch_sha256: $(sha256sum "$PATCH" | awk '{print $1}')"
echo "outdir: $OUTDIR"
echo "target_sysroot: $TARGET_SYSROOT"
echo "target_status: $TARGET_STATUS (T69, read-only)"
echo "command: dpkg-buildpackage --admindir=<temp-host+target-status> -a loong64 -b -uc -us -j2 (no -d)"
echo

ADM="$(mktemp -d "${TMPDIR:-/tmp}/t72-clean-admin.XXXXXX")"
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

echo "== apply explicit local patch (only in isolated source tree) =="
set +e
( cd "$OUTDIR/src" && patch -p1 --batch --forward < "$PATCH" )
patch_rc=$?
set -e
echo "patch_rc=$patch_rc"
[ "$patch_rc" -eq 0 ] || exit "$patch_rc"
echo

echo "== dpkg-checkbuilddeps (no -d; target+host status; profiles nocheck,nodoc) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P nocheck,nodoc debian/control )
check_rc=$?
set -e
echo "check_rc=$check_rc"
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
echo "T72_CLEAN_BUILD source=$SOURCE dsc_version=$SRC_VERSION patch=${PATCH#"$REPO"/} patch_rc=$patch_rc check_rc=$check_rc build_rc=$build_rc"
printf 'source=%s dsc_version=%s patch=%s patch_rc=%s check_rc=%s build_rc=%s\n' \
  "$SOURCE" "$SRC_VERSION" "${PATCH#"$REPO"/}" "$patch_rc" "$check_rc" "$build_rc" \
  > "$OUTDIR/t72-build-status.txt"
if [ "$build_rc" -ne 0 ]; then
  exit "$build_rc"
fi
