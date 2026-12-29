#!/usr/bin/env bash
# Build a fresh-install M2 apt/gpgv initramfs: base rootfs-w3-boot (empty
# dpkg database) + all 66 closure debs + guest installer + real verifier +
# wrapper + static init.  The original base rootfs is only read/copied.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BASE_ROOTFS="${BASE_ROOTFS:-$REPO/data/processed/rootfs-w3-boot}"
MANIFEST="${MANIFEST:-$REPO/reports/work/m2-apt-install-manifest.csv}"
GUEST_INSTALL="${GUEST_INSTALL:-$REPO/scripts/test/m2-apt-guest-install.sh}"
VERIFY_REAL="${VERIFY_REAL:-$REPO/scripts/test/m2-apt-verify.sh}"
WRAPPER="${WRAPPER:-$REPO/scripts/test/m2-apt-fresh-wrapper.sh}"
INIT_BIN="${INIT_BIN:-$REPO/data/processed/m2-apt-init}"
INIT_SRC="${INIT_SRC:-$REPO/scripts/test/m2-apt-init.c}"
OUT="${OUT:-$REPO/data/processed/m2-apt-fresh-initramfs.cpio.gz}"
LOG="${LOG:-$REPO/reports/work/m2-apt-fresh-initramfs.log}"
CROSS_CC="${CROSS_CC:-loongarch64-linux-gnu-gcc-13}"

mkdir -p "$(dirname "$LOG")" "$(dirname "$OUT")" "$(dirname "$INIT_BIN")"
exec > >(tee "$LOG") 2>&1

echo "# M2 apt/gpgv fresh-install initramfs build"
echo "date: $(date -Is)"
echo "base_rootfs: $BASE_ROOTFS"
echo "manifest: $MANIFEST"
echo "guest_install: $GUEST_INSTALL"
echo "verify_real: $VERIFY_REAL"
echo "wrapper: $WRAPPER"
echo "init_bin: $INIT_BIN"
echo "output: $OUT"
echo

[ -d "$BASE_ROOTFS" ] || { echo "ERROR: base rootfs missing: $BASE_ROOTFS"; exit 1; }
[ -f "$BASE_ROOTFS/usr/bin/dpkg" ] || { echo "ERROR: base rootfs has no dpkg"; exit 1; }
[ -f "$BASE_ROOTFS/var/lib/dpkg/status" ] || { echo "ERROR: base rootfs has no dpkg status"; exit 1; }
[ ! -s "$BASE_ROOTFS/var/lib/dpkg/status" ] || { echo "ERROR: base rootfs dpkg status is not empty; refusing fresh-install image"; exit 1; }
[ -f "$MANIFEST" ] || { echo "ERROR: manifest missing: $MANIFEST"; exit 1; }
[ -f "$GUEST_INSTALL" ] || { echo "ERROR: guest install script missing: $GUEST_INSTALL"; exit 1; }
[ -f "$VERIFY_REAL" ] || { echo "ERROR: real verifier missing: $VERIFY_REAL"; exit 1; }
[ -f "$WRAPPER" ] || { echo "ERROR: wrapper missing: $WRAPPER"; exit 1; }
command -v cpio >/dev/null || { echo "ERROR: cpio not found"; exit 1; }
command -v gzip >/dev/null || { echo "ERROR: gzip not found"; exit 1; }

echo "base_status_bytes: $(wc -c < "$BASE_ROOTFS/var/lib/dpkg/status")"
echo "base_init_sha256: $(sha256sum "$BASE_ROOTFS/init" | cut -d' ' -f1)"
echo "base_rootfs_entries: $(find "$BASE_ROOTFS" | wc -l)"
echo

echo "## static init"
if [ ! -x "$INIT_BIN" ]; then
    [ -f "$INIT_SRC" ] || { echo "ERROR: init source missing: $INIT_SRC"; exit 1; }
    command -v "$CROSS_CC" >/dev/null || { echo "ERROR: cross compiler not found: $CROSS_CC"; exit 1; }
    "$CROSS_CC" -static -O2 -o "$INIT_BIN" "$INIT_SRC"
fi
file "$INIT_BIN"
init_file="$(file "$INIT_BIN")"
case "$init_file" in
    *'statically linked'*) ;;
    *) echo "ERROR: init is not statically linked"; exit 1 ;;
esac
echo "init_bin_sha256: $(sha256sum "$INIT_BIN" | cut -d' ' -f1)"
echo "init_bin_bytes: $(stat -c %s "$INIT_BIN")"
echo

BUILD="$(mktemp -d "$REPO/data/processed/m2-apt-fresh-rootfs.XXXXXX")"
cleanup() {
    rc=$?
    trap - EXIT
    case "$BUILD" in
        "$REPO"/data/processed/m2-apt-fresh-rootfs.*)
            [ -n "$BUILD" ] && rm -rf -- "$BUILD"
            ;;
        *)
            echo "refusing to remove build dir outside workspace: $BUILD" >&2
            ;;
    esac
    exit "$rc"
}
trap cleanup EXIT
echo "build_dir: $BUILD"
echo

