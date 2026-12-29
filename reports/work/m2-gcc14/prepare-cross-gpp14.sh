#!/usr/bin/env bash
# Prepare a workspace-local cross C++ compiler for gcc-14's CXX_FOR_TARGET.
#
# Host has gcc-14-loongarch64-linux-gnu (C driver, amd64 package) but no
# loongarch64-linux-gnu-g++-14. We download the Ubuntu Noble amd64 cross
# packages into the workspace (NO host package install) and extract them under
# data/processed/w2-build/gcc-14/cross-tools/root. The extracted g++-14 driver
# computes its prefix from its own path (<root>/usr), so target C headers/libs
# from the installed cross toolchain are symlinked into that extracted prefix.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
CT="$REPO/data/processed/w2-build/gcc-14/cross-tools"
ROOT="$CT/root"
mkdir -p "$CT/debs" "$ROOT" "$HERE/bin"
base="https://archive.ubuntu.com/ubuntu/pool/universe/g/gcc-14-cross-ports"
files=(
  "g++-14-loongarch64-linux-gnu_14.2.0-4ubuntu2~24.04cross1_amd64.deb b3342274109dad57e47d9a987e527d2e55a5b2909946d610fa61a35017f57650"
  "libstdc++-14-dev-loong64-cross_14.2.0-4ubuntu2~24.04cross1_all.deb b97c90b31d514339a1b4c3d0122f3b846dfa3d28173173ed757e87895713103b"
)
for entry in "${files[@]}"; do
  set -- $entry
  f="$1"; want="$2"
  [ -s "$CT/debs/$f" ] || curl -fL --retry 3 -m 300 -o "$CT/debs/$f" "$base/$f"
  echo "$want  $CT/debs/$f" | sha256sum -c -
  dpkg-deb -x "$CT/debs/$f" "$ROOT"
done

# Merge target C headers/libs from the installed cross toolchain into the
# extracted prefix (symlinks only, workspace-local).
mkdir -p "$ROOT/usr/loongarch64-linux-gnu/include" "$ROOT/usr/loongarch64-linux-gnu/lib"
for src in /usr/loongarch64-linux-gnu/include/*; do
  b=$(basename "$src"); [ "$b" = "c++" ] && continue
  [ -e "$ROOT/usr/loongarch64-linux-gnu/include/$b" ] || ln -sn "$src" "$ROOT/usr/loongarch64-linux-gnu/include/$b"
done
for src in /usr/loongarch64-linux-gnu/lib/*; do
  b=$(basename "$src")
  [ -e "$ROOT/usr/loongarch64-linux-gnu/lib/$b" ] || ln -sn "$src" "$ROOT/usr/loongarch64-linux-gnu/lib/$b"
done
ln -sfn /usr/loongarch64-linux-gnu/bin "$ROOT/usr/loongarch64-linux-gnu/bin"

# Merge the installed C cross GCC-14 runtime/library dirs and libexec programs
# (crtbegin*.o, libgcc*, collect2, cc1, ...).
mkdir -p "$ROOT/usr/lib/gcc-cross/loongarch64-linux-gnu/14" \
         "$ROOT/usr/libexec/gcc-cross/loongarch64-linux-gnu/14"
for src in /usr/lib/gcc-cross/loongarch64-linux-gnu/14/*; do
  b=$(basename "$src"); [ -e "$ROOT/usr/lib/gcc-cross/loongarch64-linux-gnu/14/$b" ] || ln -sn "$src" "$ROOT/usr/lib/gcc-cross/loongarch64-linux-gnu/14/$b"
done
for src in /usr/libexec/gcc-cross/loongarch64-linux-gnu/14/*; do
  b=$(basename "$src"); [ -e "$ROOT/usr/libexec/gcc-cross/loongarch64-linux-gnu/14/$b" ] || ln -sn "$src" "$ROOT/usr/libexec/gcc-cross/loongarch64-linux-gnu/14/$b"
done

cat > "$HERE/bin/loongarch64-linux-gnu-g++-14" <<EOF
#!/bin/sh
exec $ROOT/usr/bin/loongarch64-linux-gnu-g++-14 "\$@"
EOF
chmod +x "$HERE/bin/loongarch64-linux-gnu-g++-14"
echo "prepared: $HERE/bin/loongarch64-linux-gnu-g++-14"
