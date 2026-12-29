# M3 T71 — no-`-d` clean-build batch report

Date: 2026-12-28 (T71 window ~02:59–03:10 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** extend T69's clean no-`-d` rebuild coverage beyond
`acl`/`dash`/`base-files` by selecting and rebuilding five T69-feasible core
sources. This is an audit/rebuild batch result, **not** a full M3 closure and
not a release claim.

Constraints observed: build host only; **no host package installs**, no
SSH/BMC/kexec, no host QEMU, no git mutations/commits, no docs/README/handoff
edits, no candidate/ISO changes. No writes were made to T62/T67b/T70/
T64-attempt4/T59/T52/T53/T58 artifacts or to canonical shared
`target-sysroot`/`target-shlibs`. T69 inputs and outputs were read-only and
preserved. T71 outputs are new files under `scripts/test/m3-*`,
`reports/work/t71-*`, and `data/processed/m3-t71-clean/`.

## 1. Headline results

| Item | Exact result |
|---|---:|
| Candidate sources selected | **5**: `zlib`, `gmp`, `attr`, `libbsd`, `diffutils` |
| T69 Build-Depends eligibility of selected sources | All 5 have T69 `merged_arch_only_ok=yes` and `merged_full_ok=yes`; preflight `dpkg-checkbuilddeps` rc=0 for all 5 |
| T71 attempts | **6**: 5 first attempts + 1 `libbsd` retry |
| Successful attempts | **4** (`gmp`, `attr`, `libbsd` retry, `diffutils`) |
| Failed attempts | **2** (`zlib`; `libbsd` first attempt) |
| Build-Depends-blocked attempts | **0** for the selected set; `check_rc=0` for all attempts |
| Successful unique sources | **4 / 5** selected (`gmp`, `attr`, `libbsd`, `diffutils`) |
| Clean debs produced | **12** |
| Clean debs matching T62 package names/versions | **5** (`libgmp10`, `attr`, `libattr1`, `libbsd0`, `diffutils`) |
| Clean debs outside T62 closure | **7** (`libgmp-dev`, `libgmp10-doc`, `libgmp3-dev`, `libgmpxx4ldbl`, `libattr1-dev`, `libbsd-dev`, `diffutils-doc`) |
| Byte-identical to T62 reference | **1** (`libbsd0`) |
| Clean ELF audit | **11 ELF files in the 12 debs; 0 non-LoongArch**; matching references also have 0 non-LoongArch ELF |
| Cumulative T69+T71 clean source coverage | **7 / 81** sources (T69: `acl`, `dash`, `base-files`; T71: `gmp`, `attr`, `libbsd`, `diffutils`) |
| Cumulative T69+T71 T62-package matches | **9 / 140** T62 binary packages |
| Cumulative clean debs / extras | **19** / **10** |

Key findings:

1. **Four new sources clean-build without `-d`.** `gmp`, `attr`, `diffutils`,
   and `libbsd` succeeded from fresh `.dsc` extraction with explicit target
   `CC`/`CXX`; `gmp`/`attr`/`diffutils`/`libbsd` are now added to the clean
   rebuild evidence set beyond T69's three sources.
2. **`zlib` is not clean-buildable from the T67b/T62 `.dsc` alone.**
   The earlier successful W2 build tree has a local modification to
   `debian/rules` for `contrib/minizip` (`CC`, `--host`, `--build`,
   `-Wl,-rpath-link`); the raw `.dsc` does not. With the T71 explicit target
   `CC` environment and no local rule patch, minizip configures as a
   host/build mismatch, disables shared libraries, and later fails at
   `debian/rules:232` (`cp contrib/minizip/.libs/minizip`). This is a
   source/build-tree provenance gap, not an unmet Build-Depends.
3. **The libbsd clean build is sensitive to target-header include style.**
   T69's `DEB_CPPFLAGS_APPEND` uses `-I` for target sysroot headers; with that
   style libbsd fails on `setproctitle_ctor.c` (`setproctitle_init`
   undeclared) and `setmode.c` (`S_ISTXT` undeclared). Retrying with the
   earlier T53 successful `-isystem` style succeeds and produces a
   **byte-identical** `libbsd0` artifact. This is a harness-header-order
   finding; no source or Build-Depends change was needed.
4. **Only `libbsd0` is byte-identical in this batch.** `libgmp10`, `attr`,
   `libattr1`, and `diffutils` differ from their T62 references only in
   `libc6` architecture qualifier in control metadata plus payload bytes;
   file lists and shlibs match, and all ELF files are LoongArch. No claim of
   general byte reproducibility is made.

## 2. Source selection and preflight

T69 source audit (`t69-source-builddeps-audit.tsv`) rows used:

| source | version | T69 dsc/source root | T69 `-B` | T69 full |
|---|---|---|---|---|
| `zlib` | `1:1.3.dfsg-3.1ubuntu2.3` | `data/raw/w2/target-libs/zlib_1.3.dfsg-3.1ubuntu2.3.dsc`; T69 tree `w2-build/target-libs/zlib/src` | yes | yes |
| `gmp` | `2:6.3.0+dfsg-2ubuntu6.1` | `data/raw/w2/target-libs/gmp_6.3.0+dfsg-2ubuntu6.1.dsc`; T69 tree `w2-build/target-libs/gmp/src` | yes | yes |
| `attr` | `1:2.5.2-1ubuntu0.1` | `data/raw/w3/attr/attr_2.5.2-1ubuntu0.1.dsc`; T69 tree `w3-build/attr/src` | yes | yes |
| `libbsd` | `0.12.1-1build1.1` | `data/raw/w3/libbsd/libbsd_0.12.1-1build1.1.dsc`; T69 tree `w3-build/libbsd/src` | yes | yes |
| `diffutils` | `1:3.10-1ubuntu0.1` | `data/raw/w3/diffutils/diffutils_3.10-1ubuntu0.1.dsc`; T69 tree `w3-build/diffutils/src` | yes | yes |

Preflight against the T69 reconstructed host+target dpkg status returned rc=0
for all five via `dpkg-checkbuilddeps --admindir=<temp> -a loong64 -P
nocheck,nodoc debian/control`. No chrony or other blocked source was
attempted. All five selected sources have full `merged_full_ok=yes`, so no
selected source needed a reduced `-B`/profiles workaround beyond the T69
`nocheck,nodoc` profiles.

## 3. Harness and exact commands

The reusable runner is `scripts/test/m3-clean-build-batch.sh`; exact commands
and environment are in `reports/work/t71-clean-build-commands.txt`.

- Source: fresh `dpkg-source -x` into
  `data/processed/m3-t71-clean/<source>/src` (no prebuilt objects).
- Build-deps status: temporary dpkg admin = real host status with target
  package names shadowed, plus the 221-package T69 target status; passed via
  `--admindir` to both `dpkg-checkbuilddeps` and `dpkg-buildpackage`.
  `reports/work/t69-target-dpkg-status.txt` was read only; no canonical
  target sysroot or shlibs changes.
- Explicit toolchain: `CC=loongarch64-linux-gnu-gcc`,
  `CXX=loongarch64-linux-gnu-g++` (and target wrappers in `PATH`).
- Profiles/options: `DEB_BUILD_PROFILES="nocheck nodoc"`,
  `DEB_BUILD_OPTIONS="nocheck nodoc"`.
- Build command: `dpkg-buildpackage --admindir=<temp> -a loong64 -b -uc -us
  -j2`; **no `-d`, no `-nc`**.
- Target sysroot flags: `DEB_CPPFLAGS_APPEND="-I..."` and
  `DEB_LDFLAGS_APPEND="-L... -Wl,-rpath-link,..."` for the first attempts.
  The `libbsd` retry changed only the include flags to `-isystem` (see §4.4).
- No host package installs were performed. Temporary admin directories were
  created under `/tmp` and removed.

## 4. Per-source results

### 4.1 zlib — FAILED_BUILD (build-deps passed)

- `check_rc=0`, `build_rc=2`; log `reports/work/t71-clean-zlib.log`; no debs.
- Exact failures:
  - `checking whether the loongarch64-linux-gnu-gcc linker
    (/usr/loongarch64-linux-gnu/bin/ld -m elf_x86_64) supports shared
    libraries... /usr/loongarch64-linux-gnu/bin/ld: unrecognised emulation
    mode: elf_x86_64`
  - `cp: cannot stat 'contrib/minizip/.libs/minizip': No such file or
    directory`
  - `make: *** [debian/rules:232: binary-arch] Error 1`
  - `dpkg-buildpackage: error: debian/rules binary subprocess returned exit
    status 2`
- Root cause: the earlier W2 build tree
  `data/processed/w2-build/target-libs/zlib/src/debian/rules` had a local
  modification for minizip:
  - local tree: `CC="$(DEB_HOST_GNU_TYPE)-gcc" ... LDFLAGS="$(LDFLAGS)
    -Wl,-rpath-link,$(CURDIR)" ... ./configure --host=$(DEB_HOST_GNU_TYPE)
    --build=$(DEB_BUILD_GNU_TYPE) ...`
  - fresh dsc: no `CC`, `--host`, `--build`, or rpath-link in that minizip
    `configure` line.
  Because the fresh rules did not pass `--host`, explicit target `CC` made
  configure/libtool see a build/host mismatch; shared minizip was disabled
  and `.libs/minizip` was never produced. The earlier successful
  `reports/work/toolchain-w2-target-zlib-retry3.log` shows the patched line
  and `contrib/minizip/.libs/minizip`.
- Saved evidence diff: `reports/work/t71-zlib-local-rule.diff`.
- Resumable state: fresh source is at
  `data/processed/m3-t71-clean/zlib/src`; the build failed at rule 232. No
  source/rules files were modified. To resume cleanly, T67b/T62 source
  provenance must decide whether to include this local W2 rule patch (and
  any other local build-tree patches), or the source package rules must be
  adapted; silently applying a patch in T71 would not be a pristine clean
  rebuild. There is no missing Build-Depends for zlib.

### 4.2 gmp — SUCCESS

- `check_rc=0`, `build_rc=0`; 5 debs:
  `libgmp10`, `libgmp-dev`, `libgmp10-doc` (all), `libgmp3-dev`,
  `libgmpxx4ldbl`. Log: `reports/work/t71-clean-gmp.log`.
- T62 match `libgmp10`:
  - clean SHA256 `11a86ceeb2cf2f95b9dc8bf1f92afbd9d73ee7927fbdab19d49b370ba7b0a38b`
  - reference `data/processed/w2-build/target-libs/gmp/libgmp10_...deb`
    SHA256 `4dc2fa7d65bc9b5082e7f4f62239b02dd2da8433367a0be813e368bb7f39d1e6`
  - not byte-identical; file list match yes; shlibs identical
    (`libgmp 10 libgmp10 (>= 2:6.3.0+dfsg)`); ELF DYN LoongArch in both.
  - only control field difference: `Depends`: clean `libc6 (>= 2.39)` vs
    reference `libc6:loong64 (>= 2.39)`.
- `libgmp-dev`, `libgmp10-doc`, `libgmp3-dev`, `libgmpxx4ldbl` are extras
  outside T62's 140-package closure (7 extras overall in this batch).

### 4.3 attr — SUCCESS

- `check_rc=0`, `build_rc=0`; 3 debs: `attr`, `libattr1`, `libattr1-dev`.
  Log: `reports/work/t71-clean-attr.log`.
- T62 matches:
  - `attr`: clean SHA `e19617ead53728b675b4d17a7479b8ee10b89a5f2c8e112546d0008345540163`
    vs reference `256a0992...`; not byte-identical; file list yes; ELF EXEC
    LoongArch (3 files) both; control difference only `Depends` `libc6` vs
    `libc6:loong64` (while `libattr1 (= 1:2.5.2-1ubuntu0.1)` is identical).
  - `libattr1`: clean SHA `bac5cadd146007a595263c46af507bbd9e8e951c403d62b73f86a1b85a8bacaa`
    vs reference `94fd02e2...`; not byte-identical; file list yes; ELF DYN
    LoongArch both; shlibs identical (`libattr 1 libattr1 (>= 1:2.4.48)`;
    udeb line identical); only control `Depends` `libc6` vs `libc6:loong64`.
- `libattr1-dev` is an extra outside T62's closure.

### 4.4 libbsd — attempt 1 FAILED_BUILD; attempt 2 SUCCESS

- **Attempt 1** (T69-style `-I` target includes): `check_rc=0`, `build_rc=2`;
  no debs; log `reports/work/t71-clean-libbsd.log`.
  - `setproctitle_ctor.c:52`: `setproctitle_init` undeclared.
  - `setmode.c:213`: `S_ISTXT` undeclared (suggested `S_ISVTX`).
  - `dh_auto_build: error: make -j2 returned exit code 2`.
- **Attempt 2** (`-isystem` target includes, matching the earlier successful
  T53 retry): `check_rc=0`, `build_rc=0`; 2 debs (`libbsd0`, `libbsd-dev`);
  log `reports/work/t71-clean-libbsd-isystem2.log`; output
  `data/processed/m3-t71-clean/libbsd-isystem2/`.
  - `libbsd0` is **byte-identical** to T62 reference
    `data/processed/w3-build/libbsd/libbsd0_...deb`: SHA256
    `7c6d83eb351faac6554655fdf06bb21621b06401e44d6aabe492fd8742405963` for
    both; file list yes; shlibs identical
    (`libbsd 0 libbsd0 (>= 0.12.1)`; udeb identical); ELF DYN LoongArch;
    control fields identical (`libc6 (>= 2.39), libmd0 (>= 1.0.3)`).
  - `libbsd-dev` is an extra outside T62's closure.
- Harness finding: old T53 successful compile lines used
  `-isystem /.../target-sysroot/usr/include ...`; T69/T71 first attempt used
  `-I ...`. Source, rules, and generated `config.h` were identical; the
  retry succeeded with only the include style changed. This indicates a
  header-precedence sensitivity in libbsd's overlay build, not a missing
  dependency. Use `-isystem` for libbsd retries and evaluate the harness-wide
  style next.

### 4.5 diffutils — SUCCESS

- `check_rc=0`, `build_rc=0`; 2 debs: `diffutils`, `diffutils-doc` (all).
  Log: `reports/work/t71-clean-diffutils.log`.
- T62 match `diffutils`:
  - clean SHA `415bfbe06988fb1eff9f3957e356c71cdeae3e2122aa6b2ed2b67a45211c8def`
    vs reference `d407b333...`; not byte-identical; file list yes; ELF EXEC
    LoongArch (4 files) both; no shlibs (empty both).
  - model difference: `Pre-Depends` clean `libc6 (>= 2.39)` vs reference
    `libc6:loong64 (>= 2.39)`; no other control diff.
- `diffutils-doc` is an extra outside T62's closure.

### 4.6 Comparison summary

| source | package | clean SHA256 | reference SHA256 | byte-identical | control diff | file list | shlibs | ELF |
|---|---|---|---|---|---|---|---|---|
| `gmp` | `libgmp10` | `11a86cee…` | `4dc2fa7d…` | no | `Depends` `libc6` vs `libc6:loong64` | same | same | DYN LoongArch |
| `attr` | `attr` | `e19617ea…` | `256a0992…` | no | `Depends` qualifier | same | n/a | EXEC LoongArch (3) |
| `attr` | `libattr1` | `bac5cadd…` | `94fd02e2…` | no | `Depends` qualifier | same | same | DYN LoongArch |
| `libbsd` | `libbsd0` | `7c6d83eb…` | `7c6d83eb…` | **yes** | none | same | same | DYN LoongArch |
| `diffutils` | `diffutils` | `415bfbe0…` | `d407b333…` | no | `Pre-Depends` qualifier | same | n/a | EXEC LoongArch (4) |

All 5 T62 matches have identical file lists and shlibs; all clean ELF files
are LoongArch; no reference in this batch has a foreign ELF. The only
control differences are `libc6:loong64` (reference) vs `libc6` (clean)
architecture qualifiers. Exact SHAs and paths are in
`reports/work/t71-clean-builds-manifest.tsv`.

Extras produced (not in T62's 140-package closure): `libgmp-dev`,
`libgmp10-doc`, `libgmp3-dev`, `libgmpxx4ldbl`, `libattr1-dev`, `libbsd-dev`,
`diffutils-doc`. Do not silently add these to the M3 closure.

## 5. Coverage counts

T71:

- selected **5**; successful unique sources **4** (`gmp`, `attr`, `libbsd`,
  `diffutils`); failed sources **1** final (`zlib`); successful attempts **4**
  of **6** (libbsd first attempt failed; retry succeeded).
- **12** clean debs; **5** match T62 package names/versions; **7** extras;
  **1** byte-identical (`libbsd0`).
- **11** ELF files in clean debs; **0** non-LoongArch.

Cumulative with T69 (T69 outputs preserved):

- **7 / 81** sources have successful clean no-`-d` rebuilds:
  T69 `acl`, `dash`, `base-files`; T71 `gmp`, `attr`, `libbsd`, `diffutils`.
- **9 / 140** T62 binary packages matched by clean outputs:
  T69 `acl`, `libacl1`, `dash`, `base-files`; T71 `libgmp10`, `attr`,
  `libattr1`, `libbsd0`, `diffutils`.
- **19** clean debs total (T69 7 + T71 12); **10** extras total (T69 3 + T71 7).
- Byte-identical cumulative: **2** (T69 `dash`, T71 `libbsd0`).
- Of T69's **48** arch-only-eligible and **37** full-eligible sources,
  **7** each have successful clean rebuilds; T71's `zlib` is eligible but
  failed, so it is not counted.

## 6. Residual blockers / limits

1. **No Build-Depends blockers were hit for the five selected sources.**
   All returned `check_rc=0`; `zlib` and libbsd attempt 1 are build/packaging
   failures, not unmet Build-Depends. T71 did not acquire packages or change
   T69's 33/81 dependency blockers.
2. **zlib local-patch provenance gap.** The fresh T67b/T62 `.dsc` does not
   contain the local `debian/rules` modification present in the earlier W2
   build tree; clean rebuild therefore fails. This is distinct from T69's
   source-file completeness (all source files exist and hash-check): it is a
   build-tree patch that was not in the source dsc. No T67b/T62 changes made.
3. **libbsd include-style sensitivity.** T69 harness `-I` fails; earlier T53
   style `-isystem` succeeds and gives byte-identical `libbsd0`. This is an
   environment/harness finding needing lead review and a harness-wide
   decision.
4. **Control qualifier reproducibility.** `gmp`/`attr`/`diffutils` clean
   outputs have `libc6` where T62 references have `libc6:loong64`; file lists
   and shlibs match. This must be understood/normalized before using clean
   debs as replacements. T71 made no replacement.
5. **Only 1 of 5 T62 matches is byte-identical.** `libbsd0` is exact;
   `libgmp10`, `attr`, `libattr1`, `diffutils` differ in payload and (except
   libbsd0) control qualifier. No general reproducibility claim.
6. **T69 base-files x86-64 defect remains.** T71 did not rebuild or replace
   `base-files`; T69's `base-files` clean artifact and the T62 x86-64
   `locale-check` finding remain unchanged and still need the governed
   replacement described in T69.
7. T69's broader blockers remain: 33/81 arch-only dependency/conflict gaps
   (32 unmet + `util-linux` `libedit-dev` conflict), 11 sources failing only
   full/doc deps, `chrony` missing `asciidoctor dh-apparmor pps-tools`; T71
   did not attempt those. No upstream source signatures were newly trusted;
   no `.dsc` signature validation, no `SOURCE_DATE_EPOCH`/signing pipeline,
   no guest/QEMU tests.
8. No canonical shared `target-sysroot`/`target-shlibs` or T62/T67b/T70/
   T64-attempt4/T59/T52/T53/T58 directory was changed. Clean artifacts are
   isolated under `data/processed/m3-t71-clean/`; T69 clean artifacts under
   `data/processed/m3-t69-clean/` are preserved. No full M3 claim.

## 7. Next priorities

1. **Resolve zlib local-rule provenance.** Compare all T62 build trees with
   T67b `.dsc` trees for local build patches (zlib is confirmed); either
   capture the W2 minizip patch in the governed source/provenance artifacts or
   adapt `debian/rules`, then rerun a fresh clean build. Do not silently edit
   T67b or count the failed zlib build as success.
2. **Standardize target include style.** Switch/experiment with `-isystem` for
   target sysroot headers in the clean-build harness; retest the T69/T71
   successful sources and remaining candidates. Use `-isystem` for libbsd;
   confirm whether it affects other packages.
3. **Continue clean rebuild batches on remaining eligible sources.** Start
   with the still-unbuilt subset of the 37 full-satisfied / 48 arch-only T69
   sources (e.g. `grep`, `findutils`, `bzip2`, `libedit`, `libevent`,
   `libmnl`, `libsepol`, `libxcrypt`, `libzstd`, `lz4`, `nettle`, `p11-kit`,
   `pcre2`, `sed`, `tar`) and avoid chrony until its three missing deps are
   solved. The T69 list remains the exact eligibility source.
4. **Address build-dep gaps to move beyond the 48:** highest frequency are
   `pkgconf` (10 sources), target-arch `libpython3-all-dev` /
   `python3-all-dev:any` (5 each), `libdb-dev` (4), `autoconf-archive` /
   `libldap2-dev` (3 each); `util-linux` requires a conflict-free environment
   excluding `libedit-dev`. These are T69 counts; no host installs allowed in
   this task.
5. **Reproducibility/control normalization:** determine desired M3 output for
   `libc6` vs `libc6:loong64`; validate payload-difference causes, add
   deterministic timestamp/signing/reproducibility checks as a separate task.
6. **Governed adoption only:** do not copy T71 clean debs into T62/T70/
   T64-attempt4 or any candidate/ISO without lead review and repo/rootfs
   regeneration; extras remain outside the 140 closure. The T69 base-files
   x86-64 defect remains a top priority.

## 8. Artifacts

Reports/manifests:

- `reports/work/m3-clean-build-batch-report.md` (this report)
- `reports/work/t71-clean-build-commands.txt`
- `reports/work/t71-clean-build-results.tsv` (6 attempts)
- `reports/work/t71-clean-builds-manifest.tsv` (12 clean debs)
- `reports/work/t71-clean-build-summary.json`
- `reports/work/t71-clean-build-verify.log`
- `reports/work/t71-zlib-local-rule.diff` (local W2 vs fresh dsc rule diff)

Logs:

- `reports/work/t71-clean-zlib.log` (failed build, no debs)
- `reports/work/t71-clean-gmp.log` (success)
- `reports/work/t71-clean-attr.log` (success)
- `reports/work/t71-clean-libbsd.log` (attempt 1, failed build)
- `reports/work/t71-clean-libbsd-isystem2.log` (attempt 2, success)
- `reports/work/t71-clean-diffutils.log` (success)

Scripts:

- `scripts/test/m3-clean-build-batch.sh` — fresh no-`-d` batch runner; T71
  target status is T69's read-only 221-package status.
- `scripts/test/m3-verify-t71-clean-builds.py` — comparison/ELF/file-list/
  shlibs/control verification and manifests.

Isolated outputs: `data/processed/m3-t71-clean/{gmp,attr,libbsd,libbsd-isystem2,diffutils}/`
with debs/buildinfo/changes; failed source trees preserved under
`data/processed/m3-t71-clean/{zlib,libbsd}/`. No T69/T62/T67b/T70/T64/
T59/T52/T53/T58 artifact was modified.

## 9. Lead correction note (2026-12-28, after T70/T71)

- The T69 `base-files` x86-64 ELF defect **was already fixed in T70 attempt 4** using the clean `base-files` `2c0136...` and propagated to T70 repos/release bundle. The T71 §7 line saying that defect "remains unresolved/top priority" is stale relative to T70; T71 itself correctly left T70/attempt4 untouched. Attempt 3 remains preserved only as defect evidence and is not the host candidate.
- T71's four successful sources (`gmp`, `attr`, `libbsd`, `diffutils`) are build-host evidence only; no clean T71 deb was adopted into T62/T67b/T70/attempt4. zlib's failure is a source/build-rule provenance gap (W2 local `debian/rules` absent from the fresh dsc), recorded as R38; T72 will audit local build rules across T62 build roots.
