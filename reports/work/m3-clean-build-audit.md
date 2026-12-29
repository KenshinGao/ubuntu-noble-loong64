# M3 T69 — clean-build gate audit and partial no-`-d` rebuilds

Date: 2026-12-28 (T69 window ~02:07–02:29 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** audit the 140-package T62 binary closure for clean-build gaps and
attempt isolated no-`-d` clean rebuilds of a representative subset. This is an
audit plus **partial clean-build** result, not a full M3 closure. All work was
build-host only: no SSH/BMC/kexec, no host QEMU, **no host package installs**,
no git commits, no docs/README/handoff edits, and no writes to
T62/T67b/T68/T59/T52/T64-attempt-3 artifacts or the accepted target sysroot /
shlibs. T69 outputs are new files under `reports/work/`,
`scripts/test/m3-*`, `data/processed/m3-t69-clean/`, and `reports/work/t69-*`.

## 1. Headline results

| Item | Exact result |
|---|---|
| T62 binary closure | **140 packages** (140 unique package names), **81 canonical source/version packages**; 82 distinct `Source:` strings because of two parenthesized provenance forms (`lvm2 (2.03.16-3ubuntu3.2)`, `util-linux (2.39.3-9ubuntu6.7)`) |
| Built with `dpkg-buildpackage -d` / skipped Build-Depends | **140 / 140** (no closure deb came from a no-`-d` build path) |
| Clean no-`-d` builds present in T62 | **0 / 140**; T62 only assembled existing workspace debs |
| Source completeness | **81 / 81** canonical source packages complete: 81 `.dsc`, all **257** referenced source files present and SHA256-verified; all 81 have an unpacked tree |
| ELF contamination audit | **140 debs / 893 ELF files / 119 packages with ELF**; **1 package has a non-LoongArch ELF** (`base-files`: x86-64 `usr/bin/locale-check`) |
| Target sysroot package inventory | **222 `/usr/share/doc` names**: 146 append-only addition-log packages + **75 baseline packages** + 1 empty `libssl3` directory (excluded); **221 packages** usable in status |
| Build-deps check (host-only, `-B`, profiles `nocheck,nodoc`) | **32 / 81** sources satisfied |
| Build-deps check (host + reconstructed 221-package target sysroot, `-B`, `nocheck,nodoc`) | **48 / 81** satisfied; **32** with unmet dependencies; **1** (`util-linux`) with only a Build-Conflicts failure (`libedit-dev`) |
| Build-deps check (host + target, full, `nocheck,nodoc`) | **37 / 81** satisfied; 11 more fail only with Build-Depends-Indep/doc deps |
| Clean no-`-d` rebuild attempts | **4**: `acl`, `dash`, `base-files` succeeded; `chrony` blocked at Build-Depends |
| Clean-build coverage | **3 / 81 source packages**, producing **7 debs**, of which **4 match T62 package names/versions**; `dash` is **byte-identical** to the T57 reference; 3 extras are outside the T62 140 (`libacl1-dev`, `ash`, `motd-news-config`) |
| Full M3 clean closure | **No** — this is audit + partial clean-build |

The most important concrete findings:

1. **T62 `base-files` contains a host-architecture x86-64 ELF.** The T57-era
   `data/processed/w3-build/base-files/base-files_13ubuntu10_loong64.deb`
   contains `usr/bin/locale-check` as **x86-64**, not LoongArch. A clean rebuild
   with target `CC=loongarch64-linux-gnu-gcc` produces LoongArch `locale-check`.
   This is a correctness defect in the current T62/T60/T64-derived closure, not
   merely a reproducibility difference. It is recorded in
   `reports/work/t69-closure-elf-foreign.tsv`.
2. **All 140 T62 packages were built with `-d`** (Build-Depends skipped). The
   exact per-package evidence is in
   `reports/work/t69-closure-package-audit.tsv`; no closure package came from
   the only no-`-d` build path in `scripts/build/` (`build_one.py`).
3. **The target sysroot contains baseline packages not present in the
   append-only additions logs.** T53/T58 logs account for 146 packages; the
   actual sysroot has 221 non-empty package directories (146 + 75 baseline;
   e.g. `libattr1-dev`, `libcap-dev`, `linux-libc-dev`, `libselinux1-dev`).
   The T59 line "146 packages/2334 files" matches only the logged additions,
   not the complete sysroot. Using only 146 packages misclassifies `acl`
   (`libattr1-dev` is baseline) and `chrony` (`libcap-dev` is baseline) as
   blocked. The reconstructed full list is
   `reports/work/t69-target-sysroot-packages.tsv`.
4. **`dash` clean rebuilds reproducibly from source without `-d`** and is
   byte-identical to the T57 reference. `acl` and `base-files` clean rebuilds
   succeed without `-d` but are not byte-identical to the T53/T57 references;
   `base-files` also fixes the x86-64 ELF defect.

## 2. Build provenance and `-d` audit (140 packages)

Source: `reports/work/m3-repo-provenance.tsv`; per-package manifest:
`reports/work/t69-closure-package-audit.tsv` (140 data rows).

### 2.1 Categories and origins (from T62 provenance)

| Category | Packages |
|---|---:|
| `t57-base` | 109 |
| `t57-dash-pie` | 1 |
| `t59` | 23 |
| `runtime` | 7 |
| **Total** | **140** |

Origins: `m1-base` 38, `m2-apt-chrony-closure` 60, `t46-dbus` 7,
`t46-kmod` 2, `t52-systemd-helper` 3, `t60-t59` 23, `t60-runtime` 7.

### 2.2 Build roots and `-d` evidence

| Build root | Packages | Evidence that Build-Depends were skipped |
|---|---:|---|
| `data/processed/w3-build` | 108 | T53/T57/T58 workspace flow: `scripts/bootstrap/build-w3-simple.sh` uses `dpkg-buildpackage -a loong64 -d …`; direct workspace builds in the reports also use `-d`; no buildfarm artifact in the T62 closure |
| `data/processed/m2-t59` | 23 | T59 full/UEFI systemd build command: `dpkg-buildpackage -a loong64 -d -b -uc -us -j2` (resume `-d -b -nc`), `reports/work/m2-systemd-uefi-build*.log`; report `m2-systemd-uefi-build-report.md` |
| `data/processed/w2-build` | 7 | `scripts/bootstrap/build-w2.sh` `run_build`: `dpkg-buildpackage -a loong64 -d -b -uc -us` |
| `data/processed/m2-t57` | 1 | `scripts/test/m2-systemd-dash-build.sh`: `dpkg-buildpackage -a loong64 -d -b -uc -us -j2` |
| `data/processed/libseccomp-build` | 1 | `reports/work/seccomp-libseccomp-build.log`: `cmd: dpkg-buildpackage -b -a loong64 -d -uc -us -j4` |
| **Total** | **140** | **140 built with `-d`; 0 without** |

Notes:

- `scripts/build/build_one.py` is the only in-tree build command that does not
  pass `-d`; its cross path omits `-d` unless `--skip-builddeps-check` is used.
  **No T62 closure deb has a `data/raw/work/buildfarm/...` path**; all 140
  paths are in the five roots above. The T10 buildfarm binutils/libseccomp
  artifacts were not used for the T62 closure (`libseccomp2` comes from
  `data/processed/libseccomp-build` and its log explicitly has `-d`).
- For the early `t57-base` packages the retained evidence is the workspace
  build harness/report and log family above; the per-package manifest records
  the build root and exact evidence key. No package has an unknown build root.
- Source/package relationship: 140 binary packages from 81 canonical source
  packages; `util-linux` appears twice in provenance spelling (plain and
  parenthesized) but is one source/version; `lvm2` has a parenthesized source
  string because its binary packages have a different epoch/version from the
  source version.

## 3. Source completeness (81 sources)

Source evidence: `reports/work/m3-sources-resolution.tsv` (82 inventory rows
→ 81 canonical source/version pairs) and `reports/work/m3-sources-pool-files.tsv`
(257 files).

- **81 / 81** canonical source packages have a `.dsc` and all referenced source
  files; T69 revalidated all **257** file sizes/SHA256 against the manifests
  (0 missing, 0 hash mismatch).
- **81 / 81** have an unpacked build tree with `debian/control`:
  - 74 under `data/processed/w3-build/<source>/src`
  - `dash` under `data/processed/m2-t57/dash/src`
  - `systemd` under `data/processed/m2-t59/systemd/src`
  - `gcc-14` under `data/processed/w2-build/gcc-14/src`
  - `glibc` under `data/processed/w2-build/glibc-stage2/src`
  - `gmp` under `data/processed/w2-build/target-libs/gmp/src`
  - `zlib` under `data/processed/w2-build/target-libs/zlib/src`
  - `libseccomp` under `data/processed/libseccomp-build/libseccomp-2.5.5`
- Source completeness means the source archives/dsc are locally present and
  verified; it does **not** mean the existing unpacked trees are unpatched
  clean trees. `systemd`, `glibc`, `gcc-14`, `policykit-1`, `glib2.0`, etc.
  include the historical workspace patches/profile changes; fresh
  `dpkg-source -x` from the dsc is what the T69 clean-build script uses.
- No source package is missing. Upstream `.dsc` signatures are present but
  were not validated against a current Ubuntu archive keyring in T67b; the
  checksum chain is the local T67b source pool manifest plus the signed
  release metadata.

## 4. Target sysroot inventory correction

The target sysroot has no `/var/lib/dpkg/status`. T69 reconstructed the
installed package set by combining:

- the 146 unique `added:` package lines from the append-only
  `reports/work/*sysroot-additions*.log` files (T53/T58 plus earlier helper
  batches);
- the non-empty package directories under
  `data/processed/w3-build/target-sysroot/usr/share/doc` (221 non-empty
  directories; package metadata resolved from local workspace `.deb` files
  under the six build/roots);
- 1 empty `usr/share/doc/libssl3` directory (no local deb metadata) is
  excluded from the status database.

Exact result:

| Set | Count |
|---|---:|
| `usr/share/doc` names | 222 |
| Non-empty package doc directories | **221** |
| Append-only addition-log packages | 146 |
| Baseline packages not in the addition logs | **75** |
| Packages with local deb metadata / dpkg status stanzas | **221** |
| Empty `libssl3` doc directory | 1 (excluded; no local deb; no source Build-Depends references `libssl3`) |

The reconstructed full package/version/arch/provides list is
`reports/work/t69-target-sysroot-packages.tsv` (221 rows). The reproducible
dpkg-status text is `reports/work/t69-target-dpkg-status.txt` (221 stanzas).

Baseline examples that materially change the audit: `libattr1-dev`,
`libcap-dev`, `linux-libc-dev`, `libselinux1-dev`, `libexpat1-dev`,
`libpcre2-dev`, `libpam0g-dev`, `libacl1-dev`, `libmount-dev`, `zlib1g-dev`.

## 5. Build-Depends audit (81 sources)

### 5.1 Check environment and criteria

- Source tree used per source is the unpacked tree listed in §3; the actual
  `debian/control` is checked with profiles `nocheck,nodoc`.
- Host package database is the real `/var/lib/dpkg/status` (read-only).
- Target database is the 221-package reconstructed status above.
- The audit creates a temporary merged status where **target package names
  shadow host package names**, then invokes:
  - `dpkg-checkbuilddeps -a loong64 -P nocheck,nodoc -B debian/control`
    (arch-only clean build),
  - the same without `-B` (full binary build, includes Build-Depends-Indep),
  - and host-only (`-a loong64`, no `--admindir`) for comparison.
- `dpkg-buildpackage -a loong64` calls `dpkg-checkbuilddeps` without an
  explicit `-a` but inherits `DEB_HOST_ARCH=loong64` from
  `dpkg-architecture`; T69 uses `-a loong64` to make that target-arch
  semantics explicit. No `-d` is involved in this audit.
- **Strict architecture semantics matter:** host `perl`, `python3` and
  `pkgconf` are installed (amd64) but are not accepted as unqualified
  target-arch build-deps under `-a loong64`; target-arch copies are not in
  the reconstructed 221-package sysroot. This is why several full builds of
  documentation/arch-all packages report `perl`/`python3` missing even though
  host tools exist. This audit reports exactly what `dpkg-checkbuilddeps`
  says for the documented environment, not a guess based on host presence.

### 5.2 Exact counts

| Environment | Satisfied / 81 | Notes |
|---|---:|---|
| Host-only, arch-only (`-B`) | **32 / 81** | 49 sources have unmet deps |
| Host + target status, arch-only (`-B`) | **48 / 81** | 32 with unmet deps; 1 conflict-only (`util-linux`); 48 satisfied |
| Host + target status, full | **37 / 81** | 11 sources pass arch-only but fail full due doc/indep deps |

Missing-entry counts (dependency entries, including version constraints):

| Mode | Missing entries | Unique entries |
|---|---:|---:|
| Host-only `-B` | 328 | 194 |
| Host + target `-B` | 112 | 83 |
| Host + target full | 161 | 113 |

Exact per-source results are in:

- `reports/work/t69-source-builddeps-audit.tsv` — 81 rows with host-only,
  merged arch-only and merged full columns.
- `reports/work/t69-builddeps-missing.tsv` — 126 rows: every missing-dependency
  and build-conflict entry by source/mode.

### 5.3 All sources failing the merged arch-only clean-build check

The following 33 of 81 sources do not pass arch-only Build-Depends in the
merged environment. `-` means no missing Build-Depends. (`util-linux` passes
Build-Depends but has a Build-Conflicts entry.)

| source | canonical version | unmet Build-Depends (`-B`) | Build-Conflicts |
|---|---|---|---|
| `apparmor` | 4.0.1really4.0.1-0ubuntu0.24.04.9 | apache2-dev autoconf-archive dh-apache2 libpython3-all-dev pkgconf python3-all:any python3-all-dev:any | - |
| `apt` | 2.8.4ubuntu0.1 | libdb-dev triehash | - |
| `audit` | 1:3.1.2-2.1ubuntu0.1 | libkrb5-dev libldap2-dev libwrap0-dev python3-all-dev:any libpython3-all-dev | - |
| `base-passwd` | 3.6.3build1 | libdebconfclient0-dev | - |
| `bash` | 5.2.21-2ubuntu4 | texi2html | - |
| `chrony` | 4.5-1ubuntu4.2 | asciidoctor dh-apparmor pps-tools | - |
| `coreutils` | 9.4-3ubuntu6.3 | groff | - |
| `cryptsetup` | 2:2.7.0-1ubuntu4.2 | pkgconf | - |
| `curl` | 8.5.0-2ubuntu10.17 | libbrotli-dev libkrb5-dev libldap2-dev libnghttp2-dev libpsl-dev librtmp-dev libssh2-1-dev | - |
| `db5.3` | 5.3.28+dfsg2-7 | tcl-dev | - |
| `dbus` | 1.14.10-4ubuntu4.2 | autoconf-archive libx11-dev pkgconf valgrind-if-available | - |
| `dpkg` | 1.22.6ubuntu6.7 | pkgconf | - |
| `expat` | 2.6.1-2ubuntu0.10 | docbook-to-man docbook2x | - |
| `gcc-14` | 14.2.0-4ubuntu2~24.04.2 | libc6-dbg systemtap-sdt-dev gnat-14:native g++-14:native gdc-14:native cargo pkgconf libgc-dev | - |
| `glibc` | 2.39-0ubuntu8.14 | systemtap-sdt-dev binutils-for-host (>= 2.38) libgd-dev | - |
| `gnupg2` | 2.4.4-2ubuntu17.7 | gpgrt-tools libldap2-dev libsqlite3-dev libusb-1.0-0-dev | - |
| `iproute2` | 6.1.0-1ubuntu6.4 | libatm1-dev libbpf-dev (>= 1:0.1.0~) libdb-dev | - |
| `json-c` | 0.17-1build1 | doxygen | - |
| `kmod` | 31+20240202-2ubuntu7.2 | pkgconf gtk-doc-tools xsltproc | - |
| `libcap-ng` | 0.8.4-2build2 | libpython3-all-dev python3-all-dev:any | - |
| `libcap2` | 1:2.66-5ubuntu2.4 | indent | - |
| `libffi` | 3.4.6-1build1 | libltdl-dev dejagnu | - |
| `libidn2` | 2.3.7-2build1.1 | gengetopt pkgconf | - |
| `libseccomp` | 2.5.5-1ubuntu3.1 | python3-all-dev:any libpython3-all-dev cython3:native | - |
| `libselinux` | 3.5-2ubuntu2.1 | libpython3-all-dev python3-all-dev:any python3-pip | - |
| `lvm2` | 2.03.16-3ubuntu3.2 | autoconf-archive thin-provisioning-tools libcmap-dev libcorosync-common-dev libcpg-dev libdlm-dev (>> 2) libdlmcontrol-dev libquorum-dev libsanlock-dev | - |
| `ncurses` | 6.4+20240113-1ubuntu2.2 | libgpm-dev pkgconf | - |
| `pam` | 1.5.3-5ubuntu5.7 | libdb-dev libfl-dev docbook-xsl-ns docbook5-xml xsltproc libxml2-utils w3m | - |
| `perl` | 5.38.2-3.2ubuntu0.9 | libdb-dev libgdbm-dev (>= 1.18-3) libgdbm-compat-dev dist (>= 3.5-236) | - |
| `shadow` | 1:4.13+dfsg1-4ubuntu3.4 | libsemanage-dev | - |
| `systemd` | 255.4-1ubuntu8.19 | dh-sequence-installnss pkgconf python3-lxml:native python3-pefile:native python3-pyelftools | - |
| `unbound` | 1.19.2-1ubuntu3.12 | dh-apparmor libhiredis-dev libnghttp2-dev libprotobuf-c-dev pkgconf protobuf-c-compiler python3-dev:any libpython3-dev | - |
| `util-linux` | 2.39.3-9ubuntu6.7 | - | libedit-dev |

The 11 sources that pass arch-only but fail full builds are:
`bzip2` (docbook-xml docbook2x xsltproc), `debconf` (perl python3),
`gnutls28` (gtk-doc-tools texlive-latex-base texlive-plain-generic),
`gzip` (mingw-w64), `libassuan` (libgpg-error-mingw-w64-dev mingw-w64),
`libgcrypt20` (libgpg-error-mingw-w64-dev mingw-w64 texlive-latex-base
texlive-plain-generic), `libgpg-error` (mingw-w64), `libtasn1-6`
(gtk-doc-tools texlive-latex-base), `npth` (mingw-w64), `tzdata`
(python3 (>= 3.9) python3-natsort python3-polib), `xz-utils` (doxygen).

Frequent missing entries under merged arch-only: `pkgconf` (10 sources),
`libpython3-all-dev` (5), `python3-all-dev:any` (5), `libdb-dev` (4),
`autoconf-archive` (3), `libldap2-dev` (3), then `libkrb5-dev`,
`dh-apparmor`, `libnghttp2-dev`, `systemtap-sdt-dev`, `xsltproc` (2 each).
The complete exact list is `t69-builddeps-missing.tsv`.

`util-linux` needs `libedit-dev` removed from its build environment: it is
present in the baseline target sysroot but listed in `Build-Conflicts`.
This is a per-build-environment isolation issue, not a missing source or a
missing Build-Depends package.

Some listed missing names are available only as workspace-extracted tools
rather than in the target/host dpkg status (for example `dh-apparmor`, an
all-arch deb under `data/processed/w3-build/chrony/tools/`; `xsltproc`/
`docbook-xsl` were extracted in earlier tasks). The audit intentionally does
not add workspace tools to the dpkg status; the exact missing list is what a
clean build must satisfy in its build environment.

## 6. ELF contamination audit (all 140 T62 debs)

Source: `reports/work/t69-closure-elf-audit.tsv` (893 ELF rows),
`reports/work/t69-closure-elf-foreign.tsv` (1 row),
`reports/work/t69-closure-elf-audit-summary.json`.

- Scanned all 140 debs through `dpkg-deb --fsys-tarfile` (no extraction of
  accepted artifacts).
- 893 ELF files across **119 packages**; 21 packages have no ELF.
- **118 packages** have only LoongArch ELF.
- **1 package (`base-files`)** has a foreign-architecture ELF:
  `usr/bin/locale-check` is **x86-64**, in
  `data/processed/w3-build/base-files/base-files_13ubuntu10_loong64.deb`.
- `base-files` was a `t57-base`/`m1-base` package. Its clean rebuild with
  target `CC` (see §7) produces a LoongArch `locale-check`.
- This is a clean-build/correctness gap in the existing T62 repository
  contents. It does not affect the T67b source index (source files are
  complete), but the T62 binary deb should be replaced by a clean rebuild in
  a future repo regeneration, not silently reused.

## 7. No-`-d` clean rebuild attempts

### 7.1 Isolated environment and commands

Exact commands are in `reports/work/t69-clean-build-commands.txt`. Summary:

- Fresh `dpkg-source -x` from the T67b/RESOLUTION `.dsc` into
  `data/processed/m3-t69-clean/<source>/src`.
- Temporary dpkg admin status = real host `/var/lib/dpkg/status` (host stanzas
  whose package names exist in the target status are removed) + the 221-package
  reconstructed target status. No host dpkg DB, target sysroot, or shlibs
  change.
- `dpkg-checkbuilddeps --admindir=<temp> -a loong64 -P nocheck,nodoc
  debian/control` then:
  `dpkg-buildpackage --admindir=<temp> -a loong64 -b -uc -us -j2`
  with **no `-d`, no `-nc`, no prebuilt stamps**.
- Environment: `PATH=reports/work/toolchain-cross-bin:$PATH`,
  `TARGET_SYSROOT=data/processed/w3-build/target-sysroot`,
  `DEB_BUILD_PROFILES='nocheck nodoc'`,
  `DEB_BUILD_OPTIONS='nocheck nodoc'`,
  `DEB_CPPFLAGS_APPEND`, `DEB_LDFLAGS_APPEND`, `QEMU_LD_PREFIX`.
  For `dash` also `DEB_CFLAGS_APPEND=-fPIE` and `-pie` in LDFLAGS (matching
  T57's PIE workaround). For `base-files` and the reusable script, explicit
  `CC=loongarch64-linux-gnu-gcc CXX=loongarch64-linux-gnu-g++` are exported.
- `dpkg-source` printed "cannot verify inline signature ... no acceptable
  signature found" because the host Ubuntu archive keyring lacks the 2024
  upstream signer keys; extraction/build proceeded. This is a provenance
  limitation, not a build failure.

### 7.2 Results

| source | dsc version | check_rc | build_rc | result | clean debs |
|---|---|---:|---:|---|---|
| `acl` | 2.3.2-1build1.1 | 0 | 0 | **SUCCESS** | `acl`, `libacl1`, `libacl1-dev` (3) |
| `dash` | 0.5.12-6ubuntu5 | 0 | 0 | **SUCCESS** | `dash`, `ash` (2) |
| `base-files` | 13ubuntu10 | 0 | 0 | **SUCCESS** (after explicit target `CC`/`CXX`) | `base-files`, `motd-news-config` (2) |
| `chrony` | 4.5-1ubuntu4.2 | 1 | 3 | **BLOCKED_BUILD_DEPS** | none |

Logs: `reports/work/t69-clean-{acl,dash,base-files,chrony}.log`.
The first `base-files` attempt (without target `CC`) failed at `dh_strip`
because `debian/rules` uses `$(CC)` and make defaulted to host `cc`; the failed
tree/log are preserved at
`data/processed/m3-t69-clean/base-files-hostcc-failed` and
`reports/work/t69-clean-base-files-hostcc-failed.log` (`build_rc=2`). The
successful retry exported `CC`/`CXX` and rebuilt fresh. This is a concrete
clean-build-harness requirement: a cross clean-build environment must export
target `CC`/`CXX`; `build-w3-simple.sh` currently does not, which is how the
T57 `base-files` defect arose.

`acl` and `dash` were run with the manual environment above; `base-files` was
run through `scripts/test/m3-clean-build.sh`, which also exports
`CC`/`CXX`. All run as root on the build host with no host package installs;
no QEMU or remote host was used.

### 7.3 Produced debs vs existing T62/T57 references

Manifest: `reports/work/t69-clean-builds-manifest.tsv` (7 debs);
summary: `reports/work/t69-clean-build-summary.json`.

| source | package | clean SHA256 | reference | byte-identical | key comparison |
|---|---|---|---|---|---|
| `acl` | `acl` | `c24abe5453a4af13dfaaea6dfdc1065489ea382d9f14928787dbd9cd9bd83b43` | `data/processed/w3-build/acl/acl_2.3.2-1build1.1_loong64.deb` (`cef4ff45…`) | **no** | control `Depends`: `libc6:loong64` → `libc6`; payload differs; all ELF LoongArch EXEC |
| `acl` | `libacl1` | `5b3abcf7e807d01668617f677d4e6083dd4a230e4864ffdba307b4a55f14f85d` | `data/processed/w3-build/acl/libacl1_2.3.2-1build1.1_loong64.deb` (`607dc223…`) | **no** | same `Depends` arch-qualifier difference; ELF DYN LoongArch; shlibs identical `libacl 1 libacl1 (>= 2.3.2)` / udeb line |
| `acl` | `libacl1-dev` | `5674249e2d6c61e84f93994655f9030b9d88659d76c5097e49e159aaa4d95f5f` | none | n/a | extra; not in T62 140 |
| `dash` | `dash` | `4b7fc6c89a12048fcaca5fd63be1f16d33e8dd80064fed2fc1f125484ed40ca0` | `data/processed/m2-t57/dash/dash_0.5.12-6ubuntu5_loong64.deb` (`4b7fc6c8…`) | **yes** | ELF DYN LoongArch; `TEXTREL` absent in both; PIE compile/link flags present; exact reproducible match |
| `dash` | `ash` | `239f8fc198ea233e444894dd50e736f3a09362679dc93c92ca50edb1ed914d3d` | none | n/a | extra; not in T62 140 |
| `base-files` | `base-files` | `2c01360b1cc3fb25ede62f190b8cf4253cf9b9183e7feda2868f2713db9f7f6f` | `data/processed/w3-build/base-files/base-files_13ubuntu10_loong64.deb` (`314d81b9…`) | **no** | clean `Depends: libc6 (>= 2.39)`, Installed-Size 423; ref `Depends: libc6 (>= 2.34)`, Installed-Size 426; **ref `usr/bin/locale-check` is x86-64, clean is LoongArch EXEC** |
| `base-files` | `motd-news-config` | `6108e561da98da9583a33debca447db5248ca09804ddd2db7391522dd9e244b3` | none | n/a | extra; not in T62 140 |

Build/manifest checks:

- All clean `.deb` files have the expected names/versions; `dpkg-deb` metadata,
  ELF architecture, dependencies and shlibs were extracted and compared by
  `scripts/test/m3-verify-clean-builds.py`; file lists were also spot-checked
  for `acl` and `dash` and were unchanged.
- `dash` is a **byte-for-byte reproducible** T57 match under the T57 PIE
  flags, even though it was built with no `-d` and from a fresh extraction.
- `acl` is functionally LoongArch and has the same file list/shlibs, but is
  not byte-identical: control `Depends` changed from `libc6:loong64` to
  `libc6`, and compiled payloads differ. It needs differential review before
  replacing the T53/T57 artifact.
- `base-files` is not byte-identical and **must not** be treated as merely
  cosmetic: the T62 reference has a host x86-64 `locale-check`, while the
  clean rebuild has LoongArch. The clean rebuild also changes `Depends` from
  `libc6 (>= 2.34)` to `>= 2.39` and Installed-Size 426→423. This is the
  clean-build correction of a T57 base contamination; it should be adopted
  only through a controlled repo/rootfs regeneration task.
- Extras `libacl1-dev`, `ash`, `motd-news-config` are not in the T62 closure;
  they must not be silently added to the 140-package closure.

`chrony` did not reach compilation: `dpkg-checkbuilddeps` returned 1 for
`asciidoctor dh-apparmor pps-tools` and `dpkg-buildpackage` returned 3
("build dependencies/conflicts unsatisfied; aborting", no `-d`). `dh-apparmor`
exists as a workspace-extracted all-arch deb under
`data/processed/w3-build/chrony/tools/`; `asciidoctor` and `pps-tools` are not
in the reconstructed build environment.

### 7.4 Copying into the M3 release repo: safety assessment

No clean T69 deb was copied into T62 or T67b, and T69 did not modify any
release repo. Based on the evidence:

- `dash`: byte-identical to the existing T57 artifact; replacing it would be
  safe functionally but unnecessary.
- `acl`: not byte-identical; changing `Depends` and payload without a
  differential package/rootfs audit is **not automatically safe**; treat as a
  candidate for a later governed rebuild.
- `base-files`: the clean rebuild fixes a real wrong-arch ELF defect. Keeping
  the T62 artifact preserves the x86-64 `locale-check`; a future M3 repo/rootfs
  regeneration should replace it, but that requires regenerating Release
  metadata/provenance/rootfs and re-running tests. Do not perform an in-place
  swap in T69.
- Extras are outside the 140 closure and should not be added unless scope is
  deliberately changed.

## 8. Reproducibility and residual blockers

1. **Full clean closure not achieved.** T62 has 0/140 no-`-d` builds. T69
   clean-built 3 source packages (4 matching T62 debs: `acl`, `libacl1`,
   `dash`, `base-files`) and blocked 1 (`chrony`). 81/81 remain the audit
   target; only 4/140 existing closure debs were matched by clean repairs.
2. **33/81 arch-only Build-Depends blockers** (32 unmet dependencies + 1
   `util-linux` conflict). 11 further sources fail only full/doc Build-Depends.
   Per-source and per-entry lists are exact in
   `t69-source-builddeps-audit.tsv` / `t69-builddeps-missing.tsv`. No attempt
   is made to call these clean-buildable.
3. **Host-vs-target architecture semantics.** Host `perl`, `python3`,
   `pkgconf` (and other host tools) are installed for amd64 but do not satisfy
   unqualified target-arch Build-Depends under `dpkg-checkbuilddeps -a loong64`
   in this reconstructed environment. Some doc/full builds therefore fail on
   `perl`/`python3`; arch-only builds may pass. The clean-build farm needs a
   proper host-tool/target-library build-dep model (target-arch packages or
   explicit `:native`/`:any` qualifiers as appropriate) rather than merely
   installing host packages.
4. **`util-linux` Build-Conflicts** requires an isolated per-package sysroot or
   conflict-free build environment excluding `libedit-dev`.
5. **`base-files`/`acl` reproducibility differences** are not explained: `acl`
   has payload differences and a `Depends` qualifier difference; `base-files`
   has expected correctness/control differences. `dash` is the only
   byte-identical match. `debugedit` printed `Unknown DWARF DW_FORM_0x1f20/
   0x1f21` warnings on `acl` (from host debugedit; build still succeeded);
   debug-info rewriting is therefore not fully validated. No explicit
   `SOURCE_DATE_EPOCH`/reproducible-signing pipeline was added.
6. **Source/trust limitations.** Source archives/dsc are complete and
   hash-valid, but upstream `.dsc` signatures were not verified against a
   current Ubuntu archive keyring. T62/T67b use the local project signing key;
   T69 performed no signing or repo regeneration. Host T69 runs are build-host
   only; no guest/QEMU/rootfs test, no `apt`/systemd boot test, and no test
   host/SSH/BMC/kexec were used.
7. **T62/T67b/T64/T68/T59/T52 preserved.** No writes were made to their
   accepted directories. T69 clean artifacts are isolated under
   `data/processed/m3-t69-clean/`; it does not replace the T62 140-package
   repo or the T67b sources repo. T69 is deliberately not a full M3 closure
   or an official release claim.

## 9. Recommended next priority list

1. **Fix the base-files defect through a governed rebuild.** Rebuild
   `base-files` with target `CC/CXX` (T69 clean artifact is available) and
   propagate through T62/T67b/T64 only in a separate release task with new
   Release/signatures, provenance and rootfs verification. The current T62
   `base-files` has x86-64 `locale-check`.
2. **Acquire/build the highest-frequency missing build-deps first** from
   `t69-builddeps-missing.tsv`: `pkgconf` (10 sources), target-arch
   `libpython3-all-dev` / `python3-all-dev:any` (5 each), `libdb-dev` (4),
   `autoconf-archive` (3), `libldap2-dev` (3), then the language/toolchain
   group (`gnat-14`/`g++-14`/`gdc-14`/`cargo`, `cython3`, `indent`, `dejagnu`,
   etc.). Re-run `m3-clean-build-audit.py` after each acquisition; the exact
   per-source/entries table will update.
3. **Make the clean-build harness explicitly cross:** export target `CC` and
   `CXX` (as discovered by the `base-files` first attempt), add target/host
   build-dep separation, and fix the `util-linux` isolated conflict case.
   `build-w3-simple.sh` itself was not edited in T69; this needs lead-owned
   harness work.
4. **Build clean in order:** first the 48 arch-only-feasible sources; verify
   each clean deb against the T62 reference and ELF audit; then resolve the
   33 gaps and expand to full 81. Prioritize `base-files`, `util-linux`,
   `chrony`, `systemd`, `glibc`, `gcc-14`, `apt`, `dpkg`, and the
   runtime/base package group.
5. **Validate before adoption:** differential package/control/ELF checks,
   source signature trust, deterministic signing/reproducibility (`SOURCE_DATE_EPOCH`,
   gzip/signature timestamps, key management), and eventually guest apt/rootfs
   tests when the test host is restored.

## 10. Artifacts and scripts

Reports/manifests (`reports/work/`):

- `t69-clean-build-audit.md` (this report)
- `t69-clean-build-audit.log`, `t69-clean-build-audit-summary.json`
- `t69-closure-package-audit.tsv` (140 packages)
- `t69-source-builddeps-audit.tsv` (81 sources)
- `t69-builddeps-missing.tsv` (126 missing/conflict rows across modes)
- `t69-target-sysroot-packages.tsv` (221 packages)
- `t69-target-dpkg-status.txt` (221 status stanzas)
- `t69-closure-elf-audit.tsv` (893 ELF rows), `t69-closure-elf-foreign.tsv`
  (1 x86-64 row), `t69-closure-elf-audit-summary.json`
- `t69-clean-build-commands.txt`, `t69-clean-build-results.tsv` (4 attempts),
  `t69-clean-builds-manifest.tsv` (7 debs), `t69-clean-build-summary.json`
- Clean-build logs: `t69-clean-{acl,dash,base-files,chrony}.log`,
  `t69-clean-acl-attempt1.log` (rejected `-P` argument syntax; no build),
  `t69-clean-base-files-attempt1.log` (`mkdir` pre-script bug),
  `t69-clean-base-files-hostcc-failed.log` (host `cc` failure).

Scripts (`scripts/test/`):

- `m3-clean-build-audit.py` — provenance/source/target/build-deps audit and
  manifests.
- `m3-closure-elf-audit.py` — ELF-architecture scan of all 140 debs.
- `m3-verify-clean-builds.py` — compare clean vs reference debs; generate
  clean-build results/manifest/summary.
- `m3-clean-build.sh` — fresh no-`-d` clean rebuild runner (used for
  `base-files`; the same recipe was used manually for `acl`/`dash`/`chrony`).

Isolated clean-build outputs: `data/processed/m3-t69-clean/{acl,dash,base-files,chrony}/`
(plus preserved `base-files-hostcc-failed/`). None was copied into T62/T67b;
no accepted artifact was modified.
