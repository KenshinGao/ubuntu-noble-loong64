# M2 gcc-14 follow-up (T43): shared patch/script integration and clean rebuild

- Date: 2026-12-27 (Asia/Shanghai)
- Agent: `m2-gcc14`
- Context: follow-up after lead accepted the gcc-14 runtime result and staged
  `libgcc-s1`, `libstdc++6`, `gcc-14-base` into `target-sysroot` (sysroot 57/1004).
- Scope/constraints honored here: local x86 build host only; no SSH/BMC/kexec; no host
  package installation; no `git add`/`commit`; no top-level `README.md`/`docs/` edits;
  shared `target-sysroot` and `reports/work/toolchain-cross-bin/target-shlibs.local`
  were **not** modified. The clean rebuild used an isolated build output root.
- **Result: complete.** The gcc-14 bootstrap patch is now in the shared `patches/gcc-14/`
  tree with a README; `scripts/bootstrap/build-w2.sh` now applies it and disables all
  unbuilt languages/JIT for gcc-14; a fully clean rebuild succeeded in a separate output
  directory (exit 0, 32 `.deb`), and its runtime packages passed verification and smoke
  testing. The known-good default `data/processed/w2-build/gcc-14/` output was not
  overwritten and still verifies against `reports/work/m2-gcc14/artifacts.sha256`.

## 0. Summary of this follow-up

| Item | Result |
|---|---|
| Shared patch file | `patches/gcc-14/0001-bootstrap-target-libs.patch` created; identical to the workspace copy; SHA256 `00daf7029f37779d7edd1bbdaed5923a07eefd74814e297d89c3d45ae3f88ea3` |
| Patch README | `patches/gcc-14/README.md` created (source `14.2.0-4ubuntu2~24.04.2`, purpose, requirements, exact manual/script usage, limits) |
| Shared build script | `scripts/bootstrap/build-w2.sh` modified (30 insertions, 5 deletions); exact diff at `reports/work/m2-gcc14/build-w2-gcc14.diff`; `bash -n` and `git diff --check` pass |
| Dry-run validation | Default tree dry-run reports patch already present; fresh-root dry-run shows unpack + patch-apply + corrected `nolang` |
| Clean rebuild | Started `2026-12-27T18:28:57+08:00`, exited 0 at `2026-12-27T18:58:11+08:00`; 32 `.deb` + 10 `.ddeb` in `data/processed/w2-build-gcc14-clean/gcc-14/`; log `reports/work/m2-gcc14-clean-build.log` |
| Clean verification | `RESULT: ALL CHECKS PASSED` (0 failures, 2 informational metadata notes); log `reports/work/m2-gcc14-clean-verify/verify-runtime.log` |
| Clean smoke test | Built clean `libgcc-s1`/`libstdc++6` + W2 `libc6` ran qemu-user C++ hello (`hello cross g++14`); strace confirms clean libs loaded |
| Original accepted output | Default `data/processed/w2-build/gcc-14/` untouched; `sha256sum -c reports/work/m2-gcc14/artifacts.sha256` rc=0 |

## 1. Shared patch tree

Created:

- `patches/gcc-14/0001-bootstrap-target-libs.patch`
  - Copied from `reports/work/m2-gcc14/gcc-14-bootstrap-target-libs.patch`; `cmp -s` confirmed
    identical. SHA256 `00daf7029f37779d7edd1bbdaed5923a07eefd74814e297d89c3d45ae3f88ea3`.
  - Applies to `debian/rules2` of Ubuntu Noble `gcc-14 14.2.0-4ubuntu2~24.04.2`.
  - Adds, only for `cross-build-native`, the loong64 target GMP/MPFR/MPC include/lib paths from
    `TARGET_SYSROOT`, `--without-isl`, and `--without-system-zlib`; guards the generic
    `--with-system-zlib` with `ifneq ($(build_type),cross-build-native)`.
- `patches/gcc-14/README.md`
  - Documents the source version, patch purpose/scope, `TARGET_SYSROOT` and cross
    `loongarch64-linux-gnu-g++-14` requirements, exact manual usage and the preferred
    `scripts/bootstrap/build-w2.sh` usage, the `nolang`/JIT setting, and remaining limits.

