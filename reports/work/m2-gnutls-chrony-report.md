# M2 unbound / gnutls28 / chrony — report

- Date: 2026-12-27 (Asia/Shanghai); owner: `m2-deps-build` (subagent of `lead`).
- Follows `reports/work/m2-shared-deps-report.md` (libunistring, libidn2, libtasn1-6,
  libbsd, libedit, libffi, nettle, expat, libevent, xxhash, p11-kit — all built there).
- Scope this round: `unbound` (library-only), `gnutls28`, `chrony`, per lead queue.
  No gcc-14, no apt-specific DB/GnuPG packages, no rootfs assembly changes, no host
  package manager, no SSH/BMC, no git operations.
- Status: **all three built successfully**; no running builds at hand-off.

## 0. Bottom line

| Source | Version (local Ubuntu Noble index) | Log | Produced `.deb`s (all loong64) |
|---|---|---|---|
| `unbound` | `1.19.2-1ubuntu3.12` (noble-security/updates) | `reports/work/w3-extra-unbound.log` | `libunbound8`, `libunbound-dev` (library-only build; daemon not built) |
| `gnutls28` | `3.8.3-1.1ubuntu3.6` (noble-updates/security) | `reports/work/w3-extra-gnutls28.log` | `libgnutls30t64`, `libgnutls28-dev`, `libgnutls-dane0t64`, `libgnutls-openssl27t64`, `gnutls-bin` (`gnutls-doc` skipped, see §2) |
| `chrony` | `4.5-1ubuntu4.2` (noble-updates) | `reports/work/w3-extra-chrony-retry.log` (success; first attempt `w3-extra-chrony.log`) | `chrony` (no `chrony-dev` package in the Noble control; only `chrony` + dbgsym) |

Updated manifests (now 14 sources / 34 files; 43 `loong64` `.deb`s):
`reports/work/m2-deps-sources.tsv`, `reports/work/m2-deps-artifacts.tsv`,
fetch log `reports/work/m2-deps-fetch.log` (chrony appended).
Audit `reports/work/m2-deps-sysroot-audit.log`: 0 broken sysroot symlinks, all dev
checks PASS (including `libunbound-dev`, `libgnutls28-dev`), 48 ELF files checked / 0
non-LoongArch, 1 intentional ld script (`libbsd.so`).

## 1. unbound 1.19.2-1ubuntu3.12 (library-only)

- Fetch: `python3 scripts/bootstrap/fetch-w3-sources.py unbound:libunbound8` (done in
  the previous round; entries in `reports/work/m2-deps-fetch.log` and
  `reports/work/m2-deps-sources.tsv`).
- Build command (profile `pkg.unbound.libonly` from `debian/control`; builds only
  `libunbound8` + `libunbound-dev`, no python/swig/hiredis/nghttp2/protobuf/systemd):

  ```bash
  cd /data/dsh/ubuntu-loongarch64
  W3_LOG=$PWD/reports/work/w3-extra-unbound.log W3_JOBS=2 \
  DEB_BUILD_PROFILES="pkg.unbound.libonly nocheck nodoc" \
  DEB_BUILD_OPTIONS="nocheck nodoc" \
    scripts/bootstrap/build-w3-simple.sh unbound:1.19.2-1ubuntu3.12
  ```

  Result `rc=0` (`===== EXIT unbound rc=0 =====`). No patches or extra host tools
  needed; `libevent-dev`, `libexpat1-dev`, `libssl-dev`, `libsystemd-dev` (excluded by
  libonly profile anyway) were already in the sysroot. `--with-libhiredis` is passed
  by the rules even under libonly; configure succeeded (cachedb not enabled).
- Produced: `data/processed/w3-build/unbound/libunbound8_1.19.2-1ubuntu3.12_loong64.deb`,
  `.../libunbound-dev_1.19.2-1ubuntu3.12_loong64.deb` (+ `.ddeb` dbgsym).
- Metadata: `libunbound8` Depends `libc6 (>= 2.39), libevent-2.1-7t64 (>= 2.1.12-stable),
  libssl3t64 (>= 3.0.13)`; `libunbound-dev` Depends `libunbound8 (= 1.19.2-1ubuntu3.12)`.
  NEEDED of `libunbound.so.8`: `libssl.so.3`, `libevent-2.1.so.7`, `libcrypto.so.3`,
  `libc.so.6`, `ld-linux-loongarch-lp64d.so.1`.
