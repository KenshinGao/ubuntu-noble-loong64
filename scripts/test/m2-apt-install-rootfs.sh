#!/usr/bin/env bash
# Install the M2 apt/gpgv closure into an isolated staging rootfs using the
# target dpkg under qemu-user chroot, producing a persistent real dpkg
# database.  No host package is installed and no shared sysroot is modified.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOTFS="${ROOTFS:-$REPO/data/processed/m2-apt-rootfs}"
BASE_ROOTFS="${BASE_ROOTFS:-$REPO/data/processed/rootfs-w3-boot}"
MANIFEST="${MANIFEST:-$REPO/reports/work/m2-apt-install-manifest.csv}"
VERIFY="${VERIFY:-$REPO/scripts/test/m2-apt-verify.sh}"
LOG="${LOG:-$REPO/reports/work/m2-apt-qemu-user-install.log}"
QEMU_STATIC="${QEMU_STATIC:-/usr/bin/qemu-loongarch64-static}"
RESET_ROOTFS="${RESET_ROOTFS:-0}"
KEEP_TEMP="${KEEP_TEMP:-0}"

mkdir -p "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1

echo "# M2 apt/gpgv dpkg install closure (qemu-user chroot)"
echo "date: $(date -Is)"
echo "rootfs: $ROOTFS"
echo "base_rootfs: $BASE_ROOTFS"
echo "manifest: $MANIFEST"
echo "verify_script: $VERIFY"
echo "reset_rootfs: $RESET_ROOTFS"
echo "keep_temp: $KEEP_TEMP"
echo

case "$ROOTFS" in
    "$REPO"/data/processed/m2-apt-rootfs|"$REPO"/data/processed/m2-apt-chrony-rootfs|"$REPO"/data/processed/m2-apt-chrony-t48-rootfs)
        ;;
    *)
        echo "ERROR: refusing to operate on rootfs outside data/processed/m2-apt-rootfs: $ROOTFS"
        exit 2
        ;;
esac

[ -x "$QEMU_STATIC" ] || { echo "ERROR: qemu-loongarch64-static missing: $QEMU_STATIC"; exit 1; }
[ -x "$BASE_ROOTFS/usr/bin/dpkg" ] || { echo "ERROR: base rootfs missing: $BASE_ROOTFS"; exit 1; }
[ -f "$MANIFEST" ] || { echo "ERROR: manifest missing: $MANIFEST"; exit 1; }
[ -f "$VERIFY" ] || { echo "ERROR: verify script missing: $VERIFY"; exit 1; }

if [ "$RESET_ROOTFS" = 1 ] && [ -e "$ROOTFS" ]; then
    echo "RESET_ROOTFS=1: removing staging rootfs $ROOTFS"
    rm -rf -- "$ROOTFS"
fi
if [ ! -d "$ROOTFS" ]; then
    echo "copying base rootfs to staging rootfs"
    cp -a "$BASE_ROOTFS" "$ROOTFS"
fi
[ -f "$ROOTFS/var/lib/dpkg/status" ] || { echo "ERROR: staging rootfs has no dpkg status"; exit 1; }
if [ -s "$ROOTFS/var/lib/dpkg/status" ]; then
    echo "ERROR: staging dpkg status is not empty; set RESET_ROOTFS=1 to rebuild from $BASE_ROOTFS"
    exit 1
fi

echo "base_status_bytes: $(wc -c < "$ROOTFS/var/lib/dpkg/status")"
echo "base_rootfs_init_sha256: $(sha256sum "$BASE_ROOTFS/init" 2>/dev/null | cut -d' ' -f1 || echo missing)"
echo

# Temporary host-arch qemu-user binary must be present inside the target
# rootfs only while we populate the dpkg database.  It is removed on success.
if [ ! -x "$ROOTFS/usr/bin/qemu-loongarch64-static" ]; then
    cp -a "$QEMU_STATIC" "$ROOTFS/usr/bin/qemu-loongarch64-static"
    chmod 755 "$ROOTFS/usr/bin/qemu-loongarch64-static"
fi

if [ -e "$ROOTFS/m2-debs" ]; then
    echo "removing stale staging directory $ROOTFS/m2-debs"
    rm -rf -- "$ROOTFS/m2-debs"
fi
mkdir -p "$ROOTFS/m2-debs"

