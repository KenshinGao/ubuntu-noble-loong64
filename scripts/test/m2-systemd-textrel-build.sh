#!/usr/bin/env bash
# T52: clean rebuild systemd 255.4 with Meson b_pie=true to eliminate
# DT_TEXTREL in the T46 executables.  Output goes to an isolated candidate
# directory; accepted T46 artifacts under w3-build/systemd are untouched.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUTROOT="${OUTROOT:-$REPO/data/processed/m2-t52/systemd}"
SRC="$OUTROOT/src"
LOG="${M2_T52_BUILD_LOG:-$REPO/reports/work/m2-systemd-textrel-build.log}"
DSC="${DSC:-$REPO/data/raw/w3/systemd/systemd_255.4-1ubuntu8.19.dsc}"
T46SRC="$REPO/data/processed/w3-build/systemd/src"
W3="$REPO/data/processed/w3-build"
TARGET_SYSROOT="${TARGET_SYSROOT:-$W3/target-sysroot}"

case "$OUTROOT" in
  "$REPO/data/processed/w3-build/systemd"|"$REPO/data/processed/w3-build/systemd/"*)
    echo "ERROR: refusing to overwrite accepted T46 systemd output: $OUTROOT" >&2; exit 1 ;;
  "$REPO/data/processed/"*) : ;;
  *) echo "ERROR: OUTROOT must be under $REPO/data/processed: $OUTROOT" >&2; exit 1 ;;
esac
[ -f "$DSC" ] || { echo "ERROR: missing systemd dsc: $DSC" >&2; exit 1; }
[ -x "$REPO/data/processed/w3-build/systemd/tools/dh-nss/usr/bin/dh_installnss" ] || {
  echo "ERROR: missing workspace dh-nss tool" >&2; exit 1
}
mkdir -p "$(dirname "$LOG")" "$OUTROOT"
exec > >(tee "$LOG") 2>&1

echo "# M2 T52 systemd 255.4 PIE rebuild"
echo "date: $(date -Is)"
echo "outroot: $OUTROOT"
echo "dsc: $DSC"
echo

rm -rf "$OUTROOT"
mkdir -p "$OUTROOT"
echo "== extract fresh systemd source =="
dpkg-source -x "$DSC" "$SRC"
cd "$SRC"
echo
echo "== apply T46 + T52 source patches =="
for p in \
  0001-debian-enable-loong64-seccomp.patch \
  0005-enable-cross-dbus-interfaces.patch \
  0006-enable-pie-for-loong64-cross.patch; do
  echo "--- patch $p"
  patch -p1 < "$REPO/patches/systemd/$p"
done
grep -n -- '-Db_pie=true' debian/rules
echo

T="$W3/systemd/tools/dh-nss"
export TARGET_SYSROOT
export PATH="$REPO/reports/work/toolchain-cross-bin:$T/usr/bin:$PATH"
export PERL5LIB="$T/usr/share/perl5${PERL5LIB:+:$PERL5LIB}"
export DH_AUTOSCRIPTDIR="$T/usr/share/debhelper/autoscripts"
export DEB_BUILD_PROFILES='nocheck nodoc stage1 noinsttest'
export DEB_BUILD_OPTIONS='nocheck nodoc'
export DEB_CPPFLAGS_APPEND="-I$TARGET_SYSROOT/usr/include -I$TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"
export DEB_LDFLAGS_APPEND="-L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"
export DEB_CFLAGS_APPEND='-Wno-error=shift-overflow'
export DEB_CXXFLAGS_APPEND='-Wno-error=shift-overflow'
export QEMU_LD_PREFIX="${QEMU_LD_PREFIX:-/usr/loongarch64-linux-gnu}"
export QEMU_SET_ENV="LD_LIBRARY_PATH=$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"

echo "== clean build (JOBS=2) =="
dpkg-buildpackage -a loong64 -d -b -uc -us -j2
echo
echo "== verify Meson PIE option =="
if ! meson configure "$SRC/obj-loongarch64-linux-gnu" 2>/dev/null | grep -Eq '^\s*b_pie\s+true\b'; then
  echo "ERROR: Meson b_pie is not true" >&2
  exit 1
fi
meson configure "$SRC/obj-loongarch64-linux-gnu" 2>/dev/null | grep -E '^\s*(b_pie|b_lto)\b' || true
echo
echo "== verify candidate debs contain no DT_TEXTREL =="
python3 - "$OUTROOT" <<'PY'
import os, shutil, subprocess, sys
from pathlib import Path
out = Path(sys.argv[1])
debs = sorted(out.glob('*.deb'))
print(f"deb_count={len(debs)}")
for d in debs:
    print(f"  {d.name}")
if len(debs) != 19:
    print("ERROR: expected 19 candidate .deb packages")
    sys.exit(1)
root = out / 'verify-root'
if root.exists():
    shutil.rmtree(root)
for d in debs:
    subprocess.run(['dpkg-deb', '-x', str(d), str(root)], check=True)
elf_count = 0
textrel = []
for dirpath, _, fns in os.walk(root):
    for fn in fns:
        p = Path(dirpath) / fn
        if p.is_symlink() or not p.is_file():
            continue
        try:
            with p.open('rb') as f:
                if f.read(4) != b'\x7fELF':
                    continue
        except OSError:
            continue
        elf_count += 1
        d = subprocess.check_output(['readelf', '-d', str(p)],
                                    text=True, stderr=subprocess.DEVNULL)
        if 'TEXTREL' in d:
            textrel.append(str(p.relative_to(root)))
for rel in ('usr/lib/systemd/systemd', 'usr/lib/systemd/systemd-journald',
            'usr/lib/systemd/systemd-logind', 'usr/bin/udevadm',
            'usr/lib/systemd/systemd-resolved', 'usr/bin/systemd-analyze'):
    p = root / rel
    if p.exists():
        h = subprocess.check_output(['readelf', '-h', str(p)], text=True)
        typ = [l.strip() for l in h.splitlines() if l.strip().startswith('Type:')]
        print(f"ELF_TYPE {rel}: {typ[0] if typ else '?'}")
print(f"elf_files_checked={elf_count}")
print(f"textrel_count={len(textrel)}")
for t in textrel[:100]:
    print(f"TEXTREL {t}")
if textrel:
    print("M2_SYSTEMD_T52_TEXTREL_CHECK=FAIL")
    sys.exit(1)
print("M2_SYSTEMD_T52_TEXTREL_CHECK=OK")
PY
echo
echo "M2_SYSTEMD_T52_BUILD_OK"
