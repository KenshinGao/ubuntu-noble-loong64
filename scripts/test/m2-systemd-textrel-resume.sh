#!/usr/bin/env bash
# T52 continuation: resume the interrupted systemd PIE build in the existing
# configured source tree.  Unlike m2-systemd-textrel-build.sh this script never
# deletes the build tree and uses dpkg-buildpackage -nc (no clean).
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUTROOT="${OUTROOT:-$REPO/data/processed/m2-t52/systemd}"
SRC="$OUTROOT/src"
OBJ="$SRC/obj-loongarch64-linux-gnu"
LOG="${M2_T52_BUILD_LOG:-$REPO/reports/work/m2-systemd-textrel-build.log}"
W3="$REPO/data/processed/w3-build"
TARGET_SYSROOT="${TARGET_SYSROOT:-$W3/target-sysroot}"
T="$W3/systemd/tools/dh-nss"

[ -f "$OBJ/build.ninja" ] || { echo "ERROR: configured build tree missing: $OBJ" >&2; exit 1; }
[ -f "$SRC/debian/rules" ] || { echo "ERROR: source tree missing: $SRC" >&2; exit 1; }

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

echo "=== T52 resume started $(date -Is) ===" | tee -a "$LOG"
cd "$SRC"
dpkg-buildpackage -a loong64 -d -b -nc -uc -us -j2 >> "$LOG" 2>&1
rc=$?
echo "T52_RESUME_DPKG_RC=$rc" | tee -a "$LOG"
[ "$rc" -eq 0 ] || exit "$rc"

echo "== verify Meson PIE option ==" | tee -a "$LOG"
meson configure "$OBJ" 2>/dev/null | grep -Eq '^\s*b_pie\s+true\b' \
  || { echo "ERROR: Meson b_pie is not true" | tee -a "$LOG"; exit 1; }
meson configure "$OBJ" 2>/dev/null | grep -E '^\s*(b_pie|b_lto)\b' | tee -a "$LOG" || true

echo "== verify candidate debs contain no DT_TEXTREL ==" | tee -a "$LOG"
python3 - "$OUTROOT" <<'PY' | tee -a "$LOG"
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
echo "M2_SYSTEMD_T52_BUILD_OK" | tee -a "$LOG"
