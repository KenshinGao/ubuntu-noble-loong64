# M2 gcc-14 runtime packages for apt (loong64, Ubuntu Noble)

- Date: 2026-12-27 (Asia/Shanghai)
- Agent: `m2-gcc14`
- Workspace: `/data/dsh/ubuntu-loongarch64` (paths below are repo-relative unless absolute)
- Host: local x86 build host only (no SSH, no Loongson host, no BMC/SOL, no host package manager,
  no host `/etc`/`/usr`/boot/network changes, no shared `target-sysroot`/`target-shlibs.local`
  changes, no README/docs edits)
- **Result: SUCCESS for the apt-required native `libgcc-s1` and `libstdc++6`.** 32 `.deb`
  packages were produced and verified (verification: 0 failed checks, 2 informational
  metadata notes). No blocker remains for apt's runtime dependency names.
- Two caveats are documented below: (a) the packages were produced by a `-nc` packaging
  resume after JIT was disabled (a clean rebuild from the final script is recommended before
  release); (b) some generated `Depends` version bounds differ from the Ubuntu amd64 index
  because of W2 bootstrap shlibs/symbol metadata.

## 1. Source and version

- Source package: **gcc-14 `14.2.0-4ubuntu2~24.04.2`** (Ubuntu Noble updates/security).
- Inputs already present in `data/raw/w2` (verified, hashes below; same values as
  `data/raw/w2/download-list.txt`):
  - `data/raw/w2/gcc-14_14.2.0-4ubuntu2~24.04.2.dsc`
    SHA256 `a9e320890099ff59d9f20deaf2077ef70f33e444dbfb58336212f07577b4b0ad`
  - `data/raw/w2/gcc-14_14.2.0.orig.tar.gz`
    SHA256 `768c314c11eeab56ccebb91eb42ec4a41122fa94f0d83400126401942622197b`
  - `data/raw/w2/gcc-14_14.2.0-4ubuntu2~24.04.2.debian.tar.xz`
    SHA256 `e403415c9a697e50e25ace2a0a0f462a01723bd23825e70e08c31c419564af36`
- Source tree: `data/processed/w2-build/gcc-14/src` (`dpkg-source -x`, unpacked in this task).
- Build output directory: `data/processed/w2-build/gcc-14/`.
- Build mode: `--build=x86_64-linux-gnu --host=loongarch64-linux-gnu
  --target=loongarch64-linux-gnu` (`build_type=cross-build-native`); C/C++ only.
- Target libraries: `data/processed/w2-build/target-sysroot` (loong64 GMP/MPFR/MPC, built
  earlier in W2). `--without-isl --without-system-zlib` and target-lib include/lib paths are
  added by the workspace-local patch below.
- Source-file hashes recorded in `reports/work/m2-gcc14/source-files.sha256`.

### Source/bootstrap patch (build-tree only)

`patches/gcc-14/` does not exist in the shared tree. A copy of the gcc-13
bootstrap-target-libs patch, with an M1/M2 comment, is at
`reports/work/m2-gcc14/gcc-14-bootstrap-target-libs.patch`. It was applied **only** to
`data/processed/w2-build/gcc-14/src/debian/rules2`:

```sh
cd data/processed/w2-build/gcc-14/src
patch -p1 < /data/dsh/ubuntu-loongarch64/reports/work/m2-gcc14/gcc-14-bootstrap-target-libs.patch
```

It adds, for `cross-build-native`:

```make
CONFARGS += \
  --with-gmp-include=$(TARGET_SYSROOT)/usr/include/loongarch64-linux-gnu \
  --with-gmp-lib=$(TARGET_SYSROOT)/usr/lib/loongarch64-linux-gnu \
  --with-mpfr-include=$(TARGET_SYSROOT)/usr/include \
  --with-mpfr-lib=$(TARGET_SYSROOT)/usr/lib/loongarch64-linux-gnu \
  --with-mpc-include=$(TARGET_SYSROOT)/usr/include \
  --with-mpc-lib=$(TARGET_SYSROOT)/usr/lib/loongarch64-linux-gnu \
  --without-isl --without-system-zlib
```

and suppresses the generic `--with-system-zlib` for that build type. The patch file and build
tree are the only places changed; `patches/` was not modified.

## 2. Environment and tool gaps

Host environment (read-only inspection):

- Ubuntu 24.04.3 LTS, kernel `6.8.0-124-generic`, 12 CPUs, 7,264 MiB RAM. Final build used
  `JOBS=3` to stay within the host memory limit alongside other agents' work.
