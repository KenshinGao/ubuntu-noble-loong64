# M2 shared runtime/build dependency chain — report

> **Update (2026-12-27 ~17:15, Asia/Shanghai):** `unbound` 1.19.2-1ubuntu3.12,
> `gnutls28` 3.8.3-1.1ubuntu3.6 and `chrony` 4.5-1ubuntu4.2 have since been built and
> verified; see [m2-gnutls-chrony-report.md](m2-gnutls-chrony-report.md). Items below
> marked "fetched, not built" / "remaining" for those three are superseded. Cumulative
> sysroot additions are 44 packages / 933 files / 0 conflicts; `target-shlibs.local`
> has 21 M2 entries.

- Date: 2026-12-27 (Asia/Shanghai); owner: `m2-deps-build` (subagent of `lead`).
- Scope: shared runtime/build dependency chain needed by **both** `chrony` and `apt`
  (plus a few pieces required only by `apt` where they are part of the same closure).
  chrony and apt themselves were **not** built here.
- Workspace: `/data/dsh/ubuntu-loongarch64`. No host package manager was used, no host
  `/etc`/`/usr` changes, no SSH/remote machines, no git add/commit/reset.
- Wrap-up: at lead's request no new build was started after 16:46; all builds listed
  below are complete (`===== EXIT <pkg> rc=0 =====`); none are running.

## 0. Bottom line

- **11 source packages built** for `loong64` from Ubuntu Noble sources (35 `.deb`
  packages, all `Architecture: loong64`):
  `libunistring`, `libidn2`, `libtasn1-6`, `libbsd`, `libedit`, `libffi`, `nettle`,
  `expat`, `libevent`, `xxhash`, `p11-kit`.
- **Already available, not rebuilt**: `gmp` (`libgmp10`/`libgmp-dev`, W2 artifacts),
  `systemd`/`udev` (`libsystemd0`/`libsystemd-dev`, `libudev1`/`libudev-dev`, W3
  artifacts), `libcap-dev`, zlib/bzip2/lz4/lzma/zstd, `libseccomp-dev`,
  `libgpg-error-dev`/`libgcrypt20-dev`, `libssl-dev`, `libmd-dev`, `libncurses-dev`.
- **Fetched but not built (blocking gnutls/apt chain)**:
  `unbound` 1.19.2-1ubuntu3.12 (`libunbound8`/`libunbound-dev`) and
  `gnutls28` 3.8.3-1.1ubuntu3.6 (`libgnutls30t64`/`libgnutls28-dev`/…).
  `gnutls28` Build-Depends `libunbound-dev`, so unbound must be built first.
- **Still missing for apt (not fetched/built here)**: `libdb-dev` (source `db-defaults`
  + `db5.3`), host `triehash` (not a package build; see
  `reports/work/m2-apt-dependency-report.md`). `libxxhash-dev`/`libxxhash0` were
  identified by that report as missing and are now built and in the sysroot.
- Target sysroot was repaired **additively** (38 `.deb`s, 827 new files, 0 conflicts)
  plus one linker-script rewrite; see §4. `reports/work/toolchain-cross-bin/target-shlibs.local`
  gained 17 entries so `dh_shlibdeps` can resolve the new target libs.

## 1. Closure assessment (from local Noble indices)

Sources: `data/raw/ubuntu/noble*_Sources.gz` (release/updates/security) and the amd64
`*_Packages.xz` indices (read-only; `apt-cache show` was also used read-only for
version/filename). Versions selected are the newest in the local indices.

