# M3 T76 — fourth no-`-d` clean batch with standardized `-isystem`

Date: 2026-12-28 (T76 window ~03:51–03:59 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** fourth batch of clean no-`-d` rebuilds using the T74/T75
`-isystem` target-header harness. This is partial clean-build coverage, **not**
a full M3 clean closure or release claim.

Constraints observed: build host only; **no host package installs**, no
SSH/BMC/kexec, no host QEMU, no git mutations/commits, no docs/README/handoff
edits, no candidate/ISO changes. No writes were made to T62/T67b/T70/
T64-attempt4/T59/T52/T53/T58 artifacts, canonical shared
`target-sysroot`/`target-shlibs`, or T69/T71/T72/T73/T74/T75 outputs. T76
outputs are new files under `reports/work/t76-*`,
`data/processed/m3-t76-clean/`, and `scripts/test/m3-*`.

## 1. Headline results

| Item | Exact result |
|---|---:|
| T76 selected sources | **5**: `p11-kit`, `pcre2`, `libedit`, `libmd`, `mawk` |
| T69 eligibility | All 5 are T69 merged host+target `-B` **and** full satisfied; preflight rc=0 |
| T72 local-rule status | No local `debian/rules` patch and no `patches/<source>/` directory for all 5 |
| T76 clean-build results | **4 / 5 SUCCESS**; **1 FAILED_BUILD** (`p11-kit`) |
| Build-Depends checks | All 5 `check_rc=0` and `check_arch_only_rc=0`; **no missing Build-Depends** |
| Successful sources | `pcre2`, `libedit`, `libmd`, `mawk` (`build_rc=0`) |
| Failed source | `p11-kit`: `build_rc=2` at `dh_missing`; **0 debs** |
| Target header style | **`-isystem` for all 5 attempts**; no `-I` fallback |
| Clean debs produced | **12** |
| Clean debs matching T62 package names/versions | **4** (`libpcre2-8-0`, `libedit2`, `libmd0`, `mawk`) |
| Clean debs outside T62 closure | **8** |
| Byte-identical T62 matches | **1** (`libedit2`) |
| Clean ELF audit | **9 ELF files total; 0 non-LoongArch** |
| Cumulative clean sources (T69+T71+T72+T74+T75+T76) | **22 / 81** |
| Cumulative T62 package matches | **25 / 140** |
| Cumulative clean debs / extras / byte-identical | **66 / 41 / 8** |
| Full M3 clean closure | **No** |

Key findings:

1. **Four of five T76 sources clean-build with `-isystem` and no `-d`:**
   `pcre2`, `libedit`, `libmd`, and `mawk`. All four have no T72 local
   rule/patch dependency.
2. **`p11-kit` passed both Build-Depends checks but failed later.** Its
   systemd unit files were installed under
   `debian/tmp/data/dsh/ubuntu-loongarch64/data/processed/w3-build/target-sysroot/usr/lib/systemd/user`,
   and `dh_missing` aborted with `missing files, aborting` (`build_rc=2`,
   no debs). This is **not** a missing Build-Depends and **not** a T72 local
   rule/patch gap.
3. **`libedit2` is byte-identical** to the T62 reference. The other three
   matched packages (`libpcre2-8-0`, `libmd0`, `mawk`) differ only in
   `Depends` using `libc6` vs `libc6:loong64`.
4. **The clean gate remains partial:** 22/81 sources clean-built cumulatively;
   T73's libseccomp/gnupg2 series remain Build-Depends-blocked; T69's 33/81
   build-dep blockers and T72's remaining local-rule provenance gaps remain.

## 2. Selection and preflight

All five selected sources are full-satisfied in T69 and have no local
rule-patch dependency in T72:

| source | version | dsc | T69 `-B` | T69 full | T72 rules diff | T72 patchdir |
|---|---|---|---|---|---|---|
| `p11-kit` | `0.25.3-4ubuntu2.2` | `data/raw/w3/p11-kit/p11-kit_0.25.3-4ubuntu2.2.dsc` | yes | yes | no | no |
| `pcre2` | `10.42-4ubuntu2` | `data/raw/w3/pcre2/pcre2_10.42-4ubuntu2.dsc` | yes | yes | no | no |
| `libedit` | `3.1-20230828-1build1` | `data/raw/w3/libedit/libedit_3.1-20230828-1build1.dsc` | yes | yes | no | no |
| `libmd` | `1.1.0-2build1.1` | `data/raw/w3/libmd/libmd_1.1.0-2build1.1.dsc` | yes | yes | no | no |
| `mawk` | `1.3.4.20240123-1build1` | `data/raw/w3/mawk/mawk_1.3.4.20240123-1build1.dsc` | yes | yes | no | no |

Preflight against the T69 reconstructed host+target status returned rc=0 for
all five. The T76 fresh-dsc checks then recorded `check_rc=0` and
`check_arch_only_rc=0` for every source, including `p11-kit`.

Selection notes:

- `p11-kit`, `pcre2`, and `libedit` were recommended remaining candidates in
  the T75 report. `libmd` and `mawk` were selected as additional
  full-satisfied, patch-free T69 candidates.
- `p11-kit` has 10 T72 autotools-generated modifications and no local
  rule/patch; the other selected sources have no local rule/patch either.
- Previously completed sources were not repeated. `sed` was skipped because
  T72 identifies a local `debian/rules` patch and `patches/sed/` exists;
  `bzip2`/`gzip` remain full-Build-Depends-Indep-blocked; `chrony`,
  `libseccomp`, `gnupg2`, `gcc-14`, and `glibc` were excluded per task/known
  blockers.

## 3. Harness and exact commands

Reusable T76 runner: `scripts/test/m3-clean-build-t76-isystem.sh` (a T76 copy
of the T74/T75 `-isystem` harness; T74/T75 files were not modified).
Commands/environment: `reports/work/t76-clean-build-commands.txt`.

For each source:

- fresh `dpkg-source --no-check -x <dsc>
  data/processed/m3-t76-clean/<source>/src`
- temporary dpkg admin = host status with target package names shadowed plus
  T69's 221-package reconstructed target status; `--admindir` passed to checks
  and `dpkg-buildpackage`; no canonical target sysroot/shlibs writes
- explicit `CC=loongarch64-linux-gnu-gcc`,
  `CXX=loongarch64-linux-gnu-g++`
- `DEB_BUILD_PROFILES="nocheck nodoc"`,
  `DEB_BUILD_OPTIONS="nocheck nodoc"`
- standardized target headers:
  `DEB_CPPFLAGS_APPEND="-isystem $TARGET_SYSROOT/usr/include
  -isystem $TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"`
  plus target `-L`/`-Wl,-rpath-link`
- `dpkg-buildpackage --admindir=<temp> -a loong64 -b -uc -us -j2`
  with **no `-d`, no `-nc`**
- no host package installs

All five attempt logs record `include_style: isystem`; verifier summary has
`sources_needing_include_fallback=[]`.

## 4. Per-source results

### 4.1 p11-kit — FAILED_BUILD (no deb)

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=2`; **0 debs**. Log:
  `reports/work/t76-clean-p11-kit.log`; isolated applied/extracted tree:
  `data/processed/m3-t76-clean/p11-kit/src/`.
- Exact failure:
  - configure recorded `checking for libsystemd... yes` and
    `With systemd: yes`.
  - `config.log` has
    `pkg_cv_systemduserunitdir=/data/dsh/ubuntu-loongarch64/data/processed/w3-build/target-sysroot/usr/lib/systemd/user`
    and `systemduserunitdir='.../target-sysroot/usr/lib/systemd/user'`.
  - install log writes:
    `.../debian/tmp/data/dsh/ubuntu-loongarch64/data/processed/w3-build/target-sysroot/usr/lib/systemd/user/p11-kit-server.service`
    and `.socket`.
  - `dh_missing: warning: ...p11-kit-server.service exists in debian/tmp but is not installed to anywhere`
  - `dh_missing: warning: ...p11-kit-server.socket exists in debian/tmp but is not installed to anywhere`
  - `dh_missing: error: missing files, aborting`
  - `make: *** [debian/rules:28: binary] Error 255`
  - `dpkg-buildpackage: error: debian/rules binary subprocess returned exit status 2`
- Root cause/context:
  - The target sysroot `systemd.pc` exposes `prefix=${rootprefix}` and
    `systemduserunitdir=${systemd_user_unit_dir}`; the M1 cross pkg-config
    wrapper (`reports/work/toolchain-cross-bin/loongarch64-linux-gnu-pkg-config`)
    sets `PKG_CONFIG_SYSROOT_DIR=$TARGET_SYSROOT`, so the returned
    `systemduserunitdir` is the absolute sysroot path.
  - The earlier T62 p11-kit build tree shows historical config
    `With systemd: no` and `systemduserunitdir=''` in
    `data/processed/w3-build/p11-kit/src/config.log`; the T62 build log
    (`reports/work/w3-extra-p11-kit.log`) likewise records
    `With systemd: no`. The current clean build (T69 target status) finds
    `libsystemd` and enables systemd, exposing the cross-path mismatch.
  - T72 has no local `debian/rules` change and no `patches/p11-kit/`; this is
    not a missing governed local patch. It is a new clean-build environment
    condition needing a governed harness override or source patch.
- No clean p11-kit deb exists, so no T62 reference comparison or ELF audit
  was possible. The failed output tree and log are preserved. A candidate
  remediation for a later governed attempt is to set an explicit
  `systemduserunitdir=/usr/lib/systemd/user` environment/configure override
  (or add a reviewed cross-systemd patch) and retest from a fresh dsc; do not
  use `-d`.

### 4.2 pcre2 — SUCCESS

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 6 debs. Log:
  `reports/work/t76-clean-pcre2.log`.
- T62 match `libpcre2-8-0`:
  - clean SHA256 `ab0bda1184bc8daa64e2ad969b2123d702c80695dffe91655c7828a9fff27ce5`
  - reference `data/processed/w3-build/pcre2/libpcre2-8-0_10.42-4ubuntu2_loong64.deb`
    SHA256 `52854e45df67629b76daed09848d2915eca4dc15adc5c6480d4066f621a729bd`
  - **not byte-identical**; file list yes; shlibs same
    (`libpcre2-8 0 libpcre2-8-0 (>= 10.42)`); ELF DYN LoongArch;
    Installed-Size 411/411.
  - only control difference: `Depends` clean `libc6 (>= 2.39)` vs ref
    `libc6:loong64 (>= 2.39)`.
- Extras (outside T62): `libpcre2-16-0` (1 DYN), `libpcre2-32-0` (1 DYN),
  `libpcre2-dev`, `libpcre2-posix3` (1 DYN), `pcre2-utils` (2 EXEC). All ELF
  LoongArch.

### 4.3 libedit — SUCCESS

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 3 debs. Log:
  `reports/work/t76-clean-libedit.log`.
- T62 match `libedit2`:
  - clean/reference SHA256
    `c25b678257c75df780c84f477a10472aec107360c57e20927b0539fdfa6e1e31`
  - **byte-identical**; file list yes; shlibs same
    (`libedit 2 libedit2 (>= 3.1-20180525-1)`); ELF DYN LoongArch;
    Installed-Size 239/239.
- Extras (outside T62): `libedit-dev`, `libeditreadline-dev` (no ELF).

### 4.4 libmd — SUCCESS

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 2 debs. Log:
  `reports/work/t76-clean-libmd.log`.
- T62 match `libmd0`:
  - clean SHA256 `63ef38190704985e872234e628e43d3b2381d4fca60424ba0a2decc849725289`
  - reference `data/processed/w3-build/libmd/libmd0_1.1.0-2build1.1_loong64.deb`
    SHA256 `cdd912ea48508bad3d398ef5871855b31b946edf040b3d03ff0237473a56252f`
  - **not byte-identical**; file list yes; shlibs same
    (`libmd 0 libmd0 (>= 1.1.0)`; udeb line same); ELF DYN LoongArch;
    Installed-Size 91/91.
  - only control difference: `Depends` clean `libc6 (>= 2.39)` vs ref
    `libc6:loong64 (>= 2.39)`.
- Extra (outside T62): `libmd-dev` (no ELF).

### 4.5 mawk — SUCCESS

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 1 deb. Log:
  `reports/work/t76-clean-mawk.log`.
- T62 match `mawk`:
  - clean SHA256 `bcb08eb94064b49205fc10d85a840f6cd0b54da55236868d8e8864d6333907d4`
  - reference `data/processed/w3-build/mawk/mawk_1.3.4.20240123-1build1_loong64.deb`
    SHA256 `1c1ec8fa18774b7387b551821c033818fb0f8e44668626067c8b6ca8b56a2dbb`
  - **not byte-identical**; file list yes; shlibs n/a; ELF EXEC LoongArch;
    Installed-Size 230/230.
  - only control difference: `Depends` clean `libc6 (>= 2.39)` vs ref
    `libc6:loong64 (>= 2.39)`.
- No extras.

### 4.6 Comparison summary

| source | T62 package | byte-identical | control difference | file list | shlibs | ELF |
|---|---|---|---|---|---|---|
| `p11-kit` | **no clean deb** | n/a | build failed at `dh_missing` | n/a | n/a | n/a |
| `pcre2` | `libpcre2-8-0` | no | `Depends` `libc6` vs `libc6:loong64` | same | same | DYN LoongArch |
| `libedit` | `libedit2` | **yes** | none | same | same | DYN LoongArch |
| `libmd` | `libmd0` | no | `Depends` `libc6` vs `libc6:loong64` | same | same | DYN LoongArch |
| `mawk` | `mawk` | no | `Depends` `libc6` vs `libc6:loong64` | same | n/a | EXEC LoongArch |

Extras outside T62's 140-package closure (do not silently add):
`libpcre2-16-0`, `libpcre2-32-0`, `libpcre2-dev`, `libpcre2-posix3`,
`pcre2-utils`, `libedit-dev`, `libeditreadline-dev`, `libmd-dev`.

All 4 T62 matches have identical file lists and matching shlibs; all clean
ELF is LoongArch. **9 ELF files total, 0 non-LoongArch**. p11-kit has no
clean deb and therefore no ELF/file-list/shlibs comparison.

## 5. Standardized `-isystem` outcome

- All five T76 attempts used `-isystem` for target headers.
- No successful source needed `-I`; `t76-clean-build-summary.json` records
  `include_style=isystem` and `sources_needing_include_fallback=[]`.
- The p11-kit failure occurs after compilation, at the install/`dh_missing`
  stage; it is not an include-style failure.
- Together with T74 and T75, 14 sources in the last three batches clean-built
  under the `-isystem` harness; earlier T69/T71/T72 outputs remain unchanged
  and have not been re-tested under `-isystem`.

## 6. Cumulative coverage and blockers

| Batch | Sources clean-built | T62 matches | Clean debs | Extras | Byte-identical |
|---|---:|---:|---:|---:|---:|
| T69 | 3 | 4 | 7 | 3 | 1 (`dash`) |
| T71 | 4 | 5 | 12 | 7 | 1 (`libbsd0`) |
| T72 | 1 | 1 | 5 | 4 | 0 |
| T73 | 0 (libseccomp/gnupg2 blocked at Build-Depends) | 0 | 0 | 0 | 0 |
| T74 | 5 | 5 | 13 | 8 | 2 |
| T75 | 5 | 6 | 17 | 11 | 3 |
| T76 | **4** (attempted 5; p11-kit failed) | 4 | 12 | 8 | 1 (`libedit2`) |
| **Total** | **22 / 81** | **25 / 140** | **66** | **41** | **8** |

Clean source coverage is 22/81; successful T76 sources are `pcre2`,
`libedit`, `libmd`, and `mawk`. All 22 successful cumulative sources are
among T69's 37 full-satisfied and 48 arch-only-satisfied sources.

Remaining blockers:

- **New T76 p11-kit build blocker:** target `systemd.pc` yields
  sysroot-prefixed `systemduserunitdir`; p11-kit installs unit files under
  `debian/tmp/<target-sysroot>/usr/lib/systemd/user`, and `dh_missing` aborts.
  No missing Build-Depends; no T72 local rule/patch. Historical T62 p11-kit
  was built `With systemd: no`; current target status finds libsystemd.
- **T73 governed sources:** `libseccomp` and `gnupg2` patch layers are ready
  but clean builds are blocked by Build-Depends:
  `python3-all-dev:any libpython3-all-dev cython3:native` (libseccomp) and
  arch-only `gpgrt-tools libldap2-dev libsqlite3-dev libusb-1.0-0-dev` plus
  full mingw-related dependencies (gnupg2).
- **T69 Build-Depends:** 33/81 arch-only blockers remain (32 unmet-dep
  sources plus `util-linux` `libedit-dev` conflict); `bzip2`/`gzip` remain
  full-Build-Depends-Indep blocked.
- **Local rule provenance:** T72's 19 local `debian/rules` sources remain;
  `zlib` and `gnupg2` have governed patches, `libseccomp` has a governed local
  overlay series, while the other rule-patch sources (`sed`, `systemd`,
  `util-linux`, `apparmor`, etc.) still need explicit series/provenance.
  `gcc-14` and `glibc` remain high-risk core metadata gaps.
- **Control/reproducibility differences:** T76 `libpcre2-8-0`, `libmd0`, and
  `mawk` use `libc6` vs reference `libc6:loong64`; T75's `libc6`/nettle
  differences and T74's `Pre-Depends`/`tar` size differences remain
  unreviewed. T69's `base-files` x86-64 `locale-check` defect remains open.
- No T76 deb was adopted into T62/T67b/T70/T64-attempt4; no full M3 closure
  claim.

## 7. Recommended next steps

1. **Handle p11-kit deliberately:** either add an explicit harness/configure
   override `systemduserunitdir=/usr/lib/systemd/user` and retest from a fresh
   dsc, or add a reviewed governed cross-systemd patch. Do not count the
   current failed attempt as success and do not use `-d`.
2. **Review T76 control differences** (`libc6` vs `libc6:loong64` for pcre2,
   libmd, mawk) and prior T74/T75 differences before any clean-output
   adoption.
3. **Continue with remaining full-satisfied, patch-free sources** such as
   `adduser`, `argon2`, `debianutils`, `hostname`, `init-system-helpers`,
   `libmicrohttpd`, `libunistring`, `openssl`, `sensible-utils`, `sysvinit`,
   `ubuntu-keyring`, `ucf`, and `xxhash` (verify T72 rules first).
4. **Unblock T73 libseccomp/gnupg2** with their exact missing Build-Depends,
   then rerun the governed series clean builds.
5. **Adopt `-isystem` as standard** after retesting earlier T69/T71/T72 sources
   under it.
6. **Govern remaining local patch sources** (priority `gcc-14`, `glibc`,
   `cryptsetup`, then `sed`/`systemd`/`util-linux`/`apparmor`, etc.) with
   ordered series/SHA manifests.

## 8. Artifacts

- `reports/work/m3-clean-build-batch4-report.md` (this report)
- `reports/work/t76-clean-build-commands.txt`
- `reports/work/t76-clean-build-results.tsv` (5 attempts; 4 SUCCESS, 1
  FAILED_BUILD)
- `reports/work/t76-clean-builds-manifest.tsv` (12 clean debs)
- `reports/work/t76-clean-build-summary.json`
- `reports/work/t76-clean-build-verify.log`
- Logs: `reports/work/t76-clean-{p11-kit,pcre2,libedit,libmd,mawk}.log`
- Scripts: `scripts/test/m3-clean-build-t76-isystem.sh`,
  `scripts/test/m3-verify-t76-clean-builds.py`
- Isolated outputs:
  `data/processed/m3-t76-clean/{p11-kit,pcre2,libedit,libmd,mawk}/`
  (p11-kit source tree/no deb; the others 12 debs with status/changes/
  buildinfo)

No T62/T67b/T70/T64-attempt4/T59/T52/T53/T58, canonical target
sysroot/shlibs, or T69/T71/T72/T73/T74/T75 outputs were modified.

## 9. Lead correction note (2026-12-28)

- The T69 `base-files` x86-64 `/usr/bin/locale-check` defect was **fixed in T70 attempt 4** using clean base-files `2c0136...`; any T76 wording listing it as open/unresolved is stale relative to T70. T76 did not modify T70/attempt4/T62/T67b or adopt any clean deb. Attempt3 remains defect evidence only and is not the host candidate.