echo "## stage debs and expected package metadata"
python3 - "$REPO" "$MANIFEST" "$ROOTFS" <<'PY'
import csv
import os
import shutil
import subprocess
import sys

repo, manifest, rootfs = sys.argv[1:4]
with open(manifest, newline="", encoding="utf-8") as fh:
    rows = list(csv.DictReader(fh))
if not rows:
    raise SystemExit("empty manifest")
deb_dir = os.path.join(rootfs, "m2-debs")
etc_dir = os.path.join(rootfs, "etc")
os.makedirs(deb_dir, exist_ok=True)
os.makedirs(etc_dir, exist_ok=True)
seen_pkgs = set()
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
    if field("Package") != row["package"]:
        raise SystemExit("package mismatch: " + row["deb_path"])
    if field("Version") != row["version"]:
        raise SystemExit("version mismatch: " + row["deb_path"])
    if field("Architecture") != row["architecture"]:
        raise SystemExit("architecture mismatch: " + row["deb_path"])
    base = os.path.basename(src)
    if base in seen_bases:
        raise SystemExit("duplicate deb basename: " + base)
    seen_bases.add(base)
    if row["package"] in seen_pkgs:
        raise SystemExit("duplicate package in manifest: " + row["package"])
    seen_pkgs.add(row["package"])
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
echo "staging_debs_in_rootfs: $(find "$ROOTFS/m2-debs" -maxdepth 1 -name '*.deb' | wc -l)"
echo

install -m 0755 "$VERIFY" "$ROOTFS/m2-apt-verify.sh"

run_target() {
    env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root LC_ALL=C \
        DEBIAN_FRONTEND=noninteractive PAGER=cat \
        chroot "$ROOTFS" /usr/bin/qemu-loongarch64-static "$@" </dev/null
}

echo "M2_APT_CONFFILE_POLICY=--force-confdef --force-confold (no --force-depends/--force-architecture)"
echo

layer_failures=0
audit_issues=0

install_layer() {
    local layer="$1"
    shift
    echo "M2_APT_LAYER_START layer=${layer} count=$#"
    for deb in "$@"; do
        echo "M2_APT_LAYER_DEB layer=${layer} deb=${deb}"
    done
    echo "M2_APT_LAYER_DPKG_OUTPUT_BEGIN layer=${layer}"
    if run_target /usr/bin/dpkg --force-confdef --force-confold -i "$@"; then
        rl_rc=0
    else
        rl_rc=$?
    fi
    echo "M2_APT_LAYER_DPKG_OUTPUT_END layer=${layer}"
    echo "M2_APT_LAYER_RC layer=${layer} rc=${rl_rc}"
    if [ "$rl_rc" -ne 0 ]; then
        layer_failures=$((layer_failures + 1))
        echo "M2_APT_LAYER_FAILED layer=${layer} rc=${rl_rc}"
    else
        echo "M2_APT_LAYER_OK layer=${layer}"
    fi
    if audit_out=$(run_target /usr/bin/dpkg --audit 2>&1); then
        audit_rc=0
    else
        audit_rc=$?
    fi
    if [ -n "$audit_out" ] || [ "$audit_rc" -ne 0 ]; then
        echo "M2_APT_LAYER_AUDIT_OUTPUT layer=${layer}"
        printf '%s\n' "$audit_out"
        echo "M2_APT_LAYER_AUDIT_RC layer=${layer} rc=${audit_rc}"
        audit_issues=$((audit_issues + 1))
    else
        echo "M2_APT_LAYER_AUDIT_CLEAN layer=${layer}"
    fi
    if installed_now=$(run_target /usr/bin/dpkg-query -W -f='${Status}\n' 2>/dev/null \
        | /usr/bin/grep -c 'install ok installed'); then
        :
    else
        installed_now=0
    fi
    echo "M2_APT_LAYER_INSTALLED layer=${layer} count=${installed_now}"
    if [ -f "$ROOTFS/etc/pam.d/common-auth" ] \
        && [ -f "$ROOTFS/etc/pam.d/common-account" ] \
        && [ -f "$ROOTFS/etc/pam.d/common-session" ] \
        && [ -f "$ROOTFS/etc/pam.d/common-password" ]; then
        echo "M2_APT_PAM_COMMON_PRESENT layer=${layer}"
    fi
    if [ -x "$ROOTFS/usr/sbin/nologin" ]; then
        echo "M2_APT_NOLOGIN_PRESENT layer=${layer}"
    fi
    if [ -x "$ROOTFS/usr/bin/logger" ]; then
        echo "M2_APT_LOGGER_PRESENT layer=${layer}"
    fi
    echo
}

