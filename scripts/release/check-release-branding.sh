#!/usr/bin/env bash
# Release branding/string check for a prepared rootfs and/or rendered configs.
# Usage: check-release-branding.sh [--rootfs DIR] [--file FILE]...
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$REPO/scripts/release/release-profile.env"
. "$REPO/scripts/release/forbidden-patterns.sh"

ROOTFS=""
FILES=()
while [ $# -gt 0 ]; do
    case "$1" in
        --rootfs) ROOTFS="$2"; shift 2 ;;
        --file) FILES+=("$2"); shift 2 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done
[ -n "$ROOTFS" ] || [ "${#FILES[@]}" -gt 0 ] || { echo "usage: $0 [--rootfs DIR] [--file FILE]..." >&2; exit 2; }

fail=0
bad() { printf 'BRANDING_CHECK_FAIL: %s\n' "$*"; fail=$((fail + 1)); }

if [ -n "$ROOTFS" ]; then
    [ -d "$ROOTFS" ] || { echo "ERROR: rootfs not found: $ROOTFS" >&2; exit 1; }

    # 1) Explicit project/internal tokens in the whole rootfs (these tokens
    # do not occur in stock Ubuntu package data).
    hits="$(grep -rInE --exclude-dir=proc --exclude-dir=sys --exclude-dir=dev \
        "$RELEASE_INTERNAL_RE" "$ROOTFS" 2>/dev/null || true)"
    if [ -n "$hits" ]; then
        bad "internal-only project token found in rootfs:"
        printf '%s\n' "$hits" | head -80
    else
        echo "ROOTFS_INTERNAL_TOKEN_CHECK=clean"
    fi

    # 2) Generic M1-M4/B2/Txx IDs in release-authored runtime/config paths.
    # Do not scan package payload (e.g. DEP17 M4 comments, Unicode B2 tables,
    # udev ThinkPad T60/T61 model names are legitimate Ubuntu content).
    task_hits=""
    for scan in "$ROOTFS/etc" "$ROOTFS/boot" "$ROOTFS/usr/local" \
                "$ROOTFS/usr/lib/systemd" "$ROOTFS/usr/lib/tmpfiles.d" "$ROOTFS/opt"; do
        [ -d "$scan" ] || continue
        h="$(grep -rInE "$RELEASE_TASK_RE" "$scan" 2>/dev/null || true)"
        [ -n "$h" ] && task_hits="$task_hits$h"$'\n'
    done
    if [ -n "$task_hits" ]; then
        bad "milestone/task ID found in release-authored rootfs paths:"
        printf '%s' "$task_hits" | head -80
    else
        echo "ROOTFS_TASK_ID_CHECK=clean"
    fi

    # 2) Internal filenames in the rootfs.
    names="$(find "$ROOTFS" \( -name 'm2-*' -o -name 'm4-*' -o -iname '*t60*' -o -iname '*t61*' \
        -o -iname '*t63*' -o -iname '*smoke*' -o -name 'w3-*' \) -print 2>/dev/null || true)"
    if [ -n "$names" ]; then
        bad "internal filename found in rootfs:"
        printf '%s\n' "$names" | head -80
    else
        echo "ROOTFS_FILENAME_CHECK=clean"
    fi

    # 3) Required release branding state.
    host="$(cat "$ROOTFS/etc/hostname" 2>/dev/null | tr -d '\r\n')"
    if [ "$host" = "$RELEASE_HOSTNAME" ]; then
        echo "ROOTFS_HOSTNAME=$host"
    else
        bad "hostname expected '$RELEASE_HOSTNAME' got '$host'"
    fi
    if grep -Eq "^127\\.0\\.1\\.1[[:space:]]+${RELEASE_HOSTNAME}$" "$ROOTFS/etc/hosts" 2>/dev/null; then
        echo "ROOTFS_HOSTS=ok"
    else
        bad "/etc/hosts missing 127.0.1.1 $RELEASE_HOSTNAME"
    fi
    if grep -Fq "PRETTY_NAME=\"Ubuntu $UBUNTU_VERSION $UBUNTU_LTS\"" "$ROOTFS/etc/os-release" 2>/dev/null \
       && grep -Fq "VERSION_ID=\"$UBUNTU_VERSION\"" "$ROOTFS/etc/os-release" 2>/dev/null; then
        echo "ROOTFS_OS_RELEASE=ok"
    else
        bad "/etc/os-release does not contain Ubuntu $UBUNTU_VERSION $UBUNTU_LTS"
    fi
    if [ ! -s "$ROOTFS/etc/machine-id" ]; then
        echo "ROOTFS_MACHINE_ID=empty"
    else
        bad "/etc/machine-id is not empty"
    fi

    # 4) Known internal paths must not exist.
    for rel in \
        etc/m2-systemd-uefi-t60-expected.tsv \
        etc/m2-systemd-dpkg-install-manifest.csv \
        etc/m2-apt-expected.tsv \
        etc/m2-apt-install-manifest.csv \
        etc/w3-bootstrap-inputs.txt \
        etc/systemd/system/m2-systemd-uefi-t60-smoke.service \
        etc/systemd/system/multi-user.target.wants/m2-systemd-uefi-t60-smoke.service \
        usr/lib/tmpfiles.d/m2-systemd-dpkg.conf \
        usr/local/sbin/m2-systemd-uefi-t60-smoke.sh \
        m2-apt-verify.sh etc/m4-live-release etc/m4-installed-by; do
        [ ! -e "$ROOTFS/$rel" ] || bad "internal path still present: /$rel"
    done
    if [ -d "$ROOTFS/m4" ] || [ -d "$ROOTFS/m2-t60-debs" ]; then
        bad "internal payload directory still present (/m4 or /m2-t60-debs)"
    fi
    for f in "$ROOTFS"/sbin/m4-* "$ROOTFS"/usr/sbin/m4-*; do
        [ ! -e "$f" ] || bad "prototype init/installer still present: $f"
    done
fi

if [ "${#FILES[@]}" -gt 0 ]; then
    for file in "${FILES[@]}"; do
        [ -f "$file" ] || { bad "missing config file: $file"; continue; }
        if grep -nE "$RELEASE_FORBIDDEN_RE" "$file" >/tmp/release-branding-hits.$$ 2>/dev/null; then
            bad "internal-only token in $file:"
            cat /tmp/release-branding-hits.$$
        else
            echo "CONFIG_TOKEN_CHECK=clean $file"
        fi
        rm -f /tmp/release-branding-hits.$$
    done
fi

if [ "$fail" -ne 0 ]; then
    echo "RELEASE_BRANDING_CHECK_FAIL count=$fail"
    exit 1
fi
echo "RELEASE_BRANDING_CHECK_OK"