| Source package | Version | Why in closure | Status |
|---|---|---|---|
| `gmp` | `2:6.3.0+dfsg-2ubuntu6.1` | `nettle`/`gnutls` runtime + dev (`libgmp10`, `libgmp-dev`) | W2 artifacts already present; **not rebuilt**; runtime added to W3 sysroot (§4) |
| `nettle` | `3.9.1-2.2build1.1` | `libnettle8t64`/`libhogweed6t64`/`nettle-dev`; chrony + gnutls | **built** |
| `libunistring` | `1.1-2build1.1` | `libunistring5`/`-dev`; `libidn2`, `gnutls28`, `p11-kit` | **built** |
| `libidn2` | `2.3.7-2build1.1` | `libidn2-0`/`-dev`; `gnutls28`, chrony runtime | **built** |
| `libtasn1-6` | `4.19.0-3ubuntu0.24.04.2` | `libtasn1-6`/`-dev`; `gnutls28`, `p11-kit` | **built** |
| `p11-kit` | `0.25.3-4ubuntu2.2` | `libp11-kit0`/`-dev`; `gnutls28` (`libgnutls30t64` runtime dep) | **built** |
| `gnutls28` | `3.8.3-1.1ubuntu3.6` | `libgnutls30t64`/`libgnutls28-dev`/DANE/openssl; chrony + apt | **fetched, not built** (needs `unbound`) |
| `libedit` | `3.1-20230828-1build1` | `libedit2`/`libedit-dev`; chrony Build-Depends | **built** |
| `libffi` | `3.4.6-1build1` | `libffi8`/`libffi-dev`; `p11-kit` Build-Depends/runtime | **built** |
| `libbsd` | `0.12.1-1build1.1` | `libbsd0`/`libbsd-dev`; `libedit` Build-Depends | **built** |
| `unbound` | `1.19.2-1ubuntu3.12` | `libunbound8`/`-dev`; `gnutls28` Build-Depends (`libdane`) | **fetched, not built** |
| `libevent` | `2.1.12-stable-9ubuntu2.3` | `libevent-dev`/runtimes; `unbound` Build-Depends | **built** |
| `expat` | `2.6.1-2ubuntu0.10` | `libexpat1`/`-dev`; `unbound` Build-Depends | **built** |
| `xxhash` | `0.8.2-2build1` | `libxxhash0`/`-dev`; `apt` Build-Depends (CMake REQUIRED) | **built** (apt closure) |
| `db5.3` + `db-defaults` | `5.3.28+dfsg2-7` / `1:5.3.21ubuntu2` | `libdb-dev`; `apt` CMake `find_package(Berkeley REQUIRED)` | **missing** (apt-only; see §6) |

Key Build-Depends evidence:
- `gnutls28`: `libidn2-dev`, `libp11-kit-dev`, `libtasn1-6-dev`, `libunistring-dev`,
  `libunbound-dev`, `nettle-dev (>= 3.6)`, `libcmocka-dev <!nocheck>`,
  `libssl-dev <!nocheck>`, `bison`, `gperf`, `chrpath`, `pkg-config`.
- `p11-kit`: `libffi-dev`, `libtasn1-6-dev`, `gtk-doc-tools <!nodoc>`.
- `unbound`: `libevent-dev`, `libexpat1-dev`, `libssl-dev`, host autoconf/bison/flex/
  libtool/pkgconf; profile `pkg.unbound.libonly` removes python/swig/hiredis/nghttp2/
  protobuf/systemd/apparmor and builds only `libunbound8` + `libunbound-dev` (the
  `libunbound` variant gnutls needs).
- `libedit`: `libbsd-dev`, `libncurses-dev`; `libbsd`: `libmd-dev`;
  `libidn2`: `libunistring-dev`; `nettle`: `libgmp-dev`.
- `chrony 4.5-1ubuntu4.2` Build-Depends include `libcap-dev`, `libedit-dev`,
  `libgnutls28-dev`, `libseccomp-dev`, `nettle-dev` (all target dev packages now in
  sysroot; `libseccomp-dev` arch list excludes loong64 but target sysroot has it).
- `apt 2.8.4ubuntu0.1` Build-Depends relevant here: `libgnutls28-dev`,
  `libgcrypt20-dev`, `liblz4-dev`, `liblzma-dev`, `libseccomp-dev` (arch list excludes
  loong64), `libsystemd-dev`, `libudev-dev`, `libxxhash-dev`, `libzstd-dev`,
  `zlib1g-dev`, `libbz2-dev`, `libdb-dev`. See
  `reports/work/m2-apt-dependency-report.md` for the full apt analysis; its
  `libxxhash-dev` gap is now filled by this work.

## 2. Builds (commands, logs, outputs)

