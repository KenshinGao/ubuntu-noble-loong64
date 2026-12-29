# M3 T74 — second no-`-d` clean batch with standardized `-isystem`

Date: 2026-12-28 (T74 window ~03:39–03:46 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** extend clean no-`-d` rebuild coverage with five additional
T69-feasible sources while using `-isystem` for target sysroot headers and
explicit target `CC`/`CXX`. This is a partial clean-build coverage result,
**not** a full M3 clean closure or release claim.

Constraints observed: build host only; **no host package installs**, no
SSH/BMC/kexec, no host QEMU, no git mutations/commits, no docs/README/handoff
edits, no candidate/ISO changes. No writes were made to T62/T67b/T70/
T64-attempt4/T59/T52/T53/T58 artifacts, canonical shared
`target-sysroot`/`target-shlibs`, or T69/T71/T72/T73 outputs. T74 outputs are
new files under `reports/work/t74-*`,
`data/processed/m3-t74-clean/`, and `scripts/test/m3-*`.

## 1. Headline results

| Item | Exact result |
|---|---:|
| T74 selected sources | **5**: `grep`, `findutils`, `tar`, `libevent`, `libmnl` |
| T69 eligibility | All 5 are T69 merged host+target `-B` **and** full satisfied; preflight `dpkg-checkbuilddeps` rc=0 |
| T74 clean builds | **5 / 5 SUCCESS**: `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0` |
| Target header style | **`-isystem` for all 5**; no source required an `-I` fallback |
| Clean debs produced | **13** |
| Clean debs matching T62 package names/versions | **5** (`grep`, `findutils`, `tar`, `libevent-2.1-7t64`, `libmnl0`) |
| Clean debs outside T62 closure | **8** (`locate`, `tar-scripts`, five `libevent` packages, `libmnl-dev`) |
| Byte-identical to T62 reference | **2** (`libevent-2.1-7t64`, `libmnl0`) |
| Clean ELF audit | **13 ELF files total; 0 non-LoongArch** |
| T74 Build-Depends blockers | **0**; no failed patch/build attempts |
| Cumulative clean sources (T69+T71+T72+T74) | **13 / 81** |
| Cumulative T62 package matches | **15 / 140** |
| Cumulative clean debs / extras / byte-identical | **37 / 22 / 4** |
| Full M3 clean closure | **No** |

Key findings:

1. **All five T74 clean builds succeed without `-d` using standardized
   `-isystem` target headers.** No `-I` exception was needed for these
   sources. This extends the T71 `libbsd` finding to 5 additional
   patch-free sources.
2. **`libevent-2.1-7t64` and `libmnl0` are byte-identical** to their T62
   references, with identical file lists and shlibs. `grep`, `findutils`,
   and `tar` differ (see §4) but have identical file lists and shlibs.
3. **The clean builds have updated runtime Pre-Depends metadata** in
   `grep`, `findutils`, and `tar` compared with T62 references; `tar` also
   differs in Installed-Size. These are clean-build output differences
   requiring review before any adoption.
4. **Selected sources are patch-free in the T72 audit** (no local
   `debian/rules` differences and no `patches/<source>/` directory), so this
   batch demonstrates generic clean-build reproducibility for
   patch-free, dependency-satisfied sources, not remediation of the remaining
   local-patch sources.
5. **The cumulative clean gate remains partial:** 13/81 sources clean-built;
   T73's libseccomp/gnupg2 patch layers are prepared but blocked at
   Build-Depends; T69's 33/81 build-dep blockers and T72's remaining local
   rule-patch sources remain.

## 2. Selection and preflight

Selected sources (all source dscs under `data/raw/w3/`):

| source | version | dsc | T69 `-B` | T69 full | T72 local rules patch? |
|---|---|---|---|---|---|
| `grep` | `3.11-4build1` | `data/raw/w3/grep/grep_3.11-4build1.dsc` | yes | yes | no |
| `findutils` | `4.9.0-5build1` | `data/raw/w3/findutils/findutils_4.9.0-5build1.dsc` | yes | yes | no |
| `tar` | `1.35+dfsg-3build1` | `data/raw/w3/tar/tar_1.35+dfsg-3build1.dsc` | yes | yes | no |
| `libevent` | `2.1.12-stable-9ubuntu2.3` | `data/raw/w3/libevent/libevent_2.1.12-stable-9ubuntu2.3.dsc` | yes | yes | no |
| `libmnl` | `1.0.5-2build1` | `data/raw/w3/libmnl/libmnl_1.0.5-2build1.dsc` | yes | yes | no |

Preflight (`dpkg-checkbuilddeps --admindir=<temp host+T69-target status>
-a loong64 -P nocheck,nodoc`) returned rc=0 for all five. In the actual
T74 fresh-dsc runs both full and `-B` checks returned `check_rc=0` and
`check_arch_only_rc=0`.

Selection rationale/omissions:

- All five are recommended remaining sources from the T69/T71/T72 lists,
  full-build-satisfied, and have no local `patches/<source>/` directory in
  the T72 audit.
- `bzip2` and `gzip` were not selected despite T69 `-B` eligibility: their
  full `-b` Build-Depends-Indep are missing (`docbook-xml docbook2x xsltproc`
  for `bzip2`; `mingw-w64` for `gzip`). They can be considered later with
  arch-only builds or dependency acquisition.
- `sed` was not selected: T72 found a local `debian/rules` change
  (`rmdir`→`rm -rf` for the `nodoc` info directory) that is not yet governed
  as a fresh clean-build series; its actual tree is not raw-dsc equivalent.
- `chrony`, `libseccomp`, `gnupg2`, `gcc-14`, and `glibc` were excluded by
  the task or T73 blockers. All previously clean-rebuilt sources
  (`acl`, `dash`, `base-files`, `gmp`, `attr`, `libbsd`, `diffutils`,
  `zlib`) were not repeated.

## 3. Harness and exact commands

Reusable runner: `scripts/test/m3-clean-build-isystem.sh`.
Exact command/environment evidence: `reports/work/t74-clean-build-commands.txt`.

For each source:

- fresh `dpkg-source --no-check -x <dsc>
  data/processed/m3-t74-clean/<source>/src`
- temporary dpkg admin = real host status with target package names shadowed
  plus T69's 221-package reconstructed target status; passed with
  `--admindir`; no canonical target sysroot/shlibs writes
- explicit `CC=loongarch64-linux-gnu-gcc`,
  `CXX=loongarch64-linux-gnu-g++`
- `DEB_BUILD_PROFILES="nocheck nodoc"`,
  `DEB_BUILD_OPTIONS="nocheck nodoc"`
- standardized target include style:
  `DEB_CPPFLAGS_APPEND="-isystem $TARGET_SYSROOT/usr/include
  -isystem $TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"`
  and target `-L`/`-Wl,-rpath-link` as before
- `dpkg-buildpackage --admindir=<temp> -a loong64 -b -uc -us -j2`
  with **no `-d`, no `-nc`**
- no host package installs; no canonical target sysroot/shlibs writes

T74 logs all record `include_style: isystem`; the verifier found
`sources_needing_include_fallback=[]`. Thus no T74 source needed the older
`-I` style.

## 4. Per-source clean-build results

### 4.1 grep

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 1 deb:
  `grep_3.11-4build1_loong64.deb`. Log: `reports/work/t74-clean-grep.log`.
- T62 match:
  - clean SHA256 `eee443eacb2888ead62e2e89f5917c784b4ece1a001d44337a6133ba1a5e71ba`
  - reference `data/processed/w3-build/grep/grep_3.11-4build1_loong64.deb`
    SHA256 `d9548512632ef760fc605ae337e4cd92c4f28a2e92c6e22f05a585ed8298139e`
  - **not byte-identical**; file list match yes; shlibs n/a; ELF EXEC
    LoongArch.
  - control difference: `Pre-Depends` clean `libc6 (>= 2.39),
    libpcre2-8-0 (>= 10.42)` vs ref `libc6:loong64 (>= 2.39)`;
    Installed-Size same (1088/1088).

### 4.2 findutils

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 2 debs:
  `findutils`, `locate`. Log: `reports/work/t74-clean-findutils.log`.
- T62 match `findutils`:
  - clean SHA256 `0321deb6cc0921ab86fe04f1a215b3f0cdd4bf8d98e06c744597e2f4448765c6`
  - reference `data/processed/w3-build/findutils/findutils_4.9.0-5build1_loong64.deb`
    SHA256 `207d70ed154b53487f067df8bd72fbf00b61a737bec336f92e3b2a0543b4a66b`
  - **not byte-identical**; file list match yes; ELF EXEC LoongArch;
    Installed-Size same (1461/1461).
  - control difference: `Pre-Depends` clean `libc6 (>= 2.39),
    libselinux1 (>= 3.5)` vs ref `libc6:loong64 (>= 2.39),
    libselinux1 (>= 3.5)` (libc6 arch qualifier only).
- `locate` is an extra outside the T62 closure; it has 2 ELF files, both
  LoongArch.

### 4.3 tar

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 2 debs: `tar`,
  `tar-scripts` (all). Log: `reports/work/t74-clean-tar.log`.
- T62 match `tar`:
  - clean SHA256 `546e14a3ed9187a09ed3126ffd4390d48ee102b3f88f870f24eb84faacadb47c`
  - reference `data/processed/w3-build/tar/tar_1.35+dfsg-3build1_loong64.deb`
    SHA256 `4b7e40c76e8dfaf0dfff2347efdb8295c9dcc3632af161e3bb627886f62fc5bb`
  - **not byte-identical**; file list match yes; ELF EXEC LoongArch.
  - control differences: `Pre-Depends` clean `libacl1 (>= 2.2.23),
    libc6 (>= 2.39), libselinux1 (>= 3.5)` vs ref
    `libc6:loong64 (>= 2.39)`; `Installed-Size` clean 2871 vs ref 2855.
- `tar-scripts` is an extra (all) outside T62 closure; no ELF.

### 4.4 libevent

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 6 debs:
  `libevent-2.1-7t64`, `libevent-core-2.1-7t64`, `libevent-dev`,
  `libevent-extra-2.1-7t64`, `libevent-openssl-2.1-7t64`,
  `libevent-pthreads-2.1-7t64`. Log:
  `reports/work/t74-clean-libevent.log`.
- T62 match `libevent-2.1-7t64`:
  - clean/reference SHA256
    `fcfdd63cf84aafc4e0055c259e0c3c46033ab7adc6b4d2143d934e4fe9d5333d`
  - **byte-identical**; file list match yes; shlibs identical
    (`libevent-2.1 7 libevent-2.1-7t64 (>= 2.1.12-stable)`); ELF DYN
    LoongArch; Installed-Size 397/397.
- The other five libevent packages are extras outside T62; their ELF files
  are LoongArch.

### 4.5 libmnl

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 2 debs: `libmnl0`,
  `libmnl-dev`. Log: `reports/work/t74-clean-libmnl.log`.
- T62 match `libmnl0`:
  - clean/reference SHA256
    `fe85a601bbdd713e278024feb0a4eaffcef7f5b90ef31af62e1e13d8f59fcb93`
  - **byte-identical**; file list match yes; shlibs identical
    (`libmnl 0 libmnl0 (>= 1.0.5)`); ELF DYN LoongArch; Installed-Size 54/54.
- `libmnl-dev` is an extra outside T62; no ELF.

### 4.6 Comparison summary

| source | T62 package | clean SHA256 | reference SHA256 | byte-identical | control diff | file list | shlibs | ELF |
|---|---|---|---|---|---|---|---|---|
| `grep` | `grep` | `eee443ea…` | `d9548512…` | no | `Pre-Depends` (libpcre2 addition + libc6 qualifier) | same | n/a | EXEC LoongArch |
| `findutils` | `findutils` | `0321deb6…` | `207d70ed…` | no | `Pre-Depends` libc6 qualifier | same | n/a | EXEC LoongArch |
| `tar` | `tar` | `546e14a3…` | `4b7e40c7…` | no | `Pre-Depends` + `Installed-Size` | same | n/a | EXEC LoongArch |
| `libevent` | `libevent-2.1-7t64` | `fcfdd63c…` | `fcfdd63c…` | **yes** | none | same | same | DYN LoongArch |
| `libmnl` | `libmnl0` | `fe85a601…` | `fe85a601…` | **yes** | none | same | same | DYN LoongArch |

All 5 matched packages have identical file lists; shlibs match where
applicable; all clean ELF is LoongArch. The T74 clean outputs contain
13 ELF files total (including extras) and 0 foreign-architecture ELF.

Extras outside T62's 140 closure (do not silently add):
`locate`, `tar-scripts`, `libevent-core-2.1-7t64`, `libevent-dev`,
`libevent-extra-2.1-7t64`, `libevent-openssl-2.1-7t64`,
`libevent-pthreads-2.1-7t64`, `libmnl-dev`.

No T74 clean deb was copied into T62/T67b/T70/T64-attempt4; no clean
adoption occurred.

## 5. Standardized `-isystem` outcome

- All five T74 sources built successfully using `-isystem` for the target
  sysroot headers.
- No source needed an `-I` fallback; `t74-clean-build-summary.json` records
  `include_style: isystem` and `sources_needing_include_fallback: []`.
- This complements T71's `libbsd` result (where `-I` failed and `-isystem`
  succeeded) and supports making `-isystem` the standard clean-build header
  policy after a broader regression pass.
