# M3 T73 — provenance remediation: libseccomp and gnupg2

Date: 2026-12-28 (T73 window ~03:31–03:38 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** remediate the highest-risk local build-provenance gaps identified
by T72 for `libseccomp` and `gnupg2`, making fresh dsc + patch-series
application explicit and repeatable, then attempt isolated no-`-d` clean
builds. This is a remediation/blocker report, **not** a full M3 clean closure
or release claim.

Constraints observed: build host only; **no host package installs**, no
SSH/BMC/kexec, no host QEMU, no git mutations/commits, no docs/README/handoff
edits, no candidate/ISO changes. No writes were made to T62/T67b/T70/
T64-attempt4/T59/T52/T53/T58 artifacts, canonical shared
`target-sysroot`/`target-shlibs`, or T69/T71/T72 outputs. Existing
`patches/libseccomp/*` files and records were not modified; new guide files
were added without replacing originals.

## 1. Headline results

| Item | Exact result |
|---|---|
| `libseccomp` governed local layer | **8 patches** in new `patches/libseccomp/series.m3`; existing 8 patch files reused, base 2 Python patches remain handled by the dsc |
| `libseccomp` fresh dsc + series | **8 / 8 patches applied**, all `patch_rc=0`; `src/src/arch-loongarch64.c` and `.h` recreated (SHA256 recorded below) |
| `libseccomp` clean attempt | **BLOCKED_BUILD_DEPS**: full `check_rc=1`, arch-only `check_arch_only_rc=1`, `build_rc=3`; **0 debs** |
| `libseccomp` missing Build-Depends | `python3-all-dev:any libpython3-all-dev cython3:native` (both full and arch-only) |
| `gnupg2` governed local layer | 2 originals copied byte-for-byte to `patches/gnupg2/` with a new `series`; originals retained |
| `gnupg2` fresh dsc + series | **2 / 2 patches applied**, all `patch_rc=0`; patched `debian/rules` and `debian/control` match the T62 tree byte-for-byte |
| `gnupg2` clean attempt | **BLOCKED_BUILD_DEPS**: full `check_rc=1`, arch-only `check_arch_only_rc=1`, `build_rc=3`; **0 debs** |
| `gnupg2` arch-only missing Build-Depends | `gpgrt-tools libldap2-dev libsqlite3-dev libusb-1.0-0-dev` |
| `gnupg2` full missing Build-Depends | 4 arch-only above + `binutils-multiarch libassuan-mingw-w64-dev (>= 2.5.0) libgcrypt-mingw-w64-dev (>= 1.9.1) libgpg-error-mingw-w64-dev (>= 1.46) libksba-mingw-w64-dev (>= 1.6.3) libnpth-mingw-w64-dev (>= 1.2) libz-mingw-w64-dev mingw-w64` |
| New successful clean builds in T73 | **0**; both patch layers are ready, both builds are blocked before compilation |
| New clean debs / ELF/reference comparison | **0 debs**, so no T73 deb ELF or reference comparison was possible; no false success claimed |
| Remaining high-risk metadata/toolchain gaps | `gcc-14`, `glibc`, `cryptsetup`; see §5 |

Key conclusions:

1. **The libseccomp local patch layer is recoverable and complete for the
   available T62/T67b inputs.** The 8 existing local patch files apply cleanly
   to a fresh dsc in sequence and recreate the two missing source files absent
   from the post-build tree. No missing local patch file/change was found.
   The clean build is blocked only by Build-Depends, not by the patch layer.
2. **T72's libseccomp source-file differences are not additional missing
   local patches.** The T62 post-build tree is in an unapplied/base-popped
   state for the two dsc Python patches on some files (for example
   `src/python/Makefile.am` and `src/python/setup.py` match the
   `--skip-patches` source), while generated outputs such as
   `include/seccomp.h` reflect prior patched builds. The local layer is the
   8 patch files plus the already-governed dsc Python patches.
3. **gnupg2 is now consolidated.** The two `reports/work` patches were copied
   verbatim into `patches/gnupg2/` with an explicit series; the fresh
   dsc + series reproduces the T62 `debian/rules` and `debian/control`
   exactly. Its clean build is blocked only by target/full Build-Depends.
4. **No T73 clean build succeeded.** Both sources are fully patch-remediated
   but need Build-Depends packages absent from the T69 reconstructed
   host+target status. No `-d` was used and no deb was produced.

## 2. libseccomp remediation

### 2.1 Source inputs and layer reconstruction

- Source/version: `libseccomp` `2.5.5-1ubuntu3.1`.
- Fresh dsc: `data/raw/work/buildfarm/sources/libseccomp_2.5.5-1ubuntu3.1/
  libseccomp_2.5.5-1ubuntu3.1.dsc`.
- T62 build tree: `data/processed/libseccomp-build/libseccomp-2.5.5`.
- T62 package: `libseccomp2` (one package in the T62 closure).
- Existing local patch files: `patches/libseccomp/*.patch` (8 files).
- The existing `patches/libseccomp/series.ubuntu` documents the full
  Ubuntu + LoongArch series (2 dsc Python patches + 8 local patches).
  T73 adds a **local overlay series**:
  `patches/libseccomp/series.m3` (only the 8 local patches; the two Python
  patches are already applied by fresh `dpkg-source -x` from the dsc).
- The build tree's `debian/patches/series` matches the existing
  `patches/libseccomp/series.ubuntu` order; T72's `libseccomp-debian.diff`
  shows exactly the added local 8-line suffix.
- The 8 local patch files in `patches/libseccomp/` are byte-identical to the
  8 copies in the T62 build tree's `debian/patches/` (verified by SHA256).

### 2.2 Patch series and SHA256

`patches/libseccomp/series.m3` SHA256:
`8df741cd589f441901f7337aff76269e4363e7663dcbee04d9e4925162774d9f`.

| order | patch file | SHA256 | apply rc |
|---:|---|---|---:|
| 1 | `patches/libseccomp/syscalls_update_to_Linux_v6.0.patch` | `85e2aa96a658378a8f047ea588fd94d3fa9711cdade66a7921a3c6765540a600` | 0 |
| 2 | `patches/libseccomp/tests_add_fstatfs_syscall_in_the_06-sim-actions.patch` | `cbaa9a55d6d430a7147b795c6162019ff3731f68050079bc2b2a07d3ad1f4a05` | 0 |
| 3 | `patches/libseccomp/arch_Add_64-bit_LoongArch_support.patch` | `3b8d22fb9d230d3e2dcc46cbe6ce306454079a83d305439102349de98d98227d` | 0 |
| 4 | `patches/libseccomp/tests_Add_64-bit_LoongArch_support.patch` | `51bfaf967aa92c0ac6504b51aa612f7e25aa75ad02ef8634abf9ca889be7cae3` | 0 |
| 5 | `patches/libseccomp/doc_update_README_and_manpage_for_64-bit_LoongArch.patch` | `8e2b0bd0d998a2b356f36c18945d70d94162f4a1bc42808dbd3e66c7208653f8` | 0 |
| 6 | `patches/libseccomp/tests_Fix_wrong_syscall-error_in_test_29.patch` | `e3b09c36bc3a8103a8961c99fbccabe40d8d29b36f2999ed47054a32c6938ccc` | 0 |
| 7 | `patches/libseccomp/tests_only_use_bogus_syscall_numbers_in_test_29.patch` | `c05e029d8be94730053cceec8fd02bd02402e8ff5b571f13e586a75cecdb780b` | 0 |
| 8 | `patches/libseccomp/syscalls_Update_the_syscall_table_for_Linux_v6.12-rc5.patch` | `68b5dd3ebd348cd2878ea4ec7d5fb552cb48d01323448099e6984f4cf8bed848` | 0 |

All eight also match the SHA256 values of the copies in the T62
`debian/patches/` directory (8/8).

### 2.3 Added source files recoverable from the patch

Applying the series to a fresh dsc recreates the two local source files that
are absent from the post-build T62 tree:

- `data/processed/m3-t73-clean/libseccomp/src/src/arch-loongarch64.c`
  SHA256 `a27fe18f0d1716f96bcb5c0b5b22236b36305a04b8720c0be2c91824be95cb02`
- `data/processed/m3-t73-clean/libseccomp/src/src/arch-loongarch64.h`
  SHA256 `a0b7be9ce20dd797890411f63f9a226bc0e0fe7c9e217461c2c06494f14224d9`

No additional patch was required beyond the existing 8 patch files. The
missing `.pc` files in the T72 audit are quilt state; with the dsc + series
the patch application is clean and reproducible.

The patch layer does not recreate the T62 tree's post-build generated files
(for example `include/seccomp.h` and `src/syscalls.perf*`) until the build
runs; those are build outputs, not missing patch file content. The T62 tree
state for `src/python/Makefile.am` and `src/python/setup.py` matches
`dpkg-source --skip-patches`, confirming that the post-build tree was left
base-patch-popped in those paths.

### 2.4 Fresh patch application and clean-build attempt

Command:

```text
bash scripts/test/m3-clean-build-series.sh \
  libseccomp patches/libseccomp/series.m3
```

Result:

- fresh `dpkg-source --no-check -x`: success
- 8 local patches applied in order: all `patch_rc=0`, `patch_count=8`,
  `patch_failed=0`
- `dpkg-checkbuilddeps` full (T69 merged host+target status, profiles
  `nocheck,nodoc`): `check_rc=1`
  - `Unmet build dependencies: python3-all-dev:any libpython3-all-dev
    cython3:native`
- `dpkg-checkbuilddeps -B` arch-only: `check_arch_only_rc=1`
  - same missing list
- `dpkg-buildpackage --admindir=<temp> -a loong64 -b -uc -us -j2`, **no `-d`**:
  `build_rc=3`; the same unmet Build-Depends aborted the build; **0 debs**
- Log: `reports/work/t73-clean-libseccomp.log`
- Isolated applied source tree:
  `data/processed/m3-t73-clean/libseccomp/src/`; status:
  `data/processed/m3-t73-clean/libseccomp/t73-build-status.txt`
- No clean T73 deb was produced, so no T73 ELF/reference comparison is
  possible. This is a Build-Depends blocker, not a patch-recovery failure.

Resumable next action: provide the three missing Build-Depends
(`python3-all-dev:any`, `libpython3-all-dev`, `cython3:native`) through the
approved target/host build-dependency process, then rerun the same series
command. Do not use `-d`.

## 3. gnupg2 remediation

### 3.1 Governed files and exact preservation

The two pre-existing local patches were copied byte-for-byte; originals
remain untouched:

| new governed file | source file | SHA256 |
|---|---|---|
| `patches/gnupg2/0001-gpgv-minimal-rules.patch` | `reports/work/gnupg2-gpgv-minimal.patch` | `5b3e59f04c6be906dc5e9d778f168d1edeba5ccd7f6fd22542eb7e1fdb3ffb8c` |
| `patches/gnupg2/0002-gpgv-minimal-control.patch` | `reports/work/gnupg2-gpgv-minimal-control.patch` | `3afe30ac09a1722ef784f78bdf84109122e82ec38613e79bef5573eb16eedb46` |

New series: `patches/gnupg2/series` with SHA256
`70565c52b3a725cf9a467b99b27600c2a71317e00b5bb7eb06ca53fc89339f00`,
containing:

1. `0001-gpgv-minimal-rules.patch`
2. `0002-gpgv-minimal-control.patch`

This makes the gnupg2 gpgv-only bootstrap patches explicit under the
source-specific `patches/gnupg2/` convention while preserving the historical
`reports/work` files. No existing patch was modified.

### 3.2 Fresh application and clean-build attempt

Command:

```text
bash scripts/test/m3-clean-build-series.sh gnupg2 patches/gnupg2/series
```

Result:

- fresh `dpkg-source --no-check -x`: success
- 2 patches applied: all `patch_rc=0`, `patch_count=2`, `patch_failed=0`
- patched `debian/rules` SHA256
  `3447cd8e14bf69b7ce7fa42e253416f48d2a72840b82c615c0bbedec65d05289`
  matches `data/processed/w3-build/gnupg2/src/debian/rules`
- patched `debian/control` SHA256
  `2976421e0f138623e8e5b03a65b2d98cb5d0151e0c0764502d8debedfaedb49a`
  matches `data/processed/w3-build/gnupg2/src/debian/control`
- full `dpkg-checkbuilddeps`: `check_rc=1`, missing:
  `gpgrt-tools libldap2-dev libsqlite3-dev libusb-1.0-0-dev
  binutils-multiarch libassuan-mingw-w64-dev (>= 2.5.0)
  libgcrypt-mingw-w64-dev (>= 1.9.1) libgpg-error-mingw-w64-dev (>= 1.46)
  libksba-mingw-w64-dev (>= 1.6.3) libnpth-mingw-w64-dev (>= 1.2)
  libz-mingw-w64-dev mingw-w64`
- arch-only `dpkg-checkbuilddeps -B`: `check_arch_only_rc=1`, missing:
  `gpgrt-tools libldap2-dev libsqlite3-dev libusb-1.0-0-dev`
- `dpkg-buildpackage` with no `-d`: `build_rc=3`; same dependency abort;
  **0 debs**
- Log: `reports/work/t73-clean-gnupg2.log`
- Isolated applied source tree:
  `data/processed/m3-t73-clean/gnupg2/src/`; status:
  `data/processed/m3-t73-clean/gnupg2/t73-build-status.txt`

Resumable next action: resolve the four arch-only dependencies first for the
gpgv package; resolve the full Build-Depends list if a full `-b` build is
required. Then rerun the same series command. Do not use `-d`.

## 4. Verification manifests and clean-build evidence

- `reports/work/t73-patch-series.tsv`: 10 patch rows (8 libseccomp + 2 gnupg2)
  with series/order/patch SHA256 and `applied_rc=0`.
- `reports/work/t73-clean-build-results.tsv`: 2 rows, both
  `BLOCKED_BUILD_DEPS`, with exact full/arch-only missing Build-Depends,
  `patch_failed=0`, `check_rc=1`, `check_arch_only_rc=1`, `build_rc=3`,
  zero artifacts, and post-patch evidence.
- `reports/work/t73-clean-build-summary.json`:
  2 sources, 10 applied patches, 0 clean debs, 0 successful clean builds,
  2 Build-Depends-blocked builds.
- `reports/work/t73-clean-build-verify.log`: verifier output.
- Logs: `reports/work/t73-clean-libseccomp.log` and
  `reports/work/t73-clean-gnupg2.log`.
- T73 isolated outputs:
  `data/processed/m3-t73-clean/libseccomp/src/` and
  `data/processed/m3-t73-clean/gnupg2/src/` (patched source trees, no debs);
  each has `t73-build-status.txt`; libseccomp also has
  `t73-patches-applied.txt`.
- Scripts: `scripts/test/m3-clean-build-series.sh` and
  `scripts/test/m3-verify-t73-patch-series.py`.

No deb was emitted, so T73 has no ELF audit or reference-deb comparison; the
only clean no-`-d` success remains zlib from T72. No T69/T71/T72 artifact was
modified.

## 5. Remaining gcc-14 / glibc / metadata risks

These were identified by T72 and are **not remediated or build-tested** by T73:

### 5.1 gcc-14

- Build root `data/processed/w2-build/gcc-14/src`; T62 closure packages
  `gcc-14-base`, `libgcc-s1`, `libstdc++6` (all w2-build).
- Local build metadata changes: `debian/control`, `debian/rules.parameters`,
  `debian/rules2`; local patch `patches/gcc-14/0001-bootstrap-target-libs.patch`
  (plus a duplicate `reports/work/m2-gcc14/gcc-14-bootstrap-target-libs.patch`).
- The build tree has an added `debian/patches/series` absent from the fresh
  dsc; its generated/local origin must be resolved before a clean rebuild.
- T69 Build-Depends gaps for gcc-14 include `libc6-dbg`, `systemtap-sdt-dev`,
  `gnat-14:native`, `g++-14:native`, `gdc-14:native`, `cargo`, `pkgconf`,
  `libgc-dev`, plus target dependency gaps. It is a high-risk core toolchain
  source.

### 5.2 glibc

- Build root `data/processed/w2-build/glibc-stage2/src`; T62 closure packages
  `libc-bin`, `libc6` (w2-build).
- Local build metadata changes: `debian/control`, `debian/rules.d/control.mk`,
  `debian/tests/control`; local patch
  `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch` (plus legacy
  `scripts/bootstrap/patches/glibc-loong64-arch.patch`).
- T69 Build-Depends gaps include `systemtap-sdt-dev`,
  `binutils-for-host (>= 2.38)`, `libgd-dev`. It is a high-risk core
  libc/toolchain source.

### 5.3 Other metadata risks and series governance

- `cryptsetup` has a local `debian/control` change
  (`patches/cryptsetup/0001-bootstrap-add-loong64-to-suspend-arch.patch`) and
  remains unbuilt in the clean gate.
- Remaining T72 `debian/rules`-modified sources still need explicit governed
  patch series (not just patch files in directories): `apparmor`, `apt`,
  `audit`, `base-passwd`, `bash`, `curl`, `dbus`, `iproute2`, `json-c`, `kmod`,
  `libcap-ng`, `libcap2`, `lvm2`, `pam`, `sed`, `systemd`, `util-linux`
  (and `zlib`/`gnupg2` now have explicit series). `libseccomp` now has an
  explicit local overlay series.
- T72's remaining 39 missing dsc-origin files and 170 bounded added files
  (mostly generated packaging metadata and `.orig` backups) still need
  triage; none changed by T73.
- T69 Build-Depends blockers remain: 33/81 arch-only sources (32 unmet-dep +
  `util-linux` `libedit-dev` conflict); T73's two remediated sources are
  themselves blocked by their missing deps. Do not use `-d` to bypass.

## 6. Recommended next steps

1. **Unblock libseccomp first:** acquire/build target-appropriate
   `python3-all-dev:any`, `libpython3-all-dev`, `cython3:native` and rerun:
   `bash scripts/test/m3-clean-build-series.sh libseccomp
   patches/libseccomp/series.m3`. Both full and arch-only checks currently
   report the same three missing dependencies.
2. **Unblock gnupg2:** resolve the four arch-only deps first
   (`gpgrt-tools libldap2-dev libsqlite3-dev libusb-1.0-0-dev`) and, if a full
   build is required, the full list (`binutils-multiarch`, mingw-w64 dev
   packages, `mingw-w64`). Then rerun the gnupg2 series.
3. **Make every local patch a governed series:** add ordered `series`/SHA
   manifests under `patches/<source>/` for the remaining 17 T72 rule sources
   (after zlib and gnupg2; plus metadata sources), using the same fresh dsc + series + explicit
   target status/no-`-d` harness. Start with `gcc-14` and `glibc` because they
   are core w2-build sources, then `cryptsetup`, `systemd`, `util-linux`, and
   `apparmor`; treat `patches/gcc-14`'s added `debian/patches/series` and the
   legacy `reports/work` duplicates as explicit issues to resolve.
4. **Keep the patch-over-dsc separation:** preserve T67b/T62 dsc immutably;
   use a sidecar ordered patch series with SHA manifest and harness patch/dsc
   hashes. If M3 needs self-contained source, publish a separately versioned
   patched source set, not an edit to T67b/T70.
5. **Harden the shared harness:** explicit target `CC`/`CXX`, T69 221-package
   target status plus host status via `--admindir`, profiles
   `nocheck,nodoc`, no `-d`, recorded patch/check/build rc, and a stable
   include policy (`-isystem` after the T71 libbsd finding). Treat target
   libraries and host tools separately (T69 `:any`/`:native` gaps; `util-linux`
   needs an isolated `libedit-dev`-free environment).
6. **Do not adopt anything yet:** no T73 deb exists, no T62/T70/attempt4 change
   was made, and no full M3 clean closure is claimed. The T69 base-files
   x86-64 defect and T72's remaining provenance risks remain open.

## 7. Artifacts

- `reports/work/m3-provenance-remediation-report.md` (this report)
- `reports/work/t73-patch-series.tsv`
- `reports/work/t73-clean-build-results.tsv`
- `reports/work/t73-clean-build-summary.json`
- `reports/work/t73-clean-build-verify.log`
- `reports/work/t73-clean-libseccomp.log`
- `reports/work/t73-clean-gnupg2.log`
- `patches/libseccomp/series.m3`
- `patches/gnupg2/0001-gpgv-minimal-rules.patch`
- `patches/gnupg2/0002-gpgv-minimal-control.patch`
- `patches/gnupg2/series`
- `scripts/test/m3-clean-build-series.sh`
- `scripts/test/m3-verify-t73-patch-series.py`
- `data/processed/m3-t73-clean/libseccomp/src/` (patched fresh source; no deb)
- `data/processed/m3-t73-clean/gnupg2/src/` (patched fresh source; no deb)

T62/T67b/T70/T64-attempt4/T59/T52/T53/T58, canonical target-sysroot/shlibs,
and T69/T71/T72 outputs remain unmodified.

## 8. Lead correction note (2026-12-28)

- The T69 `base-files` x86-64 `/usr/bin/locale-check` defect was **fixed in T70 attempt 4** (clean `base-files` `2c0136...`; rootfs 913/913 ELF LoongArch) and is not open. The T73 §6 wording listing it as still open is stale relative to T70; T73 did not modify attempt4/T70 repos or T62/T67b originals. Attempt3 remains defect evidence only and is not the host candidate.
- T73 successfully governed `patches/libseccomp/series.m3` and `patches/gnupg2/series`; both clean-build attempts are blocked solely by Build-Depends (0 debs). No T73 clean deb was adopted.