Common environment: `scripts/bootstrap/build-w3-simple.sh` exports
`TARGET_SYSROOT=data/processed/w3-build/target-sysroot`, cross wrapper `PATH`,
`DEB_CPPFLAGS_APPEND`/`DEB_LDFLAGS_APPEND`, `QEMU_LD_PREFIX`. Default profiles
`nocheck nodoc`, default options `nocheck nodoc`, `-d` cross build, `-uc -us`.
All logs are `reports/work/w3-extra-<pkg>*.log`. Artifacts (`.deb`, `.ddeb`,
`.changes`, `.buildinfo`, source tree) are under `data/processed/w3-build/<pkg>/`.

| Source:version | Command (differences from the common template shown first) | Log | Produced `.deb`s (all loong64 unless noted) |
|---|---|---|---|
| `libunistring:1.1-2build1.1` | template | `w3-extra-libunistring.log` | `libunistring5`, `libunistring-dev` |
| `libidn2:2.3.7-2build1.1` | `W3_ARCH_ONLY=1` (skip `libidn2-doc`) | `w3-extra-libidn2.log` | `libidn2-0`, `libidn2-dev`, `idn2` |
| `libtasn1-6:4.19.0-3ubuntu0.24.04.2` | `W3_ARCH_ONLY=1` (skip `libtasn1-doc`) | `w3-extra-libtasn1-6.log` | `libtasn1-6`, `libtasn1-6-dev`, `libtasn1-bin` |
| `libbsd:0.12.1-1build1.1` | first template attempt failed (`w3-extra-libbsd.log`); success via direct `dpkg-buildpackage` with sysroot includes as `-isystem` (see §5.1) | `w3-extra-libbsd-retry.log` | `libbsd0`, `libbsd-dev` |
| `libedit:3.1-20230828-1build1` | first template attempt failed (`w3-extra-libedit.log`, before the sysroot linker-script fix); success via template after §4.2 | `w3-extra-libedit-retry.log` | `libedit2`, `libedit-dev`, `libeditreadline-dev` |
| `libffi:3.4.6-1build1` | template | `w3-extra-libffi.log` | `libffi8`, `libffi-dev` |
| `nettle:3.9.1-2.2build1.1` | template (`libgmp-dev` from W2 sysroot) | `w3-extra-nettle.log` | `libnettle8t64`, `libhogweed6t64`, `nettle-dev`, `nettle-bin` |
| `expat:2.6.1-2ubuntu0.10` | `W3_ARCH_ONLY=1 DEB_BUILD_PROFILES="nocheck stage1" DEB_BUILD_OPTIONS="nocheck"` (see §5.2) | `w3-extra-expat-retry2.log` (failures: `w3-extra-expat.log`, `w3-extra-expat-retry.log`) | `libexpat1`, `libexpat1-dev`, `expat` |
| `libevent:2.1.12-stable-9ubuntu2.3` | template | `w3-extra-libevent.log` | `libevent-2.1-7t64`, `libevent-core-2.1-7t64`, `libevent-extra-2.1-7t64`, `libevent-pthreads-2.1-7t64`, `libevent-openssl-2.1-7t64`, `libevent-dev` |
| `xxhash:0.8.2-2build1` | template | `w3-extra-xxhash.log` | `libxxhash0`, `libxxhash-dev`, `xxhash` |
| `p11-kit:0.25.3-4ubuntu2.2` | template (`nodoc` disables `--enable-doc`) | `w3-extra-p11-kit.log` | `libp11-kit0`, `libp11-kit-dev`, `p11-kit`, `p11-kit-modules` |

Template command:

```bash
cd /data/dsh/ubuntu-loongarch64
W3_LOG=$PWD/reports/work/w3-extra-<pkg>.log W3_JOBS=4 \
  scripts/bootstrap/build-w3-simple.sh <source>:<version>
```

`libbsd` success command (documented in `w3-extra-libbsd-retry.log`):

