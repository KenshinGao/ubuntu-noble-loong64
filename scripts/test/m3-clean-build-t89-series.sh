#!/usr/bin/env bash
# T89: fresh source dsc + governed local series + T83/T86/T88 build-dep admin,
# no-'-d' arch-only (-B) clean build with target headers and explicit CC/CXX.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SOURCE="${1:-}"
OUTROOT="${2:-$REPO/data/processed/m3-t89-clean}"
SERIES="${3:-patches/$SOURCE/series}"
[ -n "$SOURCE" ] || { echo "usage: m3-clean-build-t89-series.sh <source> [outroot] [series|none]" >&2; exit 2; }

TARGET_STATUS="$REPO/reports/work/t69-target-dpkg-status.txt"
RESOLUTION="$REPO/reports/work/m3-sources-resolution.tsv"
T83_MANIFEST="$REPO/reports/work/t83-builddeps-manifest.tsv"
T86_BUILDROOT="$REPO/data/processed/m3-t86-builddeps"
T86_PKGCONF_BIN="$T86_BUILDROOT/host-tools/pkgconf/bin"
T88_BUILDROOT="$REPO/data/processed/m3-t88-builddeps"
TARGET_SYSROOT="$REPO/data/processed/w3-build/target-sysroot"
OUTDIR="$OUTROOT/$SOURCE"
LOG="$REPO/reports/work/t89-clean-${SOURCE}.log"

