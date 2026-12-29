# M3 T88 — target python3.12 Build-Depends chain (R46)

Date: 2026-12-28
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Direct answer:** **R46 is not closed; python3.12 was not clean-built.** T88
acquired and verified official noble sources for the chain and clean-built
**7 source packages producing 18 debs** (all `loong64`; 18 ELF files, all
LoongArch, 0 foreign). T88 resolved 3 of the 7 direct missing Build-Depends
packages (`libgdbm-dev`, `libgpm2`, `valgrind-if-available`) and built four
prerequisites for sqlite3/bluez (`ell`, `tcl8.6`, `brotli` with `nopython`,
`lynx`). **python3.12 still lacks four arch-only Build-Depends:**
`libbluetooth-dev`, `libnsl-dev`, `libsqlite3-dev`, `systemtap-sdt-dev`;
full-build docs additionally lack `python3-sphinx` and `python3-docs-theme`.
No `python3.12` build was attempted; no false success. No candidate source
was adopted; no full M3 claim; host attempt4 remains pending.

T88 newly makes **`ncurses`** pass arch-only Build-Depends (via
`libgpm-dev` plus the T86 pkgconf tool), reducing T69 blocked sources
29 -> 28. Clean candidate count remains **49/81**.

## 1. Source acquisition and provenance

- T88 reused the T86 signed Release/Sources indexes and verified all three
  Releases with `gpgv` (`noble`, `noble-updates`, `noble-security`, rc 0).
- New T88 sources: **14 source packages, 45 files**, downloaded from
  `https://archive.ubuntu.com/ubuntu/`; all file SHA256s were verified
  against the signed Sources indexes. Manifest:
  `reports/work/t88-source-manifest.tsv`; file hashes:
  `reports/work/t88-source-files.tsv`.
- dsc signature status: **8 verified (rc 0)**, **6 not verified (rc 2)**
  (`bluez`, `sqlite3`, `valgrind-if-available`, `alsa-lib`, `lynx`,
  `brotli`). This is a keyring gap, not a source-file hash failure.
- T86 already supplied verified sources for **python3.12
  `3.12.3-1ubuntu0.19`** and **systemtap `5.0-2ubuntu1`**; T88 reused them,
  not re-downloaded them.

Versions acquired in T88:

| source | version | pocket/component |
|---|---|---|
| gdbm | 1.23-5.1build1 | noble/main |
| bluez | 5.72-0ubuntu5.8 | noble-updates/main |
| libnsl | 1.3.0-3build3 | noble/main |
| sqlite3 | 3.45.1-1ubuntu2.12 | noble-updates/main |
| gpm | 1.20.7-11 | noble/main |
| valgrind-if-available | 3.18.1-1-1 | noble/universe |
| libical3 | 3.0.17-1.1build3 | noble/main |
| python-docutils | 0.20.1+dfsg-3 | noble/main |
| alsa-lib | 1.2.11-1ubuntu0.6 | noble-updates/main |
| ell | 0.64-1 | noble/universe |
| libtirpc | 1.3.4+ds-1.1build1 | noble/main |
| tcl8.6 | 8.6.14+dfsg-1build1 | noble/main |
| lynx | 2.9.0rel.0-2build2 | noble/universe |
| brotli | 1.1.0-2ubuntu0.1 | noble-updates/main |

Source URLs, dsc hashes, Release/Sources provenance, signatures, and local
paths are in `reports/work/t88-source-manifest.tsv` and
`reports/work/t88-release-verification.tsv`.

## 2. Exact chain classification

### 2.1 python3.12 direct Build-Depends

T86 preflight for `python3.12` with `nocheck,nodoc` and `-B` initially
missed seven arch packages plus two docs packages:

| direct missing | class | T88 outcome |
|---|---|---|
| `libgdbm-dev` | target dev/lib | **built** from gdbm |
| `libgpm2` | target runtime | **built** from gpm |
| `valgrind-if-available` | tool wrapper | **built** from valgrind-if-available |
| `libbluetooth-dev` | target dev/lib | blocked (bluez chain) |
| `libnsl-dev` | target dev/lib | blocked (libnsl/libtirpc/krb5 chain) |
| `libsqlite3-dev` | target dev/lib | blocked (sqlite3 Tcl config; Build-Depends now pass) |
| `systemtap-sdt-dev` | target dev/tool | blocked (systemtap chain) |
| `python3-sphinx`, `python3-docs-theme` | docs, full only | not needed for `-B`; remain missing |

