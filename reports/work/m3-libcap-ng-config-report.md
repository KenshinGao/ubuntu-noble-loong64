# T97 — libcap-ng T62 no-Python configuration and governed clean rebuild

**Direct answer:** T62's libcap-ng closure was built **without Python bindings**. T62's source `debian/rules` selects `PY3VERS=dummy` and `CONFIGURE_FLAGS=--without-python3` under the source-provided `nopython` profile; T62's build tree contains only `build-pydummy`, whose `config.log` records `--without-python3` and `checking whether to create python3 bindings... no`. T62's build output, 140-package repo closure, and target dpkg status contain no `python3-cap-ng` (or `python3-libcap-ng`) package. T87's failure was caused by its script hardcoding `DEB_BUILD_PROFILES="nocheck nodoc"`, which selected the source's Python branch; it was not T62's configuration.

T97 reproduced T62's no-Python configuration with the explicit source-honest `nopython` profile and the existing governed rules patch, with a clean no-`-d` arch-only build. **Result: SUCCESS. Clean candidate sources change 52/81 -> 53/81; T62 closure matches 65/140 -> 66/140; clean candidate debs 150 -> 153; all 53 arch-only Build-Depends-passing sources are now clean (53/53).** No candidate is adopted. No full M3 claim is made.

## 1. T62 no-Python evidence

Evidence logs:

- `reports/work/t97-libcap-ng-t62-config-evidence.log`
- `reports/work/t97-libcap-ng-t62-closure-evidence.log`

### 1.1 Source-declared build profiles and rules

- `data/processed/w3-build/libcap-ng/src/debian/control` marks Python build dependencies with `<!nopython>`:
  `dh-sequence-python3 <!nopython>`, `libpython3-all-dev <!nopython>`, `python3-all-dev:any <!nopython>`, `swig <!nopython>`.
- The same control declares `Package: python3-cap-ng` with `Build-Profiles: <!nopython>`; it is an optional binding package, not an unconditional package.
- `data/processed/w3-build/libcap-ng/src/debian/rules` (`SHA-256 92a9e236…`) contains:
  - `PY3VERS = dummy` and `CONFIGURE_FLAGS = --without-python3` when `nopython` is in `DEB_BUILD_PROFILES`;
  - the governed T72/T87 rules patch `patches/libcap-ng/0001-bootstrap-nopython-install.patch` adds the `$V != dummy` guard around the Python install move, which is what lets the nopython build finish;
  - the Python branch is selected only when `nopython` is absent.
- The T87 series (`patches/libcap-ng/series`, SHA-256 `7af265c1…`), patch (`a9b68fe2…`), and resulting rules hash (`92a9e236…`) match T62's final build tree. No new source patch was needed.

### 1.2 T62 build tree and build output

- T62's build tree has only `build-pydummy`; there is no `build-py3.12` directory.
- `data/processed/w3-build/libcap-ng/src/build-pydummy/config.log` (`SHA-256 2d872dcb…`) has the invocation ending in `--without-python3`, and records:
  - `checking whether to create python3 bindings... no`
  - `PYTHON3_PREFIX:` empty
- T62's `libcap-ng_0.8.4-2build2_loong64.changes` has `Binary: libcap-ng-dev libcap-ng-utils libcap-ng0`; it contains no `python3-cap-ng` binary.
- T62's build artifacts are the three binary packages `libcap-ng-dev`, `libcap-ng-utils`, `libcap-ng0`, plus `libcap-ng-utils-dbgsym` and `libcap-ng0-dbgsym`; there is no Python binding `.deb`/`.ddeb`.

### 1.3 T62 closure and target package status

- T62 binary repo `Packages` has **140** packages; only `libcap-ng0` is present for libcap-ng. No `python3-cap-ng` or `python3-libcap-ng` package is present.
- T69 target dpkg status has **221** packages and includes `libcap-ng-dev` and `libcap-ng0`; it also contains no `python3-cap-ng` or `python3-libcap-ng`.
- T62 closure provenance (`m3-repo-provenance.tsv`) has one libcap-ng entry, `libcap-ng0` (reference SHA-256 `92e1a255…`).

Conclusion: T62 closure was intentionally a **no-Python / Python-disabled** build, not a Python-binding build with missing bindings. The optional `python3-cap-ng` source package would require target Python development/runtime and is outside the T62 closure. T87's T90 preflight confirmed target `python3.12`/`python3.12-dev` and `python3-config` are still absent; that remains a blocker only for a hypothetical binding build, not for reproducing T62's closure.

## 2. Governed T97 option

New option manifest: `patches/libcap-ng-t97/build-options.tsv` (SHA-256 `e32eb8c0…`). It records:

- `build_option = DEB_BUILD_PROFILES="nopython nocheck nodoc"`;
- source-honest basis: the profile is declared by the source package itself (`Build-Profiles`/`<!nopython>` and the rules conditional);
- existing governed rules series and patch hashes; no additional source patch;
- T62 config/closure evidence hashes and the no-Python guard.

T97 used the existing governed patch series unchanged:

- series `patches/libcap-ng/series`, SHA-256 `7af265c1527cc4a5bb96991920c3a9b17c5a2932917364293393e706cf1f04e1`
- patch `patches/libcap-ng/0001-bootstrap-nopython-install.patch`, SHA-256 `a9b68fe2daa5896b302e086cf6bb5ad206de2709ae8adaf25fd4b7273fef3973`
- patched rules SHA-256 `92a9e236b1d52c0bac9b77d6ab7969231b6843de679c1a4b5c9e3a70a7d8f5cb` — equals T62.

