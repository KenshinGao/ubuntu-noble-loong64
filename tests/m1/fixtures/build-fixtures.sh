#!/bin/sh
# Rebuild the tiny libc-free loong64 fixtures in this directory.
#
# Requires a loongarch64 cross gcc (Ubuntu Noble: gcc-13-loongarch64-linux-gnu).
# The fixtures use no libc headers and are linked with -nostdlib, so no
# target libc development files are needed.
#
# Usage:
#   CROSS_GCC=loongarch64-linux-gnu-gcc-13 sh build-fixtures.sh
#
# STATUS: built and verified only under QEMU user-mode on an x86_64 host;
#         NOT verified on real LoongArch hardware.

set -u
LC_ALL=C
export LC_ALL

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
GCC=${CROSS_GCC:-}
if [ -z "$GCC" ]; then
    for c in loongarch64-linux-gnu-gcc-13 loongarch64-linux-gnu-gcc; do
        if command -v "$c" >/dev/null 2>&1; then GCC=$c; break; fi
    done
fi
if [ -z "$GCC" ]; then
    echo "error: no loongarch64 cross gcc found; set CROSS_GCC" >&2
    exit 1
fi

CFLAGS="-nostdlib -static -fno-pic -no-pie -fno-stack-protector -Os"

set -x
"$GCC" $CFLAGS -o "$HERE/hello-static.loong64" "$HERE/hello-nostdlib.c"
"$GCC" $CFLAGS -o "$HERE/exit42-static.loong64" "$HERE/exit42-nostdlib.c"
set +x

file "$HERE/hello-static.loong64" "$HERE/exit42-static.loong64" 2>/dev/null || true
sha256sum "$HERE/hello-static.loong64" "$HERE/exit42-static.loong64" 2>/dev/null || true