- T74 did not re-test the earlier T69/T71/T72 sources under `-isystem`;
  those builds remain recorded with their original style and outputs.

## 6. Cumulative coverage and remaining blockers

T74 adds:

- **5** successful source packages (`grep`, `findutils`, `tar`, `libevent`,
  `libmnl`), **13** clean debs, **5** T62 matches, **8** extras, and **2**
  byte-identical matches.

Cumulative clean coverage through T74:

| Batch | Sources clean-built | T62 matches | Clean debs | Extras | Byte-identical |
|---|---:|---:|---:|---:|---:|
| T69 | 3 (`acl`, `dash`, `base-files`) | 4 | 7 | 3 | 1 (`dash`) |
| T71 | 4 (`gmp`, `attr`, `libbsd`, `diffutils`) | 5 | 12 | 7 | 1 (`libbsd0`) |
| T72 | 1 (`zlib`) | 1 | 5 | 4 | 0 |
| T73 | 0 (libseccomp/gnupg2 blocked at Build-Depends) | 0 | 0 | 0 | 0 |
| T74 | 5 (`grep`, `findutils`, `tar`, `libevent`, `libmnl`) | 5 | 13 | 8 | 2 |
| **Total** | **13 / 81** | **15 / 140** | **37** | **22** | **4** |