```bash
REPO=$PWD; S=$REPO/data/processed/w3-build/target-sysroot
cd $REPO/data/processed/w3-build/libbsd/src
export PATH="$REPO/reports/work/toolchain-cross-bin:$PATH" TARGET_SYSROOT="$S" \
  DEB_BUILD_PROFILES="nocheck nodoc" DEB_BUILD_OPTIONS="nocheck nodoc" \
  DEB_CPPFLAGS_APPEND="-isystem $S/usr/include -isystem $S/usr/include/loongarch64-linux-gnu" \
  DEB_LDFLAGS_APPEND="-L$S/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$S/usr/lib/loongarch64-linux-gnu" \
  QEMU_LD_PREFIX=/usr/loongarch64-linux-gnu
dpkg-buildpackage -a loong64 -d -b -uc -us -j4
```

Additional `.ddeb` debug packages and `.changes`/`.buildinfo` were also produced; not
counted here. Full per-deb manifest (sha256, Depends): `reports/work/m2-deps-artifacts.tsv`.

## 3. Verification

- **Architecture**: all 35 built `.deb`s report `Architecture: loong64`; 34 ELF files
  extracted from them are `LoongArch` (`readelf -h`); the only non-ELF `*.so*` is
  `libbsd-dev`'s `libbsd.so` GNU ld script (intentional). Evidence:
  `reports/work/m2-deps-sysroot-audit.log` (`elf_files_checked=34 non_loongarch=0`).
- **Depends/shlibs**: each built package's Depends was checked against the built set;
  remaining dep names are all provided by existing W2/W3 packages (`libc6`, `libmd0`,
  `libtinfo6`, `libgmp10`, `libssl3t64`, `libc6-dev`) or by this batch
  (`libffi8`, `libtasn1-6`, `libunistring5`, `libidn2-0`, `libbsd0`, `libnettle8t64`,
  `libhogweed6t64`, `libevent-core-2.1-7t64`, `libp11-kit0`). Full Depends in
  `reports/work/m2-deps-artifacts.tsv`. `DPKG` shlibs read from each `.deb` and mirrored
  into `target-shlibs.local` (§4.3).
- **Headers/libs/pc for subsequent builds**: `reports/work/m2-deps-sysroot-audit.log`
  shows `PASS` for `libcap-dev`, `zlib1g-dev`, `libbz2-dev`, `liblz4-dev`,
  `liblzma-dev`, `libzstd-dev`, `libseccomp-dev`, `libsystemd-dev`, `libudev-dev`,
  `libgpg-error-dev`, `libgcrypt20-dev`, `libssl-dev`, `libgmp-dev`, `libmd-dev`,
  `libncurses-dev`, `libtinfo-dev`, plus this batch's `libunistring-dev`, `libidn2-dev`,
  `libtasn1-6-dev`, `libffi-dev`, `libbsd-dev`, `libedit-dev`, `nettle-dev`,
  `libexpat1-dev`, `libevent-dev`, `libxxhash-dev`, `libp11-kit-dev`.
  **Only expected FAIL: `libunbound-dev`** (unbound not built yet).
- **No dangling target sysroot symlinks**: `broken_symlinks=0` (was 7 before §4.1).
- **Sources**: 13 source packages fetched (32 files) with `.dsc` SHA256 and per-file
  SHA256 recorded in `reports/work/m2-deps-sources.tsv`; URLs/versions in
  `reports/work/m2-deps-fetch.log`. Fetch used
  `scripts/bootstrap/fetch-w3-sources.py` from `mirrors.aliyun.com` via the proxy.
  Two sources fetched but not built: `unbound`, `gnutls28`.

## 4. Changes to the shared target sysroot and shlibs

Target sysroot: `data/processed/w3-build/target-sysroot`.

### 4.1 Additions (additive, no overwrite)

- New helper: `scripts/bootstrap/add-w3-sysroot-debs.sh <log> <deb>...`.
  It only accepts `loong64` `.deb`s whose extracted files do not already exist in the
  sysroot (unless `W3_SYSROOT_ALLOW_REPLACE=1`), refuses a sysroot outside the repo,
  and logs every added file. A dry-run mode exists. It does not install into the host.
