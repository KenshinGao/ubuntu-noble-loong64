# M3 T89 — ncurses clean build and sqlite3 TCL staging repair

Date: 2026-12-28
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Direct answer:** T89 **clean-built ncurses** and **repaired and clean-built
sqlite3**. ncurses produced 6 debs (4 T62 matches, 2 extras; 103 ELF all
LoongArch; 0 foreign); sqlite3 produced 6 dependency debs (10 ELF all
LoongArch; 0 foreign). R46 is still open: python3.12 now misses three
arch-only Build-Depends, `libbluetooth-dev`, `libnsl-dev`, and
`systemtap-sdt-dev` (full builds also miss `python3-sphinx` and
`python3-docs-theme`). No python3.12 build was attempted. No candidate
source was adopted; no full M3 claim; host attempt4 remains pending.

## 1. ncurses clean build

T72 provenance: **`rules_diff=no`**, **no local patch**, and no modified
Debian files. The four modified source files (`config.guess`, `config.sub`,
`configure`, `test/configure`) are autotools-generated and were not used;
T89 built the fresh dsc unchanged with **`series=none`**.

- Dsc: `data/raw/w3/ncurses/ncurses_6.4+20240113-1ubuntu2.2.dsc`
  (SHA256 `a7dea4604db5c8bc113eda2c4a7353f357618a74d96e404ae98655128e2f03ec`).
- Fresh extraction; T83+T86+T88 temp admin; workspace pkgconf; explicit
  target CC/CXX; target `-isystem`; `nocheck,nodoc`; `-B`; no `-d`.
- `check_rc=0`, `check_arch_only_rc=0`, **`build_rc=0`**.
- Outputs (6 debs, all `loong64`): `libncurses6`, `libncurses-dev`,
  `libncursesw6`, `libtinfo6`, `ncurses-bin`, `ncurses-examples`.
- T62 comparison: **4 matches** (`libncurses6`, `libncursesw6`,
  `libtinfo6`, `ncurses-bin`), **2 extras** (`libncurses-dev`,
  `ncurses-examples`), **0 byte-identical**. T62 has 5 ncurses packages;
  **`ncurses-base` is arch-all and was not produced by arch-only `-B`**
  (not a build failure).
- For all four matches: **file lists and shlibs fields match**. Control
  differences are `Depends`/`Pre-Depends`: clean `libc6 (>= 2.39)` versus
  reference `libc6:loong64 (>= 2.39)`; `ncurses-bin` clean Pre-Depends
  `libtinfo6 (>= 6.1)` versus reference `libtinfo6 (>= 6.4+20230603)`.
  Installed-Size is equal for the matches.
- ELF: 103 files, all LoongArch; 0 foreign.
- Log: `reports/work/t89-clean-ncurses.log`; manifest/summary:
  `t89-clean-builds-manifest.tsv`, `t89-clean-build-summary.json`.

## 2. sqlite3: TCL staging repair and clean build

### 2.1 T88 failure and fix

T88 failed because `sqlite3`'s rules hard-code
`--with-tcl=/usr/lib/loongarch64-linux-gnu/tcl8.6`, which did not exist in
the canonical target sysroot. sqlite3's configure has no `TCL_CONFIG_SH`
hook, so T89:

1. extracted the T88-built `tcl8.6-dev` and `libtcl8.6` packages into an
   isolated staging tree
   (`data/processed/m3-t89-sqlite3-staging/`), never the canonical sysroot
   or host `/usr`;
2. passed
   `--with-tcl=<staging>/usr/lib/loongarch64-linux-gnu/tcl8.6` through a
   `MAKEFLAGS` command-line override of the rules' `confflags` variable;
3. supplied the staged Tcl include/library paths through
   `DEB_CPPFLAGS_APPEND`/`DEB_LDFLAGS_APPEND`;
4. exported `TCL_CONFIG_SH` as a trace value, though the effective
   mechanism was the `confflags` override.