No changes were made to `patches/gcc-13/`.

## 2. `scripts/bootstrap/build-w2.sh` change

Saved exact diff: `reports/work/m2-gcc14/build-w2-gcc14.diff` (54 lines; SHA256
`826e3f7f7fbffc886045c9f23a50154acc45720a7c8b64df050eb3f469711557`);
`git diff --stat` = `30 insertions(+), 5 deletions(-)`. Changes:

1. New helper `prepare_gcc14()` after `prepare_glibc()`:
   - requires `patches/gcc-14/0001-bootstrap-target-libs.patch` to exist;
   - in dry-run with an unpacked tree, prints the `patch -p1` command; if the tree is not
     unpacked yet, reports that the patch step cannot run yet;
   - detects an already-applied patch with
     `grep -Fq 'with-gmp-include=$(TARGET_SYSROOT)' debian/rules2`;
   - in execute mode applies the patch and re-checks the marker (`die` if it still is absent).
2. `step_gcc14()`:
   - note updated to "gcc-14 14.2.0-4ubuntu2~24.04.2 (runtime packages + gcc-14-base)";
   - execute-mode preflight: requires `loongarch64-linux-gnu-g++-14` on `PATH`
     (`PATH="$WRAPPER_DIR:$PATH" command -v ...`) and dies with a pointer to
     `patches/gcc-14/README.md` if absent;
   - calls `prepare_gcc14 "$BUILD_ROOT/gcc-14/src"` after `unpack`;
   - `DEB_BUILD_OPTIONS` now uses
     `nolang=fortran,objc,obj-c++,ada,d,m2,rust,go,jit` (previous list only disabled
     Fortran/ObjC/Obj-C++).
   - comments explain that gcc-14 defaults enable Ada/D/M2/Rust (unlike gcc-13 in this
     packaging), and why JIT is disabled for the runtime-only bootstrap (the separate
     `build-jit` target libstdc++ uses the unversioned cross g++ which currently points to
     g++-13; it requires `-std=gnu++26`, which g++-13 does not support).

The `nolang` list is the verified runtime-only configuration: an earlier attempt with only
`fortran,objc,obj-c++` failed at `configure: error: GNAT is required to build ada`; an
attempt with JIT enabled failed at `build-jit/.../src/c++23/print.lo` with
`error: unrecognized command-line option '-std=gnu++26'`. Both are documented in
`reports/work/m2-gcc14-report.md`.

### Validation performed

- `bash -n scripts/bootstrap/build-w2.sh` -> pass.
- `git diff --check -- scripts/bootstrap/build-w2.sh` -> pass.
- Default-root dry-run:
  `scripts/bootstrap/build-w2.sh --dry-run --only gcc-14 --jobs 3`
  -> tree reused, `[note] gcc-14 target-libs patch already present`, and the run command shows
  `DEB_BUILD_OPTIONS=nocheck\ nodoc\ nolang=fortran\,objc\,obj-c++\,ada\,d\,m2\,rust\,go\,jit`.
- Fresh-root dry-run:
  `W2_BUILD_ROOT="$PWD/data/processed/w2-build-gcc14-clean" \
   TARGET_SYSROOT="$PWD/data/processed/w2-build/target-sysroot" \
   scripts/bootstrap/build-w2.sh --dry-run --only gcc-14 --jobs 3`
  -> shows `[dry-run] dpkg-source -x ... "...../gcc-14/src"`,
  `[dry-run] prepare gcc-14 target-libs patch (tree not unpacked): ...`, and the build command
  with the corrected `nolang`.
- Real clean run (below) applied the patch via the shared script: log lines
  `Hunk #1 succeeded at 282 (offset 2 lines)` and
  `Hunk #2 succeeded at 432 (offset 2 lines)`, configure showed
  `--enable-languages=c,c++`, and `grep -c 'build-jit'` on the log was 0.

The shared script still does not provide cross `loongarch64-linux-gnu-g++-14` itself; it now
fails early with a clear message. Supply the workspace wrapper directory
(`reports/work/m2-gcc14/bin`, prepared by `reports/work/m2-gcc14/prepare-cross-gpp14.sh`) on
`PATH`, or a host cross `g++-14`; this is documented in `patches/gcc-14/README.md`.

