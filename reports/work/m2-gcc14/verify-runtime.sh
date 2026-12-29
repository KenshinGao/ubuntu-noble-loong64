#!/usr/bin/env bash
# Verify gcc-14 runtime packages needed by apt: libgcc-s1, libstdc++6,
# plus naturally produced gcc-14-base/libcc1-0/libgcc-14-dev/libstdc++-14-dev.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
D="${GCC14_BUILD_DIR:-$REPO/data/processed/w2-build/gcc-14}"
W2="${W2_BUILD_ROOT:-$REPO/data/processed/w2-build}"
OUT="${GCC14_OUT_DIR:-$REPO/reports/work/m2-gcc14}"
VERIFY="${GCC14_VERIFY_DIR:-$OUT/verify}"
mkdir -p "$OUT" "$VERIFY"
log="$OUT/verify-runtime.log"
exec > >(tee "$log") 2>&1
fail=0
note=0
pass() { echo "PASS: $*"; }
bad()  { echo "FAIL: $*"; fail=$((fail+1)); }
nnote(){ echo "NOTE: $*"; note=$((note+1)); }

expected_ver="14.2.0-4ubuntu2~24.04.2"
find_pkg() {
  local p="$1"
  find "$D" -maxdepth 1 -type f \( -name "${p}_*_loong64.deb" -o -name "${p}_*_all.deb" \) -print -quit
}
built_ver_for() {
  local p="$1" f
  if [ "$p" = "libc6" ] || [ "$p" = "libc6-dev" ]; then
    f=$(find "$W2/glibc-stage2" -maxdepth 1 -type f -name "${p}_*_loong64.deb" -print -quit)
  else
    f=$(find_pkg "$p")
  fi
  [ -n "$f" ] || return 1
  dpkg-deb -f "$f" Version
}
dep_entry() {
  # $1=Depends string, $2=package name -> matching dependency item
  # Use awk field equality so package names containing '+' are not regexes.
  printf '%s\n' "$1" | tr ',' '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | awk -v p="$2" '$1 == p { print; exit }'
}
dep_check() {
  # $1=context pkg, $2=Depends string, $3=dependency package
  local ctx="$1" deps="$2" dep="$3" entry op want built
  entry=$(dep_entry "$deps" "$dep")
  if [ -z "$entry" ]; then
    bad "$ctx: Depends lacks $dep"
    return
  fi
  if [[ "$entry" == *"("* ]]; then
    op=$(printf '%s\n' "$entry" | sed -n 's/.*(\([<>=]*\) \([^)]*\)).*/\1/p')
    want=$(printf '%s\n' "$entry" | sed -n 's/.*(\([<>=]*\) \([^)]*\)).*/\2/p')
    case "$op" in
      ">=") op=ge ;; "<=") op=le ;; "=") op=eq ;; ">>") op=gt ;; "<<") op=lt ;;
      *) bad "$ctx: cannot parse operator in '$entry'"; return ;;
    esac
    built=$(built_ver_for "$dep" || true)
    if [ -z "$built" ]; then
      bad "$ctx: no built package found for dependency $dep"
    elif dpkg --compare-versions "$built" "$op" "$want"; then
      pass "$ctx: $dep ($op $want) satisfied by built $built"
    else
      bad "$ctx: $dep ($op $want) NOT satisfied by built $built"
    fi
  else
    pass "$ctx: $dep dependency present (no version constraint)"
  fi
}

echo "# gcc-14 runtime verification"
echo "date: $(date -Is)"
echo "build_dir: $D"
echo "verify_dir: $VERIFY"
echo

# Artifact listing (all .deb/.ddeb with sha256 and metadata).
tsv="$OUT/artifacts.tsv"
{
  printf 'file\tsha256\tsize\tpackage\tversion\tarchitecture\tmulti_arch\n'
  while IFS= read -r f; do
    sha=$(sha256sum "$f" | awk '{print $1}')
    pkg=$(dpkg-deb -f "$f" Package 2>/dev/null || echo '?')
    ver=$(dpkg-deb -f "$f" Version 2>/dev/null || echo '?')
    arch=$(dpkg-deb -f "$f" Architecture 2>/dev/null || echo '?')
    ma=$(dpkg-deb -f "$f" Multi-Arch 2>/dev/null || true)
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(basename "$f")" "$sha" "$(stat -c%s "$f")" "$pkg" "$ver" "$arch" "$ma"
  done < <(find "$D" -maxdepth 1 -type f \( -name '*.deb' -o -name '*.ddeb' \) | sort)
} > "$tsv"
echo "artifact tsv: $tsv ($(($(wc -l < "$tsv") - 1)) rows)"

