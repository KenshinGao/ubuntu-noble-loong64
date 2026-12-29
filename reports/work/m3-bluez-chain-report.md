# M3 T92 — bluez/libbluetooth-dev chain (build host only)

**Direct answer:** T92 built the feasible Python leaves **python3-roman 3.3-3** and
**python3-docutils 0.20.1+dfsg-3** (4 Architecture: all debs; 0 ELF), which satisfies
bluez's `python3-docutils` Build-Depends. The bluez chain does **not** close:
**bluez** still needs **libical-dev** and **libasound2-dev**; **libical3** still needs
`libicu-dev`, `libgirepository1.0-dev`, `libxml2-dev`, `valac`,
`gtk-doc-tools`, and `doxygen`; **alsa-lib** still needs host-native
`python3-dev`. `libbluetooth-dev`/bluez were therefore not built. The post-T92
python3.12 preflight still needs `libbluetooth-dev` and `systemtap-sdt-dev`
(full adds `python3-sphinx` and `python3-docs-theme`). No python3.12 build was
attempted. No host packages or host `/etc`/`/usr` changes, no candidate/repo/rootfs/ISO
changes, and no full M3 claim.

## 1. Scope and constraints

- Build-host only; test host OFF; no SSH/BMC/kexec; no host QEMU.
- No host package installs and no host `/etc` or `/usr` changes.
- No `-d`; target architecture package builds use `-B`; Architecture: all packages use
  `-A` with the same T92 admin and explicit target CC/CXX.
- T92 temp admin: host + T69 target + T83 + T86 + T88 + T91 + prior T92 debs. The
  downstream python3.12 preflight additionally includes T89 sqlite3 debs, so the known
  T89 `libsqlite3-dev` is not misreported as missing.
- T92 used isolated `data/processed/m3-t92-staging` and `m3-t92-host-tools`; the
  canonical target sysroot/shlibs were read-only. T69–T91 outputs were not modified.
- Profiles: `nocheck,nodoc` for all checks. `bluez`, `libical3`, `alsa-lib`, and
  `python3.12` use normal build profiles only; their stated blockers are not removed by
  `nocheck,nodoc` (bluez's `check` and libical3's `python3-gi` are the gated entries).

## 2. Built and verified

| source | version | flag | check_rc | mode_check_rc | build_rc | debs | ELF | status |
|---|---|---:|---:|---:|---:|---:|---:|---|
| python-roman | 3.3-3 | -A | 0 | 0 | 0 | 1 | 0 | SUCCESS |
| python-docutils | 0.20.1+dfsg-3 | -A | 0 | 0 | 0 | 3 | 0 | SUCCESS |

Both builds produced only `Architecture: all` debs. T92 verification found **4 debs**,
**0 ELF**, **0 foreign ELF** (see `t92-chain-summary.json`). Built package SHAs:

| package | version | SHA256 |
|---|---|---|
| python3-roman | 3.3-3 | `e0efbfab543825686364edad2e8cacb2911cb9ad62de789dfa90a70cdd923a25` |
| python3-docutils | 0.20.1+dfsg-3 | `2b49b50dc506fc184a99c215e148757eb3cbc96cbe464f1a63ad9599f0f88148` |
| docutils-common | 0.20.1+dfsg-3 | `29b92c44728184c767ff98b6a3cd836d72989ee7c39656961a25b9bff635eb7b` |
| docutils-doc | 0.20.1+dfsg-3 | `fc2a0f8dab680a72b9731bea64c36a41969b9d22f3cad7520c66b4d5e54225c3` |

`python3-docutils` now supplies the bluez-required Python package; `python3-roman`
supplies python-docutils' build dependency. No bluez, libical, or alsa package was
built, so no bluez/libbluetooth-dev success is claimed.

## 3. Actual preflights and recursive blockers

Initial T92 preflight (before the two Python builds), from `t92-preflight.log`, against
the actual host+T69+T83+T86+T88+T91 admin with `nocheck,nodoc`:

- **bluez:** full and `-B` missing `libical-dev`, `libasound2-dev`, `python3-docutils`.
- **libical3:** full and `-B` missing `libicu-dev`, `libgirepository1.0-dev`,
  `libxml2-dev`, `valac`, `gtk-doc-tools`, `doxygen`.
- **alsa-lib:** full missing `python3-dev:native`, `doxygen`, `graphviz`; `-B` missing
  `python3-dev:native`.
- **python-docutils:** full and `-A` missing `python3-roman`.
- **python-roman:** full and `-A` satisfied (`rc=0`).

Post-T92 downstream recheck (`t92-downstream-preflight.log`; includes T89 sqlite3 debs):

