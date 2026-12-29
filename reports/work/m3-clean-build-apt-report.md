# M3 T84 — governed clean build of apt

Date: 2026-12-28 (T84 window ~04:58–05:05 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Direct answer:** **Yes — apt cleanly arch-only (`-B`) built with no `-d`
from a fresh dsc plus the governed local series.** All **4** apt closure
packages are **byte-identical to their T62 references**; all are T62 matches,
there are **0 extras**, and the 25 ELF files are all LoongArch (0 foreign).
T84 adds **1 clean source** (apt), **4 matches**, **4 clean debs**, and
**4 byte-identical packages**; no full M3 claim is made.

## 1. Scope and constraints

- Build host only. No host package installs; no SSH/BMC/kexec; no host QEMU;
  no git commits or docs edits; no candidate/repo/rootfs/ISO changes.
- T53/T58 target sysroot and canonical `target-sysroot`/`target-shlibs` were
  read-only. T62/T67b/T70/T64-attempt4/T59/T52/T53/T58 and T69–T83 outputs
  were not modified.
- T84 outputs are new: `data/processed/m3-t84-clean/apt/`,
  `reports/work/t84-*`, `patches/apt/{series,manifest.tsv,unused-patches.tsv}`,
  `reports/work/m3-clean-build-apt-report.md`, and
  `scripts/test/m3-{clean-build-t84-apt.sh,verify-t84-apt.py}`.
- No external downloads. No host installs. No `-d`, no `-nc`, no fallback.

## 2. Governed apt local rules and patches

T72 recorded apt with:

- `rules_diff=yes`; modified `debian/rules`
- local patch file `patches/apt/0001-cross-cmake-bootstrap.patch`
- legacy duplicate `reports/work/apt-cross-patch.diff`

T84 preserves the existing patch file and the T62/T67b dsc and governs the
overlay explicitly:

- **Series:** `patches/apt/series` contains only
  `0001-cross-cmake-bootstrap.patch`.
- **Series SHA256:** `b4e2be34b6de16292144be3b3df066e4c957216e634cfcc3be9eb3be17fb5dc6`.
- **Manifest:** `patches/apt/manifest.tsv` records the patch SHA256
  `f0338f3e7a6acd35e2b5f09ca5137a53f6c4da332032fc167829c8f32fb2f510`,
  exact-context fresh application, and resulting `debian/rules` SHA256
  `d9d023e708995aa5ce98af2d079cebb76338ff345b25ff637a45ce61311c9e39`.
- **Fresh application:** dry-run rc=0 and apply rc=0 against the fresh
  `apt_2.8.4ubuntu0.1.dsc`; the patched `debian/rules` SHA256 equals the T62
  build-tree `debian/rules` SHA256. The patch is the full T72 local
  `debian/rules` delta; no additional rules patch is needed.
- **Unused/stale duplicate:** `reports/work/apt-cross-patch.diff` is
  byte-identical to the governed patch (same SHA256). It is preserved in
  place, not in the series, and recorded separately in
  `patches/apt/unused-patches.tsv`.
- Existing `patches/apt/0001-cross-cmake-bootstrap.patch` and
  `patches/apt/README.md` were preserved unchanged.
- No stale or unused patch was applied. The series has no hidden local rule
  source; T84 applied only `0001-cross-cmake-bootstrap.patch`.

The overlay uses the target CMake root modes and
`reports/work/toolchain-cross-bin/loongarch64-linux-gnu-pkg-config`, with
`APT_SECCOMP_FLAG ?= -DCMAKE_DISABLE_FIND_PACKAGE_SECCOMP=TRUE` per ADR 0003.

## 3. Clean build

Runner: `scripts/test/m3-clean-build-t84-apt.sh`. It:

- extracts a fresh dsc, then applies the governed series with `patch -p1`;
- builds a temporary dpkg admin combining host status (target names shadowed),
  T69 target status, and the five T83 available dependency debs
  (`libdb-dev`, `libdb++-dev`, `triehash`, `gpgrt-tools`,
  `python3-pyelftools`);
- puts `reports/work/toolchain-cross-bin` and
  `data/processed/m2-tools/triehash/usr/bin` on PATH;
- sets explicit `CC=loongarch64-linux-gnu-gcc`,
  `CXX=loongarch64-linux-gnu-g++`,
  `DEB_BUILD_PROFILES="nocheck nodoc"`,
  `DEB_BUILD_OPTIONS="nocheck nodoc"`, target `-isystem` headers, and target
  `-L`/`-Wl,-rpath-link`;
- runs
  `dpkg-buildpackage --admindir=<temp> -a loong64 -B -uc -us -j2`
  with **no `-d` and no `-nc`**.

Observed:

- `patch_apply_rc=0`
- full Build-Depends `check_rc=0`
- arch-only `check_arch_only_rc=0`
- `build_rc=0`
- `include_style=isystem`

Log: `reports/work/t84-clean-apt.log`. No Build-Depends patch mismatch
occurred; no fallback was used.

## 4. Outputs and T62 comparison

Four closure packages were produced (all loong64):

| package | SHA256 | T62 result |
|---|---|---|
| `apt` | `79e87003bf8ca49a25d5a516bb8ec2f1777a8f3d84aecc7733340a429f7db6a6` | byte-identical |
| `apt-utils` | `190063591aae637752f7cfd3cdfc4b22bbaf94ee2be915b9c20d7687372b4e5a` | byte-identical |
| `libapt-pkg-dev` | `f953a7d93f148ef47770f7aa931e78db5f3bcb1cd213bb9763ae5525dd275e9c` | byte-identical |
| `libapt-pkg6.0t64` | `14e27ef8449a4f3bc93f827e75759217d24c3d6b99c8ca14e406f4f4cddad6a3` | byte-identical |

Verification summary (`reports/work/t84-clean-build-summary.json`):

- clean debs: **4**
- T62 matches: **4 / 4 apt references** (0 extras)
- byte-identical: **4 / 4**
- ELF files: **25 total; 0 non-LoongArch**
- ELF types: 19 DYN/EXEC in `apt`, 5 EXEC in `apt-utils`, 1 DYN in
  `libapt-pkg6.0t64`; `libapt-pkg-dev` has no ELF
- file lists: same for all 4
- control diff fields: empty for all 4
- shlibs: same where present (`apt`, `libapt-pkg6.0t64`); none for the others
- extras: **0**
- include style: `isystem`; fallback list: empty

Closure comparison: T62 closure has **140** packages; T84 matches **4/140**
apt packages. The three generated dbgsym `.ddeb` side artifacts are outside the
140-package closure; all three are also byte-identical to their T62 references
in a supplemental comparison.

## 5. Cumulative status through T84

| Batch | Clean sources | T62 matches | Clean debs | Extras | Byte-identical |
|---|---:|---:|---:|---:|---:|
| Through T82 | 46 / 81 | 52 / 140 | 123 | 71 | 24 |
| T83 | +0 | +0 | +0 | +0 | +0 |
| T84 (apt) | +1 | +4 | +4 | +0 | +4 |
| **Total through T84** | **47 / 81** | **56 / 140** | **127** | **71** | **28** |

Additional status:

- full-satisfied clean-built: **37 / 37** (unchanged)
- sources with arch-only Build-Depends passing: **49 / 81**
- of those, clean-built: **47 / 49** (T84 closes apt; `debconf` and `tzdata`
  remain not clean)
- T69 arch-only Build-Depends-blocked: **32 / 81** (T84 does not change the
  T83 count; apt was already moved out of the blocked set by T83)
- T84 clean ELF: 25; cumulative ELF: 49, all LoongArch; foreign ELF: 0

T84 closes `apt` in the T72 local-rule set and adds it to the clean-built
sources. The 32 remaining blockers are unchanged from T83 and are listed with
exact missing/conflict rows in `reports/work/t83-blocked-after.tsv`.

## 6. Artifacts

- `reports/work/m3-clean-build-apt-report.md` (this report)
- `reports/work/t84-clean-build-commands.txt`
- `reports/work/t84-clean-apt.log`
- `reports/work/t84-clean-builds-manifest.tsv` (4 debs, control/filelist/ELF
  comparisons)
- `reports/work/t84-clean-build-results.tsv`
- `reports/work/t84-clean-build-summary.json`
- `patches/apt/series`, `patches/apt/manifest.tsv`,
  `patches/apt/unused-patches.tsv`
- `scripts/test/m3-clean-build-t84-apt.sh`,
  `scripts/test/m3-verify-t84-apt.py`
- `data/processed/m3-t84-clean/apt/` (4 debs + 3 ddeb side artifacts)

No new apt patch was added; the existing patch was preserved and governed.
No apt deb was adopted. No candidate/repo/rootfs/ISO changes, host installs,
SSH/BMC/kexec, git commits, or docs edits occurred. T53/T58 sysroot and
canonical target-sysroot/shlibs were not modified. No full M3 claim is made.
