#!/usr/bin/env bash
# Build the M2 apt/gpgv verification initramfs from the installed staging
# rootfs (the rootfs must already have the real dpkg database created by
# m2-apt-install-rootfs.sh).  The original M1/W3 rootfs is never modified.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOTFS="${ROOTFS:-$REPO/data/processed/m2-apt-rootfs}"
INIT_SRC="${INIT_SRC:-$REPO/scripts/test/m2-apt-init.c}"
INIT_BIN="${INIT_BIN:-$REPO/data/processed/m2-apt-init}"
VERIFY="${VERIFY:-$REPO/scripts/test/m2-apt-verify.sh}"
OUT="${OUT:-$REPO/data/processed/m2-apt-initramfs.cpio.gz}"
LOG="${LOG:-$REPO/reports/work/m2-apt-initramfs.log}"
CROSS_CC="${CROSS_CC:-loongarch64-linux-gnu-gcc-13}"

mkdir -p "$(dirname "$LOG")" "$(dirname "$INIT_BIN")" "$(dirname "$OUT")"
exec > >(tee "$LOG") 2>&1

echo "# M2 apt/gpgv verification initramfs build"
echo "date: $(date -Is)"
echo "rootfs: $ROOTFS"
echo "init_src: $INIT_SRC"
echo "init_bin: $INIT_BIN"
echo "verify_script: $VERIFY"
echo "output: $OUT"
echo

case "$ROOTFS" in
    "$REPO"/data/processed/m2-apt-rootfs|"$REPO"/data/processed/m2-apt-chrony-rootfs|"$REPO"/data/processed/m2-apt-chrony-t48-rootfs)
        ;;
    *)
        echo "ERROR: refusing to operate on rootfs outside data/processed/m2-apt-rootfs: $ROOTFS"
        exit 2
        ;;
esac

[ -d "$ROOTFS" ] || { echo "ERROR: rootfs missing: $ROOTFS"; exit 1; }
[ -f "$ROOTFS/var/lib/dpkg/status" ] || { echo "ERROR: dpkg status missing"; exit 1; }
[ -s "$ROOTFS/var/lib/dpkg/status" ] || { echo "ERROR: dpkg status is empty; run m2-apt-install-rootfs.sh first"; exit 1; }
[ ! -e "$ROOTFS/m2-debs" ] || { echo "ERROR: staging /m2-debs still present in rootfs; complete the install script cleanup first"; exit 1; }
[ ! -e "$ROOTFS/usr/bin/qemu-loongarch64-static" ] || { echo "ERROR: qemu-user helper still present in rootfs; complete the install script cleanup first"; exit 1; }
[ -f "$ROOTFS/etc/m2-apt-expected.tsv" ] || { echo "ERROR: /etc/m2-apt-expected.tsv missing in rootfs"; exit 1; }
[ -f "$ROOTFS/etc/m2-apt-install-manifest.csv" ] || { echo "ERROR: /etc/m2-apt-install-manifest.csv missing in rootfs"; exit 1; }
[ -f "$INIT_SRC" ] || { echo "ERROR: init source missing: $INIT_SRC"; exit 1; }
[ -f "$VERIFY" ] || { echo "ERROR: verify script missing: $VERIFY"; exit 1; }
command -v cpio >/dev/null || { echo "ERROR: cpio not found"; exit 1; }
command -v gzip >/dev/null || { echo "ERROR: gzip not found"; exit 1; }
command -v "$CROSS_CC" >/dev/null || { echo "ERROR: cross compiler not found: $CROSS_CC"; exit 1; }

echo "rootfs_package_lines: $(grep -c '^Package:' "$ROOTFS/var/lib/dpkg/status")"
echo "rootfs_status_bytes: $(wc -c < "$ROOTFS/var/lib/dpkg/status")"
echo "rootfs_size: $(du -sh "$ROOTFS" | cut -f1)"
echo

echo "## compile static init"
"$CROSS_CC" -static -O2 -o "$INIT_BIN" "$INIT_SRC"
file "$INIT_BIN"
init_file="$(file "$INIT_BIN")"
case "$init_file" in
    *'statically linked'*) ;;
    *) echo "ERROR: init is not statically linked"; exit 1 ;;
esac
init_header="$(readelf -h "$INIT_BIN")"
case "$init_header" in
    *LoongArch*) ;;
    *) echo "ERROR: init is not a LoongArch ELF"; exit 1 ;;
esac
echo "init_bin_sha256: $(sha256sum "$INIT_BIN" | cut -d' ' -f1)"
echo "init_bin_bytes: $(stat -c %s "$INIT_BIN")"
echo

echo "## install verifier and init into the installed rootfs"
install -m 0755 "$INIT_BIN" "$ROOTFS/init"
install -m 0755 "$VERIFY" "$ROOTFS/m2-apt-verify.sh"
echo "verify_sha256: $(sha256sum "$ROOTFS/m2-apt-verify.sh" | cut -d' ' -f1)"
echo

echo "## pack initramfs"
( cd "$ROOTFS" && find . -print0 | LC_ALL=C sort -z | cpio --null -o -H newc --owner=0:0 | gzip -9 ) > "$OUT"
echo

echo "## verify archive contents"
entries="$(gzip -dc "$OUT" | cpio -it 2>/dev/null)"
entries_file="$(mktemp)"
printf '%s\n' "$entries" > "$entries_file"
for want in init m2-apt-verify.sh etc/m2-apt-expected.tsv etc/m2-apt-install-manifest.csv; do
    grep -qxF "$want" "$entries_file" \
        || { echo "ERROR: archive is missing $want"; rm -f -- "$entries_file"; exit 1; }
done
echo "archive_entries: $(printf '%s\n' "$entries" | wc -l)"
archive_init_sha256="$(gzip -dc "$OUT" | cpio -i --to-stdout init 2>/dev/null | sha256sum | cut -d' ' -f1)"
expected_init_sha256="$(sha256sum "$INIT_BIN" | cut -d' ' -f1)"
echo "archive_root_init_sha256: $archive_init_sha256"
echo "expected_init_sha256: $expected_init_sha256"
[ "$archive_init_sha256" = "$expected_init_sha256" ] \
    || { echo "ERROR: /init in the archive does not match the compiled static init"; rm -f -- "$entries_file"; exit 1; }
rm -f -- "$entries_file"
echo

ls -lh "$OUT"
echo "initramfs_bytes: $(stat -c %s "$OUT")"
echo "initramfs_sha256: $(sha256sum "$OUT" | cut -d' ' -f1)"
echo "M2_APT_INITRAMFS=$OUT"
echo "M2_APT_INITRAMFS_SHA256=$(sha256sum "$OUT" | cut -d' ' -f1)"
echo "M2_APT_INITRAMFS_BYTES=$(stat -c %s "$OUT")"
echo "M2_APT_INITRAMFS_BUILT=yes"
echo "DONE"
