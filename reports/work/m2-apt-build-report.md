# M2 apt build report — apt built, gpgv built after libksba staging

(2026-12-27; initial report 17:40, gpgv addendum 17:55 Asia/Shanghai)

- Analyst: `m2-apt-analysis`
- Baseline reports: `reports/work/m2-apt-dependency-report.md`,
  `reports/work/m2-apt-prereqs-report.md`
- Scope: build `apt 2.8.4ubuntu0.1` with the lead-provided cross CMake patch; attempt
  a minimal `gpgv` package from `gnupg2 2.4.4-2ubuntu17.7`; report exact missing
  sysroot pieces; then build/verify gpgv after lead staging (addendum, section 7).
- **Constraints honored:** no writes to the shared
  `data/processed/w3-build/target-sysroot/` or
  `reports/work/toolchain-cross-bin/target-shlibs.local`; no host package installs;
  no SSH/BMC; no git add/commit/reset; no gcc-14 build. Results below are from builds
  run with `JOBS=2` while the concurrent gcc-14 build was active.
- Snapshots: initial shared-state checks 2026-12-27 17:38 +08:00; gpgv follow-up
  after lead staging, builds and verification 17:44–17:55 +08:00.

## 0. Results at a glance

- **`apt 2.8.4ubuntu0.1` build: SUCCESS** (second attempt, after a local shlibs
  workaround; both build logs rc=0). Four loong64 debs produced:
  - `data/processed/w3-build/apt/apt_2.8.4ubuntu0.1_loong64.deb`
  - `data/processed/w3-build/apt/libapt-pkg6.0t64_2.8.4ubuntu0.1_loong64.deb`
  - `data/processed/w3-build/apt/apt-utils_2.8.4ubuntu0.1_loong64.deb`
  - `data/processed/w3-build/apt/libapt-pkg-dev_2.8.4ubuntu0.1_loong64.deb`
- **`gpgv` build: SUCCESS — completed in the addendum after lead staged `libksba8` +
  `libksba-dev` and added the shared shlibs entries.** Artifact:
  `data/processed/w3-build/gnupg2/gpgv_2.4.4-2ubuntu17.7_loong64.deb` (plus
  `gpgv-dbgsym_2.4.4-2ubuntu17.7_loong64.ddeb`); `gpgv --version` verified under
  qemu-user. The original blocked attempt is retained in section 2; see **section 7
  (addendum)** for the final build/verification, the additional gpgv-only control
  patch, and evidence.
- **Important apt metadata fix:** the first apt build generated compiler-runtime
  Depends as `libgcc-s1-loong64-cross (>= 3.0)` and `libstdc++6:loong64` (wrong for the
  final native closure) because the shared `target-shlibs.local` lacks compiler-runtime
  mappings. I rebuilt using an apt-source-local `debian/shlibs.local` workaround, so the
  **current artifacts have the desired native** `libgcc-s1 (>= 3.3.1)` and
  `libstdc++6 (>= 13.1)` Depends. Lead has since added those two entries (plus
  `libksba 8 libksba8 (>= 1.6.6)`) to the shared `target-shlibs.local` and verified the
  apt artifacts (17:40); the apt-local file remains in the apt build source tree.
- **No shared sysroot/shlibs edits by this task.** Lead later staged `libksba8` +
  `libksba-dev` into the shared sysroot (+2 packages/11 files/0 conflicts) and added
  the compiler-runtime + `libksba` shlibs entries. Native
  `libgcc-s1`/`libstdc++6` were still absent from the shared sysroot as of 17:55
  (pending gcc-14).
- **apt cannot be installed yet.** It still depends on native `libgcc-s1`/`libstdc++6`
  (pending gcc-14); `gpgv` is now built (addendum). `ubuntu-keyring` (built earlier),
  `libgnutls30t64` (shared-deps artifacts exist), `libxxhash0` (other agent),
  `libdb5.3t64` (built earlier), and `libassuan0`/`libnpth0t64` (built earlier) are
  available from their owners/artifacts.

## 1. apt 2.8.4ubuntu0.1 build

### 1.1 Commands, logs, artifacts

