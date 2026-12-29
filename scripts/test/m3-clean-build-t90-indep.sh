#!/usr/bin/env bash
# T90: native arch-independent clean build (-A, no -a, no -d).
# Host tools are used; workspace helper debs satisfy natsort/polib and are
# exposed to Python through an isolated PYTHONPATH. No host /usr writes.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SOURCE="${1:-}"
OUTROOT="${2:-$REPO/data/processed/m3-t90-clean}"
[ -n "$SOURCE" ] || { echo "usage: m3-clean-build-t90-indep.sh <source> [outroot]" >&2; exit 2; }

TARGET_STATUS="$REPO/reports/work/t69-target-dpkg-status.txt"
RESOLUTION="$REPO/reports/work/m3-sources-resolution.tsv"
T83_MANIFEST="$REPO/reports/work/t83-builddeps-manifest.tsv"
T86_ROOT="$REPO/data/processed/m3-t86-builddeps"
T88_ROOT="$REPO/data/processed/m3-t88-builddeps"
T90_HELPER_DIR="$REPO/data/raw/t90-bins/noble/universe/binary-amd64"
T90_PYTHONPATH="$REPO/data/processed/m3-t90-pythonpath/usr/lib/python3/dist-packages"
OUTDIR="$OUTROOT/$SOURCE"
LOG="$REPO/reports/work/t90-clean-${SOURCE}.log"

for path in "$TARGET_STATUS" "$RESOLUTION" "$T83_MANIFEST" "$T86_ROOT" "$T88_ROOT" "$T90_HELPER_DIR" "$T90_PYTHONPATH"; do
  [ -e "$path" ] || { echo "ERROR: missing input: $path" >&2; exit 1; }
done
[ -x "$(command -v python3)" ] && [ -x "$(command -v perl)" ] || {
  echo "ERROR: host python3/perl missing" >&2; exit 1;
}
[ -e "$OUTDIR" ] && { echo "ERROR: output exists: $OUTDIR" >&2; exit 1; }
[ -e "$LOG" ] && { echo "ERROR: log exists: $LOG" >&2; exit 1; }

read -r DSC SRC_VERSION < <(
  python3 - "$RESOLUTION" "$SOURCE" <<'PY'
import csv, sys
rows = [r for r in csv.DictReader(open(sys.argv[1]), delimiter="\t")
        if r["canonical_source"] == sys.argv[2]]
if len(rows) != 1:
    raise SystemExit("expected one resolution row for {}; got {}".format(sys.argv[2], len(rows)))
print(rows[0]["dsc_path"], rows[0]["canonical_version"])
PY
)
[ -f "$REPO/$DSC" ] || { echo "ERROR: dsc missing: $DSC" >&2; exit 1; }

mkdir -p "$OUTROOT" "$OUTDIR" "$REPO/reports/work"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1

echo "# T90 native arch-independent clean build (-A, no -d)"
echo "date: $(date -Is)"
echo "source: $SOURCE"
echo "source_version: $SRC_VERSION"
echo "dsc: $DSC"
echo "dsc_sha256: $(sha256sum "$REPO/$DSC" | awk '{print $1}')"
echo "outdir: ${OUTDIR#$REPO/}"
echo "build_mode: -A native host (no -a loong64)"
echo "profiles: nocheck nodoc"
echo "T90_pythonpath: ${T90_PYTHONPATH#$REPO/}"
echo "T90_helper_debs: ${T90_HELPER_DIR#$REPO/}"
echo "command: dpkg-buildpackage --admindir=<host+T69+T83+T86+T88+T90helpers> -A -uc -us -j2 (no -d, no -nc)"
echo

ADM="$(mktemp -d "${TMPDIR:-/tmp}/t90-indep-admin.XXXXXX")"
trap 'rm -rf "$ADM"' EXIT
python3 - "$TARGET_STATUS" "$T83_MANIFEST" "$T86_ROOT" "$T88_ROOT" "$ADM/status" "$REPO" "$T90_HELPER_DIR" <<'PY'
import csv, glob, os, re, subprocess, sys
repo = sys.argv[6]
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
for root in (sys.argv[3], sys.argv[4]):
    for path in sorted(glob.glob(os.path.join(root, "*", "*.deb"))):
        control = subprocess.run(
            ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
        ).stdout.strip()
        parts.append("Status: install ok installed\n" + control)
for path in sorted(glob.glob(os.path.join(sys.argv[7], "*.deb"))):
    control = subprocess.run(
        ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
    ).stdout.strip()
    parts.append("Status: install ok installed\n" + control)
open(sys.argv[5], "w").write("\n\n".join(parts) + "\n")
PY
echo "temporary_dpkg_admindir_has_host_target_T83_T86_T88_T90helpers=yes"
echo

echo "== host/indep tool checks =="
echo "python3=$(python3 --version 2>&1)"
echo "perl=$(perl --version 2>&1 | sed -n '2p' | tr -d ' ')"
echo "python3_path=$(command -v python3)"
echo "perl_path=$(command -v perl)"
echo "pythonpath_helper_import=$(PYTHONPATH="$T90_PYTHONPATH" python3 -c 'import natsort,polib; print(natsort.__version__ if hasattr(natsort,"__version__") else "natsort", polib.__version__ if hasattr(polib,"__version__") else "polib")' 2>&1)"
echo

echo "== fresh source extraction =="
dpkg-source --no-check -x "$REPO/$DSC" "$OUTDIR/src"
echo

echo "== dpkg-checkbuilddeps (native full; profiles nocheck,nodoc) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -P nocheck,nodoc debian/control )
check_rc=$?
set -e
echo "check_rc=$check_rc"
echo
echo "== dpkg-checkbuilddeps (native -A; profiles nocheck,nodoc) =="
set +e
( cd "$OUTDIR/src" && dpkg-checkbuilddeps --admindir="$ADM" -P nocheck,nodoc -A debian/control )
check_indep_only_rc=$?
set -e
echo "check_indep_only_rc=$check_indep_only_rc"
echo

export CC=gcc
export CXX=g++
export DEB_BUILD_PROFILES="nocheck nodoc"
export DEB_BUILD_OPTIONS="nocheck nodoc"
export PYTHONPATH="$T90_PYTHONPATH${PYTHONPATH:+:$PYTHONPATH}"
export PYTHONDONTWRITEBYTECODE=1
echo "CC=$CC CXX=$CXX"
echo "PYTHONPATH=$PYTHONPATH"
echo

echo "== dpkg-buildpackage (-A; no -d, no -nc) =="
set +e
( cd "$OUTDIR/src" && dpkg-buildpackage --admindir="$ADM" -A -uc -us -j2 )
build_rc=$?
set -e
echo "build_rc=$build_rc"
echo
echo "== outputs =="
ls -l "$OUTDIR"/*.deb "$OUTDIR"/*.buildinfo "$OUTDIR"/*.changes 2>/dev/null || true
echo
echo "T90_CLEAN_BUILD source=$SOURCE dsc_version=$SRC_VERSION build_mode=A_native check_rc=$check_rc check_indep_only_rc=$check_indep_only_rc build_rc=$build_rc include_style=native"
printf 'source=%s dsc_version=%s build_mode=A_native check_rc=%s check_indep_only_rc=%s build_rc=%s\n' \
  "$SOURCE" "$SRC_VERSION" "$check_rc" "$check_indep_only_rc" "$build_rc" \
  > "$OUTDIR/t90-build-status.txt"
exit "$build_rc"
