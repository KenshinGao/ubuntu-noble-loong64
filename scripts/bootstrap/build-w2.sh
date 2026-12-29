#!/usr/bin/env bash
# W2 source-build skeleton for Noble loong64 (NOT executed as of 2026-12-26).
#
# Default is --dry-run: it only prints the commands. Use --execute only after
# lead has approved installing the W2 host build tools (debhelper, quilt, ...).
# See docs/work/toolchain.md for findings, caveats and the known bootstrap cycles.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
SRC_DIR="${W2_SOURCE_DIR:-$REPO/data/raw/w2}"
BUILD_ROOT="${W2_BUILD_ROOT:-$REPO/data/processed/w2-build}"
TARGET_SYSROOT="${TARGET_SYSROOT:-$BUILD_ROOT/target-sysroot}"
WRAPPER_DIR="${CROSS_WRAPPER_DIR:-$REPO/reports/work/toolchain-cross-bin}"
JOBS="${JOBS:-$(nproc)}"

EXECUTE=0
WITH_GCC14=0
ONLY=""

usage() {
  cat <<'EOF'
usage: build-w2.sh [--dry-run | --execute] [--with-gcc14] [--only STEP] [--jobs N]

steps: binutils, glibc-stage1, gcc-14, gcc-13, glibc-stage2
  --with-gcc14   also build gcc-14 before gcc-13 (strict order)
  --only STEP    build one step only
  --execute      actually run dpkg-source/dpkg-buildpackage (requires approval)
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run)   EXECUTE=0 ;;
    --execute)   EXECUTE=1 ;;
    --with-gcc14) WITH_GCC14=1 ;;
    --only)      shift; ONLY="${1:-}"; [ -n "$ONLY" ] || { echo "missing value for --only" >&2; exit 2; } ;;
    --jobs)      shift; JOBS="${1:-}"; [ -n "$JOBS" ] || { echo "missing value for --jobs" >&2; exit 2; } ;;
    -h|--help)   usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

case "$ONLY" in
  ""|binutils|glibc-stage1|gcc-14|gcc-13|glibc-stage2) ;;
  *) echo "unknown step: $ONLY" >&2; exit 2 ;;
esac

note() { printf '%-8s %s\n' "[note]" "$*"; }
die()  { printf '%-8s %s\n' "[error]" "$*" >&2; exit 1; }

# Preconditions (dry-run reports them but does not abort unless fatal)
if [ ! -x "$WRAPPER_DIR/loongarch64-linux-gnu-gcc" ]; then
  note "unversioned wrapper missing: $WRAPPER_DIR/loongarch64-linux-gnu-gcc"
  note "run: $HERE/make-cross-wrappers.sh"
  [ "$EXECUTE" -eq 1 ] && die "create the wrapper first"
fi
command -v dpkg-buildpackage >/dev/null || die "dpkg-buildpackage not found"
command -v dpkg-source >/dev/null || die "dpkg-source not found"
command -v fakeroot >/dev/null || die "fakeroot not found"

w2_host_missing=()
if [ "$EXECUTE" -eq 1 ]; then
  # Only checked for steps that actually need debhelper/quilt.
  if [ "$ONLY" != "binutils" ]; then
    for p in debhelper quilt; do
      [ "$(dpkg-query -W -f='${Status}' "$p" 2>/dev/null || true)" = "install ok installed" ] \
        || w2_host_missing+=("$p")
    done
    if [ "${#w2_host_missing[@]}" -gt 0 ]; then
      die "missing W2 host tools (approval required): ${w2_host_missing[*]}"
    fi
  fi
fi

mkdir -p "$BUILD_ROOT"
note "source dir:  $SRC_DIR"
note "build root:  $BUILD_ROOT"
note "target sysroot: $TARGET_SYSROOT"
note "wrapper dir: $WRAPPER_DIR"
note "jobs:        $JOBS"