## 3. Clean rebuild (no resume)

Command actually used:

```bash
cd /data/dsh/ubuntu-loongarch64
export PATH="$PWD/reports/work/m2-gcc14/bin:$PATH"
W2_BUILD_ROOT="$PWD/data/processed/w2-build-gcc14-clean" \
TARGET_SYSROOT="$PWD/data/processed/w2-build/target-sysroot" \
JOBS=3 scripts/bootstrap/build-w2.sh --execute --only gcc-14 --jobs 3 \
  > reports/work/m2-gcc14-clean-build.log 2>&1
```

- Started `2026-12-27T18:28:57+08:00`; completed `2026-12-27T18:58:11+08:00`;
  `EXIT=0` (last line of log).
- Fresh source extraction (`dpkg-source -x`), fresh patch application by the shared script,
  fresh `dpkg-buildpackage`; no `NO_CLEAN`/resume, no stamps copied from the earlier build.
- Output root: `data/processed/w2-build-gcc14-clean/` (isolated from the accepted
  `data/processed/w2-build/gcc-14/`); produced 32 `.deb` + 10 `.ddeb` with the same 32 file
  names as the accepted set.
- Shared `target-sysroot` was read (for target GMP/MPFR/MPC and target headers) but not
  modified; `target-shlibs.local` was not modified.
- Clean build log: `reports/work/m2-gcc14-clean-build.log` (5.8 MB; matches the local-only
  gitignore pattern `reports/work/m2-*-build*.log`).

### Clean verification

```bash
CV="$PWD/reports/work/m2-gcc14-clean-verify"
GCC14_BUILD_DIR="$PWD/data/processed/w2-build-gcc14-clean/gcc-14" \
GCC14_OUT_DIR="$CV" \
reports/work/m2-gcc14/verify-runtime.sh
```

Result: `RESULT: ALL CHECKS PASSED` (`pass-fail=0`, `informational-notes=2`). The two notes
are the same metadata notes as in the original report (section 4 below). Evidence:
`reports/work/m2-gcc14-clean-verify/verify-runtime.log`, `artifacts.tsv`,
`artifacts.sha256`. The verify helper was extended with optional `GCC14_OUT_DIR` so this
clean verification did not overwrite the accepted `reports/work/m2-gcc14/` evidence.

Clean qemu-user smoke:

- Extracted W2 `libc6 2.39-0ubuntu8.14` + the **clean** `libgcc-s1` + the **clean**
  `libstdc++6` into a temporary root, compiled a target C++ hello with the workspace cross
  g++-14, and ran `qemu-loongarch64-static -L <root> <hello>` -> `hello cross g++14`.
- `strace` confirms the loader opened
  `reports/work/m2-gcc14-clean-verify/smoke-root/lib/loongarch64-linux-gnu/libstdc++.so.6`,
  `.../libgcc_s.so.1`, and `.../libc.so.6` (clean built libs used).
- Logs: `reports/work/m2-gcc14-clean-verify/smoke-runtime.log`,
  `reports/work/m2-gcc14-clean-verify/smoke-strace.log`. Temporary smoke/extracted roots were
  removed after testing.

### Clean vs accepted package comparison

Same 32 `.deb` filenames. For the compared key packages (`libgcc-s1`, `libstdc++6`,
`libcc1-0`, `gcc-14-base`), the file lists, ELF file sizes, `dpkg-deb -f` control fields,
Depends, Architecture, and Multi-Arch are identical. SHA256/size differences exist in the
compressed `.deb` because the ELF build-id differs; for those compared shared libraries, the
only ELF bytes that differ are in `.note.gnu.build-id` and the build-id-derived
`.gnu_debuglink` name/CRC. No differences were found in the listed files/control metadata;
this is a functionally equivalent non-bit-identical rebuild (consistent with the isolated
build path/debug info; the exact build-id input was not bisected).