Current `python3.12` arch-only preflight:

```
dpkg-checkbuilddeps: error: Unmet build dependencies:
  libbluetooth-dev libnsl-dev libsqlite3-dev systemtap-sdt-dev
```

Full preflight additionally reports `python3-sphinx python3-docs-theme`.
Evidence: `reports/work/t88-python312-preflight.log`.

### 2.2 Built prerequisite chain

- **gdbm** -> `libgdbm6t64`, `libgdbm-compat4t64`, `libgdbm-dev`,
  `libgdbm-compat-dev`, `gdbmtool`.
- **gpm** -> `gpm`, `libgpm2`, `libgpm-dev`.
- **valgrind-if-available** -> `valgrind-if-available` (the loong64 source
  does not require the full valgrind package; the valgrind dependency is
  arch-restricted to other architectures).
- **ell** -> `libell0`, `libell-dev` (bluez prerequisite).
- **tcl8.6** -> `libtcl8.6`, `tcl8.6`, `tcl8.6-dev` (sqlite3 prerequisite).
- **brotli** `1.1.0-2ubuntu0.1` with the source-provided **`nopython`**
  profile -> `brotli`, `libbrotli1`, `libbrotli-dev`; `python3-brotli` is
  intentionally omitted. Base profiles remained `nocheck,nodoc`; no `-d`.
  The default-profile attempt failed in pybuild because the host Python
  looked for target `_sysconfigdata__loongarch64-linux-gnu`; that failure is
  preserved as `brotli-failed-prechain`.
- **lynx** -> `lynx` (sqlite3 prerequisite).

### 2.3 Remaining recursive blockers

- **libsqlite3-dev**: `sqlite3` now passes Build-Depends (tcl8.6-dev and
  lynx are built), but the build fails at configure:
  `/usr/lib/loongarch64-linux-gnu/tcl8.6 directory doesn't contain
  tclConfig.sh`. The tcl8.6-dev package was built, but canonical
  `target-sysroot` is read-only and host `/usr` changes are forbidden; no
  isolated Tcl staging path was wired into sqlite3's rules. Exact status:
  `build_rc=2`, 0 debs.
- **libnsl-dev**: `libnsl` needs `libtirpc-dev`; `libtirpc` needs
  `libkrb5-dev`; the T86 krb5 source tree remains blocked by its own chain
  (`comerr-dev`, `docbook-to-man`, `libkeyutils-dev`, `libldap2-dev`,
  `libsasl2-dev`, `libverto-dev`, `ss-dev`).
- **libbluetooth-dev**: `bluez` needs `libical-dev`, `libasound2-dev`,
  `python3-docutils` (libell-dev is now satisfied):
  - `libical3` still needs `libicu-dev`, `libgirepository1.0-dev`,
    `libxml2-dev`, `valac`, `gtk-doc-tools`, `doxygen`;
  - `alsa-lib` still needs `python3-dev:native` (host-native; full build also
    needs doxygen/graphviz);
  - `python-docutils` full build still needs `python3-roman` (it is an
    arch-all source; `-B` alone produces no package).
- **systemtap-sdt-dev**: systemtap still needs `libdebuginfod-dev`,
  `libsqlite3-dev`, texlive packages (`latex-base`, `latex-recommended`,
  `latex-extra`, `fonts-recommended`), `libnss3-dev`, `libnspr4-dev`,
  `libnss3-tools`, `xmlto`, `python3-lxml`, `latex2html`,
  `libavahi-client-dev`, `g++-12`.

## 3. Build results

All builds used fresh dscs, a temp merged admin of host + T69 target +
T83 + T86 + prior T88 debs, explicit target `CC/CXX`, target `-isystem` /
`-L` / `-rpath-link`, `nocheck,nodoc`, `-B`, and **no `-d`/`-nc`**.

Successes:

| source | build_rc | debs |
|---|---:|---:|
| gdbm | 0 | 5 |
| gpm | 0 | 3 |
| valgrind-if-available | 0 | 1 |
| ell | 0 | 2 |
| tcl8.6 | 0 | 3 |
| brotli (`nopython`) | 0 | 3 |
| lynx | 0 | 1 |
| **total** | | **18** |

Failed:

- **sqlite3**: `check_rc=0`, `mode_check_rc=0`, **`build_rc=2`**, 0 debs;
  exact failure is the missing `tclConfig.sh` path above.

