#!/usr/bin/env bash
# T56: canonical isolated clean-build wrapper for W3 systemd 255.4.
#
# Uses build-w3-simple.sh with an isolated W3_BUILDROOT (default
# data/processed/m2-t56/systemd-buildroot).  Patches 0001/0005/0006 are
# applied automatically by build-w3-simple.sh, and the post-build verifier
# runs on success.  Refresh a clean build by removing
# "$W3_BUILDROOT/systemd/src" first.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CANONICAL="$(realpath -m "$REPO/data/processed/w3-build")"
OUTROOT="${W3_SYSTEMD_OUTROOT:-$REPO/data/processed/m2-t56/systemd-buildroot}"
OUTROOT="$(realpath -m "$OUTROOT")"
case "$OUTROOT" in
  "$CANONICAL"|"$CANONICAL"/*)
    echo "ERROR: W3_SYSTEMD_OUTROOT must be an isolated directory outside $CANONICAL (got $OUTROOT)" >&2
    exit 1
    ;;
esac

export W3_BUILDROOT="$OUTROOT"
export W3_JOBS="${W3_JOBS:-2}"
export W3_LOG="${W3_LOG:-$REPO/reports/work/m2-systemd-build-integration.log}"
export TARGET_SYSROOT="${TARGET_SYSROOT:-$CANONICAL/target-sysroot}"
export DEB_BUILD_PROFILES="${DEB_BUILD_PROFILES:-nocheck nodoc stage1 noinsttest}"
export DEB_BUILD_OPTIONS="${DEB_BUILD_OPTIONS:-nocheck nodoc}"
if [ -z "${DEB_CFLAGS_APPEND:-}" ]; then
  export DEB_CFLAGS_APPEND='-Wno-error=shift-overflow'
fi
if [ -z "${DEB_CXXFLAGS_APPEND:-}" ]; then
  export DEB_CXXFLAGS_APPEND='-Wno-error=shift-overflow'
fi

echo "T56 systemd isolated build: OUTROOT=$OUTROOT LOG=$W3_LOG JOBS=$W3_JOBS"
exec "$REPO/scripts/bootstrap/build-w3-simple.sh" systemd:255.4-1ubuntu8.19