| Package | Clean SHA256 (size) | Accepted SHA256 (size) |
|---|---|---|
| `libgcc-s1` | `4ebff63964a23aba594edb22d329b2855326f9ce97083f992e8a7f56e87fc8d1` (115,622) | `5baece28959a21fb1346b9f2e78857a24607af696f1dc753a526823ca17370c3` (115,904) |
| `libstdc++6` | `51444880245c6dc80bb9e85de7ee717d8d95c6ac846dcdcde9bc55864f3184e5` (825,320) | `53fede71521bb24fca1f48ec631e3d750a63495025462e1cba29277590ef4d1d` (825,236) |
| `gcc-14-base` | `cd63108d67e337c787c519abe05a08569d00ba8c2c60e010043f75620cc7be33` (47,086) | same (47,086) |
| `libcc1-0` | `521d54a639b0e8eb86fd8a98b66242fb1cfb7bfb80a0f78a262415e9b4bd36c0` (46,994) | `7d1c17943b4e841e05bc19dd6f90cb8cb5da29fdc0fb7b6cdbb77ea201d23c10` (46,998) |
| `libgcc-14-dev` | `251b03fc1c275ea667e995249778501132900161bade29e0315dd7efe1b924ca` (6,714,772) | `8855cdb59999361d7ee6daa296a19be44f6bdf75c4cdd624b20442bcbd1a1520` (6,714,766) |
| `libstdc++-14-dev` | `bf00365848d7ed37cd5c64508cdd5b482615a82728c6545b4526e7f570c4fb53` (7,155,874) | same (7,155,874) |

All clean key packages are `Version: 14.2.0-4ubuntu2~24.04.2`, `Architecture: loong64`,
`Multi-Arch: same`; clean `libgcc-s1` Depends/Provides and clean `libstdc++6` Depends are
identical to the accepted build.

The accepted default output was left in place and re-verified:
`sha256sum -c reports/work/m2-gcc14/artifacts.sha256` rc=0. The clean output is an independent
reproducibility artifact; it was not copied over the accepted packages, not staged into
`target-sysroot`, and not committed by this agent.

## 4. Remaining reproducibility/metadata caveats

1. **Clean-rebuild caveat from the accepted report is addressed.** The clean rebuild used the
   final scripts/patch with no resume and succeeded. Remaining reproducibility note:
   `.deb` SHA256 values are not bit-identical to the accepted build because the ELF build-id
   and build-id-derived `.gnu_debuglink` differ (all file lists, ELF sizes, control fields,
   dependencies, and runtime behavior verified identical). If bit-for-bit provenance is
   required later, investigate/stabilize build-id inputs (e.g. build path/debug info) or
   adopt a reproducible-build environment.
2. **Symbol-version/loong64 metadata (unchanged; not fixed here).**
   `libstdc++6` and `libcc1-0` generated `Depends: libgcc-s1 (>= 3.3.1)`, while the built
   `libstdc++.so.6.0.33` has GNU version-needs on `libgcc_s.so.1` including `GCC_4.5.0`
   (and `GCC_3.3`, `GCC_3.0`, `GCC_4.2.0`), and the Ubuntu amd64 index says `>= 4.3`.
   gcc-14's `debian/libgcc-s.symbols` lacks a `loong64` architecture qualifier for
   `GCC_4.5.0` (and `GCC_3.3.4`), so `dpkg-gensymbols` warns about new symbols and the
   generated lower bound is weaker than ideal. Works here because the matching
   `libgcc-s1 14.2.0-4ubuntu2~24.04.2` is installed, but review/fix before an official
   repository: add `loong64` to the symbol architecture qualifiers and rebuild/repackage
   (suggested, not included in T43).
3. **`libc6` floor (unchanged; not fixed here).** Built `libgcc-s1`/`libstdc++6`/`libcc1-0`
   depend on `libc6 (>= 2.39)` because `target-shlibs.local` has `libc 6 libc6 (>= 2.39)`;
   actual observed needs are GLIBC_2.36 (`libgcc_s`) and GLIBC_2.38 (`libstdc++`), and the
   amd64 index uses `>= 2.35`/`>= 2.38`. Current W2 `libc6 2.39-0ubuntu8.14` satisfies the
   stricter bound. Adjusting it requires owner coordination on shared `target-shlibs.local`
   (not modified here).