Not attempted because preflight failed: `bluez`, `libnsl`, `libtirpc`,
`libical3`, `python-docutils`, `alsa-lib`; plus T86 `systemtap` and
`python3.12` (four direct blockers).

Verification: `reports/work/t88-builddeps-manifest.tsv` (18 debs, all
`loong64`; 18 ELF, all LoongArch; 0 foreign);
`t88-builddeps-summary.json`; build logs `t88-builddeps-*.log`. Preserved
failed-attempt logs/dirs: `brotli-failed-prechain`, `lynx-failed-prechain`,
`sqlite3-failed-prechain`.

## 4. Downstream Build-Depends checks (T88 admin)

`reports/work/t88-bddep-checks.log`:

- `libcap-ng`: full rc 0, arch rc 0. Actual build remains failed at
  `python3-config` (T87).
- `debconf`: full rc 1, missing `perl`; arch rc 0 (arch-all source).
- `tzdata`: full rc 1, missing `python3-natsort`, `python3-polib`; arch rc 0
  (arch-all source).

No downstream clean build was attempted because target python3.12 itself
could not be built.

## 5. Candidate cumulative state

| measure | T87 | T88 |
|---|---:|---:|
| clean candidate sources | 49/81 | **49/81** |
| T62 matches | 58/140 | **58/140** |
| clean candidate debs | 136 | **136** |
| extras | 78 | **78** |
| byte-identical | 29 | **29** |
| full-satisfied clean-built | 37/37 | **37/37** |
| T69 arch-only Build-Depends blocked | 29/81 | **28/81** |
| arch-only Build-Depends passing | 52/81 | **53/81** |
| clean-built among passing | 49/52 | **49/53** |
| not clean but Build-Depends passing | debconf, tzdata, libcap-ng | debconf, tzdata, libcap-ng, **ncurses** |

T88 newly unblocked `ncurses`; it did not clean-build any T69 candidate.
The 28 remaining T69 blocked sources are in `t88-blocked-after.tsv`.
T72 rule governance is unchanged: **5/19** rule sources governed; **14**
ungoverned blocked. T88 built no candidate source and made no adoption.

## 6. Recommended next steps

1. **sqlite3**: create an isolated Tcl 8.6 staging path or approved
   cross-configure adjustment so `tclConfig.sh` is found; then build
   sqlite3 and `libsqlite3-dev`.
2. **libnsl**: build `libtirpc` (needs `libkrb5-dev`) or decide a governed
   bootstrap path for krb5's own missing dev packages.
3. **bluez**: resolve libical3 docs/GIR deps and native Python dev for
   alsa-lib, plus python-docutils full deps; build bluez to get
   `libbluetooth-dev`.
4. **systemtap**: its Build-Depends remain a large docs/tool chain;
   evaluate minimal packaging/profiles or an approved official-binary
   fallback only if policy permits.
5. Only after those close, perform the T88 clean no-`-d` python3.12 build,
   recheck python3-defaults, and revisit libcap-ng/debconf/tzdata.

The brotli `nopython` choice is a documented bootstrap deviation for a
transitive dependency only; it omitted `python3-brotli`, not a target
library. A strict `nocheck,nodoc`-only dependency build would need target
python3.12 first and would be circular.

## 7. Artifacts

- `reports/work/m3-python312-report.md` (this report)
- `reports/work/t88-commands.txt`
- `reports/work/t88-release-verification.tsv`,
  `t88-source-manifest.tsv`, `t88-source-files.tsv`,
  `t88-chain-preflight.tsv`, `t88-python312-preflight.log`
- `reports/work/t88-builddeps-manifest.tsv`,
  `t88-builddeps-summary.json`, `t88-bddep-checks.log`,
  `t88-blocked-after.tsv`
- `reports/work/t88-builddeps-*.log` (including preserved failed attempts)
- `scripts/test/m3-fetch-t88-chain.py`,
  `m3-builddeps-t88.sh`, `m3-verify-t88-chain.py`
- Source trees: `data/raw/t88-sources/`; built outputs:
  `data/processed/m3-t88-builddeps/`

No host package installs; no host `/etc` or `/usr` changes; no SSH/BMC/kexec;
no host QEMU; no git commit or docs edits; no candidate/repo/rootfs/ISO
changes; canonical target sysroot/shlibs stayed read-only; T53/T58 and
T69–T87 outputs were not modified. No full M3 claim; host attempt4 remains
pending.
