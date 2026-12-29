#!/usr/bin/env bash
# T89: clean no-'-d' sqlite3 build with isolated Tcl 8.6 staging.
# The staged Tcl path is supplied through MAKEFLAGS confflags; canonical
# target sysroot and host /usr are not modified.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DSC="${1:-$REPO/data/raw/t88-sources/sqlite3/3.45.1-1ubuntu2.12/sqlite3_3.45.1-1ubuntu2.12.dsc}"
OUTROOT="${2:-$REPO/data/processed/m3-t89-clean}"
OUTDIR="$OUTROOT/sqlite3"
STAGE="$REPO/data/processed/m3-t89-sqlite3-staging"
LOG="$REPO/reports/work/t89-clean-sqlite3.log"
TARGET_STATUS="$REPO/reports/work/t69-target-dpkg-status.txt"
T83_MANIFEST="$REPO/reports/work/t83-builddeps-manifest.tsv"
T86_ROOT="$REPO/data/processed/m3-t86-builddeps"
T86_PKGCONF_BIN="$T86_ROOT/host-tools/pkgconf/bin"
T88_ROOT="$REPO/data/processed/m3-t88-builddeps"
HOST_LYNX_BIN="$REPO/data/processed/m3-t89-host-tools/lynx/out/bin"
TARGET_SYSROOT="$REPO/data/processed/w3-build/target-sysroot"

for path in "$DSC" "$T83_MANIFEST" "$TARGET_STATUS"; do
  [ -f "$path" ] || { echo "ERROR: missing input: $path" >&2; exit 1; }
done
[ -d "$T86_ROOT" ] || { echo "ERROR: missing T86 root" >&2; exit 1; }
[ -d "$T88_ROOT" ] || { echo "ERROR: missing T88 root" >&2; exit 1; }
[ -x "$HOST_LYNX_BIN/lynx" ] || { echo "ERROR: missing host-native lynx" >&2; exit 1; }
[ -x "$T86_PKGCONF_BIN/pkgconf" ] || { echo "ERROR: missing T86 pkgconf" >&2; exit 1; }
[ -d "$TARGET_SYSROOT" ] || { echo "ERROR: missing target sysroot" >&2; exit 1; }
[ -e "$OUTDIR" ] && { echo "ERROR: output exists: $OUTDIR" >&2; exit 1; }
[ -e "$LOG" ] && { echo "ERROR: log exists: $LOG" >&2; exit 1; }
[ -e "$STAGE" ] && { echo "ERROR: staging exists: $STAGE" >&2; exit 1; }

mkdir -p "$OUTROOT" "$OUTDIR" "$REPO/reports/work"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1

echo "# T89 sqlite3 clean build (no -d, isolated Tcl staging, T83+T86+T88 deps)"
echo "date: $(date -Is)"
echo "dsc: ${DSC#$REPO/}"
echo "dsc_sha256: $(sha256sum "$DSC" | awk '{print $1}')"
echo "outdir: ${OUTDIR#$REPO/}"
echo "staging: ${STAGE#$REPO/}"
echo "target_sysroot: $TARGET_SYSROOT"
echo "include_style: isystem"
echo "profiles: nocheck nodoc"
echo

ADM="$(mktemp -d "${TMPDIR:-/tmp}/t89-sqlite3-admin.XXXXXX")"
trap 'rm -rf "$ADM"' EXIT
python3 - "$TARGET_STATUS" "$T83_MANIFEST" "$T86_ROOT" "$ADM/status" "$REPO" "$T88_ROOT" <<'PY'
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
for root in (sys.argv[3], sys.argv[6]):
    for path in sorted(glob.glob(os.path.join(root, "*", "*.deb"))):
        control = subprocess.run(
            ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
        ).stdout.strip()
        parts.append("Status: install ok installed\n" + control)
open(sys.argv[4], "w").write("\n\n".join(parts) + "\n")
PY
echo "temporary_dpkg_admindir_has_host_target_T83_T86_T88deps=yes"
echo

echo "== fresh source extraction =="
dpkg-source --no-check -x "$DSC" "$OUTDIR/src"
echo