4. **Scope limits.** JIT (`libgccjit*`) is disabled; non-C/C++ language packages are not
   built; the build still uses `-d` (Build-Depends skipped) and `nocheck nodoc`; the host
   lacks cross/native `g++-14` outside the workspace, `gnat-14`, `gdc-14`, `cargo`/`rustc`,
   and optional `libc6-dbg`/`systemtap-sdt-dev`. Full language/JIT coverage is a separate
   task (for JIT, remove `jit` from `nolang` and ensure unversioned
   `loongarch64-linux-gnu-g++` is GCC 14).
5. **Tool provisioning.** The shared `build-w2.sh` now preflights for
   `loongarch64-linux-gnu-g++-14`; the required workspace cross packages are still prepared
   by `reports/work/m2-gcc14/prepare-cross-gpp14.sh`, not by a shared bootstrap script.
6. **Integration ownership.** Shared `target-sysroot`/`target-shlibs.local`, W3 rootfs
   assembly, the M1-vm dpkg manifest, and apt remain owned by lead/other agents and were not
   modified in this follow-up; earlier integration notes in
   `reports/work/m2-gcc14-report.md` still apply.

## 5. Next steps

1. Lead: review/commit the new `patches/gcc-14/` files and the
   `scripts/bootstrap/build-w2.sh` change (uncommitted by `m2-gcc14`), and this follow-up
   report.
2. Lead: decide whether to retain the accepted default gcc-14 packages as canonical (they are
   still valid and verified) or adopt/compare the clean isolated set at
   `data/processed/w2-build-gcc14-clean/gcc-14/`. Nothing was overwritten or staged from the
   clean run.
3. Follow-up metadata task: add a gcc-14 symbols patch for `loong64` (`GCC_4.5.0`,
   `GCC_3.3.4`) and coordinate any `libc6` floor adjustment in shared `target-shlibs.local`;
   rebuild/repackage and re-run verification.
4. Consider promoting `prepare-cross-gpp14.sh` into `scripts/bootstrap/` (or documenting the
   host cross `g++-14` requirement in the toolchain docs) so a fresh host can reproduce the
   gcc-14 build without relying on a report directory.
5. Continue rootfs/M1-vm dpkg/Apt integration as in the original report (manifest layer rows
   for `gcc-14-base`, `libgcc-s1`, `libstdc++6`, optionally `libcc1-0`; rootfs extraction order
   vs the cross-runtime copy; target-sysroot owned by another agent).
6. Optional later: JIT/full-language gcc-14 build after ensuring unversioned cross g++-14
   and the missing host compilers.

## 6. Key evidence/paths

- Shared changes (working tree, not committed by this agent):
  - `patches/gcc-14/0001-bootstrap-target-libs.patch` (SHA256
    `00daf7029f37779d7edd1bbdaed5923a07eefd74814e297d89c3d45ae3f88ea3`)
  - `patches/gcc-14/README.md` (SHA256
    `6e06ca64c4dd90032b97cb3abfba60bf6cbd5336fa10ec9edb7b8da6681dc36f` in the working tree)
  - `scripts/bootstrap/build-w2.sh` (diff saved at
    `reports/work/m2-gcc14/build-w2-gcc14.diff`; diff SHA256
    `826e3f7f7fbffc886045c9f23a50154acc45720a7c8b64df050eb3f469711557`)
- Clean rebuild:
  - `data/processed/w2-build-gcc14-clean/gcc-14/` (32 `.deb` + 10 `.ddeb`, isolated)
  - `reports/work/m2-gcc14-clean-build.log` (exit 0; local-only/gitignored)
  - `reports/work/m2-gcc14-clean-verify/verify-runtime.log` (`ALL CHECKS PASSED`)
  - `reports/work/m2-gcc14-clean-verify/artifacts.tsv`, `artifacts.sha256`
  - `reports/work/m2-gcc14-clean-verify/smoke-runtime.log`, `smoke-strace.log`
- Accepted result/evidence (unchanged):
  - `reports/work/m2-gcc14-report.md`
  - `data/processed/w2-build/gcc-14/` (known-good runtime packages)
  - `reports/work/m2-gcc14/` (verification log, artifacts, helper scripts; `verify-runtime.sh`
    now also supports `GCC14_OUT_DIR` for isolated verification runs)
- No host packages installed; no `target-sysroot`/`target-shlibs.local` changes; no
  top-level `README.md`/`docs/` edits; no git commit operations.
