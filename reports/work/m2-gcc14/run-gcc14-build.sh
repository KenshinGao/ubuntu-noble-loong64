#!/usr/bin/env bash
# Workspace-local gcc-14 C/C++ build equivalent to
#   scripts/bootstrap/build-w2.sh --execute --only gcc-14 --jobs 3
# with the corrected DEB_BUILD_OPTIONS nolang list. build-w2.sh's gcc-14 step
# only passes nolang=fortran,objc,obj-c++ and leaves Ada/D/M2/Rust enabled
# (Ubuntu Noble gcc-14 defaults), so configure fails with "GNAT is required
# to build ada". We also disable jit: its separate build-jit target libstdc++
# uses unversioned loongarch64-linux-gnu-g++ and is not needed for the runtime
# packages. This script does NOT modify shared scripts.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
BUILD_ROOT="${W2_BUILD_ROOT:-$REPO/data/processed/w2-build}"
TARGET_SYSROOT="${TARGET_SYSROOT:-$BUILD_ROOT/target-sysroot}"
WRAPPER_DIR="${CROSS_WRAPPER_DIR:-$REPO/reports/work/toolchain-cross-bin}"
M2_WRAPPER_DIR="$REPO/reports/work/m2-gcc14/bin"
JOBS="${JOBS:-3}"
SRC="$BUILD_ROOT/gcc-14/src"

[ -d "$SRC" ] || { echo "missing $SRC" >&2; exit 1; }
# Apply the gcc-14 bootstrap target-libs patch if not already present.
if ! grep -q "M1/M2 bootstrap on amd64" "$SRC/debian/rules2"; then
  ( cd "$SRC" && patch -p1 < "$REPO/reports/work/m2-gcc14/gcc-14-bootstrap-target-libs.patch" )
fi

cd "$SRC"
# M2_WRAPPER_DIR first: it supplies the workspace cross g++-14 and unversioned
# loongarch64-linux-gnu-{gcc,g++,cpp} symlinks to gcc-14.
export PATH="$M2_WRAPPER_DIR:$WRAPPER_DIR:$PATH"
export TARGET_SYSROOT
export DEB_BUILD_PROFILES="nocheck nodoc"
export DEB_BUILD_OPTIONS="nocheck nodoc nolang=fortran,objc,obj-c++,ada,d,m2,rust,go,jit"
cmd=(dpkg-buildpackage -a loong64 -d -b -uc -us -j"$JOBS")
if [ "${NO_CLEAN:-0}" = "1" ]; then
  cmd+=(-nc)
fi
exec "${cmd[@]}"