shopt -s nullglob
hashfiles=("$D"/*.deb "$D"/*.ddeb "$D"/*.changes "$D"/*.buildinfo)
if [ "${#hashfiles[@]}" -gt 0 ]; then
  sha256sum "${hashfiles[@]}" > "$OUT/artifacts.sha256"
  echo "artifact sha256: $OUT/artifacts.sha256"
fi
echo

for p in libgcc-s1 libstdc++6 gcc-14-base libcc1-0 libgcc-14-dev libstdc++-14-dev; do
  f=$(find_pkg "$p")
  if [ -z "$f" ]; then
    bad "missing package $p"
    continue
  fi
  echo "=== $p: $(basename "$f")"
  echo "    sha256: $(sha256sum "$f" | awk '{print $1}')"
  for fld in Package Version Architecture Multi-Arch Pre-Depends Depends Provides Breaks Replaces Conflicts Section Priority; do
    val=$(dpkg-deb -f "$f" "$fld" 2>/dev/null || true)
    [ -n "$val" ] && echo "    $fld: $val"
  done
  pkg=$(dpkg-deb -f "$f" Package)
  ver=$(dpkg-deb -f "$f" Version)
  arch=$(dpkg-deb -f "$f" Architecture)
  ma=$(dpkg-deb -f "$f" Multi-Arch 2>/dev/null || true)
  [ "$pkg" = "$p" ] || bad "$p: Package field is $pkg"
  [ "$ver" = "$expected_ver" ] || bad "$p: Version $ver != $expected_ver"
  [ "$arch" = "loong64" ] || bad "$p: Architecture $arch != loong64"
  [ "$ma" = "same" ] || bad "$p: Multi-Arch '$ma' != same"
  deps=$(dpkg-deb -f "$f" Depends 2>/dev/null || true)
  case "$p" in
    libgcc-s1)
      dpkg-deb -f "$f" Provides | grep -q "libgcc1" || bad "libgcc-s1: Provides lacks libgcc1"
      dep_check "libgcc-s1" "$deps" "gcc-14-base"
      dep_check "libgcc-s1" "$deps" "libc6"
      dpkg --compare-versions "$ver" ge 3.3.1 && pass "libgcc-s1 $ver satisfies apt's libgcc-s1 (>= 3.3.1)" || bad "libgcc-s1 version too low for apt"
      ;;
    libstdc++6)
      dep_check "libstdc++6" "$deps" "gcc-14-base"
      dep_check "libstdc++6" "$deps" "libc6"
      dep_check "libstdc++6" "$deps" "libgcc-s1"
      dpkg --compare-versions "$ver" ge 13.1 && pass "libstdc++6 $ver satisfies apt's libstdc++6 (>= 13.1)" || bad "libstdc++6 version too low for apt"
      ;;
    libcc1-0)
      dep_check "libcc1-0" "$deps" "gcc-14-base"
      dep_check "libcc1-0" "$deps" "libc6"
      dep_check "libcc1-0" "$deps" "libgcc-s1"
      dep_check "libcc1-0" "$deps" "libstdc++6"
      ;;
    gcc-14-base)
      pass "gcc-14-base $ver present"
      ;;
    libgcc-14-dev|libstdc++-14-dev)
      # every named runtime/dev dependency must be available as a built package
      while IFS= read -r entry; do
        [ -n "$entry" ] || continue
        dep=${entry%% *}
        case "$dep" in
          gcc-14-base|libgcc-s1|libstdc++6|libgcc-14-dev|libgomp1|libitm1|libatomic1|libasan8|liblsan0|libtsan2|libubsan1|libc6-dev)
            dep_check "$p" "$deps" "$dep"
            ;;
          *)
            nnote "$p: additional dependency $dep (not part of this build's package list)"
            ;;
        esac
      done < <(printf '%s\n' "$deps" | tr ',' '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
      ;;
  esac
  echo
done

# Ubuntu amd64 index reference values (from data/raw/ubuntu/noble-updates_main_amd64_Packages.xz).
echo "=== Ubuntu-amd64-index metadata comparison (informational)"
echo "    libgcc-s1      Ubuntu amd64: Depends gcc-14-base (= $expected_ver), libc6 (>= 2.35)"
echo "    libstdc++6     Ubuntu amd64: Depends gcc-14-base (= $expected_ver), libc6 (>= 2.38), libgcc-s1 (>= 4.3)"
echo "    libcc1-0       Ubuntu amd64: Depends gcc-14-base (= $expected_ver), libc6 (>= 2.15), libgcc-s1 (>= 3.0), libstdc++6 (>= 5.2)"
nnote "built libgcc-s1/libstdc++6/libcc1-0 use libc6 (>= 2.39) because W2 target-shlibs.local sets libc 6 to libc6 (>= 2.39); stricter than the amd64 index and satisfied by built libc6 2.39-0ubuntu8.14"
nnote "built libstdc++6/libcc1-0 use libgcc-s1 (>= 3.3.1), weaker than the amd64 index (>= 4.3); the built libstdc++.so.6 has GNU version-needs on libgcc_s up to GCC_4.5.0 and gcc-14 debian/libgcc-s.symbols lacks a loong64 qualifier for GCC_4.5.0. Installed here libgcc-s1 is 14.2.0, so runtime/apt works; review before publishing a repo."
echo

# Extract runtime packages and check ELF machine / SONAME / NEEDED.
echo "=== ELF / SONAME verification"
for p in libgcc-s1 libstdc++6 libcc1-0; do
  f=$(find_pkg "$p")
  [ -n "$f" ] || { bad "no $p for ELF check"; continue; }
  x="$VERIFY/$p"
  mkdir -p "$x"
  dpkg-deb -x "$f" "$x"
  echo "--- $p contents"
  dpkg-deb -c "$f" | sed -n '1,120p'
  n=0
  while IFS= read -r -d '' elf; do
    case "$(file -b "$elf")" in
      ELF*)
        n=$((n+1))
        info=$(file -b "$elf")
        machine=$(readelf -h "$elf" 2>/dev/null | awk -F: '/Machine:/{sub(/^[ \t]+/,"",$2); print $2}')
        echo "ELF: ${elf#$x} :: $info"
        echo "     Machine: $machine"
        case "$machine" in
          LoongArch*) ;;
          *) bad "$p: $elf machine '$machine' is not LoongArch" ;;
        esac
        soname=$(readelf -d "$elf" 2>/dev/null | awk -F'[][]' '/SONAME/{print $2}')
        [ -n "$soname" ] && echo "     SONAME: $soname"
        needed=$(readelf -d "$elf" 2>/dev/null | awk -F'[][]' '/NEEDED/{print $2}' | tr '\n' ' ')
        [ -n "$needed" ] && echo "     NEEDED: $needed"
        ;;
    esac
  done < <(find "$x" -type f -print0)
  [ "$n" -gt 0 ] && pass "$p contains $n LoongArch ELF file(s)" || bad "$p has no ELF files"
  echo "--- $p symlinks"
  find "$x" -type l -printf '%P -> %l\n'
  echo
done

# Key SONAME checks.
lg=$(find "$VERIFY/libgcc-s1" -name 'libgcc_s.so.1' -type f -print -quit || true)
if [ -n "$lg" ] && readelf -d "$lg" | grep -q 'SONAME.*libgcc_s.so.1'; then
  pass "libgcc-s1 provides /usr/lib/loongarch64-linux-gnu/libgcc_s.so.1 with SONAME libgcc_s.so.1"
else
  bad "libgcc-s1 libgcc_s.so.1 SONAME not found"
fi
ls_=$(find "$VERIFY/libstdc++6" -name 'libstdc++.so.6*' -type f -print -quit || true)
if [ -n "$ls_" ] && readelf -d "$ls_" | grep -q 'SONAME.*libstdc++.so.6'; then
  pass "libstdc++6 provides $(basename "$ls_") with SONAME libstdc++.so.6"
else
  bad "libstdc++6 libstdc++.so.6 SONAME not found"
fi

echo
echo "=== apt dependency-name check"
for name in libgcc-s1 libstdc++6; do
  f=$(find_pkg "$name")
  if [ -n "$f" ] && [ "$(dpkg-deb -f "$f" Package)" = "$name" ] && [ "$(dpkg-deb -f "$f" Architecture)" = "loong64" ]; then
    pass "target package named $name (loong64) exists for apt Depends"
  else
    bad "target package named $name (loong64) NOT found"
  fi
done

echo
echo "=== symbol-version evidence (libgcc_s.needs)"
for f in "$VERIFY/libgcc-s1/usr/lib/loongarch64-linux-gnu/libgcc_s.so.1" \
         "$VERIFY/libstdc++6/usr/lib/loongarch64-linux-gnu/libstdc++.so.6.0.33"; do
  [ -f "$f" ] || continue
  echo "--- ${f#$VERIFY/}"
  readelf -V "$f" 2>/dev/null | sed -n '/Version needs section/,$p' | grep -E 'File:|Name: (GLIBC|GCC)_' | head -60
done

echo
echo "SUMMARY: pass-fail=$fail informational-notes=$note"
if [ "$fail" -eq 0 ]; then
  echo "RESULT: ALL CHECKS PASSED"
else
  echo "RESULT: $fail CHECK(S) FAILED"
fi
exit "$fail"