- Installed relevant host packages: `gcc-13`/`g++-13` `13.3.0-6ubuntu2~24.04.2` (native),
  `gcc-14-loongarch64-linux-gnu` `14.2.0-4ubuntu2~24.04cross1`,
  `gcc-13-loongarch64-linux-gnu`, `g++-13-loongarch64-linux-gnu`,
  `libc6-dev-loong64-cross`, `libgcc-s1-loong64-cross`, `libstdc++6-loong64-cross`,
  `gcc-14-base` amd64, `debhelper`, `quilt`, `fakeroot`, `dpkg-dev`, etc.

Tool gaps and handling:

| Gap | Handling |
|---|---|
| No host cross `loongarch64-linux-gnu-g++-14` | Downloaded the Ubuntu Noble amd64 cross packages into the workspace and extracted them; **no host install**. Packages: `g++-14-loongarch64-linux-gnu_14.2.0-4ubuntu2~24.04cross1_amd64.deb` (SHA256 `b3342274109dad57e47d9a987e527d2e55a5b2909946d610fa61a35017f57650`) and `libstdc++-14-dev-loong64-cross_14.2.0-4ubuntu2~24.04cross1_all.deb` (SHA256 `b97c90b31d514339a1b4c3d0122f3b846dfa3d28173173ed757e87895713103b`) from `https://archive.ubuntu.com/ubuntu/pool/universe/g/gcc-14-cross-ports/`. Extracted under `data/processed/w2-build/gcc-14/cross-tools/root`; symlinked the installed cross target headers/libs and GCC-14 libs/libexec into that prefix; wrapper at `reports/work/m2-gcc14/bin/loongarch64-linux-gnu-g++-14`. |
| No native `gcc-14`/`g++-14`, `gnat-14`, `gdc-14`, `cargo`/`rustc` | Not installed. `dpkg-buildpackage -d` skips Build-Depends; `nolang` disables Fortran/ObjC/Obj-C++/Ada/D/M2/Rust/Go. C/C++ and required runtime packages do not need them. |
| `systemtap-sdt-dev`, `libc6-dbg` not installed | Build succeeded without them; not needed for the C/C++ runtime packages. |
| GCC-14's default languages (`c,ada,c++,d,m2,rust`) vs `build-w2.sh` gcc-14 step only passing `nolang=fortran,objc,obj-c++` | First attempt failed at configure: `configure: error: GNAT is required to build ada`. Used `nolang=fortran,objc,obj-c++,ada,d,m2,rust,go` (`jit` added for the final packaging run). **`scripts/bootstrap/build-w2.sh` still needs this fix.** |
| `build-w2.sh --only gcc-14` does not apply the target-libs patch | Applied the workspace patch manually (see section 1); `build-w2.sh` still needs to apply a gcc-14 patch. |
| GCC-14 `build-jit` requires unversioned `loongarch64-linux-gnu-g++` to be GCC 14; shared `reports/work/toolchain-cross-bin/loongarch64-linux-gnu-g++` points to g++-13 | Attempt 2 failed in `build-jit` target libstdc++: `loongarch64-linux-gnu-g++: error: unrecognized command-line option '-std=gnu++26'` (`src/c++23/print.lo`). For the required runtime packages, JIT was disabled (`jit` in `nolang`). Workspace-local unversioned `loongarch64-linux-gnu-{gcc,g++,cpp}` symlinks pointing to GCC 14 were also added in `reports/work/m2-gcc14/bin/` and this directory is now first in `PATH`; JIT can be retried later if its packages are wanted. |

Workspace-local tool preparation is reproducible with
`reports/work/m2-gcc14/prepare-cross-gpp14.sh` (downloads/verifies the two amd64 cross `.deb`s,
extracts them, creates the prefix symlinks and the `g++-14` wrapper). It was executed
successfully and idempotently; the wrapper was tested by compiling and running a loong64 C++
hello. Cross-tool hashes: `reports/work/m2-gcc14/cross-tools.sha256`.

## 3. Commands and attempts

All commands were run on the x86 host with no host package installation. The final build
environment is defined by `reports/work/m2-gcc14/run-gcc14-build.sh`:

```sh
PATH="$REPO/reports/work/m2-gcc14/bin:$REPO/reports/work/toolchain-cross-bin:$PATH"
TARGET_SYSROOT="$REPO/data/processed/w2-build/target-sysroot"
DEB_BUILD_PROFILES="nocheck nodoc"
DEB_BUILD_OPTIONS="nocheck nodoc nolang=fortran,objc,obj-c++,ada,d,m2,rust,go,jit"
dpkg-buildpackage -a loong64 -d -b -uc -us -j3 [ -nc when NO_CLEAN=1 ]
```

