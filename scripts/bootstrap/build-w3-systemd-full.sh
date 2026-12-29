#!/usr/bin/env bash
# T60: canonical isolated clean-build wrapper for full/non-stage1 + UEFI
# systemd 255.4.  The stage1 T56 wrapper build-w3-systemd.sh is unchanged.
#
# Uses build-w3-simple.sh with W3_SYSTEMD_FULL_UEFI=1, which applies
# 0001/0002/0003/0005/0006 in order, uses non-stage1 profiles
# (nocheck nodoc noinsttest), and runs check-w3-systemd-full-debs.py.
# Default output data/processed/m2-t60/systemd-full-buildroot is isolated;
# T59/T52/T56/accepted outputs are never overwritten.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CANONICAL="$(realpath -m "$REPO/data/processed/w3-build")"
OUTROOT="${W3_SYSTEMD_FULL_OUTROOT:-$REPO/data/processed/m2-t60/systemd-full-buildroot}"
OUTROOT="$(realpath -m "$OUTROOT")"
case "$OUTROOT" in
  "$CANONICAL"|"$CANONICAL"/*|\
  "$REPO/data/processed/m2-t59/systemd"|"$REPO/data/processed/m2-t59/systemd"/*|\
  "$REPO/data/processed/m2-t52/systemd"|"$REPO/data/processed/m2-t52/systemd"/*|\
  "$REPO/data/processed/m2-t56/systemd-buildroot"|"$REPO/data/processed/m2-t56/systemd-buildroot"/*)
    echo "ERROR: W3_SYSTEMD_FULL_OUTROOT must be an isolated directory outside accepted/T59/T52/T56 outputs (got $OUTROOT)" >&2
    exit 1
    ;;
esac

export W3_BUILDROOT="$OUTROOT"
export W3_SYSTEMD_FULL_UEFI=1
export W3_JOBS="${W3_JOBS:-2}"
export W3_LOG="${W3_LOG:-$REPO/reports/work/m2-systemd-full-build.log}"
export TARGET_SYSROOT="${TARGET_SYSROOT:-$CANONICAL/target-sysroot}"
export DEB_BUILD_PROFILES="${DEB_BUILD_PROFILES:-nocheck nodoc noinsttest}"
export DEB_BUILD_OPTIONS="${DEB_BUILD_OPTIONS:-nocheck nodoc}"
if [ -z "${DEB_CFLAGS_APPEND:-}" ]; then
  export DEB_CFLAGS_APPEND='-Wno-error=shift-overflow'
fi
if [ -z "${DEB_CXXFLAGS_APPEND:-}" ]; then
  export DEB_CXXFLAGS_APPEND='-Wno-error=shift-overflow'
fi

echo "T60 full/UEFI systemd isolated build: OUTROOT=$OUTROOT LOG=$W3_LOG JOBS=$W3_JOBS"
exec "$REPO/scripts/bootstrap/build-w3-simple.sh" systemd:255.4-1ubuntu8.19