- **bluez:** full and `-B` now miss only **`libical-dev` and `libasound2-dev`**.
- **libical3:** still misses all six packages above in both full and `-B`.
- **alsa-lib:** full misses `python3-dev:native`, `doxygen`, `graphviz`; `-B` misses
  **`python3-dev:native`**.
- **python-docutils** and **python-roman:** full and `-A` now pass (`rc=0`).
- **python3.12:** full misses `libbluetooth-dev`, `systemtap-sdt-dev`,
  `python3-sphinx`, `python3-docs-theme`; `-B` misses only **`libbluetooth-dev`** and
  **`systemtap-sdt-dev`**. `libnsl-dev`/`libsqlite3-dev` are satisfied by T91/T89 in
  this admin.

Recursive blockers for the unbuilt branches (source-index Build-Depends inspected to
avoid a blind retry):

- **bluez -> libical-dev -> libical3:** libical3 requires the six packages above.
  Their own relevant chains are not quick:
  - `libicu-dev` comes from `icu` (heavy target ICU build; not attempted).
  - `libgirepository1.0-dev` comes from `gobject-introspection`, whose source needs
    target/ native Python development (`python3-dev:any`, `libpython3-dev`), GIR/GLib
    development, and `qemu-user <cross>`/native tooling; host `python3-dev` is absent.
  - `libxml2-dev` comes from `libxml2`; its arch Build-Depends include `libicu-dev`,
    `liblzma-dev`, Python development unless `nopython`, and zlib development.
  - `valac` comes from `vala` and depends on `gobject-introspection`/GIR development.
  - `gtk-doc-tools` (`gtk-doc`) and `doxygen` are documentation chains; they were not
    attempted under the T92 instruction not to attempt huge doc chains unless quick.
- **bluez -> libasound2-dev -> alsa-lib:** alsa-lib's actual `-B` blocker is
  **`python3-dev:native`** (`libpython3-dev` was already satisfied in the admin);
  the full build additionally needs `doxygen`/`graphviz`. Host `python3-dev` is absent,
  and `:native` cannot be satisfied by a target-architecture package. Supplying it would
  require host Python development, which is also part of the still-open R46/python3.12
  area. No host package install or `-d` workaround was used.
- **python3.12:** after T92 it still requires `libbluetooth-dev` (via bluez) and
  `systemtap-sdt-dev`; full adds `python3-sphinx`/`python3-docs-theme`. T92 did not
  build python3.12 because the bluez chain did not close.

## 4. Build method, workarounds, and provenance

### Build method

The T92 builder includes T83/T86/T88/T91 debs in the temporary admin and seeds the T92
staging include/library overlay from T88/T91 debs (not from the canonical sysroot).
`python-docutils` is built with `-A` and must find `python3-roman`; both are
Architecture: all.

Two arch-all cross-pybuild issues were handled without host writes:

1. The target `DEB_HOST_MULTIARCH=loongarch64-linux-gnu` makes pybuild select
   `_sysconfigdata__loongarch64-linux-gnu`, which host Python does not have
   (`ModuleNotFoundError`). Build the two all-arch Python packages with
   `_PYTHON_SYSCONFIGDATA_NAME=_sysconfigdata__x86_64-linux-gnu` (the host Python
   sysconfigdata), as recorded in `t92-commands.txt`.
2. `python-docutils`'s `debian/rules` runs `PYTHONPATH=. python3 tools/buildhtml.py`;
   this overrode the builder's PYTHONPATH and hid the staged `roman.py`. A T92
   host-tools `python3` wrapper prepends the T92 staging `dist-packages` to
   `PYTHONPATH` before exec'ing `/usr/bin/python3`; no source or host installation was
   changed.

Failed attempts are preserved, not counted as successes:
`t92-builddeps-python-roman-failed-target-sysconfigdata.log`,
`t92-builddeps-python-docutils-failed-no-roman-path.log`,
`t92-builddeps-python-docutils-failed-pythonpath-overridden.log`.
The final T92 build logs are `t92-builddeps-python-roman.log` and
`t92-builddeps-python-docutils.log`; status files are under the source output dirs.

### Source provenance

Full URLs, SHA256s, and combined rows are in `t92-chain-source-provenance.tsv`; source
file hashes are in `t92-source-files.tsv`.

