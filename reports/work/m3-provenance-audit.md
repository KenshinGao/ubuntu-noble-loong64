# M3 T72 — build-rule provenance audit and governed zlib clean rebuild

Date: 2026-12-28 (T72 window ~03:11–03:31 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** audit all five T62 build roots for local build-tree modifications
relative to fresh T67b/T62 `.dsc` source, then preserve and apply the local
zlib minizip rule change under an explicit workspace patch for a fresh isolated
no-`-d` clean build. This is provenance audit + one governed rebuild, **not**
a full M3 clean closure or release claim.

Constraints observed: build host only; **no host package installs**, no
SSH/BMC/kexec, no host QEMU, no git mutations/commits, no docs/README/handoff
edits, no candidate/ISO changes. No writes were made to T62/T67b/T70/
T64-attempt4/T59/T52/T53/T58 artifacts, canonical shared
`target-sysroot`/`target-shlibs`, or T69/T71 outputs. All T72 outputs are new
files under `reports/work/t72-*`, `scripts/test/m3-*`,
`patches/zlib/`, and `data/processed/m3-t72-clean/`.

## 1. Headline results

| Item | Exact result |
|---|---:|
| T62 source/build-root audit scope | **81 canonical sources / 140 packages / 5 build roots** |
| Fresh `dpkg-source -x` extractions | **81 / 81 succeeded** |
| Sources with any dsc-origin difference | **62 / 81** (61 with modified files, 9 with missing files; union 62) |
| Sources with no dsc-origin differences | **19 / 81** |
| Dsc-origin file differences | **893** = **854 modified + 39 missing** |
| Modified dsc-origin file classes | 661 autotools-generated, 116 doc/PO-generated, **19 `debian/rules`**, 18 other `debian/` metadata, 1 `debian/patches`, 39 source-other |
| Sources with local `debian/rules` changes | **19** (all build-semantic; all have local patch backing) |
| Sources with any modified `debian/` build metadata | **23 sources / 38 files** |
| T62 sources with canonical `patches/<source>/` patch files | **22 sources / 44 `.patch` files** after adding `patches/zlib/0001-bootstrap-cross-minizip.patch` |
| Local patch/mirror manifest | **51 patch/mirror rows across 24 sources**; includes 44 canonical `patches/` files plus legacy/mirror/historical paths |
| Bounded added-file scan | **170**: 138 top-level `debian/` additions, 23 sysvinit `.orig` backups, 9 `debian/patches` additions |
| zlib governed clean build | **SUCCESS**: `patch_rc=0`, `check_rc=0`, `build_rc=0`; 5 clean debs |
| zlib T62 match | **1** (`zlib1g`); file list/shlibs match; **not** byte-identical; 4 extras |
| zlib clean ELF audit | **4 ELF files; 0 non-LoongArch** |
| Full M3 clean closure | **No**; only zlib clean rebuild is new in T72 |

Key conclusions:

1. **T67b/T62 source completeness is not clean-build provenance.** T69's
   source audit verified `.dsc` and referenced source files (all present).
   T72 found that 62 of 81 T62 source build trees contain dsc-origin file
   modifications or removals, including **19 sources with modified
   `debian/rules`** and **23 sources with modified `debian/` build metadata**.
   Fresh-dsc clean builds therefore require a separate, governed local patch
   layer.
2. **zlib is now clean-buildable and proven.** The local W2 minizip rule
   change is preserved at `patches/zlib/0001-bootstrap-cross-minizip.patch`
   (identical SHA256 to the legacy
   `scripts/bootstrap/patches/zlib-bootstrap-cross-minizip.patch`). Applying
   it to a fresh dsc in an isolated tree with explicit target `CC`/`CXX`
   succeeds without `-d`; `zlib1g` matches the T62 reference on file list and
   shlibs, all clean ELF is LoongArch, and it is **not** byte-identical (only
   control `Depends` `libc6` vs `libc6:loong64`, plus payload differences).
3. **The 19 rule changes are substantive, not cosmetic.** They change build
   targets/configure flags, remove packages/features for bootstrap builds,
   or change cross-build/rpath/PIE settings. They cannot be silently omitted
   from a clean rebuild; 18 are backed by `patches/<source>` and `gnupg2` is
   backed only by `reports/work` patches. All are absent from the fresh dsc.
4. **`libseccomp` is the highest-risk ungoverned case.** Its T62 build tree
   has 8 local LoongArch patches copied into `debian/patches` (identical to
   `patches/libseccomp/*.patch`), a modified `debian/patches/series`, and one
   local patch adds `src/arch-loongarch64.c` and `.h` (not present in the
   current post-build tree). A clean build from the dsc alone would not carry
   this local patch series.
5. **Most file churn is generated build output, not local build-rule
   patches.** 661 modified files are autotools/configure-generated and 116 are
   documentation/PO-generated; the substantial local changes are the 19
   rules, 18 other `debian/` metadata files, and the local patch files. These
   categories must not be conflated.

## 2. Audit method and scope

Inputs:

- T71 report `reports/work/m3-clean-build-batch-report.md` and zlib diff
  `reports/work/t71-zlib-local-rule.diff`.
- T69 closure/source/provenance audit:
  `reports/work/t69-closure-package-audit.tsv`,
  `reports/work/t69-source-builddeps-audit.tsv`,
  `reports/work/m3-repo-provenance.tsv`.
- T67b source resolution and `.dsc` paths:
  `reports/work/m3-sources-resolution.tsv`.
- T62 build roots: `data/processed/w3-build`, `data/processed/w2-build`,
  `data/processed/m2-t59`, `data/processed/m2-t57`,
  `data/processed/libseccomp-build`.

For each of the 81 canonical sources, `scripts/test/m3-provenance-audit.py`:

1. Extracted the source `.dsc` fresh with
   `dpkg-source --no-check -x <dsc> <temporary>/src`.
2. Compared every regular file/symlink in the fresh source tree by type and
   SHA256 against the actual T62 source/build tree used for the closure.
3. Recorded modified/missing dsc-origin files per source/package/build root,
   and generated unified `debian/rules` diffs plus combined modified-`debian/`
   diffs under `reports/work/t72-provenance-diffs/`.
4. Mapped modifications to local patch files under `patches/<source>/`,
   `scripts/bootstrap/patches/`, and known `reports/work` local patches by
   `+++` paths and new-file headers.
5. Performed a bounded added-file scan: excluded package staging trees
   (`debian/<pkg>/DEBIAN`), build directories (`debian/build*`, `debian/tmp`,
   `.debhelper`), and generated `.debhelper.log`/`.substvars` names; retained
   `debian/patches` additions, local-patch new files, top-level `debian/`
   files, and patch-like artifacts.

All 81 extractions returned rc=0. No source `.dsc`, build tree, target
sysroot, or artifact was modified by the audit. Temp extraction directories
were removed.

### 2.1 Build-root coverage

| Build root | Sources | T62 packages | Sources with any dsc diff | Sources with `debian/rules` diff |
|---|---:|---:|---:|---:|
| `data/processed/w3-build` | 74 | 108 | 55 | 17 |
| `data/processed/w2-build` | 4 | 7 | 4 | 1 |
| `data/processed/m2-t59` | 1 | 23 | 1 | 1 |
| `data/processed/m2-t57` | 1 | 1 | 1 | 0 |
| `data/processed/libseccomp-build` | 1 | 1 | 1 | 0 |
| **Total** | **81** | **140** | **62** | **19** |

The 4 w2 sources are `gcc-14`, `glibc`, `gmp`, and `zlib`; `m2-t59` is
`systemd`; `m2-t57` is `dash`; `libseccomp-build` is `libseccomp`.

## 3. Audit findings

### 3.1 Dsc-origin differences

Exact counts:

- **62 / 81** sources have at least one dsc-origin difference:
  **61** with modified files and **9** with missing files (8 overlap).
- **19 / 81** have no dsc-origin difference:
  `argon2`, `base-files`, `bzip2`, `chrony`, `debianutils`, `expat`,
  `hostname`, `init-system-helpers`, `libsepol`, `libxcrypt`, `libzstd`,
  `lz4`, `openssl`, `sensible-utils`, `sysvinit`, `tzdata`,
  `ubuntu-keyring`, `ucf`, `xxhash`.
  This zero-diff result does **not** imply clean-build correctness:
  `base-files` is here yet T69 found its T62 artifact contains a host x86-64
  `locale-check`; that was a toolchain/environment provenance failure, not a
  tree diff.

Modified/missing classification (893 files):

| Class | Modified | Missing |
|---|---:|---:|
| `autotools-generated` (aclocal/configure/Makefile.in/config.guess/etc.) | 661 | 2 |
| `doc-po-generated` (po/gmo/info/man/etc.) | 116 | 15 |
| `debian-rules` | 19 | 0 |
| `debian-other` (control, install, series, etc.) | 18 | 0 |
| `debian-patches` (`debian/patches/series`) | 1 | 0 |
| `source-other` (non-generated source/install files) | 39 | 22 |
| **Total** | **854** | **39** |

The exact per-file list is
`reports/work/t72-provenance-modified-files.tsv` (893 data rows). The
`source-other` class includes several real local-patch effects and several
build-generated artifacts; examples include
`libseccomp/include/seccomp.h`, `libseccomp/src/python/Makefile.am`,
`libseccomp/src/python/setup.py`, `libcap2/tests/libcap_launch_test.c`,
`mawk/parse.c`, `mawk/parse.h`, `shadow/man/login.defs.d/HOME_MODE.xml`,
`gzip/doc/stamp-vti`, `gzip/doc/version.texi`, and `zlib/Makefile`.
The `autotools-generated` and `doc-po-generated` differences are primarily
the result of the historical build's autoreconf/gettext/doc generation; they
still matter for reproducibility but are distinct from the 19 local rule
changes.

### 3.2 Local `debian/rules` changes (19 sources)

All 19 are build-semantic local changes absent from the fresh `.dsc`.
All have `patches/<source>` backing except `gnupg2` (whose backing patches
are under `reports/work`); zlib now also has the new canonical
`patches/zlib/0001-bootstrap-cross-minizip.patch`.

| source | T62 packages | rules diff path | local patch backing |
|---|---|---|---|
| `apparmor` | `libapparmor1` | `reports/work/t72-provenance-diffs/apparmor-debian-rules.diff` | `patches/apparmor/0001-bootstrap-library-only.patch` |
| `apt` | apt, apt-utils, libapt-pkg-dev, libapt-pkg6.0t64 | `reports/work/t72-provenance-diffs/apt-debian-rules.diff` | `patches/apt/0001-cross-cmake-bootstrap.patch` (and `reports/work/apt-cross-patch.diff`) |
| `audit` | libaudit-common, libaudit1 | `reports/work/t72-provenance-diffs/audit-debian-rules.diff` | `patches/audit/0001-...`, `0002-...` |
| `base-passwd` | base-passwd | `reports/work/t72-provenance-diffs/base-passwd-debian-rules.diff` | `patches/base-passwd/0001-...`, `0002-...` |
| `bash` | bash | `reports/work/t72-provenance-diffs/bash-debian-rules.diff` | `patches/bash/0001-...`, `0002-...` |
| `curl` | libcurl4t64 | `reports/work/t72-provenance-diffs/curl-debian-rules.diff` | `patches/curl/0001-bootstrap-minimal-openssl-only-deps.patch` |
| `dbus` | dbus, dbus-bin, dbus-daemon, dbus-session-bus-common, dbus-system-bus-common, dbus-user-session, libdbus-1-3 | `reports/work/t72-provenance-diffs/dbus-debian-rules.diff` | `patches/dbus/0001-bootstrap-disable-apparmor.patch` |
| `gnupg2` | gpgv | `reports/work/t72-provenance-diffs/gnupg2-debian-rules.diff` | `reports/work/gnupg2-gpgv-minimal.patch`, `gnupg2-gpgv-minimal-control.patch` |
| `iproute2` | iproute2 | `reports/work/t72-provenance-diffs/iproute2-debian-rules.diff` | `patches/iproute2/0001-...`, `0002-...` |
| `json-c` | libjson-c5 | `reports/work/t72-provenance-diffs/json-c-debian-rules.diff` | `patches/json-c/0001-bootstrap-skip-doxygen-doc-build.patch` |
| `kmod` | kmod, libkmod2 | `reports/work/t72-provenance-diffs/kmod-debian-rules.diff` | `patches/kmod/0001-bootstrap-disable-docs.patch` |
| `libcap-ng` | libcap-ng0 | `reports/work/t72-provenance-diffs/libcap-ng-debian-rules.diff` | `patches/libcap-ng/0001-bootstrap-nopython-install.patch` |
| `libcap2` | libcap2, libcap2-bin | `reports/work/t72-provenance-diffs/libcap2-debian-rules.diff` | `patches/libcap2/0001-...`, `0002-...`, `0003-...` |
| `lvm2` | libdevmapper1.02.1 | `reports/work/t72-provenance-diffs/lvm2-debian-rules.diff` | `patches/lvm2/0001-bootstrap-no-lvmlockd-no-udeb.patch` |
| `pam` | libpam-modules, libpam-modules-bin, libpam-runtime, libpam0g | `reports/work/t72-provenance-diffs/pam-debian-rules.diff` | `patches/pam/0001-bootstrap-disable-optional-deps.patch` |
| `sed` | sed | `reports/work/t72-provenance-diffs/sed-debian-rules.diff` | `patches/sed/0001-bootstrap-rm-rf-info.patch` |
| `systemd` | libnss-myhostname, libnss-mymachines, libnss-resolve, libnss-systemd, libpam-systemd, libsystemd-dev, libsystemd-shared, libsystemd0, libudev-dev, libudev1, systemd, systemd-boot, systemd-boot-efi, systemd-container, systemd-coredump, systemd-dev, systemd-homed, systemd-journal-remote, systemd-oomd, systemd-resolved, systemd-sysv, systemd-userdbd, udev | `reports/work/t72-provenance-diffs/systemd-debian-rules.diff` | `patches/systemd/0001-...`, `0002-...`, `0003-...`, `0005-...`, `0006-...` |
| `util-linux` | bsdutils, libblkid1, libfdisk1, libmount1, libsmartcols1, libuuid1, mount, util-linux | `reports/work/t72-provenance-diffs/util-linux-debian-rules.diff` | 6 `patches/util-linux/*` patches |
| `zlib` | zlib1g | `reports/work/t72-provenance-diffs/zlib-debian-rules.diff` | `patches/zlib/0001-bootstrap-cross-minizip.patch` (identical to legacy `scripts/bootstrap/patches/zlib-bootstrap-cross-minizip.patch`) |

Notable effects (all need explicit clean-build handling):

- **Scope/feature-reduction patches:** `apparmor` builds only the library;
  `gnupg2` builds only `gpgv`; `curl` disables GSSAPI/nghttp2/LDAP/brotli/PSL/
  librtmp/libssh; `libcap2` disables PAM; `lvm2` drops lvmlockd/udebs and
  lvm2-dbusd; `util-linux` disables su/runuser, systemd/udev and units;
  `pam`/`audit`/`dbus` disable optional features; `base-passwd` disables
  debconf/selinux; `bash` skips static/doc; `libcap-ng` guards python install;
  `kmod`/`json-c`/`sed` alter doc/packaging behavior. These are not upstream
  dsc behavior.
- **Cross-build/configure patches:** `apt` adds CMake target root/pkg-config
  flags and defers seccomp; `iproute2` adds cross DB probe / conditional
  shlibdeps handling; `systemd` adds `-Db_pie=true`; `zlib` fixes minizip
  cross configure. These directly affect clean-build correctness.
- **Major control changes affecting build-deps:** `systemd`, `util-linux`,
  `gnupg2`, `apparmor`, `lvm2`, `libcap2`, `curl`, etc. T69 Build-Depends
  checks were run against these already-patched source trees, not fresh dsc
  controls. A fresh-dsc clean-build audit must account for the local control
  patches or use the sidecar patch series.

Four additional sources have modified `debian/` build metadata without a
`debian/rules` difference:

| source | modified build metadata |
|---|---|
| `cryptsetup` | `debian/control` (local `0001-bootstrap-add-loong64-to-suspend-arch.patch`) |
| `gcc-14` | `debian/control`, `debian/rules.parameters`, `debian/rules2` |
| `glibc` | `debian/control`, `debian/rules.d/control.mk`, `debian/tests/control` |
| `libseccomp` | `debian/patches/series` plus 8 added `debian/patches/*.patch` files |

`gcc-14` and `glibc` are w2-build core toolchain/libc sources; their local
control/rules changes are high-impact provenance dependencies. `libseccomp`
is discussed separately below.

### 3.3 Local patch inventory and patch-series additions

- `patches/` currently has **62 `.patch` files in 35 source directories**;
  **44 `.patch` files in 22 T62 source directories** after the T72 zlib
  addition. The T62 source directories with canonical `patches/<source>/`
  patch files are: `apparmor`, `apt`, `audit`, `base-passwd`, `bash`,
  `cryptsetup`, `curl`, `dbus`, `gcc-14`, `glibc`, `iproute2`, `json-c`, `kmod`,
  `libcap-ng`, `libcap2`, `libseccomp`, `lvm2`, `pam`, `sed`, `systemd`,
  `util-linux`, `zlib`.
- `reports/work/t72-provenance-local-patches.tsv` has **51 patch/mirror
  rows across 24 sources**: 44 canonical `patches/` files plus:
  - zlib legacy `scripts/bootstrap/patches/zlib-bootstrap-cross-minizip.patch`
    (identical SHA to the new canonical copy);
  - `gnupg2` two patches under `reports/work/` (no `patches/gnupg2/` dir yet);
  - `apt` `reports/work/apt-cross-patch.diff` mirror;
  - `gcc-14` `reports/work/m2-gcc14/gcc-14-bootstrap-target-libs.patch` mirror;
  - `glibc` legacy `scripts/bootstrap/patches/glibc-loong64-arch.patch`;
  - `dash` historical `reports/work/m2-systemd-dash-deb-control.diff`, not
    reflected as a current `dash` tree modification.
  These are exact paths in the manifest; duplication/legacy locations need
  consolidation in M3.
- Local patch series additions in the actual build trees:
  - **`libseccomp`:** 8 patch files were added under
    `data/processed/libseccomp-build/libseccomp-2.5.5/debian/patches/` and
    each is byte-identical to the corresponding `patches/libseccomp/*.patch`.
    `debian/patches/series` is also modified. The local `arch_Add_64-bit_
    LoongArch_support.patch` adds `src/arch-loongarch64.c` and
    `src/arch-loongarch64.h`; those source files are **not present** in the
    current post-build tree, so a fresh clean build must re-apply the series
    to recreate them.
  - **`gcc-14`:** an extra `debian/patches/series` exists in the build tree
    (fresh dsc did not have it). It lists GCC patches and is recorded in the
    added-file manifest; treat its generated/local origin as an open item
    before a gcc clean build.
- A local patch's new-file headers were surveyed; the only source-new files
  declared under T62-relevant patch dirs are the two libseccomp files above.
  They are not in the post-build tree.

### 3.4 Missing dsc-origin files

39 dsc-origin files are absent from the actual build trees, across 9 sources:

| source | missing count | examples |
|---|---:|---|
| `gnutls28` | 12 | `doc/doxygen/Doxyfile.orig`; many `src/*-options.stamp` |
| `util-linux` | 10 | `po-man/*.po`, `po-man/util-linux-man.pot` |
| `libseccomp` | 6 | `.pc/.quilt_*`, `.pc/applied-patches`, `.pc/...` patched files |
| `gnupg2` | 5 | `build-aux/mkinstalldirs`, `doc/gnupg.info*`, `po/stamp-po` |
| `apparmor` | 2 | `parser/tst/.../bad-include~` test fixtures |
| `json-c` | 1 | `doc/html/jquery.js` |
| `libffi` | 1 | `stamp-h.in` |
| `libgcrypt20` | 1 | `build-aux/texinfo.tex` |
| `libselinux` | 1 | `src/selinuxswig_python_exception.i` |

The exact paths are in `t72-provenance-modified-files.tsv`. Most are build/
quilt/documentation artifacts rather than missing upstream source, but
`apparmor`'s test fixtures and the `libseccomp` quilt state should be reviewed
before claiming clean-build equivalence. T67b/T62 source `.dsc` extraction
itself succeeded for all 81 sources; this audit does not claim the historical
build trees retained every source file after their builds.

### 3.5 Bounded added-file scan

After excluding build/staging directories and generated `.debhelper`/
`.substvars` files, the scan found **170** added files:

- **138 top-level `debian/` files**; dominated by `glibc` (83) and `gcc-14`
  (42), plus `util-linux` (3), `base-files` (2), `tar` (2), and single files
  for `audit`, `bash`, `cryptsetup`, `dbus`, `debconf`, `libxcrypt`.
  These include build-generated packaging metadata (e.g. `debian/*.install`,
  `.postinst`, `.symbols`, `.manpages`) and a few potentially local overlays
  (`bash/debian/README.Debian`, `gcc-14/debian/README.Debian.loong64`,
  `util-linux/debian/util-linux.install.loong64`, etc.). They are recorded
  for triage; not all are local patches.
- **23 `patchlike-added` sysvinit `.orig` files** under `man/` (patch/backup
  artifacts), not source additions.
- **9 `debian/patches` additions**: 8 libseccomp local patches plus
  `gcc-14/debian/patches/series`.

Exact rows/categories: `reports/work/t72-provenance-added-debian-files.tsv`.
This excludes thousands of package staging/build artifacts (`debian/<pkg>/`,
`debian/build*/`, `debian/tmp`, `.debhelper`, `.substvars`, `.debhelper.log`);
it is a bounded provenance scan, not a claim that every build artifact was
enumerated.

### 3.6 Effect on clean-build correctness/provenance

- **Confirmed correctness dependency:** `zlib` failed from fresh dsc without
  the local rule (T71); T72 applying it succeeds. This proves that at least
  one of the 19 local rules is required, not cosmetic.
- **Likely clean-build blockers / behavior changes:** the 19 rule diffs and
  the 4 additional metadata sources change package scope, configure behavior,
  dependencies, arch support, PIE/cross flags, or installed files. A raw-dsc
  clean build is not automatically equivalent to the T62 package content.
  Clean-build coverage must include the declared local patch series.
- **T69/T71 successful sources were mostly rule-free:** T69 clean-built
  `acl`, `dash`, `base-files` and T71 clean-built `gmp`, `attr`, `libbsd`,
  `diffutils`; none of those actual trees had a `debian/rules` diff. T71's
  zlib was the exception and failed. (T71 `libbsd` had a separate `-isystem`
  header-style issue, not a local rule patch.) This is consistent with local
  rule provenance being the immediate clean-build gate.
- **Generated differences are not local patch gaps by themselves:** 661
  autotools-generated and 116 doc/PO-generated modified files plus missing
  generated stamps/docs are build-regeneration effects. They still need
  reproducibility review but should not be represented as 800+ hand patches.
- **T69 build-dep audit limitation:** T69 checked the actual (already patched)
  build-tree `debian/control`, not a fresh dsc plus local patch series. The
  clean-build harness must apply patches before dependency checks and record
  which control file was used.

## 4. Governed zlib patch and clean build

### 4.1 Patch provenance

- T71 failure root cause: the W2 build tree
  `data/processed/w2-build/target-libs/zlib/src/debian/rules` had a local
  minizip `configure` modification; the fresh T67b/T62 dsc did not.
- The local change is now preserved at:
  `patches/zlib/0001-bootstrap-cross-minizip.patch`
- It is **identical** to the pre-existing legacy
  `scripts/bootstrap/patches/zlib-bootstrap-cross-minizip.patch`:
  SHA256 `3823fbb9f49a6786b1c0b5bccb86fbaf3347bb3be239faf17be1cf3866c51be7`
  for both.
- Why it exists: `contrib/minizip`'s upstream/Debian configure invocation in
  the dsc does not pass explicit target `CC`, `--host`, `--build`, or the
  target `rpath-link`. With explicit cross `CC` and no `--host`, libtool
  believes the build host is x86-64, rejects/does not build shared minizip,
  and `debian/rules` later fails while copying
  `contrib/minizip/.libs/minizip`. The local patch supplies target compiler,
  host/build triplets, and rpath-link so minizip building matches the
  earlier W2 build.
- Patch application is restricted to the isolated T72 source tree; T67b/T62
  dsc, T62 build tree, T70, and all prior outputs remain untouched.

### 4.2 Clean rebuild result

Command/evidence: `reports/work/t72-clean-build-commands.txt`, log
`reports/work/t72-clean-zlib.log`.

- fresh `dpkg-source --no-check -x` at
  `data/processed/m3-t72-clean/zlib/src`
- `patch -p1 --batch --forward < patches/zlib/0001-bootstrap-cross-minizip.patch`
  → `patch_rc=0`
- `dpkg-checkbuilddeps --admindir=<temp host+T69-target status> -a loong64 -P
  nocheck,nodoc debian/control` → `check_rc=0`
- `dpkg-buildpackage --admindir=<temp> -a loong64 -b -uc -us -j2`
  with **no `-d`** → `build_rc=0`
- Explicit `CC=loongarch64-linux-gnu-gcc`,
  `CXX=loongarch64-linux-gnu-g++;` profiles `nocheck,nodoc`; no host installs.
- `patched_rule_present_after_build=yes`; `patch_matches_legacy=yes`.

Five clean debs:

| package | architecture | clean SHA256 | T62 reference | byte-identical | control diff | file list | shlibs | ELF |
|---|---|---|---|---|---|---|---|---|
| `zlib1g` | loong64 | `5b66822adb81d56ec964b6b52f85b570d32ca1cdb0c166835c302210569e4dc9` | `3eff63658026746ec914e133c16f1991f82be948526f8af94c630f51d43ee3ee` (`w2-build/target-libs/zlib`) | **no** | `Depends`: clean `libc6 (>= 2.39)` vs ref `libc6:loong64 (>= 2.39)` | same | same (`libz 1 zlib1g (>= ...)`; udeb line same) | DYN LoongArch |
| `zlib1g-dev` | loong64 | `7b9dc8b3...` | none | n/a | - | - | - | no ELF |
| `libminizip1t64` | loong64 | `008d4dac...` | none | n/a | - | - | - | DYN LoongArch |
| `libminizip-dev` | loong64 | `436d25f9...` | none | n/a | - | - | - | no ELF |
| `minizip` | loong64 | `c0af7409...` | none | n/a | - | - | - | EXEC LoongArch (2 files) |

- **ELF audit:** 4 ELF files total across clean debs; **0 non-LoongArch**;
  reference `zlib1g` also has no foreign ELF.
- **T62 match:** only `zlib1g` is in T62's 140-package closure; 4 extra
  packages (`zlib1g-dev`, `libminizip1t64`, `libminizip-dev`, `minizip`) are
  outside the T62 closure and must not be silently adopted.
- **Not byte-identical:** payload differs and control has the same
  `libc6:loong64` vs `libc6` arch-qualifier difference observed in T71 for
  gmp/attr/diffutils. No general reproducibility claim.
- No adoption into T62/T67b/T70/T64-attempt4 occurred; T72 output is isolated
  under `data/processed/m3-t72-clean/zlib/`.

Comparison/verification artifacts:
`reports/work/t72-clean-build-results.tsv`,
`reports/work/t72-clean-builds-manifest.tsv`,
`reports/work/t72-clean-build-summary.json`,
`reports/work/t72-clean-build-verify.log`.

## 5. Recommendations for eliminating local-rule provenance gaps in M3

### 5.1 Prefer a sidecar patch series, not edited dsc/build trees

1. Keep the T67b/T62 upstream `.dsc` and source pool immutable and canonical.
   Do **not** bake the 19 rule changes and other local patches into those dsc
   files or edit T62 build trees.
2. Maintain a per-source sidecar patch series under `patches/<source>/`
   (with an ordered `series` list and SHA256 manifest) for every local change.
   `zlib` now has the canonical `patches/zlib/0001-bootstrap-cross-minizip.patch`.
   Move `gnupg2`'s two `reports/work` patches to `patches/gnupg2/`; consolidate
   or retire legacy copies (`scripts/bootstrap/patches/*`, duplicate
   `reports/work` mirrors) after lead review.
3. The clean-build harness should:
   - extract the fresh dsc into an isolated directory;
   - apply the declared patch series in order with `patch --dry-run` check;
   - check `debian/control` after patches with the target+host dpkg status;
   - export explicit target `CC`/`CXX`, target sysroot flags and profiles;
   - run `dpkg-buildpackage` with `-b -uc -us` and **never `-d`**;
   - record dsc SHA256, every patch SHA256, patch apply result, check/build
     rc, output debs/SHA256, and diff-against-reference in a manifest.
4. If an M3 deliverable needs self-contained patched source, generate a newly
   versioned M3 source/patch set with its own provenance; do not silently
   mutate T67b dsc or T70. A sidecar patch series is preferable because it
   keeps the upstream source identity auditable.
5. For **`libseccomp`**, declare `patches/libseccomp` (8 patches) as the
   required local series, ensure it reproduces the build-tree
   `debian/patches` set and `debian/patches/series`, and verify the two new
   source files are recreated. For **`gcc-14`/`glibc`**, capture the
   control/rules changes as explicit versioned patches; for **`gnupg2`**,
   canonicalize the gpgv-only patches; for **`apparmor`/`util-linux`/`lvm2`/
   `systemd`** etc, keep the bootstrap scope reductions explicit in the
   series and in the M3 build profiles.

### 5.2 Standardize the clean-build harness

- Use the T69 reconstructed target status (221 packages, including the 75
  baseline packages) plus the host status, with target package names
  shadowing host names; pass `--admindir` explicitly. Do not use only the 146
  append-only addition-log count.
- Export explicit target `CC`/`CXX` (the T69/T71 `base-files` host-cc failure
  and the T71 libbsd `-I` failure are environment-provenance examples).
- Review and standardize target sysroot include flags (`-isystem` versus
  `-I`); T71 `libbsd` is the proven sensitive case and `-isystem` produced a
  byte-identical artifact. Apply one style consistently after a harness-wide
  regression pass.
- Distinguish target build-dependencies from host build tools
  (`:native`/`:any` semantics; host amd64 tools vs target loong64 packages).
  T69's 33/81 dependency gaps include host-tool/architecture-model issues.
- Support a per-package conflict-free build environment (e.g. `util-linux`
  must exclude `libedit-dev` because of `Build-Conflicts` even though it is in
  the target baseline).
- Record source signatures/trust and build reproducibility parameters
  (`SOURCE_DATE_EPOCH`, signing, package ordering) in the same manifest;
  T72 did not add a signing/reproducibility pipeline.

### 5.3 Priority order for remaining provenance work

1. **`libseccomp`** — local LoongArch series, added source files, modified
   series, missing quilt state; highest clean-build risk.
2. **`gcc-14` and `glibc`** — w2 core toolchain/libc; control/rules metadata
   and local cross patches; highest impact on M3 toolchain.
3. **`gnupg2`** — gpgv-only patch lives outside `patches/`; consolidate and
   verify clean build/dependencies.
4. **`systemd`, `util-linux`, `apparmor`** — large bootstrap scope reductions;
   plus util-linux `libedit-dev` conflict and many util-linux patches.
5. **Remaining rule-diff sources** (`apt`, `audit`, `base-passwd`, `bash`,
   `curl`, `cryptsetup`, `dbus`, `iproute2`, `json-c`, `kmod`, `libcap-ng`,
   `libcap2`, `lvm2`, `pam`, `sed`) — convert each local rule change to an
   explicit patch-series entry and rerun clean rebuilds.
6. **Sources with only generated autotools/doc churn** — lower priority for
   build correctness; verify reproducibility after patch-series harness is
   stable.
7. **The 19 dsc-diff-free sources** (including `base-files`) are not
   automatically clean-build-safe: revalidate toolchain/env provenance and
   known T69 base-files x86-64 defect separately.
8. T69's 33/81 Build-Depends gaps remain: 32 unmet-dep sources plus
   `util-linux` `libedit-dev`; get `pkgconf`/target python/perl etc. from the
   exact `t69-builddeps-missing.tsv` list. No host package installs were
   performed in T72.

## 6. Artifacts

Provenance audit:

- `reports/work/m3-provenance-audit.md` (this report)
- `reports/work/t72-provenance-audit.tsv` — 81 sources
- `reports/work/t72-provenance-modified-files.tsv` — 854 modified + 39 missing
  dsc-origin files
- `reports/work/t72-provenance-added-debian-files.tsv` — 170 bounded added files
- `reports/work/t72-provenance-local-patches.tsv` — 51 patch/mirror rows
- `reports/work/t72-provenance-summary.json`
- `reports/work/t72-provenance-audit.log`
- `reports/work/t72-provenance-diffs/` — 19 `*-debian-rules.diff` files plus
  23 combined `*-debian.diff` files (42 total)

Zlib and clean-build evidence:

- `patches/zlib/0001-bootstrap-cross-minizip.patch`
- `reports/work/t72-clean-build-commands.txt`
- `reports/work/t72-clean-zlib.log`
- `reports/work/t72-clean-build-results.tsv`
- `reports/work/t72-clean-builds-manifest.tsv`
- `reports/work/t72-clean-build-summary.json`
- `reports/work/t72-clean-build-verify.log`
- Isolated outputs: `data/processed/m3-t72-clean/zlib/` (5 debs plus
  changes/buildinfo/ddebs)

Scripts:

- `scripts/test/m3-provenance-audit.py`
- `scripts/test/m3-clean-build-patched.sh`
- `scripts/test/m3-verify-t72-clean-builds.py`

All T69/T71 outputs remain untouched; T62/T67b/T70/T64-attempt4/T59/T52/T53/
T58 and canonical target sysroot/shlibs were not modified. T72 is not a full
M3 clean closure.

## 7. Lead correction note (2026-12-28, after T70/T71/T72)

- The T69 `base-files` x86-64 `/usr/bin/locale-check` defect was **already fixed in T70 attempt 4** via the clean `base-files` (`2c0136...`); T72's §5.3 item 7 wording about that defect is stale in that respect. T72 did not modify attempt 4, T62/T67b originals, or T69/T71 outputs. T72's provenance audit and zlib clean rebuild remain independent build-host M3 evidence; no T72 clean package was adopted into T62/T67b/T70/attempt4.
