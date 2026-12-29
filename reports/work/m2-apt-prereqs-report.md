# M2 apt prerequisites — execution addendum (2026-12-27 17:15 Asia/Shanghai)

- Analyst: `m2-apt-analysis`
- Baseline analysis: `reports/work/m2-apt-dependency-report.md` (written earlier this
  session).
- Scope: execute the non-sysroot apt prerequisites requested by lead.
- Constraints honored: **no writes to `data/processed/w3-build/target-sysroot/`, no
  writes to `reports/work/toolchain-cross-bin/target-shlibs.local`, no host package
  installs, no SSH/BMC, no git add/commit/reset, no apt build, no gcc-14 build.**
- Snapshot time for shared-state checks: 2026-12-27 17:14 +08:00.
- **Update 2026-12-27 17:40:** follow-up execution report
  `reports/work/m2-apt-build-report.md`: apt 2.8.4ubuntu0.1 was built successfully
  after the lead staged the dev libs (with a compiler-runtime shlibs workaround);
  gpgv is blocked on target `libksba` (libksba8/libksba-dev built, not staged);
  shared sysroot/shlibs were not modified by that task.
- **Update 2026-12-27 17:55:** lead staged libksba8/libksba-dev; gpgv
  `2.4.4-2ubuntu17.7` was then built and `gpgv --version` verified under qemu-user
  (see section 7 of `reports/work/m2-apt-build-report.md`; additional gpgv-only control
  patch `reports/work/gnupg2-gpgv-minimal-control.patch`). apt was not rebuilt.

## 0. Result summary

- **triehash**: workspace-local copy prepared from fetched source at
  `data/processed/m2-tools/triehash/usr/bin/triehash`, syntax-verified and
  functionally verified against apt's own `tagfile-keys.list`; not installed on the host.
- **All five requested source builds succeeded** (every build log ends in
  `===== EXIT ... rc=0 =====`; the build script exit status was 0):
  `ubuntu-keyring 2023.11.28.1`, `libassuan 2.5.6-1build1`, `npth 1.6-3.1build1`,
  `db5.3 5.3.28+dfsg2-7` (Tcl disabled via profile), `db-defaults 5.3.21ubuntu2`.
- **CMake patch draft**: `reports/work/apt-cross-patch.diff` applies cleanly to
  apt 2.8.4ubuntu0.1 `debian/rules`; covers target-sysroot re-rooting, the workspace
  pkg-config wrapper, and the seccomp decision (disabled by default); verified with
  `patch --dry-run` and `make -n`; **apt was not built**.
- **gcc-14 was not built** (per instruction). Exact requirement and plan are recorded
  in section 5.
- **No build failed.** Non-fatal warnings observed: ubuntu-keyring `udeb` omitted from
  the `-b` build; npth `dh_missing` warning for unpackaged `libnpth.la`; source-dsc
  signature-verification warnings from dpkg-source; cross-architecture dpkg-architecture
  warning during early configure. None affected the requested `.deb` artifacts.
- **Shared sysroot was not modified by this task.** Concurrent work by another agent
  (likely `m2-deps-build`) visibly changed it during this session: `xxhash` dev files
  and `gnutls` dev files are now present, and `target-shlibs.local` contains
  libxxhash/libgnutls entries. Those are not from this task. Snapshot details and
  remaining gaps are in section 3.

## 1. Workspace-local triehash

The fetched `triehash 0.3-3` source tarball contains the Perl script
`triehash-0.3/triehash.pl`; Debian installs that script as `/usr/bin/triehash`. It was
extracted as a workspace-local executable (no package build, no host installation):

```bash
cd /data/dsh/ubuntu-loongarch64
mkdir -p data/processed/m2-tools/triehash/usr/bin
tar -xzf data/raw/w3/triehash/triehash_0.3.orig.tar.gz \
  -O triehash-0.3/triehash.pl > data/processed/m2-tools/triehash/usr/bin/triehash
chmod 0755 data/processed/m2-tools/triehash/usr/bin/triehash
```

Verification evidence (`reports/work/m2-triehash-verify.log`):

