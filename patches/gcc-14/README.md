# gcc-14 14.2.0-4ubuntu2~24.04.2 bootstrap target-libs patch (Noble loong64)

## Patch

- `0001-bootstrap-target-libs.patch`
  - SHA256: `00daf7029f37779d7edd1bbdaed5923a07eefd74814e297d89c3d45ae3f88ea3`
  - Source: Ubuntu Noble `gcc-14` version `14.2.0-4ubuntu2~24.04.2`
    (`data/raw/w2/gcc-14_14.2.0-4ubuntu2~24.04.2.dsc`).
  - Purpose: for Debian's `cross-build-native` mode (build `x86_64-linux-gnu`,
    host/target `loongarch64-linux-gnu`), make gcc-14 use the loong64 target
    GMP/MPFR/MPC built into `TARGET_SYSROOT` instead of host amd64 libraries. It
    also uses GCC's bundled zlib and disables ISL for this bootstrap pass.
  - Scope: `debian/rules2` only, inside `ifeq ($(build_type),cross-build-native)`.
    It adds:
    `--with-gmp-include/-lib`, `--with-mpfr-include/-lib`,
    `--with-mpc-include/-lib`, `--without-isl`, `--without-system-zlib`, and wraps
    the generic `CONFARGS += --with-system-zlib` in
    `ifneq ($(build_type),cross-build-native)`.
  - Origin: same packaging bootstrap idea as
    `patches/gcc-13/0001-bootstrap-target-libs.patch`; this is the gcc-14 copy
    used for the M2 runtime build.
  - Status (2026-12-27): applied to the build tree and validated with the
    `gcc-14 14.2.0-4ubuntu2~24.04.2` C/C++ build. That build produced
    `libgcc-s1`, `libstdc++6`, `gcc-14-base`, `libcc1-0`, `libgcc-14-dev`,
    `libstdc++-14-dev`, and other runtime packages; see
    `reports/work/m2-gcc14-report.md` and `reports/work/m2-gcc14-followup.md`.
  - A clean rebuild through `scripts/bootstrap/build-w2.sh --execute --only gcc-14`
    in an isolated `W2_BUILD_ROOT` also succeeded (exit 0, 32 `.deb`); see
    `reports/work/m2-gcc14-followup.md`.

## Requirements

- A target sysroot containing loong64 GMP/MPFR/MPC
  (`data/processed/w2-build/target-sysroot` in the W2 build).
- A cross `loongarch64-linux-gnu-g++-14` and its target C++ headers on `PATH`
  for building the target libstdc++/libgcc runtime. The workspace wrapper is
  `reports/work/m2-gcc14/bin/loongarch64-linux-gnu-g++-14`, prepared by
  `reports/work/m2-gcc14/prepare-cross-gpp14.sh` (Ubuntu Noble amd64 cross
  packages extracted workspace-locally; no host package installation).
- Used as a bootstrap deviation: `dpkg-buildpackage -d` (Build-Depends skipped)
  and `nocheck nodoc`; the gcc-14 runtime build is C/C++ only.

## Exact usage

### With the W2 build script (preferred)

`scripts/bootstrap/build-w2.sh` applies this patch automatically in its gcc-14
step. The gcc-14 step uses the verified runtime-only language/feature set
`nolang=fortran,objc,obj-c++,ada,d,m2,rust,go,jit` (gcc-14 defaults enable
Ada/D/M2/Rust; JIT is not needed for the runtime packages).

```bash
cd /data/dsh/ubuntu-loongarch64
export PATH="$PWD/reports/work/m2-gcc14/bin:$PATH"   # workspace cross g++-14

# Dry-run: shows unpack, patch-apply, and dpkg-buildpackage commands
scripts/bootstrap/build-w2.sh --dry-run --only gcc-14

# Actual build (ensure TARGET_SYSROOT points at the loong64 target sysroot)
scripts/bootstrap/build-w2.sh --execute --only gcc-14 --jobs 3
```

For an isolated rebuild without touching the known-good default output, set a
separate build root explicitly:

```bash
W2_BUILD_ROOT="$PWD/data/processed/w2-build-gcc14-clean" \
TARGET_SYSROOT="$PWD/data/processed/w2-build/target-sysroot" \
scripts/bootstrap/build-w2.sh --execute --only gcc-14 --jobs 3
```

If a real cross `loongarch64-linux-gnu-g++-14` is installed on the host, the
workspace `PATH` entry is unnecessary; the rest of the command is unchanged.

### Manual application

```bash
cd /data/dsh/ubuntu-loongarch64/data/processed/w2-build/gcc-14/src

# Check first; if this prints 0, apply once:
grep -Fq 'with-gmp-include=$(TARGET_SYSROOT)' debian/rules2
patch -p1 < /data/dsh/ubuntu-loongarch64/patches/gcc-14/0001-bootstrap-target-libs.patch

# Build with the same environment used by the script:
TARGET_SYSROOT=/data/dsh/ubuntu-loongarch64/data/processed/w2-build/target-sysroot \
DEB_BUILD_PROFILES="nocheck nodoc" \
DEB_BUILD_OPTIONS="nocheck nodoc nolang=fortran,objc,obj-c++,ada,d,m2,rust,go,jit" \
dpkg-buildpackage -a loong64 -d -b -uc -us -j3
```

## Notes / limits

- This is a Debian packaging bootstrap patch, not an upstream GCC source change.
- It applies only to `cross-build-native`; native builds and other build types
  are unchanged.
- JIT (`libgccjit*`) is disabled in the script's `nolang` list for the runtime
  build. If JIT packages are wanted later, remove `jit` from `nolang` and ensure
  the unversioned `loongarch64-linux-gnu-g++` in `PATH` is GCC 14 (not the
  shared g++-13 wrapper).
- Full gcc-14 language coverage (Fortran/Ada/D/M2/Rust/Go/ObjC) also needs the
  corresponding host/cross compilers; it was out of scope for the apt runtime
  packages.