The configure log confirms
`--with-tcl=/data/dsh/.../m3-t89-sqlite3-staging/usr/lib/loongarch64-linux-gnu/tcl8.6`.
No source patch was applied.

### 2.2 Native host lynx needed for packaging

With TCL fixed, the first T89 sqlite3 attempt reached packaging and failed
only at `lynx -dump -nolist www/changes.html`: `lynx: command not found`.
The T88-built `lynx` is a **loong64 target binary** and cannot run natively
on the x86-64 build host; host QEMU is prohibited. T89 therefore built a
**host-native lynx** from the T88 `lynx` source
(`2.9.0rel.0-2build2`; file hashes verified against signed Sources, dsc
signature keyring-unverified rc2 in T88) in an isolated workspace prefix:

```
./configure --prefix=<workspace>/out --without-ssl --without-gnutls \
  --disable-idna --without-bzlib --with-zlib --without-brotli \
  --disable-nls --disable-ipv6
make -j2
make install
```

Host lynx binary SHA256:
`0ec069fb717e570ee155a79b954d92147571cd2737cf50a5e57ac02a9677084b`.
It is used only as a host build tool (`LYNX_CFG=/dev/null`); no host package
was installed and no host files were changed. The first failed sqlite3
attempt and staging attempt1 are preserved as `sqlite3-failed-no-lynx`,
`t89-clean-sqlite3-failed-no-lynx.log`, and
`m3-t89-sqlite3-staging-attempt1`.

### 2.3 Successful rebuild

- Fresh dsc:
  `data/raw/t88-sources/sqlite3/3.45.1-1ubuntu2.12/sqlite3_3.45.1-1ubuntu2.12.dsc`
  (SHA256 `2368527c8f807778206d7862400e8c45521c7a6ba912af910da08b45d39b1274`).
- T83+T86+T88 temp admin; T88 `tcl8.6-dev`, `libtcl8.6`, `lynx`, and T88
  deps; workspace pkgconf; explicit target CC/CXX; target `-isystem`;
  `nocheck,nodoc`; `-B`; no `-d`.
- `check_rc=0`, `mode_check_rc=0`, **`build_rc=0`**.
- Outputs (6 debs, all `loong64`): `lemon`, `libsqlite3-0`,
  `libsqlite3-dev`, `libsqlite3-tcl`, `sqlite3`, `sqlite3-tools`.
- ELF: 10 files, all LoongArch; 0 foreign. sqlite3 is not in the T62 closure,
  so all 6 debs are dependency extras (no T62 references).
- Logs: `reports/work/t89-clean-sqlite3.log`,
  `t89-clean-sqlite3-failed-no-lynx.log`,
  `t89-host-lynx-{extract,configure,make,install}.log`.
- Manifests: `t89-sqlite3-manifest.tsv`, `t89-sqlite3-results.tsv`,
  `t89-sqlite3-summary.json`.

## 3. Downstream chain after sqlite3

Rechecked with the T83+T86+T88+T89 temp admin
(`t89-downstream-preflight.tsv`):

| source | missing Build-Depends (arch-only -B) |
|---|---|
| libnsl | `libtirpc-dev` |
| libtirpc | `libkrb5-dev` |
| krb5 | `comerr-dev`, `docbook-to-man`, `libkeyutils-dev`, `libldap2-dev`, `libsasl2-dev`, `libverto-dev (>= 0.2.4)`, `ss-dev`; full adds docs (`doxygen`, `doxygen-latex`, `python3-cheetah`, `python3-lxml`, `python3-sphinx`, `tex-gyre`) |
| bluez | `libical-dev`, `libasound2-dev`, `python3-docutils` |
| systemtap | `libdebuginfod-dev`, texlive (`latex-base`, `latex-recommended`, `latex-extra`, `fonts-recommended`), `libnss3-dev`, `libnspr4-dev`, `libnss3-tools`, `xmlto`, `python3-lxml`, `latex2html`, `libavahi-client-dev`, `g++-12` |
| python3.12 | `libbluetooth-dev`, `libnsl-dev`, `systemtap-sdt-dev`; full adds `python3-sphinx`, `python3-docs-theme` |

