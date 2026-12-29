#!/usr/bin/env bash
# Apply the M1 linux-loong / linux-meta-loong packaging skeletons.
#
# Modes:
#   main  : apply 0001 to an Ubuntu Noble linux 6.8.0-163.163 source tree
#           (enables linux-libc-dev for loong64; keeps the tree as src:linux)
#   loong : apply 0001 + 0002 to create a linux-loong source tree
#   meta  : create a linux-meta-loong source tree in an empty directory
#
# This script only modifies files under the given directory.  It does not
# install/remove host packages and does not run dpkg-buildpackage.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
patches_dir=$(cd "$script_dir/.." && pwd)

usage() {
  cat <<'EOF'
Usage:
  apply-linux-loong-packaging.sh --mode main  --source DIR [--no-regen]
  apply-linux-loong-packaging.sh --mode loong --source DIR [--no-regen]
  apply-linux-loong-packaging.sh --mode meta  --target DIR
  --source DIR   Ubuntu Noble linux 6.8.0-163.163 source tree (main/loong).
  --target DIR   Directory for the linux-meta-loong tree (created if needed).
  --no-regen     Do not run `make -f debian/rules debian/control`.
EOF
}

mode=""
source_dir=""
target_dir=""
regen=1
while [ $# -gt 0 ]; do
  case "$1" in
    --mode) mode=$2; shift 2 ;;
    --source) source_dir=$2; shift 2 ;;
    --target) target_dir=$2; shift 2 ;;
    --no-regen) regen=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

[ -n "$mode" ] || { usage >&2; exit 2; }

apply_patch_file() {
  local dir=$1 file=$2
  echo "applying $(basename "$file") in $dir"
  patch -d "$dir" -p1 --forward --batch --no-backup-if-mismatch < "$file"
}

check_source_version() {
  local dir=$1
  [ -f "$dir/Makefile" ] && [ -f "$dir/debian.master/changelog" ] || {
    echo "not an Ubuntu Noble linux source tree: $dir" >&2
    exit 1
  }
  if ! head -1 "$dir/debian.master/changelog" | grep -q '^linux (6\.8\.0-163\.163)'; then
    echo "WARNING: this skeleton was generated against linux 6.8.0-163.163; source changelog is:" >&2
    head -1 "$dir/debian.master/changelog" >&2
  fi
}

verify_main() {
  local dir=$1
  grep -q '^Architecture: .*loong64' "$dir/debian/control.d/linux-libc-dev.stub"
  grep -q '^Architecture: .*loong64' "$dir/debian/control" || true
  grep -q 'gcc-13-loongarch64-linux-gnu \[loong64\] <cross>' "$dir/debian/control"
  grep -q 'loong64) kern_arch="loongarch"' "$dir/debian/scripts/misc/kernelconfig"
  [ -f "$dir/debian.master/rules.d/loong64.mk" ]
  echo "main-mode static checks: OK"
}

case "$mode" in
  main)
    [ -n "$source_dir" ] || { usage >&2; exit 2; }
    source_dir=$(realpath -- "$source_dir")
    check_source_version "$source_dir"
    apply_patch_file "$source_dir" "$patches_dir/0001-main-linux-enable-libc-dev-loong64.patch"
    verify_main "$source_dir"
    if [ "$regen" -eq 1 ]; then
      echo "NOTE: debian/control was already updated by the patch; skip regen by default"
    fi
    ;;
  loong)
    [ -n "$source_dir" ] || { usage >&2; exit 2; }
    source_dir=$(realpath -- "$source_dir")
    check_source_version "$source_dir"
    apply_patch_file "$source_dir" "$patches_dir/0001-main-linux-enable-libc-dev-loong64.patch"
    apply_patch_file "$source_dir" "$patches_dir/0002-create-linux-loong-source.patch"
    cp "$source_dir/debian.loong/changelog" "$source_dir/debian/changelog"
    : > "$source_dir/debian.loong/dkms-versions"
    chmod +x "$source_dir/debian.loong/scripts/helpers/copy-files"
    if [ "$regen" -eq 1 ]; then
      (cd "$source_dir" && make -f debian/rules debian/control)
    fi
    grep -q '^Source: linux-loong$' "$source_dir/debian/control"
    [ "$(dpkg-parsechangelog -l "$source_dir/debian.loong/changelog" -S Source)" = "linux-loong" ]
    [ "$(dpkg-parsechangelog -l "$source_dir/debian/changelog" -S Source)" = "linux-loong" ]
    python3 "$source_dir/debian/scripts/misc/annotations" \
      -f "$source_dir/debian.loong/config/annotations" --arch loong64 --flavour generic --export \
      > /dev/null
    echo "loong-mode static checks: OK"
    ;;
  meta)
    [ -n "$target_dir" ] || { usage >&2; exit 2; }
    target_dir=$(realpath -m -- "$target_dir")
    mkdir -p "$target_dir"
    if [ -n "$(ls -A "$target_dir")" ]; then
      echo "target directory is not empty: $target_dir" >&2
      exit 1
    fi
    apply_patch_file "$target_dir" "$patches_dir/0003-create-linux-meta-loong.patch"
    : > "$target_dir/debian/dkms-versions"
    chmod +x "$target_dir/debian/rules" "$target_dir/debian/scripts/misc/git-ubuntu-log"
    if [ "$regen" -eq 1 ]; then
      (cd "$target_dir" && make -f debian/rules debian/control)
    fi
    grep -q '^Source: linux-meta-loong$' "$target_dir/debian/control"
    grep -q '^Package: linux-image-loong64$' "$target_dir/debian/control"
    grep -q '^Package: linux-headers-loong64$' "$target_dir/debian/control"
    grep -q '^Package: linux-modules-loong64$' "$target_dir/debian/control"
    grep -q '^Package: linux-loong64$' "$target_dir/debian/control"
    echo "meta-mode static checks: OK"
    ;;
  *)
    echo "unknown mode: $mode" >&2
    usage >&2
    exit 2
    ;;
esac