| source | version | pocket | dsc SHA256 (prefix) | dsc GPG | files |
|---|---|---|---|---:|---|
| python-roman | 3.3-3 | noble/main | `f19d1b4b95f8...` | rc 0 | 3/3 verified |
| python-docutils | 0.20.1+dfsg-3 | noble/main | `46832afd2f43...` | rc 0 (expired signer key, good signature) | 3/3 verified |
| bluez | 5.72-0ubuntu5.8 | noble-updates/main | `007a904b10c2...` | rc 2 (no public key) | 3/3 verified |
| libical3 | 3.0.17-1.1build3 | noble/main | `f9c0a7aac2cf...` | rc 0 | 3/3 verified |
| alsa-lib | 1.2.11-1ubuntu0.6 | noble-updates/main | `735d194c8058...` | rc 2 (no public key) | 4/4 verified |

- python-roman was fetched/verified by T92 from the signed noble source index; T92
  release verification returned `gpgv_rc=0` for `noble`, `noble-updates`, and
  `noble-security`.
- bluez, libical3, alsa-lib, and python-docutils are the already-fetched T88 source
  trees; their T88 source manifests record release-index verification and all source
  files SHA-verified. bluez and alsa-lib dsc signatures are explicitly `rc=2` (no public
  key in keyring), not claimed as verified signatures. Source files were still
  SHA-verified.
- No source for ICU, gobject-introspection, libxml2, vala, gtk-doc, or doxygen was
  fetched or built in T92; their dependencies were inspected from the signed-source
  index only for the recursive blocker analysis above.

## 5. Verification, references, and cumulative state

- T92 deb/ELF verification: 4 debs, all `all`, 0 ELF, 0 foreign; manifest and summary are
  `t92-chain-debs-manifest.tsv`, `t92-chain-builds-results.tsv`,
  `t92-chain-summary.json`.
- Python import smoke check from the isolated staging: `roman` and `docutils 0.20.1`
  import successfully.
- T62 reference check: `t92-t62-ref-check.tsv` finds **no T62 closure entries** for
  python3-roman, python3-docutils, docutils-common, or docutils-doc. T92 built no T62
  matches; T62 counts remain 65/140 and clean candidates remain 52/81. T92 built no
  T69 candidate; T69 blocked candidates remain 28/81.
- Host tooling is recorded in `t92-host-tools.tsv`; no host package was installed or
  modified. The T92 Python wrapper and host sysconfig override are build-environment
  workarounds, not host changes.
- No candidate adoption, repository/rootfs/ISO change, or downstream clean build was
  performed. libcap-ng's Python3.12 blocker is unchanged; no full M3 claim.

## 6. Next steps

1. **alsa-lib:** supply host-native `python3-dev` (and ensure target `libpython3-dev`
   remains available) while respecting no-host-install rules. Host Python development is
   tied to the open python3.12/R46 work; no `-d` fallback should be used. Full docs add
   `doxygen`/`graphviz`.
2. **libical3:** resolve `libicu-dev`, `libgirepository1.0-dev`, `libxml2-dev`, `valac`,
   `gtk-doc-tools`, and `doxygen`. This requires ICU, GIR/Python-development, libxml2,
   vala, and doc tooling; the doc branches should be attempted only if justified as
   quick or with an explicitly documented profile that does not bypass required deps.
3. **bluez:** after `libical-dev` and `libasound2-dev` exist, build bluez with the T92
   admin to obtain `libbluetooth-dev`; then rerun the python3.12 preflight. It will still
   need `systemtap-sdt-dev` (full also `python3-sphinx`/`python3-docs-theme`).
4. Keep test host OFF; do not claim full M3. Host attempt4 remains pending.

## 7. Artifacts

- Report: `reports/work/m3-bluez-chain-report.md`
- Commands: `reports/work/t92-commands.txt`
- Preflights: `reports/work/t92-preflight.log`,
  `reports/work/t92-downstream-preflight.log`
- Source provenance: `reports/work/t92-source-manifest.tsv`,
  `reports/work/t92-source-files.tsv`, `reports/work/t92-release-verification.tsv`,
  `reports/work/t92-chain-source-provenance.tsv`
- Builds/logs: `reports/work/t92-builddeps-python-roman.log`,
  `reports/work/t92-builddeps-python-docutils.log`,
  `reports/work/t92-builddeps-python-*.log` failed attempts;
  `data/processed/m3-t92-builddeps/`
- Verification: `reports/work/t92-chain-debs-manifest.tsv`,
  `reports/work/t92-chain-builds-results.tsv`,
  `reports/work/t92-chain-summary.json`,
  `reports/work/t92-t62-ref-check.tsv`
- Tooling: `reports/work/t92-host-tools.tsv`, `reports/work/t92-shlibs.local`
- Scripts: `scripts/test/m3-fetch-t92-chain.py`,
  `scripts/test/m3-builddeps-t92.sh`,
  `scripts/test/m3-check-t92-preflight.py`,
  `scripts/test/m3-verify-t92-chain.py`,
  `scripts/test/m3-check-t92-downstream.py`
