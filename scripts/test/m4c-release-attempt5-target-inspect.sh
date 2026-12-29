#!/usr/bin/env bash
# Read-only inspection of an installed T64 target image for T94/T95/T96:
# fstab, GRUB, dpkg database, stock chrony drop-ins, and absence of
# installer/verify payload and units; target label and internal-label checks.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMG="${1:-}"
OUT="${2:-}"
if [ -z "$IMG" ] || [ -z "$OUT" ]; then
    echo "usage: $0 <target-image> <output-file>" >&2
    exit 2
fi
[ -f "$IMG" ] || { echo "ERROR: target image missing: $IMG" >&2; exit 1; }
command -v losetup >/dev/null || { echo "ERROR: losetup missing" >&2; exit 1; }
command -v debugfs >/dev/null || { echo "ERROR: debugfs missing" >&2; exit 1; }

TMP="$(mktemp -d)"
LOOP=""
cleanup() {
    [ -n "$LOOP" ] && losetup -d "$LOOP" 2>/dev/null || true
    rm -rf -- "$TMP"
}
trap cleanup EXIT
LOOP="$(losetup -r -P --find --show "$IMG")" || { echo "ERROR: losetup failed" >&2; exit 1; }
ROOT="${LOOP}p2"
[ -b "$ROOT" ] || ROOT="${LOOP}2"
[ -b "$ROOT" ] || { echo "ERROR: target root partition device missing" >&2; exit 1; }

REF_RELEASE_DIR="${M4C_T96_REF_RELEASE_DIR:-$REPO/data/processed/release-final/ubuntu-24.04-live-server-loong64}"
REF_STATUS="$REF_RELEASE_DIR/rootfs/var/lib/dpkg/status"
REF_LOCALE="$REF_RELEASE_DIR/rootfs/usr/bin/locale-check"
REF_REPO="$REF_RELEASE_DIR/rootfs/var/lib/ubuntu-apt/repo"
REF_PACKAGES="$REF_REPO/dists/noble/main/binary-loong64/Packages"
REF_BASE_DEB="$REF_REPO/pool/main/b/base-files/base-files_13ubuntu10_loong64.deb"
REF_INRELEASE="$REF_REPO/dists/noble/InRelease"
REF_KEYRING="$REF_RELEASE_DIR/rootfs/usr/share/keyrings/ubuntu-noble-loong64-archive-keyring.gpg"
STATUS_FILE="$TMP/dpkg-status"
debugfs -R "dump /var/lib/dpkg/status $STATUS_FILE" "$ROOT" >/dev/null 2>&1 || true

fstab="$(debugfs -R 'cat /etc/fstab' "$ROOT" 2>/dev/null || true)"
grub="$(debugfs -R 'cat /boot/grub/grub.cfg' "$ROOT" 2>/dev/null || true)"

state() {
    local p="$1"
    if debugfs -R "stat $p" "$ROOT" 2>&1 | grep -q 'File not found'; then
        echo absent
    else
        echo present
    fi
}

pkg_count=0
installed_count=0
other_count=0
status_sha="missing"
if [ -s "$STATUS_FILE" ]; then
    pkg_count="$(grep -c '^Package:' "$STATUS_FILE" || true)"
    installed_count="$(grep -c '^Status: install ok installed$' "$STATUS_FILE" || true)"
    other_count="$(grep '^Status:' "$STATUS_FILE" | grep -vc '^Status: install ok installed$' || true)"
    status_sha="$(sha256sum "$STATUS_FILE" | cut -d' ' -f1)"
fi
ref_sha="missing"
[ -f "$REF_STATUS" ] && ref_sha="$(sha256sum "$REF_STATUS" | cut -d' ' -f1)"
matches=no
[ "$status_sha" = "$ref_sha" ] && [ "$status_sha" != "missing" ] && matches=yes

fstab_root=no
printf '%s\n' "$fstab" | grep -q '^UUID=.* / ext4' && fstab_root=yes
fstab_esp=no
printf '%s\n' "$fstab" | grep -q ' /boot/efi ' && fstab_esp=yes
grub_menu=no
printf '%s\n' "$grub" | grep -q "menuentry 'Ubuntu Server'" && grub_menu=yes
grub_partuuid=no
printf '%s\n' "$grub" | grep -q 'root=PARTUUID=' && grub_partuuid=yes
grub_initrd=no
printf '%s\n' "$grub" | grep -q '^[[:space:]]*initrd ' && grub_initrd=yes

