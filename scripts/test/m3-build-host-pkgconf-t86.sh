#!/usr/bin/env bash
# T86: build a workspace-native pkgconf host tool without installing it.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DSC="$REPO/data/raw/t86-sources/pkgconf/1.8.1-2build1/pkgconf_1.8.1-2build1.dsc"
OUTROOT="$REPO/data/processed/m3-t86-builddeps/host-tools"
SRC="$OUTROOT/pkgconf-src"
PREFIX="$OUTROOT/pkgconf"
LOG="$REPO/reports/work/t86-host-pkgconf.log"
[ -f "$DSC" ] || { echo "ERROR: missing pkgconf dsc" >&2; exit 1; }
[ ! -e "$SRC" ] && [ ! -e "$PREFIX" ] || { echo "ERROR: host pkgconf output exists" >&2; exit 1; }
mkdir -p "$OUTROOT" "$REPO/reports/work"
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1
echo "# T86 workspace-native pkgconf host build"
echo "date: $(date -Is)"
echo "dsc: $DSC"
echo "dsc_sha256: $(sha256sum "$DSC" | awk '{print $1}')"
echo "prefix: $PREFIX"
echo
dpkg-source --no-check -x "$DSC" "$SRC"
cd "$SRC"
echo "== configure (host-native, no host install) =="
./configure --prefix="$PREFIX" --disable-dependency-tracking
echo "== make =="
make -j2
echo "== make install (workspace prefix only) =="
make install
echo "== tool check =="
"$PREFIX/bin/pkgconf" --version
echo "T86_HOST_PKGCONF path=$PREFIX/bin/pkgconf version=$("$PREFIX/bin/pkgconf" --version | head -1)"