# Unpack a .dsc into its own step directory. The source tree is at
# $BUILD_ROOT/<step>/src; dpkg-buildpackage writes .deb/.changes/.buildinfo
# into $BUILD_ROOT/<step>/ so stage1 and stage2 outputs never overwrite each other.
unpack() {
  local pkg="$1" ver="$2" step="$3"
  local dsc="$SRC_DIR/${pkg}_${ver}.dsc" dest="$BUILD_ROOT/$step/src"
  [ -f "$dsc" ] || die "missing $dsc (run fetch-w2-sources.sh)"
  if [ -d "$dest" ]; then
    note "tree already exists, reusing: $dest"
    return 0
  fi
  if [ "$EXECUTE" -eq 1 ]; then
    mkdir -p "$BUILD_ROOT/$step"
    dpkg-source -x "$dsc" "$dest"
  else
    printf '[dry-run] dpkg-source -x %q %q\n' "$dsc" "$dest"
  fi
}

# Apply the glibc loong64 arch-list patch and regenerate debian/control.
# The patch is required because Ubuntu Noble glibc's libc6_archs list does not
# contain loong64 (checked 2026-12-26 in 2.39-0ubuntu8.14).
prepare_glibc() {
  local dir="$1"
  [ -d "$dir" ] || { printf '[dry-run] prepare glibc (tree not unpacked): %s\n' "$dir"; return 0; }
  if grep -q 'loong64' "$dir/debian/rules.d/control.mk"; then
    note "glibc loong64 arch patch already present"
  elif [ "$EXECUTE" -eq 1 ]; then
    ( cd "$dir" && patch -p1 < "$REPO/patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch" )
  else
    printf '[dry-run] (cd %q && patch -p1 < %q)\n' "$dir" "$REPO/patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch"
  fi
  if [ "$EXECUTE" -eq 1 ]; then
    ( cd "$dir" && env DEB_HOST_ARCH=loong64 DEB_GCC_VERSION=-13 debian/rules debian/control )
    grep -q '^Architecture:.*loong64' "$dir/debian/control" || die "glibc control still lacks loong64"
  else
    printf '[dry-run] (cd %q && DEB_HOST_ARCH=loong64 DEB_GCC_VERSION=-13 debian/rules debian/control)\n' "$dir"
  fi
}

# Apply the gcc-14 bootstrap target-libs patch and check that it is present.
# gcc-14 cross-build-native must use the loong64 target GMP/MPFR/MPC in
# TARGET_SYSROOT; see patches/gcc-14/README.md.
prepare_gcc14() {
  local dir="$1" patch="$REPO/patches/gcc-14/0001-bootstrap-target-libs.patch"
  [ -f "$patch" ] || die "missing gcc-14 target-libs patch: $patch"
  [ -d "$dir" ] || { printf '[dry-run] prepare gcc-14 target-libs patch (tree not unpacked): %s\n' "$dir"; return 0; }
  if grep -Fq 'with-gmp-include=$(TARGET_SYSROOT)' "$dir/debian/rules2"; then
    note "gcc-14 target-libs patch already present"
  elif [ "$EXECUTE" -eq 1 ]; then
    ( cd "$dir" && patch -p1 < "$patch" )
    grep -Fq 'with-gmp-include=$(TARGET_SYSROOT)' "$dir/debian/rules2" \
      || die "gcc-14 target-libs patch did not apply"
  else
    printf '[dry-run] (cd %q && patch -p1 < %q)\n' "$dir" "$patch"
  fi
}

# Run dpkg-buildpackage for one tree.
#   $1 tree, $2 DEB_BUILD_PROFILES, $3 optional DEB_GCC_VERSION (glibc only),
#   $4 optional DEB_BUILD_OPTIONS (default: "nocheck nodoc")
run_build() {
  local dir="$1" profiles="$2" gccver="${3:-}" buildopts="${4:-nocheck nodoc}"
  local -a envs=(PATH="$WRAPPER_DIR:$PATH" TARGET_SYSROOT="$TARGET_SYSROOT" DEB_BUILD_PROFILES="$profiles" DEB_BUILD_OPTIONS="$buildopts")
  [ -n "$gccver" ] && envs+=(DEB_GCC_VERSION="$gccver")
  local -a cmd=(dpkg-buildpackage -a loong64 -d -b -uc -us -j"$JOBS")
  if [ "$EXECUTE" -eq 1 ]; then
    ( cd "$dir" && env "${envs[@]}" "${cmd[@]}" )
  else
    printf '[dry-run] (cd %q && env' "$dir"
    printf ' %q' "${envs[@]}"
    printf ' %q' "${cmd[@]}"
    printf ')\n'
  fi
}

