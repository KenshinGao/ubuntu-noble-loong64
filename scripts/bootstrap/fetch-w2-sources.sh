#!/usr/bin/env bash
# Fetch the pinned Ubuntu Noble W2 source packages into data/raw/w2 (gitignored)
# and verify their SHA256 against the Ubuntu Sources index snapshot
# (noble-updates, 2026-12-26).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
DEST="${W2_SOURCE_DIR:-$REPO/data/raw/w2}"
MIRROR="${W2_MIRROR:-https://mirrors.aliyun.com/ubuntu}"
CHECK_ONLY=0

while [ $# -gt 0 ]; do
  case "$1" in
    --check-only) CHECK_ONLY=1 ;;
    --dest)       shift; DEST="${1:-}"; [ -n "$DEST" ] || { echo "missing value for --dest" >&2; exit 2; } ;;
    --mirror)     shift; MIRROR="${1:-}"; [ -n "$MIRROR" ] || { echo "missing value for --mirror" >&2; exit 2; } ;;
    -h|--help)    echo "usage: $0 [--check-only] [--dest DIR] [--mirror URL]"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

# path-under-pool  file-name  sha256
# Values copied from the noble-updates Sources index (2026-12-26).
FILES=(
"pool/main/b/binutils binutils_2.42.orig.tar.xz f6e4d41fd5fc778b06b7891457b3620da5ecea1006c6a4a41ae998109f85a800"
"pool/main/b/binutils binutils_2.42-4ubuntu2.12.debian.tar.xz 7f97763c93aad09f05b9f039a6f3c495814d07414eeec8ffeefc408f40002481"
"pool/main/b/binutils binutils_2.42-4ubuntu2.12.dsc 9a925ba5a3cffa8ef451a15e65e2eaa3d3515df23562dbb5e61f37807735658e"
"pool/main/g/gcc-13 gcc-13_13.3.0.orig.tar.gz 3b85d91bf38d1b858d9d01134f4046b3359731968ed4e6e912d29717a35d1a46"
"pool/main/g/gcc-13 gcc-13_13.3.0-6ubuntu2~24.04.2.debian.tar.xz 462b17f6abc53ae532da3c363272a7f769a074104e20d65e6359f69e9dba3ca5"
"pool/main/g/gcc-13 gcc-13_13.3.0-6ubuntu2~24.04.2.dsc ecb2742f6afe4629ea8302c7d7def886c43104bd452005b612cd141cba9096c4"
"pool/main/g/gcc-14 gcc-14_14.2.0.orig.tar.gz 768c314c11eeab56ccebb91eb42ec4a41122fa94f0d83400126401942622197b"
"pool/main/g/gcc-14 gcc-14_14.2.0-4ubuntu2~24.04.2.debian.tar.xz e403415c9a697e50e25ace2a0a0f462a01723bd23825e70e08c31c419564af36"
"pool/main/g/gcc-14 gcc-14_14.2.0-4ubuntu2~24.04.2.dsc a9e320890099ff59d9f20deaf2077ef70f33e444dbfb58336212f07577b4b0ad"
"pool/main/g/glibc glibc_2.39.orig.tar.xz f77bd47cf8170c57365ae7bf86696c118adb3b120d3259c64c502d3dc1e2d926"
"pool/main/g/glibc glibc_2.39.orig.tar.xz.asc 2cce427ef7933c17379f5514e4f0ccf8dffae5bf8c72f0f7e0bf8b8401f34be5"
"pool/main/g/glibc glibc_2.39-0ubuntu8.14.debian.tar.xz fa738c986c5d63cfa82f3f184f52e9b779dff5c914d26bf3af58bd79077b9b3c"
"pool/main/g/glibc glibc_2.39-0ubuntu8.14.dsc 9db037d32a855ec75008ffa69c049b6e6f9c554e51556afaf018f5ef63b7dcd1"
)

mkdir -p "$DEST"
rc=0

for row in "${FILES[@]}"; do
  read -r pool name want <<<"$row"
  out="$DEST/$name"
  if [ "$CHECK_ONLY" -eq 0 ] && [ ! -f "$out" ]; then
    echo "download $name"
    if ! curl -fsSL --retry 3 -o "$out.part" "$MIRROR/$pool/$name"; then
      echo "DOWNLOAD FAILED: $name" >&2
      rm -f "$out.part"
      rc=1
      continue
    fi
    mv "$out.part" "$out"
  fi
  if [ ! -f "$out" ]; then
    echo "MISSING: $out" >&2
    rc=1
    continue
  fi
  got="$(sha256sum "$out" | awk '{print $1}')"
  if [ "$got" != "$want" ]; then
    echo "SHA256 MISMATCH: $name got=$got want=$want" >&2
    rc=1
  else
    echo "OK $name"
  fi
done

if [ "$rc" -ne 0 ]; then
  echo "RESULT: FAIL" >&2
  exit 1
fi
echo "RESULT: PASS ($DEST)"