cur_layer=""
layer_debs=()
while IFS=$'\t' read -r layer pkg debpath; do
    [ -n "$layer" ] || continue
    if [ -n "$cur_layer" ] && [ "$layer" != "$cur_layer" ]; then
        install_layer "$cur_layer" "${layer_debs[@]}"
        layer_debs=()
    fi
    cur_layer="$layer"
    layer_debs+=("$debpath")
done < "$ROOTFS/m2-debs/layers.tsv"
if [ "${#layer_debs[@]}" -gt 0 ]; then
    install_layer "$cur_layer" "${layer_debs[@]}"
fi

if installed=$(run_target /usr/bin/dpkg-query -W -f='${Status}\n' 2>/dev/null \
    | /usr/bin/grep -c 'install ok installed'); then
    :
else
    installed=0
fi
expected=$(wc -l < "$ROOTFS/etc/m2-apt-expected.tsv")
expected=$((expected))
echo "M2_APT_EXPECTED_PACKAGES=${expected}"
echo "M2_APT_INSTALLED_PACKAGES=${installed}"
count_failures=0
if [ "$expected" -ne "$installed" ]; then
    echo "M2_APT_COUNT_MISMATCH expected=${expected} installed=${installed}"
    count_failures=1
else
    echo "M2_APT_COUNT_MATCH expected=${expected} installed=${installed}"
fi
echo

echo "M2_APT_QEMU_USER_VERIFY_BEGIN"
if run_target /bin/sh /m2-apt-verify.sh; then
    verify_rc=0
else
    verify_rc=$?
fi
echo "M2_APT_QEMU_USER_VERIFY_RC=${verify_rc}"
verify_failures=0
if [ "$verify_rc" -ne 0 ]; then
    verify_failures=1
fi
echo

failures=$((layer_failures + audit_issues + count_failures + verify_failures))
echo "M2_APT_INSTALL_LAYER_FAILURES=${layer_failures}"
echo "M2_APT_INSTALL_AUDIT_ISSUES=${audit_issues}"
echo "M2_APT_INSTALL_COUNT_FAILURES=${count_failures}"
echo "M2_APT_INSTALL_VERIFY_FAILURES=${verify_failures}"
echo "M2_APT_INSTALL_FAILURES=${failures}"

if [ "$failures" -eq 0 ]; then
    echo "M2_APT_INSTALL_OK"
    if [ "$KEEP_TEMP" = 0 ]; then
        echo "removing staging debs and qemu-user helper from rootfs"
        rm -rf -- "$ROOTFS/m2-debs"
        rm -f -- "$ROOTFS/usr/bin/qemu-loongarch64-static"
        echo "staging_remaining=$(find "$ROOTFS" -maxdepth 3 \( -name m2-debs -o -name qemu-loongarch64-static \) | wc -l)"
    else
        echo "KEEP_TEMP=1: keeping $ROOTFS/m2-debs and $ROOTFS/usr/bin/qemu-loongarch64-static"
    fi
else
    echo "M2_APT_INSTALL_NOT_OK"
    echo "keeping staging files for diagnosis: $ROOTFS/m2-debs and $ROOTFS/usr/bin/qemu-loongarch64-static"
    echo "rerun with RESET_ROOTFS=1 before retrying"
fi

echo "M2_APT_ROOTFS=$ROOTFS"
echo "M2_APT_STATUS_BYTES=$(wc -c < "$ROOTFS/var/lib/dpkg/status")"
echo "M2_APT_MANIFEST_SHA256=$(sha256sum "$ROOTFS/etc/m2-apt-install-manifest.csv" | cut -d' ' -f1)"
echo "M2_APT_EXPECTED_SHA256=$(sha256sum "$ROOTFS/etc/m2-apt-expected.tsv" | cut -d' ' -f1)"
echo "M2_APT_ROOTFS_SIZE=$(du -sh "$ROOTFS" | cut -f1)"
echo "M2_APT_QEMU_USER_INSTALL_DONE"
if [ "$failures" -eq 0 ]; then
    exit 0
fi
exit 1