chrony_dropin_dir="$(state /etc/systemd/system/chrony.service.d)"
verify_service="$(state /etc/systemd/system/ubuntu-release-verify.service)"
verify_timer="$(state /etc/systemd/system/ubuntu-release-verify.timer)"
verify_service_want="$(state /etc/systemd/system/multi-user.target.wants/ubuntu-release-verify.service)"
verify_timer_want="$(state /etc/systemd/system/timers.target.wants/ubuntu-release-verify.timer)"
verify_payload="$(state /usr/lib/ubuntu-verify)"
installer_payload="$(state /usr/lib/ubuntu-installer)"
installer_unit="$(state /usr/lib/systemd/system/ubuntu-installer.service)"
installer_want="$(state /etc/systemd/system/multi-user.target.wants/ubuntu-installer.service)"

{
    echo "# T94 target disk inspection"
    echo "TARGET_IMAGE=$IMG"
    echo "TARGET_IMAGE_BYTES=$(stat -c %s "$IMG")"
    echo "DPKG_PACKAGE_COUNT=$pkg_count"
    echo "DPKG_INSTALLED_STATUS_COUNT=$installed_count"
    echo "DPKG_OTHER_STATUS_COUNT=$other_count"
    echo "DPKG_STATUS_SHA256=$status_sha"
    echo "RELEASE_STATUS_SHA256=$ref_sha"
    echo "DPKG_STATUS_MATCHES_RELEASE=$matches"
    echo "FSTAB_ROOT_LINE=$fstab_root"
    echo "FSTAB_ESP_PRESENT=$fstab_esp"
    echo "GRUB_MENU_UBUNTU_SERVER=$grub_menu"
    echo "GRUB_ROOT_PARTUUID=$grub_partuuid"
    echo "GRUB_INITRD_PRESENT=$grub_initrd"
    echo "CHRONY_DROPIN_DIR_PRESENT=$chrony_dropin_dir"
    echo "VERIFY_SERVICE_PRESENT=$verify_service"
    echo "VERIFY_TIMER_PRESENT=$verify_timer"
    echo "VERIFY_SERVICE_WANT_PRESENT=$verify_service_want"
    echo "VERIFY_TIMER_WANT_PRESENT=$verify_timer_want"
    echo "VERIFY_PAYLOAD_PRESENT=$verify_payload"
    echo "INSTALLER_PAYLOAD_PRESENT=$installer_payload"
    echo "INSTALLER_UNIT_PRESENT=$installer_unit"
    echo "INSTALLER_WANT_PRESENT=$installer_want"
    echo
    echo "## /etc/fstab"
    printf '%s\n' "$fstab"
    echo
    echo "## /boot/grub/grub.cfg"
    printf '%s\n' "$grub"
    echo
    echo "## /var/lib/dpkg/status (counts above; full file not copied to report)"
    echo "package_count=$pkg_count installed_status_count=$installed_count other_status_count=$other_count"
    echo
    echo "## /var/lib/dpkg/updates"
    debugfs -R 'ls -l /var/lib/dpkg/updates' "$ROOT" 2>&1 || true
    echo
    echo "## key path states"
    for p in \
        /etc/systemd/system/chrony.service.d \
        /etc/systemd/system/ubuntu-release-verify.service \
        /etc/systemd/system/ubuntu-release-verify.timer \
        /etc/systemd/system/timers.target.wants/ubuntu-release-verify.timer \
        /etc/systemd/system/multi-user.target.wants/ubuntu-release-verify.service \
        /usr/lib/ubuntu-verify \
        /usr/lib/ubuntu-installer \
        /usr/lib/systemd/system/ubuntu-installer.service \
        /etc/systemd/system/multi-user.target.wants/ubuntu-installer.service; do
        printf '%s %s\n' "$(state "$p")" "$p"
    done
} > "$OUT"

# --- T94 base-files, embedded-repo, and foreign-ELF audit ---
BASE_STATUS_FILE="$TMP/dpkg-status"
LOCALE_FILE="$TMP/locale-check"
TARGET_PACKAGES="$TMP/target-Packages"
TARGET_BASE_DEB="$TMP/target-base-files.deb"
TARGET_INRELEASE="$TMP/target-InRelease"
debugfs -R "dump /usr/bin/locale-check $LOCALE_FILE" "$ROOT" >/dev/null 2>&1 || true
debugfs -R "dump /var/lib/ubuntu-apt/repo/dists/noble/main/binary-loong64/Packages $TARGET_PACKAGES" "$ROOT" >/dev/null 2>&1 || true
debugfs -R "dump /var/lib/ubuntu-apt/repo/pool/main/b/base-files/base-files_13ubuntu10_loong64.deb $TARGET_BASE_DEB" "$ROOT" >/dev/null 2>&1 || true
debugfs -R "dump /var/lib/ubuntu-apt/repo/dists/noble/InRelease $TARGET_INRELEASE" "$ROOT" >/dev/null 2>&1 || true

