#!/usr/bin/env bash
# Build a sanitized release rootfs from a full-systemd source rootfs.
#
# The source rootfs is copied byte-for-byte into a NEW release directory first;
# the source is never modified.  Internal verification services, manifests,
# expected-package tables, milestone init scripts, and fixed machine-id are
# removed from the copy, and release branding files are rendered from templates.
#
# Usage: prepare-release-rootfs.sh
# Env:   SOURCE_ROOTFS (default T60 full systemd rootfs), RELEASE_* overrides.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$REPO/scripts/release/release-profile.env"
. "$REPO/scripts/release/forbidden-patterns.sh"

[ -d "$SOURCE_ROOTFS" ] || { echo "ERROR: source rootfs not found: $SOURCE_ROOTFS" >&2; exit 1; }
if [ -e "$RELEASE_ROOTFS" ]; then
    echo "ERROR: release rootfs already exists (refusing to overwrite): $RELEASE_ROOTFS" >&2
    exit 1
fi

echo "# T63 release rootfs preparation (internal build)"
echo "source_rootfs=$SOURCE_ROOTFS"
echo "release_rootfs=$RELEASE_ROOTFS"
echo "release_name=$RELEASE_NAME"
echo "release_hostname=$RELEASE_HOSTNAME"
echo "ubuntu_version=$UBUNTU_VERSION"
echo

mkdir -p "$RELEASE_DIR" "$(dirname "$RELEASE_ROOTFS")"
cp -a "$SOURCE_ROOTFS" "$RELEASE_ROOTFS"
echo "copied source rootfs to release staging"

R="$RELEASE_ROOTFS"
remove_path() {
    local p="$1"
    if [ -e "$p" ] || [ -L "$p" ]; then
        rm -rf -- "$p"
        echo "removed ${p#$R}"
    fi
}

echo
echo "## remove internal verification/manifests and prototype payloads"
for rel in \
    m2-apt-verify.sh \
    etc/m2-systemd-uefi-t60-expected.tsv \
    etc/m2-systemd-dpkg-install-manifest.csv \
    etc/m2-apt-expected.tsv \
    etc/m2-apt-install-manifest.csv \
    etc/w3-bootstrap-inputs.txt \
    etc/systemd/system/m2-systemd-uefi-t60-smoke.service \
    etc/systemd/system/multi-user.target.wants/m2-systemd-uefi-t60-smoke.service \
    usr/lib/tmpfiles.d/m2-systemd-dpkg.conf \
    usr/local/sbin/m2-systemd-uefi-t60-smoke.sh \
    m2-t60-debs \
    usr/bin/qemu-loongarch64-static \
    m4 \
    etc/m4-live-release \
    etc/m4-installed-by; do
    remove_path "$R/$rel"
done

# Remove any remaining milestone-named files in the runtime-visible locations
# (including prototype m4 init/installer copies and smoke units/symlinks).
find "$R/etc" -maxdepth 1 \( -name 'm2-*' -o -name 'm4-*' -o -name 'w3-*' \) -print -delete 2>/dev/null || true
find "$R" -maxdepth 1 -name 'm2-*' -print -delete 2>/dev/null || true
find "$R/usr/local/sbin" -maxdepth 1 -name 'm2-*' -print -delete 2>/dev/null || true
find "$R/usr/lib/tmpfiles.d" -maxdepth 1 -name 'm2-*' -print -delete 2>/dev/null || true
find "$R/etc/systemd/system" -maxdepth 2 \( -name 'm2-*' -o -name 'm4-*' \) -print -delete 2>/dev/null || true
for d in "$R/sbin" "$R/usr/sbin" "$R/usr/bin"; do
    find "$d" -maxdepth 1 -name 'm4-*' -print -delete 2>/dev/null || true
done

echo
echo "## render release branding files"
render() {
    local template="$1" out="$2"
    python3 "$REPO/scripts/release/render-template.py" \
        "$REPO/scripts/release/templates/$template" > "$out.tmp"
    mv "$out.tmp" "$out"
}

printf '%s\n' "$RELEASE_HOSTNAME" > "$R/etc/hostname"
render hosts.in "$R/etc/hosts"
render issue.in "$R/etc/issue"
render issue.net.in "$R/etc/issue.net"

# Ubuntu's /etc/os-release is normally a symlink to ../usr/lib/os-release.
render os-release.in "$R/usr/lib/os-release"
if [ -L "$R/etc/os-release" ]; then
    echo "kept /etc/os-release symlink: $(readlink "$R/etc/os-release")"
else
    render os-release.in "$R/etc/os-release"
fi

# Images must not ship a fixed machine-id (or dbus copy).
rm -f "$R/etc/machine-id"
: > "$R/etc/machine-id"
chmod 0444 "$R/etc/machine-id"
if [ -f "$R/var/lib/dbus/machine-id" ] && [ ! -L "$R/var/lib/dbus/machine-id" ]; then
    : > "$R/var/lib/dbus/machine-id"
    chmod 0444 "$R/var/lib/dbus/machine-id"
fi
rm -f "$R/var/lib/systemd/random-seed"

if [ -n "$APT_URI" ]; then
    mkdir -p "$R/etc/apt/sources.list.d"
    render ubuntu.sources.in "$R/etc/apt/sources.list.d/ubuntu.sources"
    echo "rendered /etc/apt/sources.list.d/ubuntu.sources (APT_URI=$APT_URI)"
else
    echo "APT_URI is empty; /etc/apt/sources.list.d/ubuntu.sources left unset (final APT source URI/keyring is a packaging placeholder)"
fi

pkg_count="$(grep -c '^Package:' "$R/var/lib/dpkg/status" 2>/dev/null || true)"
echo "release_dpkg_packages=$pkg_count"
[ -e "$R/sbin/init" ] && echo "release_sbin_init=$(readlink -f "$R/sbin/init" 2>/dev/null || echo present)"
[ -e "$R/init" ] && echo "release_init=$(readlink "$R/init" 2>/dev/null || echo present)"

echo
echo "## branding verification"
if ! "$REPO/scripts/release/check-release-branding.sh" --rootfs "$R"; then
    echo "ERROR: release rootfs branding check failed; staging kept for inspection: $R" >&2
    exit 1
fi

echo
echo "RELEASE_ROOTFS_PREPARED=$R"
echo "RELEASE_ROOTFS_PREPARE_OK"
