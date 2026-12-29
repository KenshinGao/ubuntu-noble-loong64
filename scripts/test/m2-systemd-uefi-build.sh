#!/usr/bin/env bash
# T59: full/non-stage1 + UEFI systemd 255.4 build in an isolated output dir.
#
# Applies patches/systemd 0001 + 0002 + 0003 + 0005 + 0006 in order to a
# fresh dpkg-source -x tree, uses non-stage1 full profiles, and builds with
# the workspace dh-nss helper and workspace python3-pyelftools.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUTROOT="${W3_SYSTEMD_UEFI_OUTROOT:-$REPO/data/processed/m2-t59/systemd}"
OUTROOT="$(realpath -m "$OUTROOT")"
SRC="$OUTROOT/src"
LOG="${W3_SYSTEMD_UEFI_LOG:-$REPO/reports/work/m2-systemd-uefi-build.log}"
DSC="${W3_SYSTEMD_UEFI_DSC:-$REPO/data/raw/w3/systemd/systemd_255.4-1ubuntu8.19.dsc}"
JOBS="${W3_JOBS:-2}"
T="$REPO/data/processed/w3-build/systemd/tools/dh-nss"
S="${TARGET_SYSROOT:-$REPO/data/processed/w3-build/target-sysroot}"
PYE="$REPO/data/processed/w3-build/python-pyelftools/root/usr/lib/python3/dist-packages"

