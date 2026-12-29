#!/usr/bin/env bash
# Build simple Ubuntu Noble source packages for loong64 (cross, -d) for W3 rootfs bootstrap.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRCROOT="$REPO/data/raw/w3"
CANONICAL_BUILDROOT="$(realpath -m "$REPO/data/processed/w3-build")"
BUILDROOT="${W3_BUILDROOT:-$CANONICAL_BUILDROOT}"
BUILDROOT="$(realpath -m "$BUILDROOT")"
TARGET_SYSROOT="${TARGET_SYSROOT:-$CANONICAL_BUILDROOT/target-sysroot}"
LOG="${W3_LOG:-$REPO/reports/work/w3-simple-build.log}"
JOBS="${W3_JOBS:-4}"
SYSTEMD_PREPARE="$REPO/scripts/bootstrap/prepare-w3-systemd-source.sh"
SYSTEMD_CHECK_STAGE1="$REPO/scripts/bootstrap/check-w3-systemd-debs.py"
SYSTEMD_CHECK_FULL="$REPO/scripts/bootstrap/check-w3-systemd-full-debs.py"
SYSTEMD_FULL="${W3_SYSTEMD_FULL_UEFI:-0}"
SYSTEMD_CHECK="$SYSTEMD_CHECK_STAGE1"
if [ "$SYSTEMD_FULL" = 1 ]; then SYSTEMD_CHECK="$SYSTEMD_CHECK_FULL"; fi
ORIG_DEB_BUILD_PROFILES_SET="${DEB_BUILD_PROFILES+x}"
ORIG_DEB_BUILD_OPTIONS_SET="${DEB_BUILD_OPTIONS+x}"
if [ "${W3_ARCH_ONLY:-0}" = 1 ]; then
  BUILD_FLAG="-B"
else
  BUILD_FLAG="-b"
fi
mkdir -p "$BUILDROOT" "$(dirname "$LOG")"
: > "$LOG"

export PATH="$REPO/reports/work/toolchain-cross-bin:$PATH"
export TARGET_SYSROOT
export DEB_BUILD_PROFILES="${DEB_BUILD_PROFILES:-nocheck nodoc}"
export DEB_BUILD_OPTIONS="${DEB_BUILD_OPTIONS:-nocheck nodoc}"
export DEB_CPPFLAGS_APPEND="-I$TARGET_SYSROOT/usr/include -I$TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"
export DEB_LDFLAGS_APPEND="-L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"
# Let qemu-user binfmt run target binaries during the build (e.g. help2man).
export QEMU_LD_PREFIX="${QEMU_LD_PREFIX:-/usr/loongarch64-linux-gnu}"

