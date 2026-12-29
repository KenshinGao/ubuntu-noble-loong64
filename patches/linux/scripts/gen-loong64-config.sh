#!/usr/bin/env bash
# Generate the draft loong64 kernel .config for Ubuntu Noble linux 6.8.
#
# Status: draft tooling; not run on real Loongson hardware.
# It only writes under the supplied output directory and never installs or
# upgrades host packages.
#
# Example:
#   ./patches/linux/scripts/gen-loong64-config.sh \
#       --source data/raw/work/kernel/linux-6.8.0-163 \
#       --out data/raw/work/kernel/linux-6.8.0-163/build-loong64-draft \
#       --cc loongarch64-linux-gnu-gcc-13
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: gen-loong64-config.sh --source DIR --out DIR [--cc COMPILER] [--fragment FILE]
  --source   Prepared Ubuntu Noble linux 6.8 source tree.
  --out      Kernel output directory (O=); created if missing.
  --cc       LoongArch cross C compiler (default: loongarch64-linux-gnu-gcc-13).
  --fragment Config fragment (default: patches/linux/loong64-minimal.fragment).
EOF
}

script_dir=$(cd "$(dirname "$0")" && pwd)
default_fragment=$(cd "$script_dir/.." && pwd)/loong64-minimal.fragment
source_dir=""
out_dir=""
cc="loongarch64-linux-gnu-gcc-13"
fragment="$default_fragment"

while [ $# -gt 0 ]; do
  case "$1" in
    --source) source_dir=$2; shift 2 ;;
    --out) out_dir=$2; shift 2 ;;
    --cc) cc=$2; shift 2 ;;
    --fragment) fragment=$2; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

[ -n "$source_dir" ] && [ -n "$out_dir" ] || { usage >&2; exit 2; }
[ -f "$source_dir/Makefile" ] || { echo "not a kernel source tree: $source_dir" >&2; exit 1; }
[ -f "$fragment" ] || { echo "fragment not found: $fragment" >&2; exit 1; }

# Make paths absolute: make -C changes directory, so a relative O= would be
# resolved against the source tree instead of the caller's working directory.
source_dir=$(realpath -- "$source_dir")
out_dir=$(realpath -m -- "$out_dir")
[ -f "$source_dir/Makefile" ] || { echo "not a kernel source tree: $source_dir" >&2; exit 1; }
[ -f "$fragment" ] || { echo "fragment not found: $fragment" >&2; exit 1; }

mkdir -p "$out_dir"

common=(ARCH=loongarch CROSS_COMPILE=loongarch64-linux-gnu- CC="$cc" HOSTCC=gcc-13 O="$out_dir")

# 1. Upstream Loongson-3 defconfig (6.8 uses one 16 KiB-page kernel image).
make -C "$source_dir" -s "${common[@]}" loongson3_defconfig

# 2. Merge the Ubuntu-style overlay without invoking Kconfig yet.
KCONFIG_CONFIG="$out_dir/.config" \
  "$source_dir/scripts/kconfig/merge_config.sh" -m -O "$out_dir" \
  "$out_dir/.config" "$fragment" >/tmp/loong64-merge.log 2>&1 || {
    cat /tmp/loong64-merge.log >&2
    exit 1
  }

# 3. Resolve dependencies and defaults.
make -C "$source_dir" -s "${common[@]}" olddefconfig

# 4. Sanity-check the options that matter for this draft.
check() {
  local opt=$1 want=$2
  if ! grep -qx "$opt=$want" "$out_dir/.config"; then
    echo "WARNING: expected $opt=$want, got: $(grep -E "^#? ?${opt}(=| is not set)" "$out_dir/.config" || echo missing)" >&2
    return 1
  fi
}
check_disabled() {
  local opt=$1
  # Kconfig may omit a symbol entirely when its dependency is disabled, so
  # "absent" and "# CONFIG_X is not set" both count as disabled.
  if grep -qE "^${opt}=" "$out_dir/.config"; then
    echo "WARNING: expected $opt to be disabled, got: $(grep -E "^${opt}=" "$out_dir/.config")" >&2
    return 1
  fi
}
rc=0
check CONFIG_LOONGARCH y || rc=1
check CONFIG_EFI_STUB y || rc=1
check CONFIG_EFI_ZBOOT y || rc=1
check CONFIG_PAGE_SIZE_16KB y || rc=1
check CONFIG_MODULES y || rc=1
check CONFIG_SECCOMP y || rc=1
check CONFIG_DEVTMPFS y || rc=1
check CONFIG_CPU_HAS_LBT y || rc=1
check_disabled CONFIG_MODULE_SIG || rc=1
check_disabled CONFIG_SECURITY_LOCKDOWN_LSM || rc=1
check_disabled CONFIG_SECURITY_LOCKDOWN_LSM_EARLY || rc=1

echo "generated: $out_dir/.config"
exit $rc