All 13 successful sources are among T69's 37 full-satisfied and 48
arch-only-satisfied sources. The remaining clean-coverage blockers:

- T73's `libseccomp` and `gnupg2` patch layers are governed and apply
  cleanly, but their clean builds are blocked by Build-Depends
  (`python3-all-dev:any libpython3-all-dev cython3:native`;
  `gpgrt-tools libldap2-dev libsqlite3-dev libusb-1.0-0-dev` plus full
  mingw-related deps).
- T69's 33/81 arch-only dependency blockers remain (32 unmet-dependency
  sources + `util-linux` `libedit-dev` conflict).
- T72 identified 19 local `debian/rules` changes and 23 sources with
  modified `debian/` metadata; T74's five newly clean-built sources have no
  local rules patch, so this batch does not remediate those remaining local
  patch-series needs. `gcc-14`/`glibc` remain high-risk core metadata gaps.
- T69's `base-files` x86-64 `locale-check` defect and T72's clean-output
  control differences (`grep`/`findutils`/`tar` Pre-Depends, `tar`
  Installed-Size) still require review before replacing T62 artifacts.
- No full M3 closure or adoption claim is made.

## 7. Recommended next steps

1. **Review T74 clean outputs vs T62 references**, especially the Pre-Depends
   changes for `grep`, `findutils`, and `tar`; decide whether clean-build
   dependency metadata is more correct/expected or reveals a target-sysroot
   difference. Do not copy T74 debs into a repo without that review.
