#!/usr/bin/env bash
# T97: reproduce the T62 no-Python libcap-ng configuration with a clean,
# fresh-dsc, governed no-'-d' arch-only build.
#
# T62 evidence: debian/rules selects PY3VERS=dummy and --without-python3 when
# the source-provided nopython profile is active; T62 build-pydummy/config.log
# reports "checking whether to create python3 bindings... no"; T62 changes and
# T62 closure contain no python3-cap-ng; T62 control marks Python build deps
# and python3-cap-ng with <!nopython>.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SOURCE="libcap-ng"
OUTROOT="${1:-$REPO/data/processed/m3-t97-clean}"
SERIES="$REPO/patches/libcap-ng/series"
OPTIONS="$REPO/patches/libcap-ng-t97/build-options.tsv"
OUTDIR="$OUTROOT/$SOURCE"
LOG="$REPO/reports/work/t97-clean-${SOURCE}.log"
PROFILES="nopython nocheck nodoc"
PROFILE_CSV="nopython,nocheck,nodoc"

TARGET_STATUS="$REPO/reports/work/t69-target-dpkg-status.txt"
RESOLUTION="$REPO/reports/work/m3-sources-resolution.tsv"
T83_MANIFEST="$REPO/reports/work/t83-builddeps-manifest.tsv"
T86_ROOT="$REPO/data/processed/m3-t86-builddeps"
T88_ROOT="$REPO/data/processed/m3-t88-builddeps"
T91_ROOT="$REPO/data/processed/m3-t91-builddeps"
T92_ROOT="$REPO/data/processed/m3-t92-builddeps"
T86_PKGCONF_BIN="$T86_ROOT/host-tools/pkgconf/bin"
TARGET_SYSROOT="$REPO/data/processed/w3-build/target-sysroot"

for p in "$TARGET_STATUS" "$RESOLUTION" "$T83_MANIFEST" "$SERIES" "$OPTIONS" \
         "$REPO/data/processed/m2-tools/triehash/usr/bin/triehash"; do
  [ -f "$p" ] || { echo "ERROR: missing input: $p" >&2; exit 1; }
done
for d in "$T86_ROOT" "$T88_ROOT" "$T91_ROOT" "$T92_ROOT" "$TARGET_SYSROOT"; do
  [ -d "$d" ] || { echo "ERROR: missing input directory: $d" >&2; exit 1; }
done
[ -x "$T86_PKGCONF_BIN/pkgconf" ] || { echo "ERROR: missing workspace pkgconf" >&2; exit 1; }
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

echo "# T97 clean build: T62 no-Python libcap-ng configuration"
echo "date: $(date -Is)"
echo "source: $SOURCE"
echo "source_version: $SRC_VERSION"
echo "dsc: $DSC"
echo "dsc_sha256: $(sha256sum "$REPO/$DSC" | awk '{print $1}')"
echo "outdir: $OUTDIR"
echo "governed_options_manifest: ${OPTIONS#$REPO/}"
echo "governed_options_sha256: $(sha256sum "$OPTIONS" | awk '{print $1}')"
echo "profiles: $PROFILES"
echo "profiles_csv: $PROFILE_CSV"
echo "profile_source: source-provided nopython Build-Profile in debian/control and debian/rules"
echo "series: ${SERIES#$REPO/}"
echo "series_sha256: $(sha256sum "$SERIES" | awk '{print $1}')"
echo "T83_manifest: ${T83_MANIFEST#$REPO/}"
echo "T83_manifest_sha256: $(sha256sum "$T83_MANIFEST" | awk '{print $1}')"
echo "temp_admin_chain: host+t69-target+t83+t86+t88+successful-t91+t92"
echo "target_sysroot: $TARGET_SYSROOT"
echo "include_style: isystem"
echo "command: dpkg-buildpackage --admindir=<temp-host+target+T83+T86+T88+T91+T92-deps> -a loong64 -B -uc -us -j2 (no -d, no -nc)"
echo