echo "## copy base rootfs"
cp -a "$BASE_ROOTFS/." "$BUILD/"
echo "copied_entries: $(find "$BUILD" | wc -l)"
echo

echo "## stage debs and metadata"
mkdir -p "$BUILD/m2-debs"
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
    raise SystemExit("empty manifest")
deb_dir = os.path.join(build, "m2-debs")
etc_dir = os.path.join(build, "etc")
os.makedirs(deb_dir, exist_ok=True)
os.makedirs(etc_dir, exist_ok=True)
seen_bases = set()
expected = []
layers = []
for row in rows:
    src = os.path.join(repo, row["deb_path"])
    if not os.path.isfile(src):
        raise SystemExit("missing deb: " + row["deb_path"])
    def field(name):
        return subprocess.run(
            ["dpkg-deb", "-f", src, name], check=True, capture_output=True, text=True
        ).stdout.strip()
    if field("Package") != row["package"] or field("Version") != row["version"] \
            or field("Architecture") != row["architecture"]:
        raise SystemExit("manifest/deb metadata mismatch: " + row["deb_path"])
    base = os.path.basename(src)
    if base in seen_bases:
        raise SystemExit("duplicate deb basename: " + base)
    seen_bases.add(base)
    shutil.copy2(src, os.path.join(deb_dir, base))
    expected.append("%s\t%s" % (row["package"], row["version"]))
    layers.append((int(row["layer"]), row["package"], "/m2-debs/" + base))
layers.sort(key=lambda x: (x[0], x[1]))
with open(os.path.join(deb_dir, "layers.tsv"), "w", encoding="utf-8") as fh:
    for layer, pkg, path in layers:
        fh.write("%d\t%s\t%s\n" % (layer, pkg, path))
with open(os.path.join(etc_dir, "m2-apt-expected.tsv"), "w", encoding="utf-8") as fh:
    fh.write("\n".join(expected) + "\n")
shutil.copy2(manifest, os.path.join(etc_dir, "m2-apt-install-manifest.csv"))
print("staged_debs=%d" % len(rows))
print("staged_layers=%s" % sorted({x[0] for x in layers}))
print("expected_packages=%d" % len(expected))
PY
echo

echo "## install guest scripts and init into the fresh build rootfs"
rm -f -- "$BUILD/init"
install -m 0755 "$INIT_BIN" "$BUILD/init"
install -m 0755 "$GUEST_INSTALL" "$BUILD/m2-apt-guest-install.sh"
install -m 0755 "$VERIFY_REAL" "$BUILD/m2-apt-verify-real.sh"
install -m 0755 "$WRAPPER" "$BUILD/m2-apt-verify.sh"
echo "guest_install_sha256: $(sha256sum "$BUILD/m2-apt-guest-install.sh" | cut -d' ' -f1)"
echo "verify_real_sha256: $(sha256sum "$BUILD/m2-apt-verify-real.sh" | cut -d' ' -f1)"
echo "wrapper_sha256: $(sha256sum "$BUILD/m2-apt-verify.sh" | cut -d' ' -f1)"
echo

echo "## pack initramfs"
( cd "$BUILD" && find . -print0 | LC_ALL=C sort -z | cpio --null -o -H newc --owner=0:0 | gzip -9 ) > "$OUT"
echo

echo "## verify archive contents"
entries="$(gzip -dc "$OUT" | cpio -it 2>/dev/null)"
entries_file="$(mktemp)"
printf '%s\n' "$entries" > "$entries_file"
for want in init m2-apt-verify.sh m2-apt-verify-real.sh m2-apt-guest-install.sh \
            m2-debs/layers.tsv etc/m2-apt-expected.tsv etc/m2-apt-install-manifest.csv; do
    grep -qxF "$want" "$entries_file" \
        || { echo "ERROR: archive is missing $want"; rm -f -- "$entries_file"; exit 1; }
done
deb_count=$(grep -cE '^m2-debs/[^/]+\.deb$' "$entries_file" || true)
echo "archive_entries: $(printf '%s\n' "$entries" | wc -l)"
echo "archive_deb_count: $deb_count"
manifest_rows=$(( $(wc -l < "$MANIFEST") - 1 ))
echo "manifest_package_rows: $manifest_rows"
[ "$deb_count" -eq "$manifest_rows" ] \
    || { echo "ERROR: archive deb count differs from manifest row count"; rm -f -- "$entries_file"; exit 1; }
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
echo "M2_APT_FRESH_INITRAMFS=$OUT"
echo "M2_APT_FRESH_INITRAMFS_SHA256=$(sha256sum "$OUT" | cut -d' ' -f1)"
echo "M2_APT_FRESH_INITRAMFS_BYTES=$(stat -c %s "$OUT")"
echo "M2_APT_FRESH_INITRAMFS_BUILT=yes"
echo "DONE"
