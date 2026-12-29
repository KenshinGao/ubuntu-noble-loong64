#!/usr/bin/env bash
# Add prebuilt loong64 .deb files to the shared W3 cross target sysroot.
# Additive by default: refuses any .deb that would overwrite an existing
# regular file/symlink in the sysroot.  Every added file is logged.
#
# Usage:
#   scripts/bootstrap/add-w3-sysroot-debs.sh <logfile> <deb> [<deb> ...]
#
# Environment:
#   TARGET_SYSROOT                   default: data/processed/w3-build/target-sysroot
#   W3_SYSROOT_ALLOW_REPLACE=1       allow overwriting existing files (logged)
#   W3_SYSROOT_ADD_DRY_RUN=1         only report what would be added
#   W3_SYSROOT_ALLOW_ALL=1           also allow Architecture: all build-metadata
#                                    packages (e.g. systemd-dev); default rejects them
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SYSROOT="${TARGET_SYSROOT:-$REPO/data/processed/w3-build/target-sysroot}"
LOG="${1:-}"; shift || true
if [ -z "$LOG" ] || [ "$#" -eq 0 ]; then
  echo "usage: $0 <logfile> <deb> [<deb> ...]" >&2
  exit 2
fi
case "$SYSROOT" in
  "$REPO"/*) ;;
  *) echo "REFUSING: TARGET_SYSROOT ($SYSROOT) is not inside $REPO" >&2; exit 2 ;;
esac
[ -d "$SYSROOT" ] || { echo "MISSING sysroot: $SYSROOT" >&2; exit 2; }
mkdir -p "$(dirname "$LOG")"

total_added=0
total_files=0
total_conflicts=0
added_pkgs=()
{
  echo "=== add-w3-sysroot-debs $(date -Is) ==="
  echo "sysroot=$SYSROOT"
  echo "mode=additive allow_replace=${W3_SYSROOT_ALLOW_REPLACE:-0} dry_run=${W3_SYSROOT_ADD_DRY_RUN:-0}"
} >> "$LOG"

for deb in "$@"; do
  if [ ! -f "$deb" ]; then
    echo "MISSING deb: $deb" | tee -a "$LOG" >&2
    exit 2
  fi
  arch="$(dpkg-deb -f "$deb" Architecture)"
  pkg="$(dpkg-deb -f "$deb" Package)"
  ver="$(dpkg-deb -f "$deb" Version)"
  # The sysroot is target-loong64 only; architecture-independent data packages
  # are not needed for cross builds and must not be unpacked here.
  if [ "$arch" != "loong64" ]; then
    if [ "$arch" = "all" ] && [ "${W3_SYSROOT_ALLOW_ALL:-0}" = 1 ]; then
      :
    else
      echo "SKIP non-loong64 ($arch): $deb (set W3_SYSROOT_ALLOW_ALL=1 for arch-all build metadata)" | tee -a "$LOG" >&2
      exit 2
    fi
  fi
  sha="$(sha256sum "$deb" | awk '{print $1}')"
  mapfile -t members < <(dpkg-deb --fsys-tarfile "$deb" | tar -tf - 2>/dev/null)
  declare -a conflicts=()
  declare -a newfiles=()
  for m in "${members[@]}"; do
    case "$m" in */) continue ;; esac
    p="$SYSROOT/$m"
    if [ -e "$p" ] || [ -L "$p" ]; then
      conflicts+=("$m")
    else
      newfiles+=("$m")
    fi
  done
  {
    echo "deb: $deb"
    echo "  package: $pkg $ver ($arch)"
    echo "  sha256: $sha"
    echo "  new_files: ${#newfiles[@]} conflicts: ${#conflicts[@]}"
  } >> "$LOG"
  if [ "${#conflicts[@]}" -gt 0 ]; then
    echo "  conflicts:" >> "$LOG"
    for c in "${conflicts[@]}"; do echo "    $c" >> "$LOG"; done
    if [ "${W3_SYSROOT_ALLOW_REPLACE:-0}" != 1 ]; then
      echo "REFUSING to overwrite existing files; not extracting $deb" | tee -a "$LOG" >&2
      total_conflicts=$((total_conflicts + ${#conflicts[@]}))
      continue
    fi
  fi
  if [ "${W3_SYSROOT_ADD_DRY_RUN:-0}" != 1 ]; then
    dpkg-deb -x "$deb" "$SYSROOT" >> "$LOG" 2>&1 || { echo "EXTRACT FAIL $deb" | tee -a "$LOG" >&2; exit 2; }
  fi
  for m in "${newfiles[@]}"; do echo "    + $m" >> "$LOG"; done
  total_added=$((total_added + 1))
  total_files=$((total_files + ${#newfiles[@]}))
  added_pkgs+=("$pkg $ver $arch")
done
{
  echo "=== summary ==="
  echo "added_packages: $total_added"
  echo "added_files: $total_files"
  echo "conflict_files: $total_conflicts"
  for p in "${added_pkgs[@]:-}"; do [ -n "$p" ] && echo "added: $p"; done
} >> "$LOG"
echo "added_packages=$total_added added_files=$total_files conflicts=$total_conflicts"
