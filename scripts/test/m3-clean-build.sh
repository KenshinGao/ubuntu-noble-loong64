#!/usr/bin/env bash
# T69: clean (no -d) isolated rebuild of one T62 closure source package.
#
# Usage: m3-clean-build.sh <canonical-source> [outroot]
#
# Build environment:
#   - fresh dpkg-source -x from data/raw/w3 or data/raw/w2 (see resolution TSV)
#   - host dpkg status plus reconstructed target-sysroot package status, with
#     target package names shadowing host names (DPKG status is temporary)
#   - host dpkg-checkbuilddeps and dpkg-buildpackage are run with --admindir
#   - no host package installs; no -d; no accepted artifact is modified
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SOURCE="${1:-}"
OUTROOT="${2:-$REPO/data/processed/m3-t69-clean}"
[ -n "$SOURCE" ] || { echo "usage: m3-clean-build.sh <source> [outroot]" >&2; exit 2; }

TARGET_STATUS="$REPO/reports/work/t69-target-dpkg-status.txt"
RESOLUTION="$REPO/reports/work/m3-sources-resolution.tsv"
TARGET_SYSROOT="$REPO/data/processed/w3-build/target-sysroot"
OUTDIR="$OUTROOT/$SOURCE"
LOG="$REPO/reports/work/t69-clean-${SOURCE}.log"
[ -f "$TARGET_STATUS" ] || { echo "ERROR: run scripts/test/m3-clean-build-audit.py first: $TARGET_STATUS missing" >&2; exit 1; }
[ -f "$RESOLUTION" ] || { echo "ERROR: missing resolution manifest" >&2; exit 1; }
[ -d "$TARGET_SYSROOT" ] || { echo "ERROR: missing target sysroot" >&2; exit 1; }
if [ -e "$OUTDIR" ]; then
  echo "ERROR: output already exists (preserve attempt; choose a fresh outroot): $OUTDIR" >&2
  exit 1
fi
if [ -e "$LOG" ]; then
  echo "ERROR: log already exists; refusing to overwrite: $LOG" >&2
  exit 1
fi

read -r DSC SRC_VERSION < <(
  python3 - "$RESOLUTION" "$SOURCE" <<'PY'
import csv
import sys
resolution, source = sys.argv[1], sys.argv[2]
matches = [
    row for row in csv.DictReader(open(resolution), delimiter="\t")
    if row["canonical_source"] == source
]
if len(matches) != 1:
    raise SystemExit("expected exactly one resolution row for {}; got {}".format(
        source, len(matches)))
print(matches[0]["dsc_path"], matches[0]["canonical_version"])
PY
)
[ -f "$REPO/$DSC" ] || { echo "ERROR: dsc missing: $REPO/$DSC" >&2; exit 1; }

mkdir -p "$OUTROOT" "$OUTDIR" "$REPO/reports/work"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1

echo "# T69 clean build (no -d)"
echo "date: $(date -Is)"
echo "source: $SOURCE"
echo "source_version: $SRC_VERSION"
echo "dsc: $DSC"
echo "outdir: $OUTDIR"
echo "target_sysroot: $TARGET_SYSROOT"
echo "command: dpkg-buildpackage --admindir=<temp-host+target-status> -a loong64 -b -uc -us -j2"
echo

ADM="$(mktemp -d "${TMPDIR:-/tmp}/t69-clean-admin.XXXXXX")"
cleanup() { rm -rf "$ADM"; }
trap cleanup EXIT
python3 - "$TARGET_STATUS" "$ADM/status" <<'PY'
import re
import sys

target_text = open(sys.argv[1]).read()
target_names = set(re.findall(r"^Package: (.+)$", target_text, re.M))
host_text = open("/var/lib/dpkg/status", errors="replace").read()
host_stanzas = [s for s in host_text.strip("\n").split("\n\n") if s.strip()]
kept = []
for stanza in host_stanzas:
    match = re.search(r"^Package: (.+)$", stanza, re.M)
    if match and match.group(1).strip() in target_names:
        continue
    kept.append(stanza)
open(sys.argv[2], "w").write(
    "\n\n".join(kept) + "\n\n" + target_text
)
PY
echo "temporary_dpkg_admindir_has_host_and_target_packages=yes"
echo

echo "== fresh source extraction =="
dpkg-source -x "$REPO/$DSC" "$OUTDIR/src"
echo

echo "== dpkg-checkbuilddeps (no -d; host+target status; profiles nocheck,nodoc) =="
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
export QEMU_LD_PREFIX="${QEMU_LD_PREFIX:-/usr/loongarch64-linux-gnu}"
if [ "$SOURCE" = "dash" ]; then
  # Match T57: PIE works around dpkg-buildflags treating loong64 PIE as builtin.
  export DEB_CFLAGS_APPEND="-fPIE"
  export DEB_LDFLAGS_APPEND="-L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -pie"
else
  export DEB_LDFLAGS_APPEND="-L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"
fi

echo "== dpkg-buildpackage (no -d, clean) =="
set +e
( cd "$OUTDIR/src" && dpkg-buildpackage --admindir="$ADM" -a loong64 -b -uc -us -j2 )
build_rc=$?
set -e
echo "build_rc=$build_rc"
echo

echo "== outputs =="
ls -l "$OUTDIR"/*.deb "$OUTDIR"/*.changes "$OUTDIR"/*.buildinfo 2>/dev/null || true
echo
echo "T69_CLEAN_BUILD source=$SOURCE dsc_version=$SRC_VERSION check_rc=$check_rc build_rc=$build_rc"
printf '%s\t%s\t%s\t%s\t%s\n' "$SOURCE" "$SRC_VERSION" "$check_rc" "$build_rc" "$OUTDIR" \
  >> "$REPO/reports/work/t69-clean-build-results.tsv"
if [ "$build_rc" -ne 0 ]; then
  exit "$build_rc"
fi
