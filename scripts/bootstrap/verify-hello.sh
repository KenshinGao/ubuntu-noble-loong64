#!/usr/bin/env bash
# Cross-compile and run a static + dynamic hello for loong64.
# Uses a temp dir only; it does not write into the repository.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
WRAPPER_DIR="${CROSS_WRAPPER_DIR:-$REPO/reports/work/toolchain-cross-bin}"
SRC="${HELLO_SRC:-$HERE/hello.c}"
QEMU="${QEMU:-/usr/bin/qemu-loongarch64-static}"
SYSROOT="${CROSS_SYSROOT:-/usr/loongarch64-linux-gnu}"

if [ ! -x "$WRAPPER_DIR/loongarch64-linux-gnu-gcc" ]; then
  echo "error: missing wrapper $WRAPPER_DIR/loongarch64-linux-gnu-gcc" >&2
  echo "run: $HERE/make-cross-wrappers.sh" >&2
  exit 1
fi
for f in "$SRC" "$QEMU"; do
  [ -e "$f" ] || { echo "error: missing $f" >&2; exit 1; }
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

gcc="$WRAPPER_DIR/loongarch64-linux-gnu-gcc"
"$gcc" --version | head -1
"$QEMU" --version | head -1

echo "== static =="
"$gcc" -O2 -static -o "$tmp/hello-static" "$SRC"
file "$tmp/hello-static"
readelf -h "$tmp/hello-static" | grep -E 'Class:|Data:|Machine:|Flags:'
"$QEMU" "$tmp/hello-static"

echo "== dynamic =="
"$gcc" -O2 -o "$tmp/hello-dynamic" "$SRC"
file "$tmp/hello-dynamic"
readelf -h "$tmp/hello-dynamic" | grep -E 'Class:|Data:|Machine:|Flags:'
readelf -l "$tmp/hello-dynamic" | grep -A1 'interpreter' || true

# The host has no /lib64/ld-linux-loongarch-lp64d.so.1, so pass -L <sysroot>
# (or a rootfs) to qemu-user-static for dynamically linked binaries.
"$QEMU" -L "$SYSROOT" "$tmp/hello-dynamic"

echo "RESULT: PASS"
