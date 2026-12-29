#!/usr/bin/env bash
# Read-only check of the W1 cross toolchain installed on the Noble amd64 host.
# Does not install, remove, or modify anything.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"

fail=0
ok()   { printf 'OK   %s\n' "$*"; }
bad()  { printf 'FAIL %s\n' "$*"; fail=1; }
warn() { printf 'WARN %s\n' "$*"; }

# dpkg-query -W succeeds even for packages with status "unknown ok not-installed"
# (e.g. debhelper on this host), so always compare the full Status string.
is_installed() {
  [ "$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null || true)" = "install ok installed" ]
}

# package -> expected version (pinned by task T1)
declare -A EXPECT=(
  [binutils-loongarch64-linux-gnu]="2.42-4ubuntu2.12"
  [gcc-13-loongarch64-linux-gnu]="13.3.0-6ubuntu2~24.04cross1"
  [g++-13-loongarch64-linux-gnu]="13.3.0-6ubuntu2~24.04cross1"
  [gcc-14-loongarch64-linux-gnu]="14.2.0-4ubuntu2~24.04cross1"
  [libc6-dev-loong64-cross]="2.39-0ubuntu8.2cross1"
  [qemu-user-static]="1:8.2.2+ds-0ubuntu1.20"
)

printf '== host ==\n'
printf 'date: %s\n' "$(date -u +%FT%TZ)"
if [ -r /etc/os-release ]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  printf 'os: %s (%s)\n' "${PRETTY_NAME:-unknown}" "${VERSION_CODENAME:-unknown}"
fi
printf 'kernel: %s\n' "$(uname -r)"
printf 'dpkg-arch: %s\n' "$(dpkg --print-architecture)"

if [ "$(dpkg --print-architecture)" = "amd64" ]; then
  ok "host architecture is amd64"
else
  bad "host architecture is not amd64"
fi

printf '\n== pinned toolchain packages ==\n'
for p in "${!EXPECT[@]}"; do
  if ! dpkg-query -W -f='${Status}' "$p" >/dev/null 2>&1; then
    bad "$p: not installed"
    continue
  fi
  status="$(dpkg-query -W -f='${Status}' "$p")"
  ver="$(dpkg-query -W -f='${Version}' "$p")"
  if [ "$status" != "install ok installed" ]; then
    bad "$p: status=$status"
  elif [ "$ver" != "${EXPECT[$p]}" ]; then
    bad "$p: version=$ver expected=${EXPECT[$p]}"
  else
    ok "$p $ver"
  fi
done

# pulled in as a dependency of libc6-dev-loong64-cross, recorded for completeness
p="linux-libc-dev-loong64-cross"
if dpkg-query -W -f='${Version}' "$p" >/dev/null 2>&1; then
  ok "$p $(dpkg-query -W -f='${Version}' "$p") (dependency)"
else
  warn "$p not installed"
fi

printf '\n== commands ==\n'
for c in \
  /usr/bin/loongarch64-linux-gnu-gcc-13 \
  /usr/bin/loongarch64-linux-gnu-gcc-14 \
  /usr/bin/loongarch64-linux-gnu-g++-13 \
  /usr/bin/loongarch64-linux-gnu-cpp-13 \
  /usr/bin/loongarch64-linux-gnu-ld \
  /usr/bin/loongarch64-linux-gnu-as \
  /usr/bin/qemu-loongarch64-static
do
  if [ -x "$c" ]; then
    ok "$c"
  else
    bad "$c missing"
  fi
done

if [ -x "$REPO/reports/work/toolchain-cross-bin/loongarch64-linux-gnu-gcc" ]; then
  ok "unversioned wrapper present: $REPO/reports/work/toolchain-cross-bin/loongarch64-linux-gnu-gcc"
else
  warn "unversioned wrapper missing; run scripts/bootstrap/make-cross-wrappers.sh (Ubuntu cross packages do not ship loongarch64-linux-gnu-gcc)"
fi

if [ -r /proc/sys/fs/binfmt_misc/qemu-loongarch64 ] && grep -q '^enabled$' /proc/sys/fs/binfmt_misc/qemu-loongarch64; then
  ok "binfmt_misc qemu-loongarch64 enabled (static target binaries can run directly)"
else
  warn "binfmt_misc qemu-loongarch64 not enabled; use qemu-loongarch64-static explicitly"
fi

printf '\n== W2 host build tools (not part of T1 install) ==\n'
missing=()
for p in debhelper quilt bison flex texinfo autoconf autoconf2.69 gettext gperf \
         libisl-dev libmpc-dev libmpfr-dev libgmp-dev zlib1g-dev libzstd-dev \
         libjansson-dev chrpath dwz patchutils pkgconf libgc-dev help2man \
         locales-all sharutils systemtap-sdt-dev libaudit-dev libcap-dev \
         libselinux1-dev libgd-dev rdfind symlinks po-debconf debugedit libc6-dbg \
         gcc-14-base g++-13 gcc-13 g++-14 gnat-14 cargo
do
  if ! is_installed "$p"; then
    missing+=("$p")
  fi
done
if [ "${#missing[@]}" -eq 0 ]; then
  ok "all listed W2 host tools are installed"
else
  warn "missing W2 host tools (install needs separate approval): ${missing[*]}"
fi

printf '\n== refs ==\n'
printf 'dpkg snapshot before: %s\n' "$REPO/reports/work/toolchain-dpkg-before.tsv"
printf 'dpkg snapshot after:  %s\n' "$REPO/reports/work/toolchain-dpkg-after.tsv"
printf 'package SHA256 table: %s\n' "$REPO/reports/work/toolchain-packages.tsv"

if [ "$fail" -ne 0 ]; then
  printf '\nRESULT: FAIL\n'
  exit 1
fi
printf '\nRESULT: PASS\n'
