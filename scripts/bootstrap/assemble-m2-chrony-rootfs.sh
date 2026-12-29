#!/usr/bin/env bash
# Assemble a dedicated M2 chrony staging rootfs by copying the W3 runtime
# rootfs and extracting chrony plus its prebuilt runtime libraries.
#
# This never modifies data/processed/rootfs-w3-boot (the M1 evidence rootfs);
# the output is a separate staging directory.  No maintainer scripts are run
# and no dpkg database is populated.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
W2="$REPO/data/processed/w2-build"
W3="$REPO/data/processed/w3-build"
LIBSECCOMP="$REPO/data/processed/libseccomp-build"
BASE_ROOTFS="${BASE_ROOTFS:-$REPO/data/processed/rootfs-w3-boot}"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-w3-m2}"
LOG="${M2_CHRONY_ROOTFS_LOG:-$REPO/reports/work/m2-chrony-rootfs.log}"

case "$ROOTFS" in
  "$REPO"/*) ;;
  *) echo "refusing to remove rootfs outside the repository: $ROOTFS" >&2; exit 2 ;;
esac
[ -d "$BASE_ROOTFS" ] || { echo "missing base rootfs: $BASE_ROOTFS" >&2; exit 2; }
[ -x "$BASE_ROOTFS/usr/bin/dash" ] || { echo "base rootfs is not a W3 runtime rootfs: $BASE_ROOTFS" >&2; exit 2; }

mkdir -p "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1
echo "# M2 chrony rootfs assembly"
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

# chrony itself.
add_deb "$W3/chrony/chrony_*.deb"

# Direct and transitive runtime libraries for chronyd/chronyc, all built in
# the W3/W2/libseccomp work (no cross runtime packages are added here).
add_deb "$W3/gnutls28/libgnutls30t64_*.deb"
add_deb "$W3/gnutls28/libgnutls-dane0t64_*.deb"
add_deb "$W3/nettle/libnettle8t64_*.deb"
add_deb "$W3/nettle/libhogweed6t64_*.deb"
add_deb "$W3/libunistring/libunistring5_*.deb"
add_deb "$W3/libidn2/libidn2-0_*.deb"
add_deb "$W3/libtasn1-6/libtasn1-6_*.deb"
add_deb "$W3/p11-kit/libp11-kit0_*.deb"
add_deb "$W3/unbound/libunbound8_*.deb"
add_deb "$W3/libffi/libffi8_*.deb"
add_deb "$W2/target-libs/gmp/libgmp10_*.deb"
add_deb "$W3/libedit/libedit2_*.deb"
add_deb "$W3/libcap2/libcap2_*.deb"
add_deb "$W3/libcap2/libcap2-bin_*.deb"
add_deb "$LIBSECCOMP/libseccomp2_*.deb"
add_deb "$W3/libbsd/libbsd0_*.deb"
add_deb "$W3/libmd/libmd0_*.deb"
add_deb "$W3/xxhash/libxxhash0_*.deb"
add_deb "$W3/libevent/libevent-2.1-7t64_*.deb"
add_deb "$W3/openssl/libssl3t64_*.deb"
add_deb "$W3/libzstd/libzstd1_*.deb"
add_deb "$W2/target-libs/zlib/zlib1g_*.deb"
add_deb "$W3/lz4/liblz4-1_*.deb"
add_deb "$W3/xz-utils/liblzma5_*.deb"
add_deb "$W3/bzip2/libbz2-1.0_*.deb"

# Chrony runtime helper packages (arch:all helpers built from Noble source in
# this work, plus iproute2 and its libmnl0/libdb5.3t64 runtime libraries).
# Dependencies that are not built yet (perl-base, passwd, debconf,
# sensible-utils) are intentionally not satisfied here; see the closure
# manifest in reports/work/m2-chrony-runtime-report.md.
add_deb "$W3/adduser/adduser_*.deb"
add_deb "$W3/ucf/ucf_*.deb"
add_deb "$W3/init-system-helpers/init-system-helpers_*.deb"
add_deb "$W3/tzdata/tzdata_*.deb"
add_deb "$W3/tzdata/tzdata-legacy_*.deb"
add_deb "$W3/iproute2/iproute2_*.deb"
add_deb "$W3/libmnl/libmnl0_*.deb"
add_deb "$W3/db5.3/libdb5.3t64_*.deb"

if [ "${#MISSING[@]}" -ne 0 ]; then
  echo "ERROR: missing required packages:" >&2
  printf '  %s\n' "${MISSING[@]}" >&2
  exit 1
fi

echo "## copy base runtime rootfs"
rm -rf -- "$ROOTFS"
cp -a "$BASE_ROOTFS" "$ROOTFS"
rm -f -- "$ROOTFS/init"
echo "copied: $BASE_ROOTFS -> $ROOTFS"
echo

echo "## extract chrony runtime packages"
: > "$ROOTFS/etc/m2-chrony-staging-packages.txt"
{
  echo "# M2 chrony staging rootfs packages (extracted with dpkg-deb -x; no dpkg database)"
  echo "# base: $BASE_ROOTFS"
} >> "$ROOTFS/etc/m2-chrony-staging-packages.txt"
# Some Ubuntu binary packages (e.g. iproute2) still carry top-level ./bin/
# and ./sbin/ directory entries.  dpkg-deb -x on a merged-/usr rootfs would
# replace the /bin -> usr/bin and /sbin -> usr/sbin symlinks with real
# directories, losing /bin/sh.  Merge those directories back into /usr and
# restore the symlinks (real dpkg handles merged-/usr itself).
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
  echo "$pkg $ver $arch $(sha256sum "$deb" | cut -d' ' -f1)" >> "$ROOTFS/etc/m2-chrony-staging-packages.txt"
done
echo

# Runtime directories that the chrony package postinst would normally create
# or own, needed because maintainer scripts are not run here.
mkdir -p "$ROOTFS/run/chrony" "$ROOTFS/var/lib/chrony" "$ROOTFS/var/log/chrony" "$ROOTFS/etc/chrony"
# chronyd requires its command-socket directory to have no permissions outside
# 0770 (otherwise it disables the command socket and exits with "Nothing to do").
chmod 770 "$ROOTFS/run/chrony"
chmod 750 "$ROOTFS/var/lib/chrony" "$ROOTFS/var/log/chrony"

echo "## staging rootfs package list"
cat "$ROOTFS/etc/m2-chrony-staging-packages.txt"
echo
echo "rootfs size: $(du -sh "$ROOTFS" | cut -f1)"
echo "rootfs path: $ROOTFS"
echo "NOTE: base rootfs-w3-boot was read only; no maintainer scripts or dpkg database were populated."
echo "DONE"
