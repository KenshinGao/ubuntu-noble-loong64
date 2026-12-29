# M3 T90 — debconf and tzdata clean builds (`-A`)

Date: 2026-12-28
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Direct answer:** **debconf and tzdata both clean-built successfully** with
native host tools and `dpkg-buildpackage -A` (no `-d`). This closes the last
arch-only nonclean candidate sources except **libcap-ng**. debconf produced
5 `all` debs, tzdata produced 3 `all` debs; **3 matches are byte-identical to
their T62 references**, 5 debs are extras, 0 ELF files. libcap-ng still cannot
configure: host `python3-config`/`Python.h` and target python3.12 files are
absent, and T87's configure failure remains. R46 (python3.12) remains open;
no full M3 claim; host attempt4 remains pending.

## 1. Host/indep tooling and helper acquisition

The native host has `perl` (5.38.2) and `/usr/bin/python3` (Python 3.12.3)
installed. Native full/`-A` preflight therefore passes debconf; tzdata
requires only `python3-natsort` and `python3-polib`.

Those two helper packages were absent from the host and from the workspace.
Their official noble source dscs were fetched and verified (both dsc GPG
verification rc 0; all source files SHA-verified):

- `natsort` 8.0.2-2 (`dsc` SHA256
  `c367ea9a816ecf534e470ce66941033a8b03853121c4a353fe1d664337c53a23`);
- `polib` 1.1.1-1 (`dsc` SHA256
  `b5ff941e16dc8595a21931c5d44329a6d0e4d8e29dffabe39efbf3b49ad4d91a`).

Building these helper packages from source would additionally require host
`python3-all` and `python3-sphinx` (the Sphinx doc build has a large
TeX/doc chain), neither available. Under the task's
acquire-or-build allowance, T90 acquired the corresponding official noble
**binary** packages, verified against the signed noble Release and
`universe/binary-amd64/Packages.gz` SHA256
`ce57756edcce0a5f7993ceb89057e1510148e04e3b85a066d780e4bc00485c8a`:

- `python3-natsort_8.0.2-2_all.deb` (SHA256
  `cd0a74bbd7c2cc06508f541e0062d0f8eddae384e9b33f3f85dfe25844afa022`);
- `python3-polib_1.1.1-1_all.deb` (SHA256
  `10bb42423abcd0c5b0fc2de40fa3aae7e2f1f298ab2a7f579a1ce19ca1e3a552`).

Both helper binary packages are `Architecture: all`.

They were **extracted to an isolated workspace path**
(`data/processed/m3-t90-pythonpath/usr/lib/python3/dist-packages`) and
exposed to the host Python via `PYTHONPATH`; no host package was installed.
Both modules imported successfully (`8.0.2` / `1.1.1`).

## 2. Build results

Both sources were built from fresh dscs with `dpkg-buildpackage -A` using
native host `gcc`/`g++`, `perl` and `python3`; no `-a loong64` was passed,
no target sysroot or target cross flags were used, no host `/usr` or `/etc`
writes occurred, and no `-d`/`-nc` was used. T72 provenance shows
`rules_diff=no` and no local patch for both; the fresh dscs were unchanged
(no series).

### 2.1 debconf — SUCCESS

- Dsc: `data/raw/w3/debconf/debconf_1.5.86ubuntu1.dsc` (SHA256
  `fc3475b7134c7780b34d21dde63bea3be2a225215a3e9f9c90e27df40189f1bc`).
- `check_rc=0`, **`check_indep_only_rc=0`**, **`build_rc=0`**.
- 5 debs, all `all`: `debconf`, `debconf-doc`, `debconf-i18n`,
  `debconf-utils`, `python3-debconf`.
- T62: **1 match** (`debconf`, byte-identical, file list identical) and
  **4 extras** (the other four packages).
- Log: `reports/work/t90-clean-debconf.log`.

### 2.2 tzdata — SUCCESS

- Dsc: `data/raw/w3/tzdata/tzdata_2026f-0ubuntu0.24.04.1.dsc` (SHA256
  `c35cb877198b7f9af1e225ff158dfda2af1e3b52b188c468126ebc73008d40da`).
- `check_rc=0`, **`check_indep_only_rc=0`**, **`build_rc=0`**.
- 3 debs, all `all`: `tzdata`, `tzdata-icu`, `tzdata-legacy`.
- T62: **2 matches** (`tzdata`, `tzdata-legacy`, both byte-identical and
  file-list identical) and **1 extra** (`tzdata-icu`).
