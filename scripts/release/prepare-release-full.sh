#!/usr/bin/env bash
# Prepare the full-systemd release image rootfs for the final ISO:
#   - signed APT repository + archive keyring + signed-by sources
#   - packaged kernel under /boot for installation to the target
#   - clean installer/finalizer payload (no QA verify test service)
#   - target ESP image and partition/format tools for the installer
# The source is the T63 sanitized release rootfs; a new release output tree
# (default data/processed/release-final) is created and never overwritten.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export RELEASE_OUT_BASE="${RELEASE_OUT_BASE:-$REPO/data/processed/release-final}"
. "$REPO/scripts/release/release-profile.env"
. "$REPO/scripts/bootstrap/m4-env.sh"
export MTOOLS_SKIP_CHECK="${MTOOLS_SKIP_CHECK:-1}"

SRC_ROOTFS="${SRC_ROOTFS:-$REPO/data/processed/release/ubuntu-24.04-live-server-loong64/rootfs}"
T62_REPO="${T62_REPO:-$REPO/data/processed/ubuntu-noble-loong64-apt-repo}"
B2_ROOTFS="${B2_ROOTFS:-$REPO/data/processed/m4-live/rootfs}"
PAYLOAD="$REPO/scripts/release/payload"
TEMPLATES="$REPO/scripts/release/templates"
[ -d "$SRC_ROOTFS" ] || { echo "ERROR: source release rootfs missing: $SRC_ROOTFS" >&2; exit 1; }
[ -d "$T62_REPO/repo/dists/noble" ] || { echo "ERROR: signed repo missing: $T62_REPO" >&2; exit 1; }
[ -f "$T62_REPO/ubuntu-noble-loong64-archive-keyring.gpg" ] || { echo "ERROR: archive keyring missing" >&2; exit 1; }
[ -d "$B2_ROOTFS/usr/sbin" ] || { echo "ERROR: tool payload source missing: $B2_ROOTFS" >&2; exit 1; }
if [ -e "$RELEASE_ROOTFS" ]; then
    echo "ERROR: release rootfs already exists (refusing to overwrite): $RELEASE_ROOTFS" >&2
    exit 1
fi

echo "# Full-systemd release rootfs preparation"
echo "source_rootfs=$SRC_ROOTFS"
echo "release_rootfs=$RELEASE_ROOTFS"
echo "release_name=$RELEASE_NAME"
echo "t62_repo=$T62_REPO"
echo
mkdir -p "$RELEASE_DIR" "$(dirname "$RELEASE_ROOTFS")"
cp -a "$SRC_ROOTFS" "$RELEASE_ROOTFS"
R="$RELEASE_ROOTFS"
INST="$R/usr/lib/ubuntu-installer"
mkdir -p "$INST/bin" "$INST/lib" "$INST/templates"

# Final media must not carry QA-only verification test-service payloads.
# Remove any such files inherited from the source rootfs (attempt 4 had the
# hidden verify service/timer/script under the installer payload directory).
rm -f "$INST/verify.service" "$INST/verify.timer" "$INST/verify-service.sh"
rm -rf "$R/usr/lib/ubuntu-verify"
rm -f "$R/etc/systemd/system/ubuntu-release-verify.service" \
      "$R/etc/systemd/system/ubuntu-release-verify.timer" \
      "$R/etc/systemd/system/multi-user.target.wants/ubuntu-release-verify.service" \
      "$R/etc/systemd/system/timers.target.wants/ubuntu-release-verify.timer"

# --- APT: signed repository copy, keyring, signed-by source -------------------
echo "## APT source"
mkdir -p "$R/var/lib/ubuntu-apt"
rm -rf "$R/var/lib/ubuntu-apt/repo"
cp -a "$T62_REPO/repo" "$R/var/lib/ubuntu-apt/repo"
install -m 0644 "$T62_REPO/ubuntu-noble-loong64-archive-keyring.gpg" \
    "$R/usr/share/keyrings/ubuntu-noble-loong64-archive-keyring.gpg"
mkdir -p "$R/etc/apt/sources.list.d"
rm -f "$R/etc/apt/sources.list.d/ubuntu.sources"
APT_URI="file:///var/lib/ubuntu-apt/repo" \
APT_SIGNED_BY="/usr/share/keyrings/ubuntu-noble-loong64-archive-keyring.gpg" \
    python3 "$REPO/scripts/release/render-template.py" \
    "$TEMPLATES/ubuntu-offline.sources.in" > "$R/etc/apt/sources.list.d/ubuntu.sources"