python3 - "$BASE_STATUS_FILE" "$LOCALE_FILE" "$REF_LOCALE" "$TARGET_PACKAGES" "$REF_PACKAGES" "$TARGET_BASE_DEB" "$REF_BASE_DEB" "$TARGET_INRELEASE" "$REF_INRELEASE" >> "$OUT" <<'PY'
import hashlib, struct, sys
status_path, locale_path, ref_locale, tgt_pkgs, ref_pkgs, tgt_deb, ref_deb, tgt_inrel, ref_inrel = sys.argv[1:]
def sha(p):
    try:
        return hashlib.sha256(open(p,'rb').read()).hexdigest()
    except Exception:
        return 'missing'
def read(p):
    try:
        return open(p,'r',errors='replace').read()
    except Exception:
        return ''
text=read(status_path)
base={}
for block in text.split('\n\n'):
    if block.startswith('Package: base-files\n') or block=='Package: base-files':
        for line in block.splitlines():
            if ':' in line:
                k,v=line.split(':',1); base[k]=v.strip()
        break
print('TARGET_BASE_FILES_VERSION='+base.get('Version','missing'))
print('TARGET_BASE_FILES_STATUS='+base.get('Status','missing'))
print('TARGET_BASE_FILES_DEPENDS='+base.get('Depends','missing'))
print('TARGET_BASE_FILES_INSTALLED_SIZE='+base.get('Installed-Size','missing'))
machine='missing'; elf='missing'; lsha=sha(locale_path)
try:
    b=open(locale_path,'rb').read(20)
    if len(b)>=20 and b[:4]==b'\x7fELF':
        data=b[5]; machine=struct.unpack_from('<H',b,18)[0] if data==1 else (struct.unpack_from('>H',b,18)[0] if data==2 else -1); elf=f'{b[4]}:{data}'
except Exception:
    pass
print('TARGET_LOCALE_CHECK_SHA256='+lsha)
print('TARGET_LOCALE_CHECK_MACHINE='+str(machine))
print('TARGET_LOCALE_CHECK_ELF_CLASS_DATA='+elf)
print('TARGET_LOCALE_CHECK_LOONGARCH='+('yes' if machine==258 else 'no'))
print('TARGET_LOCALE_CHECK_MATCHES_RELEASE='+('yes' if lsha==sha(ref_locale) else 'no'))
tp=read(tgt_pkgs); pkg={}
for block in tp.split('\n\n'):
    if block.startswith('Package: base-files\n') or block=='Package: base-files':
        for line in block.splitlines():
            if ':' in line:
                k,v=line.split(':',1); pkg[k]=v.strip()
        break
print('TARGET_REPO_PACKAGES_BASE_FILES_SHA256='+pkg.get('SHA256','missing'))
print('TARGET_REPO_PACKAGES_BASE_FILES_SIZE='+pkg.get('Size','missing'))
print('TARGET_REPO_BASE_FILES_POOL_SHA256='+sha(tgt_deb))
print('TARGET_REPO_BASE_FILES_POOL_MATCHES_CLEAN='+('yes' if sha(tgt_deb)==sha(ref_deb) else 'no'))
print('TARGET_REPO_BASE_FILES_PACKAGES_MATCHES_CLEAN='+('yes' if pkg.get('SHA256','missing')==sha(ref_deb) else 'no'))
print('TARGET_REPO_PACKAGES_MATCHES_RELEASE='+('yes' if sha(tgt_pkgs)==sha(ref_pkgs) else 'no'))
print('TARGET_REPO_INRELEASE_MATCHES_RELEASE='+('yes' if sha(tgt_inrel)==sha(ref_inrel) else 'no'))
PY

if gpgv --keyring "$REF_KEYRING" "$TARGET_INRELEASE" >/tmp/m4c-t70-target-gpgv.$$ 2>&1; then
    echo "TARGET_REPO_INRELEASE_SIGNATURE=good" >> "$OUT"
else
    echo "TARGET_REPO_INRELEASE_SIGNATURE=bad" >> "$OUT"
fi
sed 's/^/# gpgv: /' /tmp/m4c-t70-target-gpgv.$$ >> "$OUT"
rm -f /tmp/m4c-t70-target-gpgv.$$

# Full target-root ELF scan via debugfs read-only extraction
RD_LOG="$TMP/rdump.log"
mkdir -p "$TMP/root"
if debugfs -R "rdump / $TMP/root" "$ROOT" > "$RD_LOG" 2>&1; then
    TARGET_RDUMP_OK=yes
else
    TARGET_RDUMP_OK=no
