# M3 T87 — clean builds of cryptsetup, dpkg, and libcap-ng

Date: 2026-12-28 (T87 window ~05:21–05:27 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Direct answer:** **cryptsetup and dpkg cleanly built with no `-d`** under
governed provenance, producing **6 + 3 = 9** debs. **libcap-ng did not
build**: Build-Depends checks passed, but configure failed because
`python3-config` / the target Python 3.12 runtime+dev package is absent;
0 debs. T87 adds **2 clean sources**, **2 T62 matches**, **9 clean debs**,
**7 extras**, and **1 byte-identical package**. No candidate source was
adopted. No full M3 claim; host attempt4 remains pending.

## 1. Scope and constraints

- Build host only. No host package installs; no host `/etc` or `/usr` edits;
  no SSH/BMC/kexec; no host QEMU; no git commits or docs edits; no candidate/
  repo/rootfs/ISO changes.
- T53/T58 target sysroot and canonical `target-sysroot`/`target-shlibs` were
  read-only. T62/T67b/T70/T64-attempt4/T59/T52/T53/T58 and T69–T86 outputs
  were not modified.
- New T87 outputs: `data/processed/m3-t87-clean/`,
  `reports/work/t87-*`, `patches/{cryptsetup,libcap-ng}/*`, scripts
  `scripts/test/m3-{clean-build-t87-series.sh,verify-t87-clean-builds.py}`.
- No external downloads in T87 (T86 sources reused). No `-d`, no `-nc`, no
  `nopython` fallback, no source-tree substitution for T62/T67b dsc.

## 2. Governed provenance per source

### 2.1 cryptsetup — local metadata patch, no rules diff

- T72: `rules_diff=no`, `modified_debian_files=debian/control`,
  local patch `patches/cryptsetup/0001-bootstrap-add-loong64-to-suspend-arch.patch`
  (adds `loong64` to `cryptsetup-suspend` Architecture).
- Existing patch preserved. New `patches/cryptsetup/series` and
  `manifest.tsv` govern it. Fresh dsc apply: dry-run rc0, apply rc0 (exact
  context); resulting `debian/control` SHA256
  `b99a28561f040e2f922e65febe1b2cd48cf94e7b8b56216ef98af4a5b947679c`,
  matching the T62 build-tree control.
- No local rules change; no separate rules patch needed.

### 2.2 dpkg — no local rules or patch; fresh dsc unchanged

- T72: `rules_diff=no`; `modified_debian_files` empty; `local_patch_files`
  empty. The only T72 build-tree difference is source file
  `build-aux/ltmain.sh`, classified `autotools-generated`; it is not a local
  patch and was not reused.
- No series was created; T87 built the fresh dsc unchanged with
  `series=none`. No T62 tree content was silently used.

### 2.3 libcap-ng — local rules patch governed

- T72: `rules_diff=yes` (`debian/rules`), local patch
  `patches/libcap-ng/0001-bootstrap-nopython-install.patch`; README preserved.
- Existing patch preserved. New `patches/libcap-ng/series` and `manifest.tsv`
  govern it. Fresh dsc apply rc0 with **fuzz 1, offset 5**; resulting
  `debian/rules` SHA256
  `92a9e236b1d52c0bac9b77d6ab7969231b6843de679c1a4b5c9e3a70a7d8f5cb`,
  matching the T62 build-tree rules.
- T72 `modified_source_files=INSTALL` is a build-tree artifact, not applied as
  a local patch. No stale/unused patch was applied.

## 3. Build results

All builds used the T87 harness:

- fresh dsc; governed series (or `none` for dpkg);
- temp admin = host + T69 target + T83 deps + all T86 debs, including target
  `pkgconf`/`autoconf-archive`/`python3-defaults` and T83 deps;
- workspace-native pkgconf on PATH
  (`data/processed/m3-t86-builddeps/host-tools/pkgconf/bin`);
- explicit target `CC`/`CXX`, target `-isystem`, `-L`,
  `-Wl,-rpath-link`, `DEB_BUILD_PROFILES=nocheck,nodoc`;
- `dpkg-buildpackage -a loong64 -B -uc -us -j2`; **no `-d`, no `-nc`**.

### 3.1 cryptsetup — SUCCESS

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`.
- 6 debs: `cryptsetup`, `cryptsetup-bin`, `cryptsetup-ssh`,
  `cryptsetup-suspend`, `libcryptsetup12`, `libcryptsetup-dev`.
- `libcryptsetup12` is byte-identical to its T62 reference; other 5 are
  extras; file list for the match is same; control diff empty; shlibs same.
- Log: `reports/work/t87-clean-cryptsetup.log`.

### 3.2 dpkg — SUCCESS

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; `series=none`.
- 3 debs: `dpkg`, `dselect`, `libdpkg-dev`.
- `dpkg` matches T62 but is **not byte-identical**:
  - control diff `Installed-Size` (5916 clean vs 5996 reference) and
    `Pre-Depends` (clean adds `zlib1g` at the end; reference lacks it);
  - file list same; shlibs none.
- `dselect` and `libdpkg-dev` are extras; no byte-identical dpkg package.
- Log: `reports/work/t87-clean-dpkg.log`.

### 3.3 libcap-ng — FAILED_BUILD

- `check_rc=0`, `check_arch_only_rc=0`, patch apply rc0; **`build_rc=2`**,
  **0 debs**.
- Exact failure at configure:
  `checking for python3-config... no`
  `Python3 bindings were selected but python3-config was not found.`
- T86 built only `python3-defaults` meta packages; target `python3.12`
  runtime and development packages are still absent. `python3.12` is itself
  blocked (T86 preflight: `libgdbm-dev`, `libbluetooth-dev`, `libnsl-dev`,
  `libsqlite3-dev`, `libgpm2`, `systemtap-sdt-dev`, `valgrind-if-available`).
- The `nopython` profile/`--without-python3` path was **not** used as a
  fallback; the requested `nocheck,nodoc` build is recorded as failed.
- Log: `reports/work/t87-clean-libcap-ng.log`.

## 4. Verification

Verifier: `scripts/test/m3-verify-t87-clean-builds.py`
(`reports/work/t87-clean-builds-manifest.tsv`,
`t87-clean-build-results.tsv`, `t87-clean-build-summary.json`).

T87 summary:

- clean debs: **9**
- T62 matches: **2** (`libcryptsetup12`, `dpkg`)
- extras: **7** (`cryptsetup`, `cryptsetup-bin`, `cryptsetup-ssh`,
  `cryptsetup-suspend`, `libcryptsetup-dev`, `dselect`, `libdpkg-dev`)
- byte-identical: **1** (`libcryptsetup12`)
- ELF files: **19 total; all LoongArch; 0 foreign**
- include style: `isystem`; fallback list empty
- libcap-ng: 0 debs; no ELF or comparison possible

Closure comparison (140-package T62 closure): T87 adds 2 matches;
cumulative matches **58/140**. No adoption.

## 5. Cumulative status and remaining blockers

| measure | value |
|---|---:|
| clean candidate sources | **49 / 81** |
| T62 matches | **58 / 140** |
| clean candidate debs | **136** |
| extras | **78** |
| byte-identical | **29** |
| full-satisfied clean-built | **37 / 37** |
| T69 arch-only Build-Depends-blocked | **29 / 81** |
| arch-only Build-Depends passing | **52 / 81** |
| clean-built among those | **49 / 52** |
| not clean, Build-Depends passing | `debconf`, `tzdata`, `libcap-ng` |

T87 closes:

- cryptsetup and dpkg as clean candidate sources;
- T72 metadata patch for cryptsetup is now governed;
- T72 rules patch for libcap-ng is now governed (but build failed).

T72 rule-source governance now: **5 / 19** explicitly governed
(`apt`, `gnupg2`, `sed`, `zlib`, `libcap-ng`); **14 / 19** ungoverned and
blocked. `gnupg2` is governed but blocked. The remaining T69 29 blocked
sources list is unchanged from T86 (`reports/work/t86-blocked-after.tsv`).
T69 arch-only blocked count remains **29/81**; T87 changes only the clean
classification of cryptsetup/dpkg, not the blocker count.

## 6. Recommended next steps

1. **Unblock target Python** for libcap-ng: build/acquire `python3.12` plus
   its missing dependencies (or satisfy actual target Python dev packages),
   then rerun the governed libcap-ng series with the requested profiles.
   The existing `nopython` profile path is available only as an explicit
   Python-less bootstrap choice; it was not used for this requested build.
2. **Review/accept cryptsetup/dpkg differences** before any adoption:
   cryptsetup's 5 extras and `dpkg` `Installed-Size`/`Pre-Depends` delta;
   `libcryptsetup12` is byte-identical.
3. **OpenLDAP/libldap2-dev** remains the next high-value blocked dependency
   (T86 exact blockers); later sources (`audit`, `curl`, `gnupg2`) depend
   on it.
4. Continue T85 rule-source closure using T86/T87 artifacts; the remaining
   14 ungoverned T72 rule sources are still blocked.

## 7. Artifacts

- `reports/work/m3-clean-build-core-report.md` (this report)
- `reports/work/t87-clean-build-commands.txt`
- `reports/work/t87-clean-{cryptsetup,dpkg,libcap-ng}.log`
- `reports/work/t87-clean-builds-manifest.tsv`,
  `t87-clean-build-results.tsv`, `t87-clean-build-summary.json`
- `patches/cryptsetup/{series,manifest.tsv}`,
  `patches/libcap-ng/{series,manifest.tsv}`
- `scripts/test/m3-clean-build-t87-series.sh`,
  `scripts/test/m3-verify-t87-clean-builds.py`
- Outputs: `data/processed/m3-t87-clean/{cryptsetup,dpkg,libcap-ng}/`

No host package was installed. No candidate/repo/rootfs/ISO change, adoption,
SSH/BMC/kexec, host QEMU, git commit, or docs edit occurred. No full M3 claim
is made. Host attempt4 remains pending.