step_binutils() {
  note "===== step: binutils 2.42-4ubuntu2.12 (native loong64) ====="
  unpack binutils 2.42-4ubuntu2.12 binutils
  run_build "$BUILD_ROOT/binutils/src" "nocheck nodoc"
}

step_glibc_stage1() {
  note "===== step: glibc 2.39-0ubuntu8.14 stage1 (libc6-dev loong64) ====="
  unpack glibc 2.39-0ubuntu8.14 glibc-stage1
  prepare_glibc "$BUILD_ROOT/glibc-stage1/src"
  run_build "$BUILD_ROOT/glibc-stage1/src" "stage1 nocheck nodoc" "-13"
}

step_gcc14() {
  note "===== step: gcc-14 14.2.0-4ubuntu2~24.04.2 (runtime packages + gcc-14-base) ====="
  if [ "$EXECUTE" -eq 1 ] && ! PATH="$WRAPPER_DIR:$PATH" command -v loongarch64-linux-gnu-g++-14 >/dev/null; then
    die "gcc-14 requires loongarch64-linux-gnu-g++-14 on PATH (see patches/gcc-14/README.md)"
  fi
  unpack gcc-14 14.2.0-4ubuntu2~24.04.2 gcc-14
  prepare_gcc14 "$BUILD_ROOT/gcc-14/src"
  # W2 needs C/C++ and the runtime packages. gcc-14 defaults include Ada, D,
  # M2, and Rust in addition to C/C++ (unlike gcc-13), so disable everything
  # not built here. JIT is also disabled for this runtime-only bootstrap: its
  # separate build-jit target libstdc++ uses the unversioned cross g++;
  # see patches/gcc-14/README.md.
  run_build "$BUILD_ROOT/gcc-14/src" "nocheck nodoc" "" \
    "nocheck nodoc nolang=fortran,objc,obj-c++,ada,d,m2,rust,go,jit"
}

step_gcc13() {
  note "===== step: gcc-13 13.3.0-6ubuntu2~24.04.2 (native loong64) ====="
  unpack gcc-13 13.3.0-6ubuntu2~24.04.2 gcc-13
  # W2 only needs C/C++ (M1 plan W2: gcc-13 C/C++).
  # In this gcc packaging, lang= only enables listed languages and does not
  # disable defaults; nolang= is required to drop Fortran/ObjC.
  run_build "$BUILD_ROOT/gcc-13/src" "nocheck nodoc" "" "nocheck nodoc nolang=fortran,objc,obj-c++"
}

step_glibc_stage2() {
  note "===== step: glibc 2.39-0ubuntu8.14 stage2 (libc6/libc-bin) ====="
  unpack glibc 2.39-0ubuntu8.14 glibc-stage2
  prepare_glibc "$BUILD_ROOT/glibc-stage2/src"
  run_build "$BUILD_ROOT/glibc-stage2/src" "stage2 nocheck nodoc" "-13"
}

if [ "$ONLY" = "binutils" ]; then
  step_binutils
elif [ "$ONLY" = "glibc-stage1" ]; then
  step_glibc_stage1
elif [ "$ONLY" = "gcc-14" ]; then
  step_gcc14
elif [ "$ONLY" = "gcc-13" ]; then
  step_gcc13
elif [ "$ONLY" = "glibc-stage2" ]; then
  step_glibc_stage2
else
  # Recommended order. gcc-14 is optional in W2: gcc-13's declared Build-Depends
  # on gcc-14-base is skipped by -d; build gcc-14 first for strict ordering.
  step_binutils
  step_glibc_stage1
  if [ "$WITH_GCC14" -eq 1 ]; then step_gcc14; fi
  step_gcc13
  step_glibc_stage2
fi

if [ "$EXECUTE" -eq 0 ]; then
  note "dry-run only; nothing was built or modified"
else
  note "build steps finished; collect *.deb and logs for review"
fi