fi
python3 - "$TMP/root" "$TARGET_RDUMP_OK" >> "$OUT" <<'PY'
import os, stat, struct, sys
root=sys.argv[1]; ok=sys.argv[2]
counts={}; foreign=[]; elfs=0; regular=0
if ok=='yes':
    for dp,dn,fn in os.walk(root):
        for n in fn:
            p=os.path.join(dp,n)
            try: st=os.lstat(p)
            except OSError: continue
            if not stat.S_ISREG(st.st_mode): continue
            regular+=1
            try:
                with open(p,'rb') as f: b=f.read(20)
            except OSError: continue
            if len(b)>=20 and b[:4]==b'\x7fELF':
                elfs+=1; data=b[5]
                machine=struct.unpack_from('<H',b,18)[0] if data==1 else (struct.unpack_from('>H',b,18)[0] if data==2 else -1)
                counts[machine]=counts.get(machine,0)+1
                if machine!=258: foreign.append((p,machine))
print('TARGET_RDUMP_OK='+ok)
print('TARGET_REGULAR_FILES='+str(regular))
print('TARGET_ELF_FILES='+str(elfs))
print('TARGET_ELF_MACHINE_COUNTS='+','.join(f'{k}:{v}' for k,v in sorted(counts.items())))
print('TARGET_FOREIGN_ELF_COUNT='+str(len(foreign)))
for p,m in foreign[:20]: print(f'TARGET_FOREIGN_ELF={m}:{p}')
PY

# T95/T96 target label fields. These are read only from the already-extracted
# target root; no target or candidate artifact is modified. Upstream matches
# previously classified by T93/T95 (udev hwdb model strings, dpkg DEP17 M4
# comments, and the installer error phrase "full systemd") are excluded from
# the internal-label counts.
python3 - "$TMP/root" "$TARGET_RDUMP_OK" >> "$OUT" <<'PY'
import os, re, stat, sys
root=sys.argv[1]; ok=sys.argv[2]

def read_text(rel):
    for candidate in (rel,):
        try:
            with open(os.path.join(root, candidate), 'r', errors='replace') as f:
                return f.read()
        except OSError:
            pass
    return ''

def first_field(text, key):
    prefix=key+':'
    for line in text.splitlines():
        if line.startswith(prefix):
            return line.split(':',1)[1].strip()
    return ''

hostname=read_text('etc/hostname').strip()
osrel=read_text('usr/lib/os-release') or read_text('etc/os-release')
pretty=''
for line in osrel.splitlines():
    if line.startswith('PRETTY_NAME='):
        pretty=line.split('=',1)[1].strip().strip('"')
        break
issue=read_text('etc/issue')
release=read_text('var/lib/ubuntu-apt/repo/dists/noble/Release')
description=first_field(release, 'Description')

label_re=re.compile(r'(^|[^A-Za-z0-9])(M[1-4]|T[0-9]{2}|m4c|M4C|m4-live|m4-grub|m2-systemd|loong64-m2|full systemd)([^A-Za-z0-9]|$)')
path_hits=set()
content_hits=0
if ok=='yes':
    for dp,dn,fn in os.walk(root):
        rel_dp=os.path.relpath(dp, root)
        for name in dn + fn:
            rel=name if rel_dp=='.' else os.path.join(rel_dp, name)
            if label_re.search(rel):
                path_hits.add(rel)
        for name in fn:
            p=os.path.join(dp, name)
            rel=name if rel_dp=='.' else os.path.join(rel_dp, name)
            if 'usr/lib/udev/hwdb.d/' in rel:
                continue
            try:
                if not stat.S_ISREG(os.lstat(p).st_mode):
                    continue
                with open(p, 'rb') as f:
                    head=f.read(8192)
                    if b'\x00' in head:
                        continue
                    data=head + f.read()
            except OSError:
                continue
            for line in data.decode('utf-8', errors='replace').splitlines():
                if not label_re.search(line):
                    continue
                if 'DEP17 M4' in line or 'full systemd' in line:
                    continue
                content_hits += 1

print('TARGET_HOSTNAME='+hostname)
print('TARGET_OS_PRETTY='+pretty)
print('TARGET_ISSUE_UBUNTU='+('yes' if 'Ubuntu' in issue else 'no'))
print('TARGET_REPO_RELEASE_DESCRIPTION='+description)
print('TARGET_REPO_RELEASE_DESCRIPTION_NO_LOCAL='+('yes' if description and 'local' not in description.lower() else 'no'))
print('TARGET_INTERNAL_LABEL_PATH_COUNT='+str(len(path_hits)))
print('TARGET_INTERNAL_LABEL_CONTENT_COUNT='+str(content_hits))
PY

cat "$OUT"