- Log: `reports/work/t90-clean-tzdata.log`.

The helper packages were present in the temp merged admin (host + T69 +
T83 + T86 + T88 + T90 helpers) and in `PYTHONPATH` during the tzdata build.

## 3. Verification

Verifier: `scripts/test/m3-verify-t90-clean-builds.py`; summary:

- clean debs: **8** (all `all`)
- T62 matches: **3**
- extras: **5**
- byte-identical: **3** (`debconf`, `tzdata`, `tzdata-legacy`)
- ELF files: **0** (all-arch packages; no target Python ELF)
- foreign ELF: **0**
- T62 closure total: **140**

File lists match for all three matches. `reports/work/t90-clean-builds-manifest.tsv`
has every package, architecture, SHA256, reference status, and T62
comparison.

## 4. libcap-ng status

`reports/work/t90-libcap-ng-preflight.log`:

- `dpkg-checkbuilddeps` for libcap-ng with the T90 plus T86/T88/T83 admin:
  **full rc 0**, **arch-only rc 0**.
- Host `/usr/bin/python3` and `/usr/bin/python3.12` exist, but
  `python3-config`, `python3.12-config`, host `python3-dev`, and
  `/usr/include/python3.12/Python.h` are absent.
- No target `python3.12`, `python3-config`, `python3.12-config`, or `Python.h`
  files exist in the canonical target sysroot.
- T87's configure failure remains:
  `checking for python3-config... no`;
  `Python3 bindings were selected but python3-config was not found.`;
  `build_rc=2`.

No libcap-ng rebuild was attempted, no no-python/-d fallback was used, and no
success is claimed. The blocker is still the missing target python3.12
runtime/development package and usable `python3-config`.

## 5. Cumulative state and remaining blockers

| measure | T89 | T90 |
|---|---:|---:|
| clean candidate sources | 50/81 | **52/81** |
| T62 matches | 62/140 | **65/140** |
| clean candidate debs | 142 | **150** |
| extras | 80 | **85** |
| byte-identical | 29 | **32** |
| full-satisfied clean-built | 37/37 | **37/37** |
| T69 arch-only Build-Depends blocked | 28/81 | **28/81** |
| arch-only Build-Depends passing | 53/81 | **53/81** |
| clean-built among passing | 50/53 | **52/53** |
| not clean but Build-Depends passing | debconf, tzdata, libcap-ng | **libcap-ng** |

debconf and tzdata are now clean; only libcap-ng remains nonclean among
arch-only Build-Depends-passing sources. T69 blocked remains 28/81; no T69
blocked source mentions `python3-natsort`/`python3-polib`, so the helper
acquisition does not change that count. T72 rule governance remains **5/19**
governed; 14 ungoverned blocked.

Remaining blockers:

1. **libcap-ng**: actual Python build dependency (`python3-config` and target
   python3.12 runtime/dev) still missing.
2. **R46/python3.12**: still needs `libbluetooth-dev`, `libnsl-dev`,
   `systemtap-sdt-dev` (full adds `python3-sphinx`/`python3-docs-theme`).
3. **T69 arch-only blocked**: 28 sources remain Build-Depends blocked.

## 6. Artifacts

- `reports/work/m3-clean-build-debconf-tzdata-report.md` (this report)
- `reports/work/t90-commands.txt`
- `reports/work/t90-source-manifest.tsv`, `t90-source-files.tsv`,
  `t90-release-verification.tsv`, `t90-binary-manifest.tsv`
- `reports/work/t90-clean-debconf.log`, `t90-clean-tzdata.log`
- `reports/work/t90-clean-builds-manifest.tsv`,
  `t90-clean-build-results.tsv`, `t90-clean-build-summary.json`
- `reports/work/t90-libcap-ng-preflight.log`
- Scripts: `scripts/test/m3-fetch-t90-indep.py`,
  `m3-fetch-t90-bins.py`, `m3-clean-build-t90-indep.sh`,
  `m3-verify-t90-clean-builds.py`
- Outputs: `data/processed/m3-t90-clean/{debconf,tzdata}/`;
  helper staging: `data/processed/m3-t90-pythonpath/`

No host package installs; no host `/etc` or `/usr` changes; no SSH/BMC/kexec;
no host QEMU; no git/docs edits; no candidate/repo/rootfs/ISO changes;
canonical target sysroot/shlibs were read-only; T69–T89 outputs were not
modified. No full M3 claim; host attempt4 remains pending.
