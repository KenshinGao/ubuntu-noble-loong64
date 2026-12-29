#!/usr/bin/env bash
# T56/T60: idempotently prepare a systemd W3 source tree before dpkg-buildpackage.
#
# Default (stage1): 0001 seccomp, 0005 cross D-Bus interfaces, 0006 Meson
# b_pie=true (no DT_TEXTREL).  Optional --full-uefi adds 0002 (loong64 UEFI
# packaging) and 0003 (conditional LoongArch EFI SIMD flags) in numeric order:
# 0001 -> 0002 -> 0003 -> 0005 -> 0006.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="${1:-}"
MODE="${2:-stage1}"
if [ -z "$SRC" ]; then
  echo "usage: $0 <systemd-source-dir> [--full-uefi]" >&2
  exit 2
fi
if [ ! -d "$SRC" ] || [ ! -f "$SRC/debian/rules" ]; then
  echo "ERROR: not a systemd source tree: $SRC" >&2
  exit 1
fi

PATCH_DIR="$REPO/patches/systemd"
case "$MODE" in
  stage1)
    PATCHES=(
      0001-debian-enable-loong64-seccomp.patch
      0005-enable-cross-dbus-interfaces.patch
      0006-enable-pie-for-loong64-cross.patch
    )
    ;;
  --full-uefi|full-uefi)
    MODE=full-uefi
    PATCHES=(
      0001-debian-enable-loong64-seccomp.patch
      0002-debian-enable-loong64-uefi.patch
      0003-loongarch64-efi-simd-flags-conditional.patch
      0005-enable-cross-dbus-interfaces.patch
      0006-enable-pie-for-loong64-cross.patch
    )
    ;;
  *)
    echo "ERROR: unknown mode: $MODE (expected stage1 or --full-uefi)" >&2
    exit 2
    ;;
esac

for name in "${PATCHES[@]}"; do
  patch_file="$PATCH_DIR/$name"
  if [ ! -f "$patch_file" ]; then
    echo "ERROR: missing systemd patch: $patch_file" >&2
    exit 1
  fi
  # NOTE: do NOT pass --batch to the reverse dry-run.  With --batch, GNU
  # patch returns 0 for an unapplied patch ("Unreversed patch detected!
  # Ignoring -R."), which would falsely mark a fresh tree as already patched.
  if ( cd "$SRC" && patch -p1 --reverse --dry-run < "$patch_file" >/dev/null 2>&1 ); then
    echo "systemd patch already applied: $name"
  elif ( cd "$SRC" && patch -p1 --batch --forward --dry-run < "$patch_file" >/dev/null 2>&1 ); then
    echo "systemd patch applying: $name"
    ( cd "$SRC" && patch -p1 --batch --forward < "$patch_file" )
  else
    echo "ERROR: systemd patch neither cleanly applicable nor already applied: $name" >&2
    echo "       source: $SRC" >&2
    exit 1
  fi
done

if ! grep -q -- '-Db_pie=true' "$SRC/debian/rules"; then
  echo "ERROR: -Db_pie=true is missing from $SRC/debian/rules after patch sequence" >&2
  exit 1
fi

if [ "$MODE" = full-uefi ]; then
  if ! grep -q 'python3-pyelftools .*loong64' "$SRC/debian/control"; then
    echo "ERROR: 0002 loong64 python3-pyelftools architecture line missing" >&2
    exit 1
  fi
  if ! grep -q "loongarch64' : cc.get_supported_arguments" "$SRC/src/boot/efi/meson.build"; then
    echo "ERROR: 0003 loongarch64 EFI SIMD guard missing" >&2
    exit 1
  fi
  echo "systemd patches ready: 0001/0002/0003/0005/0006 (full/UEFI)"
else
  echo "systemd patches ready: 0001/0005/0006 (UEFI 0002/0003 not applied)"
fi