This is a source-honest build-option reproduction, not a fallback nopython suppression. The build script does not use `-d`. The T87 build script, T87 outputs, and existing `patches/libcap-ng` outputs were not modified.

## 3. T97 clean no-`-d` build

New scripts:

- `scripts/test/m3-clean-build-t97-libcap-ng.sh`
- `scripts/test/m3-verify-t97-libcap-ng.py`

Build log: `reports/work/t97-clean-libcap-ng.log`. Output: `data/processed/m3-t97-clean/libcap-ng/`.

Invocation facts:

- fresh T62 dsc extraction (`data/raw/w3/libcap-ng/libcap-ng_0.8.4-2build2.dsc`, SHA-256 `fb7456a3…`);
- explicit profiles `nopython nocheck nodoc`;
- temporary dpkg admin chain: host + T69 target + T83 + T86 + T88 + successful T91 + T92; no host packages installed;
- target `CC=loongarch64-linux-gnu-gcc`, `CXX=loongarch64-linux-gnu-g++`; target `-isystem` headers and target library/rpath-link flags;
- `dpkg-buildpackage --admindir=<temp> -a loong64 -B -uc -us -j2`; **no `-d`, no `-nc`**.

Results:

- `check_rc=0` (full Build-Depends, nopython profile)
- `check_arch_only_rc=0` (arch-only `-B`, nopython profile)
- `build_rc=0`; `T97_CLEAN_BUILD ... build_result=SUCCESS ... include_style=isystem`
- config/log guard: `python_bindings_configured_no=yes`; no `python3-cap-ng` or `python3-libcap-ng` `.deb`; no `python_guard` failure
- outputs: `libcap-ng-dev`, `libcap-ng-utils`, `libcap-ng0`, and two dbgsym `.ddeb`s; `Binary: libcap-ng-dev libcap-ng-utils libcap-ng0`
- all 14 ELF files in the 3 debs + 2 ddebs are LoongArch (e_machine 258); **0 foreign ELF**.

## 4. Comparison with T62 references

Manifests:

- `reports/work/t97-libcap-ng-builds-manifest.tsv` (binary `.deb`s)
- `reports/work/t97-libcap-ng-ddebs-manifest.tsv` (dbgsym `.ddeb`s)
- `reports/work/t97-libcap-ng-results.tsv`
- `reports/work/t97-libcap-ng-summary.json`
- verifier log: `reports/work/t97-libcap-ng-verifier.log`

Results against the T62 build references in `data/processed/w3-build/libcap-ng/`:

| Clean package | T62 closure? | Byte-identical | Control / file list / shlibs |
|---|---:|---:|---|
| `libcap-ng0` | yes | **yes** (`92e1a255…`) | control same; file list same; shlibs same |
| `libcap-ng-dev` | no | **yes** (`99f42109…`) | control same; file list same; no shlibs both |
| `libcap-ng-utils` | no | **no** — clean `559caa14…` vs T62 `3e309ab7…` | control same; file list same; shlibs same |
| `libcap-ng0-dbgsym` | no (debug) | **yes** (`d640b97a…`) | control/file list same; no shlibs |
| `libcap-ng-utils-dbgsym` | no (debug) | **no** — clean `e1e6258d…` vs T62 `d570af40…` | control `Build-Ids` differs; file list differs; no shlibs both |

T62 binary package/count facts:

- `libcap-ng0` is the only libcap-ng package in the T62 140-package closure; the clean build adds **1** T62 closure match.
- `libcap-ng-dev` and `libcap-ng-utils` are not in the 140-package closure; they are T62 build references/extras. The T69 target status does contain `libcap-ng-dev`.
- All three clean binary debs have the same control fields, file lists, and shlibs as their T62 build references; `libcap-ng-utils` differs only in package payload bytes, and its dbgsym differs in `Build-Ids`/file list.
- No candidate deb contains Python bindings; no `python3-cap-ng`/`python3-libcap-ng` package was produced.

## 5. Updated cumulative status

Current baseline before T97: 52/81 clean candidate sources, 53/81 arch-only Build-Depends passing, 65/140 T62 matches, 150 clean candidate debs.

| measure | before T97 | after T97 |
|---|---:|---:|
| clean candidate sources | 52/81 | **53/81** |
| T62 matches | 65/140 | **66/140** |
| clean candidate debs | 150 | **153** |
| arch-only Build-Depends passing | 53/81 | 53/81 |
| clean among arch-only-passing | 52/53 | **53/53** |

**Yes: clean candidates increase 52/81 -> 53/81, and 53/53 arch-only Build-Depends-passing sources are now clean.** This closes the last nonclean arch-only-passing source (`libcap-ng`); it does not adopt a candidate or claim full M3.

## 6. Preservation and artifacts

- New T97 outputs: `data/processed/m3-t97-clean/libcap-ng/`, `reports/work/t97-*`, `patches/libcap-ng-t97/build-options.tsv`, and the two new scripts above.
- T97 did not change T62/T67b/T70/T59/T52/T53/T58, T64 attempt-4, attempt-5, canonical target-sysroot/target-shlibs, or T69–T96 outputs.
- Current attempt-5 core manifest remains 13/13 and bundle manifest remains 7/7. Prior T95/T96 derived log copies had external whitespace normalization before the T97 build (raw path logs intact); T97 did not rewrite those files or their historical manifests.
- No host package install, SSH/BMC/kexec, host QEMU, host `/etc` or `/usr` change, git commit, or docs edit was performed by T97.
- No full M3 claim is made; no candidate/repo/rootfs/ISO was changed.

See `reports/work/t97-libcap-ng-manifest.sha256` for the T97 log/script/artifact manifest.
