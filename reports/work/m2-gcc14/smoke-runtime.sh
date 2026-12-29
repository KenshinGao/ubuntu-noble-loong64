#!/usr/bin/env bash
# Smoke-test the built libgcc-s1 + libstdc++6 with the built W2 libc6 under
# qemu-user. All files are workspace-local; nothing is installed on the host.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
B="$REPO/data/processed/w2-build"
ROOT="$HERE/smoke-root"
rm -rf "$ROOT"
mkdir -p "$ROOT"
LIBC6=$(ls "$B"/glibc-stage2/libc6_*_loong64.deb | head -1)
dpkg-deb -x "$LIBC6" "$ROOT"
dpkg-deb -x "$B"/gcc-14/libgcc-s1_*_loong64.deb "$ROOT"
dpkg-deb -x "$B"/gcc-14/libstdc++6_*_loong64.deb "$ROOT"
ln -sfn usr/lib "$ROOT/lib"
ln -sfn usr/lib64 "$ROOT/lib64"
PATH="$HERE/bin:$PATH" loongarch64-linux-gnu-g++-14 -O2 "$HERE/hello.cc" -o "$HERE/hello"
qemu-loongarch64-static -L "$ROOT" "$HERE/hello"