Attempt sequence (logs are at repo root `reports/work/`; they are large and match the
`.gitignore` pattern `reports/work/m2-*-build*.log`, i.e. local-only evidence):

| Attempt | Command | Result | Log |
|---|---|---|---|
| 1 | `PATH=reports/work/m2-gcc14/bin:$PATH scripts/bootstrap/build-w2.sh --execute --only gcc-14 --jobs 3` | exit 2. Configure enabled `c,ada,c++,d,m2,rust`; failed: `configure: error: GNAT is required to build ada`. | `reports/work/m2-gcc14-build.log` |
| 2 | `reports/work/m2-gcc14/run-gcc14-build.sh` after applying the target-libs patch, with `nolang=fortran,objc,obj-c++,ada,d,m2,rust,go` and JIT still enabled | exit 2. Main compiler/target libraries built; `build-jit` failed compiling `build-jit/loongarch64-linux-gnu/libstdc++-v3/src/c++23/print.lo`: `error: unrecognized command-line option '-std=gnu++26'` because JIT used unversioned `loongarch64-linux-gnu-g++` -> g++-13. | `reports/work/m2-gcc14-build2.log` |
| 3 (final) | `NO_CLEAN=1 JOBS=3 reports/work/m2-gcc14/run-gcc14-build.sh > reports/work/m2-gcc14-build3-resume.log 2>&1` after adding `jit` to `nolang` and prepending GCC-14 unversioned symlinks | **exit 0**. Reused the completed main build stamp (`stamps/05-build-stamp`) from attempt 2; packaging install/binary steps regenerated with JIT disabled; produced 32 `.deb`. | `reports/work/m2-gcc14-build3-resume.log` |

The final run's warning list includes expected `dpkg-genchanges` warnings for optional
packages not built (`gfortran-14*`/`gobjc-14*` language variants and `libhwasan0`); no
`libgccjit*` packages were built.

Other commands:

```sh
# validate/re-create workspace-local cross g++-14
reports/work/m2-gcc14/prepare-cross-gpp14.sh
# verify outputs
reports/work/m2-gcc14/verify-runtime.sh
# qemu-user smoke test of the built runtime libraries (uses W2 libc6)
reports/work/m2-gcc14/smoke-runtime.sh
```

### Reproducibility caveat

The final packages were produced by a `-nc` packaging resume: the compiler and target
libraries were built in attempt 2 (JIT enabled), then JIT was disabled for packaging in
attempt 3. The generated packages and their ELF contents passed verification, but a clean
from-scratch run of the final script is recommended before formal repository release:

```sh
JOBS=3 reports/work/m2-gcc14/run-gcc14-build.sh > reports/work/m2-gcc14-build4-clean.log 2>&1
```

(Do not pass `NO_CLEAN=1` for the clean run; `dpkg-buildpackage` will clean and rebuild.
The final script uses `nolang=...jit` and the workspace GCC-14 unversioned wrappers.)

## 4. Produced packages

All 32 `.deb` files are in `data/processed/w2-build/gcc-14/` (plus 10 `.ddeb` debug
packages; full list/hashes in `reports/work/m2-gcc14/artifacts.tsv` and
`reports/work/m2-gcc14/artifacts.sha256`). `.changes` and `.buildinfo`:
`data/processed/w2-build/gcc-14/gcc-14_14.2.0-4ubuntu2~24.04.2_loong64.changes` and
`...buildinfo`.

### Required/naturally produced runtime and dev packages

| Package | `.deb` (under `data/processed/w2-build/gcc-14/`) | Size (bytes) | SHA256 | Architecture |
|---|---|---:|---|---|
| `libgcc-s1` | `libgcc-s1_14.2.0-4ubuntu2~24.04.2_loong64.deb` | 115,904 | `5baece28959a21fb1346b9f2e78857a24607af696f1dc753a526823ca17370c3` | `loong64` |
| `libstdc++6` | `libstdc++6_14.2.0-4ubuntu2~24.04.2_loong64.deb` | 825,236 | `53fede71521bb24fca1f48ec631e3d750a63495025462e1cba29277590ef4d1d` | `loong64` |
| `gcc-14-base` | `gcc-14-base_14.2.0-4ubuntu2~24.04.2_loong64.deb` | 47,086 | `cd63108d67e337c787c519abe05a08569d00ba8c2c60e010043f75620cc7be33` | `loong64` |
| `libcc1-0` | `libcc1-0_14.2.0-4ubuntu2~24.04.2_loong64.deb` | 46,998 | `7d1c17943b4e841e05bc19dd6f90cb8cb5da29fdc0fb7b6cdbb77ea201d23c10` | `loong64` |
| `libgcc-14-dev` | `libgcc-14-dev_14.2.0-4ubuntu2~24.04.2_loong64.deb` | 6,714,766 | `8855cdb59999361d7ee6daa296a19be44f6bdf75c4cdd624b20442bcbd1a1520` | `loong64` |
| `libstdc++-14-dev` | `libstdc++-14-dev_14.2.0-4ubuntu2~24.04.2_loong64.deb` | 7,155,874 | `bf00365848d7ed37cd5c64508cdd5b482615a82728c6545b4526e7f570c4fb53` | `loong64` |

