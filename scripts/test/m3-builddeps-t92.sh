#!/usr/bin/env bash
# T92: fresh dependency dsc + T83/T86/T88/T91 admin + prior T92 debs, no-'-d' build.
# Usage: m3-builddeps-t92.sh <source> <dsc-path> [outroot] [build-flag] [extra-profiles]
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SOURCE="${1:-}"
DSC_ARG="${2:-}"
OUTROOT="${3:-$REPO/data/processed/m3-t92-builddeps}"
BUILD_FLAG="${4:--B}"
EXTRA_PROFILES="${5:-}"
PROFILE_CSV="nocheck,nodoc"
if [ -n "$EXTRA_PROFILES" ]; then PROFILE_CSV="$PROFILE_CSV,$EXTRA_PROFILES"; fi
[ -n "$SOURCE" ] && [ -n "$DSC_ARG" ] || {
  echo "usage: m3-builddeps-t92.sh <source> <dsc-path> [outroot] [build-flag] [extra-profiles]" >&2
  exit 2
}

TARGET_STATUS="$REPO/reports/work/t69-target-dpkg-status.txt"
T83_MANIFEST="$REPO/reports/work/t83-builddeps-manifest.tsv"
T86_ROOT="$REPO/data/processed/m3-t86-builddeps"
T88_ROOT="$REPO/data/processed/m3-t88-builddeps"
T91_ROOT="$REPO/data/processed/m3-t91-builddeps"
T86_PKGCONF_BIN="$T86_ROOT/host-tools/pkgconf/bin"
TARGET_SYSROOT="$REPO/data/processed/w3-build/target-sysroot"
T92_STAGE="$REPO/data/processed/m3-t92-staging"
T92_HOST_TOOLS_BIN="$REPO/data/processed/m3-t92-host-tools/bin"
case "$DSC_ARG" in /*) DSC="$DSC_ARG" ;; *) DSC="$REPO/$DSC_ARG" ;; esac
OUTDIR="$OUTROOT/$SOURCE"
LOG="$REPO/reports/work/t92-builddeps-${SOURCE}.log"

[ -f "$TARGET_STATUS" ] && [ -f "$T83_MANIFEST" ] || { echo "ERROR: missing T69/T83 inputs" >&2; exit 1; }
[ -d "$T86_ROOT" ] || { echo "ERROR: missing T86 build root" >&2; exit 1; }
[ -d "$T88_ROOT" ] || { echo "ERROR: missing T88 build root" >&2; exit 1; }
[ -d "$T91_ROOT" ] || { echo "ERROR: missing T91 build root" >&2; exit 1; }
[ -x "$T86_PKGCONF_BIN/pkgconf" ] || { echo "ERROR: missing T86 workspace pkgconf" >&2; exit 1; }
[ -f "$DSC" ] || { echo "ERROR: missing dsc: $DSC" >&2; exit 1; }
[ -d "$TARGET_SYSROOT" ] || { echo "ERROR: missing target sysroot" >&2; exit 1; }
[ -d "$T92_STAGE" ] || { echo "ERROR: missing T92 staging root" >&2; exit 1; }
[ -d "$T92_HOST_TOOLS_BIN" ] || { echo "ERROR: missing T92 host tools bin" >&2; exit 1; }
[ -e "$OUTDIR" ] && { echo "ERROR: output exists: $OUTDIR" >&2; exit 1; }
[ -e "$LOG" ] && { echo "ERROR: log exists: $LOG" >&2; exit 1; }

mkdir -p "$OUTROOT" "$OUTDIR" "$REPO/reports/work"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1

echo "# T92 dependency clean build"
echo "date: $(date -Is)"
echo "source: $SOURCE"
echo "dsc: $DSC"
echo "dsc_sha256: $(sha256sum "$DSC" | awk '{print $1}')"
echo "outdir: $OUTDIR"
echo "build_flag: $BUILD_FLAG"
echo "profiles: $PROFILE_CSV"
echo "target_sysroot: $TARGET_SYSROOT"
echo "target_status: $TARGET_STATUS (T69, read-only)"
echo "T83_manifest: ${T83_MANIFEST#$REPO/}"
echo "T86_root: ${T86_ROOT#$REPO/}"
echo "include_style: isystem"
echo "command: dpkg-buildpackage --admindir=<temp host+target+T83+T86+T88+T91+prior-T92-debs> -a loong64 $BUILD_FLAG -uc -us -j2 (no -d, no -nc)"
echo

ADM="$(mktemp -d "${TMPDIR:-/tmp}/t86-builddeps-admin.XXXXXX")"
trap 'rm -rf "$ADM"' EXIT
python3 - "$TARGET_STATUS" "$T83_MANIFEST" "$OUTROOT" "$ADM/status" "$REPO" "$T86_ROOT" "$T88_ROOT" "$T91_ROOT" <<'PY'
import csv, glob, os, re, subprocess, sys
repo = sys.argv[5]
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
parts = ["\n\n".join(kept), target_text]
for row in csv.DictReader(open(sys.argv[2]), delimiter="\t"):
    artifact = row.get("artifact", "").strip()
    if not artifact:
        continue
    path = artifact if artifact.startswith("/") else os.path.join(repo, artifact)
    control = subprocess.run(
        ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
    ).stdout.strip()
    parts.append("Status: install ok installed\n" + control)
for root in (sys.argv[6], sys.argv[7], sys.argv[8], sys.argv[3]):
    for path in sorted(glob.glob(os.path.join(root, "*", "*.deb"))):
        control = subprocess.run(
            ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
        ).stdout.strip()
        parts.append("Status: install ok installed\n" + control)
open(sys.argv[4], "w").write("\n\n".join(parts) + "\n")
PY
echo "temporary_dpkg_admindir_has_host_target_T83_T86_T88_T91_T92deps=yes"
echo

echo "== fresh source extraction =="
dpkg-source --no-check -x "$DSC" "$OUTDIR/src"
echo
echo "== dpkg-checkbuilddeps (full; profiles $PROFILE_CSV) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P "$PROFILE_CSV" debian/control )
check_rc=$?
set -e
echo "check_rc=$check_rc"
echo
echo "== dpkg-checkbuilddeps ($BUILD_FLAG; profiles $PROFILE_CSV) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P "$PROFILE_CSV" "$BUILD_FLAG" debian/control )
mode_check_rc=$?
set -e
echo "mode_check_rc=$mode_check_rc"
echo

export PATH="$T92_HOST_TOOLS_BIN:$T86_PKGCONF_BIN:$REPO/reports/work/toolchain-cross-bin:$PATH"
export TARGET_SYSROOT
export PKG_CONFIG="$T92_HOST_TOOLS_BIN/t92-pkg-config"
export PYTHONPATH="$T92_STAGE/usr/lib/python3/dist-packages${PYTHONPATH:+:$PYTHONPATH}"
export CC="${CC:-loongarch64-linux-gnu-gcc}"
export CXX="${CXX:-loongarch64-linux-gnu-g++}"
export DEB_BUILD_PROFILES="nocheck nodoc${EXTRA_PROFILES:+ $EXTRA_PROFILES}"
export DEB_BUILD_OPTIONS="nocheck nodoc"
export DEB_CPPFLAGS_APPEND="-isystem $T92_STAGE/usr/include -isystem $T92_STAGE/usr/include/et -isystem $T92_STAGE/usr/include/tirpc -isystem $T92_STAGE/usr/include/loongarch64-linux-gnu -isystem $TARGET_SYSROOT/usr/include -isystem $TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"
export DEB_LDFLAGS_APPEND="-L$T92_STAGE/usr/lib/loongarch64-linux-gnu -L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$T92_STAGE/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"
export QEMU_LD_PREFIX="${QEMU_LD_PREFIX:-/usr/loongarch64-linux-gnu}"
echo "CC=$CC CXX=$CXX"
echo

echo "== dpkg-buildpackage -B/-A (no -d, no -nc) =="
set +e
( cd "$OUTDIR/src" && dpkg-buildpackage --admindir="$ADM" -a loong64 "$BUILD_FLAG" -uc -us -j2 )
build_rc=$?
set -e
echo "build_rc=$build_rc"
echo
echo "== outputs =="
ls -l "$OUTDIR"/*.deb "$OUTDIR"/*.changes "$OUTDIR"/*.buildinfo 2>/dev/null || true
echo
echo "T92_BUILD_DEP source=$SOURCE build_flag=$BUILD_FLAG check_rc=$check_rc mode_check_rc=$mode_check_rc build_rc=$build_rc include_style=isystem"
printf 'source=%s build_flag=%s check_rc=%s mode_check_rc=%s build_rc=%s include_style=isystem\n' \
  "$SOURCE" "$BUILD_FLAG" "$check_rc" "$mode_check_rc" "$build_rc" \
  > "$OUTDIR/t92-build-status.txt"
exit "$build_rc"
