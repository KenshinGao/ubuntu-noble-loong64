# M3 T86 — acquired Ubuntu build dependencies for T85 rule work

Date: 2026-12-28 (T86 window ~05:13–05:23 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Direct answer:** T86 downloaded and verified official Ubuntu noble sources
for nine packages, built **pkgconf** (5 target debs + workspace-native host
tool), **autoconf-archive** (1 all-arch deb), and **python3-defaults**
(16 target meta/arch debs), and verified that **cryptsetup, dpkg, and
libcap-ng now pass full and arch-only Build-Depends checks** with a temp
admin containing the new artifacts. The T69 arch-only Build-Depends-blocked
set is now **29/81** (32 after T83/T84; three newly pass). **OpenLDAP and the
optional sources remain blocked**; no candidate source was clean-built,
adopted, or released. No full M3 claim is made. Host attempt4 remains
pending.

## 1. Scope and constraints

- Build host only. No host package installs; no host `/etc` or `/usr` edits;
  no SSH/BMC/kexec; no host QEMU; no git commits or docs edits; no candidate/
  repo/rootfs/ISO changes.
- T53/T58 target sysroot and canonical `target-sysroot`/`target-shlibs` were
  read-only. T62/T67b/T70/T64-attempt4/T59/T52/T53/T58 and T69–T85 outputs
  were not modified.
- Official archive.ubuntu.com HTTPS was used. No external non-Ubuntu source
  was used.
- New T86 outputs: `data/raw/t86-sources/`,
  `data/processed/m3-t86-builddeps/`, `reports/work/t86-*`,
  `reports/work/m3-builddeps-t86-report.md`, and scripts
  `scripts/test/m3-{fetch-t86-sources.py,builddeps-t86.sh,build-host-pkgconf-t86.sh,verify-t86-builddeps.py}`.
- No `-d`, no `-nc`, no host package install fallback.

## 2. Source acquisition and integrity

### 2.1 Archive verification

For `noble`, `noble-updates`, and `noble-security`:

- Retrieved `Release`, `Release.gpg`, and `main`/`universe` `Sources.gz`.
- **`gpgv` with `/usr/share/keyrings/ubuntu-archive-keyring.gpg` verified all
  three Release signatures (rc=0)** as the Ubuntu Archive Automatic Signing
  Key (2018), key `F6ECB3762474EDA9D21B7022871920D1991BC93C`.
- Every `Sources.gz` SHA256 matched the signed Release file.
- Exact URLs, Release/Sources provenance, and hashes:
  `reports/work/t86-release-verification.tsv`,
  `reports/work/t86-source-manifest.tsv`,
  `reports/work/t86-source-files.tsv`.

### 2.2 Selected sources (9 packages; 28 files)

| source | version | pocket/component | build status |
|---|---|---|---|
| `pkgconf` | `1.8.1-2build1` | noble/main | **built** |
| `python3-defaults` | `3.12.3-0ubuntu2.1` | noble-updates/main | **built** |
| `autoconf-archive` | `20220903-3` | noble/universe | **built** |
| `openldap` | `2.6.10+dfsg-0ubuntu0.24.04.1` | noble-updates/main | blocked |
| `krb5` | `1.20.1-6ubuntu2.13` | noble-updates/main | blocked; optional |
| `nghttp2` | `1.59.0-1ubuntu0.5` | noble-updates/main | blocked; optional |
| `libxslt` | `1.1.39-0exp1ubuntu0.24.04.3` | noble-updates/main | blocked; optional |
| `systemtap` | `5.0-2ubuntu1` | noble/universe | blocked; optional |
| `python3.12` | `3.12.3-1ubuntu0.19` | noble-updates/main | blocked; not built |

All **28 downloaded source files** (dsc, orig, debian) matched the SHA256
entries in the signed Sources indexes. 9 `.dsc` files had their integral
checksums checked against Sources.

### 2.3 dsc GPG status

Using existing keyrings only:

- **dsc GPG verified (rc=0): 3/9** — `pkgconf`, `autoconf-archive`,
  `systemtap` (Debian keyring).
- **dsc GPG unverified (rc=2): 6/9** — signer key not present in the
  existing Ubuntu/Debian keyrings (`python3-defaults`, `openldap`, `krb5`,
  `nghttp2`, `libxslt`, `python3.12`).
- The unverified dsc files are still anchored by the **signed Release →
  Sources SHA256** chain; they are not claimed as dsc-GPG-verified.
  Per-source status is recorded in `t86-source-manifest.tsv`.

## 3. Built dependency packages

All target builds used explicit target `CC/CXX`, target `-isystem`/`-L`/
`-Wl,-rpath-link`, profiles `nocheck,nodoc`, a temp admin with host + T69
target + T83 deps + prior T86 debs, and no `-d`/`-nc`.

### 3.1 pkgconf

- Target source: `pkgconf` 1.8.1-2build1, `-B`; `check_rc=0`,
  `mode_check_rc=0`, `build_rc=0`.
- 5 target debs: `pkgconf`, `pkgconf-bin`, `libpkgconf3`, `libpkgconf-dev`,
  `pkg-config` (all loong64).
- Workspace-native host tool built from the same source **without install**:
  `data/processed/m3-t86-builddeps/host-tools/pkgconf/bin/pkgconf`,
  version 1.8.1, SHA256
  `5ae9c57ac0d75eba13c566277f7e79b469da28b8e8590619d2482b433b1ac941`.
- Logs: `reports/work/t86-builddeps-pkgconf.log`,
  `reports/work/t86-host-pkgconf.log`.

### 3.2 autoconf-archive

- Source: `autoconf-archive` 20220903-3, `-A` (Architecture: all);
  `check_rc=0`, `mode_check_rc=0`, `build_rc=0`.
- 1 deb: `autoconf-archive_20220903-3_all.deb`.
- Log: `reports/work/t86-builddeps-autoconf-archive.log`.

### 3.3 python3-defaults

- Source: `python3-defaults` 3.12.3-0ubuntu2.1, `-B`;
  `check_rc=0`, `mode_check_rc=0`, `build_rc=0`.
- 16 target debs, including the required `python3`, `python3-all-dev`, and
  `libpython3-all-dev` packages. Full list and SHAs in
  `t86-builddeps-manifest.tsv`.
- **Caveat:** these are meta packages. `python3` depends on `python3.12`;
  `libpython3-all-dev` depends on `libpython3.12-dev`. Target `python3.12`
  is still absent, and the separately downloaded `python3.12` source remains
  blocked (see §5). Thus `libcap-ng` Build-Depends-check success does **not**
  prove an actual Python-enabled clean build; no clean build was attempted.
- Log: `reports/work/t86-builddeps-python3-defaults.log`.

### 3.4 Aggregated T86 dependency build verification

- Target debs built: **22** (pkgconf 5, autoconf-archive 1,
  python3-defaults 16).
- ELF audit: **2 ELF files, both LoongArch, 0 foreign**:
  - `libpkgconf3` — 1 DYN
  - `pkgconf-bin` — 1 EXEC
  - all other debs are arch-all/meta/scripts with no ELF.
- Manifest: `reports/work/t86-builddeps-manifest.tsv`;
  summary: `reports/work/t86-builddeps-summary.json`.
- No T62 candidate closure comparison is applicable to these dependency debs
  (they are not candidate source packages; no adoption).

## 4. Previously blocked source checks

Temp admin: host + T69 target + T83 deps + all 22 T86 debs. Results
(`reports/work/t86-bddep-checks.log`, `t86-blocked-after.tsv`):

| source | full | arch-only | result |
|---|---:|---:|---|
| `cryptsetup` | rc=0 | rc=0 | **Build-Depends now pass** |
| `dpkg` | rc=0 | rc=0 | **Build-Depends now pass** |
| `libcap-ng` | rc=0 | rc=0 | **Build-Depends now pass** (T72 rule source) |

`apt` was already passing from T83/T84. T86's temp admin thus unblocks
**cryptsetup, dpkg, libcap-ng**; no clean build of these was performed.

T69 arch-only Build-Depends-blocked:

- original T69: **33 / 81**
- after T83/T84 (apt passing/clean): **32 / 81**
- after T86: **29 / 81**
- T86 arch-only Build-Depends passing: **52 / 81**

Remaining 29 blocked sources (exact missing/conflict rows in
`reports/work/t86-blocked-after.tsv`):

`apparmor`, `audit`, `base-passwd`, `bash`, `chrony`, `coreutils`, `curl`,
`db5.3`, `dbus`, `expat`, `gcc-14`, `glibc`, `gnupg2`, `iproute2`, `json-c`,
`kmod`, `libcap2`, `libffi`, `libidn2`, `libseccomp`, `libselinux`, `lvm2`,
`ncurses`, `pam`, `perl`, `shadow`, `systemd`, `unbound`, `util-linux`.

## 5. Remaining recursive/source blockers

Post-T86 source preflight (`reports/work/t86-source-preflight.tsv`):

- **openldap** (wanted for `libldap2-dev`, freq 3) remains blocked:
  `dh-apparmor heimdal-multidev (>= 7.4.0.dfsg.1-1~) libcrack2-dev
  libltdl-dev libperl-dev (>= 5.8.0) libsasl2-dev libwrap0-dev
  unixodbc-dev`.
- **krb5** remains blocked (arch): `comerr-dev docbook-to-man
  libkeyutils-dev libldap2-dev libsasl2-dev libverto-dev (>= 0.2.4)
  ss-dev`.
- **nghttp2** remains blocked (arch): `libc-ares-dev libev-dev
  libjansson-dev libjemalloc-dev libxml2-dev`.
- **libxslt** remains blocked (arch): `docbook-xsl libxml2-dev
  (>= 2.6.27) rename` (`pkgconf` now satisfied).
- **systemtap** remains blocked by `libdebuginfod-dev`, `libsqlite3-dev`,
  TeX Live packages, NSS/NSPR dev/tools, `xmlto`, `python3-lxml`,
  `latex2html`, `libavahi-client-dev`, `g++-12`.
- **python3.12** remains blocked by `libgdbm-dev libbluetooth-dev
  libnsl-dev libsqlite3-dev libgpm2 systemtap-sdt-dev
  valgrind-if-available` (plus indep docs).
- The downloaded but unbuilt optional sources are preserved under
  `data/raw/t86-sources/`; no output debs were created for them.

## 6. Rule-source governance impact and cumulative status

T72 rule governance remains **4 / 19 explicitly governed** (`apt`, `gnupg2`,
`sed`, `zlib`). T86 makes **libcap-ng** the one ungoverned T72 rule source
whose Build-Depends now pass; it remains ungoverned and is the natural next
T85/T87 target. The other **14 ungoverned** rule sources
(`apparmor`, `audit`, `base-passwd`, `bash`, `curl`, `dbus`, `iproute2`,
`json-c`, `kmod`, `libcap2`, `lvm2`, `pam`, `systemd`, `util-linux`) remain
blocked. `gnupg2` is governed but still blocked by `libldap2-dev`,
`libsqlite3-dev`, and `libusb-1.0-0-dev`.

No clean candidate source was added in T86:

| measure | value |
|---|---:|
| clean candidate sources | **47 / 81** |
| T62 matches | **56 / 140** |
| clean candidate debs | **127** |
| extras | **71** |
| byte-identical | **28** |
| full-satisfied clean-built | **37 / 37** |
| arch-only Build-Depends passing | **52 / 81** |
| not clean (arch-only Build-Depends now pass) | `debconf`, `tzdata`, `cryptsetup`, `dpkg`, `libcap-ng` |
| T69 arch-only Build-Depends-blocked | **29 / 81** |
| T72 rule sources with explicit series | **4 / 19** |
| T72 ungoverned rule sources now feasible | **libcap-ng** (1) |
| T72 ungoverned rule sources still blocked | **14** |

## 7. Recommended next steps

1. **Govern and clean-build `libcap-ng`** in T87 (T85 methodology):
   T72 rules source now has Build-Depends pass; it needs an explicit
   `patches/libcap-ng/series` + manifest before any clean attempt. Note that
   its Python meta packages depend on `python3.12`, which is still absent;
   check actual build feasibility separately.
2. **OpenLDAP/libldap2-dev** is the highest-value blocked dependency (freq 3);
   acquiring `dh-apparmor`/`libsasl2-dev` and the remaining dev packages is
   the immediate prerequisite (profile `pkg.openldap.noslapd` would still
   leave `dh-apparmor` and `libsasl2-dev`).
3. **T85 rule blockers**: `pkgconf`, `python3-defaults`, and
   `autoconf-archive` are now available; use them to retry sources such as
   `kmod`, `dbus`, and `apparmor` after their other missing dependencies are
   supplied.
4. **krb5/nghttp2/libxslt/systemtap** remain optional until their recursive
   dependencies are acquired. `python3.12` remains the runtime prerequisite
   for actual Python builds.

## 8. Artifacts

- `reports/work/m3-builddeps-t86-report.md` (this report)
- `reports/work/t86-builddeps-commands.txt`
- `reports/work/t86-{release-verification,source-manifest,source-files}.tsv`
- `reports/work/t86-source-preflight.tsv`
- `reports/work/t86-builddeps-manifest.tsv`,
  `t86-builddeps-summary.json`, `t86-blocked-after.tsv`,
  `t86-bddep-checks.log`
- `reports/work/t86-builddeps-{pkgconf,autoconf-archive,python3-defaults}.log`,
  `t86-host-pkgconf.log`
- `scripts/test/m3-fetch-t86-sources.py`,
  `m3-builddeps-t86.sh`, `m3-build-host-pkgconf-t86.sh`,
  `m3-verify-t86-builddeps.py`
- Sources: `data/raw/t86-sources/`
- Outputs: `data/processed/m3-t86-builddeps/`

No host package was installed. No candidate/repo/rootfs/ISO change, adoption,
SSH/BMC/kexec, host QEMU, git commit, or docs edit occurred. No full M3 claim
is made. Host attempt4 remains pending.