All six have `Version: 14.2.0-4ubuntu2~24.04.2` and `Multi-Arch: same`.
Exact Depends/Provides observed (full `dpkg-deb -f` output is in
`reports/work/m2-gcc14/verify-runtime.log`):

- `libgcc-s1`:
  `Depends: gcc-14-base (= 14.2.0-4ubuntu2~24.04.2), libc6 (>= 2.39)`;
  `Provides: libgcc1 (= 1:14.2.0-4ubuntu2~24.04.2)`;
  `Replaces: libgcc1 (<< 1:10)`.
- `libstdc++6`:
  `Depends: gcc-14-base (= 14.2.0-4ubuntu2~24.04.2), libc6 (>= 2.39), libgcc-s1 (>= 3.3.1)`;
  plus `Breaks`/`Replaces`/`Conflicts` for old compilers/scim.
- `libcc1-0`:
  `Depends: gcc-14-base (= 14.2.0-4ubuntu2~24.04.2), libc6 (>= 2.39), libgcc-s1 (>= 3.3.1), libstdc++6 (>= 13.1)`.
- `gcc-14-base`: no `Depends`; `Breaks: gnat (<< 7)`.
- `libgcc-14-dev`:
  `Depends: gcc-14-base (= 14.2.0-4ubuntu2~24.04.2), libgcc-s1 (>= 14.2.0-4ubuntu2~24.04.2),
  libgomp1 (>= 14.2.0-4ubuntu2~24.04.2), libitm1 (>= ...), libatomic1 (>= ...),
  libasan8 (>= ...), liblsan0 (>= ...), libtsan2 (>= ...), libubsan1 (>= ...)`;
  every referenced runtime package was produced in this build.
- `libstdc++-14-dev`:
  `Depends: gcc-14-base (= 14.2.0-4ubuntu2~24.04.2), libgcc-14-dev (= 14.2.0-4ubuntu2~24.04.2),
  libstdc++6 (>= 14.2.0-4ubuntu2~24.04.2), libc6-dev (>= 2.13-0ubuntu6)`;
  `Provides: libstdc++-dev`; `libc6-dev` is in W2 `glibc-stage2`.

Naturally produced GCC-14 runtime libs (all `loong64`, same version):
`libgomp1`, `libitm1`, `libatomic1`, `libasan8`, `liblsan0`, `libtsan2`, `libubsan1`.
Also produced: `gcc-14`, `g++-14`, `cpp-14`, corresponding `-loongarch64-linux-gnu`,
`-for-host`, `-for-build`, `gcc-14-locales`, `gcc-14-plugin-dev`, `gcc-14-doc`, `cpp-14-doc`,
`gcc-14-source`, `libstdc++-14-pic`, `libstdc++6-14-dbg`. Not produced: `libgccjit*`
(JIT disabled), `libhwasan0`/`libquadmath0` (not built by this loong64 configuration), and
all non-C/C++ language packages (Fortran/Ada/D/M2/Rust/Go/ObjC).

### Full `.deb` artifact list

All files are in `data/processed/w2-build/gcc-14/`; SHA256 and Architecture from
`reports/work/m2-gcc14/artifacts.tsv`:

