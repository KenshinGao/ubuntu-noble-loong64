#!/usr/bin/env bash
# Source this file from M4 build/test scripts (bash: `. scripts/bootstrap/m4-env.sh`).
# It exposes workspace-local ISO tooling extracted from Ubuntu Noble amd64 .debs
# into data/processed/tools/iso/root (xorriso, mtools) without installing host
# packages.  GRUB host tools come from the system /usr/bin or m4-grub's build.
if [ -z "${REPO:-}" ]; then
    REPO="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/../.." && pwd)"
fi
export REPO
M4_TOOLS="${M4_TOOLS:-$REPO/data/processed/tools/iso/root}"
export M4_TOOLS
export PATH="$M4_TOOLS/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
export LD_LIBRARY_PATH="$M4_TOOLS/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export MTOOLS_SKIP_CHECK="${MTOOLS_SKIP_CHECK:-1}"
# Reproducible builds: mtools (and other tools honoring SOURCE_DATE_EPOCH)
# use a fixed epoch for FAT directory timestamps; mkfs.fat uses --invariant.
# 1980-01-01T00:00:00Z is the FAT timestamp epoch and is accepted everywhere.
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-315532800}"