ADM="$(mktemp -d "${TMPDIR:-/tmp}/t97-libcap-ng-admin.XXXXXX")"
trap 'rm -rf "$ADM"' EXIT
python3 - "$TARGET_STATUS" "$T83_MANIFEST" "$ADM/status" "$REPO" "$T86_ROOT" "$T88_ROOT" "$T91_ROOT" "$T92_ROOT" <<'PY'
import csv, glob, os, re, subprocess, sys
target_path, t83_path, out_status, repo, t86, t88, t91, t92 = sys.argv[1:]
def fields(path):
    return subprocess.run(["dpkg-deb", "-f", path], capture_output=True, text=True, check=True).stdout.strip()

target_text = open(target_path).read()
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

for row in csv.DictReader(open(t83_path), delimiter="\t"):
    artifact = row.get("artifact", "").strip()
    if not artifact:
        continue
    path = artifact if artifact.startswith("/") else os.path.join(repo, artifact)
    parts.append("Status: install ok installed\n" + fields(path))

for root in (t86, t88, t92):
    for path in sorted(glob.glob(os.path.join(root, "*", "*.deb"))):
        parts.append("Status: install ok installed\n" + fields(path))

for directory in sorted(glob.glob(os.path.join(t91, "*"))):
    status = os.path.join(directory, "t91-build-status.txt")
    if not os.path.isfile(status) or not re.search(r"build_rc=0\b", open(status, errors="replace").read()):
        continue
    for path in sorted(glob.glob(os.path.join(directory, "*.deb"))):
        parts.append("Status: install ok installed\n" + fields(path))

open(out_status, "w").write("\n\n".join(parts) + "\n")
PY
echo "temporary_dpkg_admindir_has_host_target_T83_T86_T88_T91_T92deps=yes"
echo "t83_artifact_count=$(tail -n +2 "$T83_MANIFEST" | grep -c . || true)"
echo "t86_deb_count=$(find "$T86_ROOT" -mindepth 2 -maxdepth 2 -name '*.deb' | wc -l)"
echo "t88_deb_count=$(find "$T88_ROOT" -mindepth 2 -maxdepth 2 -name '*.deb' | wc -l)"
echo "t91_success_deb_count=$(python3 - "$T91_ROOT" <<'PY'
import glob, os, re, sys
n = 0
for directory in glob.glob(os.path.join(sys.argv[1], "*")):
    status = os.path.join(directory, "t91-build-status.txt")
    if os.path.isfile(status) and re.search(r"build_rc=0\b", open(status, errors="replace").read()):
        n += len(glob.glob(os.path.join(directory, "*.deb")))
print(n)
PY
)"
echo "t92_deb_count=$(find "$T92_ROOT" -mindepth 2 -maxdepth 2 -name '*.deb' | wc -l)"
echo

echo "== fresh source extraction =="
dpkg-source --no-check -x "$REPO/$DSC" "$OUTDIR/src"
echo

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
echo

echo "== dpkg-checkbuilddeps (full; temp host+target+T83+T86+T88+T91+T92 deps; profiles $PROFILE_CSV) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P "$PROFILE_CSV" debian/control )
check_rc=$?
set -e
echo "check_rc=$check_rc"
echo

echo "== dpkg-checkbuilddeps (arch-only -B; temp host+target+T83+T86+T88+T91+T92 deps; profiles $PROFILE_CSV) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -a loong64 -P "$PROFILE_CSV" -B debian/control )
check_arch_only_rc=$?
set -e
echo "check_arch_only_rc=$check_arch_only_rc"
echo

