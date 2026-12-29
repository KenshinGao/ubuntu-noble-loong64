# M3 T79 — batch 7: final full-satisfied patch-free sources

Date: 2026-12-28 (T79 window ~04:17–04:25 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** complete the remaining full-satisfied, patch-free sources
(`adduser`, `openssl`, `sysvinit`, `ubuntu-keyring`) with clean no-`-d`
rebuilds using the T77/T78 `-isystem` harness. `sed` is explicitly excluded
from T79 because it has a T72 local `debian/rules` change and
`patches/sed/`; that requires governed-series work in T80/lead follow-up.
This is partial clean-build coverage, **not** a full M3 clean closure or
release claim.

Constraints observed: build host only; **no host package installs**, no
SSH/BMC/kexec, no host QEMU, no git mutations/commits, no docs/README/handoff
edits, no candidate/ISO changes. No writes were made to T62/T67b/T70/
T64-attempt4/T59/T52/T53/T58 artifacts, canonical shared
`target-sysroot`/`target-shlibs`, or T69/T71/T72/T73/T74/T75/T76/T77/T78
outputs. T79 outputs are new files under `reports/work/t79-*`,
`data/processed/m3-t79-clean/`, and `scripts/test/m3-*`.

## 1. Headline results

| Item | Exact result |
|---|---:|
| T79 selected sources | **4**: `adduser`, `openssl`, `sysvinit`, `ubuntu-keyring` |
| T69 eligibility | All 4 are T69 merged host+target `-B` **and** full satisfied; preflight rc=0 |
| T72 local-rule status | No local `debian/rules` patch and no `patches/<source>/` directory for all 4 |
| T79 final clean-build results | **4 / 4 SUCCESS**: all `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0` |
| Clean debs produced | **11** |
| Clean debs matching T62 package names/versions | **4** (`adduser`, `libssl3t64`, `sysvinit-utils`, `ubuntu-keyring`) |
| Clean debs outside T62 closure | **7** |
| Byte-identical T62 matches | **3** (`adduser`, `sysvinit-utils`, `ubuntu-keyring`) |
| Clean ELF audit | **9 ELF files total; 0 non-LoongArch** |
| T79 Build-Depends blockers | **0** |
| Full-satisfied **patch-free** sources clean-built | **35 / 35** (all) |
| Full-satisfied sources clean-built | **36 / 37** (`sed` remains) |
| Cumulative clean sources (T69+T71+T72+T74+T75+T76+T77+T78+T79) | **36 / 81** |
| Cumulative T62 package matches | **39 / 140** |
| Cumulative clean debs / extras / byte-identical | **97 / 58 / 18** |
| Full M3 clean closure | **No** |

**Direct answer: Yes, all 35 full-satisfied patch-free sources are now
clean-built.** Only `sed` remains among the 37 T69 full-satisfied sources;
`sed` is not patch-free (T72 local `debian/rules` + `patches/sed/`) and is
left for governed-series work. T79 adds the final four patch-free sources.

Key findings:

1. **All four final T79 builds succeed with `-isystem` and no `-d`.**
   `adduser`, `sysvinit-utils`, and `ubuntu-keyring` are byte-identical to
   T62; `openssl` needs a source-specific environment fix.
2. **OpenSSL required `CROSS_COMPILE=` while retaining explicit target
   `CC`/`CXX`.** The T79 first attempt failed with the doubled compiler name
   `loongarch64-linux-gnu-loongarch64-linux-gnu-gcc`; the source's
   `debian/rules` exports `CROSS_COMPILE ?= $(DEB_HOST_GNU_TYPE)-`, while the
   harness provides explicit target-prefixed `CC`/`CXX`. Retrying with
   `CROSS_COMPILE=` (no source edit, no `-d`) succeeds. The failed attempt is
   preserved.
3. **`libssl3t64` is not byte-identical and has a file-list/Installed-Size
   difference:** the clean build adds
   `./usr/lib/loongarch64-linux-gnu/engines-3/afalg.so`; all other control
   fields and shlibs match. This is an expected/reviewed clean-build difference
   to record, not silently adopted.
4. **Cumulative coverage is 36/81 sources and 39/140 T62 packages.**
   The full-satisfied patch-free set (35/35) is closed; the full-satisfied set
   is 36/37 (only `sed` remains), and many non-full-satisfied/arch-only sources
   still have Build-Depends and local-rule blockers. No full M3 claim.

## 2. Selection and preflight

T79 selected all four remaining full-satisfied, patch-free sources:

| source | version | dsc | T69 `-B` | T69 full | T72 rules diff | T72 patchdir |
|---|---|---|---|---|---|---|
| `adduser` | `3.137ubuntu1` | `data/raw/w3/adduser/adduser_3.137ubuntu1.dsc` | yes | yes | no | no |
| `openssl` | `3.0.13-0ubuntu3.18` | `data/raw/w3/openssl/openssl_3.0.13-0ubuntu3.18.dsc` | yes | yes | no | no |
| `sysvinit` | `3.08-6ubuntu3` | `data/raw/w3/sysvinit/sysvinit_3.08-6ubuntu3.dsc` | yes | yes | no | no |
| `ubuntu-keyring` | `2023.11.28.1` | `data/raw/w3/ubuntu-keyring/ubuntu-keyring_2023.11.28.1.dsc` | yes | yes | no | no |

Preflight against the T69 reconstructed host+target status returned rc=0 for
all four. The final T79 clean runs recorded `check_rc=0`,
`check_arch_only_rc=0`, and `build_rc=0` for every source.

Excluded source:

- `sed` is also T69 full-satisfied, but T72 identifies a local `debian/rules`
  change and `patches/sed/`; it is not patch-free and requires a governed
  local-rule series (T80/lead decision). It was not built in T79.
- `chrony`, `libseccomp`, `gnupg2`, `gcc-14`, and `glibc` remain excluded per
  task/known blockers; `bzip2`/`gzip` remain
  full-Build-Depends-Indep-blocked.

## 3. Harness and exact commands

Runner: `scripts/test/m3-clean-build-t79-isystem.sh`, a T79 copy of the T78
`-isystem` harness (T77/T78 and their outputs were not modified). The optional
series argument was not used for T79.

For each source:

- fresh `dpkg-source --no-check -x <dsc>
  data/processed/m3-t79-clean/<source>/src`
- temporary dpkg admin = host status with target names shadowed + T69's
  221-package reconstructed target status; `--admindir` passed to checks and
  `dpkg-buildpackage`; no canonical target sysroot/shlibs writes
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

Exact commands/history: `reports/work/t79-clean-build-commands.txt`.
All final T79 logs record `include_style: isystem`; verifier summary has
`sources_needing_include_fallback=[]`.

### 3.1 OpenSSL source-specific environment override

The T79 first OpenSSL attempt used the standard T78 harness and failed
(`build_rc=2`) with:

```text
loongarch64-linux-gnu-loongarch64-linux-gnu-gcc  ... -c -o ...
/bin/sh: line 1: loongarch64-linux-gnu-loongarch64-linux-gnu-gcc: command not found
```

Root cause: `openssl/debian/rules` exports
`CROSS_COMPILE ?= $(DEB_HOST_GNU_TYPE)-`; with the T69 target status
`DEB_HOST_GNU_TYPE=loongarch64-linux-gnu`, and the harness's explicit
target-prefixed `CC=loongarch64-linux-gnu-gcc`, OpenSSL Configure produced a
double-prefixed compiler. The T79 final retry kept explicit target `CC/CXX`
and set the already-target-prefixed cross prefix to empty:

```text
CROSS_COMPILE= bash scripts/test/m3-clean-build-t79-isystem.sh openssl
```

The final log records `CROSS_COMPILE_env=` and Configure records
`CC = loongarch64-linux-gnu-gcc`, `CROSS_COMPILE =`, so the compiler is the
intended target compiler once. No source patch was needed.

Preserved first-attempt evidence:

- `reports/work/t79-clean-openssl-cross-prefix-failed.log`
- `data/processed/m3-t79-clean/openssl-cross-prefix-failed/`

## 4. Per-source results

### 4.1 adduser

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 1 deb:
  `adduser_3.137ubuntu1_all.deb`. Log:
  `reports/work/t79-clean-adduser.log`.
- T62 match `adduser`:
  - clean/reference SHA256
    `d82bf0864c9c456816b782f3387e1999829dcf12cc3aaf392f43a32c5e248cfb`
  - **byte-identical**; file list yes; `Depends` same (`passwd`); no ELF;
    Installed-Size 464/464.
- No extras.

### 4.2 openssl

- First attempt failed at the compiler double-prefix (preserved; see §3.1).
- Final `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 4 debs:
  `libssl3t64`, `libssl-dev`, `libssl-doc` (all), `openssl`. Log:
  `reports/work/t79-clean-openssl.log`.
- T62 match `libssl3t64`:
  - clean SHA256
    `514fd5311919f408e6aa8a2e18c8a58e8963cba6b3fb37707858b97c3404a8a4`
  - reference
    `data/processed/w3-build/openssl/libssl3t64_3.0.13-0ubuntu3.18_loong64.deb`
    SHA256 `ea068089d72fe30f9cf1694743fa2cd173b5ae40b4c97907a137210bf10b13eb`
  - **not byte-identical**; file list **no**; shlibs same
    (`libcrypto 3 libssl3t64 (>= 3.0.13)`, `libssl 3 ...`; udeb lines
    match); ELF DYN LoongArch; Installed-Size 5364 vs 5345.
  - exact file-list difference:
    clean-only `./usr/lib/loongarch64-linux-gnu/engines-3/afalg.so`;
    reference-only none; clean 22 members vs reference 21.
  - only control field difference: `Installed-Size` (5364 vs 5345);
    `Depends` is the same (`libc6 (>= 2.39)`).
- Extras outside T62: `libssl-dev`, `libssl-doc` (all), `openssl` (1 ELF,
  EXEC).

### 4.3 sysvinit

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 1 deb:
  `sysvinit-utils_3.08-6ubuntu3_loong64.deb`. Log:
  `reports/work/t79-clean-sysvinit.log`.
- T62 match `sysvinit-utils`:
  - clean/reference SHA256
    `147bf9cf1a8b34361b9a4c8312b54b5b50ebc487c23c834fa005afa6ee2515a1`
  - **byte-identical**; file list yes; `Depends` same
    (`libc6 (>= 2.39)`); ELF EXEC LoongArch; Installed-Size 116/116.
- No extras.

### 4.4 ubuntu-keyring

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 5 debs:
  `ubuntu-keyring`, `ubuntu-cloudimage-keyring`, `ubuntu-cloud-keyring`,
  `ubuntu-dbgsym-keyring`, `ubuntu-oem-keyring` (all). Log:
  `reports/work/t79-clean-ubuntu-keyring.log`.
- T62 match `ubuntu-keyring`:
  - clean/reference SHA256
    `36de43b15853ccae0028e9a767613770c704833f82586f28eb262f0311adb8a8`
  - **byte-identical**; file list yes; no shlibs; no ELF; Installed-Size
    29/29.
- Extras outside T62: `ubuntu-cloudimage-keyring`, `ubuntu-cloud-keyring`,
  `ubuntu-dbgsym-keyring`, `ubuntu-oem-keyring`.

### 4.5 Comparison summary

| source | T62 package | byte-identical | control difference | file list | shlibs | ELF |
|---|---|---|---|---|---|---|
| `adduser` | `adduser` | **yes** | none | same | n/a | none |
| `openssl` | `libssl3t64` | no | `Installed-Size` 5364/5345 | **no** (+`afalg.so`) | same | DYN LoongArch |
| `sysvinit` | `sysvinit-utils` | **yes** | none | same | n/a | EXEC LoongArch |
| `ubuntu-keyring` | `ubuntu-keyring` | **yes** | none | same | n/a | none |

Extras outside T62's 140-package closure (do not silently add):
`libssl-dev`, `libssl-doc`, `openssl`, `ubuntu-cloudimage-keyring`,
`ubuntu-cloud-keyring`, `ubuntu-dbgsym-keyring`, `ubuntu-oem-keyring`.

All matched packages have matching shlibs where applicable. All T79 clean
ELF is LoongArch: **9 ELF files total, 0 non-LoongArch**.

## 5. Standardized `-isystem` outcome

- All four final T79 builds used `-isystem` target headers with no `-I`
  fallback.
- No T79 source required a patch series. OpenSSL required only the
  source-specific `CROSS_COMPILE=` environment setting described in §3.1;
  explicit target `CC`/`CXX` remained in use.
- T74 (5) + T75 (5) + T76 (4) + T77 (5) + T78 (5) + T79 (4) = **28 sources**
  clean-built under the `-isystem` harness in the last six batches. Earlier
  T69/T71/T72 outputs remain unchanged and were not re-tested under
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
| T79 | 4 | 4 | 11 | 7 | 3 |
| **Total** | **36 / 81** | **39 / 140** | **97** | **58** | **18** |

All 36 successful cumulative sources are among T69's 37 full-satisfied and
48 arch-only-satisfied sources:

- **35 / 35 full-satisfied patch-free sources are clean-built** — the
  patch-free full-satisfied set is closed.
- **36 / 37 full-satisfied sources are clean-built**; only `sed` remains and
  it is not patch-free (T72 `debian/rules` + `patches/sed/`).
- **45 / 81 sources** are still not clean-built overall; 33/81 remain
  arch-only Build-Depends-blocked per T69, with other local-rule/provenance
  and high-risk toolchain sources outstanding.

Remaining blockers and review items:

- **`sed`:** full-satisfied but has T72 local rule changes and
  `patches/sed/`; needs a governed local-rule series before a clean attempt
  (T80/lead).
- **T73 governed sources:** `libseccomp` and `gnupg2` patch layers are ready
  but clean builds remain blocked by Build-Depends
  (`python3-all-dev:any libpython3-all-dev cython3:native`;
  arch-only `gpgrt-tools libldap2-dev libsqlite3-dev libusb-1.0-0-dev` plus
  full mingw-related dependencies).
- **T69 Build-Depends:** 33/81 arch-only blockers remain; `bzip2`/`gzip` are
  full-Build-Depends-Indep-blocked.
- **Local rule provenance:** T72's 19 local `debian/rules` sources remain;
  `zlib`, `gnupg2`, `libseccomp` have governed paths; `sed` and others
  (`systemd`, `util-linux`, `apparmor`, etc.) still need explicit
  series/provenance. `gcc-14` and `glibc` remain high-risk core metadata gaps.
- **OpenSSL clean differences:** clean `libssl3t64` adds `afalg.so` and
  changes file list/Installed-Size relative to T62; review before adoption.
- **Prior review items:** p11-kit governed patch/env + `libp11-kit0` payload
  difference; T78 `debianutils` `Pre-Depends`; T76/T75/T74 control differences;
  T69's `base-files` x86-64 `locale-check` defect.
- No T79 deb was adopted into T62/T67b/T70/T64-attempt4; no full M3 closure
  claim.

## 7. Recommended next steps

1. **Govern `sed`** (local `debian/rules` + `patches/sed/`) as the sole
   remaining full-satisfied source; then attempt its clean build separately.
2. **Review OpenSSL `libssl3t64` `afalg.so`/file-list difference** and the
   `CROSS_COMPILE=` requirement before any adoption; keep explicit target
   `CC`/`CXX`.
3. **Unblock T73 libseccomp/gnupg2** with exact missing Build-Depends and
   rerun their governed series.
4. **Review p11-kit/T77 patch and prior control differences** before any
   adoption; continue the `-isystem` standardization regression.
5. **Address T69 33/81 Build-Depends gaps and T72 local-rule/metadata sources**
   (priority `gcc-14`, `glibc`, `cryptsetup`, then `systemd`/`util-linux`/
   `apparmor`, etc.).
6. Preserve T67b/T62 immutability and all prior outputs; no full M3 claim.

## 8. Artifacts

- `reports/work/m3-clean-build-batch7-report.md` (this report)
- `reports/work/t79-clean-build-commands.txt`
- `reports/work/t79-clean-build-results.tsv` (4 successes)
- `reports/work/t79-clean-builds-manifest.tsv` (11 clean debs)
- `reports/work/t79-clean-build-summary.json`
- `reports/work/t79-clean-build-verify.log`
- Logs:
  - `reports/work/t79-clean-adduser.log`
  - `reports/work/t79-clean-openssl.log` (final success)
  - `reports/work/t79-clean-sysvinit.log`
  - `reports/work/t79-clean-ubuntu-keyring.log`
  - preserved failed OpenSSL attempt:
    `reports/work/t79-clean-openssl-cross-prefix-failed.log`
- Scripts:
  - `scripts/test/m3-clean-build-t79-isystem.sh`
  - `scripts/test/m3-verify-t79-clean-builds.py`
- Isolated outputs:
  - `data/processed/m3-t79-clean/{adduser,openssl,sysvinit,ubuntu-keyring}/`
  - preserved failed OpenSSL attempt:
    `data/processed/m3-t79-clean/openssl-cross-prefix-failed/`

No new patch files were created for T79. T77's `patches/p11-kit/` and all
earlier outputs were left untouched. No T62/T67b/T70/T64-attempt4/T59/T52/
T53/T58, canonical target sysroot/shlibs, or T69/T71/T72/T73/T74/T75/T76/T77/
T78 outputs were modified.