- Script: `data/processed/m2-tools/triehash/usr/bin/triehash` (25,085 bytes, executable).
- SHA256: `b7c196a92160a3e9db04978f00403003e4239719ab1607f4a56a6789d49276f5`.
- `perl -c` -> syntax OK.
- Functional check: ran `triehash --ignore-case` against
  `apt-2.8.4ubuntu0.1/apt-pkg/tagfile-keys.list` with the same options apt's
  `apt-pkg/CMakeLists.txt` uses; exit status 0 and generated files:
  - `/tmp/m2-triehash-test/tagfile-keys.cc` (145,771 bytes)
  - `/tmp/m2-triehash-test/tagfile-keys.h` (1,915 bytes)

Use during the apt build: put `data/processed/m2-tools/triehash/usr/bin` on `PATH`
before running `build-w3-simple.sh` (the script prepends
`reports/work/toolchain-cross-bin` but preserves the caller's `PATH`). This is the
unconditional host-tool gap identified in the baseline report; apt's CMake
`find_program(TRIEHASH_EXECUTABLE NAMES triehash)` requires it at configure time.

## 2. Executed prerequisite builds

All commands were run from `/data/dsh/ubuntu-loongarch64` via
`scripts/bootstrap/build-w3-simple.sh` (which uses
`dpkg-buildpackage -a loong64 -d -b` by default and `-B` when `W3_ARCH_ONLY=1`).
The script unpacks sources under `data/processed/w3-build/<source>/src`, writes build
logs to the requested `W3_LOG`, and leaves `.deb` outputs in
`data/processed/w3-build/<source>/`. Logs are truncated at the start of each run.

| Step | Build command (exact) | Log | Result |
|---|---|---|---|
| triehash | extraction/verification commands in section 1 | `reports/work/m2-triehash-verify.log` | Ready; see section 1 |
| ubuntu-keyring | `W3_LOG=$PWD/reports/work/m2-ubuntu-keyring-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh ubuntu-keyring:2023.11.28.1` | `reports/work/m2-ubuntu-keyring-build.log` | rc=0; 5 arch-all debs |
| libassuan | `W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-libassuan-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh libassuan:2.5.6-1build1` | `reports/work/m2-libassuan-build.log` | rc=0; `libassuan0`, `libassuan-dev` |
| npth | `W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-npth-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh npth:1.6-3.1build1` | `reports/work/m2-npth-build.log` | rc=0; `libnpth0t64`, `libnpth0-dev` |
| db5.3 | `DEB_BUILD_PROFILES='nocheck nodoc pkg.db5.3.notcl' W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-db5.3-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh db5.3:5.3.28+dfsg2-7` | `reports/work/m2-db5.3-build.log` | rc=0; 6 arch debs, Tcl disabled |
| db-defaults | `W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-db-defaults-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh db-defaults:5.3.21ubuntu2` | `reports/work/m2-db-defaults-build.log` | rc=0; `libdb-dev`, `libdb++-dev` |

### 2.1 ubuntu-keyring 2023.11.28.1

- Command used the default `-b` (not arch-only) because the source builds only
  arch-all packages.
- **Architecture handling confirmed:** `dpkg-buildpackage -a loong64 -d -b` succeeded;
  every produced `.deb` is `Architecture: all`; the generated buildinfo/changes carry
  the `loong64` build stamp. The `ubuntu-keyring-udeb` was not built (dpkg-genchanges
  warning "package ubuntu-keyring-udeb in control file but not in files list"); it is
  not needed for apt.
- Artifacts (all in `data/processed/w3-build/ubuntu-keyring/`):
  - `ubuntu-keyring_2023.11.28.1_all.deb` (the package apt needs)
  - `ubuntu-cloud-keyring`, `ubuntu-dbgsym-keyring`, `ubuntu-cloudimage-keyring`,
    `ubuntu-oem-keyring` (same version, all `all`)
- Metadata of `ubuntu-keyring_2023.11.28.1_all.deb`: `Architecture: all`,
  `Multi-Arch: foreign`; **no `Depends`** (only Breaks/Replaces for old cloudimage
  keyring).
- `debian/rules` `binary: checkkeyrings` ran and passed: the log shows the GPG
  signature check using `/usr/share/keyrings/debian-keyring.gpg` and `OK` for all
  keyring fragments. This target is not skipped by `nocheck`; the host prerequisites
  (gnupg, debian-keyring) are present.
- Contents verified: includes `/etc/apt/trusted.gpg.d/ubuntu-keyring-2018-archive.gpg`,
  `/usr/share/keyrings/ubuntu-archive-keyring.gpg`, `ubuntu-archive-removed-keys.gpg`,
  and `ubuntu-master-keyring.gpg`.

### 2.2 libassuan 2.5.6-1build1

- Built with `W3_ARCH_ONLY=1` (skips the mingw Build-Depends-Indep parts). Target build
  dependencies needed: `libgpg-error-dev` (present in the target sysroot).
- Artifacts:
  - `data/processed/w3-build/libassuan/libassuan0_2.5.6-1build1_loong64.deb`
  - `data/processed/w3-build/libassuan/libassuan-dev_2.5.6-1build1_loong64.deb`
- Metadata:
  - `libassuan0`: `Depends: libc6 (>= 2.39), libgpg-error0 (>= 1.47)`,
    `Multi-Arch: same`.
  - `libassuan-dev`: `Depends: libassuan0 (= 2.5.6-1build1), libgpg-error-dev (>= 1.33)`.
- Generated version floors are stricter than the amd64 index (`libc6 (>= 2.38)`,
  `libgpg-error0 (>= 1.33)`) because the build used the project's target sysroot
  (libc6 2.39, libgpg-error 1.47). The project's built `libc6 2.39-0ubuntu8.14` and
  `libgpg-error0 1.47-3build2.1` satisfy these floors. No cross-runtime dependency name
  appears in these packages.
- The development package's symlink `libassuan.so -> libassuan.so.0.8.6` and the
  runtime `libassuan.so.0.8.6` live in separate packages; both need staging for a
  build environment (see section 3).

### 2.3 npth 1.6-3.1build1

- Built with `W3_ARCH_ONLY=1` (skips mingw indep).
- Artifacts:
  - `data/processed/w3-build/npth/libnpth0t64_1.6-3.1build1_loong64.deb`
  - `data/processed/w3-build/npth/libnpth0-dev_1.6-3.1build1_loong64.deb`
- Metadata:
  - `libnpth0t64`: `Depends: libc6 (>= 2.39)`, `Provides: libnpth0 (= 1.6-3.1build1)`,
    `Multi-Arch: same`.
  - `libnpth0-dev`: `Depends: libnpth0t64 (= 1.6-3.1build1)`,
    `Provides: libnpth-dev`.
- Non-fatal warning: `dh_missing: warning: usr/lib/loongarch64-linux-gnu/libnpth.la
  exists in debian/tmp but is not installed to anywhere` — a libtool archive intentionally
  not packaged; no runtime library is missing from the produced packages.
- The dev package contains the `libnpth.so` symlink; the actual `libnpth.so.0.1.2` is
  in `libnpth0t64`. Both need staging for gpgv's build environment.

### 2.4 db5.3 5.3.28+dfsg2-7

- Built with `-B` and build profile **`pkg.db5.3.notcl`** plus `nocheck nodoc`.
  The profile is important: it makes db5.3 configure `--disable-tcl` and skips
  `tcl`/`tcl-dev` and `tcltk-depends`. `nocheck` disables the C test suite.
- Artifacts (all under `data/processed/w3-build/db5.3/`):
  - `libdb5.3t64_5.3.28+dfsg2-7_loong64.deb`
  - `libdb5.3-dev_5.3.28+dfsg2-7_loong64.deb`
  - `libdb5.3++t64_5.3.28+dfsg2-7_loong64.deb`
  - `libdb5.3++-dev_5.3.28+dfsg2-7_loong64.deb`
  - `db5.3-util_5.3.28+dfsg2-7_loong64.deb`
  - `libdb5.3-dbg_5.3.28+dfsg2-7_loong64.deb`
- Metadata of the packages needed by apt:
  - `libdb5.3t64`: `Depends: libc6 (>= 2.39)`,
    `Provides: libdb5.3 (= 5.3.28+dfsg2-7)`, `Multi-Arch: same`.
  - `libdb5.3-dev`: `Depends: libdb5.3t64 (= 5.3.28+dfsg2-7)`.
  - `libdb5.3-dev` contains `/usr/include/db.h` and
    `usr/lib/loongarch64-linux-gnu/libdb.so -> libdb-5.3.so`; the actual
    `libdb-5.3.so` is in `libdb5.3t64`. This is exactly what apt's
    `FindBerkeley.cmake` (`find_path` for `db.h`, `find_library` for `db`) needs once
    both packages are in the target sysroot.
- **Not needed for apt, but generated with cross-runtime dependencies:**
  `libdb5.3++t64` has `Depends: libc6 (>= 2.39), libgcc-s1-loong64-cross (>= 3.0),
  libstdc++6:loong64, libdb5.3t64 (= ...)`. The C++ package therefore references the
  cross runtime name and a native-architecture `libstdc++6` qualifier; it is **not**
  part of the apt closure and should not be staged unless/ until the gcc-14 native
  runtime is available and the C++ DB library is actually wanted. `libdb5.3++-dev`
  depends on it.
- The built `db5.3` package set has no `db5.3-doc` (arch-all skipped by `-B`).

### 2.5 db-defaults 5.3.21ubuntu2

- Built with `W3_ARCH_ONLY=1`. The source version in local metadata is
  `1:5.3.21ubuntu2`; the `.dsc` and `.deb` names strip the epoch, so the build spec is
  `db-defaults:5.3.21ubuntu2`.
- Artifacts (under `data/processed/w3-build/db-defaults/`):
  - `libdb-dev_5.3.21ubuntu2_loong64.deb` (dpkg metadata `Version: 1:5.3.21ubuntu2`;
    `Depends: libdb5.3-dev`; `Multi-Arch: same`)
  - `libdb++-dev_5.3.21ubuntu2_loong64.deb` (`Depends: libdb5.3++-dev`)
- `db-util` (arch-all) was skipped by `-B`; it is not needed for apt.

### 2.6 Quick artifact/metadata verification

All metadata above was read back from the generated `.deb` files with
`dpkg-deb -f <deb> Package Version Architecture Depends Pre-Depends Provides Multi-Arch`.
Artifacts are left in `data/processed/w3-build/<source>/` exactly as requested; none
was copied to the target sysroot, rootfs, or a repository.

## 3. Shared target-sysroot / shared-state status (snapshot 17:14)

**This task did not write to the target sysroot or to `target-shlibs.local`.** The
target-sysroot changed concurrently during the session from other agent work. Observed
state:

| Item | Needed for | Artifact(s) from this task | Staged in target-sysroot at 17:14? |
|---|---|---|---|
| `libdb5.3` runtime + dev | apt build (CMake `Berkeley REQUIRED`) and apt-utils runtime | `db5.3/libdb5.3t64_...deb`, `db5.3/libdb5.3-dev_...deb` | **No** — `usr/include/db.h` and `libdb-5.3.so` still absent |
| `libdb-dev` metapackage | clean `dpkg-checkbuilddeps -a loong64` closure (not needed by CMake) | `db-defaults/libdb-dev_...deb` | Not staged |
| `libassuan` runtime + dev | gpgv build (`libassuan-dev`/`libassuan0`); future gnupg components | `libassuan/libassuan0_...deb`, `libassuan-dev_...deb` | **No** — `assuan.h`/`libassuan.so` absent |
| `npth` runtime + dev | gpgv build (`libnpth0-dev`/`libnpth0t64`) | `npth/libnpth0t64_...deb`, `npth/libnpth0-dev_...deb` | **No** — `npth.h`/`libnpth.so` absent |
| `triehash` executable | apt CMake configure | workspace-local copy in `data/processed/m2-tools/triehash/usr/bin/` | Not applicable (host tool; not a sysroot package) |
| `xxhash` runtime/dev | apt build (`libxxhash-dev`, `libxxhash0`) | **Not built by this task** | **Observed present** (`usr/include/xxhash.h`, `libxxhash.so`, `libxxhash.pc`); `data/processed/w3-build/xxhash/*.deb` exists from concurrent work |
| `gnutls` dev/runtime | apt build (`libgnutls28-dev`), apt runtime (`libgnutls30t64`) | **Not built by this task** | **Observed present** at snapshot (`usr/include/gnutls/gnutls.h`, `libgnutls.so`, `gnutls.pc`); concurrent shared-deps work |
| ubuntu-keyring deb | apt runtime rootfs | `ubuntu-keyring/ubuntu-keyring_2023.11.28.1_all.deb` | Not staged (runtime package, not a build dev dep) |
| libassuan0/libnpth0t64/libdb5.3t64 debs | apt/gpgv runtime rootfs | built (see section 2) | Not staged (runtime packages) |

### 3.1 Exact shlibs entries that will be needed later

`target-shlibs.local` (owned by the concurrent shared-deps/build work; **not modified
by this task**) already has entries for libseccomp, systemd, libxxhash, libgnutls, etc.,
but **not** for the three new libraries. The `DEBIAN/shlibs` content generated in this
task's build trees is:

```text
# db5.3
libdb 5.3 libdb5.3t64
libdb_cxx 5.3 libdb5.3++t64

# libassuan
libassuan 0 libassuan0 (>= 2.5.6)

# npth
libnpth 0 libnpth0t64 (>= 1.6)
```

- The apt build's `dh_shlibdeps` will need the `libdb 5.3` mapping (apt-utils links
  `apt-ftparchive` against libdb) unless an equivalent mapping is supplied elsewhere.
  This is a **lead/shared-state integration item**; I did not edit
  `target-shlibs.local`. The wrapper reads `target-shlibs.local` plus any caller
  `debian/shlibs.local`; apt does not contain libdb/assuan/npth entries in its own
  `debian/shlibs.local`.