- All additions were done with it; log `reports/work/m2-deps-sysroot-additions.log`
  (per-deb `sha256`, `new_files`, conflicts, file list): **38 packages, 827 new files,
  0 conflicts**. Groups:
  - Missing W2 runtime libs (fixes 7 dangling dev symlinks that existed before this
    work): `libgmp10`, `libgmpxx4ldbl`, `libmpfr6`, `libmpc3`, `libisl23`, `zlib1g`,
    `libminizip1t64` (from `data/processed/w2-build/target-libs/`).
  - Existing systemd artifacts: `libsystemd0`, `libsystemd-dev`, `libudev1`,
    `libudev-dev` (from `data/processed/w3-build/systemd/`).
  - From this batch (runtime + dev): `libunistring5`/`-dev`, `libidn2-0`/`-dev`,
    `libtasn1-6`/`-dev`, `libbsd0`/`-dev`, `libedit2`/`-dev`, `libffi8`/`-dev`,
    `libnettle8t64`+`libhogweed6t64`+`nettle-dev`, `libexpat1`/`-dev`,
    `libevent-2.1-7t64` + core/extra/pthreads/openssl + `libevent-dev`,
    `libxxhash0`/`-dev`, `libp11-kit0`/`-dev`.
  - **Not** added to sysroot yet: unbound/gnutls artifacts (not built).

### 4.2 Modification (one existing file)

- `usr/lib/loongarch64-linux-gnu/libbsd.so` (from `libbsd-dev`) was a GNU ld script with
  the absolute host path `/usr/lib/loongarch64-linux-gnu/libbsd.so.0.12.1`, which broke
  cross linking (`ld: cannot find /usr/lib/loongarch64-linux-gnu/libbsd.so.0.12.1`).
  Rewritten to relative `GROUP(libbsd.so.0.12.1 AS_NEEDED(-lmd))` — same class of fix as
  the documented libc.so linker-script fix (docs/work/w3-rootfs.md §4.2.4).
  Before/after SHA256 and contents: `reports/work/m2-deps-sysroot-modifications.log`.

### 4.3 `target-shlibs.local` (tracked file, modified)

`reports/work/toolchain-cross-bin/target-shlibs.local` gained entries (each matches the
`DEBIAN/shlibs` of the built `.deb`):

```text
libunistring 5 libunistring5 (>= 1.1)
libidn2 0 libidn2-0 (>= 2.3.7)
libtasn1 6 libtasn1-6 (>= 4.16-0)
libbsd 0 libbsd0 (>= 0.12.1)
libedit 2 libedit2 (>= 3.1-20180525-1)
libffi 8 libffi8
libnettle 8 libnettle8t64 (>= 3.9.1)
libhogweed 6 libhogweed6t64 (>= 3.9.1)
libexpat 1 libexpat1 (>= 1.95.8)
libexpatw 1 libexpat1 (>= 2.0.1)
libevent-2.1 7 libevent-2.1-7t64 (>= 2.1.12-stable)
libevent_core-2.1 7 libevent-core-2.1-7t64 (>= 2.1.12-stable)
libevent_extra-2.1 7 libevent-extra-2.1-7t64 (>= 2.1.12-stable)
libevent_pthreads-2.1 7 libevent-pthreads-2.1-7t64 (>= 2.1.12-stable)
libevent_openssl-2.1 7 libevent-openssl-2.1-7t64 (>= 2.1.12-stable)
libxxhash 0 libxxhash0 (>= 0.8.2)
libp11-kit 0 libp11-kit0 (>= 0.25.3)
```

Not yet present (needed when unbound/gnutls are built): `libunbound 8 libunbound8`,
`libgnutls 30 libgnutls30t64`, `libgnutls-dane 0 libgnutls-dane0t64`,
`libgnutls-openssl 27 libgnutls-openssl27t64` (confirm against built `DEBIAN/shlibs`).

## 5. Deviations / findings / host-tool gaps

