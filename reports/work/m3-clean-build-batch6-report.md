# M3 T78 — batch 6 clean no-`-d` rebuilds with standardized `-isystem`

Date: 2026-12-28 (T78 window ~04:10–04:14 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** sixth batch of clean no-`-d` rebuilds using the T77
`-isystem`/series harness. This is partial clean-build coverage, **not** a
full M3 clean closure or release claim.

Constraints observed: build host only; **no host package installs**, no
SSH/BMC/kexec, no host QEMU, no git mutations/commits, no docs/README/handoff
edits, no candidate/ISO changes. No writes were made to T62/T67b/T70/
T64-attempt4/T59/T52/T53/T58 artifacts, canonical shared
`target-sysroot`/`target-shlibs`, or T69/T71/T72/T73/T74/T75/T76/T77 outputs.
T78 outputs are new files under `reports/work/t78-*`,
`data/processed/m3-t78-clean/`, and `scripts/test/m3-*`.

## 1. Headline results

| Item | Exact result |
|---|---:|
| T78 selected sources | **5**: `debianutils`, `init-system-helpers`, `sensible-utils`, `ucf`, `xxhash` |
| T69 eligibility | All 5 are T69 merged host+target `-B` **and** full satisfied; preflight rc=0 |
| T72 local-rule status | No local `debian/rules` patch and no `patches/<source>/` directory for all 5 |
| T78 clean-build results | **5 / 5 SUCCESS**: all `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0` |
| Clean debs produced | **8** |
| Clean debs matching T62 package names/versions | **5** (`debianutils`, `init-system-helpers`, `sensible-utils`, `ucf`, `libxxhash0`) |
| Clean debs outside T62 closure | **3** (`init`, `libxxhash-dev`, `xxhash`) |
| Byte-identical T62 matches | **4** (`init-system-helpers`, `sensible-utils`, `ucf`, `libxxhash0`) |
| Clean ELF audit | **5 ELF files total; 0 non-LoongArch** |
| Target header style | **`-isystem` for all 5**; no `-I` fallback |
| T78 Build-Depends blockers | **0** |
| Cumulative clean sources (T69+T71+T72+T74+T75+T76+T77+T78) | **32 / 81** |
| Cumulative T62 package matches | **35 / 140** |
| Cumulative clean debs / extras / byte-identical | **86 / 51 / 15** |
| Full-satisfied sources still not clean-built | **5 / 37** (`adduser`, `openssl`, `sed`, `sysvinit`, `ubuntu-keyring`) |
| Full-satisfied **patch-free** sources still not clean-built | **4 / 35** (`adduser`, `openssl`, `sysvinit`, `ubuntu-keyring`) |
| Full M3 clean closure | **No** |

Direct answer: **No, not all full-satisfied patch-free sources are covered.**
After T78, 31 of the 35 full-satisfied patch-free sources are clean-built;
four remain unbuilt (`adduser`, `openssl`, `sysvinit`, `ubuntu-keyring`).
`sed` is also full-satisfied but requires a governed local-rule series
before a clean-build attempt.

Key findings:

1. **All five T78 sources clean-build with `-isystem` and no `-d`**, with no
   patch series, no Build-Depends failures, and no build failures.
2. **Four T78 matched packages are byte-identical** to T62:
   `init-system-helpers`, `sensible-utils`, `ucf`, and `libxxhash0`.
   `debianutils` is not byte-identical; only its `Pre-Depends` uses
   `libc6` vs T62 `libc6:loong64`.
3. **T78 adds 8 clean debs, 5 T62 matches, 3 extras, 4 byte-identical
   matches, and 5 ELF files all LoongArch.**
4. **Cumulative coverage is 32/81 sources and 35/140 T62 packages**, but the
   clean gate remains partial: T73's libseccomp/gnupg2 are
   Build-Depends-blocked; four full-satisfied patch-free sources remain; and
   local-rule provenance and gcc-14/glibc metadata risks remain.

## 2. Selection and preflight

T78 selected the following remaining full-satisfied, patch-free sources:

| source | version | dsc | T69 `-B` | T69 full | T72 rules diff | T72 patchdir |
|---|---|---|---|---|---|---|
| `debianutils` | `5.17build1` | `data/raw/w3/debianutils/debianutils_5.17build1.dsc` | yes | yes | no | no |
| `init-system-helpers` | `1.66ubuntu1` | `data/raw/w3/init-system-helpers/init-system-helpers_1.66ubuntu1.dsc` | yes | yes | no | no |
| `sensible-utils` | `0.0.22` | `data/raw/w3/sensible-utils/sensible-utils_0.0.22.dsc` | yes | yes | no | no |
| `ucf` | `3.0043+nmu1` | `data/raw/w3/ucf/ucf_3.0043+nmu1.dsc` | yes | yes | no | no |
| `xxhash` | `0.8.2-2build1` | `data/raw/w3/xxhash/xxhash_0.8.2-2build1.dsc` | yes | yes | no | no |

Preflight against the T69 reconstructed host+target status returned rc=0 for
all five. The T78 fresh-dsc runs recorded `check_rc=0` and
`check_arch_only_rc=0` for every source; all five have no local rule patch or
`patches/<source>/` directory in T72.

Selection/remaining set:

- T69 full-satisfied remaining before T78 was 10: `adduser`, `debianutils`,
  `init-system-helpers`, `openssl`, `sed`, `sensible-utils`, `sysvinit`,
  `ubuntu-keyring`, `ucf`, `xxhash`.
- T78 selected five patch-free entries. The five still not clean-built are
  `adduser`, `openssl`, `sed`, `sysvinit`, `ubuntu-keyring`.
- Of those, **four are patch-free** (`adduser`, `openssl`, `sysvinit`,
  `ubuntu-keyring`) and **one has a local rule change** (`sed`: T72
  `debian/rules` modification + `patches/sed/`). Thus not all full-satisfied
  patch-free sources are covered.
- `chrony`, `libseccomp`, `gnupg2`, `gcc-14`, and `glibc` were excluded per
  task or known blockers; `bzip2`/`gzip` remain
  full-Build-Depends-Indep-blocked.

## 3. Harness and exact commands

Runner: `scripts/test/m3-clean-build-t78-isystem.sh` (T78 copy of the T77
`-isystem`/optional-series harness; T77 and its p11-kit patch were not
modified). The optional series argument was not used for T78.

For each source:

- fresh `dpkg-source --no-check -x <dsc>
  data/processed/m3-t78-clean/<source>/src`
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
- no host installs

Exact command/environment evidence:
`reports/work/t78-clean-build-commands.txt`.

All T78 logs record `include_style: isystem`; verifier summary has
`sources_needing_include_fallback=[]`.

## 4. Per-source clean-build results

### 4.1 debianutils

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 1 deb:
  `debianutils_5.17build1_loong64.deb`. Log:
  `reports/work/t78-clean-debianutils.log`.
- T62 match `debianutils`:
  - clean SHA256
    `251bc97508f0b7c799c230d65b08e494a6eeb08ad74842a4099314eb79f57ce3`
  - reference
    `data/processed/w3-build/debianutils/debianutils_5.17build1_loong64.deb`
    SHA256 `362dd7b6bd70170079131ef88a187ef8b9c58214eaa9e26ad9505bece3925e5c`
  - **not byte-identical**; file list yes; shlibs n/a; ELF EXEC LoongArch;
    Installed-Size 223/223.
  - only control difference: `Pre-Depends` clean `libc6 (>= 2.39)` vs ref
    `libc6:loong64 (>= 2.39)`.

### 4.2 init-system-helpers

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 2 debs:
  `init-system-helpers` (all) and `init`. Log:
  `reports/work/t78-clean-init-system-helpers.log`.
- T62 match `init-system-helpers`:
  - clean/reference SHA256
    `c57b27dfe7cdbcb31bdff08c5c939850d4d05acca510b5daaac6d06a7c098ea6`
  - **byte-identical**; file list yes; no shlibs; no ELF; Installed-Size
    109/109.
- Extra: `init` (architecture `loong64`, no ELF) outside T62.

### 4.3 sensible-utils

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 1 deb:
  `sensible-utils_0.0.22_all.deb`. Log:
  `reports/work/t78-clean-sensible-utils.log`.
- T62 match `sensible-utils`:
  - clean/reference SHA256
    `a9c6aa730c1fd8b4fff9f89810d09d897c2c4e1ef9f203edcab3af7ca3c79464`
  - **byte-identical**; file list yes; no shlibs; no ELF; Installed-Size
    63/63.
- No extras.

### 4.4 ucf

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 1 deb:
  `ucf_3.0043+nmu1_all.deb`. Log: `reports/work/t78-clean-ucf.log`.
- T62 match `ucf`:
  - clean/reference SHA256
    `44cab341aadf11f81fc728f1190b99321a2815e9dad7b140a338fafaeee18d4c`
  - **byte-identical**; file list yes; `Depends` same
    (`debconf (>= 0.5) | debconf-2.0, sensible-utils`); no ELF;
    Installed-Size 214/214.
- No extras.

### 4.5 xxhash

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 3 debs:
  `libxxhash0`, `libxxhash-dev`, `xxhash`. Log:
  `reports/work/t78-clean-xxhash.log`.
- T62 match `libxxhash0`:
  - clean/reference SHA256
    `c53e60db5fe98c7f92aa907ec489c99e7e24249f3757890caf1d7511843dc3cd`
  - **byte-identical**; file list yes; shlibs same
    (`libxxhash 0 libxxhash0 (>= 0.8.2)`); ELF DYN LoongArch;
    Installed-Size 69/69.
- Extras: `libxxhash-dev` (no ELF), `xxhash` (1 ELF, EXEC; LoongArch).

### 4.6 Comparison summary

| source | T62 package | byte-identical | control difference | file list | shlibs | ELF |
|---|---|---|---|---|---|---|
| `debianutils` | `debianutils` | no | `Pre-Depends` `libc6` vs `libc6:loong64` | same | n/a | EXEC LoongArch |
| `init-system-helpers` | `init-system-helpers` | **yes** | none | same | n/a | none |
| `sensible-utils` | `sensible-utils` | **yes** | none | same | n/a | none |
| `ucf` | `ucf` | **yes** | none | same | n/a | none |
| `xxhash` | `libxxhash0` | **yes** | none | same | same | DYN LoongArch |

Extras outside T62's 140-package closure (do not silently add):
`init`, `libxxhash-dev`, `xxhash`.

All 5 T62 matches have identical file lists; shlibs match where applicable.
All T78 clean ELF is LoongArch: **5 ELF files total, 0 non-LoongArch**.

## 5. Standardized `-isystem` outcome

- All five T78 sources built successfully with `-isystem` target headers and
  no `-d`.
- No source needed `-I`; `t78-clean-build-summary.json` records
  `include_style=isystem` and `sources_needing_include_fallback=[]`.
- T74 (5) + T75 (5) + T76 (4) + T77 (5) + T78 (5) = **24 sources**
  clean-built under the `-isystem` harness in the last five batches.
  Earlier T69/T71/T72 outputs remain unchanged and were not re-tested under
  `-isystem`.

## 6. Cumulative coverage and remaining blockers

| Batch | Sources clean-built | T62 matches | Clean debs | Extras | Byte-identical |
|---|---:|---:|---:|---:|---:|
| T69 | 3 | 4 | 7 | 3 | 1 (`dash`) |
| T71 | 4 | 5 | 12 | 7 | 1 (`libbsd0`) |
| T72 | 1 | 1 | 5 | 4 | 0 |
| T73 | 0 (libseccomp/gnupg2 blocked at Build-Depends) | 0 | 0 | 0 | 0 |
| T74 | 5 | 5 | 13 | 8 | 2 |
| T75 | 5 | 6 | 17 | 11 | 3 |
| T76 | 4 (p11-kit failed) | 4 | 12 | 8 | 1 (`libedit2`) |
| T77 | 5 (p11-kit success after patch) | 5 | 12 | 7 | 3 |
| T78 | 5 | 5 | 8 | 3 | 4 |
| **Total** | **32 / 81** | **35 / 140** | **86** | **51** | **15** |

All 32 successful cumulative sources are among T69's 37 full-satisfied and
48 arch-only-satisfied sources. Five full-satisfied sources remain
unbuilt: `adduser`, `openssl`, `sed`, `sysvinit`, `ubuntu-keyring`. Four of
those (`adduser`, `openssl`, `sysvinit`, `ubuntu-keyring`) are patch-free;
`sed` has T72 local rule changes and `patches/sed/`.

Remaining blockers and review items:

- **Unbuilt full-satisfied sources:** `adduser`, `openssl`, `sysvinit`,
  `ubuntu-keyring` (all patch-free) and `sed` (needs governed local-rule
  series). T78 does not cover all full-satisfied patch-free sources.
- **T73 governed sources:** `libseccomp` and `gnupg2` patch layers are ready
  but clean builds remain blocked by Build-Depends
  (`python3-all-dev:any libpython3-all-dev cython3:native`;
  arch-only `gpgrt-tools libldap2-dev libsqlite3-dev libusb-1.0-0-dev` plus
  full mingw-related dependencies).
- **T69 Build-Depends:** 33/81 arch-only blockers remain; `bzip2`/`gzip` are
  full-Build-Depends-Indep-blocked.
- **Local rule provenance:** T72's 19 local `debian/rules` sources remain;
  `zlib`, `gnupg2`, and `libseccomp` have governed paths, while other rule
  sources (`sed`, `systemd`, `util-linux`, `apparmor`, etc.) still need
  explicit series/provenance. `gcc-14` and `glibc` remain high-risk core
  metadata gaps.
- **Control/reproducibility differences:** T78 `debianutils` uses `Pre-Depends`
  `libc6` vs T62 `libc6:loong64`; T77 p11-kit `libp11-kit0` payload differs
  and its new governed patch/override still needs review; T76/T75/T74
  control differences remain unreviewed. T69's `base-files` x86-64
  `locale-check` defect remains open.
- No T78 deb was adopted into T62/T67b/T70/T64-attempt4; no full M3 closure
  claim.

## 7. Recommended next steps

1. **Build the remaining four full-satisfied patch-free sources** (`adduser`,
   `openssl`, `sysvinit`, `ubuntu-keyring`) in a future batch, using the same
   `-isystem` no-`-d` harness. `openssl` is larger and should be isolated.
2. **Govern `sed`** (local `debian/rules` change + `patches/sed/`) before
   any clean attempt; do not treat its current tree as raw-dsc equivalent.
3. **Continue T78/T77/T76 control-difference review** before any adoption
   (debianutils Pre-Depends, p11-kit payload, prior pcre2/libmd/mawk/etc.).
4. **Unblock T73 libseccomp/gnupg2** with exact missing Build-Depends, then
   rerun their governed series unaffected.
5. **Adopt `-isystem` as standard** after retesting representative T69/T71/T72
   sources under it.
6. **Govern remaining local patch sources** (priority `gcc-14`, `glibc`,
   `cryptsetup`, then `sed`/`systemd`/`util-linux`/`apparmor`, etc.).
7. Preserve T67b/T62 immutability and the T77 p11-kit patch decision; no
   full M3 claim.

## 8. Artifacts

- `reports/work/m3-clean-build-batch6-report.md` (this report)
- `reports/work/t78-clean-build-commands.txt`
- `reports/work/t78-clean-build-results.tsv` (5 successes)
- `reports/work/t78-clean-builds-manifest.tsv` (8 clean debs)
- `reports/work/t78-clean-build-summary.json`
- `reports/work/t78-clean-build-verify.log`
- Logs:
  `reports/work/t78-clean-{debianutils,init-system-helpers,sensible-utils,ucf,xxhash}.log`
- Scripts:
  `scripts/test/m3-clean-build-t78-isystem.sh`,
  `scripts/test/m3-verify-t78-clean-builds.py`
- Isolated outputs:
  `data/processed/m3-t78-clean/{debianutils,init-system-helpers,sensible-utils,ucf,xxhash}/`
  (8 debs plus per-source status/changes/buildinfo)

No new patch files were created for T78. T77's
`patches/p11-kit/` and all earlier outputs were left untouched. No
T62/T67b/T70/T64-attempt4/T59/T52/T53/T58, canonical target
sysroot/shlibs, or T69/T71/T72/T73/T74/T75/T76/T77 outputs were modified.