- `libassuan 0` and `libnpth 0` mappings will be needed when building gpgv (or any
  other gnupg2 component) once their dev packages are staged. `libdb_cxx 5.3` is only
  needed if the C++ DB library is used; apt does not need it. Do not stage
  `libdb5.3++t64`/`libdb5.3++-dev` just for apt because of their cross-runtime deps.
- Concurrent `target-shlibs.local` state at 17:14 also contains `libxxhash 0` and
  `libgnutls 30` entries. Those are from the other agent's work, not this task.

### 3.2 Staging needed before apt build / gpgv build

Not executed here (writes to the shared target sysroot are owned by the lead/other
agent). The required deb pairs are:

```bash
S=/data/dsh/ubuntu-loongarch64/data/processed/w3-build/target-sysroot

# for apt's CMake (headers + runtime .so):
dpkg-deb -x data/processed/w3-build/db5.3/libdb5.3t64_5.3.28+dfsg2-7_loong64.deb "$S"
dpkg-deb -x data/processed/w3-build/db5.3/libdb5.3-dev_5.3.28+dfsg2-7_loong64.deb "$S"
# optional for clean Build-Depends name; empty metapackage:
# dpkg-deb -x data/processed/w3-build/db-defaults/libdb-dev_5.3.21ubuntu2_loong64.deb "$S"

# for a gpgv/gnupg2 build (headers + runtime .so):
dpkg-deb -x data/processed/w3-build/libassuan/libassuan0_2.5.6-1build1_loong64.deb "$S"
dpkg-deb -x data/processed/w3-build/libassuan/libassuan-dev_2.5.6-1build1_loong64.deb "$S"
dpkg-deb -x data/processed/w3-build/npth/libnpth0t64_1.6-3.1build1_loong64.deb "$S"
dpkg-deb -x data/processed/w3-build/npth/libnpth0-dev_1.6-3.1build1_loong64.deb "$S"
```

