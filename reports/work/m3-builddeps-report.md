# M3 T83 — build-dependency acquisition against T69 arch-only blockers

Date: 2026-12-28 (T83 window ~04:47–04:57 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Direct answer:** T83 reduces the T69 arch-only Build-Depends-blocked set
from **33/81 to 32/81**. `apt` now passes both full and arch-only
Build-Depends checks against a temporary admin using the new dependency set.
Two missing-dependency source packages were freshly clean-built
(`db-defaults` -> `libdb-dev` + extra `libdb++-dev`; `triehash` ->
`triehash`), and two existing workspace artifacts were acquired
(`gpgrt-tools` from clean T81; `python3-pyelftools` from T62). **No candidate
source was clean-built, adopted, or released, and no full M3 claim is made.**

## 1. Scope and constraints

- Build host only. **No host package installs**; no host QEMU; no SSH/BMC/
  kexec; no candidate/repo/rootfs/ISO changes; no git commits or docs edits.
- T53/T58 target sysroot and canonical `target-sysroot`/`target-shlibs` were
  read-only. T69–T82 outputs, T62/T67b/T70/T64-attempt4/T59/T52/T53/T58
  artifacts, and canonical target status were not modified.
- All T83 outputs are new: `data/processed/m3-t83-builddeps/`,
  `reports/work/t83-*`, `reports/work/m3-builddeps-report.md`, and
  `scripts/test/m3-{builddeps-t83.sh,verify-t83-builddeps.py}`.
- No external source downloads were attempted. Only source dscs already
  present in `data/raw/w3` and workspace build artifacts were used.
- No `-d` was used for builds. `db-defaults` used `-B` (arch-any outputs);
  `triehash` used `-A` (arch-all output).

## 2. Highest-frequency blockers and exact source availability

The original T69 merged arch-only blockers (before T83):

| missing dependency | frequency | blocked source examples | workspace source | target status/sysroot | T83 disposition |
|---|---:|---|---|---|---|
| `pkgconf` | 10 | apparmor, cryptsetup, dbus, dpkg, gcc-14, kmod, libidn2, ncurses, systemd, unbound | **no source dsc** | absent; host `pkgconf` is amd64 `Multi-Arch: same`; target sysroot has no `pkgconf` | **blocked** |
| `libpython3-all-dev` | 5 | apparmor, audit, libcap-ng, libseccomp, libselinux | **no source dsc** (`python3-defaults` absent) | absent; target `python3` absent | **blocked** |
| `python3-all-dev:any` | 5 | apparmor, audit, libcap-ng, libseccomp, libselinux | **no source dsc** (`python3-defaults` absent) | absent; target `python3` absent | **blocked** |
| `libdb-dev` | 4 | apt, iproute2, pam, perl | `data/raw/w3/db-defaults` | absent; target `libdb5.3-dev` installed; `db.h`/`db_185.h` present | **fresh clean build** |
| `autoconf-archive` | 3 | apparmor, dbus, lvm2 | **no source dsc** | absent; host not installed | **blocked** |
| `libldap2-dev` | 3 | audit, curl, gnupg2 | **no source dsc** (`openldap` absent) | absent | **blocked** |
| `libkrb5-dev` | 2 | audit, curl | **no source dsc** (`krb5` absent) | absent | **blocked** |
| `dh-apparmor` | 2 | chrony, unbound | `data/raw/w3/apparmor` present, but apparmor's own arch-only Build-Depends are missing (`pkgconf`, `autoconf-archive`, `libpython3-all-dev`, `python3-all:any`, `python3-all-dev:any`, etc.) | absent | **source present; recursive-blocked** |
| `libnghttp2-dev` | 2 | curl, unbound | **no source dsc** (`nghttp2` absent) | absent | **blocked** |
| `systemtap-sdt-dev` | 2 | gcc-14, glibc | **no source dsc** (`systemtap` absent) | absent | **blocked** |
| `xsltproc` | 2 | kmod, pam | **no source dsc** (`libxslt` absent) | absent | **blocked** |
| `triehash` | 1 | apt | `data/raw/w3/triehash` | absent | **fresh clean build** |
| `gpgrt-tools` | 1 | gnupg2 | `data/raw/w3/libgpg-error`; clean T81 artifact | absent | **acquired clean T81 artifact** |
| `python3-pyelftools` | 1 | systemd | `data/raw/w3/python-pyelftools`; source preflight blocked by missing `python3` | absent | **acquired T62 artifact; not clean-rebuilt** |
| `libsqlite3-dev` | 1 | gnupg2 | **no source dsc** (`sqlite3` absent) | absent; host `libsqlite3-dev` is amd64-only; target sysroot lacks `sqlite3.h` | **blocked** |
| `libusb-1.0-0-dev` | 1 | gnupg2 | **no source dsc** (`libusb-1.0` absent) | absent; host not installed; target sysroot lacks libusb headers | **blocked** |

Full machine-readable table: `reports/work/t83-builddeps-availability.tsv`.

**Why the top names are unavailable:** the workspace's 117 raw dscs do not
contain `pkgconf`, `autoconf-archive`, `openldap`, `krb5`, `nghttp2`,
`systemtap`, `libxslt`, `sqlite3`, `libusb-1.0`, or `python3-defaults`.
The host has some native packages (`pkgconf`, `libsqlite3-dev`), but they are
amd64/native and do not satisfy the target cross Build-Depends checks; no
host package installation or target repackaging was attempted.

## 3. Newly built dependency sources

### 3.1 `db-defaults` -> `libdb-dev` (frequency 4) + extra `libdb++-dev`

- Source: `data/raw/w3/db-defaults/db-defaults_5.3.21ubuntu2.dsc`;
  not in the T69 81-source/T72 audit; fresh dsc extraction; no local rule or
  patch was applied.
- Build-Depends: `debhelper-compat (= 12)`. Full and `-B` checks passed
  (`check_rc=0`, `mode_check_rc=0`); build `-B` rc=0; no `-d`.
- Outputs:
  - `libdb-dev_5.3.21ubuntu2_loong64.deb` SHA256
    `8cefd8b2835c9bf5ab342ec2e434c614251b7f7d75a5980e1c94b8bbac1e8523`
  - `libdb++-dev_5.3.21ubuntu2_loong64.deb` SHA256
    `86f81a421d249d38e97bbb6ed93859c69b36df714f4421d72bc4546988fa3b48`
    (extra, not a top missing dependency).
- Both are byte-identical to the T62 build-tree artifacts under
  `data/processed/w3-build/db-defaults/`.
- Log: `reports/work/t83-builddep-db-defaults.log`.
- Recursive gap: none for the build-dep check; target `libdb5.3-dev` and
  `db.h`/`db_185.h` are already present.

### 3.2 `triehash` -> `triehash` (frequency 1)

- Source: `data/raw/w3/triehash/triehash_0.3-3.dsc`; not in the T69/T72
  source audits; fresh dsc extraction; no local rule or patch was applied.
- Build-Depends: `debhelper (>= 11)`. Package is `Architecture: all`.
  Full and `-A` checks passed (`check_rc=0`, `mode_check_rc=0`); build `-A`
  rc=0; no `-d`.
- Output: `triehash_0.3-3_all.deb` SHA256
  `29634ef0f2871ef24ad9c07c0ea83bed0e45a9541b1fa4ecc357567baf527a83`
  (no T62 reference artifact).
- Log: `reports/work/t83-builddep-triehash.log`.
- Recursive gap: none.

## 4. Acquired existing workspace artifacts (not new T83 builds)

| package | source | artifact | SHA256 | provenance |
|---|---|---|---|---|
| `gpgrt-tools` | `libgpg-error` | `data/processed/m3-t83-builddeps/acquired/gpgrt-tools_1.47-3build2.1_loong64.deb` | `cd2ba16e2c062ccb6348dccf9ef5ff6e5a2164bb0e1c23857397e0c433f7d2c8` | clean T81 artifact; byte-identical T62 reference |
| `python3-pyelftools` | `python-pyelftools` | `data/processed/m3-t83-builddeps/acquired/python3-pyelftools_0.30-1_all.deb` | `c5bc4e68b5bd730ae797fa281aec7d7a4be7ad27ae1de21d2a91a1e404526a20` | existing T62 artifact; **not clean-rebuilt**; byte-identical T62 reference |

`python-pyelftools` source preflight (`reports/work/t83-python-pyelftools-preflight.log`)
fails full, arch, and indep checks with:

```text
dpkg-checkbuilddeps: error: Unmet build dependencies: python3
```

Target `python3` and source `python3-defaults` are absent, so this source
cannot be clean-built from current workspace inputs; the existing T62 deb is
only an available artifact, not clean T83 evidence.

## 5. Verification: `apt` Build-Depends now passes

Using a temporary dpkg admin containing host status shadowed by T69 target
status, plus the T83-built `libdb-dev`, `libdb++-dev`, and `triehash`:

- `apt` full check: **rc=0**
- `apt` arch-only `-B` check: **rc=0**

Log: `reports/work/t83-apt-newly-built-only.log`.

Using all five available T83/acquired artifacts (`libdb-dev`, `libdb++-dev`,
`triehash`, `gpgrt-tools`, `python3-pyelftools`): `apt` full and arch checks
are also **rc=0** (`reports/work/t83-apt-check.log`).

Important: this is a **Build-Depends check only**. `apt` remains a T72
local-rule source (`rules_diff=yes`,
`patches/apt/0001-cross-cmake-bootstrap.patch`, plus
`reports/work/apt-cross-patch.diff`). It was **not** clean-built, adopted, or
released in T83.

## 6. Reduction accounting and remaining blockers

- T69 sources with arch-only Build-Depends passing: **48 -> 49** of 81
  (`apt` newly passes; all 37 full-satisfied remain included).
- T69 arch-only Build-Depends-blocked: **33 -> 32** of 81.
- Clean-built candidate sources: **46/81 unchanged**; full-satisfied
  **37/37 unchanged**; no clean-build count increase.
- Missing-dependency instances (merged arch-only rows): **107 -> 100**;
  unique missing package names: **78 -> 74**; **7 instances removed**
  (`libdb-dev` 4, `triehash` 1, `gpgrt-tools` 1, `python3-pyelftools` 1).
- T82's two arch-only-satisfied-but-not-clean sources (`debconf`, `tzdata`)
  remain not clean; `apt` joins them as Build-Depends-satisfied but not clean.

Remaining 32 blocked sources (exact missing/conflict rows in
`reports/work/t83-blocked-after.tsv`):

`apparmor`, `audit`, `base-passwd`, `bash`, `chrony`, `coreutils`,
`cryptsetup`, `curl`, `db5.3`, `dbus`, `dpkg`, `expat`, `gcc-14`, `glibc`,
`gnupg2`, `iproute2`, `json-c`, `kmod`, `libcap-ng`, `libcap2`, `libffi`,
`libidn2`, `libseccomp`, `libselinux`, `lvm2`, `ncurses`, `pam`, `perl`,
`shadow`, `systemd`, `unbound`, `util-linux`.

Top remaining missing dependencies after the T83 set:

| dependency | frequency | note |
|---|---:|---|
| `pkgconf` | 10 | source/target package absent |
| `libpython3-all-dev` | 5 | `python3-defaults` source absent |
| `python3-all-dev:any` | 5 | `python3-defaults` source absent |
| `autoconf-archive` | 3 | source absent |
| `libldap2-dev` | 3 | `openldap` source absent |
| `libkrb5-dev` | 2 | `krb5` source absent |
| `dh-apparmor` | 2 | apparmor source recursively blocked |
| `libnghttp2-dev` | 2 | `nghttp2` source absent |
| `systemtap-sdt-dev` | 2 | `systemtap` source absent |
| `xsltproc` | 2 | `libxslt` source absent |

Other noteworthy gaps:

- `gnupg2` now misses `libldap2-dev`, `libsqlite3-dev`,
  `libusb-1.0-0-dev` (its `gpgrt-tools` gap was removed by the T81 artifact).
- `systemd` now misses `dh-sequence-installnss`, `pkgconf`,
  `python3-lxml:native`, `python3-pefile:native` (its `python3-pyelftools`
  gap was removed by the T62 artifact).
- `perl` now misses `libgdbm-dev (>= 1.18-3)`, `libgdbm-compat-dev`,
  `dist (>= 3.5-236)` (its `libdb-dev` gap was removed).
- `db5.3` still needs `tcl-dev`; `libffi` needs `libltdl-dev`/`dejagnu`;
  `util-linux` has the `libedit-dev` build conflict; `libcap-ng` needs
  `libpython3-all-dev` + `python3-all-dev:any`.

## 7. Recommended next acquisitions

1. **`pkgconf` source package** (highest frequency, 10). Acquiring/building it
   would immediately target single-blocker sources such as `cryptsetup` and
   `dpkg` and reduce many remaining sets.
2. **`python3-defaults` source package** (5 + 5; also needed for recursive
   `python-pyelftools`). This is the best next high-frequency acquisition;
   target `python3` is currently absent. It could also unblock `libcap-ng`
   after both python3 dev meta-packages arrive.
3. **`tcl8.6` source** for `db5.3` (`tcl-dev`) and **`gdbm`/`dist` sources**
   for `perl` if those per-source closures are prioritized.
4. **`autoconf-archive`**, **`openldap`** (`libldap2-dev`), **`krb5`**,
   **`nghttp2`**, **`systemtap`**, and **`libxslt`** sources for the next
   frequency tier.
5. **Documentation/tooling acquisitions**: `doxygen`, `gtk-doc-tools`,
   `docbook*`, `xsltproc`, and `texlive*` remain document blockers for
   multiple sources.

Use the same isolated harness and profiles (`nocheck,nodoc`), satisfy
Build-Depends-Indep with arch-independent `-A` where appropriate, and never
use `-d` as a substitute for missing dependencies. Re-run the per-source
Build-Depends checks before any clean-build attempt.

## 8. Artifacts

- `reports/work/m3-builddeps-report.md` (this report)
- `reports/work/t83-builddeps-commands.txt`
- `reports/work/t83-builddeps-manifest.tsv` — 5 deb artifacts with SHAs and
  provenance/reference comparison
- `reports/work/t83-builddeps-availability.tsv` — top/requested dependency
  availability analysis
- `reports/work/t83-blocked-after.tsv` — 33 original blocked rows with
  post-T83 status (`apt` passed; 32 blocked)
- `reports/work/t83-apt-check.log`,
  `reports/work/t83-apt-newly-built-only.log`
- `reports/work/t83-builddep-db-defaults.log`,
  `reports/work/t83-builddep-triehash.log`
- `reports/work/t83-python-pyelftools-preflight.log`
- `scripts/test/m3-builddeps-t83.sh`,
  `scripts/test/m3-verify-t83-builddeps.py`
- Outputs:
  `data/processed/m3-t83-builddeps/db-defaults/`,
  `data/processed/m3-t83-builddeps/triehash/`,
  `data/processed/m3-t83-builddeps/acquired/`

No new patch files were created. No T83 deb was adopted. No candidate/repo/
rootfs/ISO changes, host installs, SSH/BMC/kexec, git commits, or docs edits
occurred. No full M3 claim is made.