[ -f "$TARGET_STATUS" ] || { echo "ERROR: missing T69 target status" >&2; exit 1; }
[ -f "$RESOLUTION" ] || { echo "ERROR: missing resolution manifest" >&2; exit 1; }
[ -f "$T83_MANIFEST" ] || { echo "ERROR: missing T83 manifest" >&2; exit 1; }
[ -d "$T86_BUILDROOT" ] || { echo "ERROR: missing T86 build root" >&2; exit 1; }
[ -d "$T88_BUILDROOT" ] || { echo "ERROR: missing T88 build root" >&2; exit 1; }
[ -x "$T86_PKGCONF_BIN/pkgconf" ] || { echo "ERROR: missing T86 workspace pkgconf" >&2; exit 1; }
[ -d "$TARGET_SYSROOT" ] || { echo "ERROR: missing target sysroot" >&2; exit 1; }
if [ "$SERIES" != "none" ]; then
  case "$SERIES" in /*) ;; *) SERIES="$REPO/$SERIES" ;; esac
  [ -f "$SERIES" ] || { echo "ERROR: missing series: $SERIES" >&2; exit 1; }
fi
[ -x "$REPO/data/processed/m2-tools/triehash/usr/bin/triehash" ] || {
  echo "ERROR: missing triehash workspace tool" >&2; exit 1;
}
[ -e "$OUTDIR" ] && { echo "ERROR: output exists: $OUTDIR" >&2; exit 1; }
[ -e "$LOG" ] && { echo "ERROR: log exists: $LOG" >&2; exit 1; }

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

echo "# T89 clean build (no -d, governed series, T83+T86+T88 deps)"
echo "date: $(date -Is)"
echo "source: $SOURCE"
echo "source_version: $SRC_VERSION"
echo "dsc: $DSC"
echo "dsc_sha256: $(sha256sum "$REPO/$DSC" | awk '{print $1}')"
echo "outdir: $OUTDIR"
if [ "$SERIES" = "none" ]; then
  echo "series: none"
  echo "series_sha256: n/a"
else
  echo "series: ${SERIES#$REPO/}"
  echo "series_sha256: $(sha256sum "$SERIES" | awk '{print $1}')"
fi
echo "T83_manifest: ${T83_MANIFEST#$REPO/}"
echo "T83_manifest_sha256: $(sha256sum "$T83_MANIFEST" | awk '{print $1}')"
echo "T88_buildroot: ${T88_BUILDROOT#$REPO/}"
echo "target_sysroot: $TARGET_SYSROOT"
echo "target_status: $TARGET_STATUS (T69, read-only)"
echo "include_style: isystem"
echo "command: dpkg-buildpackage --admindir=<temp-host+target+T83+T86+T88-deps> -a loong64 -B -uc -us -j2 (no -d, no -nc)"
echo

ADM="$(mktemp -d "${TMPDIR:-/tmp}/t89-series-admin.XXXXXX")"
trap 'rm -rf "$ADM"' EXIT
python3 - "$TARGET_STATUS" "$T83_MANIFEST" "$T86_BUILDROOT" "$ADM/status" "$REPO" "$T88_BUILDROOT" <<'PY'
import csv, os, re, subprocess, sys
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
    path = artifact if artifact.startswith("/") else os.path.join(sys.argv[5], artifact)
    control = subprocess.run(
        ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
    ).stdout.strip()
    parts.append("Status: install ok installed\n" + control)
for path in sorted(__import__("glob").glob(os.path.join(sys.argv[3], "*", "*.deb"))):
    control = subprocess.run(
        ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
    ).stdout.strip()
    parts.append("Status: install ok installed\n" + control)
for path in sorted(__import__("glob").glob(os.path.join(sys.argv[6], "*", "*.deb"))):
    control = subprocess.run(
        ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
    ).stdout.strip()
    parts.append("Status: install ok installed\n" + control)
open(sys.argv[4], "w").write("\n\n".join(parts) + "\n")
PY
echo "temporary_dpkg_admindir_has_host_target_T83_T86_T88deps=yes"
echo "t83_available_debs=$(tail -n +2 "$T83_MANIFEST" | cut -f5 | paste -sd, -)"
echo "t86_available_debs=$(find "$T86_BUILDROOT" -mindepth 2 -maxdepth 2 -name '*.deb' -printf '%p,' | sed 's/,$//')"
echo "t88_available_debs=$(find "$T88_BUILDROOT" -mindepth 2 -maxdepth 2 -name '*.deb' -printf '%p,' | sed 's/,$//')"
echo

echo "== fresh source extraction =="
dpkg-source --no-check -x "$REPO/$DSC" "$OUTDIR/src"
echo

if [ "$SERIES" = "none" ]; then
  echo "== no local series (fresh dsc unchanged) =="
else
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
  echo "patched_debian_rules_sha256=$(sha256sum "$OUTDIR/src/debian/rules" | awk '{print $1}')"
fi
echo

echo "== dpkg-checkbuilddeps (full; temp host+target+T83+T86+T88 deps; profiles nocheck,nodoc) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P nocheck,nodoc debian/control )
check_rc=$?
set -e
echo "check_rc=$check_rc"
echo

echo "== dpkg-checkbuilddeps (arch-only -B; temp host+target+T83+T86+T88 deps; profiles nocheck,nodoc) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P nocheck,nodoc -B debian/control )
check_arch_only_rc=$?
set -e
echo "check_arch_only_rc=$check_arch_only_rc"
echo

export PATH="$T86_PKGCONF_BIN:$REPO/reports/work/toolchain-cross-bin:$REPO/data/processed/m2-tools/triehash/usr/bin:$PATH"
export TARGET_SYSROOT
export CC="${CC:-loongarch64-linux-gnu-gcc}"
export CXX="${CXX:-loongarch64-linux-gnu-g++}"
export DEB_BUILD_PROFILES="nocheck nodoc"
export DEB_BUILD_OPTIONS="nocheck nodoc"
export DEB_CPPFLAGS_APPEND="-isystem $TARGET_SYSROOT/usr/include -isystem $TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"
export DEB_LDFLAGS_APPEND="-L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"
export QEMU_LD_PREFIX="${QEMU_LD_PREFIX:-/usr/loongarch64-linux-gnu}"
echo "PATH_triehash=$(command -v triehash)"
echo "PATH_cross_pkg_config=$(command -v loongarch64-linux-gnu-pkg-config)"
echo "CC=$CC CXX=$CXX"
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
if [ "$SERIES" = "none" ]; then SERIES_LABEL=none; else SERIES_LABEL="${SERIES#$REPO/}"; fi
echo "T89_CLEAN_BUILD source=$SOURCE dsc_version=$SRC_VERSION series=$SERIES_LABEL patch_apply_rc=0 check_rc=$check_rc check_arch_only_rc=$check_arch_only_rc build_rc=$build_rc include_style=isystem"
printf 'source=%s dsc_version=%s series=%s patch_apply_rc=0 check_rc=%s check_arch_only_rc=%s build_rc=%s include_style=isystem\n' \
  "$SOURCE" "$SRC_VERSION" "$SERIES_LABEL" "$check_rc" "$check_arch_only_rc" "$build_rc" \
  > "$OUTDIR/t89-build-status.txt"
if [ "$build_rc" -ne 0 ]; then
  exit "$build_rc"
fi