Do not copy host amd64 debs into the sysroot. These commands are for lead/owner
execution only; this task did not run them.

## 4. apt 2.8.4ubuntu0.1 CMake cross bootstrap patch draft

- File: **`reports/work/apt-cross-patch.diff`** (unified diff against apt's
  `debian/rules`; 45 lines).
- Not applied to any workspace apt source tree and not built; apt is still waiting for
  the lead's gnutls28 integration/approval. It can be archived to `patches/apt/` by
  lead if that is the preferred final location.
- Validated:
  - `patch -p1 --dry-run < reports/work/apt-cross-patch.diff` in a fresh extraction of
    apt 2.8.4ubuntu0.1: `checking file debian/rules`, rc=0.
  - Applied to a temporary tree; `make -n -f debian/rules
    override_dh_auto_configure-arch` with `DEB_HOST_ARCH=loong64`,
    `DEB_BUILD_ARCH=amd64`, `TARGET_SYSROOT=...`, profiles `nocheck nodoc`, and the
    workspace wrapper on `PATH` expanded to (abridged to the added flags):

    ```text
    -DCMAKE_FIND_ROOT_PATH=/data/dsh/ubuntu-loongarch64/data/processed/w3-build/target-sysroot
    -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER
    -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY
    -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY
    -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY
    -DPKG_CONFIG_EXECUTABLE=/data/dsh/ubuntu-loongarch64/reports/work/toolchain-cross-bin/loongarch64-linux-gnu-pkg-config
    -DCMAKE_DISABLE_FIND_PACKAGE_SECCOMP=TRUE
    ```

    `make -n` rc=0. Also checked that setting `APT_SECCOMP_FLAG=` removes only the
    seccomp flag.