- shlibs (from `DEBIAN/shlibs`): `libunbound 8 libunbound8 (>= 1.19.2)` → added to
  `reports/work/toolchain-cross-bin/target-shlibs.local`.
- Sysroot: added `libunbound8` + `libunbound-dev` via
  `scripts/bootstrap/add-w3-sysroot-debs.sh` (2 packages, 42 files, 0 conflicts; log
  `reports/work/m2-deps-sysroot-additions.log`). `unbound.h`, `libunbound.so`,
  `pkgconfig/libunbound.pc` verified in sysroot.
- Deviation: only the library packages were built (intended `pkg.unbound.libonly`);
  the `unbound` daemon/`python3-unbound`/etc. packages are not built.

## 2. gnutls28 3.8.3-1.1ubuntu3.6

- Build command (arch-only `-B` skips `gnutls-doc`; gnutls rules then pass
  `--disable-gtk-doc --disable-doc`; host `gtkdocize` is absent):

  ```bash
  cd /data/dsh/ubuntu-loongarch64
  W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/w3-extra-gnutls28.log W3_JOBS=4 \
    scripts/bootstrap/build-w3-simple.sh gnutls28:3.8.3-1.1ubuntu3.6
  ```

  Result `rc=0`. Configure evidence in log: `--enable-libdane --without-tpm
  --enable-cxx --enable-openssl-compatibility ... --disable-gtk-doc --disable-doc`;
  `checking whether to build libdane... yes`; `DANE library: yes`.
  All needed target dev packages (nettle, libidn2, libp11-kit, libtasn1-6,
  libunistring, libunbound, libgmp) were in the sysroot; no patches.
- Produced:
  - `data/processed/w3-build/gnutls28/libgnutls30t64_3.8.3-1.1ubuntu3.6_loong64.deb`
  - `.../libgnutls28-dev_3.8.3-1.1ubuntu3.6_loong64.deb`
  - `.../libgnutls-dane0t64_3.8.3-1.1ubuntu3.6_loong64.deb`
  - `.../libgnutls-openssl27t64_3.8.3-1.1ubuntu3.6_loong64.deb`
  - `.../gnutls-bin_3.8.3-1.1ubuntu3.6_loong64.deb` (+ dbgsym `.ddeb`s)
- Metadata: `libgnutls30t64` Depends `libc6 (>= 2.39), libgmp10 (>= 2:6.3.0+dfsg),
  libhogweed6t64 (>= 3.9.1), libidn2-0 (>= 2.3.7), libnettle8t64 (>= 3.9.1),
  libp11-kit0 (>= 0.25.3), libtasn1-6 (>= 4.16-0), libunistring5 (>= 1.1),
  libzstd1 (>= 1.5.5), zlib1g (>= 1:1.2.3.3.dfsg-1)`.
  `libgnutls-dane0t64` Depends `libgnutls30t64 (= ...), libc6, libunbound8 (>= 1.19.2)`.
  `libgnutls28-dev` Depends `libgnutls-dane0t64`, `libgnutls-openssl27t64`,
  `libgnutls30t64` (exact), `libidn2-dev`, `libp11-kit-dev`, `libtasn1-6-dev`,
  `nettle-dev (>= 3.6)`.
- NEEDED verified: `libgnutls.so.30` → `libz.so.1`, `libp11-kit.so.0`, `libzstd.so.1`,
  `libidn2.so.0`, `libunistring.so.5`, `libtasn1.so.6`, `libnettle.so.8`,
  `libhogweed.so.6`, `libgmp.so.10`, `libc.so.6`; `libgnutls-dane.so.0` → `libgnutls.so.30`,
  `libunbound.so.8`, `libc.so.6`.
- shlibs (from each `DEBIAN/shlibs`) → added to `target-shlibs.local`:
  `libgnutls 30 libgnutls30t64 (>= 3.7.0-0)`,
  `libgnutls-dane 0 libgnutls-dane0t64 (>= 3.7.0-0)`,
  `libgnutls-openssl 27 libgnutls-openssl27t64 (>= 3.7.0-0)`.