```bash
cd /data/dsh/ubuntu-loongarch64

# unpack + apply the lead-provided CMake cross patch
dpkg-source -x data/raw/w3/apt/apt_2.8.4ubuntu0.1.dsc \
  data/processed/w3-build/apt/src > reports/work/m2-apt-unpack.log 2>&1
(cd data/processed/w3-build/apt/src && \
  patch -p1 < /data/dsh/ubuntu-loongarch64/patches/apt/0001-cross-cmake-bootstrap.patch)

# first build (kept for evidence; produced cross-runtime compiler deps)
PATH="$PWD/data/processed/m2-tools/triehash/usr/bin:$PWD/data/processed/m2-tools/cross-bin:$PATH" \
  W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-apt-build.log W3_JOBS=2 \
  scripts/bootstrap/build-w3-simple.sh apt:2.8.4ubuntu0.1

# compiler-runtime shlibs workaround for the rebuild (NOT shared target-shlibs.local)
cp reports/work/apt-gcc-runtime-shlibs.local reports/work/apt-build-debian-shlibs.local
grep -v '^#' reports/work/apt-gcc-runtime-shlibs.local | sed '/^$/d' \
  > data/processed/w3-build/apt/src/debian/shlibs.local

# second/final build
PATH="$PWD/data/processed/m2-tools/triehash/usr/bin:$PWD/data/processed/m2-tools/cross-bin:$PATH" \
  W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-apt-build2.log W3_JOBS=2 \
  scripts/bootstrap/build-w3-simple.sh apt:2.8.4ubuntu0.1
```

- Build script reports: both logs end `===== EXIT apt rc=0 =====`; script exit status 0.
- `W3_ARCH_ONLY=1` -> `-B`; default profiles `nocheck nodoc`; seccomp disabled by the
  lead's patch.
- Logs: `reports/work/m2-apt-unpack.log`, `reports/work/m2-apt-build.log` (first),
  `reports/work/m2-apt-build2.log` (final).
- Artifacts (final, in `data/processed/w3-build/apt/`):

  | File | Size |
  |---|---:|
  | `apt_2.8.4ubuntu0.1_loong64.deb` | 757,128 |
  | `libapt-pkg6.0t64_2.8.4ubuntu0.1_loong64.deb` | 1,017,928 |
  | `apt-utils_2.8.4ubuntu0.1_loong64.deb` | 226,426 |
  | `libapt-pkg-dev_2.8.4ubuntu0.1_loong64.deb` | 118,536 |

