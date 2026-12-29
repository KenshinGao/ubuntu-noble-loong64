#!/usr/bin/env bash
# Verify the cross-built native loong64 gcc-13 by compiling and running a hello
# under qemu-user.  This is a toolchain smoke test, NOT a rootfs or hardware test.
#
# Inputs: artifacts under data/processed/w2-build/{binutils,gcc-13,glibc-stage2,target-libs}
#         and the host cross runtime under /usr/loongarch64-linux-gnu/lib.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="${NATIVE_TEST_ROOT:-$REPO/data/processed/native-gcc-test}"
LOG="${NATIVE_TEST_LOG:-$REPO/reports/work/toolchain-native-gcc-qemu.log}"
QEMU="${QEMU:-/usr/bin/qemu-loongarch64-static}"
CROSS_LIB="${CROSS_LIB:-/usr/loongarch64-linux-gnu/lib}"

mkdir -p "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1

echo "# Native gcc-13 verification under qemu-user"
echo "date: $(date -Is)"
echo "repo: $REPO"
echo "test root: $ROOT"
echo "qemu: $QEMU"
echo

rm -rf "$ROOT"
mkdir -p "$ROOT"

extract() {
  local pattern
  pattern="$1"
  # shellcheck disable=SC2086
  for f in $pattern; do
    [ -f "$f" ] || { echo "missing artifact: $f" >&2; exit 1; }
    dpkg-deb -x "$f" "$ROOT"
  done
}

echo "## extract packages"
extract "$REPO/data/processed/w2-build/gcc-13/gcc-13-loongarch64-linux-gnu_*.deb"
extract "$REPO/data/processed/w2-build/gcc-13/cpp-13-loongarch64-linux-gnu_*.deb"
extract "$REPO/data/processed/w2-build/gcc-13/gcc-13-base_*.deb"
extract "$REPO/data/processed/w2-build/gcc-13/gcc-13_*.deb"
extract "$REPO/data/processed/w2-build/gcc-13/libgcc-13-dev_*.deb"
extract "$REPO/data/processed/w2-build/gcc-13/libstdc++-13-dev_*.deb"
extract "$REPO/data/processed/w2-build/binutils/binutils-loongarch64-linux-gnu_*.deb"
extract "$REPO/data/processed/w2-build/binutils/binutils-common_*.deb"
extract "$REPO/data/processed/w2-build/binutils/libbinutils_*.deb"
extract "$REPO/data/processed/w2-build/binutils/libctf0_*.deb"
extract "$REPO/data/processed/w2-build/binutils/libctf-nobfd0_*.deb"
extract "$REPO/data/processed/w2-build/binutils/libsframe1_*.deb"
extract "$REPO/data/processed/w2-build/glibc-stage2/libc6_*.deb"
extract "$REPO/data/processed/w2-build/glibc-stage2/libc6-dev_*.deb"
extract "$REPO/data/processed/w2-build/glibc-stage2/libc-bin_*.deb"
extract "$REPO/data/processed/w2-build/glibc-stage2/libc-dev-bin_*.deb"
extract "$REPO/data/processed/w2-build/target-libs/gmp/libgmp10_*.deb"
extract "$REPO/data/processed/w2-build/target-libs/gmp/libgmp-dev_*.deb"
extract "$REPO/data/processed/w2-build/target-libs/mpfr4/libmpfr6_*.deb"
extract "$REPO/data/processed/w2-build/target-libs/mpfr4/libmpfr-dev_*.deb"
extract "$REPO/data/processed/w2-build/target-libs/mpclib3/libmpc3_*.deb"
extract "$REPO/data/processed/w2-build/target-libs/mpclib3/libmpc-dev_*.deb"
extract "$REPO/data/processed/w2-build/target-libs/isl/libisl23_*.deb"
extract "$REPO/data/processed/w2-build/target-libs/isl/libisl-dev_*.deb"
extract "$REPO/data/processed/w2-build/target-libs/zlib/zlib1g_*.deb"
extract "$REPO/data/processed/w2-build/target-libs/zlib/zlib1g-dev_*.deb"

# Merged-usr layout expected by the loong64 ELF interpreter.
( cd "$ROOT" && ln -sfn usr/lib lib && ln -sfn usr/lib64 lib64 && ln -sfn usr/bin bin )
for lib in libgcc_s.so.1 libstdc++.so.6 libatomic.so.1 libgomp.so.1 libitm.so.1; do
  if [ -f "$CROSS_LIB/$lib" ]; then
    cp -a "$CROSS_LIB/$lib" "$ROOT/usr/lib/loongarch64-linux-gnu/"
  else
    echo "WARNING: missing runtime lib $CROSS_LIB/$lib" >&2
  fi
done

# The gcc driver invokes bare `as`/`ld`; expose the built target binutils under
# those names inside this throw-away test root.
for t in as ld ld.bfd ar ranlib nm objcopy objdump strip readelf; do
  if [ -e "$ROOT/usr/bin/loongarch64-linux-gnu-$t" ]; then
    ln -sfn "loongarch64-linux-gnu-$t" "$ROOT/usr/bin/$t"
  fi
done

echo
echo "## compile hello with built gcc"
cat > "$ROOT/hello.c" <<'CEOF'
#include <stdio.h>
int main(void){ printf("hello from built loong64 gcc\n"); return 0; }
CEOF
env PATH="$ROOT/usr/bin:$PATH" \
  QEMU_LD_PREFIX="$ROOT" \
  GCC_EXEC_PREFIX="$ROOT/usr/lib/gcc/" \
  COMPILER_PATH="$ROOT/usr/bin:$ROOT/usr/libexec/gcc/loongarch64-linux-gnu/13" \
  "$QEMU" -L "$ROOT" "$ROOT/usr/bin/loongarch64-linux-gnu-gcc-13" \
    --sysroot="$ROOT" -B"$ROOT/usr/bin/" -o "$ROOT/hello" "$ROOT/hello.c"
file "$ROOT/hello"
echo
echo "## run hello under qemu"
"$QEMU" -L "$ROOT" "$ROOT/hello"
echo "hello_rc=$?"
echo
echo "## built gcc version"
env QEMU_LD_PREFIX="$ROOT" "$QEMU" -L "$ROOT" "$ROOT/usr/bin/loongarch64-linux-gnu-gcc-13" --version | head -2
echo "DONE"
