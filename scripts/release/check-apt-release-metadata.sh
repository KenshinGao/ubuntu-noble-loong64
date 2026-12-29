#!/usr/bin/env bash
# Validate formal Ubuntu APT repository metadata (Release or InRelease).
# Usage: check-apt-release-metadata.sh [Release-or-InRelease]
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$REPO/scripts/release/release-profile.env"
. "$REPO/scripts/release/forbidden-patterns.sh"

F="${1:-$APT_REPO_DIR/dists/$APT_SUITE/Release}"
[ -f "$F" ] || { echo "ERROR: metadata file not found: $F" >&2; exit 1; }

get_field() {
    awk -v k="$1" 'BEGIN{p="^" k ":[[:space:]]*"} $0 ~ p {sub(p, ""); print; exit}' "$F" | tr -d '\r'
}
origin="$(get_field Origin)"
label="$(get_field Label)"
suite="$(get_field Suite)"
codename="$(get_field Codename)"
architectures="$(get_field Architectures)"
components="$(get_field Components)"

fail=0
ok() { printf 'APT_CHECK_OK: %s\n' "$*"; }
bad() { printf 'APT_CHECK_FAIL: %s\n' "$*"; fail=$((fail + 1)); }

[ "$origin" = "$APT_ORIGIN" ] && ok "Origin=$origin" || bad "Origin expected '$APT_ORIGIN' got '$origin'"
case "$label" in
    Ubuntu|"$APT_LABEL") ok "Label=$label" ;;
    *) bad "Label expected 'Ubuntu' or '$APT_LABEL' got '$label'" ;;
esac
[ "$suite" = "$APT_SUITE" ] && ok "Suite=$suite" || bad "Suite expected '$APT_SUITE' got '$suite'"
[ "$codename" = "$APT_CODENAME" ] && ok "Codename=$codename" || bad "Codename expected '$APT_CODENAME' got '$codename'"
if printf '%s\n' "$architectures" | tr ',' ' ' | grep -qw "$APT_ARCH"; then
    ok "Architectures=$architectures"
else
    bad "Architectures missing '$APT_ARCH': '$architectures'"
fi
[ -n "$components" ] && ok "Components=$components" || bad "Components empty"

# Scan only metadata headers, not the PGP signature armoring of InRelease.
meta_hits="$(awk '/^-----BEGIN PGP SIGNATURE-----/{exit} {print}' "$F" \
    | grep -nE "$RELEASE_FORBIDDEN_RE" 2>/dev/null || true)"
if [ -n "$meta_hits" ]; then
    bad "internal-only token in metadata header:"
    printf '%s\n' "$meta_hits"
else
    ok "no internal-only token in metadata header"
fi

echo "metadata_file=$F"
echo "expected Origin=$APT_ORIGIN Label='Ubuntu' or '$APT_LABEL' Suite=$APT_SUITE Codename=$APT_CODENAME Arch=$APT_ARCH"
if [ "$fail" -ne 0 ]; then
    echo "RELEASE_APT_METADATA_FAIL count=$fail"
    exit 1
fi
echo "RELEASE_APT_METADATA_OK"