| File | SHA256 | Architecture |
|---|---|---|
| `cpp-14_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `cbf3fdeaa4c102093439ceeefca9fc2cfe1767acfc440d8a5aef1c460036ebb8` | loong64 |
| `cpp-14-doc_14.2.0-4ubuntu2~24.04.2_all.deb` | `23e763fa5fef3bf33abf5e381ebb00840f74409e1da63e7f1a4ed9963aeb3d58` | all |
| `cpp-14-for-build_14.2.0-4ubuntu2~24.04.2_all.deb` | `9cf4065f4b00ad64c17c5239f6de99ac10657b169e2e3aedbaa2ea0ad0ed576e` | all |
| `cpp-14-for-host_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `a5d4c562d924beb9ea3b27411224266d68e5d5d48abe0612f6a10b894ac147c0` | loong64 |
| `cpp-14-loongarch64-linux-gnu_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `3f51b9b1ac9c8eb08bebff5ef26412b85854cc33eca15069679b3994cbf5ce95` | loong64 |
| `g++-14_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `dfa3419d6ca1226f85c67ddc74a8acb1be4e4acde28bb5f9647a35c36ce3e640` | loong64 |
| `g++-14-for-build_14.2.0-4ubuntu2~24.04.2_all.deb` | `b51b2bd2cca902c8e517635a397533eae937683e4bf76cc78f942e52a08117a2` | all |
| `g++-14-for-host_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `bb0707236a387ad4a235104e46b7039306cfed803f3c7a15a2c61020eb440186` | loong64 |
| `g++-14-loongarch64-linux-gnu_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `14612202ea2c6b843d43f638d6f3866e0325b378ae4b9b3f41ef208ea389a44e` | loong64 |
| `gcc-14_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `10204126ab49079e97d8b4ee96857f01fb0c0ceee7a744f1b9e6635c9e3d6a78` | loong64 |
| `gcc-14-base_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `cd63108d67e337c787c519abe05a08569d00ba8c2c60e010043f75620cc7be33` | loong64 |
| `gcc-14-doc_14.2.0-4ubuntu2~24.04.2_all.deb` | `ee521637cb72c6b282f90ba6172784a151797cc54704f9b89ba4eb5844620989` | all |
| `gcc-14-for-build_14.2.0-4ubuntu2~24.04.2_all.deb` | `ed5db63204a2568b49fb363acceb34835899d2ea3564e015607b9e815aaa8d23` | all |
| `gcc-14-for-host_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `59f45efde07dfacdfb4d5a7c4236d4aa5ca7060ca5c7720edd2e4b2a48ec56f6` | loong64 |
| `gcc-14-locales_14.2.0-4ubuntu2~24.04.2_all.deb` | `25c8f350196f5194ad603c702dc5c0a3f87d4e48388cf8390e8a2f95a4d73bcb` | all |
| `gcc-14-loongarch64-linux-gnu_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `31279595381c5177e4c7add9a0853c4a1ae42f6c9acdf818f1a2de2e0b0af79b` | loong64 |
| `gcc-14-plugin-dev_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `9d740c5cbccfe2f4169d22eefe48b8ae7c8ace80e9a9af4778f50a1a71a09360` | loong64 |
| `gcc-14-source_14.2.0-4ubuntu2~24.04.2_all.deb` | `83521bf2871d2c18fd581a979b640d1509af0a52faf9f5ba505e8b7ba312096d` | all |
| `libasan8_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `369167160a54ef39f20f05e468bcab0212d5f4cbc72c2d65fb01417c04094015` | loong64 |
| `libatomic1_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `9ef0eb70fe4e11b1f89a43ff638e5cb62c69d2ba3ddda7d502427b4db19b4672` | loong64 |
| `libcc1-0_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `7d1c17943b4e841e05bc19dd6f90cb8cb5da29fdc0fb7b6cdbb77ea201d23c10` | loong64 |
| `libgcc-14-dev_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `8855cdb59999361d7ee6daa296a19be44f6bdf75c4cdd624b20442bcbd1a1520` | loong64 |
| `libgcc-s1_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `5baece28959a21fb1346b9f2e78857a24607af696f1dc753a526823ca17370c3` | loong64 |
| `libgomp1_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `0b01f7b429c4271022a0271b1b8a306e640c04dd50ccce87b6d43b4c788832b0` | loong64 |
| `libitm1_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `1f6b79dc0bb2846c42b16b41dc0726891a1f9727fe4f5fffb8f05e7323ec713c` | loong64 |
| `liblsan0_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `d165f19cd938147ba14064a9b789a7bfd032de4df65f134c90da0b1ec0853ab1` | loong64 |
| `libstdc++-14-dev_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `bf00365848d7ed37cd5c64508cdd5b482615a82728c6545b4526e7f570c4fb53` | loong64 |
| `libstdc++-14-pic_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `dacfa321cc835d10e37b9e6b31a16e271b4889ffc904ab32499e9c037d84fc24` | loong64 |
| `libstdc++6_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `53fede71521bb24fca1f48ec631e3d750a63495025462e1cba29277590ef4d1d` | loong64 |
| `libstdc++6-14-dbg_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `c24c10efcf7e91db0a39c01d320f0df5ade05f5b1df6855d2d2ae6775a03026d` | loong64 |
| `libtsan2_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `1c997d46f1371bde4b4dc1e4b5fba01e433689ed9f5b68be5662f11f20556e46` | loong64 |
| `libubsan1_14.2.0-4ubuntu2~24.04.2_loong64.deb` | `7c6e1c2b7c97c97977f99cebab37bdf3a683f6bc9e86bf5c940e89d9045b5136` | loong64 |