- The apt build source tree remains patched at
  `data/processed/w3-build/apt/src/debian/rules`; `debian/shlibs.local` is also present
  there (local workaround, not part of the shared sysroot or the lead's patch).

### 1.2 Verification: Architecture, Depends, Shlibs, contents

All four packages report **`Architecture: loong64`** and version `2.8.4ubuntu0.1`.
Final generated metadata (after the local shlibs workaround):

**apt**

```text
Depends: base-passwd (>= 3.6.1) | adduser, gpgv,
 libapt-pkg6.0t64 (>= 2.8.4ubuntu0.1), ubuntu-keyring,
 libc6 (>= 2.39), libgcc-s1 (>= 3.3.1),
 libgnutls30t64 (>= 3.7.0-0), libstdc++6 (>= 13.1),
 libsystemd0 (>= 255.4)
Provides: apt-transport-https (= 2.8.4ubuntu0.1)
Recommends: ca-certificates
```

**libapt-pkg6.0t64**

```text
Depends: libbz2-1.0 (>= 1.0.8), libc6 (>= 2.39),
 libgcc-s1 (>= 3.3.1), libgcrypt20 (>= 1.10.3),
 liblz4-1 (>= 1.9.4), liblzma5 (>= 5.1.1alpha+20120614),
 libstdc++6 (>= 13.1), libsystemd0 (>= 255.4),
 libudev1 (>= 255.4), libxxhash0 (>= 0.8.2),
 libzstd1 (>= 1.5.5), zlib1g (>= 1:1.2.3.3.dfsg-1)
Provides: libapt-pkg (= 2.8.4ubuntu0.1), libapt-pkg6.0 (= 2.8.4ubuntu0.1)
```

**apt-utils**

```text
Depends: apt (= 2.8.4ubuntu0.1), libapt-pkg6.0t64 (>= 2.8.4ubuntu0.1),
 libc6 (>= 2.39), libdb5.3t64, libgcc-s1 (>= 3.3.1),
 libstdc++6 (>= 13.1)
```

**libapt-pkg-dev**

```text
Depends: libapt-pkg (= 2.8.4ubuntu0.1)
```

Generated shlibs metadata from the control archive:

- `libapt-pkg6.0t64`: `libapt-pkg 6.0 libapt-pkg6.0t64 (>= 2.8.4ubuntu0.1)`
  (triggers: `activate-noawait ldconfig`).
- `apt`: `libapt-private 0.0 apt (>= 2.8.4ubuntu0.1)`.

Content checks:

- `apt` contains `/usr/bin/apt`, `apt-get`, `apt-cache`, `apt-config`, `apt-key`,
  the `/etc/apt` config tree, and `libapt-private.so.0.0` + `.so.0.0.0` symlink.
- `apt-utils` contains `/usr/bin/apt-ftparchive`, `apt-extracttemplates`,
  `apt-sortpkgs`.
- `libapt-pkg6.0t64` contains `/usr/lib/loongarch64-linux-gnu/libapt-pkg.so.6.0.0`
  and its `.so.6.0` symlink.
- `NEEDED` libraries verified by `readelf -d` on extracted binaries:
  - `apt`: `libapt-private.so.0.0`, `libapt-pkg.so.6.0`, `libstdc++.so.6`,
    `libgcc_s.so.1`, `libc.so.6`, `ld-linux-loongarch-lp64d.so.1` (the package's
    other helper binaries/methods add GnuTLS/systemd/etc. to `shlibs:Depends`).
  - `libapt-pkg.so.6.0.0`: `libz`, `libbz2`, `liblzma`, `liblz4`, `libzstd`,
    `libudev`, `libsystemd`, `libgcrypt`, `libxxhash`, `libstdc++`, `libm`,
    `libgcc_s`, `libc`.
  - `apt-ftparchive`: includes `libdb-5.3.so`, `libapt-pkg`, `libapt-private`,
    `libstdc++`, `libm`, `libgcc_s`, `libc`.
  - No `libseccomp` NEEDED in the checked binaries; apt's Depends does not contain
    `libseccomp2`, matching the explicit seccomp disable.

CMake/configure evidence (from `m2-apt-build2.log`):

- `-DCMAKE_DISABLE_FIND_PACKAGE_SECCOMP=TRUE` was passed, and the configured command
  used `CMAKE_FIND_ROOT_PATH=.../target-sysroot`, the workspace
  `loongarch64-linux-gnu-pkg-config`, and `-DWITH_DOC=OFF -DWITH_TESTS=OFF`.
- Found target libs: `Found Berkeley: .../target-sysroot/usr/include`,
  `Found GnuTLS: .../target-sysroot/usr/lib/loongarch64-linux-gnu/libgnutls.so
  (3.8.3)`, `Found ZSTD`, `Found Udev`, `Found Systemd`, `Found XXHASH`.
- Build warnings: **10 `#MISSING` symbol lines** from
  `libapt-pkg6.0t64.symbols` (C++ symbols not present/different with this toolchain);
  non-fatal because apt's rules set `DPKG_GENSYMBOLS_CHECK_LEVEL=0`. Also
  `dpkg-gencontrol` warning `${perl:Depends}` unused. Neither failed the build; record
  as M3 clean-build/symbols cleanup items.

### 1.3 Compiler-runtime dependency problem and exact shlibs additions

First build (with only the lead's patch) produced:

```text
apt: ... libgcc-s1-loong64-cross (>= 3.0), ... libstdc++6:loong64 ...
libapt-pkg6.0t64: ... libgcc-s1-loong64-cross (>= 3.0), ... libstdc++6:loong64 ...
apt-utils: ... libgcc-s1-loong64-cross (>= 3.0), ... libstdc++6:loong64 ...
```

Cause: the host dpkg database contains the cross compiler-runtime packages, whose
symbols/shlibs claim the sonames (`libgcc-s1-loong64-cross.symbols` maps
`libgcc_s.so.1` to `libgcc-s1-loong64-cross`; `libstdc++6-loong64-cross.shlibs` maps
`libstdc++ 6` to `libstdc++6:loong64`). `reports/work/toolchain-cross-bin/target-shlibs.local`
currently has **no** libgcc/libstdc++ entries, so those host cross packages won.

I tested local shlibs overrides with the repo's `dpkg-shlibdeps` wrapper against the
extracted `libapt-pkg.so.6.0.0`; with the two entries below it generated
`libgcc-s1 (>= 3.3.1)` and `libstdc++6 (>= 13.1)`. Candidate file (saved, not added
to the shared file):

`reports/work/apt-gcc-runtime-shlibs.local`:

```text
libgcc_s 1 libgcc-s1 (>= 3.3.1)
libstdc++ 6 libstdc++6 (>= 13.1)
```

I then added those two lines as an **apt-source-local** `debian/shlibs.local` and
rebuilt; the final `.deb` metadata above has the native package names. The shared
`target-shlibs.local` was **not modified** and still lacks these entries as of 17:38.
To make clean future apt builds produce the same metadata without relying on the
apt-local file, add exactly those two entries to the shared
`target-shlibs.local` (or fold `debian/shlibs.local` into the apt patch/build
procedure). The apt-local copy used for this build is also saved at
`reports/work/apt-build-debian-shlibs.local`.

Other generated version floors differ slightly from the amd64 Ubuntu index but are
satisfied by the project's built target libs (e.g. `libc6 (>= 2.39)` vs index
`>= 2.38`; `libgnutls30t64 (>= 3.7.0-0)` vs index `>= 3.8.1`; `libsystemd0 (>= 255.4)`,
`libgcrypt20 (>= 1.10.3)`, etc.). These are shlibs-derived metadata drifts to record
if exact control parity is required later.

### 1.4 Runtime closure state after the apt build

- Available now: `ubuntu-keyring 2023.11.28.1` (built earlier), `libassuan0`/`libnpth0t64`
  and `libdb5.3t64` (built earlier and staged by lead), `libdb5.3t64` for `apt-utils`;
  `libxxhash0` (built by the concurrent work); `libgnutls30t64` and `libgnutls28-dev`
  (gnutls28 artifacts now exist under `data/processed/w3-build/gnutls28/` from the
  shared-deps work — confirm staging/ownership with that agent).
- Still missing for a clean apt install/run:
  - **`gpgv`** — blocked in section 2 (apt hard Depends).
  - **native `libgcc-s1` and `libstdc++6`** — pending gcc-14; apt's final metadata now
    correctly requires them (the current artifacts cannot be installed without them).
  - `gcc-14-base` (gcc-14 dependency closure), and `libcc1-0` for the compiler package
    closure (not an apt runtime dep).
- The apt artifacts were not installed and no VM/dpkg test was run; x86 apt install
  tests remain forbidden. `apt` also hard-depends on `ubuntu-keyring` and `gpgv`, and
  uses `libgnutls30t64`/`libsystemd0` etc. per metadata above.

## 2. Minimal gpgv / gnupg2 2.4.4-2ubuntu17.7 bootstrap (initial blocked attempt)

> **Status: RESOLVED — see the addendum in section 7 for the successful build,
> additional packaging patch, and qemu-user verification.** This section records the
> initial attempt before the lead staged libksba.

### 2.1 Patch, helpers, and build attempt

- Minimal rules patch: **`reports/work/gnupg2-gpgv-minimal.patch`** (114 diff lines).
  Applied to the unpacked
  `data/processed/w3-build/gnupg2/src/debian/rules` (source `3.0 (quilt)` with Ubuntu
  patches applied). It:
  - sets `DH_OPTIONS=-pgpgv` intending to build/package only `gpgv` (this alone does
    **not** restrict `dh` for the arch sequence; see addendum);
  - configures in the normal `build` dir with disabled components:
    `gpgtar gpgsm scdaemon dirmngr doc tofu exec ldap gnutls sqlite libdns keyboxd
    wks-tools` plus `--disable-tests`, `--enable-large-secmem`,
    `--libexecdir=/usr/lib/gnupg`; **bzip2 is intentionally kept** (normal gpgv links
    libbz2);
  - skips udeb/static/win32 variants, man page installation, and tests;
  - installs only `build/g10/gpgv` into `debian/tmp/usr/bin/gpgv` for the package.
- Workspace helper created: **`data/processed/m2-tools/cross-bin/npth-config`**.
  Reason: the target `libnpth0-dev` ships no `libnpth.pc`; gnupg's `m4/npth.m4`
  falls back to `npth-config`. The target sysroot has `/usr/bin/npth-config` (from
  `libnpth0-dev`), but it is not on `PATH`; the wrapper executes it and prefixes
  `/usr/` paths with `$TARGET_SYSROOT`. (No sysroot addition needed for npth.)
- `gpgrt-config` from `reports/work/toolchain-cross-bin` worked for the other
  libraries: configure reported `GPG Error >= 1.46 ... yes (1.47)`,
  `LIBGCRYPT >= 1.9.1 ... yes (1.10.3)`, `LIBASSUAN >= 2.5.0 ... yes (2.5.6)`,
  and `NPTH >= 1.2 ... yes (1.6-unknown)` through the wrapper.
- Build command attempted:

  ```bash
  PATH="$PWD/data/processed/m2-tools/cross-bin:$PWD/data/processed/m2-tools/triehash/usr/bin:$PATH" \
    W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-gnupg2-build.log W3_JOBS=2 \
    scripts/bootstrap/build-w3-simple.sh gnupg2:2.4.4-2ubuntu17.7
  ```

- Result: **configure failed, exit 1**; log `reports/work/m2-gnupg2-build.log` ends
  `===== EXIT gnupg2 rc=2 =====`. The decisive error
  (`data/processed/w3-build/gnupg2/src/build/config.log`, near line 17692):

  ```text
  configure:17620: error: ***
  *** You need libksba to build this program.
  *** This library is for example available at
  ***   https://gnupg.org/ftp/gcrypt/libksba/
  *** (at least version 1.6.3 using API 1 is required).
  configure:17692: error:
  *** Required libraries not found. Please consult the above messages
  *** and install them before running configure again.
  ```

  `configure.ac` calls `AM_PATH_KSBA` unconditionally and then sets `die=yes` when
  `have_ksba=no`, independent of `--disable-gpgsm`/`--disable-dirmngr`. `common/
  Makefile.am` also lists `ksba-io-support.c` unconditionally, so merely disabling
  components does not remove the build-time ksba requirement. **No gpgv .deb was
  produced; `gpgv --version` could not be verified.**

### 2.2 Exact sysroot addition needed to unblock gpgv

- Needed target packages (source **`libksba 1.6.6-1build1`**, noble main):
  - `libksba8_1.6.6-1build1_loong64.deb` (`Depends: libc6 (>= 2.39),
    libgpg-error0 (>= 1.47)`; provides `libksba.so.8`, `libksba.so.8.14.6`).
  - `libksba-dev_1.6.6-1build1_loong64.deb` (`Depends: libksba8 (= 1.6.6-1build1)`;
    provides `usr/include/ksba.h`, `usr/lib/loongarch64-linux-gnu/libksba.so`,
    `usr/lib/loongarch64-linux-gnu/pkgconfig/ksba.pc`).
- I fetched and built these (logs `reports/work/m2-libksba-fetch.log`,
  `reports/work/m2-libksba-build.log`, command
  `W3_ARCH_ONLY=1 W3_LOG=... W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh libksba:1.6.6-1build1`;
  log ends `===== EXIT libksba rc=0 =====`). Artifacts:
  - `data/processed/w3-build/libksba/libksba8_1.6.6-1build1_loong64.deb`
  - `data/processed/w3-build/libksba/libksba-dev_1.6.6-1build1_loong64.deb`
  **They were not staged** (per instruction), so shared sysroot still lacks
  `usr/include/ksba.h`, `libksba.so.8`, etc. as of 17:38.
- After staging those two debs, gnupg's `AM_PATH_KSBA` should use
  `gpgrt-config ksba` via the new `ksba.pc` (the package does **not** ship a
  `ksba-config` binary, but `m4/ksba.m4` prefers `gpgrt-config` and the wrapper
  already searches the target sysroot pkgconfig path). No other target dev package
  was reported missing; the earlier configure checks passed for gpg-error, libgcrypt,
  libassuan, and npth; libusb is optional because `--disable-scdaemon` is set.
- Optional shared shlibs entry (only if the eventual gpgv package links libksba; the
  Ubuntu gpgv Depends normally does not): the host `libksba8` shlibs line is
  `libksba 8 libksba8 (>= 1.6.6)`; add such a mapping to `target-shlibs.local` only
  if needed after building and checking `dpkg-shlibdeps`. I did not add it.
- Rerun command once the lead stages libksba (source tree already has the minimal
  patch; `build-w3-simple.sh` will reuse it). Without staging, configure will repeat
  the same failure:

  ```bash
  PATH="$PWD/data/processed/m2-tools/cross-bin:$PWD/data/processed/m2-tools/triehash/usr/bin:$PATH" \
    W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-gnupg2-build.log W3_JOBS=2 \
    scripts/bootstrap/build-w3-simple.sh gnupg2:2.4.4-2ubuntu17.7
  ```

  Expected artifact: `data/processed/w3-build/gnupg2/gpgv_2.4.4-2ubuntu17.7_loong64.deb`.
  Then verify `gpgv --version` (qemu-user with the target sysroot/cross runtime) and
  `dpkg-deb -f ...` Depends; expected runtime deps from configuration (bzip2/zlib
  kept, gnutls/ldap/sqlite disabled) should be around `libassuan0`, `libbz2-1.0`,
  `libc6`, `libgcrypt20`, `libgpg-error0`, `libnpth0t64`, `zlib1g`; no libksba8
  expected in gpgv's Depends.

## 3. gcc-14 status (not started by this task)

- I did not start or modify the gcc-14 build. A concurrent gcc-14 build was still
  running during this work (observed `gcc-14/src/build-jit` at 17:38); ownership is
  outside this task.
- Native `libgcc-s1`, `libstdc++6`, `libcc1-0`, and `gcc-14-base` are still absent from
  the shared target sysroot; apt's Depends now correctly names native
  `libgcc-s1`/`libstdc++6`. A clean apt install remains blocked on those runtime
  packages and on gpgv. See the baseline report section 4 for the full gcc-14 plan.

## 4. Shared-state and constraints

- This task issued **no writes** to `data/processed/w3-build/target-sysroot/` or
  `reports/work/toolchain-cross-bin/target-shlibs.local`. The shared sysroot still
  lacks `ksba.h`, `libksba.so.8`, `libgcc_s.so.1`, and `libstdc++.so.6` as of 17:38;
  `target-shlibs.local` still lacks compiler-runtime mappings as of 17:38 (lead-owned).
- Workspace changes made by this task: apt and gnupg2 source build trees under
  `data/processed/w3-build/{apt,gnupg2}/` (including apt's local `debian/shlibs.local`);
  `data/processed/m2-tools/cross-bin/npth-config`; libksba source/build under
  `data/raw/w3/libksba` and `data/processed/w3-build/libksba`; reports/logs listed
  in section 5. No git add/commit/reset.
- Observed concurrent state: gnutls28 artifacts (`libgnutls30t64`, `libgnutls28-dev`,
  etc.) appeared under `data/processed/w3-build/gnutls28/` from the shared-deps work;
  target-sysroot gained gnutls/xxhash dev files during earlier sessions (not from this
  task). `git status` shows other agents' modifications to shared reports/shlibs; do
  not attribute them to this report.

## 5. Evidence index

- `reports/work/m2-apt-unpack.log` — apt source unpack
- `reports/work/m2-apt-build.log` — first apt build (with wrong compiler-runtime deps)
- `reports/work/m2-apt-build2.log` — final apt build (native compiler-runtime deps)
- `reports/work/apt-gcc-runtime-shlibs.local` — candidate shared shlibs entries
- `reports/work/apt-build-debian-shlibs.local` — apt-local `debian/shlibs.local` copy used
- `reports/work/m2-gnupg2-unpack.log` — gnupg2 source unpack/Ubuntu patches
- `reports/work/gnupg2-gpgv-minimal.patch` — minimal gpgv-only rules patch
- `reports/work/m2-gnupg2-build.log` — final successful gpgv build (rc=0)
- `reports/work/m2-gnupg2-build-attempt1-libksba-missing.log` — initial failed configure (missing libksba)
- `reports/work/m2-gnupg2-build-attempt2-dh-install-all-packages.log` — post-staging packaging failure at dh_install before the control patch
- `reports/work/gnupg2-gpgv-minimal-control.patch` — second minimal packaging patch restricting `debian/control` to `gpgv`
- `reports/work/m2-gpgv-verify.log` — gpgv metadata/contents/NEEDED/qemu-user version verification
- `data/processed/m2-tools/cross-bin/npth-config` — workspace npth-config shim
- `reports/work/m2-libksba-fetch.log` — libksba source fetch
- `reports/work/m2-libksba-build.log` — libksba build (rc=0; not staged)
- Artifacts:
  - `data/processed/w3-build/apt/{apt,libapt-pkg6.0t64,apt-utils,libapt-pkg-dev}_2.8.4ubuntu0.1_loong64.deb`
  - `data/processed/w3-build/libksba/{libksba8,libksba-dev}_1.6.6-1build1_loong64.deb`
  - `data/processed/w3-build/gnupg2/gpgv_2.4.4-2ubuntu17.7_loong64.deb`
  - `data/processed/w3-build/gnupg2/gpgv-dbgsym_2.4.4-2ubuntu17.7_loong64.ddeb`
  - `data/processed/w3-build/gnupg2/gnupg2_2.4.4-2ubuntu17.7_loong64.{buildinfo,changes}`

## 6. Next actions for lead

1. **DONE (lead + addendum):** libksba8 + libksba-dev were staged by lead; gpgv is
   built and verified. The shared shlibs mapping `libksba 8 libksba8 (>= 1.6.6)` was
   added as requested, but gpgv does not link/depend on libksba.
2. **DONE (lead):** compiler-runtime mappings were added to shared
   `target-shlibs.local`; the apt artifacts remain as lead-verified (no apt rebuild by
   this task).
3. **Stage gcc-14 native runtime** when its build completes: `libgcc-s1`,
   `libstdc++6`, `gcc-14-base` (and `libcc1-0` for compiler closure). Rebuild apt if
   needed after staging/any shlibs updates; no apt install should be attempted before
   the runtime closure is present.
4. **DONE:** gpgv is built and `gpgv --version` verified under qemu-user. Remaining:
   stage native gcc-14 runtime (`libgcc-s1`, `libstdc++6`, `gcc-14-base`), then do the
   VM-only apt/dpkg closure test. Do not use `--force-depends`; do not install target
   packages on the x86 host.

## 7. Addendum 2026-12-27 17:55 — gpgv completed after lead staging

Lead staged `libksba8` + `libksba-dev` into the shared target sysroot (+2 packages/11
files/0 conflicts; log `reports/work/m2-apt-libksba-sysroot-additions.log`) and added
these shared `target-shlibs.local` entries:

```text
libgcc_s 1 libgcc-s1 (>= 3.3.1)
libstdc++ 6 libstdc++6 (>= 13.1)
libksba 8 libksba8 (>= 1.6.6)
```

I verified `target-sysroot/usr/include/ksba.h`, `libksba.so.8`, `libksba.pc`, and all
three shlibs lines before rebuilding. No shared sysroot or shlibs edits were made by
this task.

### 7.1 Build history and additional packaging patch

1. **Post-staging attempt 1 (configure/build passed, packaging failed):** configure
   now reported `Use gpgrt-config as ksba-config`, `KSBA >= 1.6.3 ... yes (1.6.6)`,
   `KSBA API version ... okay`; compilation and linking of `gpgv` completed. Packaging
   then failed at `dh_install` because it processed every binary package
   (`gpgconf`, `gpg-agent`, `dirmngr`, `gnupg-utils`, etc.).
   - Root cause: for the `binary-arch` sequence `dh` adds its own `-a` after parsing
     `DH_OPTIONS`, so `DH_OPTIONS=-pgpgv` alone cannot restrict packaging.
   - Preserved failed log:
     `reports/work/m2-gnupg2-build-attempt2-dh-install-all-packages.log`; no deb from
     this attempt.
   - The original pre-staging configure failure is preserved separately as
     `reports/work/m2-gnupg2-build-attempt1-libksba-missing.log`.
2. **Fix:** generated and applied
   **`reports/work/gnupg2-gpgv-minimal-control.patch`** (446-line deletion patch),
   which retains only the `Source:` stanza and the `Package: gpgv` stanza in
   `debian/control` (removing gpgconf, gnupg-agent, scdaemon, gpgsm, gpg, gnupg,
   gnupg2, dirmngr, keyboxd, gpgv-udeb, gpgv-static, gpgv-win32, gnupg-l10n,
   gnupg-utils, etc.). `dh_listpackages` then returned only `gpgv`. This second
   packaging patch is required along with
   `reports/work/gnupg2-gpgv-minimal.patch` for reproducible gpgv-only packaging.
3. **Final build:** reran the requested command, `JOBS=2`, `W3_ARCH_ONLY=1`:

   ```bash
   PATH="$PWD/data/processed/m2-tools/cross-bin:$PWD/data/processed/m2-tools/triehash/usr/bin:$PATH" \
     W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-gnupg2-build.log W3_JOBS=2 \
     scripts/bootstrap/build-w3-simple.sh gnupg2:2.4.4-2ubuntu17.7
   ```

   Result: `===== EXIT gnupg2 rc=0 =====`; log
   `reports/work/m2-gnupg2-build.log`. No `dh_install` errors/warnings in the final
   build.

### 7.2 Artifacts

- **`data/processed/w3-build/gnupg2/gpgv_2.4.4-2ubuntu17.7_loong64.deb`** (259,630 bytes)
- `data/processed/w3-build/gnupg2/gpgv-dbgsym_2.4.4-2ubuntu17.7_loong64.ddeb` (678,870 bytes)
- `data/processed/w3-build/gnupg2/gnupg2_2.4.4-2ubuntu17.7_loong64.buildinfo`
- `data/processed/w3-build/gnupg2/gnupg2_2.4.4-2ubuntu17.7_loong64.changes`

### 7.3 Verification (full log: `reports/work/m2-gpgv-verify.log`)

- `dpkg-deb -f`:

  ```text
  Package: gpgv
  Version: 2.4.4-2ubuntu17.7
  Architecture: loong64
  Depends: libassuan0 (>= 2.5.6), libbz2-1.0 (>= 1.0.8), libc6 (>= 2.39),
   libgcrypt20 (>= 1.10.3), libgpg-error0 (>= 1.47), libnpth0t64 (>= 1.6),
   zlib1g (>= 1:1.2.3.3.dfsg-1)
  Breaks: python-debian (<< 0.1.29)
  Suggests: gnupg
  Multi-Arch: foreign
  ```

  The package set matches the Ubuntu amd64 index for `gpgv 2.4.4-2ubuntu17.7`; the
  version floors are higher because they come from the project's target shlibs
  (`libassuan0 >= 2.5.6` vs index `>= 2.5.0`, `libc6 >= 2.39` vs `>= 2.38`,
  `libgcrypt20 >= 1.10.3` vs `>= 1.10.0`, `libgpg-error0 >= 1.47` vs `>= 1.46`,
  `libnpth0t64 >= 1.6` vs `>= 0.90`, `libbz2-1.0 >= 1.0.8`, `zlib1g` from target
  shlibs). All are satisfied by the built target libraries.
- **shlibs:** the control archive contains only `control` and `md5sums`; there is no
  `shlibs` file (normal for a non-library executable package such as gpgv).
- **Contents:** `/usr/bin/gpgv` (547,776 bytes) plus docs
  (`changelog.Debian.gz`, `NEWS.Debian.gz`, `copyright`); no man page (docs/man
  disabled by the minimal rules patch).
- **NEEDED:** `libz.so.1`, `libbz2.so.1.0`, `libgcrypt.so.20`, `libassuan.so.0`,
  `libnpth.so.0`, `libgpg-error.so.0`, `libc.so.6`,
  `ld-linux-loongarch-lp64d.so.1`. No libksba, libgcc_s, libstdc++, or cross-runtime
  library is linked.
- **`gpgv --version` under qemu-user** (rc=0):

  ```text
  qemu-loongarch64-static \
    "$S/usr/lib/loongarch64-linux-gnu/ld-linux-loongarch-lp64d.so.1" \
    --library-path "$S/usr/lib/loongarch64-linux-gnu" \
    /tmp/m2-gpgv-x/usr/bin/gpgv --version
  gpgv (GnuPG) 2.4.4
  libgcrypt 1.10.3
  Copyright (C) 2024 g10 Code GmbH
  License GNU GPL-3.0-or-later <https://gnu.org/licenses/gpl.html>
  This is free software: you are free to change and redistribute it.
  There is NO WARRANTY, to the extent permitted by law.
  ```

  `S` is `data/processed/w3-build/target-sysroot`; the binary was extracted from the
  final `.deb` with `dpkg-deb -x`. Direct
  `qemu-loongarch64-static -L "$S" ...` fails only because the assembled target
  sysroot has no `/lib64/ld-linux-loongarch-lp64d.so.1` symlink; running the target
  loader explicitly with `--library-path` (as above) works and exits 0.

### 7.4 Closure / remaining work

- All eight runtime libraries named by gpgv are present in the target sysroot; gpgv
  adds no libksba/libgcc/libstdc++ runtime dependency. `gpgv` now satisfies apt's hard
  `gpgv` dependency (apt artifacts were verified by lead and were not rebuilt here;
  no apt rebuild was needed).
- Still pending for a clean apt install: native gcc-14 runtime (`libgcc-s1`,
  `libstdc++6`, `gcc-14-base`); then run the VM-only apt/dpkg closure test.
- No shared target-sysroot/shlibs edits, no host package installs, no SSH/BMC, and no
  git commits by this task. `JOBS=2` was used while gcc-14, chrony/live, and GRUB
  agents were active.