`libsqlite3-dev` is no longer missing for systemtap or python3.12.
`gnupg2` remains blocked but its missing list is now only
`libldap2-dev`, `libusb-1.0-0-dev` (libsqlite3-dev resolved).
T69 blocked sources remain **28/81**. No further target builds were
attempted.

## 4. Cumulative status

| measure | T88 | T89 |
|---|---:|---:|
| clean candidate sources | 49/81 | **50/81** |
| T62 matches | 58/140 | **62/140** |
| clean candidate debs | 136 | **142** |
| extras | 78 | **80** |
| byte-identical | 29 | **29** |
| full-satisfied clean-built | 37/37 | **37/37** |
| T69 arch-only Build-Depends blocked | 28/81 | **28/81** |
| arch-only Build-Depends passing | 53/81 | **53/81** |
| clean-built among passing | 49/53 | **50/53** |
| not clean but Build-Depends passing | debconf, tzdata, libcap-ng, ncurses | debconf, tzdata, libcap-ng |

ncurses is the new clean source. T89's sqlite3 dependency debs are not in
the candidate-source totals above (they would be 6 extra dependency debs,
10 further ELF files). T72 rule governance remains **5/19** governed; 14
ungoverned blocked. ncurses contributed 4 T62 matches and no byte-identical
output (`ncurses-base` was not built under `-B`); the cumulative
byte-identical count remains 29.

## 5. Recommended next steps

1. **libnsl/krb5**: build libtirpc after satisfying `libkrb5-dev`; krb5's
   missing dev/doc chain is still the gating item.
2. **bluez**: build libical3 and alsa-lib (the latter needs host-native
   `python3-dev` for its conditional Build-Depends) plus python-docutils.
3. **systemtap**: still the large docs/tool chain; 13 missing arch deps.
4. **python3.12**: only after `libbluetooth-dev`, `libnsl-dev`, and
   `systemtap-sdt-dev` close; then rebuild runtime/dev and recheck
   libcap-ng/debconf/tzdata.

## 6. Artifacts

- `reports/work/m3-clean-build-t89-report.md` (this report)
- `reports/work/t89-commands.txt`
- `reports/work/t89-clean-ncurses.log`, `t89-clean-sqlite3.log`,
  `t89-clean-sqlite3-failed-no-lynx.log`
- `reports/work/t89-clean-builds-manifest.tsv`,
  `t89-clean-build-results.tsv`, `t89-clean-build-summary.json`
- `reports/work/t89-sqlite3-manifest.tsv`, `t89-sqlite3-results.tsv`,
  `t89-sqlite3-summary.json`
- `reports/work/t89-blocked-after.tsv`,
  `t89-downstream-preflight.tsv`, `t89-chain-summary.json`
- `reports/work/t89-host-lynx-{extract,configure,make,install}.log`
- Scripts: `scripts/test/m3-clean-build-t89-series.sh`,
  `m3-clean-build-t89-sqlite3.sh`, `m3-verify-t89-clean-builds.py`,
  `m3-verify-t89-sqlite3.py`, `m3-verify-t89-chain.py`
- Outputs: `data/processed/m3-t89-clean/`;
  staging: `data/processed/m3-t89-sqlite3-staging/`;
  host tool: `data/processed/m3-t89-host-tools/lynx/out/bin/lynx`

No host package installs; no host `/etc` or `/usr` changes; no SSH/BMC/kexec;
no host QEMU; no git or docs edits; no candidate/repo/rootfs/ISO changes;
canonical target sysroot/shlibs were read-only; T69–T88 outputs were not
modified. No full M3 claim; host attempt4 remains pending.