- Sysroot added: `libgnutls30t64`, `libgnutls28-dev`, `libgnutls-dane0t64`,
  `libgnutls-openssl27t64` (4 packages, 64 files, 0 conflicts).
  `usr/include/gnutls/gnutls.h`, `libgnutls.so`, `libgnutls-dane.so`,
  `libgnutls-openssl.so`, `pkgconfig/gnutls.pc` verified; cross wrapper reports
  `gnutls 3.8.3` and `-L<sysroot>/usr/lib/loongarch64-linux-gnu -lgnutls`.
- `gnutls-bin` was built but is **not** in the target sysroot (not needed to build
  chrony with `nocheck`); qemu-user smoke: `gnutls-cli 3.8.3` prints its version
  (`reports/work/w3-extra-chrony-qemu-smoke.log`).

## 3. chrony 4.5-1ubuntu4.2

- Version check from local indices: `noble-updates_main_Sources.gz` = **4.5-1ubuntu4.2**
  (release index has 4.5-1ubuntu4). Fetched via
  `python3 scripts/bootstrap/fetch-w3-sources.py chrony:chrony`; fetch logged in
  `reports/work/m2-deps-fetch.log`; checksums in `reports/work/m2-deps-sources.tsv`.
- Host gaps and workspace-only workarounds (no host installs; provenance
  `reports/work/w3-extra-chrony-tools-provenance.log`):
  - `dh_apparmor` missing: downloaded `dh-apparmor_4.0.1really4.0.1-0ubuntu0.24.04.9_all.deb`
    (SHA256 `a9dea9bb…6fde27a`) into `data/processed/w3-build/chrony/tools/`, extracted;
    `/usr/bin` put on `PATH`; `DH_AUTOSCRIPTDIR` points to a workspace overlay of host
    `/usr/share/debhelper/autoscripts/*` symlinks plus the extracted
    `postinst-apparmor`/`postrm-apparmor`.
  - `pps-tools` missing: extracted `pps-tools_1.0.2-2_amd64.deb`
    (SHA256 `c953a601…46e65f`) for `/usr/include/sys/timepps.h` only; include dir added
    via `DEB_CFLAGS_APPEND` (header is arch-neutral; no binary from it is used).
  - `asciidoctor` missing: not needed — shipped `doc/*.man.in` are newer than
    `doc/*.adoc`, top-level `make` builds only `chronyd`/`chronyc`, and `make install`
    generates man pages from `.man.in` via sed. The built `.deb` contains
    `chronyc.1.gz`, `chrony.conf.5.gz`, `chronyd.8.gz`.
- **First attempt (log `w3-extra-chrony.log`) built without NTS**: chrony's configure
  calls `$PKG_CONFIG` (default `pkg-config`, i.e. the host amd64 tool) rather than the
  workspace cross wrapper; its test link against host `gnutls`/`nettle` failed, so
  configure printed `Checking for nettle : No`, `Checking for gnutls : No` and produced
  a `.deb` without `libgnutls30t64`/`libnettle8t64` deps and without `FEAT_NTS`.
  **Not accepted.** Rebuilt with the workspace cross pkg-config wrapper:
- Final build command (`rc=0`, `===== EXIT chrony rc=0 =====`):

  ```bash
  cd /data/dsh/ubuntu-loongarch64
  REPO=$PWD; T=$REPO/data/processed/w3-build/chrony/tools
  W3_LOG=$REPO/reports/work/w3-extra-chrony-retry.log W3_JOBS=4 \
  PKG_CONFIG=$REPO/reports/work/toolchain-cross-bin/loongarch64-linux-gnu-pkg-config \
  DEB_CFLAGS_APPEND="-I$T/pps-tools/usr/include" \
  PATH="$T/dh-apparmor/usr/bin:$PATH" \
  DH_AUTOSCRIPTDIR="$T/autoscripts" \
    scripts/bootstrap/build-w3-simple.sh chrony:4.5-1ubuntu4.2
  ```

  Configure evidence in the successful log: `Checking for <sys/timepps.h> : Yes`,
  `Checking for seccomp : Yes`, `Checking for nettle : Yes`,
  `Checking for TLS1.3 in gnutls : Yes`.
