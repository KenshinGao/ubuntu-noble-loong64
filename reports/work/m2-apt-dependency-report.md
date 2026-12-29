# M2 apt dependency closure and build plan (loong64, Ubuntu Noble)

- Generated: 2026-12-27 (Asia/Shanghai)
- Analyst: `m2-apt-analysis`
- Scope: read-only analysis plus optional source downloads. No package was built, no
  package was installed, the target sysroot was not modified, and no host package
  manager was used. All proposed build commands below are for `lead` / build owners.
- Inputs: local `data/raw/ubuntu/*_Sources.gz` and `*_amd64_Packages.xz`; existing
  `data/processed/w3-build`, `data/processed/w2-build`, `data/processed/libseccomp-build`;
  `data/raw/w2`; host tool inspection; source trees downloaded to `data/raw/w3`.
- Related project docs: `README.md`, `docs/handoff.md`, `docs/work/w3-rootfs.md`,
  `docs/work/seccomp-systemd-build.md`, `docs/team/backlog.md` (T27),
  `docs/team/risks.md`, `docs/work/toolchain.md`.
- **Update 2026-12-27 17:15:** execution addendum at
  `reports/work/m2-apt-prereqs-report.md` — workspace triehash prepared;
  ubuntu-keyring, libassuan, npth, db5.3, and db-defaults built successfully; apt
  CMake cross patch drafted at `reports/work/apt-cross-patch.diff`; apt and gcc-14
  were not built. Some shared-sysroot changes (xxhash/gnutls dev) were observed from
  concurrent work and are not from that task.

## 0. Bottom line

1. The project's indices contain **apt 2.8.4ubuntu0.1** in
   `noble-updates_main_Sources.gz` and `noble-security_main_Sources.gz` (and
   **2.7.14build2** in `noble_main_Sources.gz`). Build **2.8.4ubuntu0.1**, source
   package name `apt`, format `3.0 (native)`.
2. Required binary outputs for the M2 apt closure are **`apt`** and
   **`libapt-pkg6.0t64`**; **`apt-utils`** is optional but recommended (apt-ftparchive
   for M3 repository work) and needs `libdb5.3t64`; `apt-doc` / `libapt-pkg-doc` are
   docs (`<nodoc>` profile), `apt-transport-https` is a dummy transitional package
   (`apt` itself `Provides` it), and `libapt-pkg-dev` is only for compiling consumers.
3. `apt` has hard runtime dependencies that are **not yet available as target packages**:
   **`gpgv`, `ubuntu-keyring`, `libgcc-s1`, `libstdc++6`, `libgnutls30t64`, and
   (through `libapt-pkg6.0t64`) `libxxhash0`**. `gpgv` in turn needs `libassuan0` and
   `libnpth0t64` (not built). `libseccomp2`, `libsystemd0`, `libudev1`, `libzstd1`,
   `liblz4-1`, `liblzma5`, `libbz2-1.0`, `libgcrypt20`, `libgpg-error0`, `libc6`,
   `zlib1g`, and `base-passwd` are already built.
4. **Correction to current project wording:** `libgcc-s1`, `libstdc++6`, and
   `libcc1-0` are built from source **`gcc-14` 14.2.0-4ubuntu2~24.04.2**, not from
   `gcc-13`. `gcc-13`'s binary list has `libgcc-13-dev` / `libstdc++-13-dev` only.
   `data/raw/w2` already has the full gcc-14 source and `build-w2.sh` already has an
   optional `--only gcc-14` step, but gcc-14 was not built. The existing
   `data/raw/w3/runtime-cross` packages are `libgcc-s1-loong64-cross` /
   `libstdc++6-loong64-cross`; they are `Architecture: all`, provide only
   `libgcc-s1-loong64-dcv1` / `libstdc++6-loong64-dcv1`, and therefore **cannot
   satisfy dpkg depends named `libgcc-s1` / `libstdc++6`**.
5. Hard build blockers for apt are: missing host tool **`triehash`** (CMake fatal; no
   profile bypass), missing target dev packages **`libdb-dev` (Berkeley DB, CMake
   `REQUIRED`)**, **`libxxhash-dev` (CMake `REQUIRED`)**, and **`libgnutls28-dev`**
   (shared-deps agent). There is also a CMake/cross-build issue: debhelper for
   `-a loong64` hard-codes `PKG_CONFIG_EXECUTABLE=/usr/bin/loongarch64-linux-gnu-pkg-config`
   (missing on the host) and does not set `CMAKE_FIND_ROOT_PATH`; apt's CMake needs
   target-sysroot re-rooting and the workspace pkg-config wrapper. This needs a small
   apt bootstrap patch (or equivalent) before apt can configure correctly.
6. `libseccomp-dev` is architecture-restricted out of apt's Build-Depends for `loong64`,
   but the target sysroot currently contains `libseccomp-dev` (2.5.5-1ubuntu3.1, built by
   the libseccomp work). apt's CMake auto-detects it and would set `HAVE_SECCOMP=1`.
   This contradicts the current "apt seccomp deferred" position (ADR 0003). Lead must
   either explicitly disable seccomp in apt's CMake (`-DCMAKE_DISABLE_FIND_PACKAGE_SECCOMP=TRUE`)
   or accept seccomp and verify it; if seccomp is linked, `libseccomp2` remains a runtime
   dependency (already built).
7. apt **can be compiled** before native `libgcc-s1`/`libstdc++6` exist, using the
   existing cross `g++-13` toolchain (it has its own target C++ headers/runtime on the
   host: `/usr/loongarch64-linux-gnu/include/c++/13` and
   `/usr/lib/gcc-cross/loongarch64-linux-gnu/13/libstdc++.so`). It **cannot be
   dpkg-installed or tested as a dependency-clean package** until the native runtime
   packages are built. See section 4.

## 1. apt source selection, binary packages, and Build-Depends evaluation

### 1.1 Exact versions in the project's local indices

Scanned all `data/raw/ubuntu/*_Sources.gz` (release, updates, security, proposed,
backports). `apt` appears only in:

| Index file | apt source version |
|---|---|
| `data/raw/ubuntu/noble_main_Sources.gz` | `2.7.14build2` |
| `data/raw/ubuntu/noble-updates_main_Sources.gz` | `2.8.4ubuntu0.1` |
| `data/raw/ubuntu/noble-security_main_Sources.gz` | `2.8.4ubuntu0.1` |

Source package: **`apt`**. Selected version: **`2.8.4ubuntu0.1`** (newest in the
indices; same version as the host's `apt-cache show apt`, checked read-only during
fetch). Source format: **`3.0 (native)`**; files in pool `/pool/main/a/apt`:
`apt_2.8.4ubuntu0.1.dsc` (3017 B) and `apt_2.8.4ubuntu0.1.tar.xz` (2,355,692 B).
SHA256 from the index and the fetched files:

- `apt_2.8.4ubuntu0.1.dsc`: `3e3bdf99a2cd5fb0ab519beb8eaddc825a855107b3a8c23c0a2899594dfbbb8a`
- `apt_2.8.4ubuntu0.1.tar.xz`: `727dc3beaf35623cb49120843b2c0255bd23eeaa00d0481864b2e6e4f50c01e3`

Fetched into `data/raw/w3/apt/`; fetch log `reports/work/m2-apt-fetch.log`.

There is **no loong64 binary Packages index** in `data/raw/ubuntu` (only amd64
Packages plus source indices). Runtime Depends below therefore come from the
`noble-updates_main_amd64_Packages.xz` package stanzas plus the source `debian/control`
in apt_2.8.4ubuntu0.1; arch-independent Depends are expected to be the same on loong64,
but the built loong64 packages must be re-checked after the build (especially optional
features such as GnuTLS/systemd/udev/zstd/seccomp).

### 1.2 Binary packages from the `apt` source

From the source `Binary:` field / `Package-List` and binary index:

| Binary package | Arch | Role / notes | Needed for M2? |
|---|---|---|---|
| `apt` | any | CLI tools (`apt`, `apt-get`, `apt-cache`, `apt-config`, ...); hard Depends listed in section 2 | **Yes** |
| `libapt-pkg6.0t64` | any | shared library; `Provides: libapt-pkg (= 2.8.4ubuntu0.1)` and `libapt-pkg6.0`; needs `libxxhash0`, etc. | **Yes** |
| `apt-utils` | any | `apt-ftparchive`, `apt-extracttemplates`, `apt-sortpkgs`; needs `libdb5.3t64`; same source version | Optional (recommended for M3 repo tooling) |
| `libapt-pkg-dev` | any | headers/static for consumers; Depends on virtual `libapt-pkg` | Only if building consumers |
| `apt-transport-https` | all | dummy transitional package; `apt` `Provides` it since 1.5 | No |
| `apt-doc` | all | user docs; `Build-Profiles: <!nodoc>` | No (skipped by `nodoc`) |
| `libapt-pkg-doc` | all | API docs; `Build-Profiles: <!nodoc>` | No (skipped by `nodoc`) |

With `-B` (arch-only), all arch-all packages above are skipped. `apt` itself
`Provides: apt-transport-https (= 2.8.4ubuntu0.1)`, so the transitional package is not
needed for a clean rootfs. `apt`'s control has `${apt:keyring}` in Depends; running
`./vendor/getinfo keyring-package` in the fetched source prints `ubuntu-keyring`.
Thus **`ubuntu-keyring` is a hard dependency of the Ubuntu-built `apt`**.

