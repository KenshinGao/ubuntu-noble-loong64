#!/usr/bin/env bash
# Build the dedicated M1-vm dpkg install-test initramfs.
#
# The W3 runtime rootfs is copied to a temporary build directory and is never
# modified.  Selected .deb files from manifests/w3-dpkg-install-manifest.csv
# and the guest test script are added at the initramfs root, and a new static
# /init is installed.  The resulting archive is:
#   data/processed/m1-vm-dpkg-initramfs.cpio.gz
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOTFS="${ROOTFS:-$REPO/data/processed/rootfs-w3-boot}"
MANIFEST="${MANIFEST:-$REPO/manifests/w3-dpkg-install-manifest.csv}"
TEST_SCRIPT="${TEST_SCRIPT:-$REPO/scripts/test/m1-vm-dpkg-test.sh}"
INIT_SRC="${INIT_SRC:-$REPO/scripts/test/m1-vm-dpkg-init.c}"
INIT_BIN="${INIT_BIN:-$REPO/data/processed/w3-build/m1-vm-dpkg-init}"
OUT="${OUT:-$REPO/data/processed/m1-vm-dpkg-initramfs.cpio.gz}"
LOG="${LOG:-$REPO/reports/work/m1-vm-dpkg-initramfs.log}"
FILES_LOG="${FILES_LOG:-$REPO/reports/work/m1-vm-dpkg-initramfs-files.txt}"
CROSS_CC="${CROSS_CC:-loongarch64-linux-gnu-gcc-13}"
KEEP_BUILD="${KEEP_BUILD:-0}"

mkdir -p "$(dirname "$LOG")" "$(dirname "$FILES_LOG")" "$(dirname "$INIT_BIN")" "$(dirname "$OUT")"
exec > >(tee "$LOG") 2>&1

echo "# M1-vm dpkg install initramfs build"
echo "date: $(date -Is)"
echo "repo: $REPO"
echo "rootfs: $ROOTFS"
echo "manifest: $MANIFEST"
echo "test_script: $TEST_SCRIPT"
echo "init_src: $INIT_SRC"
echo "init_bin: $INIT_BIN"
echo "output: $OUT"
echo "cross_cc: $CROSS_CC"
echo "keep_build: $KEEP_BUILD"
echo

[ -d "$ROOTFS" ] || { echo "ERROR: rootfs directory missing: $ROOTFS"; exit 1; }
[ -x "$ROOTFS/usr/bin/dpkg" ] || { echo "ERROR: rootfs dpkg missing: $ROOTFS/usr/bin/dpkg"; exit 1; }
[ -e "$ROOTFS/bin/sh" ] || { echo "ERROR: rootfs /bin/sh missing"; exit 1; }
[ -f "$ROOTFS/var/lib/dpkg/status" ] || { echo "ERROR: rootfs dpkg status missing"; exit 1; }
[ ! -s "$ROOTFS/var/lib/dpkg/status" ] || { echo "ERROR: rootfs dpkg status is not empty; refusing to build"; exit 1; }
[ -f "$MANIFEST" ] || { echo "ERROR: manifest missing: $MANIFEST"; exit 1; }
[ -f "$TEST_SCRIPT" ] || { echo "ERROR: guest test script missing: $TEST_SCRIPT"; exit 1; }
[ -f "$INIT_SRC" ] || { echo "ERROR: init source missing: $INIT_SRC"; exit 1; }
command -v cpio >/dev/null || { echo "ERROR: cpio not found"; exit 1; }
command -v gzip >/dev/null || { echo "ERROR: gzip not found"; exit 1; }
command -v python3 >/dev/null || { echo "ERROR: python3 not found"; exit 1; }
command -v "$CROSS_CC" >/dev/null || { echo "ERROR: cross compiler not found: $CROSS_CC"; exit 1; }

# Snapshot properties of the source rootfs so the log proves what was used.
echo "source_rootfs_size: $(du -sh "$ROOTFS" | cut -f1)"
echo "source_rootfs_files: $(find "$ROOTFS" | wc -l)"
echo "source_status_bytes: $(wc -c < "$ROOTFS/var/lib/dpkg/status")"
echo "source_rootfs_init_sha256: $(sha256sum "$ROOTFS/init" 2>/dev/null | cut -d' ' -f1 || echo missing)"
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

BUILD="$(mktemp -d "$REPO/data/processed/m1-vm-dpkg-rootfs.XXXXXX")"
cleanup() {
    rc=$?
    trap - EXIT
    if [ "${KEEP_BUILD}" = 1 ]; then
        echo "kept build directory: $BUILD"
    else
        case "$BUILD" in
            "$REPO"/data/processed/m1-vm-dpkg-rootfs.*)
                if [ -n "$BUILD" ] && [ "$BUILD" != "$ROOTFS" ]; then
                    rm -rf -- "$BUILD"
                fi
                ;;
            *)
                echo "refusing to remove build directory outside the workspace: $BUILD" >&2
                ;;
        esac
    fi
    exit "$rc"
}
trap cleanup EXIT
echo "build_dir: $BUILD"
echo

echo "## copy rootfs (the source rootfs is not modified)"
cp -a "$ROOTFS/." "$BUILD/"
echo "copied_files: $(find "$BUILD" | wc -l)"
echo

echo "## install init and test script"
rm -f -- "$BUILD/init"
install -m 0755 "$INIT_BIN" "$BUILD/init"
install -m 0755 "$TEST_SCRIPT" "$BUILD/m1-vm-dpkg-test.sh"
mkdir -p "$BUILD/m1-debs"
echo

echo "## select and copy packages from the manifest"
python3 - "$REPO" "$MANIFEST" "$BUILD" <<'PY'
import csv
import os
import shutil
import subprocess
import sys