- What the patch does:
  - Includes `/usr/share/dpkg/architecture.mk` and activates the extra CMake flags
    only for cross builds (`DEB_HOST_ARCH != DEB_BUILD_ARCH`); native builds are
    unchanged.
  - Requires `TARGET_SYSROOT` to be set (make error otherwise) and finds the
    target-aware wrapper with
    `command -v loongarch64-linux-gnu-pkg-config`; make errors if it is not in `PATH`.
    This fixes debhelper's hard-coded `/usr/bin/loongarch64-linux-gnu-pkg-config`
    override for cross builds.
  - Passes the target-sysroot `CMAKE_FIND_ROOT_PATH` and `ONLY` modes so
    `FindBerkeley`/`FindXXHASH`/GCRYPT etc. use the loong64 sysroot rather than the
    host's amd64 `libdb-dev` / other headers.
  - **Seccomp decision:** defaults to `-DCMAKE_DISABLE_FIND_PACKAGE_SECCOMP=TRUE` in
    line with the earlier ADR-0003 "apt seccomp deferred" position. The target sysroot
    contains `libseccomp-dev`, so without this flag CMake would auto-enable seccomp
    even though apt's Build-Depends architecture list excludes loong64. To opt back in,
    set `APT_SECCOMP_FLAG=` (and plan to add loong64 to the effective dependency
    list/verify seccomp tests); `libseccomp2` is already built in the project.