### 1.3 Build-Depends / Build-Depends-Indep for loong64

Evaluated against:
`DEB_BUILD_PROFILES="nocheck nodoc"`, `DEB_BUILD_OPTIONS="nocheck nodoc"` (the defaults
set by `scripts/bootstrap/build-w3-simple.sh`), and no `pkg.apt.ci`/`pkg.apt.nodoxygen`
profile. `dpkg-checkbuilddeps -a loong64` confirms that `libseccomp-dev` drops out under
the architecture restriction and lists the target-arch dev libs as unmet (host has
amd64 copies of some of them; the project supplies loong64 copies through the target
sysroot with `-d`). It also confirms `triehash` is an unconditional unmet tool.

| Field | Dependency / qualifier | Applies to loong64 with `nocheck nodoc`? | Kind | Project state |
|---|---|---|---|---|
| Build-Depends | `dpkg-dev (>= 1.22.5) <!pkg.apt.ci>` | **Yes** (`pkg.apt.ci` not active) | host tool | present: `1.22.6ubuntu6.7` |
| Build-Depends | `cmake (>= 3.4)` | Yes | host tool | present: `3.28.3-1build7` |
| Build-Depends | `debhelper-compat (= 12)` | Yes | host tool | present: debhelper `13.14.1ubuntu5`, provides compat 9-13 |
| Build-Depends | `docbook-xml <!nodoc>` | **No** (nodoc active) | host tool | missing, not needed under nodoc |
| Build-Depends | `docbook-xsl <!nodoc>` | No | host tool | missing, not needed under nodoc |
| Build-Depends | `dpkg-dev (>= 1.20.8)` | Yes (same package; effective minimum 1.22.5) | host tool | present |
| Build-Depends | `gettext (>= 0.12)` | Yes | host tool | present: `0.21-14ubuntu2` |
| Build-Depends | `googletest <!nocheck>` / `libgtest-dev <!nocheck>` | **No** (nocheck active) | host tool | missing, not needed under nocheck |
| Build-Depends | `libbz2-dev` | Yes | target dev lib | present in target sysroot |
| Build-Depends | `libdb-dev` | **Yes** | target dev lib | **MISSING**; needs `db5.3` + `db-defaults`; CMake `find_package(Berkeley REQUIRED)` |
| Build-Depends | `libgnutls28-dev (>= 3.4.6)` | **Yes** | target dev lib | **MISSING**; shared-deps agent (gnutls28) |
| Build-Depends | `libgcrypt20-dev` | Yes | target dev lib | present in target sysroot |
| Build-Depends | `liblz4-dev (>= 0.0~r126)` | Yes | target dev lib | present in target sysroot |
| Build-Depends | `liblzma-dev` | Yes | target dev lib | present in target sysroot |
| Build-Depends | `libseccomp-dev (>= 2.4.2) [amd64 arm64 armel armhf i386 mips mips64el mipsel ppc64el s390x hppa powerpc powerpcspe ppc64 x32]` | **No** (loong64 not in list); however see note below | target dev lib | **present in sysroot anyway** (2.5.5-1ubuntu3.1) |
| Build-Depends | `libsystemd-dev [linux-any]` | **Yes** (`linux-any` matches loong64) | target dev lib | present in sysroot (systemd 255.4 build) |
| Build-Depends | `libudev-dev [linux-any]` | **Yes** | target dev lib | present in sysroot |
| Build-Depends | `libxxhash-dev (>= 0.8)` | **Yes** | target dev lib | **MISSING**; build `xxhash` 0.8.2-2build1; CMake `find_package(XXHASH REQUIRED)` |
| Build-Depends | `libzstd-dev (>= 1.0)` | Yes | target dev lib | present in target sysroot |
| Build-Depends | `ninja-build` | Yes | host tool | present: `1.11.1-2` |
| Build-Depends | `pkg-config` | Yes | host tool | present as pkgconf `1.8.1-2build1`; wrapper issue below |
| Build-Depends | `po4a (>= 0.34-2) <!nodoc>` | **No** (nodoc active) | host tool | present `0.69-1`, but skipped by apt |
| Build-Depends | `triehash` | **Yes (unconditional)** | host tool | **MISSING** on host (no package); CMake `FATAL_ERROR` if absent |
| Build-Depends | `xsltproc <!nodoc>` | No | host tool | missing, not needed under nodoc |
| Build-Depends | `zlib1g-dev` | Yes | target dev lib | present in target sysroot |
| Build-Depends-Indep | `doxygen <!nodoc !pkg.apt.nodoxygen>`, `graphviz <!nodoc !pkg.apt.nodoxygen>`, `w3m <!nodoc>` | **No** (nodoc active; also skipped by `-B`) | host tools | doxygen/graphviz/w3m not installed; not needed under nodoc |

Additional Build-Depends evaluation notes:

- `libseccomp-dev` is excluded by apt's Build-Depends architecture list, but **CMake's
  `find_package(SECCOMP)` has no architecture gate** and will find the sysroot headers
  and library. So a build in the current sysroot will set `HAVE_SECCOMP=1` and link
  `libseccomp.so.2` unless CMake is explicitly told to disable it. This is a build-plan
  decision, not a dpkg-checkbuilddeps result.
- `libgnutls28-dev`, `libzstd-dev`, `libsystemd-dev`, `libudev-dev`, `libseccomp-dev`
  are **optional detections in CMake** (`find_package(GnuTLS)`, `find_package(ZSTD)`,
  `find_package(Systemd)`, `find_package(Udev)`, `find_package(SECCOMP)`); however
  `libgnutls28-dev` is unconditional in Build-Depends and Ubuntu's apt binary link
  includes `libgnutls30t64`. To reproduce the Ubuntu dependency closure, supply the dev
  libs rather than allowing silent feature removal.
- `libdb-dev`, `libxxhash-dev`, `libgcrypt20-dev`, `libzlib`, `libbz2`, `liblzma`,
  `liblz4` are required by CMake. In particular, **BDB and XXHASH are `REQUIRED`**.
- `libsystemd-dev [linux-any]`/`libudev-dev [linux-any]`: `linux-any` expands to
  `linux-loong64` (or equivalent), so they apply; `dpkg-checkbuilddeps` confirms both
  are required for loong64.
- `dpkg-checkbuilddeps -a loong64` output (with `DEB_BUILD_PROFILES/OPTIONS=nocheck nodoc`):
  `Unmet build dependencies: libbz2-dev libdb-dev libgnutls28-dev (>= 3.4.6) libgcrypt20-dev liblz4-dev (>= 0.0~r126) liblzma-dev libsystemd-dev libudev-dev libxxhash-dev (>= 0.8) libzstd-dev (>= 1.0) triehash zlib1g-dev`.
  These are target-arch requirements (some have amd64 copies installed on the host);
  they are satisfied in this project by putting loong64 dev packages in the target
  sysroot and by using `-d`, except that **`triehash` is a host tool and genuinely
  absent**.
- Without profiles the same check additionally lists `docbook-xml`, `docbook-xsl`,
  `googletest | libgtest-dev`, `xsltproc`, `doxygen`, `graphviz`, `w3m` — all skipped by
  `nodoc`/`nocheck`.

### 1.4 Apt build-system facts from the fetched source

- `debian/rules`: `dh $@ --buildsystem=cmake+ninja`; `DEB_BUILD_OPTIONS` containing
  `nocheck` sets `-DWITH_TESTS=OFF`; `DEB_BUILD_PROFILES` containing `nodoc` sets
  `-DWITH_DOC=OFF`. Therefore the project default **both** `DEB_BUILD_OPTIONS` and
  `DEB_BUILD_PROFILES` to `nocheck nodoc` is appropriate for apt. `po4a` is only needed
  without `nodoc`; `triehash` is needed regardless.
- `CMakeLists.txt` requires: Threads, LFS, Iconv, **Perl**, **triehash executable**;
  **Berkeley DB (`find_package(Berkeley REQUIRED)`)**, ZLIB, BZip2, LZMA, LZ4, GCRYPT,
  **XXHASH all `REQUIRED`**; GnuTLS, ZSTD, Udev, Systemd, SECCOMP are detected
  opportunistically. C++ standard is C++17.
- `apt-pkg/CMakeLists.txt` runs `${TRIEHASH_EXECUTABLE}` at configure time to generate
  `tagfile-keys.cc` from `tagfile-keys.list`; there is no fallback and no build-profile
  bypass. A workspace-local executable named `triehash` on `PATH` is sufficient (the
  source `triehash-0.3/triehash.pl` is a Perl script; the Debian package installs it as
  `/usr/bin/triehash`).
- Apt's tests are not run with `nocheck`; the source also has
  `Testsuite: autopkgtest` and `Testsuite-Triggers` (gnupg, gpgv, gpg, python3-apt,
  g++, etc.). Those are **not** part of a `dpkg-buildpackage -b` run and are not
  required for the M2 package build, only for any later autopkgtest plan.

### 1.5 CMake/cross-build caveat (must be resolved before building apt)

