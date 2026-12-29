# apt cross-build bootstrap patch (Noble Loong64 M2)

- Source: Ubuntu Noble `apt` 2.8.4ubuntu0.1 (`noble-updates`/`noble-security`; confirm version in local indices).
- Patch: `0001-cross-cmake-bootstrap.patch` — generated from `reports/work/apt-cross-patch.diff`.
- Purpose: pass CMake root-path modes and the workspace cross pkg-config wrapper for
  loong64 cross builds, so host `libdb`/pkg-config are not picked. Default disables
  seccomp detection (`CMAKE_DISABLE_FIND_PACKAGE_SECCOMP=TRUE`) per ADR 0003; set
  `APT_SECCOMP_FLAG=` to opt in later.
- Requirements: `TARGET_SYSROOT` set; `loongarch64-linux-gnu-pkg-config` wrapper in `PATH`
  (`reports/work/toolchain-cross-bin`); target sysroot must have `libdb5.3-dev`,
  `libgnutls28-dev`, `libseccomp-dev` (currently staged) and runtime deps.
- Status (2026-12-27): `patch -p1 --dry-run` and `make -n` verified by `m2-apt-analysis`;
  apt itself not yet built. `triehash` workspace tool at
  `data/processed/m2-tools/triehash/usr/bin/triehash` must be on `PATH`.
- Do not install target packages on the x86 host. Build artifacts remain under
  `data/processed/` and logs under `reports/work/`.