echo "== isolated Tcl 8.6 staging =="
mkdir -p "$STAGE"
for pkg in tcl8.6-dev libtcl8.6; do
  deb="$(find "$T88_ROOT/tcl8.6" -maxdepth 1 -name "${pkg}_*.deb" | head -n 1)"
  [ -n "$deb" ] || { echo "ERROR: missing T88 $pkg deb" >&2; exit 1; }
  echo "stage_package=$deb"
  dpkg-deb -x "$deb" "$STAGE"
done
TCL_CONFIG_DIR="$STAGE/usr/lib/loongarch64-linux-gnu/tcl8.6"
TCL_CONFIG_SH="$TCL_CONFIG_DIR/tclConfig.sh"
export TCL_CONFIG_SH
[ -f "$TCL_CONFIG_SH" ] || { echo "ERROR: staged tclConfig.sh missing" >&2; exit 1; }
[ -e "$STAGE/usr/lib/loongarch64-linux-gnu/libtcl8.6.so" ] || {
  echo "ERROR: staged libtcl8.6.so missing" >&2; exit 1;
}
echo "tcl_config_dir=$TCL_CONFIG_DIR"
echo "tcl_config_sh=$TCL_CONFIG_SH"
echo

echo "== dpkg-checkbuilddeps (full; temp T83+T86+T88 admin; profiles nocheck,nodoc) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P nocheck,nodoc debian/control )
check_rc=$?
set -e
echo "check_rc=$check_rc"
echo
echo "== dpkg-checkbuilddeps (arch-only -B; profiles nocheck,nodoc) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P nocheck,nodoc -B debian/control )
mode_check_rc=$?
set -e
echo "mode_check_rc=$mode_check_rc"
echo

export PATH="$HOST_LYNX_BIN:$T86_PKGCONF_BIN:$REPO/reports/work/toolchain-cross-bin:$PATH"
export LYNX_CFG=/dev/null
export TARGET_SYSROOT
export CC="${CC:-loongarch64-linux-gnu-gcc}"
export CXX="${CXX:-loongarch64-linux-gnu-g++}"
export DEB_BUILD_PROFILES="nocheck nodoc"
export DEB_BUILD_OPTIONS="nocheck nodoc"
export DEB_CPPFLAGS_APPEND="-isystem $STAGE/usr/include/tcl8.6 -isystem $STAGE/usr/include -isystem $TARGET_SYSROOT/usr/include -isystem $TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"
export DEB_LDFLAGS_APPEND="-L$STAGE/usr/lib/loongarch64-linux-gnu -L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$STAGE/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"
export QEMU_LD_PREFIX="${QEMU_LD_PREFIX:-/usr/loongarch64-linux-gnu}"
BUILD_GNU="$(dpkg-architecture -qDEB_BUILD_GNU_TYPE)"
HOST_GNU="$(dpkg-architecture -qDEB_HOST_GNU_TYPE)"
CONFFLAGS="--build\\ $BUILD_GNU\\ --host\\ $HOST_GNU\\ --with-tcl=$TCL_CONFIG_DIR"
export MAKEFLAGS="confflags=$CONFFLAGS"
echo "CC=$CC CXX=$CXX"
echo "host_lynx=$HOST_LYNX_BIN/lynx"
echo "host_lynx_sha256=$(sha256sum "$HOST_LYNX_BIN/lynx" | awk '{print $1}')"
echo "LYNX_CFG=$LYNX_CFG"
echo "MAKEFLAGS=$MAKEFLAGS"
echo

echo "== dpkg-buildpackage (no -d, no -nc; clean arch-only binary -B) =="
set +e
( cd "$OUTDIR/src" && dpkg-buildpackage --admindir="$ADM" -a loong64 -B -uc -us -j2 )
build_rc=$?
set -e
echo "build_rc=$build_rc"
echo
echo "== outputs =="
ls -l "$OUTDIR"/*.deb "$OUTDIR"/*.changes "$OUTDIR"/*.buildinfo 2>/dev/null || true
echo
echo "T89_SQLITE3_BUILD check_rc=$check_rc mode_check_rc=$mode_check_rc build_rc=$build_rc tcl_stage=${STAGE#$REPO/}"
printf 'check_rc=%s mode_check_rc=%s build_rc=%s tcl_stage=%s include_style=isystem profiles=nocheck,nodoc\n' \
  "$check_rc" "$mode_check_rc" "$build_rc" "${STAGE#$REPO/}" \
  > "$OUTDIR/t89-sqlite3-build-status.txt"
exit "$build_rc"
