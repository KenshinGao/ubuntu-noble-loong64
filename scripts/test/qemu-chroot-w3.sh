#!/usr/bin/env bash
# Chroot into the W3 rootfs and run target binaries under qemu-user.
# The rootfs must have been assembled with --with-gcc for the compile test.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-w3}"
QEMU="${QEMU:-$(command -v qemu-loongarch64-static || true)}"
LOG="${QEMU_CHROOT_LOG:-$REPO/reports/work/qemu-chroot-w3.log}"

mkdir -p "$(dirname "$LOG")"
echo "# W3 qemu-user chroot test" | tee "$LOG"
echo "date: $(date -Is)" | tee -a "$LOG"
echo "rootfs: $ROOTFS" | tee -a "$LOG"
echo "qemu: $QEMU" | tee -a "$LOG"
echo | tee -a "$LOG"

[ -n "$QEMU" ] && [ -x "$QEMU" ] || { echo "ERROR: qemu-loongarch64-static not found" | tee -a "$LOG"; exit 1; }
[ -x "$ROOTFS/usr/bin/dash" ] || { echo "ERROR: rootfs dash missing: $ROOTFS" | tee -a "$LOG"; exit 1; }

install -D -m 0755 "$QEMU" "$ROOTFS/usr/bin/qemu-loongarch64-static"

chroot "$ROOTFS" /usr/bin/qemu-loongarch64-static /bin/sh -c '
set -e
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export LC_ALL=C
echo W3_CHROOT_OK
echo "kernel: $(uname -srm)"
echo "arch: $(uname -m)"
echo "os: $(. /etc/os-release; echo "$PRETTY_NAME")"
echo "shell: $(readlink -f /bin/sh)"
echo "gcc: $(gcc-13 --version | head -1)"
echo "ld: $(ld --version | head -1)"
cd /tmp
cat > hello.c <<"CEOF"
#include <stdio.h>
int main(void) { puts("hello from W3 chroot native gcc"); return 0; }
CEOF
gcc-13 hello.c -o hello
./hello
echo W3_CHROOT_COMPILE_OK
' 2>&1 | tee -a "$LOG"
rc=${PIPESTATUS[0]}
echo "chroot_rc=$rc" | tee -a "$LOG"
exit "$rc"