- Produced: `data/processed/w3-build/chrony/chrony_4.5-1ubuntu4.2_loong64.deb`
  (+ `chrony-dbgsym_...ddeb`). The Noble source has **no `chrony-dev`** binary package
  (`debian/control` lists only `chrony`).
- Metadata:
  - `Depends: adduser (>= 3.130), iproute2, tzdata-legacy, libcap2-bin (>= 1:2.32-1),
    ucf, libc6 (>= 2.39), libcap2 (>= 1:2.63), libedit2 (>= 3.1-20180525-1),
    libgnutls30t64 (>= 3.7.0-0), libnettle8t64 (>= 3.9.1),
    libseccomp2 (>= 2.5.5-1ubuntu3.1)`
  - `Pre-Depends: init-system-helpers (>= 1.54~)`
  - Final `config.h`: `FEAT_NTS 1`, `FEAT_SCFILTER 1`, `FEAT_PPS 1`,
    `HAVE_SYS_TIMEPPS_H 1`, `FEAT_CMDMON 1`, `FEAT_NTP 1`, `FEAT_REFCLOCK 1`,
    `FEAT_PRIVDROP 1`, `FEAT_RTC 1`, `FEAT_READLINE 1`, etc.
  - NEEDED `chronyd`: `libm.so.6`, `libnettle.so.8`, `libgnutls.so.30`,
    `libcap.so.2`, `libseccomp.so.2`, `libc.so.6`; `chronyc`: `libm.so.6`,
    `libnettle.so.8`, `libedit.so.2`, `libc.so.6`.
  - AppArmor maintainer-script hooks generated by `dh_apparmor` are present in
    `DEBIAN/postinst` and `DEBIAN/postrm`; `/etc/apparmor.d/usr.sbin.chronyd` is in
    the package.
  - qemu-user smoke (`reports/work/w3-extra-chrony-qemu-smoke.log`):
    `chronyd (chrony) version 4.5 (+CMDMON +NTP +REFCLOCK +RTC +PRIVDROP +SCFILTER
    +SIGND +ASYNCDNS +NTS +SECHASH +IPV6 -DEBUG)` (rc=0) and
    `chronyc (chrony) version 4.5 (+READLINE +SECHASH +IPV6 -DEBUG)` (rc=0). Ran with a
    staging prefix symlinking `/lib64/ld-linux-loongarch-lp64d.so.1` and the multiarch
    lib dirs to the target sysroot (the sysroot has no `/lib64`); binaries are not
    installed on the host.
  - `dh_strip`/`debugedit` emitted non-fatal
    `Unknown DWARF DW_FORM_0x1f20` warnings for LoongArch DWARF; `.deb` built normally.
- Runtime install dependencies not yet built anywhere (outside this shared chain, listed
  for rootfs integration): `adduser`, `iproute2`, `tzdata-legacy`, `ucf`,
  `init-system-helpers`. Built target deps satisfied: `libcap2-bin` (W3),
  `libseccomp2` (libseccomp work), `libedit2` (this M2 work), `libgnutls30t64` +
  `libnettle8t64` (this M2 work), `libcap2` (W3), `libc6` (W2).

## 4. Shared sysroot / shlibs changes this round

- Target sysroot (`data/processed/w3-build/target-sysroot`): **additive only**
  via `scripts/bootstrap/add-w3-sysroot-debs.sh` — +2 packages (unbound) and
  +4 packages (gnutls), 0 conflicts. Cumulative across both M2 rounds: **44 packages,
  933 files, 0 conflicts** (`reports/work/m2-deps-sysroot-additions.log`).
  No sysroot file was modified this round.
- `reports/work/toolchain-cross-bin/target-shlibs.local` +4 lines (this round):
  `libunbound 8 libunbound8 (>= 1.19.2)`,
  `libgnutls 30 libgnutls30t64 (>= 3.7.0-0)`,
  `libgnutls-dane 0 libgnutls-dane0t64 (>= 3.7.0-0)`,
  `libgnutls-openssl 27 libgnutls-openssl27t64 (>= 3.7.0-0)`.
  (Cumulative M2 entries: 21.)
