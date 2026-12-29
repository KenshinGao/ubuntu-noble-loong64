#!/bin/sh
# =============================================================================
# UNVERIFIED TEMPLATE - debootstrap for a Noble loong64 rootfs (M1 work).
#
# Status: M1 preparation.  DO NOT RUN on the shared host during M0/M1-prep:
# it needs root, a target chroot directory and a populated loong64 package
# mirror.  Nothing here has been executed or validated.
#
# Important: Ubuntu has NO official loong64 binary archive for Noble
# (see docs/m0-progress.md).  debootstrap against archive.ubuntu.com WILL NOT
# work.  M1 must first produce seed .deb files and publish them in a local
# mirror (scripts/build/local_repo.py), then point MIRROR at that mirror.
#
# Two-stage flow (validate on the M1 host):
#   1. debootstrap --foreign --variant=minbase
#   2. copy qemu-loongarch64-static into the rootfs (if not native hardware)
#   3. run debootstrap --second-stage under qemu / on native loong64
# =============================================================================
set -eu

TARGET_ARCH="loong64"
SUITE="noble"
# M1: replace with the project local mirror, e.g. file:///srv/local-repo
MIRROR="${MIRROR:-file:///srv/local-repo}"
ROOTFS="${ROOTFS:-/srv/chroot/noble-loong64}"

if [ -e "$ROOTFS" ]; then
    echo "refusing to overwrite existing rootfs: $ROOTFS" >&2
    exit 1
fi

# Validate the mirror actually serves the suite before touching the rootfs:
#   curl -fsSL "$MIRROR/dists/$SUITE/Release" | head
debootstrap \
    --arch="$TARGET_ARCH" \
    --foreign \
    --variant=minbase \
    "$SUITE" \
    "$ROOTFS" \
    "$MIRROR"

# Only needed when the host is not LoongArch:
# cp /usr/bin/qemu-loongarch64-static "$ROOTFS/usr/bin/"
# chroot "$ROOTFS" /usr/bin/qemu-loongarch64-static /bin/sh -c \
#     '/debootstrap/debootstrap --second-stage'

echo "debootstrap first stage complete; second stage is a separate, reviewed M1 step."
