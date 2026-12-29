#!/bin/sh
# M2 apt/gpgv installed-rootfs verification.
#
# Runs inside the target rootfs, either under qemu-user chroot (during the
# closure build) or under the booted QEMU target.  It does not install
# anything; it verifies the real dpkg database, the apt/gpgv closures and the
# key runtime helper assumptions.  It avoids interactive input and paging.

PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
HOME=/root
export HOME
LC_ALL=C
export LC_ALL
PAGER=cat
export PAGER
DEBIAN_FRONTEND=noninteractive
export DEBIAN_FRONTEND
exec </dev/null

TAB=$(printf '\t')
EXPECTED=/etc/m2-apt-expected.tsv
failures=0

log() {
    printf '%s\n' "$*"
}

check_ok() {
    log "M2_APT_CHECK_OK=$1"
}

check_fail() {
    failures=$((failures + 1))
    log "M2_APT_CHECK_FAIL=$1 ${2:-}"
}

check_version() {
    label="$1"
    shift
    out=$("$@" 2>&1)
    rc=$?
    first=$(printf '%s\n' "$out" | /usr/bin/sed -n '1p')
    log "M2_APT_VERSION_${label}=$first"
    if [ "$rc" -eq 0 ] && [ -n "$first" ]; then
        check_ok "$label"
    else
        check_fail "$label" "rc=$rc"
        printf '%s\n' "$out"
    fi
}

log "M2_APT_VERIFY_START"
log "M2_APT_VERIFY_KERNEL=$(/bin/uname -srm 2>&1)"

arch=$(/usr/bin/dpkg --print-architecture 2>&1)
arch_rc=$?
log "M2_APT_VERIFY_ARCH=$arch"
if [ "$arch_rc" -eq 0 ] && [ "$arch" = "loong64" ]; then
    check_ok arch
else
    check_fail arch "rc=$arch_rc"
fi

check_version dpkg /usr/bin/dpkg --version
check_version apt /usr/bin/apt --version
check_version apt_cache /usr/bin/apt-cache --version
check_version apt_get /usr/bin/apt-get --version
check_version gpgv /usr/bin/gpgv --version

for spec in \
    "apt:/usr/bin/apt" \
    "apt_cache:/usr/bin/apt-cache" \
    "apt_get:/usr/bin/apt-get" \
    "gpgv:/usr/bin/gpgv" \
    "dpkg:/usr/bin/dpkg"; do
    label=${spec%%:*}
    path=${spec#*:}
    if [ -x "$path" ]; then
        check_ok "file_$label"
    else
        check_fail "file_$label" "missing $path"
    fi
done

if [ -s /usr/share/keyrings/ubuntu-archive-keyring.gpg ]; then
    check_ok keyring_usr_share
else
    check_fail keyring_usr_share "missing /usr/share/keyrings/ubuntu-archive-keyring.gpg"
fi
if [ -s /etc/apt/trusted.gpg.d/ubuntu-keyring-2018-archive.gpg ]; then
    check_ok keyring_trusted_gpg_d
else
    check_fail keyring_trusted_gpg_d "missing /etc/apt/trusted.gpg.d/ubuntu-keyring-2018-archive.gpg"
fi

if /usr/bin/getent passwd _apt >/dev/null 2>&1; then
    check_ok apt_user
else
    check_fail apt_user "getent passwd _apt failed"
fi

# dpkg --audit and dpkg -C must both be silent and succeed.
if audit_out=$(/usr/bin/dpkg --audit 2>&1); then
    audit_rc=0
else
    audit_rc=$?
fi
if [ -z "$audit_out" ] && [ "$audit_rc" -eq 0 ]; then
    check_ok dpkg_audit
else
    check_fail dpkg_audit "rc=$audit_rc"
    printf '%s\n' "$audit_out"
fi

if clean_out=$(/usr/bin/dpkg -C 2>&1); then
    clean_rc=0
else
    clean_rc=$?
fi
if [ -z "$clean_out" ] && [ "$clean_rc" -eq 0 ]; then
    check_ok dpkg_clean
else
    check_fail dpkg_clean "rc=$clean_rc"
    printf '%s\n' "$clean_out"
fi

if [ -r "$EXPECTED" ]; then
    expected=$(/usr/bin/wc -l < "$EXPECTED")
    expected=$((expected))
    log "M2_APT_EXPECTED_PACKAGES=$expected"
    check_ok expected_file
else
    expected=0
    check_fail expected_file "missing $EXPECTED"
fi

installed=$(/usr/bin/dpkg-query -W -f='${Status}\n' 2>/dev/null \
    | /usr/bin/grep -c 'install ok installed' || true)
log "M2_APT_INSTALLED_PACKAGES=$installed"
if [ "$expected" -eq "$installed" ] && [ "$expected" -gt 0 ]; then
    check_ok package_count
else
    check_fail package_count "expected=$expected installed=$installed"
fi

checked=0
mismatch=0
if [ -r "$EXPECTED" ]; then
    while IFS="$TAB" read -r pkg wantver; do
        [ -n "$pkg" ] || continue
        checked=$((checked + 1))
        got_status=$(/usr/bin/dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null)
        got_version=$(/usr/bin/dpkg-query -W -f='${Version}' "$pkg" 2>/dev/null)
        if [ "$got_status" != "install ok installed" ] || [ "$got_version" != "$wantver" ]; then
            mismatch=$((mismatch + 1))
            log "M2_APT_PACKAGE_MISMATCH pkg=$pkg expected_version=$wantver got_version=$got_version status=$got_status"
        fi
    done < "$EXPECTED"
fi
log "M2_APT_PACKAGE_CHECKED=$checked"
if [ "$mismatch" -eq 0 ] && [ "$checked" -gt 0 ]; then
    check_ok package_versions
else
    check_fail package_versions "checked=$checked mismatches=$mismatch"
fi

# Diagnostic only: apt-cache should read the real dpkg status even without
# apt package lists.  This is not counted as a failure (empty lists are
# expected in the test rootfs), but its output is kept as evidence.
apt_version=$(/usr/bin/awk -F "$TAB" '$1 == "apt" { print $2; exit }' "$EXPECTED" 2>/dev/null)
if [ -n "$apt_version" ]; then
    if policy_out=$(/usr/bin/apt-cache policy apt 2>&1); then
        policy_rc=0
    else
        policy_rc=$?
    fi
    log "M2_APT_APT_CACHE_POLICY_RC=$policy_rc"
    printf '%s\n' "$policy_out" | /usr/bin/sed 's/^/M2_APT_APT_CACHE_POLICY /'
    if [ "$policy_rc" -eq 0 ] \
        && printf '%s\n' "$policy_out" | /usr/bin/grep -q "Installed: $apt_version"; then
        check_ok apt_cache_policy
    else
        log "M2_APT_APT_CACHE_POLICY_NOTE=no installed match (diagnostic, not counted)"
    fi
fi

log "M2_APT_VERIFY_FAILURES=$failures"
if [ "$failures" -eq 0 ]; then
    log "M2_APT_VERIFY_OK"
else
    log "M2_APT_VERIFY_FAILED"
fi
log "M2_APT_VERIFY_DONE"
if [ "$failures" -eq 0 ]; then
    exit 0
fi
exit 1
