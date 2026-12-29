# M3 T75 — third no-`-d` clean batch with standardized `-isystem`

Date: 2026-12-28 (T75 window ~03:46–03:51 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** third batch of clean no-`-d` rebuilds using T74's standardized
`-isystem` target-header harness. This is partial clean-build coverage, **not**
a full M3 clean closure or release claim.

Constraints observed: build host only; **no host package installs**, no
SSH/BMC/kexec, no host QEMU, no git mutations/commits, no docs/README/handoff
edits, no candidate/ISO changes. No writes were made to T62/T67b/T70/
T64-attempt4/T59/T52/T53/T58 artifacts, canonical shared
`target-sysroot`/`target-shlibs`, or T69/T71/T72/T73/T74 outputs. T75
outputs are new files under `reports/work/t75-*`,
`data/processed/m3-t75-clean/`, and `scripts/test/m3-*`.

## 1. Headline results

| Item | Exact result |
|---|---:|
| T75 selected sources | **5**: `libsepol`, `libxcrypt`, `libzstd`, `lz4`, `nettle` |
| T69 eligibility | All 5 are T69 merged host+target `-B` **and** full satisfied; preflight rc=0 |
| T72 local-rule status | No local `debian/rules` patch and no `patches/<source>/` directory for all 5 |
| T75 clean builds | **5 / 5 SUCCESS**: `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0` |
| Target header style | **`-isystem` for all 5**; no `-I` fallback required |
| Clean debs produced | **17** |
| Clean debs matching T62 package names/versions | **6** (`libsepol2`, `libcrypt1`, `libzstd1`, `liblz4-1`, `libhogweed6t64`, `libnettle8t64`) |
| Clean debs outside T62 closure | **11** |
| Byte-identical T62 matches | **3** (`libcrypt1`, `liblz4-1`, `libnettle8t64`) |
| Clean ELF audit | **20 ELF files total; 0 non-LoongArch** |
| T75 Build-Depends blockers | **0**; no failed patch/build attempts |
| Cumulative clean sources (T69+T71+T72+T74+T75) | **18 / 81** |
| Cumulative T62 package matches | **21 / 140** |
| Cumulative clean debs / extras / byte-identical | **54 / 33 / 7** |
| Full M3 clean closure | **No** |

Key findings:

1. **All five T75 sources clean-build with `-isystem`, without `-d`.** This
   extends the T74 `-isystem` result to five more patch-free,
   full-Build-Depends-satisfied sources; no source needed an `-I` fallback.
2. **Three T75 matched packages are byte-identical** to their T62 references:
   `libcrypt1`, `liblz4-1`, and `libnettle8t64`. The other three
   (`libsepol2`, `libzstd1`, `libhogweed6t64`) differ only in control
   `Depends` metadata.
3. **No selected source has a T72 local `debian/rules` patch.** `libsepol`,
   `libxcrypt`, `libzstd`, and `lz4` have no dsc-origin file differences in
   T72; `nettle` has 4 autotools-generated modifications but no local rule or
   patch. This batch measures generic clean rebuilds, not remediation of the
   remaining local-patch sources.
4. **The clean gate is still partial:** 18/81 sources clean-built cumulatively;
   T73's libseccomp/gnupg2 series remain blocked at Build-Depends; T69's 33/81
   build-dep blockers and T72's remaining local-rule provenance gaps remain.

## 2. Selection and preflight

All five sources are full-satisfied in T69 and have no local rule-patch
dependency in T72:

| source | version | dsc | T69 `-B` | T69 full | T72 rules diff |
|---|---|---|---|---|---|
| `libsepol` | `3.5-2build1` | `data/raw/w3/libsepol/libsepol_3.5-2build1.dsc` | yes | yes | no |
| `libxcrypt` | `1:4.4.36-4build1` | `data/raw/w3/libxcrypt/libxcrypt_4.4.36-4build1.dsc` | yes | yes | no |
| `libzstd` | `1.5.5+dfsg2-2ubuntu0.1` | `data/raw/w3/libzstd/libzstd_1.5.5+dfsg2-2ubuntu0.1.dsc` | yes | yes | no |
| `lz4` | `1.9.4-1build1.1` | `data/raw/w3/lz4/lz4_1.9.4-1build1.1.dsc` | yes | yes | no |
| `nettle` | `3.9.1-2.2build1.1` | `data/raw/w3/nettle/nettle_3.9.1-2.2build1.1.dsc` | yes | yes | no |

Preflight against the T69 reconstructed host+target status returned rc=0 for
all five. The T75 fresh-dsc runs then recorded full
`check_rc=0` and `check_arch_only_rc=0` for every source. All five have no
`patches/<source>/` directory. `libsepol`, `libxcrypt`, `libzstd`, and `lz4`
have zero T72 dsc-origin differences; `nettle` has 4 generated-file
differences but no local rules patch.

Previously completed sources (`acl`, `dash`, `base-files`, `gmp`, `attr`,
`libbsd`, `diffutils`, `zlib`, `grep`, `findutils`, `tar`, `libevent`,
`libmnl`) were not repeated. `chrony`, `libseccomp`, `gnupg2`, `gcc-14`, and
`glibc` were excluded per task/known blockers; `bzip2`/`gzip` remain
full-Build-Depends-blocked and `sed` remains a local-rules-patch source.

## 3. Harness and exact commands

Reusable runner: `scripts/test/m3-clean-build-t75-isystem.sh` (a T75 copy of
the T74 `-isystem` harness; T74 files were not modified).
Commands/environment: `reports/work/t75-clean-build-commands.txt`.

For each source:

- fresh `dpkg-source --no-check -x <dsc>
  data/processed/m3-t75-clean/<source>/src`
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

All logs record `include_style: isystem`; verifier summary has
`sources_needing_include_fallback=[]`.

## 4. Per-source clean-build results

### 4.1 libsepol

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 3 debs:
  `libsepol2`, `libsepol-dev`, `sepol-utils`. Log:
  `reports/work/t75-clean-libsepol.log`.
- T62 match `libsepol2`:
  - clean SHA256 `614b5ba50e32c61fd057218bca6f163df6ad9d52dd8528877e03eab8c78985de`
  - reference `data/processed/w3-build/libsepol/libsepol2_3.5-2build1_loong64.deb`
    SHA256 `22bf44acdcc6f71cb751e62e0f7af1bfcaffd57bb83d52f9f23dbd2a973c7ac8`
  - **not byte-identical**; file list yes; shlibs same
    (`libsepol 2 libsepol2 (>= 3.5)`); ELF DYN LoongArch; Installed-Size
    753/753.
  - only control difference: `Depends` clean `libc6 (>= 2.39)` vs ref
    `libc6:loong64 (>= 2.39)`.
- `libsepol-dev` and `sepol-utils` are extras outside T62; `sepol-utils` has
  6 ELF files, all LoongArch.

### 4.2 libxcrypt

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 3 debs:
  `libcrypt1`, `libcrypt-dev`, `libxcrypt-source` (all). Log:
  `reports/work/t75-clean-libxcrypt.log`.
- T62 match `libcrypt1`:
  - clean/reference SHA256
    `2747b2e6a01db6a330a011d6126130b66f9670558838aee3d7174568da8d299e`
  - **byte-identical**; file list yes; shlibs same
    (`libcrypt 1 libcrypt1 (>= 1:4.4.36)`; udeb line same); ELF DYN
    LoongArch; Installed-Size 242/242.
- `libcrypt-dev` and `libxcrypt-source` are extras outside T62.

### 4.3 libzstd

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 3 debs:
  `libzstd1`, `libzstd-dev`, `zstd`. Log:
  `reports/work/t75-clean-libzstd.log`.
- T62 match `libzstd1`:
  - clean SHA256 `c07cc99356f2b282a402764e0828c481d7be68baf02f680f37461a822d3139f4`
  - reference `data/processed/w3-build/libzstd/libzstd1_1.5.5+dfsg2-2ubuntu0.1_loong64.deb`
    SHA256 `babf0e0193748f162e531d0635bee4efc9dc02e482847dfa82583cc252242652`
  - **not byte-identical**; file list yes; shlibs same
    (`libzstd 1 libzstd1 (>= 1.5.5)`; udeb line same); ELF DYN LoongArch;
    Installed-Size 698/698.
  - only control difference: `Depends` clean `libc6 (>= 2.39)` vs ref
    `libc6:loong64 (>= 2.39)`.
- `libzstd-dev` and `zstd` (2 ELF) are extras outside T62.

### 4.4 lz4

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 4 debs:
  `liblz4-1`, `liblz4-dev`, `liblz4-tool` (all), `lz4`. Log:
  `reports/work/t75-clean-lz4.log`.
- T62 match `liblz4-1`:
  - clean/reference SHA256
    `d94eb3a003e45dac13c80e1119632bc288d835b24ff8d360f1be121b3d2ef8e0`
  - **byte-identical**; file list yes; shlibs same
    (`liblz4 1 liblz4-1 (>= 1.9.4)`); ELF DYN LoongArch; Installed-Size
    150/150.
- `liblz4-dev`, `liblz4-tool`, and `lz4` (1 ELF) are extras outside T62.

### 4.5 nettle

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 4 debs:
  `libhogweed6t64`, `libnettle8t64`, `nettle-bin`, `nettle-dev`. Log:
  `reports/work/t75-clean-nettle.log`.
- T62 matches (2 packages):
  - `libnettle8t64`: clean/reference SHA256
    `56b2567aca031994f913c892af6f0d9f13597f2b3f5a1904fe3e158b1f982879`;
    **byte-identical**; file list yes; shlibs same
    (`libnettle 8 libnettle8t64 (>= 3.9.1)`); ELF DYN LoongArch;
    Installed-Size 385/385.
  - `libhogweed6t64`: clean SHA256
    `8a6bd680b6218b1332e0d2b1395b1505aa74e9c41c1e7567bbea43f3ef8ed2d4`;
    reference `15bac51951d8689e155735e4a8b40708b7868ecabef563164395213018bad32c`;
    **not byte-identical**; file list yes; shlibs same
    (`libhogweed 6 libhogweed6t64 (>= 3.9.1)`); ELF DYN LoongArch;
    Installed-Size 345/345.
    - control difference: `Depends` clean includes
      `libnettle8t64 (>= 3.9.1)` while ref has `libnettle8t64` (no version
      constraint); other deps `libc6 (>= 2.39)` and
      `libgmp10 (>= 2:6.3.0+dfsg)` are the same.
- `nettle-bin` (5 ELF) and `nettle-dev` are extras outside T62.

### 4.6 Comparison summary

| source | T62 package(s) | byte-identical | control difference | file list | shlibs | ELF |
|---|---|---|---|---|---|---|
| `libsepol` | `libsepol2` | no | `Depends` `libc6` vs `libc6:loong64` | same | same | DYN LoongArch |
| `libxcrypt` | `libcrypt1` | **yes** | none | same | same | DYN LoongArch |
| `libzstd` | `libzstd1` | no | `Depends` `libc6` vs `libc6:loong64` | same | same | DYN LoongArch |
| `lz4` | `liblz4-1` | **yes** | none | same | same | DYN LoongArch |
| `nettle` | `libhogweed6t64` | no | `Depends` adds `libnettle8t64 (>= 3.9.1)` version constraint | same | same | DYN LoongArch |
| `nettle` | `libnettle8t64` | **yes** | none | same | same | DYN LoongArch |

Extras outside T62's 140-package closure (do not silently add):
`libsepol-dev`, `sepol-utils`, `libcrypt-dev`, `libxcrypt-source`,
`libzstd-dev`, `zstd`, `liblz4-dev`, `liblz4-tool`, `lz4`, `nettle-bin`,
`nettle-dev`.

All 6 T62 matches have identical file lists and matching shlibs; all T75
clean ELF is LoongArch. **20 ELF files total, 0 non-LoongArch**.

## 5. Standardized `-isystem` outcome

- All five T75 sources built successfully with `-isystem` for target sysroot
  headers.
- No source needed `-I`; `t75-clean-build-summary.json` records
  `include_style=isystem` and `sources_needing_include_fallback=[]`.
- Together with T74's five sources, 10 additional patch-free sources have now
  clean-built successfully with `-isystem`; this supports adopting it as the
  standard clean-build header policy after a regression pass over the older
  T69/T71/T72 outputs.

## 6. Cumulative coverage and blockers

| Batch | Sources clean-built | T62 matches | Clean debs | Extras | Byte-identical |
|---|---:|---:|---:|---:|---:|
| T69 | 3 | 4 | 7 | 3 | 1 (`dash`) |
| T71 | 4 | 5 | 12 | 7 | 1 (`libbsd0`) |
| T72 | 1 | 1 | 5 | 4 | 0 |
| T73 | 0 (libseccomp/gnupg2 blocked at Build-Depends) | 0 | 0 | 0 | 0 |
| T74 | 5 | 5 | 13 | 8 | 2 |
| T75 | 5 | 6 | 17 | 11 | 3 |
| **Total** | **18 / 81** | **21 / 140** | **54** | **33** | **7** |

Clean source coverage is 18/81 overall; all 18 successful sources are among
T69's 37 full-satisfied and 48 arch-only-satisfied sources. T75 adds 5
sources, 6 matched T62 packages, 17 clean debs, 11 extras, and 3
byte-identical matches.

Remaining blockers:

- **T73 governed sources:** `libseccomp` and `gnupg2` patch series apply
  cleanly but clean builds are blocked by Build-Depends:
  `python3-all-dev:any libpython3-all-dev cython3:native` (libseccomp) and
  arch-only `gpgrt-tools libldap2-dev libsqlite3-dev libusb-1.0-0-dev` plus
  full mingw-related dependencies (gnupg2).
- **T69 Build-Depends:** 33/81 arch-only blockers remain (32 unmet-dep
  sources plus `util-linux` `libedit-dev` conflict); `bzip2`/`gzip` are
  full-Build-Depends-Indep blocked.
- **Local rule provenance:** T72's 19 local `debian/rules` sources remain;
  `zlib` has a governed canonical patch and `gnupg2` now has governed patches,
  while the other rule-patch sources (including `sed`, `systemd`, `util-linux`,
  `apparmor`, etc.) still need explicit series/provenance. `gcc-14` and
  `glibc` remain high-risk core metadata gaps.
- **Control/reproducibility differences:** T75 `libsepol2`/`libzstd1` use
  `libc6` vs reference `libc6:loong64`; `libhogweed6t64` adds a version
  constraint. T74's `grep`/`findutils`/`tar` Pre-Depends and `tar`
  Installed-Size differences also remain unreviewed. T69's `base-files`
  x86-64 `locale-check` defect remains open.
- No T75 deb was adopted into T62/T67b/T70/T64-attempt4; no full M3 closure
  claim.

## 7. Recommended next steps

1. **Review T75 control differences** (`libsepol2`, `libzstd1`,
   `libhogweed6t64`) and T74 differences before any clean-output adoption;
   determine whether `libc6` vs `libc6:loong64` and the nettle version
   constraint are expected target-status outcomes or metadata divergences.
2. **Continue with remaining full-satisfied, patch-free sources** (e.g.
   `p11-kit`, `pcre2`, `libedit`, plus other T69-eligible sources not yet
   built), using the same T75 `-isystem` harness.
3. **Unblock T73 libseccomp/gnupg2** with their exact missing Build-Depends,
   then rerun the governed series clean builds; do not use `-d`.
4. **Adopt `-isystem` as the standard** after retesting a representative
   subset of earlier T69/T71/T72 sources under it.
5. **Govern remaining local patch sources** (priority `gcc-14`, `glibc`,
   then `sed`, `systemd`, `util-linux`, `apparmor`, etc.) with ordered
   series/SHA manifests; preserve the immutable T67b/T62 dsc unless a
   separately versioned patched source set is approved.
6. Keep target/host build-dependency models explicit (T69's 33/81 gaps,
   `util-linux` `libedit-dev` isolation), preserve T69/T71/T72/T73/T74
   outputs, and make no full M3 claim.

## 8. Artifacts

- `reports/work/m3-clean-build-batch3-report.md` (this report)
- `reports/work/t75-clean-build-commands.txt`
- `reports/work/t75-clean-build-results.tsv` (5 source attempts)
- `reports/work/t75-clean-builds-manifest.tsv` (17 clean debs)
- `reports/work/t75-clean-build-summary.json`
- `reports/work/t75-clean-build-verify.log`
- Logs: `reports/work/t75-clean-{libsepol,libxcrypt,libzstd,lz4,nettle}.log`
- Scripts: `scripts/test/m3-clean-build-t75-isystem.sh`,
  `scripts/test/m3-verify-t75-clean-builds.py`
- Isolated outputs:
  `data/processed/m3-t75-clean/{libsepol,libxcrypt,libzstd,lz4,nettle}/`
  (17 debs plus per-source status and changes/buildinfo)

No T62/T67b/T70/T64-attempt4/T59/T52/T53/T58, canonical target
sysroot/shlibs, or T69/T71/T72/T73/T74 outputs were modified.