export PATH="$T86_PKGCONF_BIN:$REPO/reports/work/toolchain-cross-bin:$REPO/data/processed/m2-tools/triehash/usr/bin:$PATH"
export TARGET_SYSROOT
export CC="${CC:-loongarch64-linux-gnu-gcc}"
export CXX="${CXX:-loongarch64-linux-gnu-g++}"
export DEB_BUILD_PROFILES="$PROFILES"
export DEB_BUILD_OPTIONS="nocheck nodoc"
export DEB_CPPFLAGS_APPEND="-isystem $TARGET_SYSROOT/usr/include -isystem $TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"
export DEB_LDFLAGS_APPEND="-L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"
export QEMU_LD_PREFIX="${QEMU_LD_PREFIX:-/usr/loongarch64-linux-gnu}"
echo "PATH_triehash=$(command -v triehash)"
echo "PATH_cross_pkg_config=$(command -v loongarch64-linux-gnu-pkg-config)"
echo "CC=$CC CXX=$CXX"
echo "DEB_BUILD_PROFILES=$DEB_BUILD_PROFILES"
echo

echo "== dpkg-buildpackage (no -d, no -nc; clean arch-only binary -B with nopython profile) =="
set +e
( cd "$OUTDIR/src" && dpkg-buildpackage --admindir="$ADM" -a loong64 -B -uc -us -j2 )
build_rc=$?
set -e
echo "build_rc=$build_rc"
echo

echo "== outputs =="
ls -l "$OUTDIR"/*.deb "$OUTDIR"/*.ddeb "$OUTDIR"/*.changes "$OUTDIR"/*.buildinfo 2>/dev/null || true
echo

python_deb="$(find "$OUTDIR" -maxdepth 1 -type f \( -name 'python3-cap-ng*.deb' -o -name 'python3-libcap-ng*.deb' \) -print -quit)"
if [ -n "$python_deb" ]; then
  python_deb_present=yes
else
  python_deb_present=no
fi
config_log="$(find "$OUTDIR/src" -maxdepth 2 -type f -name 'config.log' | head -n 1)"
configured_no_python=no
if [ -n "$config_log" ] && grep -a -q 'whether to create python3 bindings' "$config_log" && \
   grep -a -A2 'whether to create python3 bindings' "$config_log" | grep -a -q 'result: no'; then
  configured_no_python=yes
fi
echo "python_bindings_configured_no=$configured_no_python"
echo "python3_cap_ng_or_libcap_ng_deb_present=$python_deb_present"
echo "python_config_log=${config_log#$REPO/}"
echo

guard_ok=yes
[ "$configured_no_python" = yes ] || guard_ok=no
[ "$python_deb_present" = no ] || guard_ok=no

if [ "$build_rc" -eq 0 ]; then build_label=SUCCESS; else build_label=FAILED; fi
echo "T97_CLEAN_BUILD source=$SOURCE dsc_version=$SRC_VERSION profiles=$PROFILE_CSV build_rc=$build_rc build_result=$build_label python_guard=$guard_ok include_style=isystem"
{
  echo "source=$SOURCE"
  echo "dsc_version=$SRC_VERSION"
  echo "profiles=$PROFILES"
  echo "profile_source=source-provided nopython Build-Profile"
  echo "governed_options_manifest=${OPTIONS#$REPO/}"
  echo "governed_options_sha256=$(sha256sum "$OPTIONS" | awk '{print $1}')"
  echo "series=${SERIES#$REPO/}"
  echo "series_sha256=$(sha256sum "$SERIES" | awk '{print $1}')"
  echo "patched_debian_rules_sha256=$(sha256sum "$OUTDIR/src/debian/rules" | awk '{print $1}')"
  echo "check_rc=$check_rc"
  echo "check_arch_only_rc=$check_arch_only_rc"
  echo "build_rc=$build_rc"
  echo "include_style=isystem"
  echo "python_bindings_configured_no=$configured_no_python"
  echo "python3_cap_ng_or_libcap_ng_deb_present=$python_deb_present"
  echo "python_guard=$guard_ok"
} > "$OUTDIR/t97-build-status.txt"

if [ "$build_rc" -ne 0 ] || [ "$guard_ok" != yes ]; then
  exit 1
fi