grep -q '^Signed-By: /usr/share/keyrings/ubuntu-noble-loong64-archive-keyring.gpg$' \
    "$R/etc/apt/sources.list.d/ubuntu.sources"
if grep -q 'trusted=yes' "$R/etc/apt/sources.list.d/ubuntu.sources"; then
    echo "ERROR: APT source must not use trusted=yes" >&2; exit 1
fi
echo "apt_source_uri=file:///var/lib/ubuntu-apt/repo"
echo "apt_signed_by=/usr/share/keyrings/ubuntu-noble-loong64-archive-keyring.gpg"
echo "RELEASE_APT_SOURCE_OK"

# --- kernel for installation to target ---------------------------------------
install -m 0644 "$RELEASE_KERNEL" "$R/boot/$KERNEL_NAME"
echo "kernel_in_rootfs=$KERNEL_NAME"

# --- installer payload -------------------------------------------------------
install -m 0755 "$PAYLOAD/ubuntu-installer.sh" "$INST/ubuntu-installer.sh"
install -m 0755 "$PAYLOAD/finalize-installed-root.sh" "$INST/finalize-installed-root.sh"
install -m 0644 "$PAYLOAD/ubuntu-installer.service" "$R/usr/lib/systemd/system/ubuntu-installer.service"
mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
ln -sfn /usr/lib/systemd/system/ubuntu-installer.service \
    "$R/etc/systemd/system/multi-user.target.wants/ubuntu-installer.service"
for t in os-release.in issue.in issue.net.in hosts.in grub-installed.cfg.in; do
    install -m 0644 "$TEMPLATES/$t" "$INST/templates/$t"
done
python3 "$REPO/scripts/release/render-template.py" "$TEMPLATES/branding.env.in" \
    > "$INST/branding.env"

# --- target ESP image --------------------------------------------------------
echo "## target ESP"
TARGET_ESP_OUT="$RELEASE_DIR/${RELEASE_NAME}-target-esp.img" \
    "$REPO/scripts/release/build-target-esp.sh" > "$RELEASE_DIR/target-esp-build.log"
install -m 0644 "$RELEASE_DIR/${RELEASE_NAME}-target-esp.img" "$INST/target-esp.img"
tail -5 "$RELEASE_DIR/target-esp-build.log"

# --- partition/format tools carried only by the live installer ---------------
echo "## installer tools"
install -m 0755 "$B2_ROOTFS/usr/sbin/sfdisk" "$INST/bin/sfdisk"
install -m 0755 "$B2_ROOTFS/usr/sbin/mke2fs" "$INST/bin/mke2fs"
cp -a "$B2_ROOTFS/usr/sbin/mkfs.ext4" "$INST/bin/mkfs.ext4"
install -m 0644 "$B2_ROOTFS/etc/mke2fs.conf" "$INST/mke2fs.conf"
find "$B2_ROOTFS" -xdev \( \
    -name 'libfdisk.so*' -o -name 'libsmartcols.so*' -o -name 'libtinfo.so*' \
    -o -name 'libreadline.so*' -o -name 'libext2fs.so*' -o -name 'libcom_err.so*' \
    -o -name 'libblkid.so*' -o -name 'libuuid.so*' -o -name 'libe2p.so*' \
    \) -exec cp -a {} "$INST/lib/" \;
echo "installer_tool_files=$(find "$INST/bin" "$INST/lib" -type f -o -type l | wc -l)"
[ -x "$INST/bin/sfdisk" ] && [ -x "$INST/bin/mke2fs" ] && [ -e "$INST/bin/mkfs.ext4" ]

# --- optional verification flag medium (test-only, outside rootfs) ------------
mkdir -p "$RELEASE_DIR/test"
FLAG_IMG="$RELEASE_DIR/test/ubuntu-autoinstall-flag.img"
rm -f "$FLAG_IMG"
mkfs.fat --invariant -i 0x55425547 -C -F 12 -n UBUNTU_AUTO "$FLAG_IMG" 2048 >/dev/null
echo "test_flag_image=$FLAG_IMG"

echo
echo "## branding validation"
"$REPO/scripts/release/check-release-branding.sh" --rootfs "$R"
echo "release_dpkg_packages=$(grep -c '^Package:' "$R/var/lib/dpkg/status")"
echo "RELEASE_FULL_ROOTFS_READY=$R"