2. **Adopt `-isystem` as the standard header policy** after re-running a
   representative set of already-clean sources under it; record any source
   needing `-I`.
3. **Continue the clean batch with remaining full-satisfied, patch-free
   sources** (e.g. `libsepol`, `libxcrypt`, `libzstd`, `lz4`, `nettle`,
   `p11-kit`, `pcre2`, `libedit`), using the same T74 harness.
4. **Unblock T73 sources** by resolving their exact Build-Depends, then rerun
   the governed series; separately acquire/build missing T69 target/host
   deps for the broader 48-source eligible set.
5. **Govern remaining local patch layers** (priority `gcc-14`, `glibc`,
   `cryptsetup`, then the T72 rule-patch sources) with explicit ordered series
   and SHA manifests; address `util-linux` `libedit-dev` conflict isolation.
6. Keep T67b/T62 dsc immutable; if patched source must be self-contained for
   M3, publish a separate versioned patched source set rather than mutating
   T67b/T70.

## 8. Artifacts

- `reports/work/m3-clean-build-batch2-report.md` (this report)
- `reports/work/t74-clean-build-commands.txt`
- `reports/work/t74-clean-build-results.tsv` (5 source attempts)
- `reports/work/t74-clean-builds-manifest.tsv` (13 clean debs)
- `reports/work/t74-clean-build-summary.json`
- `reports/work/t74-clean-build-verify.log`
- Logs: `reports/work/t74-clean-{grep,findutils,tar,libevent,libmnl}.log`
- Scripts: `scripts/test/m3-clean-build-isystem.sh`,
  `scripts/test/m3-verify-t74-clean-builds.py`
- Isolated outputs:
  `data/processed/m3-t74-clean/{grep,findutils,tar,libevent,libmnl}/`
  (13 debs + per-source `t74-build-status.txt` and changes/buildinfo)

No T62/T67b/T70/T64-attempt4/T59/T52/T53/T58, canonical
target-sysroot/shlibs, or T69/T71/T72/T73 outputs were modified.