I checked host debhelper's CMake buildsystem. When `-a loong64` makes
`is_cross_compiling()` true, debhelper adds:

- `-DCMAKE_SYSTEM_NAME=Linux`
- `-DCMAKE_C_COMPILER=loongarch64-linux-gnu-gcc` and
  `-DCMAKE_CXX_COMPILER=loongarch64-linux-gnu-g++` (from `DEB_HOST_GNU_TYPE`, unless
  `CC`/`CXX` are set)
- `-DPKG_CONFIG_EXECUTABLE=/usr/bin/loongarch64-linux-gnu-pkg-config` (also as
  `PKGCONFIG_EXECUTABLE`)

Facts from this host:

- `/usr/bin/loongarch64-linux-gnu-pkg-config` **does not exist**. The project has a
  target-aware wrapper at `reports/work/toolchain-cross-bin/loongarch64-linux-gnu-pkg-config`,
  but debhelper's absolute path bypasses it. CMake's `FindPkgConfig` will fail to
  execute that path; pkg-config-based detection is lost/errored, even though some
  find-modules have `find_path`/`find_library` fallbacks.
- debhelper does **not** set `CMAKE_FIND_ROOT_PATH` or `CMAKE_SYSROOT`. apt's
  `FindBerkeley` uses `find_path(... db.h ... NO_DEFAULT_PATH)` over
  `${CMAKE_INSTALL_FULL_INCLUDEDIR}/db5`, `/db4`, and the include root. The host has
  amd64 `libdb-dev` installed (`/usr/include/db.h`), so without re-rooting CMake can
  find the host amd64 DB instead of the target sysroot copy; host has no
  `libxxhash-dev`, so the required XXHASH check will fail if it cannot see the target
  sysroot.
- `libstdc++-13-dev` is not in the target sysroot, but the host cross `g++-13` has its
  own target C++ headers (`/usr/loongarch64-linux-gnu/include/c++/13`) and target
  `libstdc++.so`/runtime (`/usr/lib/gcc-cross/loongarch64-linux-gnu/13/`). A
  preprocessing check `echo '#include <iostream>' | loongarch64-linux-gnu-g++-13 -E -x c++ -`
  succeeds (`rc=0`). So C++ compilation does not require a sysroot `libstdc++-13-dev`
  for apt, though extracting the already-built W2 `libstdc++-13-dev`/`libgcc-13-dev`
  debs into the sysroot would be more conventional.

Recommended apt bootstrap patch / CMake flags (for lead; not applied or built in this
task). It cannot be passed by `build-w3-simple.sh` without changing apt's
`debian/rules` (debhelper exposes no `DEB_CMAKE_FLAGS` hook):

```text
-DCMAKE_FIND_ROOT_PATH=${TARGET_SYSROOT}
-DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER
-DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY
-DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY
-DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY
-DPKG_CONFIG_EXECUTABLE=${REPO}/reports/work/toolchain-cross-bin/loongarch64-linux-gnu-pkg-config
# only if keeping apt seccomp deferred:
-DCMAKE_DISABLE_FIND_PACKAGE_SECCOMP=TRUE
```

`CMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER` keeps `triehash`, Perl, and other host
tools searchable on the host. The target `libdb5.3-dev` header layout (below) is
`/usr/include/db.h`, so re-rooting lets `FindBerkeley` find it. Verify the configure
log for which `PKG_CONFIG_EXECUTABLE` and DB/XXHASH/GnuTLS results were used.

## 2. Runtime dependency closure

Status terms: **BUILT** = a loong64 `.deb` exists under `data/processed/...`;
**MISSING** = no target package; **SHARED** = owned by the shared-dependency agent
(gmp/nettle/libunistring/libidn2/libtasn1/p11-kit/gnutls28/libedit).

### 2.1 `apt` 2.8.4ubuntu0.1 (amd64 index Depends; generated from shlibdeps + control)

`Depends: base-passwd (>= 3.6.1) | adduser, gpgv, libapt-pkg6.0t64 (>= 2.8.4ubuntu0.1), ubuntu-keyring, libc6 (>= 2.38), libgcc-s1 (>= 3.3.1), libgnutls30t64 (>= 3.8.1), libseccomp2 (>= 2.4.2), libstdc++6 (>= 13.1), libsystemd0`

| Dependency | Target provider / version | State | Owner / note |
|---|---|---|---|
| `base-passwd (>= 3.6.1)` or `adduser` | built `base-passwd 3.6.3build1` | **BUILT** (`data/processed/w3-build/base-passwd/`) | Satisfied; `adduser` not required |
| `gpgv` | source `gnupg2 2.4.4-2ubuntu17.7` | **MISSING** | Must build: apt hard-depends on gpgv |
| `libapt-pkg6.0t64 (>= 2.8.4ubuntu0.1)` | source `apt 2.8.4ubuntu0.1` | MISSING (comes with apt) | Build apt |
| `ubuntu-keyring` (`${apt:keyring}` = ubuntu-keyring) | source `ubuntu-keyring 2023.11.28.1`, arch all | **MISSING** | Build (trivial); hard Depends |
| `libc6 (>= 2.38)` | built `libc6 2.39-0ubuntu8.14` | **BUILT** (`w2-build/glibc-stage2/`) | Note metadata gap: built libc6 control has no `Depends:` field; Ubuntu index requires `libgcc-s1`. M2 T27 metadata fix still needed; apt itself declares libgcc-s1, so apt's closure does not rely on libc6's missing field. |
| `libgcc-s1 (>= 3.3.1)` | source `gcc-14 14.2.0-4ubuntu2~24.04.2` | **MISSING** | Build gcc-14 runtime; **blocks dpkg install/run** |
| `libgnutls30t64 (>= 3.8.1)` | source `gnutls28 3.8.3-1.1ubuntu3.6` | **MISSING** | **SHARED** (shared-deps agent) |
| `libseccomp2 (>= 2.4.2)` | built `libseccomp2 2.5.5-1ubuntu3.1` | **BUILT** (`data/processed/libseccomp-build/`) | Required in Ubuntu amd64 index; for loong64 actual apt Depends includes it only if seccomp is compiled in (see section 1.3/1.5). If seccomp disabled, binary may not list it, but package is already built and used by systemd. |
| `libstdc++6 (>= 13.1)` | source `gcc-14 14.2.0-4ubuntu2~24.04.2` | **MISSING** | Build gcc-14 runtime; **blocks dpkg install/run** |
| `libsystemd0` | built `libsystemd0 255.4-1ubuntu8.19` | **BUILT** (`w3-build/systemd/`) | Satisfied |
| Recommends `ca-certificates` | not built; needs `openssl` (built) + `debconf` (not built) | not in hard closure | Not required for local/HTTP/trusted repo tests; add only if HTTPS/CA validation is needed. |

### 2.2 `libapt-pkg6.0t64` 2.8.4ubuntu0.1

`Depends: libbz2-1.0, libc6 (>= 2.38), libgcc-s1 (>= 3.3.1), libgcrypt20 (>= 1.10.0), liblz4-1 (>= 0.0~r127), liblzma5 (>= 5.1.1alpha+20120614), libstdc++6 (>= 13.1), libsystemd0 (>= 221), libudev1 (>= 183), libxxhash0 (>= 0.7.1), libzstd1 (>= 1.5.5), zlib1g (>= 1:1.2.2.3)`

| Dependency | Target provider / version | State | Note |
|---|---|---|---|
| `libbz2-1.0` | built `1.0.8-5.1ubuntu0.1` | **BUILT** | |
| `libc6 (>= 2.38)` | built `2.39-0ubuntu8.14` | **BUILT** | |
| `libgcc-s1 (>= 3.3.1)` | gcc-14 runtime | **MISSING** | Build gcc-14 |
| `libgcrypt20 (>= 1.10.0)` | built `1.10.3-2ubuntu0.2` | **BUILT** | |
| `liblz4-1 (>= 0.0~r127)` | built `1.9.4-1build1.1` | **BUILT** | |
| `liblzma5 (>= 5.1.1alpha+20120614)` | built `5.6.1+really5.4.5-1ubuntu0.4` | **BUILT** | |
| `libstdc++6 (>= 13.1)` | gcc-14 runtime | **MISSING** | Build gcc-14 |
| `libsystemd0 (>= 221)` | built `255.4-1ubuntu8.19` | **BUILT** | |
| `libudev1 (>= 183)` | built `255.4-1ubuntu8.19` | **BUILT** | |
| `libxxhash0 (>= 0.7.1)` | source `xxhash 0.8.2-2build1` | **MISSING** | Build `xxhash`; also supplies `libxxhash-dev` for apt build |
| `libzstd1 (>= 1.5.5)` | built `1.5.5+dfsg2-2ubuntu0.1` | **BUILT** | |
| `zlib1g (>= 1:1.2.2.3)` | built `1:1.3.dfsg-3.1ubuntu2.3` | **BUILT** (`w2-build/target-libs/zlib/`) | Ensure it is in the apt rootfs layer |

