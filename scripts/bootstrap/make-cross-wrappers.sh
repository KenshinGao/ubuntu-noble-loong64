#!/usr/bin/env bash
# Create unversioned cross-compiler command names inside a workspace-only
# directory. Ubuntu's gcc-NN-<triplet> packages only ship versioned commands
# (e.g. loongarch64-linux-gnu-gcc-13), while binutils/glibc Debian packaging
# calls $(DEB_HOST_GNU_TYPE)-gcc. This never touches /usr/bin or /etc.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
VERSION="${CROSS_GCC_VERSION:-13}"
DIR="${CROSS_WRAPPER_DIR:-$REPO/reports/work/toolchain-cross-bin}"

while [ $# -gt 0 ]; do
  case "$1" in
    --gcc-version) shift; VERSION="${1:-}"; [ -n "$VERSION" ] || { echo "missing value for --gcc-version" >&2; exit 2; } ;;
    --dir)         shift; DIR="${1:-}";       [ -n "$DIR" ]     || { echo "missing value for --dir" >&2; exit 2; } ;;
    -h|--help)     echo "usage: $0 [--gcc-version 13|14] [--dir DIR]"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

case "$VERSION" in
  13|14) ;;
  *) echo "unsupported gcc version (use 13 or 14): $VERSION" >&2; exit 2 ;;
esac

mkdir -p "$DIR"

# gcc, g++, cpp: versioned binaries are provided by the *-loongarch64-linux-gnu
# packages; create relative symlinks so the directory is relocatable.
for t in gcc g++ cpp; do
  target="/usr/bin/loongarch64-linux-gnu-$t-$VERSION"
  link="$DIR/loongarch64-linux-gnu-$t"
  if [ ! -x "$target" ]; then
    if [ "$t" = "g++" ]; then
      echo "note: $target is not installed; skipping loongarch64-linux-gnu-$t wrapper" >&2
      continue
    fi
    echo "error: $target is not installed; cannot create $link" >&2
    exit 1
  fi
  if [ -e "$link" ] && [ ! -L "$link" ]; then
    echo "error: $link exists and is not a symlink; refusing to overwrite" >&2
    exit 1
  fi
  ln -sfn "$target" "$link"
  printf 'linked %s -> %s\n' "$link" "$target"
done

# binutils is already available unversioned (loongarch64-linux-gnu-ld, -as, ...).
# Do not shadow those commands.

cat <<EOF

Use it with:
  export PATH="$DIR:\$PATH"
  command -v loongarch64-linux-gnu-gcc
  loongarch64-linux-gnu-gcc --version
EOF
