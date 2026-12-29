# M3 T80 — final full-satisfied source: governed sed clean build

Date: 2026-12-28 (T80 window ~04:27–04:30 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** reconstruct `sed`'s local build-rule change as a governed patch
series under `patches/sed/`, verify clean fresh-dsc application and T62 rule
equivalence, and perform the final full-satisfied clean no-`-d` rebuild using
the T79/T77 `-isystem` harness. This closes the full-satisfied source set
(**37 / 37**), but it is **not** a full M3 clean closure or release claim.

Constraints observed: build host only; **no host package installs**, no
SSH/BMC/kexec, no host QEMU, no git mutations/commits, no docs/README/handoff
edits, no candidate/ISO changes. No writes were made to T62/T67b/T70/
T64-attempt4/T59/T52/T53/T58 artifacts, canonical shared
`target-sysroot`/`target-shlibs`, or T69/T71/T72/T73/T74/T75/T76/T77/T78/T79
outputs. T80 outputs are new files under `reports/work/t80-*`,
`patches/sed/0002-...` and `patches/sed/series`,
`data/processed/m3-t80-clean/`, and `scripts/test/m3-*`.

Inputs used: T72 provenance audit/diffs
(`reports/work/t72-provenance-diffs/sed-debian-rules.diff`,
`reports/work/t72-provenance-diffs/sed-debian.diff`), existing
`patches/sed/`, the T62 build tree, the fresh sed dsc, and the T79 report.

## 1. Headline results

| Item | Exact result |
|---|---:|
| T80 source | **1**: `sed` 4.9-2build1 |
| T69 eligibility | T69 merged host+target `-B` **and** full satisfied; preflight rc=0 |
| Local-rule status | T72 `debian/rules` modified; existing `patches/sed/` local rule patch |
| Governed local rule series | New exact-context `0002-bootstrap-rm-rf-info.patch` in `patches/sed/series`; existing `0001` preserved |
| Fresh dsc + series apply | **clean, `patch_rc=0` (no fuzz)** |
| T62 rule reproduction | patched `debian/rules` SHA256 `1e15ca6c...` matches T62 exactly |
| T80 final clean build | **1 / 1 SUCCESS**: `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0` |
| Clean debs produced | **1** (`sed`) |
| T62 matches | **1** (`sed`); no extras |
| Byte-identical T62 match | **0**; `sed` control fields differ |
| Clean ELF audit | **1 ELF file; LoongArch (EXEC)** |
| T80 Build-Depends blockers | **0** |
| Full-satisfied sources clean-built | **37 / 37** |
| Full-satisfied **patch-free** sources clean-built | **35 / 35** (already closed at T79) |
| Cumulative clean sources | **37 / 81** |
| Cumulative T62 package matches | **40 / 140** |
| Cumulative clean debs / extras / byte-identical | **98 / 58 / 18** |
| Full M3 clean closure | **No** |

**Direct answer: Yes — all 37 full-satisfied sources are now clean-built.**
`sed` was the final one; it required a governed rule patch. The earlier
full-satisfied patch-free set was already closed at 35/35 (T79). This does
**not** mean all 81 sources are clean-built: T69's 33/81 arch-only
Build-Depends blockers, remaining local-rule/provenance gaps, and core
toolchain metadata risks remain.

Key findings:

1. **The existing sed patch file is retained but is not cleanly applicable.**
   `patches/sed/0001-bootstrap-rm-rf-info.patch` has stale context
   (`ifneq (,$(filter ...))` instead of the fresh dsc's
   `ifneq ($(filter ...),)`) and applies only with **fuzz 2**. It was preserved
   unchanged, but the governed series does not use it.
2. **A new exact-context governed patch was generated.**
   `patches/sed/0002-bootstrap-rm-rf-info.patch` applies with no fuzz,
   `patch_rc=0`, and reproduces the T62 `debian/rules` byte-for-byte. The new
   `patches/sed/series` lists this patch; existing `0001` and `README.md` were
   not modified.
3. **Sed clean-build succeeds** with explicit target CC/CXX, target `-isystem`,
   T69 merged target status, `nocheck,nodoc`, and no `-d`.
4. **Sed is not byte-identical to T62**: control `Installed-Size` and
   `Pre-Depends` differ (clean adds target runtime pre-depends; T62 ref has
   `libc6:loong64` only). File list, ELF architecture (LoongArch EXEC), and
   package identity match; no extras.
5. **All 37 full-satisfied sources are now clean-built**, but 44/81 sources
   remain overall, including T69's 33/81 arch-only Build-Depends blockers.

## 2. Sed local-change reconstruction and governed series

### 2.1 Evidence and existing files

- T69 full-satisfied list: `sed` 4.9-2build1.
- Fresh dsc: `data/raw/w3/sed/sed_4.9-2build1.dsc`.
- T62 build tree: `data/processed/w3-build/sed/src`.
- T72 `sed` audit: 18 dsc-origin modifications; `debian/rules` class
  `debian-rules`; local patch hit
  `patches/sed/0001-bootstrap-rm-rf-info.patch`; no other local patch files
  listed.
- Fresh dsc has **no `debian/patches` directory** (no base quilt series to
  duplicate); the governed local overlay is under `patches/sed/`.
- Existing files preserved unchanged:
  - `patches/sed/0001-bootstrap-rm-rf-info.patch` (legacy rule patch)
  - `patches/sed/README.md`

### 2.2 Why a corrected rule patch was needed

The only local rule change is in the `nodoc` path:

```diff
-	rmdir debian/sed/usr/share/info
+	rm -rf debian/sed/usr/share/info
```

The preserved `0001` file's context line does not match the fresh dsc:

- `0001` contains `ifneq (,$(filter nodoc,$(DEB_BUILD_PROFILES)))`
- fresh dsc/T62 contains `ifneq ($(filter nodoc,$(DEB_BUILD_PROFILES)),)`

Consequently `0001` applies on the fresh dsc only with **fuzz 2**. It was not
changed or deleted; the new governed patch uses exact context:

- `patches/sed/0002-bootstrap-rm-rf-info.patch`
  - SHA256 `7c1a543aaeeaf3e42fd4d084c6cd1c4e2e8f36437c5c42566fe04ecf0fc0c60f`
  - hunk context matches the fresh dsc and T62 rules exactly
- `patches/sed/series`
  - SHA256 `1c931fd208af54e823a25d44ef1109cc8dae1cd8194e9d2ac24d315a2d7d03c2`
  - contains `0002-bootstrap-rm-rf-info.patch`
- Preserved legacy SHAs:
  - `patches/sed/0001-bootstrap-rm-rf-info.patch`
    SHA256 `852dd133b78929b4a3f9eea440f72af10e0d0ce6998b9418368d5259867408ff`
  - `patches/sed/README.md`
    SHA256 `de74c3950d54a067c6e33a29b98052a67221233b922c1b3b03f24691187bbbf8`
- Patch/series manifest:
  `reports/work/t80-sed-patch-series.tsv`.

### 2.3 Fresh application and T62 equivalence

Validated with a fresh `dpkg-source --no-check -x`:

- `patch -p1 --batch --forward` against
  `patches/sed/0002-bootstrap-rm-rf-info.patch`: **patch_rc=0**, no fuzz.
- Patched `debian/rules` SHA256
  `1e15ca6c8b2772c799c8223d2cabe4d8108449b0e34023cb6ee97ea86ec313a1`
  matches the T62 tree `data/processed/w3-build/sed/src/debian/rules`
  exactly.
- The T80 build tree after building likewise has the same rules SHA256.

No T62/T67b dsc or source tree was edited; the patch is applied only to the
fresh isolated T80 source.

## 3. Harness and exact commands

Runner: `scripts/test/m3-clean-build-t80-isystem.sh` (T80 copy of the T79
`-isystem`/optional-series harness; T79 files were not modified).
Command history/evidence: `reports/work/t80-clean-build-commands.txt`.

Command:

```bash
bash scripts/test/m3-clean-build-t80-isystem.sh \
  sed data/processed/m3-t80-clean patches/sed/series
```

Harness details:

- fresh `dpkg-source --no-check -x
  data/raw/w3/sed/sed_4.9-2build1.dsc
  data/processed/m3-t80-clean/sed/src`
- temporary dpkg admin = host status with target package names shadowed plus
  T69's 221-package reconstructed target status; `--admindir` passed to checks
  and `dpkg-buildpackage`; no canonical target sysroot/shlibs writes
- applies `patches/sed/series` with `patch -p1 --batch --forward`; log records
  series and patch SHA256 and `patch_rc[0002-bootstrap-rm-rf-info.patch]=0`
- explicit `CC=loongarch64-linux-gnu-gcc`,
  `CXX=loongarch64-linux-gnu-g++`
- `DEB_BUILD_PROFILES="nocheck nodoc"`,
  `DEB_BUILD_OPTIONS="nocheck nodoc"`
- target headers:
  `DEB_CPPFLAGS_APPEND="-isystem $TARGET_SYSROOT/usr/include
  -isystem $TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"`
  plus target `-L`/`-Wl,-rpath-link`
- `dpkg-buildpackage --admindir=<temp> -a loong64 -b -uc -us -j2`
  with **no `-d`, no `-nc`**
- no host installs; no canonical target sysroot/shlibs writes

Result log: `reports/work/t80-clean-sed.log` (check_rc=0,
check_arch_only_rc=0, build_rc=0, include_style=isystem, no `-I` fallback).

## 4. Sed clean-build result and T62 comparison

- Clean deb: `data/processed/m3-t80-clean/sed/sed_4.9-2build1_loong64.deb`.
- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 1 deb; no extras.
- T62 match `sed`:
  - clean SHA256
    `7cd2be41977ee10372bd1be4110cd9a1fe61f7a376643338a403fee52751d315`
  - reference
    `data/processed/w3-build/sed/sed_4.9-2build1_loong64.deb`
    SHA256 `1014eac0e9f6008d37a2f8efbe447886c8cd75fc26072d01b235c584003414a9`
  - **not byte-identical**; file list yes; no shlibs; ELF EXEC LoongArch.
  - control differences:
    - `Installed-Size`: clean 807 vs reference 791
    - `Pre-Depends`: clean
      `libacl1 (>= 2.2.23), libc6 (>= 2.39), libselinux1 (>= 3.5)`
      vs reference `libc6:loong64 (>= 2.39)`
  - `Depends` is empty in both; file list match is yes; no extras.
- The clean build adds target runtime pre-depends and has a larger installed
  size than the T62 reference; review before any adoption.

## 5. Standardized `-isystem` outcome

- The final `sed` build used `-isystem` target headers, explicit target
  `CC/CXX`, T69 status, `nocheck,nodoc`, and no `-d`.
- No `-I` fallback was needed; `t80-clean-build-summary.json` records
  `include_style=isystem`, `sources_needing_include_fallback=[]`.
- T74–T80 now total **29 sources** clean-built under the `-isystem` harness
  in the last seven batches. Earlier T69/T71/T72 outputs remain unchanged
  and were not re-tested under `-isystem`.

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
| T80 | 1 | 1 | 1 | 0 | 0 |
| **Total** | **37 / 81** | **40 / 140** | **98** | **58** | **18** |

All 37 full-satisfied sources are clean-built. Coverage status:

- **35 / 35** full-satisfied patch-free sources clean-built (closed at T79).
- **37 / 37** full-satisfied sources clean-built (closed at T80 with `sed`).
- Of T69's 48 arch-only-satisfied sources, the 11 not full-satisfied remain
  unbuilt; T69's **33 / 81** arch-only Build-Depends blockers also remain.
- Remaining non-clean sources include T73's libseccomp/gnupg2, local-rule
  sources beyond the full set, and non-full-satisfied sources.

Remaining blockers and review items:

- **T73 governed sources:** `libseccomp` and `gnupg2` patch layers are ready
  but clean builds remain blocked by Build-Depends
  (`python3-all-dev:any libpython3-all-dev cython3:native`;
  arch-only `gpgrt-tools libldap2-dev libsqlite3-dev libusb-1.0-0-dev` plus
  full mingw-related dependencies).
- **T69 Build-Depends:** 33/81 arch-only blockers remain; 11
  arch-only-satisfied-but-not-full sources remain unbuilt; `bzip2`/`gzip` are
  full-Build-Depends-Indep-blocked.
- **Local rule provenance:** T72's 19 local `debian/rules` sources now have
  governed paths for `zlib`, `gnupg2`, and `sed`; 16 still lack governed
  series (`systemd`, `util-linux`, `apparmor`, etc.). `libseccomp` has a
  governed local overlay series. `gcc-14` and `glibc` remain high-risk core
  metadata gaps.
- **Review items:** `sed` `Installed-Size`/`Pre-Depends` difference; p11-kit
  governed patch/env and `libp11-kit0` payload difference; OpenSSL `afalg.so`
  file-list/Installed-Size difference; T78 `debianutils` `Pre-Depends` and
  prior T74–T76 control differences; T69's `base-files` x86-64 `locale-check`
  defect.
- No T80 deb was adopted into T62/T67b/T70/T64-attempt4; no full M3 closure
  claim.

## 7. Recommended next steps

1. **Review the sed governed series and T80 clean differences** before any
   adoption; keep `0001` legacy untouched and `0002` as the governed patch
   unless a different naming/policy is chosen.
2. **Unblock T73 libseccomp/gnupg2** with the exact missing Build-Depends and
   rerun their governed series.
3. **Address T69's 33/81 arch-only Build-Depends blockers** and the 11
   arch-only-satisfied-but-not-full sources.
4. **Govern remaining local rule sources** (T72 rules minus
   `zlib`/`gnupg2`/`sed`; priority `gcc-14`, `glibc`, `cryptsetup`, etc.).
5. **Review prior clean-output differences** (sed, p11-kit, OpenSSL,
   debianutils, etc.) before any adoption; continue `-isystem` standardization
   regression over older T69/T71/T72 outputs.
6. Preserve T67b/T62 immutability and all prior outputs; no full M3 claim.

## 8. Artifacts

- `reports/work/m3-clean-build-batch8-report.md` (this report)
- `reports/work/t80-clean-build-commands.txt`
- `reports/work/t80-sed-patch-series.tsv`
- `reports/work/t80-clean-build-results.tsv` (1 success)
- `reports/work/t80-clean-builds-manifest.tsv` (1 clean deb)
- `reports/work/t80-clean-build-summary.json`
- `reports/work/t80-clean-build-verify.log`
- New governed sed files:
  - `patches/sed/0002-bootstrap-rm-rf-info.patch`
  - `patches/sed/series`
- Preserved existing sed files:
  - `patches/sed/0001-bootstrap-rm-rf-info.patch`
  - `patches/sed/README.md`
- Log: `reports/work/t80-clean-sed.log`
- Scripts:
  - `scripts/test/m3-clean-build-t80-isystem.sh`
  - `scripts/test/m3-verify-t80-clean-builds.py`
- Isolated output:
  `data/processed/m3-t80-clean/sed/` (1 deb plus status/changes/buildinfo)

No T62/T67b/T70/T64-attempt4/T59/T52/T53/T58, canonical target
sysroot/shlibs, or T69/T71/T72/T73/T74/T75/T76/T77/T78/T79 outputs were
modified.