1. **Shared `build-w3-simple.sh` header shadowing (root cause of the libbsd failure).**
   The script exports `DEB_CPPFLAGS_APPEND="-I$S/usr/include ..."`. An `-I` directory is
   searched before the package's own `-isystem ../include/bsd/` libbsd overlay, so
   glibc's `<unistd.h>`/`<stdlib.h>` were picked instead of libbsd's, leaving `S_ISTXT`,
   `wchar_t` and `uint32_t` undefined. Worked around for libbsd only by rebuilding with
   `-isystem` for the sysroot include dirs (command in §2). **Recommendation:** change
   `build-w3-simple.sh` to use `-isystem` for target sysroot headers (also resolves the
   systemd `-Werror=shift-overflow` issue noted in
   `docs/work/seccomp-systemd-build.md` §9.2). Not changed here to avoid surprising
   concurrent agents.
2. **`expat` needed `stage1` profile and no `nodoc`.** Host lacks `docbook-to-man`.
   `expat`'s Debian `stage1` profile sets `--without-docbook` and a dummy
   `xmlwf.1` manpage. With `nodoc` (profile or option), `dh_installexamples` silently
   skips examples, then expat's `binary-arch` chmod fails
   (`w3-extra-expat.log`, `w3-extra-expat-retry.log`). Built with `-B`,
   `DEB_BUILD_PROFILES="nocheck stage1"`, `DEB_BUILD_OPTIONS="nocheck"` (success in
   `w3-extra-expat-retry2.log`). Deviation: dummy xmlwf manpage, no docbook; libraries
   unaffected.
3. **`-B` (arch-only) used for `libidn2`, `libtasn1-6`** to skip their `-doc` packages
   whose builds need host `gtk-doc-tools`/`texlive`; source `-doc` packages were not
   built. `libunistring`, `libedit`, `libffi`, `nettle`, `libbsd`, `libevent`, `xxhash`,
   `p11-kit` used the script's default `-b`.
4. **Host tool gaps observed** (not installed; all built packages succeeded without
   them): `gtkdocize`/`gtk-doc-tools`, `xsltproc`, `docbook-to-man`, `gengetopt`,
   `texinfo` (but `makeinfo` and `libtoolize` are present; `libtool` binary absent).
5. **libedit failure was a sysroot issue, not a source issue:** `-lbsd` resolved to the
   absolute-path linker script (§4.2); after the rewrite, the template build succeeded.
   Its earlier configure test `wcsdup` had failed only because of that link failure.
6. **libgmp was not rebuilt** — W2 artifacts used as required; W3 sysroot had dev
   symlinks but no runtime libs; fixed in §4.1.
7. No `--force-depends`, no `-d` beyond the existing W3 `-d` convention, no host
   installs. All builds logged; no patches to source packages were required for the
   packages built here.

## 6. Remaining work and exact next commands

Build order still required for the shared chain (all sources already in
`data/raw/w3/`):

```bash
cd /data/dsh/ubuntu-loongarch64
# 1) unbound library-only (builds libunbound8 + libunbound-dev)
W3_LOG=$PWD/reports/work/w3-extra-unbound.log W3_JOBS=2 \
DEB_BUILD_PROFILES="pkg.unbound.libonly nocheck nodoc" \
DEB_BUILD_OPTIONS="nocheck nodoc" \
  scripts/bootstrap/build-w3-simple.sh unbound:1.19.2-1ubuntu3.12

# then (once verified) add runtime+dev to sysroot, e.g.
REPO=$PWD
$REPO/scripts/bootstrap/add-w3-sysroot-debs.sh \
  $REPO/reports/work/m2-deps-sysroot-additions.log \
  $REPO/data/processed/w3-build/unbound/libunbound8_1.19.2-1ubuntu3.12_loong64.deb \
  $REPO/data/processed/w3-build/unbound/libunbound-dev_1.19.2-1ubuntu3.12_loong64.deb
# read DEBIAN/shlibs and add to target-shlibs.local (expected
#   libunbound 8 libunbound8 (>= 1.19.2)  — verify)

# 2) gnutls28 (needs libunbound-dev above; arch-only skips gnutls-doc)
W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/w3-extra-gnutls28.log W3_JOBS=2 \
  scripts/bootstrap/build-w3-simple.sh gnutls28:3.8.3-1.1ubuntu3.6
# add libgnutls30t64, libgnutls28-dev, libgnutls-dane0t64, libgnutls-openssl27t64
# (and gnutls-bin if needed) to sysroot, add their shlibs entries.
```