- Workspace-only build tools (not installed to host): see §3 tools/provenance.

## 5. Blockers / findings / recommendations

- **No hard blocker** for unbound, gnutls28 or chrony: all three built and verified.
- **Shared build env bug (recommend fixing in `scripts/bootstrap/build-w3-simple.sh`):**
  it does not export `PKG_CONFIG`; packagers that call plain `pkg-config` (chrony does)
  silently get host amd64 results and optional features drop out (here NTS). Fix:
  `export PKG_CONFIG="$REPO/reports/work/toolchain-cross-bin/loongarch64-linux-gnu-pkg-config"`
  in the shared script (or add a `pkg-config` shim in `reports/work/toolchain-cross-bin`
  ahead of `/usr/bin`). Until then pass `PKG_CONFIG=...` explicitly (as in §3).
  My earlier `-isystem` recommendation for sysroot headers (libbsd overlay shadowing)
  still stands and was not changed in the shared script.
- **apt-specific gaps (not built here per scope; other agents are handling them —
  their logs `m2-db5.3-build.log`, `m2-db-defaults-build.log`, `m2-gcc14-build*.log`,
  `m2-libassuan-build.log`, `m2-npth-build.log`, `m2-ubuntu-keyring-build.log`,
  `m2-triehash-verify.log` and `m2-gcc14/` exist under `reports/work/`)**: `libdb-dev`
  via `db-defaults` + `db5.3` (`pkg.db5.3.notcl` profile), host `triehash`, native
  `libgcc-s1`/`libstdc++6` (gcc-14), and per
  `reports/work/m2-apt-dependency-report.md` also `gpgv`, `ubuntu-keyring`,
  `libassuan0`, `libnpth0t64`. The shared pieces apt needs are now in
  the sysroot: `libgnutls28-dev` (and libs), `libunbound-dev`, `libxxhash-dev`,
  `libsystemd-dev`, `libudev-dev`, `libseccomp-dev`, `libgcrypt20-dev`, `libgmp-dev`,
  `libidn2-dev`, `libp11-kit-dev`, `libtasn1-6-dev`, `libunistring-dev`, `nettle-dev`.
- **Rootfs integration (lead):** add runtime debs to the rootfs package list
  (`chrony`, `libgnutls30t64`, `libgnutls-dane0t64`, `libnettle8t64`,
  `libunistring5`, `libidn2-0`, `libtasn1-6`, `libp11-kit0`, `libunbound8`, `libffi8`,
  `libgmp10`, `libedit2`, `libcap2-bin`, `libseccomp2`, etc.) plus chrony helper deps
  (`adduser`, `iproute2`, `tzdata-legacy`, `ucf`, `init-system-helpers`). Rootfs
  assembly scripts were not modified.
- `gnutls-bin` is built but not in the sysroot; `gnutls-doc` and unbound daemon package
  were intentionally not built (`-B` / `pkg.unbound.libonly`).
- Tests/qemu runs are build smokes only, not target VM acceptance.

## 6. Evidence/log index (this round)

| Purpose | Path |
|---|---|
| unbound build | `reports/work/w3-extra-unbound.log` |
| gnutls28 build | `reports/work/w3-extra-gnutls28.log` |
| chrony first (no-NTS) build | `reports/work/w3-extra-chrony.log` |
| chrony final (NTS) build | `reports/work/w3-extra-chrony-retry.log` |
| chrony/gnutls qemu smoke | `reports/work/w3-extra-chrony-qemu-smoke.log` |
| workspace tools provenance | `reports/work/w3-extra-chrony-tools-provenance.log` |
| artifacts manifest (43 debs, sha256/Depends) | `reports/work/m2-deps-artifacts.tsv` |
| sources manifest (14 sources, sha256) | `reports/work/m2-deps-sources.tsv` |
| fetch log (URLs/versions) | `reports/work/m2-deps-fetch.log` |
| sysroot additions (44 pkgs/933 files) | `reports/work/m2-deps-sysroot-additions.log` |
| sysroot dev/ELF audit | `reports/work/m2-deps-sysroot-audit.log` |
