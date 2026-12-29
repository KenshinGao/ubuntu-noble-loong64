#!/usr/bin/env bash
# Assemble the M2 closure staging rootfs: copy the validated chrony staging
# rootfs (rootfs-w3-m2, read-only base) and overlay the closure helper
# packages built in T41 (shadow/passwd, PAM/audit runtime, perl-base,
# debconf, sensible-utils, sysvinit-utils).  Never modifies rootfs-w3-boot,
# rootfs-w3-m2, w3-initramfs or m2-chrony-initramfs.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
W3="$REPO/data/processed/w3-build"
BASE_ROOTFS="${BASE_ROOTFS:-$REPO/data/processed/rootfs-w3-m2}"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-w3-m2-closure}"
LOG="${M2_CLOSURE_ROOTFS_LOG:-$REPO/reports/work/m2-closure-rootfs.log}"

case "$ROOTFS" in
  "$REPO"/*) ;;
  *) echo "refusing to remove rootfs outside the repository: $ROOTFS" >&2; exit 2 ;;
esac
[ -x "$BASE_ROOTFS/usr/sbin/chronyd" ] || { echo "missing base rootfs: $BASE_ROOTFS" >&2; exit 2; }

mkdir -p "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1
echo "# M2 closure rootfs assembly"
echo "date: $(date -Is)"
echo "base_rootfs: $BASE_ROOTFS"
echo "rootfs: $ROOTFS"
echo

DEBS=()
MISSING=()
add_deb() {
  local pattern="$1" found=0 f
  for f in $pattern; do
    if [ -f "$f" ]; then
      DEBS+=("$f")
      found=1
    fi
  done
  if [ "$found" = 0 ]; then
    echo "MISSING: $pattern" >&2
    MISSING+=("$pattern")
  fi
}

# T41 closure helpers and their immediate runtime dependencies (all built
# from Ubuntu Noble source in this W3 tree).  tzdata/tzdata-legacy/ucf/
# adduser/init-system-helpers/iproute2 and their libs already live in the
# base rootfs-w3-m2.
add_deb "$W3/shadow/passwd_4.13+dfsg1-4ubuntu3.4_loong64.deb"
add_deb "$W3/pam/libpam0g_1.5.3-5ubuntu5.7_loong64.deb"
add_deb "$W3/pam/libpam-modules_1.5.3-5ubuntu5.7_loong64.deb"
add_deb "$W3/pam/libpam-modules-bin_1.5.3-5ubuntu5.7_loong64.deb"
add_deb "$W3/audit/libaudit1_3.1.2-2.1ubuntu0.1_loong64.deb"
add_deb "$W3/audit/libaudit-common_3.1.2-2.1ubuntu0.1_all.deb"
add_deb "$W3/libcap-ng/libcap-ng0_0.8.4-2build2_loong64.deb"
add_deb "$W3/perl/perl-base_5.38.2-3.2ubuntu0.9_loong64.deb"
add_deb "$W3/debconf/debconf_1.5.86ubuntu1_all.deb"
add_deb "$W3/sensible-utils/sensible-utils_0.0.22_all.deb"
add_deb "$W3/sysvinit/sysvinit-utils_3.08-6ubuntu3_loong64.deb"

if [ "${#MISSING[@]}" -ne 0 ]; then
  echo "ERROR: missing required packages:" >&2
  printf '  %s\n' "${MISSING[@]}" >&2
  exit 1
fi

echo "## copy chrony staging rootfs"
rm -rf -- "$ROOTFS"
cp -a "$BASE_ROOTFS" "$ROOTFS"
echo "copied: $BASE_ROOTFS -> $ROOTFS"
echo

fix_merged_usr() {
  local d
  for d in bin sbin lib lib64; do
    if [ -d "$ROOTFS/$d" ] && [ ! -L "$ROOTFS/$d" ]; then
      echo "merged-usr fix: merging $d/ into usr/$d and restoring symlink"
      mkdir -p "$ROOTFS/usr/$d"
      cp -a "$ROOTFS/$d/." "$ROOTFS/usr/$d/"
      rm -rf -- "$ROOTFS/$d"
      ln -s "usr/$d" "$ROOTFS/$d"
    fi
  done
}

echo "## extract T41 closure packages"
: > "$ROOTFS/etc/m2-closure-staging-packages.txt"
{
  echo "# M2 closure staging rootfs packages (dpkg-deb -x; no dpkg database)"
  echo "# base: $BASE_ROOTFS"
} >> "$ROOTFS/etc/m2-closure-staging-packages.txt"
for deb in "${DEBS[@]}"; do
  pkg="$(dpkg-deb -f "$deb" Package)"
  ver="$(dpkg-deb -f "$deb" Version)"
  arch="$(dpkg-deb -f "$deb" Architecture)"
  if [ "$arch" != "loong64" ] && [ "$arch" != "all" ]; then
    echo "ERROR: unexpected architecture $arch for $deb" >&2
    exit 2
  fi
  dpkg-deb -x "$deb" "$ROOTFS"
  fix_merged_usr
  echo "extract: $pkg $ver ($arch) $(basename "$deb")"
  echo "$pkg $ver $arch $(sha256sum "$deb" | cut -d' ' -f1)" >> "$ROOTFS/etc/m2-closure-staging-packages.txt"
done
echo

# The base rootfs-w3-m2 /run/chrony is already 0770; make sure overlay copy
# preserved it and keep the other chrony runtime dirs.
chmod 770 "$ROOTFS/run/chrony" 2>/dev/null || true
chmod 750 "$ROOTFS/var/lib/chrony" "$ROOTFS/var/log/chrony" 2>/dev/null || true

echo "## closure rootfs package list"
cat "$ROOTFS/etc/m2-closure-staging-packages.txt"
echo
echo "rootfs size: $(du -sh "$ROOTFS" | cut -f1)"
echo "rootfs path: $ROOTFS"
echo "DONE"