- Still required before apt configure succeeds: target-sysroot staging of
  `libdb5.3t64`/`libdb5.3-dev` (and `libxxhash-dev`/`libgnutls28-dev`, observed
  present from concurrent work, should be stable) plus the triehash executable on
  `PATH`. The patch itself does not stage packages or modify the build script.
- Suggested application when lead unpacks apt (not done here):

  ```bash
  cd /data/dsh/ubuntu-loongarch64/data/processed/w3-build/apt/src
  patch -p1 < /data/dsh/ubuntu-loongarch64/reports/work/apt-cross-patch.diff
  ```

## 5. gcc-14 requirement and plan (not built)

Not built by this task. Summary of the requirement (details in the baseline report):

- Targets: apt and `libapt-pkg6.0t64` hard-depend on **`libgcc-s1 (>= 3.3.1)`** and
  **`libstdc++6 (>= 13.1)`**. Those native packages are produced by **gcc-14
  14.2.0-4ubuntu2~24.04.2** (source package `gcc-14`), along with `gcc-14-base` and
  `libcc1-0`. `gcc-13` provides `libgcc-13-dev`/`libstdc++-13-dev`, not these runtime
  packages.
- The existing `data/raw/w3/runtime-cross/` packages are
  `libgcc-s1-loong64-cross`/`libstdc++6-loong64-cross` (`Architecture: all`, Provide
  only `libgcc-s1-loong64-dcv1`/`libstdc++6-loong64-dcv1`); they cannot satisfy dpkg
  Depends on the native names. `libcc1-0` is **not** an apt runtime dependency; it is
  needed for the full compiler package closure.
- `apt` can be compiled with the existing cross `g++-13` (it has target C++ headers and
  runtime on the host), but a clean dpkg install/run of apt is blocked until native
  `libgcc-s1`/`libstdc++6` exist. This task did not build apt or gcc-14.
- Source/route already present: `data/raw/w2/gcc-14_14.2.0-4ubuntu2~24.04.2.dsc` plus
  orig/debian tarballs (97 MB orig) and the W2 `gcc-14` step in
  `scripts/bootstrap/build-w2.sh`:

  ```bash
  env -u TARGET_SYSROOT -u DEB_BUILD_PROFILES -u DEB_BUILD_OPTIONS JOBS=2 \
    scripts/bootstrap/build-w2.sh --execute --only gcc-14 \
    > reports/work/m2-gcc-14-build.log 2>&1
  ```

  Run in a fresh environment (its default target sysroot is the W2 one, not the W3
  one), under lead/toolchain-eng ownership. Expected outputs include
  `libgcc-s1`, `libstdc++6`, `libcc1-0`, and `gcc-14-base` at
  `14.2.0-4ubuntu2~24.04.2` under `data/processed/w2-build/gcc-14/`.