- **apt-only shared gap:** `libdb-dev` comes from source `db-defaults`
  (`1:5.3.21ubuntu2`, arch `all`, depends `libdb5.3-dev`) plus `db5.3`
  (`5.3.28+dfsg2-7`; `libdb5.3t64`/`libdb5.3-dev`; Debian profile
  `pkg.db5.3.notcl` skips tcl/tcl-dev). Neither is fetched. Fetch with
  `python3 scripts/bootstrap/fetch-w3-sources.py db5.3:libdb5.3t64 db-defaults:libdb-dev`
  and build `db5.3` with `DEB_BUILD_PROFILES="pkg.db5.3.notcl nocheck nodoc"` before
  `apt`. Confirm apt's CMake/Berkeley need in
  `reports/work/m2-apt-dependency-report.md` (apt agent reports
  `find_package(Berkeley REQUIRED)`).
- **apt host blocker not in this remit:** `triehash` executable missing on host (apt
  CMake fatal; apt agent report §1.3/§5). Also native `libgcc-s1`/`libstdc++6` (from
  `gcc-14`) still needed for dependency-clean apt install — see apt report.
- **Rootfs integration:** after lead's rootfs assembly, add runtime packages built here
  (at least `libunistring5`, `libidn2-0`, `libtasn1-6`, `libbsd0`, `libedit2`,
  `libffi8`, `libnettle8t64`, `libhogweed6t64`, `libexpat1`, libevent runtimes,
  `libxxhash0`, `libp11-kit0`, plus `libsystemd0`/`libudev1`/`libsystemd-dev`/
  `libudev-dev`, `libgmp10`, `zlib1g`, etc.) to `assemble-w3-rootfs.sh`'s package list;
  otherwise chrony/apt dependencies will not resolve in the target. Sysroot already has
  these. The rootfs package list was **not** modified here.
- `p11-kit-modules`/`p11-kit` and the command-line helpers (`idn2`, `nettle-bin`,
  `xxhash`, `expat`, `libtasn1-bin`) are built but not added to sysroot (runtime
  rootfs candidates only).

## 7. Files added / changed for lead review

- Added: `scripts/bootstrap/add-w3-sysroot-debs.sh` (new additive sysroot helper).
- Modified: `reports/work/toolchain-cross-bin/target-shlibs.local` (17 entries above).
- Added (untracked, lead to review/commit if desired):
  `reports/work/m2-shared-deps-report.md`,
  `reports/work/m2-deps-fetch.log`,
  `reports/work/m2-deps-sources.tsv`,
  `reports/work/m2-deps-artifacts.tsv`,
  `reports/work/m2-deps-sysroot-additions.log`,
  `reports/work/m2-deps-sysroot-modifications.log`,
  `reports/work/m2-deps-sysroot-audit.log`,
  `reports/work/w3-extra-{libunistring,libidn2,libtasn1-6,libbsd,libbsd-retry,libedit,libedit-retry,libffi,nettle,expat,expat-retry,expat-retry2,libevent,xxhash,p11-kit}.log`.
- Gitignored data (not committed): new sources under `data/raw/w3/<pkg>/`, built trees
  and `.deb`s under `data/processed/w3-build/<pkg>/`, and the sysroot additions
  (`target-sysroot/…`, including the rewritten `libbsd.so` linker script).
- Read-only reference (another agent's file, not modified):
  `reports/work/m2-apt-dependency-report.md`, `reports/work/m2-apt-fetch*.log`.

## 8. Log quick index

| Purpose | Path |
|---|---|
| fetch URLs/versions | `reports/work/m2-deps-fetch.log` |
| source checksums | `reports/work/m2-deps-sources.tsv` |
| built `.deb` manifest (sha256/Depends) | `reports/work/m2-deps-artifacts.tsv` |
| sysroot additions (per-file) | `reports/work/m2-deps-sysroot-additions.log` |
| sysroot linker-script change | `reports/work/m2-deps-sysroot-modifications.log` |
| dev/ELF/symlink audit | `reports/work/m2-deps-sysroot-audit.log` |
| per-package build logs | `reports/work/w3-extra-<pkg>*.log` (see §2) |