for spec in "$@"; do
  pkg="${spec%%:*}"; ver="${spec#*:}"
  dsc="$SRCROOT/$pkg/${pkg}_${ver}.dsc"
  [ -f "$dsc" ] || { echo "MISSING DSC $dsc" | tee -a "$LOG"; continue; }
  if [ "$pkg" = systemd ]; then systemd_pkg=1; else systemd_pkg=0; fi
  dest="$BUILDROOT/$pkg/src"
  if [ "$systemd_pkg" = 1 ]; then
    if [ "$BUILDROOT" = "$CANONICAL_BUILDROOT" ]; then
      echo "ERROR: refusing to build systemd in canonical $CANONICAL_BUILDROOT; set W3_BUILDROOT to an isolated directory (or use scripts/bootstrap/build-w3-systemd.sh / build-w3-systemd-full.sh)" | tee -a "$LOG"
      exit 1
    fi
    [ -x "$SYSTEMD_PREPARE" ] || { echo "ERROR: missing $SYSTEMD_PREPARE" | tee -a "$LOG"; exit 1; }
    [ -f "$SYSTEMD_CHECK" ] || { echo "ERROR: missing $SYSTEMD_CHECK" | tee -a "$LOG"; exit 1; }
  fi
  if [ ! -d "$dest" ]; then
    mkdir -p "$BUILDROOT/$pkg"
    if ! dpkg-source -x "$dsc" "$dest" >>"$LOG" 2>&1; then
      echo "UNPACK FAIL $pkg" | tee -a "$LOG"
      if [ "$systemd_pkg" = 1 ]; then exit 1; fi
      continue
    fi
  fi
  if [ "$systemd_pkg" = 1 ]; then
    prepare_args=("$dest")
    if [ "$SYSTEMD_FULL" = 1 ]; then
      prepare_args+=("--full-uefi")
    fi
    if ! "$SYSTEMD_PREPARE" "${prepare_args[@]}" 2>&1 | tee -a "$LOG"; then
      echo "===== SYSTEMD PATCH PREP FAILED =====" | tee -a "$LOG"
      exit 1
    fi
    # T46/T52 systemd cross-build requirements: workspace dh-nss helper,
    # target sysroot library path for build-time target binaries, and the
    # stage1/noinsttest profile defaults unless the caller set them.
    SD_DH_NSS="${W3_SYSTEMD_DH_NSS:-$REPO/data/processed/w3-build/systemd/tools/dh-nss}"
    if [ ! -x "$SD_DH_NSS/usr/bin/dh_installnss" ]; then
      echo "ERROR: missing workspace dh-nss helper: $SD_DH_NSS/usr/bin/dh_installnss" | tee -a "$LOG"
      exit 1
    fi
    export PATH="$PATH:$SD_DH_NSS/usr/bin"
    export PERL5LIB="$SD_DH_NSS/usr/share/perl5${PERL5LIB:+:$PERL5LIB}"
    export DH_AUTOSCRIPTDIR="$SD_DH_NSS/usr/share/debhelper/autoscripts"
    if [ -z "${QEMU_SET_ENV:-}" ]; then
      export QEMU_SET_ENV="LD_LIBRARY_PATH=$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"
    fi
    if [ -z "$ORIG_DEB_BUILD_PROFILES_SET" ]; then
      if [ "$SYSTEMD_FULL" = 1 ]; then
        export DEB_BUILD_PROFILES='nocheck nodoc noinsttest'
      else
        export DEB_BUILD_PROFILES='nocheck nodoc stage1 noinsttest'
      fi
    elif [ "$SYSTEMD_FULL" = 1 ]; then
      case " $DEB_BUILD_PROFILES " in
        *" stage1 "*)
          echo "ERROR: W3_SYSTEMD_FULL_UEFI=1 but DEB_BUILD_PROFILES contains stage1" | tee -a "$LOG"
          exit 1
          ;;
      esac
    fi
    if [ -z "$ORIG_DEB_BUILD_OPTIONS_SET" ]; then
      export DEB_BUILD_OPTIONS='nocheck nodoc'
    fi
    if [ -z "${DEB_CFLAGS_APPEND:-}" ]; then
      export DEB_CFLAGS_APPEND='-Wno-error=shift-overflow'
    fi
    if [ -z "${DEB_CXXFLAGS_APPEND:-}" ]; then
      export DEB_CXXFLAGS_APPEND='-Wno-error=shift-overflow'
    fi
  fi
  echo "===== BUILD $pkg $ver =====" | tee -a "$LOG"
  ( cd "$dest" && dpkg-buildpackage -a loong64 -d "$BUILD_FLAG" -uc -us -j"$JOBS" \
      ${W3_NC:+-nc} >>"$LOG" 2>&1 )
  rc=$?
  echo "===== EXIT $pkg rc=$rc =====" | tee -a "$LOG"
  if [ "$systemd_pkg" = 1 ]; then
    if [ "$rc" -ne 0 ]; then
      echo "ERROR: systemd build failed (rc=$rc); regression check not run" | tee -a "$LOG"
      exit 1
    fi
    if python3 "$SYSTEMD_CHECK" "$BUILDROOT/$pkg" 2>&1 | tee -a "$LOG"; then
      echo "===== SYSTEMD REGRESSION CHECK OK =====" | tee -a "$LOG"
    else
      echo "===== SYSTEMD REGRESSION CHECK FAILED =====" | tee -a "$LOG"
      exit 1
    fi
  fi
done