`libapt-pkg6.0t64` also `Recommends: apt (>= 2.8.4ubuntu0.1)`; no extra hard closure.
`Conflicts: libnettle8 (<< 3.9.1-2.2~)`: the shared-deps nettle version
`3.9.1-2.2build1.1` produces `libnettle8t64` with `Provides: libnettle8 (= 3.9.1-2.2build1.1)`,
which is newer than the conflict threshold; no conflict expected. `Breaks: dpkg (<< 1.20.8)`
is satisfied by built `dpkg 1.22.6ubuntu6.7`.

### 2.3 `apt-utils` 2.8.4ubuntu0.1 (optional)

`Depends: apt (= 2.8.4ubuntu0.1), libapt-pkg6.0t64 (>= 2.8.4ubuntu0.1), libc6 (>= 2.34), libdb5.3t64, libgcc-s1 (>= 3.3.1), libstdc++6 (>= 13.1)`

| Dependency | State | Note |
|---|---|---|
| `apt (= 2.8.4ubuntu0.1)`, `libapt-pkg6.0t64 (>= ...)` | from apt build | |
| `libc6 (>= 2.34)` | BUILT | |
| `libdb5.3t64` | **MISSING** | Build `db5.3 5.3.28+dfsg2-7` (already needed for apt's `libdb-dev` anyway) |
| `libgcc-s1 (>= 3.3.1)`, `libstdc++6 (>= 13.1)` | MISSING | gcc-14 runtime |

Build `apt-utils` if M3 wants `apt-ftparchive` from the normal package path. It is not
required to run `apt-get install`/`apt-cache`.

### 2.4 gpgv, ubuntu-keyring, adduser, arch-test, libcap2 (explicit checks)

- **gpgv**: apt hard Depends on it. Binary comes from source **`gnupg2`
  2.4.4-2ubuntu17.7** (updates; security has 2.4.4-2ubuntu17.6). `gpgv` is
  `Architecture: any`, `Priority: important`, `Multi-Arch: foreign`. Its own runtime
  closure (amd64 index):

  `Depends: libassuan0 (>= 2.5.0), libbz2-1.0, libc6 (>= 2.38), libgcrypt20 (>= 1.10.0), libgpg-error0 (>= 1.46), libnpth0t64 (>= 0.90), zlib1g (>= 1:1.1.4)`

  - BUILT: `libbz2-1.0`, `libc6`, `libgcrypt20`, `libgpg-error0` (1.47-3build2.1), `zlib1g`.
  - **MISSING**: `libassuan0` (source `libassuan 2.5.6-1build1`),
    `libnpth0t64` (source `npth 1.6-3.1build1`).
  - `gpgv` does **not** declare `libstdc++6`/`libgcc-s1`; it is a C program. It does not
    need `libgnutls`, `libldap2`, `libksba8`, `libsqlite3`, or `libusb`; those are for
    other gnupg2 binaries (dirmngr/gpgsm/gpg-agent/scdaemon/keyboxd).
  - Full `gnupg2` Build-Depends are much larger (see 3.2/5.2); a **gpgv-only minimal
    bootstrap build** is recommended, but that needs a bootstrap patch because the
    Debian rules default to building the full suite and gpgv-udeb/static variants.

- **ubuntu-keyring**: source `ubuntu-keyring 2023.11.28.1` (noble main), arch all,
  `Multi-Arch: foreign`, no Depends (only Breaks/Replaces for old cloudimage keyring).
  Build-Depends: `gnupg, debian-keyring, debhelper (>= 10)`. Host has gnupg 2.4.4,
  debian-keyring 2023.12.24 (with `/usr/share/keyrings/debian-keyring.gpg`, 29 MB), and
  debhelper 13.14.1. `debian/rules` has `binary: checkkeyrings`, which runs `gpg
  --decrypt SHA512SUMS.txt.asc` against that keyring; it is not disabled by `nocheck`.
  Build is trivial/no target deps; expect `ubuntu-keyring_2023.11.28.1_all.deb`.
  It is an apt hard dependency (`${apt:keyring}`).

- **adduser**: apt uses `base-passwd (>= 3.6.1) | adduser`; the built base-passwd
  3.6.3build1 satisfies the first alternative. `adduser` (all) is not built and is not
  needed for the apt closure. (Do not add it unless another package requires it.)

- **arch-test**: not in apt's Depends, Build-Depends, or Build-Depends-Indep; no apt
  code path references it. Ubuntu index has `arch-test 0.21-1` (universe), a separate
  QA utility. Not needed for M2 apt closure.

- **libcap2**: not a direct apt/libapt dependency. It is built (1:2.66-5ubuntu2.4) and
  is needed by `libsystemd0`/`libudev1` (both built); no apt-specific action.

### 2.5 Shared-dependency branch (owned elsewhere)

`libgnutls30t64` (gnutls28 3.8.3-1.1ubuntu3.6) runtime closure (amd64 index):

`Depends: libc6 (>= 2.38), libgmp10 (>= 2:6.3.0+dfsg), libhogweed6t64 (>= 3.6), libidn2-0 (>= 2.0.0), libnettle8t64 (>= 3.9~), libp11-kit0 (>= 0.25.1), libtasn1-6 (>= 4.14), libunistring5 (>= 1.1)`

- BUILT: `libc6`, `libgmp10` (2:6.3.0+dfsg-2ubuntu6.1, W2 target-libs).
- **SHARED / MISSING** (not this queue): `libhogweed6t64`/`libnettle8t64` (nettle),
  `libidn2-0`, `libp11-kit0`, `libtasn1-6`, `libunistring5`.
- For apt's build, the shared-deps agent must also supply **`libgnutls28-dev`** in the
  target sysroot (and, for clean Build-Depends closure, its Depends:
  `libgnutls-dane0t64`, `libgnutls-openssl27t64`, `libgnutls30t64`, `libidn2-dev`,
  `libp11-kit-dev`, `libtasn1-6-dev`, `nettle-dev`, plus `libc6-dev`). Do not duplicate
  this work in the apt queue.
- `libedit` is owned by shared-deps but is **not** in apt's/gnutls's dependency closure
  shown here; no apt-specific need identified.

## 3. Build dependency gaps vs target sysroot and host

### 3.1 Target sysroot (`data/processed/w3-build/target-sysroot`)

Checked file presence directly:

| Needed by apt build | State in target sysroot | Evidence / action |
|---|---|---|
| `libc6-dev` | Present | W2 glibc stage2 / W3 sysroot |
| `libbz2-dev` | Present | `usr/include/bzlib.h`, libs |
| `libgcrypt20-dev` | Present | `usr/include/gcrypt.h`, libgcrypt.pc |
| `liblz4-dev` | Present | `usr/include/lz4.h`, liblz4.pc |
| `liblzma-dev` | Present | `usr/include/lzma.h`, liblzma.pc |
| `libzstd-dev` | Present | `usr/include/zstd.h`, libzstd.pc |
| `zlib1g-dev` | Present | `usr/include/zlib.h`, zlib.pc |
| `libsystemd-dev` | Present | `usr/include/systemd/`, libsystemd.pc |
| `libudev-dev` | Present | `usr/include/libudev.h`, libudev.pc |
| `libseccomp-dev` | **Present (8-extra; not required by arch restriction)** | `usr/include/seccomp.h`, libseccomp.pc; CMake will auto-enable seccomp unless disabled. Decision required. |
| `libdb-dev` / `libdb5.3-dev` | **MISSING** | Need build `db5.3 5.3.28+dfsg2-7` (+ `db-defaults 1:5.3.21ubuntu2` for the `libdb-dev` name). CMake `FindBerkeley` requires `db.h` and `libdb`; target `libdb5.3-dev` installs `/usr/include/db.h` as the amd64 package does. |
| `libxxhash-dev` | **MISSING** | Need build `xxhash 0.8.2-2build1`; supplies `xxhash.h`, `libxxhash.pc`, libxxhash. CMake `find_package(XXHASH REQUIRED)`. |
| `libgnutls28-dev` | **MISSING** | Shared-deps agent (gnutls28). CMake `find_package(GnuTLS)` is optional but Build-Depends and Ubuntu binary Depends require it. |
| `libstdc++-13-dev` / `libgcc-13-dev` | not extracted into target sysroot | **Not a blocker for apt**: host cross `g++-13` provides target C++ headers/runtime (`/usr/loongarch64-linux-gnu/include/c++/13`, `/usr/lib/gcc-cross/loongarch64-linux-gnu/13/libstdc++.so`; preprocessing test `rc=0`). W2 built `libstdc++-13-dev` and `libgcc-13-dev`; extract them only if project convention requires sysroot-local C++ dev files. |
| `libcap2`/other libraries | Not apt build deps | No action. |

### 3.2 Host tools and build-profile/test details

Host tool inventory (read-only `dpkg-query` / `command -v`):

| Tool/package | apt build need | Host state | Notes |
|---|---|---|---|
| `dpkg-dev` | required `>= 1.22.5` | Present `1.22.6ubuntu6.7` | Satisfies both constraint entries |
| `debhelper` | `debhelper-compat (= 12)` | Present `13.14.1ubuntu5`; provides compat 9-13 | Satisfied |
| `cmake` | required `>= 3.4` | Present `3.28.3-1build7` | |
| `ninja-build` | required | Present `1.11.1-2` | |
| `gettext` / `msgfmt` | required `>= 0.12` | Present `0.21-14ubuntu2` | |
| `pkg-config` | required | Present via `pkgconf 1.8.1-2build1` | Wrapper issue: `/usr/bin/loongarch64-linux-gnu-pkg-config` absent; workspace wrapper not picked up by debhelper cross mode unless patched. |
| `perl` | CMake `find_package(Perl REQUIRED)` | Present `5.38.2-3.2ubuntu0.9` | Host tool |
| `triehash` | **unconditional** | **MISSING** (`command -v triehash` fails) | Must be supplied workspace-locally (or lead-approved host change, which current constraints forbid). Source `triehash 0.3-3` fetched. |
| `po4a` | `<!nodoc>` only | Present `0.69-1` | Skipped by apt under nodoc |
| `docbook-xml`, `docbook-xsl`, `xsltproc` | `<!nodoc>` only | NOT installed | Skipped by nodoc; needed only for docs |
| `googletest` / `libgtest-dev` | `<!nocheck>` only | NOT installed | Skipped by nocheck |
| `doxygen`, `graphviz`, `w3m` | Build-Depends-Indep `<!nodoc>` | NOT installed | Skipped by nodoc; also skipped by `-B` |
| `gnupg`, `debian-keyring` | ubuntu-keyring build | Present `gnupg 2.4.4-2ubuntu17.6`, `debian-keyring 2023.12.24`; `/usr/share/keyrings/debian-keyring.gpg` present | For ubuntu-keyring `checkkeyrings` |
| `fakeroot`, `quilt` | W2 gcc-14 / dpkg-buildpackage | Present | W2 precondition check passes |
| `g++-13`, `g++-13-loongarch64-linux-gnu` etc. | cross compilation | Present (host native g++ 13.3.0; cross g++-13 and cross `libstdc++-13-dev-loong64-cross`) | apt C++ compile path |
| `g++-14` native / `g++-14-loongarch64-linux-gnu` / `gnat-14` / `gdc-14` / `cargo` | gcc-14 Build-Depends | NOT installed; `gcc-14-loongarch64-linux-gnu` (C) is installed | gcc-14 build risk (section 4.3) |

Bootstrap/profile and test-skip conventions:

- `scripts/bootstrap/build-w3-simple.sh` defaults both `DEB_BUILD_PROFILES` and
  `DEB_BUILD_OPTIONS` to `nocheck nodoc`; it exports the target sysroot, cross
  CPPFLAGS/LDFLAGS, `QEMU_LD_PREFIX`, and prepends
  `reports/work/toolchain-cross-bin` to `PATH`. It invokes
  `dpkg-buildpackage -a loong64 -d -b|-B -uc -us -jN`.
- apt's rules check `DEB_BUILD_OPTIONS` for `nocheck` (tests off) and
  `DEB_BUILD_PROFILES` for `nodoc` (docs off); both are set by default. Do not remove
  either while producing M2 apt; without `nodoc`, `po4a`, docbook, xsltproc, doxygen,
  graphviz, w3m (all absent host tools) become requirements.
- `pkg.apt.ci` is not enabled; hence `dpkg-dev >= 1.22.5` applies. There is no reason to
  enable it.
- `-B` (`W3_ARCH_ONLY=1`) skips arch-all packages (apt-transport-https, docs); apt's
  apt-doc/libapt-pkg-doc already have `Build-Profiles: <!nodoc>`. Use `-B` for the
  minimal apt build unless apt-transport-https is explicitly wanted.
- Tests: apt's `WITH_TESTS=OFF` under nocheck; no test suite is run. The source lists
  autopkgtest tests/triggers but those require gnupg/gpgv/gpg, python3-apt, g++, etc.
  and are out of scope for this package build. If tests are later desired, profile and
  host-tool requirements must be re-evaluated.
- For `db5.3`, add the **`pkg.db5.3.notcl`** build profile to skip `tcl`/`tcl-dev` and
  Tcl bindings/tests (`--disable-tcl`); `nocheck` also disables its C test suite.
  Otherwise the unqualified `tcl-dev <!pkg.db5.3.notcl>` Build-Depends would require a
  target Tcl dev package that is not built.
- For `gnupg2`, `nocheck` skips `openssh-client` and tests; `-B` skips
  Build-Depends-Indep mingw packages and the arch-all `gnupg-l10n`. A minimal gpgv-only
  patch is still needed (section 5).
- `ubuntu-keyring`: `checkkeyrings` is a `binary` prerequisite, **not** a dh test, so it
  always runs even with nocheck; host prerequisites are present.
- `xxhash`: `debian/rules` overrides `dh_auto_test` to a no-op; build itself is simple.
- `build-w3-simple.sh` locates the dsc at
  `data/raw/w3/<source>/<source>_<ver>.dsc`; **pass versions without the epoch** in the
  build spec because Debian dsc filenames strip epochs (existing W3 examples: `libcap2`
  is `1:2.66-5ubuntu2.4` in metadata but its dsc/deb filenames are
  `libcap2_2.66-5ubuntu2.4.*`; `libxcrypt` similarly). For `db-defaults` pass
  `db-defaults:5.3.21ubuntu2`, not `1:5.3.21ubuntu2`.
- `build-w3-simple.sh` reuses an existing `data/processed/w3-build/<pkg>/src` tree if
  present and truncates `W3_LOG` on each invocation. Use one log per package/run and
  check the source tree version before rebuilding; if a previous build tree is stale,
  lead must coordinate cleanup (do not delete data casually).
- `build-w2.sh` for gcc-14 uses `data/raw/w2` and `data/processed/w2-build[...]/gcc-14`,
  runs `dpkg-buildpackage -a loong64 -d -b -uc -us -jN` with
  `DEB_BUILD_OPTIONS="nocheck nodoc nolang=fortran,objc,obj-c++"`, and its default
  target sysroot is `data/processed/w2-build/target-sysroot`. Run it in a clean
  environment (do not inherit the W3 `TARGET_SYSROOT`).

### 3.3 Build-dependency gap summary for apt

Must be present before apt can build cleanly (beyond already available libs):

1. **Host:** a `triehash` executable (workspace-local extraction recommended).
2. **Host:** resolve CMake cross re-rooting and `PKG_CONFIG_EXECUTABLE` issue via an
   apt bootstrap patch or equivalent; otherwise FindBerkeley/FindXXHASH/pkg-config will
   use the wrong paths or fail.
3. **Target sysroot:** `libdb5.3-dev` (from `db5.3`), `libxxhash-dev` (from `xxhash`),
   `libgnutls28-dev` (from shared-deps `gnutls28`).
4. **Decision:** enable or disable apt seccomp (`CMAKE_DISABLE_FIND_PACKAGE_SECCOMP`);
   current sysroot auto-enables it.
5. **Runtime later (not build-time):** `gpgv`, `ubuntu-keyring`, `libgcc-s1`,
   `libstdc++6`, `libgnutls30t64`, `libxxhash0`, plus `gpgv`'s `libassuan0` and
   `libnpth0t64`. For `apt-utils`: `libdb5.3t64`.

## 4. Compiler runtime target packages

### 4.1 Which source builds `libgcc-s1`, `libstdc++6`, `libcc1-0`?

From `noble-updates_main_amd64_Packages.xz` (`Source:` fields) and
`noble-updates_main_Sources.gz` (`Binary:` fields), the answer is **gcc-14**, version
**14.2.0-4ubuntu2~24.04.2**:

| Binary package | Source field | Version | Depends (amd64 index) | Project state |
|---|---|---|---|---|
| `libgcc-s1` | `gcc-14` | `14.2.0-4ubuntu2~24.04.2` | `gcc-14-base (= ...), libc6 (>= 2.35)`; Provides `libgcc1` | **MISSING** native |
| `libstdc++6` | `gcc-14` | `14.2.0-4ubuntu2~24.04.2` | `gcc-14-base (= ...), libc6 (>= 2.38), libgcc-s1 (>= 4.3)` | **MISSING** native |
| `libcc1-0` | `gcc-14` | `14.2.0-4ubuntu2~24.04.2` | `gcc-14-base (= ...), libc6 (>= 2.15), libgcc-s1 (>= 3.0), libstdc++6 (>= 5.2)` | **MISSING** native |
| `gcc-14-base` | `gcc-14` | `14.2.0-4ubuntu2~24.04.2` | (arch base package; `Multi-Arch: same`) | **MISSING** native |

`gcc-13` (13.3.0-6ubuntu2~24.04.2) produces `libgcc-13-dev`,
`libstdc++-13-dev`, and the gcc-13 compiler packages, but **not** `libgcc-s1`,
`libstdc++6`, or `libcc1-0`. W2's gcc-13 build logs/artifacts confirm these three are
absent. The existing gcc-13 binary `gcc-13-loongarch64-linux-gnu` even declares
`libcc1-0`, `libgcc-s1-loong64-cross`, and `libstdc++6:loong64` dependencies, so the
gcc-13 package set is not a clean native closure either.

The target rootfs (`data/processed/rootfs-w3-boot/etc/w3-bootstrap-inputs.txt`) records
`libgcc-s1-loong64-cross`, `libstdc++6-loong64-cross`, `libatomic1-loong64-cross`,
`libgomp1-loong64-cross`, and `libitm1-loong64-cross` as bootstrap inputs from
`data/raw/w3/runtime-cross/`. Their controls are:

- `libgcc-s1-loong64-cross 14.2.0-4ubuntu2~24.04cross1`: `Architecture: all`,
  `Provides: libgcc-s1-loong64-dcv1, libgcc1-loong64-cross (= 1:14.2.0-4ubuntu2~24.04)`,
  Depends on `gcc-14-cross-base-ports` and `libc6-loong64-cross`; **does not provide
  `libgcc-s1`**.
- `libstdc++6-loong64-cross 14.2.0-4ubuntu2~24.04cross1`: `Architecture: all`,
  `Provides: libstdc++6-loong64-dcv1`; **does not provide `libstdc++6`**.

So cross runtime packages can supply the shared objects needed to execute target
binaries in a bootstrap rootfs, but dpkg cannot satisfy apt's
`Depends: libgcc-s1`, `Depends: libstdc++6` with them.

### 4.2 Can apt be built/tested before these are built, and what exactly blocks a minimal apt run?

- **Build:** Yes, in principle. The existing cross toolchain (`gcc-13` / `g++-13` target
  cross) has its own target headers and runtime on the host (`libstdc++-13-dev-loong64-cross`
  installed; `g++ -print-file-name=libstdc++.so` returns
  `/usr/lib/gcc-cross/loongarch64-linux-gnu/13/libstdc++.so`; C++ preprocessing works).
  Apt's CMake build can produce `.deb` files without native `libgcc-s1`/`libstdc++6`
  packages. This is independent of the CMake cross/root-path and triehash blockers in
  section 3, which must be resolved first.
- **Test as a normal dpkg-installed package:** **No.** Apt's own control has hard
  dependencies `libgcc-s1 (>= 3.3.1)` and `libstdc++6 (>= 13.1)`, and so does
  `libapt-pkg6.0t64`. With no native packages named `libgcc-s1`/`libstdc++6` (the
  cross-runtime packages do not Provide those names), `dpkg -i apt_...deb` will fail
  dependency checks unless `--force-depends` is used. `--force-depends` is not an
  acceptable answer and would leave `dpkg --audit` non-clean.
- **Non-dpkg smoke:** One could unpack the apt `.deb` files with `dpkg-deb -x` into a
  rootfs that already carries the cross-runtime `libstdc++.so.6`/`libgcc_s.so.1`, and
  execute `apt-get --version` under qemu-user or the VM. That is only a smoke test of
  binary startup; it is **not** a valid apt install/use closure and must not be reported
  as M2 apt verification.
- **Exact minimal-run blockers** (all must be resolved before a clean apt rootfs):
  1. **Build-time / own source:** build `apt` -> `apt` + `libapt-pkg6.0t64`
     (+ `apt-utils` if desired).
  2. **Native compiler runtime:** build `gcc-14` -> install `libgcc-s1` (>= 3.3.1),
     `libstdc++6` (>= 13.1), `gcc-14-base` (= 14.2.0-4ubuntu2~24.04.2). These are hard
     runtime deps of apt and libapt-pkg. `libcc1-0` is **not** an apt runtime dep; it is
     also produced by gcc-14 and needed for the GCC package closure.
  3. **Hard apt deps not yet built:** `gpgv` (from `gnupg2`), `ubuntu-keyring`,
     `libgnutls30t64` (from `gnutls28`; shared-deps agent).
  4. **Hard libapt-pkg dep not yet built:** `libxxhash0` (from `xxhash`).
  5. **gpgv's hard deps not yet built:** `libassuan0`, `libnpth0t64`.
  6. **If `apt-utils` is included:** `libdb5.3t64` (from `db5.3`).
  7. Already built and needed: `libc6`, `libapt` deps `libbz2-1.0`, `libgcrypt20`,
     `libgpg-error0`, `liblz4-1`, `liblzma5`, `libsystemd0`, `libudev1`, `libzstd1`,
     `zlib1g`, `base-passwd`, `dpkg` (for libapt-pkg's Breaks check), `libseccomp2`
     (if seccomp remains enabled).
  8. If apt is built without GnuTLS/seccomp/systemd/udev/zstd dev libs, its generated
     `Depends` may drop one or more of those; that would be a feature/metadata
     deviation from the Ubuntu package, not a solution. For closure parity, supply the
     target dev libs from section 3.

### 4.3 gcc-14 build route already present in the repo

Good news: `data/raw/w2` already contains the full gcc-14 source
(`gcc-14_14.2.0-4ubuntu2~24.04.2.dsc`, debian tar, and 97 MB orig tar; downloaded
2026-12-26), and `scripts/bootstrap/build-w2.sh` has a `gcc-14` step
(`--with-gcc14` in the full sequence, or `--only gcc-14`). The W2 docs
(`docs/work/toolchain.md`) already state that gcc-14 was deferred by lead and that the
host lacks `g++-14`, `gnat-14`, `gdc-14`, `cargo`, and the `g++-14-loongarch64-linux-gnu`
cross compiler; it notes gcc-14's rules fall back `CXX` to the installed `g++-13`
(unverified for a full build). `gcc-14` also has a much larger Build-Depends set than
gcc-13.

Observed host state:

- `gcc-14-loongarch64-linux-gnu 14.2.0-4ubuntu2~24.04cross1` installed;
- **no** `g++-14-loongarch64-linux-gnu`, no native `g++-14`, no `gnat-14`/`gdc-14`/`cargo`;
- native `g++` is 13.3.0; cross `g++-13` 13.3.0.
- `build-w2.sh --only gcc-14` uses `-d` (skips Build-Depends) and
  `DEB_BUILD_OPTIONS="nocheck nodoc nolang=fortran,objc,obj-c++"`; preconditions
  debhelper/quilt/fakeroot are satisfied.

Expected output package names from gcc-14 (confirm after build):
`gcc-14-base`, `libgcc-s1`, `libstdc++6`, `libcc1-0` at
`14.2.0-4ubuntu2~24.04.2`, plus `libstdc++-14-dev` etc. Only the first four are needed
for apt's runtime closure (libcc1-0 is not apt-needed). This route is high-effort and
must not be started as a side effect of other builds; coordinate resources (risk R14:
~7 GiB host memory; use low `JOBS`, e.g. 2).

If `build-w2.sh --only gcc-14` fails on missing host language frontends/tools, do not
install host packages under the current constraints; record the exact failing
dependency/step for lead and consider adding the language to `nolang` or a narrow
bootstrap patch rather than altering the host.

## 5. Recommended dependency-ordered next build queue

Already downloaded by this analysis (no builds):
`apt 2.8.4ubuntu0.1`, `ubuntu-keyring 2023.11.28.1`, `gnupg2 2.4.4-2ubuntu17.7`,
`xxhash 0.8.2-2build1`, `db5.3 5.3.28+dfsg2-7`, `db-defaults 5.3.21ubuntu2`,
`triehash 0.3-3`, `libassuan 2.5.6-1build1`, `npth 1.6-3.1build1` into
`data/raw/w3/<source>/`. gcc-14 source is already under `data/raw/w2/`.
Shared deps (gnutls28 and its runtime deps, including gmp/nettle/idn2/unistring/
tasn1/p11-kit/libedit) are **not** fetched by this analysis; they belong to the
shared-deps agent.

Suggested log naming below uses `reports/work/m2-<pkg>-build.log`;
`build-w3-simple.sh` truncates the log at start, so use one log per run.

### 5.1 Preparation (lead; not executed by this task)

1. **Workspace-local `triehash`** (host install forbidden; source fetched). This
   extracts the Perl script only; it does not build a package:

   ```bash
   cd /data/dsh/ubuntu-loongarch64
   mkdir -p data/processed/m2-tools/triehash/usr/bin
   tar -xJf data/raw/w3/triehash/triehash_0.3.orig.tar.gz \
     -O triehash-0.3/triehash.pl > data/processed/m2-tools/triehash/usr/bin/triehash
   chmod 0755 data/processed/m2-tools/triehash/usr/bin/triehash
   export PATH="$PWD/data/processed/m2-tools/triehash/usr/bin:$PATH"
   ```

   Stop if the script is not executable or `triehash --help` does not run (it needs
   host Perl, present). Do not copy it to `/usr/bin` on the host.

2. **Apt CMake cross bootstrap patch / flags**: add the flags from section 1.5 to
   apt's `debian/rules` (or otherwise arrange them) before building apt. In particular,
   `PKG_CONFIG_EXECUTABLE` must point to
   `reports/work/toolchain-cross-bin/loongarch64-linux-gnu-pkg-config` and
   `CMAKE_FIND_ROOT_PATH` must point to `$TARGET_SYSROOT`. Decide whether to pass
   `-DCMAKE_DISABLE_FIND_PACKAGE_SECCOMP=TRUE` (recommended if retaining the current
   "apt seccomp deferred" decision; note the sysroot currently enables it otherwise).
   This is a source-patch/manual decision for lead; this analysis did not modify apt's
   or project scripts.

3. **After the dev packages are built**, stage target dev packages into the shared
   target sysroot (coordinate with lead under R17; this analysis did not modify it):

   - `data/processed/w3-build/db5.3/libdb5.3-dev_5.3.28+dfsg2-7_loong64.deb`
   - `data/processed/w3-build/xxhash/libxxhash-dev_0.8.2-2build1_loong64.deb`
   - `libgnutls28-dev` (+ its dev dependencies as needed) from the shared-deps agent.

   Do not stage host amd64 `.deb` files. Verify `$S/usr/include/db.h`,
   `$S/usr/include/xxhash.h`, and `$S/usr/lib/loongarch64-linux-gnu/pkgconfig/libxxhash.pc`
   / `gnutls.pc` exist before apt configure.

### 5.2 Ordered build queue

| Order | Package (local index version) | Owner | Build command (spec uses version without epoch for dsc lookup) | Expected outputs under `data/processed/...` |
|---|---|---|---|---|
| 1 | `ubuntu-keyring 2023.11.28.1` | lead/buildfarm | `W3_LOG=$PWD/reports/work/m2-ubuntu-keyring-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh ubuntu-keyring:2023.11.28.1` | `w3-build/ubuntu-keyring/ubuntu-keyring_2023.11.28.1_all.deb` |
| 2 | `xxhash 0.8.2-2build1` | lead/buildfarm | `W3_LOG=$PWD/reports/work/m2-xxhash-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh xxhash:0.8.2-2build1` | `w3-build/xxhash/libxxhash0_..._loong64.deb`, `libxxhash-dev_..._loong64.deb`, `xxhash_..._loong64.deb` |
| 3 | `db5.3 5.3.28+dfsg2-7` | lead/buildfarm | `DEB_BUILD_PROFILES='nocheck nodoc pkg.db5.3.notcl' W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-db5.3-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh db5.3:5.3.28+dfsg2-7` | `w3-build/db5.3/libdb5.3t64_..._loong64.deb`, `libdb5.3-dev_..._loong64.deb`, `libdb5.3++t64`, `libdb5.3++-dev`, `db5.3-util` (doc skipped by `-B`) |
| 4 | `db-defaults 1:5.3.21ubuntu2` | lead/buildfarm | `W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-db-defaults-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh db-defaults:5.3.21ubuntu2` (no epoch in spec) | `w3-build/db-defaults/libdb-dev_5.3.21ubuntu2_loong64.deb`, `libdb++-dev_...`; `db-util` skipped by `-B` |
| 5 | `libassuan 2.5.6-1build1` | lead/buildfarm | `W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-libassuan-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh libassuan:2.5.6-1build1` | `w3-build/libassuan/libassuan0_...`, `libassuan-dev_...` |
| 6 | `npth 1.6-3.1build1` | lead/buildfarm | `W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-npth-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh npth:1.6-3.1build1` | `w3-build/npth/libnpth0t64_...`, `libnpth0-dev_...` |
| 7 | `gnupg2 2.4.4-2ubuntu17.7` (gpgv) | lead/buildfarm (minimal-gpgv patch owner) | **After a minimal-gpgv bootstrap patch**; otherwise stock `build-w3-simple.sh gnupg2:2.4.4-2ubuntu17.7` will require the full dev closure (libksba-dev, libldap2-dev, libsqlite3-dev, libusb-1.0-0-dev, libgnutls28-dev, ...) and will fail under current sysroot. Command once patched: `W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-gnupg2-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh gnupg2:2.4.4-2ubuntu17.7` | `w3-build/gnupg2/gpgv_2.4.4-2ubuntu17.7_loong64.deb` (+ any minimal extra packages); do not accept a build that silently omits gpgv or leaves missing shlibs |
| 8 | shared-deps branch: `gnutls28 3.8.3-1.1ubuntu3.6` and its deps | **shared-deps agent (do not duplicate)** | agent-owned; target needs `libgnutls30t64` + `libgnutls28-dev` in sysroot; runtime closure includes `libhogweed6t64`, `libidn2-0`, `libnettle8t64`, `libp11-kit0`, `libtasn1-6`, `libunistring5` (and `libgmp10` already built) | `w3-build/gnutls28/...` and dependency packages |
| 9 | `gcc-14 14.2.0-4ubuntu2~24.04.2` runtime | lead/toolchain-eng (not shared-deps) | `env -u TARGET_SYSROOT -u DEB_BUILD_PROFILES -u DEB_BUILD_OPTIONS JOBS=2 scripts/bootstrap/build-w2.sh --execute --only gcc-14 > reports/work/m2-gcc-14-build.log 2>&1` (or `--with-gcc14` sequence); uses `data/raw/w2` | `w2-build/gcc-14/libgcc-s1_..._loong64.deb`, `libstdc++6_..._loong64.deb`, `libcc1-0_..._loong64.deb`, `gcc-14-base_..._loong64.deb` + compiler packages; confirm these four explicitly |
| 10 | `apt 2.8.4ubuntu0.1` | lead/buildfarm | After items 1-6/8, triehash prep, CMake patch, and sysroot staging: `W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/m2-apt-build.log W3_JOBS=2 scripts/bootstrap/build-w3-simple.sh apt:2.8.4ubuntu0.1` | `w3-build/apt/apt_2.8.4ubuntu0.1_loong64.deb`, `libapt-pkg6.0t64_..._loong64.deb`, `apt-utils_..._loong64.deb`, `libapt-pkg-dev_..._loong64.deb` |
| 11 | apt/dpkg closure test | qa/lead, **only on loongson VM** | Build a rootfs layer with the built runtime closure; then in the VM run dpkg/apt tests (not on x86, not with --force-depends). This report did not run it. | logs under `reports/work/`; `dpkg --audit` clean and apt install evidence in the VM |

Notes on specific rows:

- **Row 1 `ubuntu-keyring`**: default `-b` builds the arch-all package. If
  `checkkeyrings` fails, stop; do not bypass it. Host has the required gnupg and
  debian-keyring files.
- **Row 2 `xxhash`**: `libxxhash-dev` must be staged into the target sysroot. The
  package's CMake detect uses pkg-config plus find_path/find_library; the workspace
  pkg-config wrapper path issue must still be fixed for apt's configure.
- **Row 3 `db5.3`**: the `pkg.db5.3.notcl` profile is important; otherwise Build-Depends
  wants target `tcl-dev` and configure builds Tcl bindings. `nocheck` disables the
  test suite. Source build system uses `libtoolize`/`autoconf` on the host (present);
  cross build skips the host-only db signature self-check via
  `DEB_HOST_ARCH != DEB_BUILD_ARCH`.
- **Row 4 `db-defaults`**: this produces the named `libdb-dev` metapackage; its dsc
  version in local metadata is `1:5.3.21ubuntu2` but the file/dsc name has no epoch.
  The apt build only needs the real `libdb5.3-dev` files for CMake, but producing
  `libdb-dev` keeps the later clean build-dependency closure honest.
- **Row 5/6**: `libassuan0`/`libassuan-dev` and `libnpth0t64`/`libnpth0-dev` are needed
  for gpgv's runtime/build; `libassuan` needs target `libgpg-error-dev` (already
  present), and both are simple autotools builds.
- **Row 7 gpgv**: minimal path recommended. The gpgv package itself is an arch package;
  `-B` avoids mingw indep builds and `gnupg-l10n`. The Debian rules' reference
  "gpgv-udeb" configuration disables `gpgtar bzip2 gpgsm scdaemon dirmngr doc tofu exec
  ldap gnutls sqlite libdns keyboxd`; a minimal patch should ensure the **normal gpgv**
  package is produced with its required runtime deps (`libassuan0`, `libnpth0t64`,
  `libgcrypt20`, `libgpg-error0`, `libbz2-1.0`, `zlib1g`, `libc6`). A stock full gnupg2
  build would additionally require target dev packages:
  `libassuan-dev`, `libksba-dev` (libksba 1.6.6-1build1),
  `libldap2-dev` (openldap 2.6.10+dfsg-0ubuntu0.24.04.1, plus runtime `libldap2`),
  `libnpth0-dev`, `libsqlite3-dev` (sqlite3 3.45.1-1ubuntu2.12),
  `libusb-1.0-0-dev` (2:1.0.27-1), `libreadline-dev` (present), `libgnutls28-dev`
  (shared), `libgpg-error-dev`/`libgcrypt20-dev`/`libbz2-dev`/`zlib1g-dev` (present);
  host build tools missing include `gpgrt-tools` (project has a `gpgrt-config` wrapper)
  but automake/autopoint/autoconf/gettext/file/pkg-config/texinfo are present. This is
  much more work than gpgv-only; do not attempt the full suite unless the lead wants
  the whole gnupg toolset.
- **Row 8 shared**: apt's build should not proceed without `libgnutls28-dev` if parity
  with Ubuntu's `apt` Depends is required. If the shared agent is late, apt could be
  compile-tested without GnuTLS, but then its libapt/apt Depends and HTTPS capability
  would differ; treat that as an interim experiment, not a closure result.
- **Row 9 gcc-14**: not a `build-w3-simple.sh` package because the source and step live
  in W2. Run in a fresh environment so the W3 `TARGET_SYSROOT` does not leak. It can run
  in parallel with rows 1-8 only if resources allow; it is not needed to compile apt
  but is mandatory before a clean dpkg-installed apt. W2's source tree may be incomplete
  if the earlier W2 process used a different build root; `--only gcc-14` will unpack
  from `data/raw/w2` when `data/processed/w2-build/gcc-14/src` is absent.
- **Row 10 apt**: `W3_ARCH_ONLY=1` is recommended. `apt-transport-https` and docs are
  not needed; `apt` provides the transitional name. If `W3_ARCH_ONLY` is omitted,
  `-b` builds apt-transport-https (needs only apt, no extra target deps) but still
  skips doc packages via `nodoc`. Do not run apt configure before the CMake patch and
  target sysroot staging; do not run it with `-d` failure hidden (the script uses `-d` by
  design).

### 5.3 Stop conditions and validation gates

Per build:

- Stop if `build-w3-simple.sh` prints `MISSING DSC ...` (check epoch in build spec;
  dsc names strip epochs) or `UNPACK FAIL`.
- Stop if the log's final `===== EXIT <pkg> rc=<n> =====` is non-zero. Do not paper
  over with `--force-depends`, `-d` changes, or host package installs.
- Stop if the expected target `.deb` list is not produced (especially `libgpg-error`/
  `libxxhash`, `libdb5.3t64/dev`, `libassuan0`, `libnpth0t64`, `gpgv`,
  `libgnutls30t64/dev`, `libgcc-s1`, `libstdc++6`, `apt`, `libapt-pkg6.0t64`).
- Stop immediately before apt if any of these is missing/failed: triehash executable,
  CMake cross-root patch/flag decision, target `db.h`/`xxhash.h`/`gnutls.h` plus `.pc`
  files, or seccomp decision.
- Check generated control metadata after each runtime build with
  `dpkg-deb -f <deb> Package Version Depends` (or `dpkg-deb -I`); note that
  `${shlibs:Depends}` reflects actually linked libs. If an optional target dev lib is
  absent, do not assume the package has the Ubuntu dependency list.

Final acceptance (lead/QA, later, VM only):

- Build a dpkg layer in the loongson VM with the complete runtime closure; verify
  `dpkg --audit` clean, no `--force-depends`, `apt-get --version`, then
  `apt-get update`/install against a local (signed or trusted) repository.
- Keep x86 results as build smoke only, per ADR 0005; do not perform
  dpkg/apt target install tests on the x86 build host.
- Before marking M2 apt done, reconcile README's "libgcc-s1/libstdc++6/libcc1-0"
  wording with the gcc-14 provenance above and record any remaining metadata deviations
  (libc6 missing `libgcc-s1` Depends; W2 gcc-13 package cross-deps) in the risk/backlog
  records.

## 6. Source-download checks performed

All source downloads used the repo helper `scripts/bootstrap/fetch-w3-sources.py`
(repo convention) and were checksum-verified by the script against the `.dsc`. No host
package manager was run; host `apt-cache show` was used read-only by the script to
resolve pool directories, and the resolved package versions matched the local indices
for the packages fetched. Proxy check:
`curl -fsSI -x http://192.0.2.11:7890 https://mirrors.aliyun.com/ubuntu/dists/noble/Release`
returned HTTP 200. Both fetch runs exited 0 (`FETCH_RC=0`, `FETCH_EXTRA_RC=0`).

Requested package sources (fetched into `data/raw/w3`, log
`reports/work/m2-apt-fetch.log`):

| Source | Version | Files fetched (primary tar checksum shown) |
|---|---|---|
| `apt` | `2.8.4ubuntu0.1` | `apt_2.8.4ubuntu0.1.dsc`, `apt_2.8.4ubuntu0.1.tar.xz` sha256 `727dc3beaf35623cb49120843b2c0255bd23eeaa00d0481864b2e6e4f50c01e3` |
| `ubuntu-keyring` | `2023.11.28.1` | `ubuntu-keyring_2023.11.28.1.dsc`, `.tar.xz` sha256 `aecd455ae15561371d6e454f121f079f0641d5e1b579a5563a2bc363fc74aa2e` |
| `gnupg2` (binary `gpgv`) | `2.4.4-2ubuntu17.7` | `.dsc`, `gnupg2_2.4.4.orig.tar.bz2` sha256 `67ebe016ca90fa7688ce67a387ebd82c6261e95897db7b23df24ff335be85bc6`, `gnupg2_2.4.4-2ubuntu17.7.debian.tar.xz` |

Additional source packages fetched for the newly identified gaps (all done, not built;
log `reports/work/m2-apt-fetch-extra.log`):

| Source | Version | Files in `data/raw/w3/` |
|---|---|---|
| `xxhash` | `0.8.2-2build1` | dsc, orig tar, debian tar |
| `db5.3` | `5.3.28+dfsg2-7` | dsc, orig tar, debian tar |
| `db-defaults` | `1:5.3.21ubuntu2` (dsc name `5.3.21ubuntu2`) | dsc, native tar (small) |
| `triehash` | `0.3-3` | dsc, `triehash_0.3.orig.tar.gz` (contains `triehash-0.3/triehash.pl`), debian tar |
| `libassuan` | `2.5.6-1build1` | dsc, orig tar(+asc), debian tar |
| `npth` | `1.6-3.1build1` | dsc, orig tar, debian tar |

`gcc-14` source was not re-fetched by this analysis: `data/raw/w2/` already contains the
matching `gcc-14_14.2.0-4ubuntu2~24.04.2.dsc`, debian tar, and orig tar. `gnutls28` and
its shared dependencies were deliberately not fetched (shared-deps agent ownership).

Fetch-script caveats for lead:

- `fetch-w3-sources.py` derives the pool directory from host `apt-cache show` (read-only)
  and constructs the source URL from the supplied version. `Filename` directories and
  versions matched the local indices for all fetched packages, but this is not a
  hermetic use of the project's local index snapshot; a future M3 reproducibility fix
  should read the local indices instead. (Not changed in this task.)
- The script's `source:binary[:version]` parser splits on `:`; passing an epoch in
  `version` breaks it. For `db-defaults` I omitted the version so it used the host
  apt-cache version `1:5.3.21ubuntu2`; for `build-w3-simple.sh`, also omit the epoch in
  the `pkg:ver` spec because dsc names have no epoch. Existing W3 packages with epochs
  (`libcap2`, `libxcrypt`) follow the same filename convention.

No builds, no target sysroot writes, no host package installs, and no git operations
were performed by this analysis. Inspection of source trees was done under `/tmp`;
source downloads are under `data/raw/w3` (gitignored) and the fetch logs are under
`reports/work/`.

## 7. Assumptions, unknowns, and handoff notes

- **No build was executed.** All statements about apt configure flags, gcc-14 build
  behavior, and gpgv-only packaging are based on source/metadata inspection and must be
  validated when the builds run. The two apt CMake issues (triehash, cross pkg-config/
  root path) and the gpgv minimal patch are the main untested items.
- **No loong64 binary Packages index exists.** Runtime constraint versions/dependency
  names are from the amd64 index and source control. Apt's loong64 `Depends` must be
  inspected after building; optional GnuTLS/seccomp/systemd/udev/zstd detections can
  change the generated closure if target dev libs are missing.
- **Shared-deps scope assumed active:** gmp/nettle/libunistring/libidn2/libtasn1/p11-kit/
  gnutls28/libedit. Target apt closure depends on `libgnutls30t64`, `libgnutls28-dev`
  and their runtime deps from that agent; do not duplicate.
- **`gcc-14` runtime is mandatory before apt install**, but not before apt compile.
  The existing README/handoff phrase about "gcc-13's libcc1-0" should be corrected:
  libgcc-s1/libstdc++6/libcc1-0 are gcc-14 outputs. W2's `gcc-14` step/source are
  already present; the host lacks several gcc-14 Build-Depends tools, and the build is
  untested. Build it under a fresh environment (W2 target sysroot), not with the W3
  target sysroot inherited.
- **`libseccomp-dev` auto-enable** is a policy decision. If apt seccomp is to remain
  deferred per ADR 0003, pass `-DCMAKE_DISABLE_FIND_PACKAGE_SECCOMP=TRUE` (or otherwise
  ensure CMake does not find seccomp). If accepted, keep `libseccomp2` in the runtime
  layer and verify apt tests; the current sysroot will enable it by default.
- **`triehash` host gap** cannot be fixed by the project's normal profile options; it is
  unconditional. The workspace-local extraction above (or lead-approved equivalent)
  must happen before apt configure. Do not modify host `/usr` under the current x86
  host constraints.
- **Metadata gaps already known and not introduced here:** built libc6 has no
  `Depends: libgcc-s1` (index has it); W2 gcc-13 compiler packages still carry cross
  runtime dependency names and missing native `libgcc-s1`/`libstdc++6`/`libcc1-0`.
  These are M2 T27 items; apt itself declares the needed runtime deps and the gcc-14
  build is the clean source for them.
- **Suggested source-patch owners (for lead to assign):** apt CMake cross patch
  (`lead`/`buildfarm`), `gnupg2` minimal gpgv patch (`lead`/`buildfarm` or the agent
  assigned T16/T27), gcc-14 runtime build (`toolchain-eng`/lead), shared deps
  (`shared-deps` agent, not this queue). This report only analyzes and proposes; it
  changes no scripts, docs, or target sysroot.
