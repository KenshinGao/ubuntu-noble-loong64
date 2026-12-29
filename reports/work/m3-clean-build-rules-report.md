# M3 T85 — T72 rule-source governance and zlib clean re-verification

Date: 2026-12-28 (T85 window ~05:08–05:12 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Direct answer:** T85 found that **`zlib` had its canonical patch but no
explicit `series`/manifest**, contrary to the prior "already governed"
assumption. It was the only remaining T72 rule source whose full and
arch-only Build-Depends passed under the T83 admin. T85 adds the missing
governed `patches/zlib/{series,manifest.tsv,unused-patches.tsv}` and cleanly
arch-only re-builds zlib with no `-d`. All 5 zlib debs are produced; they are
byte-identical to the T72 clean zlib artifacts; 1 is a T62 match (`zlib1g`,
not byte-identical) and 4 are extras. **No new clean candidate source is
added**; cumulative clean count remains 47/81. No second ungoverned rule
source passes Build-Depends with the T83 set.

## 1. Scope and constraints

- Build host only. No host package installs; no host QEMU; no SSH/BMC/kexec;
  no git commits or docs edits; no candidate/repo/rootfs/ISO changes.
- T53/T58 target sysroot and canonical `target-sysroot`/`target-shlibs` were
  read-only. T62/T67b/T70/T64-attempt4/T59/T52/T53/T58 and T69–T84 outputs
  were not modified.
- T85 new outputs: `data/processed/m3-t85-clean/zlib/`,
  `reports/work/t85-*`, `patches/zlib/{series,manifest.tsv,unused-patches.tsv}`,
  `reports/work/m3-clean-build-rules-report.md`, and scripts
  `scripts/test/m3-{clean-build-t85-series.sh,verify-t85-clean-builds.py}`.
- No external downloads. No host installs. No `-d`, no `-nc`, no fallback.

## 2. Exact T72 rule-source state before T85

T72 records **19 sources with `rules_diff=yes`**. Before T85:

| state | sources |
|---|---|
| explicit series present | `apt`, `gnupg2`, `sed` |
| canonical patch file, but **no series** | `zlib` |
| **no series/manifest** | `apparmor`, `audit`, `base-passwd`, `bash`, `curl`, `dbus`, `iproute2`, `json-c`, `kmod`, `libcap-ng`, `libcap2`, `lvm2`, `pam`, `systemd`, `util-linux` |

So the actual ungoverned set before T85 was **16** sources, not 15. The
prior remediation report's statement that zlib had an explicit series was
not matched by filesystem state: `patches/zlib/` contained only
`0001-bootstrap-cross-minizip.patch`. T85 corrects this without modifying
any existing file.

Full and arch-only T72 Build-Depends checks under the T83 temp admin found
only `apt`, `sed`, and `zlib` passing. `apt` is clean (T84), `sed` is clean
and governed, so `zlib` was the sole remaining feasible governance target.

## 3. zlib governance and exact application

- Existing patch preserved:
  `patches/zlib/0001-bootstrap-cross-minizip.patch`,
  SHA256 `3823fbb9f49a6786b1c0b5bccb86fbaf3347bb3be239faf17be1cf3866c51be7`.
- New `patches/zlib/series` contains only that patch; series SHA256
  `4a2835d9111cfadc041df15a032e1a46313eac4a06d971289e2fe48ad4f5c30b`.
- New `patches/zlib/manifest.tsv` records the patch SHA, exact-context fresh
  application, and resulting `debian/rules` SHA256
  `ab4fecfd63cd03c00cc1bb8282d571517420068a6eb99ade007cc77348b3dc78`
  (same as the T72 clean-source `debian/rules`).
- New `patches/zlib/unused-patches.tsv` records the legacy
  `scripts/bootstrap/patches/zlib-bootstrap-cross-minizip.patch` as a
  byte-identical unused duplicate (same SHA); it is preserved and not in
  the series.
- Fresh dsc + series: `patch -p1 --dry-run` rc0; apply rc0; no stale or
  unused patch applied. The patch is the T72 zlib local `debian/rules`
  change; no additional patch is needed.

## 4. Clean build and verification

Runner: `scripts/test/m3-clean-build-t85-series.sh`. It extracts fresh
`data/raw/w2/target-libs/zlib_1.3.dfsg-3.1ubuntu2.3.dsc`, applies the
governed series, and uses the T83 temp admin with all five available
dependency debs. Environment: explicit `CC/CXX`, target `-isystem`, `-L`,
`-Wl,-rpath-link`, `nocheck,nodoc`, and
`dpkg-buildpackage -a loong64 -B -uc -us -j2`. No `-d`, no `-nc`.

Observed:

- `patch_apply_rc=0`
- full `check_rc=0`; arch-only `check_arch_only_rc=0`
- `build_rc=0`
- `include_style=isystem`

Verification summary (`reports/work/t85-clean-build-summary.json`):

- clean debs: **5**
- T62 matches: **1** (`zlib1g`)
- T62 extras: **4** (`libminizip-dev`, `libminizip1t64`, `minizip`,
  `zlib1g-dev`)
- byte-identical to T62: **0**
- `zlib1g`: file list same; shlibs same; only control difference `Depends`
  (`libc6` clean vs `libc6:loong64` reference); not byte-identical
- ELF: **4 total; all LoongArch; 0 non-LoongArch** (1 DYN in zlib1g,
  1 DYN in libminizip1t64, 2 EXEC in minizip)
- all 5 T85 `.deb` files are byte-identical to the corresponding T72 clean
  zlib outputs
- 3 dbgsym `.ddeb` side artifacts produced; outside the 140-package closure

Log: `reports/work/t85-clean-zlib.log`.

## 5. Remaining T72 rule sources and exact blockers

After T85: **4 / 19** T72 rule sources are explicitly governed
(`apt`, `gnupg2`, `sed`, `zlib`); **15 / 19** remain ungoverned, and all
15 fail Build-Depends under the T83 admin. Exact arch-only missing/conflict
sets (full checks add docs/extra deps):

| source | exact arch-only missing / conflict |
|---|---|
| `apparmor` | `apache2-dev autoconf-archive dh-apache2 libpython3-all-dev pkgconf python3-all:any python3-all-dev:any` |
| `audit` | `libkrb5-dev libldap2-dev libwrap0-dev python3-all-dev:any libpython3-all-dev` (full adds `golang-any`) |
| `base-passwd` | `libdebconfclient0-dev` |
| `bash` | `texi2html` (full adds `texlive-latex-base ghostscript texlive-fonts-recommended man2html-base`) |
| `curl` | `libbrotli-dev libkrb5-dev libldap2-dev libnghttp2-dev libpsl-dev librtmp-dev libssh2-1-dev` |
| `dbus` | `autoconf-archive libx11-dev pkgconf valgrind-if-available` |
| `iproute2` | `libatm1-dev libbpf-dev (>= 1:0.1.0~)` (`libdb-dev` now satisfied) |
| `json-c` | `doxygen` |
| `kmod` | `pkgconf gtk-doc-tools xsltproc` |
| `libcap-ng` | `libpython3-all-dev python3-all-dev:any` |
| `libcap2` | `indent` |
| `lvm2` | `autoconf-archive thin-provisioning-tools libcmap-dev libcorosync-common-dev libcpg-dev libdlm-dev (>> 2) libdlmcontrol-dev libquorum-dev libsanlock-dev` |
| `pam` | `libfl-dev docbook-xsl-ns docbook5-xml xsltproc libxml2-utils w3m` (`libdb-dev` now satisfied) |
| `systemd` | `dh-sequence-installnss pkgconf python3-lxml:native python3-pefile:native` (`python3-pyelftools` now satisfied) |
| `util-linux` | **Build conflict** `libedit-dev` (no unmet deps) |

Governed but still blocked: `gnupg2` needs `libldap2-dev libsqlite3-dev
libusb-1.0-0-dev` (`gpgrt-tools` now satisfied). `sed` is clean;
`apt` is clean (T84); `zlib` is clean and now governed.

## 6. Cumulative status and remaining blockers

T85 adds **no new clean candidate source**; `zlib` was already clean from
T72 and is re-verified here.

| measure | value |
|---|---:|
| clean candidate sources | **47 / 81** |
| T62 matches | **56 / 140** |
| clean candidate debs | **127** |
| extras | **71** |
| byte-identical | **28** |
| full-satisfied clean-built | **37 / 37** |
| arch-only Build-Depends passing | **49 / 81** |
| of those, clean-built | **47 / 49** |
| not clean (arch-only satisfied) | `debconf`, `tzdata` |
| T69 arch-only Build-Depends-blocked | **32 / 81** |
| T72 rule sources with explicit series | **4 / 19** |
| T72 rule sources still ungoverned | **15 / 19** (all blocked) |

T85's zlib verification is 5 debs / 1 T62 match / 4 extras / 0 byte-identical
vs T62 / 4 ELF; these are re-verification figures and are not added again to
the cumulative candidate counts.

## 7. Recommended next acquisitions

1. **`pkgconf`** remains the highest-frequency blocker (10) and gates
   `kmod`, `dbus`, `systemd`, `apparmor`, and others.
2. **`python3-defaults`** (for `libpython3-all-dev` / `python3-all-dev:any`,
   plus `python3`) would unlock `libcap-ng` and contribute to other rule
   sources.
3. **`libldap2-dev`/`openldap`** plus `libkrb5-dev`, `libnghttp2-dev`, and
   other missing libs for `audit`, `curl`, and `gnupg2`.
4. For small rule blockers: `indent` (libcap2), `libdebconfclient0-dev`
   (base-passwd), `texi2html` (bash), `doxygen` (json-c).
5. Resolve the `util-linux` `libedit-dev` Build-Conflict and the
   `autoconf-archive`/doc-toolchain gaps for the remaining rule sources.

No `-d` should be used to bypass these. Re-run the T83 per-source checks
before any new clean attempt.

## 8. Artifacts

- `reports/work/m3-clean-build-rules-report.md` (this report)
- `reports/work/t85-clean-build-commands.txt`
- `reports/work/t85-clean-zlib.log`
- `reports/work/t85-clean-builds-manifest.tsv`
- `reports/work/t85-clean-build-results.tsv`
- `reports/work/t85-clean-build-summary.json`
- `patches/zlib/series`, `patches/zlib/manifest.tsv`,
  `patches/zlib/unused-patches.tsv`
- `scripts/test/m3-clean-build-t85-series.sh`,
  `scripts/test/m3-verify-t85-clean-builds.py`
- `data/processed/m3-t85-clean/zlib/` (5 debs + 3 ddeb side artifacts)

No existing zlib patch was modified. No deb was adopted. No candidate/repo/
rootfs/ISO changes, host installs, SSH/BMC/kexec, git commits, or docs edits
occurred. No full M3 claim is made.
