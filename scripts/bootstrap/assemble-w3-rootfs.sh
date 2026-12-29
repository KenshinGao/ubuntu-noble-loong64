#!/usr/bin/env bash
# Assemble the W3 minimal Noble loong64 rootfs from cross-built W2/W3 packages.
#
# This is a bootstrap rootfs for QEMU and early bring-up, not a final installer
# image.  It extracts packages with dpkg-deb -x; it does not run maintainer
# scripts or populate a dpkg database yet.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
W2="$REPO/data/processed/w2-build"
W3="$REPO/data/processed/w3-build"
KERNEL="$REPO/data/processed/kernel-build"
RUNTIME_CROSS="$REPO/data/raw/w3/runtime-cross"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-w3}"
WITH_GCC="${WITH_GCC:-1}"
LOG="${ROOTFS_LOG:-$REPO/reports/work/w3-rootfs-assemble.log}"

for arg in "$@"; do
  case "$arg" in
    --with-gcc) WITH_GCC=1 ;;
    --runtime-only) WITH_GCC=0 ;;
    *) echo "unknown argument: $arg" >&2; exit 2 ;;
  esac
done

case "$ROOTFS" in
  "$REPO"/*) ;;
  *) echo "refusing to remove rootfs outside the repository: $ROOTFS" >&2; exit 2 ;;
esac
[ -n "$ROOTFS" ] || { echo "ROOTFS must not be empty" >&2; exit 2; }

mkdir -p "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1
echo "# W3 rootfs assembly"
echo "date: $(date -Is)"
echo "rootfs: $ROOTFS"
echo "with_gcc: $WITH_GCC"
echo

rm -rf -- "$ROOTFS"
mkdir -p "$ROOTFS"
shopt -s nullglob
MISSING=()

extract() {
  local pattern="$1" found=0 f
  for f in $pattern; do
    if [ -f "$f" ]; then
      dpkg-deb -x "$f" "$ROOTFS"
      echo "extract: $(basename "$f")"
      found=1
    fi
  done
  if [ "$found" = 0 ]; then
    echo "MISSING: $pattern" >&2
    MISSING+=("$pattern")
  fi
}

# base-files first: it supplies the merged-/usr symlinks.
extract "$W3/base-files/base-files_*.deb"

# Required W3 runtime packages.
for pattern in \
  "$W3/base-passwd/base-passwd_*.deb" \
  "$W3/dash/dash_*.deb" \
  "$W3/bash/bash_*.deb" \
  "$W3/coreutils/coreutils_*.deb" \
  "$W3/dpkg/dpkg_*.deb" \
  "$W3/diffutils/diffutils_*.deb" \
  "$W3/findutils/findutils_*.deb" \
  "$W3/debianutils/debianutils_*.deb" \
  "$W3/hostname/hostname_*.deb" \
  "$W3/mawk/mawk_*.deb" \
  "$W3/grep/grep_*.deb" \
  "$W3/gzip/gzip_*.deb" \
  "$W3/sed/sed_*.deb" \
  "$W3/tar/tar_*.deb" \
  "$W3/ncurses/ncurses-base_*.deb" \
  "$W3/ncurses/ncurses-bin_*.deb" \
  "$W3/ncurses/libtinfo6_*.deb" \
  "$W3/ncurses/libncursesw6_*.deb" \
  "$W3/ncurses/libncurses6_*.deb" \
  "$W3/acl/libacl1_*.deb" \
  "$W3/attr/libattr1_*.deb" \
  "$W3/bzip2/libbz2-1.0_*.deb" \
  "$W3/bzip2/bzip2_*.deb" \
  "$W3/attr/attr_*.deb" \
  "$W3/acl/acl_*.deb" \
  "$W3/libcap2/libcap2_*.deb" \
  "$W3/libcap2/libcap2-bin_*.deb" \
  "$W3/libxcrypt/libcrypt1_*.deb" \
  "$W3/libmd/libmd0_*.deb" \
  "$W3/libselinux/libselinux1_*.deb" \
  "$W3/libsepol/libsepol2_*.deb" \
  "$W3/libzstd/libzstd1_*.deb" \
  "$W3/pcre2/libpcre2-8-0_*.deb" \
  "$W3/xz-utils/liblzma5_*.deb" \
  "$W3/xz-utils/xz-utils_*.deb" \
  "$W2/glibc-stage2/libc6_*.deb" \
  "$W2/glibc-stage2/libc-bin_*.deb" \
  "$W2/target-libs/gmp/libgmp10_*.deb" \
  "$W2/target-libs/mpfr4/libmpfr6_*.deb" \
  "$W2/target-libs/mpclib3/libmpc3_*.deb" \
  "$W2/target-libs/isl/libisl23_*.deb" \
  "$W2/target-libs/zlib/zlib1g_*.deb"
do
  extract "$pattern"
done

if [ "$WITH_GCC" = 1 ]; then
  for pattern in \
    "$W2/glibc-stage2/libc6-dev_*.deb" \
    "$W2/glibc-stage2/libc-dev-bin_*.deb" \
    "$KERNEL/main-linux-m1/linux-libc-dev_*.deb" \
    "$W2/gcc-13/gcc-13-base_*.deb" \
    "$W2/gcc-13/gcc-13_*.deb" \
    "$W2/gcc-13/cpp-13_*.deb" \
    "$W2/gcc-13/gcc-13-loongarch64-linux-gnu_*.deb" \
    "$W2/gcc-13/cpp-13-loongarch64-linux-gnu_*.deb" \
    "$W2/gcc-13/libgcc-13-dev_*.deb" \
    "$W2/gcc-13/libstdc++-13-dev_*.deb" \
    "$W2/binutils/binutils_*.deb" \
    "$W2/binutils/binutils-loongarch64-linux-gnu_*.deb" \
    "$W2/binutils/binutils-common_*.deb" \
    "$W2/binutils/libbinutils_*.deb" \
    "$W2/binutils/libctf0_*.deb" \
    "$W2/binutils/libctf-nobfd0_*.deb" \
    "$W2/binutils/libsframe1_*.deb"
  do
    extract "$pattern"
  done
fi

if [ "${#MISSING[@]}" -ne 0 ]; then
  echo "ERROR: missing required packages:" >&2
  printf '  %s\n' "${MISSING[@]}" >&2
  exit 1
fi

# Ubuntu cross runtime packages are bootstrap inputs; install their target
# libraries into the native multiarch directory.
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
for f in "$RUNTIME_CROSS"/*.deb; do
  dpkg-deb -x "$f" "$TMP"
done
mkdir -p "$ROOTFS/usr/lib/loongarch64-linux-gnu"
cp -a "$TMP"/usr/loongarch64-linux-gnu/lib/. "$ROOTFS/usr/lib/loongarch64-linux-gnu/"
{
  echo "# W3 bootstrap runtime inputs copied from Ubuntu Noble loong64-cross packages"
  echo "# These are bootstrap inputs, not final native-built packages."
  for f in "$RUNTIME_CROSS"/*.deb; do
    echo "$(dpkg-deb -f "$f" Package) $(dpkg-deb -f "$f" Version)"
  done
} > "$ROOTFS/etc/w3-bootstrap-inputs.txt"

# Merged-/usr safety net.
for link in bin sbin lib lib64; do
  if [ ! -e "$ROOTFS/$link" ] && [ ! -L "$ROOTFS/$link" ]; then
    ln -s "usr/$link" "$ROOTFS/$link"
  fi
done

mkdir -p "$ROOTFS"/{dev,proc,sys,tmp,run,root,home,mnt,media,srv,boot} \
  "$ROOTFS"/{etc/ld.so.conf.d,etc/default,etc/profile.d,etc/skel} \
  "$ROOTFS"/{var/lib/dpkg/{info,updates,triggers},var/lib/apt/lists/partial,var/cache/apt/archives,var/cache/debconf,var/log,var/tmp}
chmod 1777 "$ROOTFS/tmp" "$ROOTFS/var/tmp"

# Device nodes needed by an initramfs / serial-console boot.
for spec in "console c 5 1" "null c 1 3" "zero c 1 5" "tty c 5 0" "random c 1 8" "urandom c 1 9"; do
  set -- $spec
  [ -e "$ROOTFS/dev/$1" ] || mknod -m 600 "$ROOTFS/dev/$1" "$2" "$3" "$4" || true
done

# Account databases.
cp "$ROOTFS/usr/share/base-passwd/passwd.master" "$ROOTFS/etc/passwd"
cp "$ROOTFS/usr/share/base-passwd/group.master" "$ROOTFS/etc/group"
cat > "$ROOTFS/etc/shadow" <<'EOF'
root:*:20000:0:99999:7:::
EOF
chmod 640 "$ROOTFS/etc/shadow"

cat > "$ROOTFS/etc/hostname" <<'EOF'
loong64-bootstrap
EOF
cat > "$ROOTFS/etc/hosts" <<'EOF'
127.0.0.1 localhost
127.0.1.1 loong64-bootstrap
::1 localhost ip6-localhost ip6-loopback
EOF
cat > "$ROOTFS/etc/fstab" <<'EOF'
proc /proc proc defaults 0 0
sysfs /sys sysfs defaults 0 0
EOF
cat > "$ROOTFS/etc/nsswitch.conf" <<'EOF'
passwd: files
group: files
shadow: files
hosts: files dns
networks: files
protocols: db files
services: db files
ethers: db files
rpc: db files
netgroup: nis
EOF
cat > "$ROOTFS/etc/shells" <<'EOF'
/bin/sh
/usr/bin/sh
/bin/bash
/usr/bin/bash
/usr/bin/dash
EOF
cat > "$ROOTFS/etc/resolv.conf" <<'EOF'
nameserver 203.0.113.3
nameserver 1.1.1.1
EOF
ln -sfn /proc/self/mounts "$ROOTFS/etc/mtab"

# Empty dpkg database for later --root tests.
: > "$ROOTFS/var/lib/dpkg/status"
: > "$ROOTFS/var/lib/dpkg/available"
: > "$ROOTFS/etc/ld.so.conf.d/loong64.conf"
echo "/usr/local/lib" >> "$ROOTFS/etc/ld.so.conf"
echo "/usr/lib/loongarch64-linux-gnu" >> "$ROOTFS/etc/ld.so.conf.d/loong64.conf"

echo
echo "rootfs size: $(du -sh "$ROOTFS" | cut -f1)"
echo "assembled: $ROOTFS"
echo "NOTE: packages were extracted with dpkg-deb -x; no maintainer scripts or dpkg database were populated."
