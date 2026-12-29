# M3 T82 — batch 10: final six arch-only-satisfied sources

Date: 2026-12-28 (T82 window ~04:37–04:44 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** attempt the remaining six T69 arch-only-satisfied-but-not-full
sources with the T81 arch-only `-B` harness, `-isystem`, explicit target
CC/CXX, T69 merged target status, and profiles `nocheck,nodoc`; record exact
full and arch-only checks and verify every produced deb. This is **not** a
full M3 clean closure or release claim.

Constraints observed: build host only; **no host package installs**, no
SSH/BMC/kexec, no host QEMU, no git mutations/commits, no docs/README/handoff
edits, no candidate/ISO changes. No writes were made to T62/T67b/T70/
T64-attempt4/T59/T52/T53/T58 artifacts, canonical shared
`target-sysroot`/`target-shlibs`, or T69/T71/T72/T73/T74/T75/T76/T77/T78/T79/
T80/T81 outputs. T82 outputs are new files under `reports/work/t82-*`,
`data/processed/m3-t82-clean/`, and `scripts/test/m3-*`.

## 1. Headline results

| Item | Exact result |
|---|---:|
| Remaining T69 arch-only-satisfied source at T81 start | **6** |
| T82 attempted | **6**: `debconf`, `gnutls28`, `libgcrypt20`, `libtasn1-6`, `tzdata`, `xz-utils` |
| Build-Depends checks | All 6 `check_rc=1` (full Build-Depends-Indep/doc/mingw missing), `check_arch_only_rc=0` |
| T82 successful builds | **4 / 6**: `gnutls28`, `libgcrypt20`, `libtasn1-6`, `xz-utils` (`build_rc=0`) |
| T82 failed builds | **2 / 6**: `debconf`, `tzdata` (`build_rc=2`, `FAILED_NO_BINARY_ARTIFACTS`, no debs) |
| Clean debs produced | **14** |
| T62 matches / extras / byte-identical | **6 / 8 / 3** |
| Clean ELF audit | **24 ELF files total; 0 non-LoongArch** |
| Successful source count | **4**; 2 arch-only-satisfied source remain |
| Full-satisfied sources clean-built | **37 / 37** (unchanged) |
| Arch-only-satisfied sources clean-built | **46 / 48** |
| T69 arch-only Build-Depends-blocked sources | **33 / 81** |
| Cumulative clean sources | **46 / 81** |
| Cumulative T62 matches | **52 / 140** |
| Cumulative clean debs / extras / byte-identical | **123 / 71 / 24** |
| Full M3 clean closure | **No** |

**Direct answer: No — 48/48 arch-only-satisfied sources are not yet
clean-built. T82 reaches 46/48.** The two remaining sources, `debconf` and
`tzdata`, contain only `Architecture: all` packages. Under `-B` they produce
no binary artifacts, and `dpkg-genbuildinfo` fails with
`binary build with no binary artifacts found; .buildinfo is meaningless`
(`build_rc=2`, no debs). Their Build-Depends-Indep are also missing under the
T69 merged target status. Closing them requires an arch-independent `-A` build
and acquisition/satisfaction of the exact Indep dependencies; using `-d` is
not allowed.

## 2. Selection, T72 provenance, and build-dependency preflight

Selected all six remaining arch-only-satisfied sources:

| source | version | T72 rules/patch | full missing | full check | arch-only check |
|---|---|---|---|---:|---:|
| `debconf` | `1.5.86ubuntu1` | none/no patchdir | `perl python3` | 1 | 0 |
| `gnutls28` | `3.8.3-1.1ubuntu3.6` | none/no patchdir | `gtk-doc-tools texlive-latex-base texlive-plain-generic` | 1 | 0 |
| `libgcrypt20` | `1.10.3-2ubuntu0.2` | none/no patchdir | `libgpg-error-mingw-w64-dev mingw-w64 texlive-latex-base texlive-plain-generic` | 1 | 0 |
| `libtasn1-6` | `4.19.0-3ubuntu0.24.04.2` | none/no patchdir | `gtk-doc-tools texlive-latex-base` | 1 | 0 |
| `tzdata` | `2026f-0ubuntu0.24.04.1` | none/no patchdir | `python3 (>= 3.9) python3-natsort python3-polib` | 1 | 0 |
| `xz-utils` | `5.6.1+really5.4.5-1ubuntu0.4` | none/no patchdir | `doxygen` | 1 | 0 |

All six have T72 `rules_diff=no`, no `patches/<source>/` directory, and no
local patch files; no local rule was silently used and no patch series was
applied. Full `dpkg-checkbuilddeps` failures are the expected
Build-Depends-Indep/doc/mingw gaps; every arch-only `-B` check returned rc=0.

## 3. Harness and exact commands

Runner: `scripts/test/m3-clean-build-t82-isystem.sh`, a T82 copy of the T81
`-B`/`-isystem` harness. It uses:

- fresh `dpkg-source --no-check -x <dsc>
  data/processed/m3-t82-clean/<source>/src`
- temporary dpkg admin = host status with target package names shadowed plus
  T69's 221-package reconstructed target status; `--admindir` passed to both
  checks and `dpkg-buildpackage`; no canonical target sysroot/shlibs writes
- explicit `CC=loongarch64-linux-gnu-gcc`,
  `CXX=loongarch64-linux-gnu-g++`
- `DEB_BUILD_PROFILES="nocheck nodoc"`,
  `DEB_BUILD_OPTIONS="nocheck nodoc"`
- target headers:
  `DEB_CPPFLAGS_APPEND="-isystem $TARGET_SYSROOT/usr/include
  -isystem $TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"`
  plus target `-L`/`-Wl,-rpath-link`
- `dpkg-buildpackage --admindir=<temp> -a loong64 -B -uc -us -j2`
  with **no `-d`, no `-nc`**
- no host installs; no canonical target sysroot/shlibs writes

Exact commands and logs: `reports/work/t82-clean-build-commands.txt`.
All logs record `include_style: isystem`; verifier summary has
`sources_needing_include_fallback=[]`.

## 4. Successful T82 sources

### 4.1 gnutls28

- Full missing: `gtk-doc-tools texlive-latex-base texlive-plain-generic`;
  `check_rc=1`, `check_arch_only_rc=0`, `build_rc=0`; 5 debs:
  `libgnutls30t64`, `libgnutls-dane0t64`, `gnutls-bin`, `libgnutls28-dev`,
  `libgnutls-openssl27t64`. Log: `reports/work/t82-clean-gnutls28.log`.
- T62 matches (2):
  - `libgnutls-dane0t64`: SHA256
    `b24cbdd204e372212db9cbe67680ab4a6ea336f6ec065f51695530dbf5db6c33`
    (clean/ref identical): **byte-identical**; file list yes; shlibs same;
    ELF DYN LoongArch; size 147/147.
  - `libgnutls30t64`: clean SHA256
    `12e5ace307e71d70c081db1627486f50a92b253456553d3c2a67085876d1baa2`
    vs ref `b20bd267a0dac4ef12ff1f32c0db9c2b4903c5ef639c7dffdcf69a0f15da6b94`;
    **not byte-identical**; file list yes; shlibs same
    (`libgnutls 30 libgnutls30t64 (>= 3.7.0-0)`); ELF DYN; Installed-Size
    2724 vs 2708; only control difference `Installed-Size`.
- Extras: `gnutls-bin` (8 ELF EXEC), `libgnutls28-dev` (no ELF),
  `libgnutls-openssl27t64` (1 ELF DYN).

### 4.2 libgcrypt20

- Full missing: `libgpg-error-mingw-w64-dev mingw-w64 texlive-latex-base
  texlive-plain-generic`; `check_rc=1`, `check_arch_only_rc=0`, `build_rc=0`;
  2 debs: `libgcrypt20`, `libgcrypt20-dev`. Log:
  `reports/work/t82-clean-libgcrypt20.log`.
- T62 match `libgcrypt20`: clean/ref SHA256
  `44d2e3008a01aaa35fcd81dbff5074fd0abd6d418c3376535c245c2e6dc5c091`;
  **byte-identical**; file list yes; shlibs same
  (`libgcrypt 20 libgcrypt20 (>= 1.10.3)`; udeb line same); ELF DYN
  LoongArch; size 1004/1004.
- Extra: `libgcrypt20-dev` (3 ELF EXEC).

### 4.3 libtasn1-6

- Full missing: `gtk-doc-tools texlive-latex-base`; `check_rc=1`,
  `check_arch_only_rc=0`, `build_rc=0`; 3 debs: `libtasn1-6`,
  `libtasn1-6-dev`, `libtasn1-bin`. Log:
  `reports/work/t82-clean-libtasn1-6.log`.
- T62 match `libtasn1-6`: clean/ref SHA256
  `f3421cbe6dca92f6c8b24d148d2aeb9ca2cbd74f6316ecc9aea7d86b1e509121`;
  **byte-identical**; file list yes; shlibs same
  (`libtasn1 6 libtasn1-6 (>=4.16-0)`); ELF DYN LoongArch; size 112/112.
- Extras: `libtasn1-6-dev` (no ELF), `libtasn1-bin` (3 ELF EXEC).

### 4.4 xz-utils

- Full missing: `doxygen`; `check_rc=1`, `check_arch_only_rc=0`,
  `build_rc=0`; 4 debs: `liblzma5`, `xz-utils`, `liblzma-dev`, `xzdec`.
  Log: `reports/work/t82-clean-xz-utils.log`.
- T62 matches (2):
  - `liblzma5`: clean SHA256
    `11eb0e779710b68acead0b5a9ca3e182ac0dc032e670b1d8ab674769f636ff72`
    vs ref `a04bae64a117296303970bb5b0e7edafcd29140e4c00602d300ca065a073ee7c`;
    **not byte-identical**; file list yes; shlibs same
    (`liblzma 5 liblzma5 (>= 5.6.1+really5.4.5)`; udeb line same); ELF DYN;
    only control difference `Depends`: clean `libc6 (>= 2.39)` vs ref
    `libc6:loong64 (>= 2.39)`; size 348/348.
  - `xz-utils`: clean SHA256
    `fdfd543b557ccf1d6fdb371769113946cd4d7f3b56907149f66a0dffbea3f5f0`
    vs ref `abd83da2bbe87309022509c49ba17d0159f30a863ee1755c745893bf663888d3`;
    **not byte-identical**; file list yes; shlibs n/a; ELF EXEC; only
    `Depends` `libc6` vs `libc6:loong64`; size 1223/1223.
- Extras: `liblzma-dev` (no ELF), `xzdec` (2 ELF EXEC).

## 5. Failed T82 sources — exact blocker

### 5.1 debconf

- Full missing: `perl python3`; `check_rc=1`, `check_arch_only_rc=0`;
  `build_rc=2`; **0 debs**. Log: `reports/work/t82-clean-debconf.log`.
- All packages in `debian/control` are `Architecture: all` (`debconf`,
  `debconf-i18n`, `debconf-doc`, `debconf-utils`, `python3-debconf`).
  Under `-B`, `binary-arch` produces no binary artifacts; the exact failure is:

  ```text
  dpkg-genbuildinfo: error: binary build with no binary artifacts found; .buildinfo is meaningless
  dpkg-buildpackage: error: dpkg-genbuildinfo --build=any ... exit status 25
  ```

  Build result: `FAILED_NO_BINARY_ARTIFACTS`. No deb exists, so no T62
  comparison/ELF audit is possible. Closing requires `-A` (arch-independent)
  with the missing Build-Depends-Indep satisfied; no `-d` was used.

### 5.2 tzdata

- Full missing: `python3 (>= 3.9) python3-natsort python3-polib`;
  `check_rc=1`, `check_arch_only_rc=0`; `build_rc=2`; **0 debs**. Log:
  `reports/work/t82-clean-tzdata.log`.
- All packages in `debian/control` are `Architecture: all` (`tzdata`,
  `tzdata-icu`, `tzdata-legacy`). Under `-B`, no binary artifacts are
  produced and the same `dpkg-genbuildinfo: binary build with no binary
  artifacts found` failure occurs (`exit status 25`).
- Result: `FAILED_NO_BINARY_ARTIFACTS`; no deb/comparison/ELF audit. Closing
  requires `-A` and acquisition/satisfaction of `python3`,
  `python3-natsort`, `python3-polib` (or a reviewed alternative); no `-d`.

## 6. T62 comparison summary, extras, ELF

| source | T62 package(s) | byte-identical | file list | shlibs | ELF |
|---|---|---|---|---|---|
| `gnutls28` | `libgnutls-dane0t64`, `libgnutls30t64` | 1 of 2 (`dane`) | same | same | DYN LoongArch |
| `libgcrypt20` | `libgcrypt20` | **yes** | same | same | DYN LoongArch |
| `libtasn1-6` | `libtasn1-6` | **yes** | same | same | DYN LoongArch |
| `xz-utils` | `liblzma5`, `xz-utils` | 0 of 2 | same | same for lib | DYN/EXEC LoongArch |
| `debconf` | no clean deb | n/a | n/a | n/a | n/a |
| `tzdata` | no clean deb | n/a | n/a | n/a | n/a |

T82 extras outside T62's 140-package closure (8):
`gnutls-bin`, `libgnutls28-dev`, `libgnutls-openssl27t64`,
`libgcrypt20-dev`, `libtasn1-6-dev`, `libtasn1-bin`, `liblzma-dev`,
`xzdec`.

All 6 T62 matches have identical file lists; shlibs match where applicable.
T82 clean ELF is LoongArch: **24 ELF files total, 0 non-LoongArch**.

## 7. Cumulative coverage and remaining blockers

| Batch | Sources clean-built | T62 matches | Clean debs | Extras | Byte-identical |
|---|---:|---:|---:|---:|---:|
| T69 | 3 | 4 | 7 | 3 | 1 (`dash`) |
| T71 | 4 | 5 | 12 | 7 | 1 (`libbsd0`) |
| T72 | 1 | 1 | 5 | 4 | 0 |
| T73 | 0 (libseccomp/gnupg2 blocked) | 0 | 0 | 0 | 0 |
| T74 | 5 | 5 | 13 | 8 | 2 |
| T75 | 5 | 6 | 17 | 11 | 3 |
| T76 | 4 (p11-kit failed) | 4 | 12 | 8 | 1 (`libedit2`) |
| T77 | 5 (p11-kit success after patch) | 5 | 12 | 7 | 3 |
| T78 | 5 | 5 | 8 | 3 | 4 |
| T79 | 4 | 4 | 11 | 7 | 3 |
| T80 | 1 | 1 | 1 | 0 | 0 |
| T81 | 5 | 6 | 11 | 5 | 3 |
| T82 | 4 (2 fail: debconf, tzdata) | 6 | 14 | 8 | 3 |
| **Total** | **46 / 81** | **52 / 140** | **123** | **71** | **24** |

Coverage:

- **37 / 37** full-satisfied sources clean-built (closed at T80).
- **46 / 48** arch-only-satisfied sources clean-built.
- **2** arch-only-satisfied sources remain (`debconf`, `tzdata`); both are
  arch:all-only and failed under `-B` with no binary artifacts; exact blocker
  above.
- **33 / 81** T69 arch-only Build-Depends-blocked sources remain; exact
  missing fields/conflicts are in
  `reports/work/t82-remaining-arch-only.tsv`.

Other blockers/review items:

- T73 `libseccomp`/`gnupg2` remain Build-Depends-blocked.
- T72 local-rule provenance: `zlib`, `gnupg2`, `sed` have governed paths;
  other rule sources still need explicit series; 16/19 remain ungoverned.
  `gcc-14`/`glibc` remain high-risk core metadata gaps.
- No T82 source had a local rule/patch; no governed series was silently
  applied (all six are T72 `rules_diff=no`).
- Review items: gnutls28/libgnutls30t64 `Installed-Size`, xz libc qualifiers,
  prior T74–T81 control differences, p11-kit, OpenSSL, sed, and T69
  `base-files` x86-64 defect.
- No T82 deb was adopted; no full M3 closure claim.

## 8. Recommended next steps

1. **Build `debconf` and `tzdata` with arch-independent semantics** using
   `dpkg-buildpackage -A` and the exact Build-Depends-Indep satisfied
   (`perl python3`; `python3 (>=3.9) python3-natsort python3-polib`). Do not
   use `-d`. If dependencies cannot be acquired, record these two as the
   remaining arch-only-satisfied blockers.
2. **Resolve the 33/81 T69 arch-only Build-Depends blockers**, including
   T73 libseccomp/gnupg2.
3. **Govern remaining local-rule sources** with explicit series/SHA
   manifests; preserve T80 sed and T77 p11-kit governed patches.
4. **Review clean differences** before adoption and continue `-isystem`
   standardization regression.
5. Preserve T67b/T62 and all prior outputs; no full M3 claim.

## 9. Artifacts

- `reports/work/m3-clean-build-batch10-report.md` (this report)
- `reports/work/t82-clean-build-commands.txt`
- `reports/work/t82-clean-build-results.tsv` (6 attempts; 4 SUCCESS,
  2 FAILED_NO_BINARY_ARTIFACTS)
- `reports/work/t82-clean-builds-manifest.tsv` (14 clean debs)
- `reports/work/t82-clean-build-summary.json`
- `reports/work/t82-clean-build-verify.log`
- `reports/work/t82-remaining-arch-only.tsv` (2 arch-only-satisfied failed +
  33 arch-only Build-Depends-blocked)
- Logs:
  `reports/work/t82-clean-{debconf,gnutls28,libgcrypt20,libtasn1-6,tzdata,xz-utils}.log`
- Scripts:
  `scripts/test/m3-clean-build-t82-isystem.sh`,
  `scripts/test/m3-verify-t82-clean-builds.py`
- Isolated outputs:
  `data/processed/m3-t82-clean/{debconf,gnutls28,libgcrypt20,libtasn1-6,tzdata,xz-utils}/`

No new patch files were created for T82. T80 sed and all earlier outputs were
left untouched. No T62/T67b/T70/T64-attempt4/T59/T52/T53/T58, canonical target
sysroot/shlibs, or T69/T71/T72/T73/T74/T75/T76/T77/T78/T79/T80/T81 outputs
were modified.