- Host gaps already recorded by W2: no native `g++-14`, no
  `g++-14-loongarch64-linux-gnu`, no `gnat-14`/`gdc-14`/`cargo`; cross C `gcc-14` is
  present, native/cross `g++-13` are present. W2 docs note the rules fall back `CXX`
  to g++-13 and that the full gcc-14 build is not yet validated; additional `nolang`
  settings or narrow patches may be needed. Do not install host packages under the
  current constraints. This remains a high-effort, separate task.
- Note for coordination: untracked `reports/work/m2-gcc14-build*.log` and
  `reports/work/m2-gcc14/` appeared during this session; they were **not** created or
  modified by this task. Lead should confirm ownership before the gcc-14 work is
  scheduled.

## 6. Remaining blockers / handoff

1. **Staging (lead/owner):** extract the `libdb5.3t64` + `libdb5.3-dev` debs into the
   target sysroot for apt's CMake; extract `libassuan0`/`libassuan-dev` and
   `libnpth0t64`/`libnpth0-dev` for a gpgv build. No staging was done by this task.
   `libgnutls28-dev` and `libxxhash-dev` were observed present from concurrent work;
   confirm they are stable/owned.
2. **Shared shlibs (lead/owner):** add `libdb 5.3` (and `libassuan 0`/`libnpth 0` when
   building gpgv) mappings to the target shlibs source; do not overwrite the other
   agent's existing edits to `target-shlibs.local`. This was intentionally not changed
   here.
3. **apt build:** apply `reports/work/apt-cross-patch.diff` to apt's `debian/rules`,
   ensure triehash is on `PATH`, and build `apt:2.8.4ubuntu0.1` after lead/gnutls28
   readiness. Not built here. Decide/confirm the seccomp setting (default disabled by
   this patch). Expected debs: `apt_2.8.4ubuntu0.1_loong64.deb`,
   `libapt-pkg6.0t64_2.8.4ubuntu0.1_loong64.deb`, `apt-utils_...`, `libapt-pkg-dev_...`.
4. **gpgv build:** still not built. A minimal-gpgv bootstrap patch for gnupg2
   2.4.4-2ubuntu17.7 is still required (the stock build needs the full gnupg dev
   closure); the new libassuan/npth debs supply its runtime/build library needs once
   staged. Do not treat apt as complete until gpgv and ubuntu-keyring are present.
5. **gcc-14 runtime:** not built by this task; required for a clean dpkg install of apt
   and libapt-pkg. Plan is in section 5.
6. **Rootfs runtime integration and VM apt/dpkg closure test:** later, lead/QA only;
   not attempted here (and not on the x86 host).
7. **Generated metadata observation:** the new libassuan/libnpth/libdb C libraries
   carry stricter libc6 floors (`>= 2.39`) and libgpg-error floors (`>= 1.47`) than
   the amd64 index due to the target sysroot versions; the project's built
   libc6/libgpg-error satisfy them. `libdb5.3++t64` carries cross-runtime dependency
   names and is not apt-relevant. Record these as M2 packaging deviations if clean
   control parity is required later.
8. **Shared-state note:** `git status` at snapshot shows another agent's modifications
   to `reports/work/m2-deps-fetch.log`, `reports/work/m2-deps-sysroot-additions.log`,
   and `reports/work/toolchain-cross-bin/target-shlibs.local`, plus untracked
   `m2-deps-*`/`m2-gcc14*` logs and directories. None of those edits were made by this
   task; do not attribute them to this report.

## 7. Evidence index (this task)

- `reports/work/m2-triehash-verify.log` — triehash extraction/functional check
- `data/processed/m2-tools/triehash/usr/bin/triehash` — workspace-local tool
- `reports/work/m2-ubuntu-keyring-build.log` — ubuntu-keyring build; log ends rc=0
- `reports/work/m2-libassuan-build.log` — libassuan build; log ends rc=0
- `reports/work/m2-npth-build.log` — npth build; log ends rc=0
- `reports/work/m2-db5.3-build.log` — db5.3 build (Tcl disabled); log ends rc=0
- `reports/work/m2-db-defaults-build.log` — db-defaults build; log ends rc=0
- `reports/work/apt-cross-patch.diff` — apt CMake cross bootstrap patch draft
- Artifacts: `data/processed/w3-build/{ubuntu-keyring,libassuan,npth,db5.3,db-defaults}/*.deb`

No commits, no git index changes, no host package installation, no target-sysroot
writes, and no target-shlibs.local modifications were performed by this task.