repo, manifest, build = sys.argv[1:4]
with open(manifest, newline="", encoding="utf-8") as fh:
    rows = list(csv.DictReader(fh))
if not rows:
    sys.exit("empty manifest")

required = {"layer", "package", "version", "architecture", "deb_path"}
missing_cols = required - set(rows[0].keys())
if missing_cols:
    sys.exit(f"manifest missing columns: {sorted(missing_cols)}")

deb_dir = os.path.join(build, "m1-debs")
os.makedirs(deb_dir, exist_ok=True)
by_base = {}
layer_lines = []
layer_order = []
for row in rows:
    layer = int(row["layer"])
    pkg = row["package"].strip()
    deb_path = row["deb_path"].strip()
    src = os.path.join(repo, deb_path)
    if not os.path.isfile(src):
        sys.exit(f"manifest deb missing: {deb_path}")
    actual_pkg = subprocess.run(
        ["dpkg-deb", "-f", src, "Package"], check=True, capture_output=True, text=True
    ).stdout.strip()
    actual_arch = subprocess.run(
        ["dpkg-deb", "-f", src, "Architecture"], check=True, capture_output=True, text=True
    ).stdout.strip()
    if actual_pkg != pkg:
        sys.exit(f"manifest package mismatch for {deb_path}: {pkg} != {actual_pkg}")
    if actual_arch != row["architecture"].strip():
        sys.exit(f"manifest architecture mismatch for {deb_path}: {actual_arch}")
    base = os.path.basename(deb_path)
    if base in by_base:
        sys.exit(f"duplicate deb basename in manifest: {base}")
    by_base[base] = True
    shutil.copy2(src, os.path.join(deb_dir, base))
    if layer_order and layer < layer_order[-1]:
        sys.exit("manifest layers are not in ascending order")
    if not layer_order or layer_order[-1] != layer:
        layer_order.append(layer)
    layer_lines.append(f"{layer}\t{pkg}\t/m1-debs/{base}")

layers_path = os.path.join(deb_dir, "layers.tsv")
with open(layers_path, "w", encoding="utf-8") as fh:
    for line in layer_lines:
        fh.write(line + "\n")
print(f"manifest_packages: {len(rows)}")
print(f"manifest_layers: {layer_order}")
print(f"layers_tsv: {layers_path}")
PY
echo

{
    echo "# Self-created content in the M1-vm dpkg initramfs (paths relative to initramfs root)"
    echo "# date: $(date -Is)"
    echo "# columns: bytes  sha256  path"
    for rel in init m1-vm-dpkg-test.sh m1-debs/layers.tsv; do
        printf '%10s  %s  %s\n' \
            "$(stat -c %s "$BUILD/$rel")" \
            "$(sha256sum "$BUILD/$rel" | cut -d' ' -f1)" \
            "/$rel"
    done
    for deb in "$BUILD"/m1-debs/*.deb; do
        printf '%10s  %s  %s\n' \
            "$(stat -c %s "$deb")" \
            "$(sha256sum "$deb" | cut -d' ' -f1)" \
            "/m1-debs/$(basename "$deb")"
    done
} > "$FILES_LOG"
echo "## self-created content list and sizes"
cat "$FILES_LOG"
echo "self_created_bytes_total: $(awk '{s+=$1} END {print s}' "$FILES_LOG")"
echo "self_created_deb_count: $(find "$BUILD/m1-debs" -maxdepth 1 -name '*.deb' | wc -l)"
echo

echo "## pack initramfs"
( cd "$BUILD" && find . -print0 | LC_ALL=C sort -z | cpio --null -o -H newc --owner=0:0 | gzip -9 ) > "$OUT"
echo

echo "## verify archive contents"
entries="$(gzip -dc "$OUT" | cpio -it 2>/dev/null)"
entries_file="$(mktemp)"
printf '%s\n' "$entries" > "$entries_file"
for want in init m1-vm-dpkg-test.sh m1-debs/layers.tsv; do
    grep -qxF "$want" "$entries_file" \
        || { echo "ERROR: archive is missing $want"; exit 1; }
done
for deb in "$BUILD"/m1-debs/*.deb; do
    want="m1-debs/$(basename "$deb")"
    grep -qxF "$want" "$entries_file" \
        || { echo "ERROR: archive is missing $want"; exit 1; }
done
echo "archive_entries: $(printf '%s\n' "$entries" | wc -l)"
archive_init_sha256="$(gzip -dc "$OUT" | cpio -i --to-stdout init 2>/dev/null | sha256sum | cut -d' ' -f1)"
expected_init_sha256="$(sha256sum "$INIT_BIN" | cut -d' ' -f1)"
echo "archive_root_init_sha256: $archive_init_sha256"
echo "expected_init_sha256: $expected_init_sha256"
[ "$archive_init_sha256" = "$expected_init_sha256" ] \
    || { echo "ERROR: /init in the archive does not match the compiled static init"; exit 1; }
echo

ls -lh "$OUT"
echo "initramfs_bytes: $(stat -c %s "$OUT")"
echo "initramfs_sha256: $(sha256sum "$OUT" | cut -d' ' -f1)"
echo "M1_VM_DPKG_INITRAMFS=$OUT"
echo "M1_VM_DPKG_INITRAMFS_BYTES=$(stat -c %s "$OUT")"
echo "M1_VM_DPKG_INITRAMFS_SHA256=$(sha256sum "$OUT" | cut -d' ' -f1)"
echo "M1_VM_DPKG_INITRAMFS_PACKAGES=$(find "$BUILD/m1-debs" -maxdepth 1 -name '*.deb' | wc -l)"
echo "M1_VM_DPKG_INITRAMFS_BUILT=yes"
rm -f -- "$entries_file"
echo "DONE"