The 10 `.ddeb` debug packages are interleaved in `artifacts.tsv` (rows 7, 12, 20, 22, 26,
28, 31, 33, 35, 41); their SHA256 is also in `artifacts.sha256`.

## 5. Verification

Main verification command: `reports/work/m2-gcc14/verify-runtime.sh`; full output:
`reports/work/m2-gcc14/verify-runtime.log`. Result:
`RESULT: ALL CHECKS PASSED`, `pass-fail=0`, `informational-notes=2`.

Checks and evidence:

1. **apt runtime names/versions.** Native target packages named `libgcc-s1` and
   `libstdc++6` exist with `Version: 14.2.0-4ubuntu2~24.04.2`, `Architecture: loong64`,
   `Multi-Arch: same`. `dpkg --compare-versions` shows `14.2.0-4ubuntu2~24.04.2 >= 3.3.1`
   and `>= 13.1`, satisfying apt's declared constraints. `libgcc-s1` `Provides: libgcc1
   (= 1:14.2.0-4ubuntu2~24.04.2)`.
2. **Runtime closure.** `libgcc-s1` depends on `gcc-14-base (= version)` and `libc6 (>= 2.39)`;
   `gcc-14-base` is produced here and W2 `libc6` `2.39-0ubuntu8.14` satisfies the
   constraint. `libstdc++6` depends on `gcc-14-base (= version)`, `libc6`, and
   `libgcc-s1`; those constraints are satisfied by the built packages. `libcc1-0`'s
   `gcc-14-base`/`libc6`/`libgcc-s1`/`libstdc++6` constraints are all satisfied.
   `libgcc-14-dev` and `libstdc++-14-dev` have all their package dependencies present in the
   produced set (including `libgomp1`, `libitm1`, `libatomic1`, `libasan8`, `liblsan0`,
   `libtsan2`, `libubsan1`, and W2 `libc6-dev`).
3. **loong64 ELF in `libgcc-s1` and `libstdc++6`.** `dpkg-deb -x` + `file`/`readelf -h`:
   - `libgcc-s1`: `./usr/lib/loongarch64-linux-gnu/libgcc_s.so.1` — `ELF 64-bit LSB shared
     object, LoongArch`, machine `LoongArch`, SONAME `libgcc_s.so.1`, NEEDED
     `libc.so.6`.
   - `libstdc++6`: `./usr/lib/loongarch64-linux-gnu/libstdc++.so.6.0.33` — `ELF 64-bit LSB
     shared object, LoongArch`, machine `LoongArch`, SONAME `libstdc++.so.6`, NEEDED
     `libm.so.6 libc.so.6 ld-linux-loongarch-lp64d.so.1 libgcc_s.so.1`; symlink
     `libstdc++.so.6 -> libstdc++.so.6.0.33`.
   - `libcc1-0`: `libcc1.so.0.0.0` — `ELF 64-bit LSB shared object, LoongArch`, SONAME
     `libcc1.so.0`, NEEDED `libstdc++.so.6 libc.so.6 ld-linux-loongarch-lp64d.so.1
     libgcc_s.so.1`; symlink `libcc1.so.0 -> libcc1.so.0.0.0`.
   - `libstdc++.so.6.0.33` exports GLIBCXX up to `GLIBCXX_3.4.33`.
4. **qemu-user smoke with the built libraries.** `reports/work/m2-gcc14/smoke-runtime.sh`
   extracted W2 `libc6` + the built `libgcc-s1` + the built `libstdc++6` into a temporary
   root, compiled a C++ hello with the workspace cross g++-14, and ran it with
   `qemu-loongarch64-static -L <root> <hello>`; output: `hello cross g++14` (`exit 0`;
   log `reports/work/m2-gcc14/smoke-runtime.log`). `strace` (`smoke-strace.log`) shows the
   loader opened:
   `.../smoke-root/lib/loongarch64-linux-gnu/libstdc++.so.6`,
   `.../smoke-root/lib/loongarch64-linux-gnu/libgcc_s.so.1`, and the built/W2
   `libc.so.6`/`ld-linux`, confirming the built runtime packages were loaded. The temporary
   smoke root was removed after verification; the script recreates it.
5. **Metadata deviations (informational, not functional blockers here).** Compared with the
   Ubuntu Noble amd64 index in `data/raw/ubuntu/noble-updates_main_amd64_Packages.xz`
   (no local loong64 Packages index was available):
   - built `libgcc-s1`/`libstdc++6`/`libcc1-0` use `libc6 (>= 2.39)` where the amd64 index
     has `>= 2.35`/`>= 2.38`/`>= 2.15`. W2 `reports/work/toolchain-cross-bin/target-shlibs.local`
     sets `libc 6 libc6 (>= 2.39)`; built `libc6` `2.39-0ubuntu8.14` satisfies the stricter
     bound. Actual ELF version needs observed: `libgcc_s.so.1` GLIBC_2.36; `libstdc++.so.6`
     GLIBC_2.38.
   - built `libstdc++6` and `libcc1-0` use `libgcc-s1 (>= 3.3.1)` where the amd64 index has
     `>= 4.3`/`>= 3.0`. The built `libstdc++.so.6.0.33` has GNU version-needs on
     `libgcc_s.so.1` including `GCC_4.5.0` (and `GCC_3.3`, `GCC_3.0`, `GCC_4.2.0`), while
     `data/processed/w2-build/gcc-14/src/debian/libgcc-s.symbols` has architecture qualifiers
     that omit `loong64` for `GCC_4.5.0` (and `GCC_3.3.4`); `dpkg-gensymbols` warned about
     these new loong64 symbols. The generated lower bound is therefore weaker than the
     actual symbol requirement/Ubuntu's index. Since this workspace installs the matching
     `libgcc-s1 14.2.0-4ubuntu2~24.04.2`, runtime/apt installation is correct here. Before
     publishing a formal repo, add `loong64` to those symbol architecture qualifiers in
     gcc-14's `debian/libgcc-s.symbols` and repackage (or otherwise emit an appropriate
     `libgcc-s1 (>= 4.5)`/`4.3` constraint).
   - `libcc1-0`'s `libstdc++6 (>= 13.1)` is also stricter than the amd64 index's `>= 5.2`
     (satisfied by built `libstdc++6` 14.2.0).
   The verification script checks the actual constraints against the built package versions
   (all PASS) and prints these differences as notes.
6. **No shared-state modification.** `target-sysroot`, `target-shlibs.local`, `patches/`,
   `docs/`, `README.md`, and `manifests/` were not modified in this task. The downloaded
   cross `.debs` and extracted prefix are under
   `data/processed/w2-build/gcc-14/cross-tools/`; all packages are in their normal
   `data/processed/w2-build/gcc-14/` output directory. No host package was installed.

## 6. Blockers and caveats

No hard blocker remains for the apt-required native `libgcc-s1`/`libstdc++6` packages or
their runtime closure. Residual items:

1. **Reproducibility:** final artifacts came from a `-nc` packaging resume after JIT was
   disabled; run the final script cleanly before formal release (section 3).
2. **Shared script maintenance:** `scripts/bootstrap/build-w2.sh --only gcc-14` as committed
   still fails (Ada enabled) and does not apply the required target-libs patch. Lead should
   update it (suggested changes below).
3. **Workspace tool dependency:** a fresh host needs the cross `g++-14` + `libstdc++-14-dev`
   cross packages extracted workspace-locally (`prepare-cross-gpp14.sh`). No host package
   manager was used.
4. **Optional/full tarball scope not built:** JIT (`libgccjit*`) disabled; non-C/C++
   languages disabled. For those, the host still lacks `g++-14` native, `gnat-14`, `gdc-14`,
   `cargo`/`rustc`, etc., and a strict non-`-d` build would need them (plus possibly
   `libc6-dbg`/`systemtap-sdt-dev`). They are not needed for apt's runtime deps.
5. **Metadata:** two Depends-version deviations described in section 5; review before
   official repository publication.
6. **Integration ownership:** `target-sysroot`, `target-shlibs.local`, W3 rootfs assembly,
   M1-vm dpkg manifest, and apt itself are owned by other agents/lead and were not modified.

## 7. Suggested integration (not performed here)

1. **Move the bootstrap patch into the shared tree (lead):**
   copy `reports/work/m2-gcc14/gcc-14-bootstrap-target-libs.patch` to
   `patches/gcc-14/0001-bootstrap-target-libs.patch` and make the gcc-14 step of
   `scripts/bootstrap/build-w2.sh` apply it after unpack (as the gcc-13 step does through
   its documented patch flow).
2. **Fix `build-w2.sh` gcc-14 options:** change its gcc-14
   `DEB_BUILD_OPTIONS` nolang list to at least
   `nolang=fortran,objc,obj-c++,ada,d,m2,rust,go`; add `jit` too if `libgccjit` is not
   wanted. Document the workspace cross `g++-14` requirement (or the
   `prepare-cross-gpp14.sh` preparation) next to the gcc-14 step.
3. **Bootstrap rootfs (owner of `scripts/bootstrap/assemble-w3-rootfs.sh`):** add native
   runtime extraction, e.g. `$W2/gcc-14/gcc-14-base_*.deb`, `libgcc-s1_*.deb`,
   `libstdc++6_*.deb`, optionally `libcc1-0_*.deb`, `libgcc-14-dev_*.deb`,
   `libstdc++-14-dev_*.deb` and the `libgomp1`/`libitm1`/`libatomic1`/`libasan8`/`liblsan0`/
   `libtsan2`/`libubsan1` runtime libs if the dev packages are included. **Ordering matter:**
   the current script copies `data/raw/w3/runtime-cross` libs into
   `$ROOTFS/usr/lib/loongarch64-linux-gnu` after W2/W3 extraction (around lines 140-148), and
   that cross set contains `libgcc_s.so.1`/`libstdc++.so.6`; either remove those overlapping
   files from the cross-runtime copy for a native rootfs or extract the gcc-14 packages
   after that copy. Do not reintroduce the cross packages into the final repository.
4. **M1-vm dpkg / future dpkg rootfs:** append manifest rows to
   `manifests/w3-dpkg-install-manifest.csv` (current max layer is 5, so a new layer 6 is
   valid; for an apt rootfs put them before any apt installation layer). Minimum rows:
   `gcc-14-base`, `libgcc-s1`, `libstdc++6`, optionally `libcc1-0`, using
   `data/processed/w2-build/gcc-14/<name>_14.2.0-4ubuntu2~24.04.2_loong64.deb` as
   `deb_path` and `loong64` as architecture. `scripts/test/build-m1-vm-dpkg-initramfs.sh`
   reads the manifest and copies the `.deb`s; run the resulting initramfs test in the
   Loongson VM (`scripts/test/m1-vm-dpkg-test.sh`), not on the x86 host. `dpkg-deb -x`
   alone does not populate the dpkg database; use the dpkg harness or a chroot/`--root`
   install. The existing M1-vm 38-package set does not currently include these names.
5. **Sysroot/target-shlibs (other agent):** only after coordination, optionally extract
   these runtime packages into `target-sysroot` and add `libgcc_s`/`libstdc++` shlibs
   entries; no change was made here. Note gcc's own packaging supplies local
   `debian/shlibs.common` during this build, so `target-shlibs.local` did not need new
   entries for these packages to build.
6. **Apt:** once the four runtime packages (`gcc-14-base`, `libgcc-s1`, `libstdc++6`,
   optional `libcc1-0`) are in the target rootfs/repo, apt's `libgcc-s1`/`libstdc++6`
   dependencies can be satisfied; apt still needs `gpgv`, `ubuntu-keyring`,
   `libgnutls30t64`, `libxxhash0`, and the other items in
   `reports/work/m2-apt-dependency-report.md`. Also `libc6` metadata gap noted by that
   report remains a separate T27 item.

## 8. Key evidence paths

- Source tree / outputs: `data/processed/w2-build/gcc-14/src`, `data/processed/w2-build/gcc-14/`
- Build logs: `reports/work/m2-gcc14-build.log` (attempt 1), `reports/work/m2-gcc14-build2.log`
  (attempt 2), `reports/work/m2-gcc14-build3-resume.log` (successful final attempt); all are
  local-only (`reports/work/m2-*-build*.log` is gitignored).
- Verification: `reports/work/m2-gcc14/verify-runtime.sh`,
  `reports/work/m2-gcc14/verify-runtime.log`, `reports/work/m2-gcc14/artifacts.tsv`,
  `reports/work/m2-gcc14/artifacts.sha256`.
- Smoke: `reports/work/m2-gcc14/smoke-runtime.sh`,
  `reports/work/m2-gcc14/smoke-runtime.log`, `reports/work/m2-gcc14/smoke-strace.log`.
- Tool prep: `reports/work/m2-gcc14/prepare-cross-gpp14.sh`,
  `reports/work/m2-gcc14/cross-tools.sha256`, `reports/work/m2-gcc14/bin/`.
- Source hashes: `reports/work/m2-gcc14/source-files.sha256`.
- Patch and build driver: `reports/work/m2-gcc14/gcc-14-bootstrap-target-libs.patch`,
  `reports/work/m2-gcc14/run-gcc14-build.sh`.