case "$OUTROOT" in
  "$REPO/data/processed/w3-build"|"$REPO/data/processed/w3-build"/*|\
  "$REPO/data/processed/m2-t52/systemd"|"$REPO/data/processed/m2-t52/systemd"/*)
    echo "ERROR: refusing to overwrite protected output path: $OUTROOT" >&2
    exit 1
    ;;
esac
[ -f "$DSC" ] || { echo "ERROR: missing dsc: $DSC" >&2; exit 1; }
[ -x "$T/usr/bin/dh_installnss" ] || { echo "ERROR: missing workspace dh-nss helper: $T" >&2; exit 1; }
[ -d "$PYE/elftools" ] || { echo "ERROR: missing workspace pyelftools: $PYE" >&2; exit 1; }
[ -d "$S" ] || { echo "ERROR: missing target sysroot: $S" >&2; exit 1; }
mkdir -p "$OUTROOT" "$(dirname "$LOG")"
: > "$LOG"
say() { echo "$*" | tee -a "$LOG"; }

say "# M2 T59 full/non-stage1 + UEFI systemd build"
say "date: $(date -Is)"
say "outroot: $OUTROOT"
say "source: $SRC"
say "log: $LOG"
say "dsc: $DSC"
say "target_sysroot: $S"
say "jobs: $JOBS"

if [ ! -d "$SRC" ]; then
  say "== fresh dpkg-source -x =="
  if ! dpkg-source -x "$DSC" "$SRC" >>"$LOG" 2>&1; then
    say "ERROR: dpkg-source -x failed"
    exit 1
  fi
else
  say "== reusing existing source tree (patches are checked idempotently) =="
fi

cd "$SRC" || { say "ERROR: cannot cd to $SRC"; exit 1; }

say "== apply patches/systemd 0001,0002,0003,0005,0006 in order =="
PATCHES=(
  0001-debian-enable-loong64-seccomp.patch
  0002-debian-enable-loong64-uefi.patch
  0003-loongarch64-efi-simd-flags-conditional.patch
  0005-enable-cross-dbus-interfaces.patch
  0006-enable-pie-for-loong64-cross.patch
)
for name in "${PATCHES[@]}"; do
  p="$REPO/patches/systemd/$name"
  if [ ! -f "$p" ]; then
    say "ERROR: missing patch: $p"
    exit 1
  fi
  # Do not use --batch for the reverse check: GNU patch --batch returns 0 for
  # an unapplied patch ("Unreversed patch detected! Ignoring -R.").
  if patch -p1 --reverse --dry-run < "$p" >/dev/null 2>&1; then
    say "systemd patch already applied: $name"
  elif patch -p1 --batch --forward --dry-run < "$p" >/dev/null 2>&1; then
    say "systemd patch applying: $name"
    if ! patch -p1 --batch --forward < "$p" >>"$LOG" 2>&1; then
      say "ERROR: failed to apply patch $name (see $LOG)"
      exit 1
    fi
  else
    say "ERROR: patch neither cleanly applicable nor already applied: $name"
    exit 1
  fi
done

grep -q -- '-Db_pie=true' debian/rules || { say "ERROR: -Db_pie=true missing"; exit 1; }
grep -q 'python3-pyelftools .*loong64' debian/control || { say "ERROR: 0002 loong64 pyelftools line missing"; exit 1; }
grep -q "loongarch64' : cc.get_supported_arguments" src/boot/efi/meson.build || {
  say "ERROR: 0003 loongarch64 EFI SIMD guard missing"; exit 1;
}
say "patch markers verified: b_pie=true, loong64 pyelftools, loongarch64 EFI SIMD guard"

say "== build environment =="
# T60: shared dpkg-shlibdeps/dh_shlibdeps wrappers now search
# $TARGET_SYSROOT/lib/loongarch64-linux-gnu as well, so the former T59 local
# wrapper is no longer needed.
export PATH="$REPO/reports/work/toolchain-cross-bin:$T/usr/bin:$PATH"
export TARGET_SYSROOT="$S"
export PERL5LIB="$T/usr/share/perl5${PERL5LIB:+:$PERL5LIB}"
export DH_AUTOSCRIPTDIR="$T/usr/share/debhelper/autoscripts"
export DEB_BUILD_PROFILES="${W3_SYSTEMD_UEFI_PROFILES:-nocheck nodoc noinsttest}"
export DEB_BUILD_OPTIONS="${W3_SYSTEMD_UEFI_OPTIONS:-nocheck nodoc}"
export DEB_CPPFLAGS_APPEND="-I$S/usr/include -I$S/usr/include/loongarch64-linux-gnu"
export DEB_LDFLAGS_APPEND="-L$S/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$S/usr/lib/loongarch64-linux-gnu"
export DEB_CFLAGS_APPEND='-Wno-error=shift-overflow'
export DEB_CXXFLAGS_APPEND='-Wno-error=shift-overflow'
export QEMU_LD_PREFIX="${QEMU_LD_PREFIX:-/usr/loongarch64-linux-gnu}"
export QEMU_SET_ENV="LD_LIBRARY_PATH=$S/usr/lib/loongarch64-linux-gnu"
export PYTHONPATH="$PYE${PYTHONPATH:+:$PYTHONPATH}"
say "DEB_BUILD_PROFILES=$DEB_BUILD_PROFILES"
say "DEB_BUILD_OPTIONS=$DEB_BUILD_OPTIONS"
say "PYTHONPATH=$PYTHONPATH"
say "PATH starts: $(printf '%s' "$PATH" | cut -d: -f1-3)"

say "== python / target pkg-config preflight =="
python3 - <<'PY' | tee -a "$LOG"
import sys
for m in ('elftools', 'jinja2', 'pefile', 'lxml'):
    try:
        mod = __import__(m)
        print(f'python {m}: OK {getattr(mod, "__version__", "")}')
    except Exception as e:
        print(f'python {m}: MISSING {e.__class__.__name__}: {e}')
PY
PC="$REPO/reports/work/toolchain-cross-bin/loongarch64-linux-gnu-pkg-config"
for m in libapparmor libiptc libcryptsetup libcurl libmicrohttpd libdw libelf \
         polkit-gobject-1 tss2-esys tss2-mu libfido2 libqrencode libseccomp \
         libkmod blkid mount fdisk libpcre2-8 audit libidn2 libselinux openssl \
         libcrypt pam p11-kit-1 libgcrypt libzstd liblz4 liblzma libacl libcap; do
  if v=$("$PC" --modversion "$m" 2>/dev/null); then
    say "pkg-config PRESENT $m $v"
  else
    say "pkg-config MISSING $m"
  fi
done

NC_FLAG=""
if [ "${W3_SYSTEMD_UEFI_NC:-0}" = 1 ]; then
  NC_FLAG="-nc"
fi
say "== dpkg-buildpackage (full non-stage1 + UEFI, -b ${NC_FLAG:-with clean}) =="
say "command: cd $SRC && dpkg-buildpackage -a loong64 -d -b $NC_FLAG -uc -us -j$JOBS"
( cd "$SRC" && dpkg-buildpackage -a loong64 -d -b $NC_FLAG -uc -us -j"$JOBS" >>"$LOG" 2>&1 )
rc=$?
say "===== EXIT systemd full/UEFI rc=$rc ====="
say "output_debs=$(find "$OUTROOT" -maxdepth 1 -name '*.deb' | wc -l)"
say "log=$LOG"
exit "$rc"
