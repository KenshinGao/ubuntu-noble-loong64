# M2 closure helpers (T41): shadow/passwd, perl/perl-base, debconf, sensible-utils, sysvinit-utils

- Date: 2026-12-27 (Asia/Shanghai); owner: `m2-chrony-runtime` (subagent of `lead`).
- Follow-up to `reports/work/m2-chrony-runtime-report.md` (chrony runtime
  rootfs/harness and first helper set) and the user instruction not to stop
  for non-major failures.
- Scope: build the remaining package-level closure helpers for the chrony
  runtime rootfs from Ubuntu Noble source in the W3 flow — `shadow` ->
  `passwd`, `perl` -> `perl-base`, `debconf`, `sensible-utils`, `sysvinit` ->
  `sysvinit-utils` — plus the `libaudit-common` prerequisite discovered
  during closure, verify package/ELF closure and helper runtime execution,
  and stage a new closure rootfs/initramfs. Original M1/M2 artifacts were
  not overwritten.
- Constraints respected: local x86 only; no SSH/BMC/kexec/test-host access;
  no host package installs; no git add/commit; no README/docs/handoff edits;
  `JOBS=2`; kmod/dbus/systemd and apt/chrony artifacts untouched; other
  agents' source trees (gcc-14, M4) untouched.

## 0. Bottom line

| Item | Result |
|---|---|
| `shadow 1:4.13+dfsg1-4ubuntu3.4` (source `shadow 4.13+dfsg1-4ubuntu3.4`) | **built rc=0**: `passwd`, `login`, `uidmap`, `libsubid4`, `libsubid-dev` (loong64). `passwd` Depends `libaudit1 (>= 1:3.1.2), libc6 (>= 2.39), libcrypt1 (>= 1:4.4.10), libpam0g (>= 1.5.3), libpam-modules`; Recommends `sensible-utils`. |
| `perl 5.38.2-3.2ubuntu0.9` | **built rc=0** (arch-only `-B`): `perl-base`, `perl`, `libperl5.38t64`, `perl-debug`, `libperl-dev` (loong64). `perl-base` Pre-Depends `libc6 (>= 2.39), libcrypt1 (>= 1:4.4.10), dpkg (>= 1.17.17)`; provides `perlapi-5.38.2` + bundled module Provides. Full details/workarounds in §3.2. |
| `debconf 1.5.86ubuntu1` | **built rc=0** (all): `debconf`, `debconf-i18n`, `debconf-utils`, `python3-debconf`, `debconf-doc`; `debconf` Provides `debconf-2.0`, no declared Depends (scripts need `perl-base`). |
| `sensible-utils 0.0.22` | **built rc=0** (all): `sensible-utils`; no declared Depends; shell scripts under `/usr/bin/sensible-*`. |
| `sysvinit 3.08-6ubuntu3` | **built rc=0**: `sysvinit-utils` (loong64); `Depends: libc6 (>= 2.39)`; `Provides: lsb-base (= 11.1.0)`; ships `/usr/lib/lsb/init-functions`, `init-functions.d/`, `killall5`, `fstab-decode`, `pidof`, `init-d-script`. |
| Extra prerequisite `libaudit-common 1:3.1.2-2.1ubuntu0.1` | **built rc=0** (all) from the existing audit 3.1.2-2.1ubuntu0.1 source; required by `libaudit1` (`passwd` dependency chain). Existing loong64 audit debs untouched (mtime still 02:14). |
| Closure rootfs `data/processed/rootfs-w3-m2-closure` | New **110 MiB** staging rootfs: copy of `rootfs-w3-m2` + 11 overlay packages (passwd, PAM/audit runtime, perl-base, debconf, sensible-utils, sysvinit-utils). Originals unchanged. |
| Package-level closure check | **`CLOSURE_DEPS_CHECK=OK`**: 11 overlay packages, 93 ELF files, **0 missing NEEDED libraries, 0 missing interpreters, 0 unmet Depends/Pre-Depends** in the closure rootfs (`reports/work/m2-closure-deps-check.log`, manifest `reports/work/m2-closure-deps-manifest.tsv`). |
| qemu-user chroot verification | **`M2_CLOSURE_CHROOT_OK`**: `perl -v` (5.38.2 loongarch64-linux-gnu-thread-multi), `perl -MDebian::AdduserCommon`, `useradd/passwd/chage --help`, `update-rc.d --help` usage, `debconf --help` usage, `/usr/lib/lsb/init-functions`, sensible-utils, chronyd/chronyc, `ip -V`, `dpkg --version` (`reports/work/m2-closure-chroot.log`). |
| Dedicated closure initramfs + local QEMU 9.1 TCG | **PASS**: `data/processed/m2-closure-initramfs.cpio.gz` 40 MiB SHA256 `d298a9cdfd9d72f147fde92b19ceccc83076dfe2232f04e5c69bf3458e4b6474`; 20/20 markers yes, `M2_CLOSURE_QEMU_ALL_MARKERS_OK=1`, `M2_CLOSURE_QEMU_OK` (`reports/work/m2-closure-qemu.log`). Local x86 TCG smoke only; **lead's Loongson-host QEMU run remains the final acceptance**. |
| Original M1/M2 artifacts | **Unchanged**: `data/processed/w3-initramfs.cpio.gz` SHA256 `54fee75d…74ed`; `data/processed/m2-chrony-initramfs.cpio.gz` SHA256 `a0e3080b…f144`; `data/processed/rootfs-w3-m2/etc/m2-chrony-staging-packages.txt` SHA256 `ab61c8b6…55a6`. |
| Shared target-sysroot / target-shlibs | **No changes in T41** (no sysroot addition needed; `target-shlibs.local` unchanged by this work). |

## 1. Source versions (local index) and fetch

Confirmed in local `data/raw/ubuntu/*_Sources.gz`:

| Source | Version | Index | Notes |
|---|---|---|---|
| `shadow` | `1:4.13+dfsg1-4ubuntu3.4` | noble-updates/security | DSC filename has no epoch (`shadow_4.13+dfsg1-4ubuntu3.4.dsc`). Source already fetched in `data/raw/w3/shadow/`. |
| `perl` | `5.38.2-3.2ubuntu0.9` | noble-updates/security | Source already fetched in `data/raw/w3/perl/`; orig 5.38.2 + Debian 3.2ubuntu0.9 patches. |
| `debconf` | `1.5.86ubuntu1` | noble main | Source already fetched in `data/raw/w3/debconf/`. |
| `sensible-utils` | `0.0.22` | noble main | Newly fetched to `data/raw/w3/sensible-utils/`. |
| `sysvinit` | `3.08-6ubuntu3` | noble main | Newly fetched to `data/raw/w3/sysvinit/`; binary `sysvinit-utils` version 3.08-6ubuntu3. |
| `audit` (for libaudit-common) | `1:3.1.2-2.1ubuntu0.1` | noble-updates/security | Existing source/build tree already in `data/processed/w3-build/audit/`; only the arch-all package was built here. |

Fetch command (log `reports/work/m2-closure-deps-fetch.log`):

```bash
python3 scripts/bootstrap/fetch-w3-sources.py \
  sensible-utils:sensible-utils:0.0.22 \
  sysvinit:sysvinit-utils:3.08-6ubuntu3
```

## 2. Helper artifacts

All `.deb` artifacts are under `data/processed/w3-build/<pkgsource>/`; exact
paths and SHA256 are in `reports/work/m2-closure-deps-manifest.tsv`.

| Source | Built binaries (selected/staged in **bold**) | Log (rc=0) |
|---|---|---|
| `shadow` | **`passwd`**, `login`, `uidmap`, `libsubid4`, `libsubid-dev` (+ dbgsym) | `reports/work/m2-closure-shadow.log` |
| `perl` | **`perl-base`**, `perl`, `libperl5.38t64`, `perl-debug`, `libperl-dev` | `reports/work/m2-closure-perl.log` |
| `debconf` | **`debconf`**, `debconf-i18n`, `debconf-utils`, `python3-debconf`, `debconf-doc` | `reports/work/m2-closure-debconf.log` |
| `sensible-utils` | **`sensible-utils`** | `reports/work/m2-closure-sensible-utils.log` |
| `sysvinit` | **`sysvinit-utils`** (+ dbgsym) | `reports/work/m2-closure-sysvinit.log` |
| `audit` (arch-all only) | **`libaudit-common`** (existing `libaudit1`, `libaudit-dev`, `libauparse*`, `auditd` were already built) | `reports/work/m2-closure-libaudit-common.log` |

The closure overlay also uses these already-built W3 runtime packages (not
rebuilt by T41): `libpam0g`, `libpam-modules`, `libpam-modules-bin`,
`libaudit1`, `libcap-ng0`, and the base rootfs/libcrypt1/libselinux1/etc.

## 3. Build details and workarounds

### 3.1 shadow -> passwd

```bash
W3_LOG=$PWD/reports/work/m2-closure-shadow.log W3_JOBS=2 \
  scripts/bootstrap/build-w3-simple.sh shadow:4.13+dfsg1-4ubuntu3.4
```

- **Epoch/filename pitfall:** `build-w3-simple.sh` builds the DSC path from
  `pkg:ver`; pass `shadow:4.13+dfsg1-4ubuntu3.4` (no `1:` epoch). The binary
  package metadata correctly carries `Version: 1:4.13+dfsg1-4ubuntu3.4`.
- Result rc=0; `passwd` metadata:
  `Depends: libaudit1 (>= 1:3.1.2), libc6 (>= 2.39), libcrypt1 (>= 1:4.4.10), libpam0g (>= 1.5.3), libpam-modules`; `Recommends: sensible-utils`.
- Files include `/usr/sbin/useradd`, `groupadd`, `usermod`, `chpasswd`,
  `newusers`, `/usr/bin/passwd`, `chage`, `gpasswd` and `/etc/pam.d/*`.
  `adduser` uses these `useradd`/`groupadd`/`usermod` programs.
- **Deviation:** `SELinux support: no` in configure; `libsemanage-dev` is not
  in the target sysroot, so shadow built without SELinux/semanage support
  (`config.h` has `/* #undef WITH_SELINUX */`; `passwd` NEEDED has no
  libselinux/libsemanage). PAM and yescrypt are enabled
  (`USE_PAM=1`, `USE_YESCRYPT=1`). Full SELinux parity would require building
  `libsemanage`/`libsemanage-dev` and adding it to the sysroot.
- `passwd` NEEDED: `libpam.so.0`, `libpam_misc.so.0`, `libaudit.so.1`,
  `libcrypt.so.1`, `libc.so.6`, `ld-linux-loongarch-lp64d.so.1`.
  All are in the closure rootfs after the overlay.

### 3.2 perl -> perl-base

Final build:

```bash
W3_ARCH_ONLY=1 W3_NC=1 W3_LOG=$PWD/reports/work/m2-closure-perl.log W3_JOBS=2 \
  scripts/bootstrap/build-w3-simple.sh perl:5.38.2-3.2ubuntu0.9
```

Result rc=0; packages: `perl-base_5.38.2-3.2ubuntu0.9_loong64.deb`,
`perl_...`, `libperl5.38t64_...`, `perl-debug_...`, `libperl-dev_...`.
`perl-base` metadata:
`Pre-Depends: libc6 (>= 2.39), libcrypt1 (>= 1:4.4.10), dpkg (>= 1.17.17)`;
`Depends: ${misc:Depends}` (empty); provides `perlapi-5.38.2` and bundled
module virtuals. NEEDED of `/usr/bin/perl`: `libm.so.6`, `libc.so.6`,
`ld-linux-loongarch-lp64d.so.1`, `libcrypt.so.1`.

Cross-build workarounds (non-major failures, all recorded):

1. **Missing `debian/cross/loong64` 5.38.2 config.** The Ubuntu perl source
   only ships stale cross configs (5.36.0). Downloaded the matching
   5.38.2-3.2ubuntu0.9 **riscv64** `libperl5.38t64` package from the Ubuntu
   ports mirror (closest 64-bit LE glibc architecture) into
   `data/processed/w3-build/perl/tools/libperl5.38t64_5.38.2-3.2ubuntu0.9_riscv64.deb`
   (SHA256 `5a999e52…f8bb`, workspace-only, not installed on host). Extracted
   its `config.sh.{static,shared,debug}.gz` with
   `scripts/test/m2-perl-cross-config.py`, which:
   - renames `riscv64` -> `loongarch64`, replaces `__riscv*` predefines with
     `__loongarch__=1 __loongarch_grlen=64 __loongarch_lp64=1`;
   - disables `GDBM_File`, `NDBM_File`, `ODBM_File` and removes
     `-lgdbm/-lgdbm_compat` because `libgdbm-dev`/`libgdbm-compat-dev` are
     not in the target sysroot (only `perl-base` is required here);
   - appends the target-sysroot `-I$S/usr/include -I$S/usr/include/loongarch64-linux-gnu`
     to `ccflags`/`cppflags` and `-L$S/usr/lib/loongarch64-linux-gnu
     -Wl,-rpath-link,$S/usr/lib/loongarch64-linux-gnu` to
     `ldflags`/`lddlflags` (Debian's perl install-time strip loop removes
     these same dpkg-buildflags tokens from the installed Config.pm/Config_heavy.pl;
     verified no `target-sysroot` path remains in perl-base);
   - generates `config.sh.shared.patch` / `config.sh.debug.patch` against the
     static config and writes them to `debian/cross/loong64/`.
   Log: `reports/work/m2-closure-perl-cross-config.log`.
2. **Missing `metaconfig` (Debian `dist` package).** `debian/rules` invokes
   `update-configure-stamp` -> `metaconfig`, which is absent on the host.
   Because the shipped `Configure`/`config_h.SH` are unmodified, pre-created
   `update-configure-stamp` and (newer) `verify-configure-stamp` in the source
   tree, and used `W3_NC=1` so `dh_clean` does not remove them. No host
   install was performed.
3. **Host miniperl pollution (resolved).** Setting `CPATH`/`LIBRARY_PATH`
   globally for the target build also compiled Debian's host x86_64
   `build-miniperl` against loong64 glibc headers, causing `stack smashing
   detected` when loading Exporter. Fixed by never using global `CPATH`:
   unset for the clean host minimperl/config step, and sysroot `-I`/`-L`
   flags are now embedded in the cross config (and stripped from installed
   Config.pm). The clean host miniperl was built in a separate step:

   ```bash
   # fresh unpack:
   dpkg-source -x data/raw/w3/perl/perl_5.38.2-3.2ubuntu0.9.dsc \
     data/processed/w3-build/perl/src
   python3 scripts/test/m2-perl-cross-config.py
   # pre-create the two Configure-verification stamps (see item 2 above)
   touch data/processed/w3-build/perl/src/update-configure-stamp
   sleep 0.1; touch data/processed/w3-build/perl/src/verify-configure-stamp
   # run config-static with DEB_HOST_* set for loong64 and NO CPATH/LIBRARY_PATH:
   env -u CPATH -u LIBRARY_PATH \
     DEB_HOST_ARCH=loong64 DEB_HOST_GNU_TYPE=loongarch64-linux-gnu \
     DEB_BUILD_GNU_TYPE=x86_64-linux-gnu DEB_HOST_MULTIARCH=loongarch64-linux-gnu \
     DEB_HOST_ARCH_OS=linux DEB_HOST_ARCH_CPU=loongarch64 DEB_HOST_ARCH_BITS=64 \
     DEB_BUILD_ARCH=amd64 DEB_BUILD_ARCH_OS=linux DEB_BUILD_ARCH_CPU=amd64 \
     DEB_BUILD_ARCH_BITS=64 \
     PATH=$PWD/reports/work/toolchain-cross-bin:$PATH \
     TARGET_SYSROOT=$PWD/data/processed/w3-build/target-sysroot \
     DEB_BUILD_PROFILES="nocheck nodoc" DEB_BUILD_OPTIONS="nocheck nodoc" \
     DEB_CPPFLAGS_APPEND="-I$PWD/data/processed/w3-build/target-sysroot/usr/include -I$PWD/data/processed/w3-build/target-sysroot/usr/include/loongarch64-linux-gnu" \
     DEB_LDFLAGS_APPEND="-L$PWD/data/processed/w3-build/target-sysroot/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$PWD/data/processed/w3-build/target-sysroot/usr/lib/loongarch64-linux-gnu" \
     QEMU_LD_PREFIX=/usr/loongarch64-linux-gnu \
     make -C data/processed/w3-build/perl/src -f debian/rules perl-config-static-stamp
   ```

   The config step built a clean x86_64 `build-miniperl` /
   `build-generate_uudmap` (`HOST_MINIPERL_OK`, log
   `reports/work/m2-closure-perl-host-config.log`); the subsequent
   `build-w3-simple.sh ... W3_NC=1` reused it and built the target flavours.
4. **`-lcrypt` link failure.** The Ubuntu cross gcc ignores `LIBRARY_PATH`
   for cross links; fixed by embedding `-L$S/usr/lib/loongarch64-linux-gnu`
   in the config `ldflags`/`lddlflags` (item 1) instead of relying on env.
5. **`ODBM_File` needs `dbm.h`** (absent without `libgdbm-compat-dev`);
   disabled together with `GDBM_File`/`NDBM_File` in the transformed config.
   `DB_File` (libdb) and `Compress/Raw/{Zlib,Bzip2}` were built (verified
   `DB_File.so` in `libperl5.38t64`; zlib/bz2 libs are in the sysroot).

Artifacts: `data/processed/w3-build/perl/perl-base_5.38.2-3.2ubuntu0.9_loong64.deb`
and the other four arch debs (manifest has SHA256/paths). `perl-modules-5.38`
(arch all) and `perl-doc` were not built (`-B`/`nodoc`); only `perl-base` is
staged in the closure rootfs.

### 3.3 debconf

```bash
W3_LOG=$PWD/reports/work/m2-closure-debconf.log W3_JOBS=2 \
  scripts/bootstrap/build-w3-simple.sh debconf:1.5.86ubuntu1
```

rc=0; `debconf` is arch all, Provides `debconf-2.0`; no Depends/Pre-Depends in
the built control (matches host Ubuntu package). `/usr/share/debconf/frontend`
and `/usr/sbin/dpkg-preconfigure` have `#!/usr/bin/perl`; `perl-base` is
staged for this. `debconf-i18n`/`debconf-utils`/`python3-debconf`/`debconf-doc`
are auxiliary and not staged.

### 3.4 sensible-utils

```bash
W3_LOG=$PWD/reports/work/m2-closure-sensible-utils.log W3_JOBS=2 \
  scripts/bootstrap/build-w3-simple.sh sensible-utils:0.0.22
```

rc=0; `sensible-utils` (all), no declared Depends; `/usr/bin/sensible-editor`,
`sensible-pager`, `sensible-browser`, `sensible-terminal`, `select-editor`
are shell scripts. Staged in closure rootfs (also satisfies `passwd`
Recommends and `ucf` Depends).

### 3.5 sysvinit -> sysvinit-utils

```bash
W3_LOG=$PWD/reports/work/m2-closure-sysvinit.log W3_JOBS=2 \
  scripts/bootstrap/build-w3-simple.sh sysvinit:3.08-6ubuntu3
```

rc=0; Ubuntu's rules (`DH_OPTIONS = -Nsysvinit-core -Nsysv-rc -Ninitscripts
-Nbootlogd`) build only `sysvinit-utils` (loong64). Metadata:
`Depends: libc6 (>= 2.39)`; `Provides: lsb-base (= 11.1.0)`. Contains
`/usr/lib/lsb/init-functions`, `init-functions.d/00-verbose`,
`init-functions.d/50-ubuntu-logging`, `/usr/lib/init/init-d-script`,
`/usr/sbin/killall5`, `/usr/sbin/fstab-decode`, `/usr/bin/pidof`.
`/usr/sbin/init`/`initscripts`/`sysv-rc` were intentionally not built by the
Ubuntu rules; this is sufficient for `/etc/init.d/chrony` and
`init-functions`.

### 3.6 libaudit-common (extra prerequisite)

`libaudit1` (already built in W3, staged in the closure rootfs) Depends
`libaudit-common (>= 1:3.1.2-2.1ubuntu0.1)`, but the earlier audit build had
only built the loong64 packages (`-B`), leaving the arch-all `libaudit-common`
unbuilt. Built only the arch-all packages from the existing audit source
with the same profiles (`nocheck nodoc nopython pkg.audit.noldap`) via:

```bash
cd data/processed/w3-build/audit/src
# with W3 env: PATH=.../toolchain-cross-bin, TARGET_SYSROOT, DEB_*_APPEND,
# QEMU_LD_PREFIX=/usr/loongarch64-linux-gnu
DH_OPTIONS=-Ngolang-redhat-audit-dev \
  dpkg-buildpackage -a loong64 -d -A -uc -us -j1
```

Result rc=0: `libaudit-common_3.1.2-2.1ubuntu0.1_all.deb` (contains
`/etc/libaudit.conf` + manpage; `Depends: ${misc:Depends}` = empty). The
`golang-redhat-audit-dev` arch-all package is skipped because its Go source
tree is not part of this source/configuration; existing loong64 audit debs
were not rebuilt (timestamps remain 02:14). Log:
`reports/work/m2-closure-libaudit-common.log`.

## 4. Shared target-sysroot / target-shlibs changes (record)

- **None in T41.** No `add-w3-sysroot-debs.sh` invocation was needed; the
  target sysroot already contained the dev libraries used by shadow
  (PAM, audit, crypt, selinux), sysvinit (libselinux1-dev), and perl
  (libcrypt-dev, libdb-dev, zlib/bz2 headers/libs). `target-shlibs.local` was
  not modified by this work (`git diff --stat` is empty for it).
- Workspace-only tool download: `libperl5.38t64_5.38.2-3.2ubuntu0.9_riscv64.deb`
  under `data/processed/w3-build/perl/tools/` (source for the cross config;
  not a sysroot or installed package). Log/origin:
  `reports/work/m2-closure-perl-cross-config.log`.

## 5. Closure rootfs, closure check, chroot and QEMU verification

### 5.1 Rootfs assembly

New script `scripts/bootstrap/assemble-m2-closure-rootfs.sh` copies the
validated `rootfs-w3-m2` (read-only base; originals untouched) to
`data/processed/rootfs-w3-m2-closure` and overlays 11 packages:
`passwd`, `libpam0g`, `libpam-modules`, `libpam-modules-bin`, `libaudit1`,
`libaudit-common`, `libcap-ng0`, `perl-base`, `debconf`, `sensible-utils`,
`sysvinit-utils`. No maintainer scripts run and no dpkg database is
populated. Merged-/usr `fix_merged_usr` is applied as before; `/run/chrony`
stays 0770. Overlay list with versions/SHA256:
`data/processed/rootfs-w3-m2-closure/etc/m2-closure-staging-packages.txt`
SHA256 `eff5fc8a35c5f05bc83015483a3bb7a862c7984df3fee49f4ad55267be3dae25`.
Rootfs size 110 MiB.

```bash
scripts/bootstrap/assemble-m2-closure-rootfs.sh
# -> reports/work/m2-closure-rootfs.log
```

### 5.2 Package/ELF closure check

```bash
python3 scripts/test/m2-closure-deps-check.py | tee reports/work/m2-closure-deps-check.log
```

Result:

```text
rootfs: .../data/processed/rootfs-w3-m2-closure
overlay_packages: 11
elf_files_checked: 93
missing_elf_libs: 0 []
missing_interpreter: 0 []
package_dependency_gaps:
  (none)
manifest: reports/work/m2-closure-deps-manifest.tsv
CLOSURE_DEPS_CHECK=OK
```

`reports/work/m2-closure-deps-manifest.tsv` (27 lines: 11 in-rootfs overlay
packages, 12 built-not-staged auxiliaries, 3 remaining items) records exact
versions, paths, SHA256 and dependency fields.

### 5.3 qemu-user chroot helper test

```bash
scripts/test/qemu-chroot-m2-closure.sh
# -> reports/work/m2-closure-chroot.log
```

Result `chroot_rc=0`, `M2_CLOSURE_CHROOT_OK`; markers:
`M2_PERL_OK`, `M2_ADDUSER_PERL_MODULE_OK`, `M2_USERADD_OK`, `M2_PASSWD_OK`,
`M2_CHAGE_OK`, `M2_UPDATE_RCD_OK`, `M2_DEBCONF_OK`,
`M2_LSB_INIT_FUNCTIONS_OK`, `M2_SENSIBLE_UTILS_OK`, `M2_CHRONYD_OK`,
`M2_CHRONYC_OK`, `M2_IPROUTE2_OK`. Perl reported
`This is perl 5, version 38, subversion 2 (v5.38.2) built for loongarch64-linux-gnu-thread-multi`;
`dpkg --version` reported `1.22.6 (loong64)`.

### 5.4 Closure initramfs + local QEMU 9.1 TCG

New init `scripts/test/m2-closure-init.c` (based on the chrony init; mounts
proc/sys/dev, runs the isolated chrony checks, iproute2, then the helper
checks), builder `scripts/test/build-m2-closure-initramfs.sh`, and harness
`scripts/test/qemu-m2-closure.sh`. The init adds markers for
perl/useradd/passwd/chage/update-rc.d/debconf/init-functions/sensible-utils/dpkg,
then prints both `M2_CLOSURE_INIT_DONE` and `M2_CHRONY_INIT_DONE`.

```bash
scripts/test/build-m2-closure-initramfs.sh
TIMEOUT=120 scripts/test/qemu-m2-closure.sh
```

Artifacts:

- `data/processed/rootfs-w3-m2-closure/` — 110 MiB staging rootfs
  (now also contains the static test `/init`).
- `data/processed/m2-closure-init` — SHA256
  `db27e84ccf1b074a6ebea7bc01afb1c5ea2d8f7d1381b2e567cad295027637f8`.
- `data/processed/m2-closure-initramfs.cpio.gz` — 40 MiB, SHA256
  `d298a9cdfd9d72f147fde92b19ceccc83076dfe2232f04e5c69bf3458e4b6474`.

Local QEMU 9.1 result (`reports/work/m2-closure-qemu.log`): `qemu_rc=0`,
`M2_CLOSURE_QEMU_ALL_MARKERS_OK=1`, `M2_CLOSURE_QEMU_OK`; all 20 markers yes
(chrony version/tracking/sources, iproute2, perl, adduser module, useradd,
passwd, chage, update-rc.d, debconf, lsb init-functions, sensible-utils,
dpkg, CLOSURE_INIT_DONE/CHRONY_INIT_DONE). This is a local x86 TCG smoke only.

**Lead final host command** (copy the initramfs + existing kernel to the
Loongson host; no original artifacts overwritten):

```bash
QEMU=<host-qemu-9.1>/qemu-system-loongarch64 \
KERNEL=<host>/vmlinux \
INITRAMFS=<host>/m2-closure-initramfs.cpio.gz \
TIMEOUT=180 scripts/test/qemu-m2-closure.sh
```

Expected `M2_CLOSURE_QEMU_OK` and 20/20 markers. The existing
`m2-chrony-initramfs.cpio.gz` remains untouched for the earlier chrony test.

## 6. Remaining closure and next steps

Package-level closure for chrony + helpers in `rootfs-w3-m2-closure` is now
**complete for extraction/verification** (all overlay package Depends and all
93 ELF NEEDED/interpreter checks pass). What is still not validated/done:

1. **Real dpkg install/configure/service in a dedicated VM** (not the x86
   host): the closure rootfs is still `dpkg-deb -x` only with an empty dpkg
   database. Next: build a layered initramfs/VM test that runs `dpkg -i`
   (or apt from a staged local repo) for the dependency order, checks
   `dpkg --audit` clean, runs chrony postinst (`adduser --system --group ...
   _chrony`, ucf-created `/etc/chrony/chrony.conf`/`chrony.keys`,
   `update-rc.d` state, `deb-systemd-helper`), then starts `/etc/init.d/chrony`
   via `invoke-rc.d` and checks `chronyc tracking`. The test init currently
   uses `user root`, no `_chrony`/postinst, and no NTP/network source.
2. **systemd**: not integrated (only the earlier seccomp-stage systemd debs
   exist; closure rootfs boots the static test init). `chrony.service`,
   `chrony-wait.service`, `chrony-dnssrv@.service/.timer` are not exercised;
   kmod/dbus bootstrap crops remain. This is the remaining M2 service work.
3. **Shadow SELinux parity:** `SELinux support: no` because
   `libsemanage-dev` is absent from the target sysroot; build `libsemanage`
   and add its dev deb if FULL shadow parity is required. PAM/yescrypt are
   enabled and `passwd` is functional with the staged PAM runtime.
4. **libpam-runtime** (arch all, 1.5.3-5ubuntu5.7) was not built in the W3
   pam stage-1 set and is not a declared Depends of `passwd`. It provides
   `/etc/pam.d/common-*`/`common-password` (referenced by
   `/etc/pam.d/passwd`), so actual PAM password changes need it; `passwd
   --help`, `adduser`, `useradd` and chrony do not. Optional next build.
5. **Perl is perl-base-focused:** `perl-modules-5.38` and `perl-doc` were not
   built (`-B`/`nodoc`); `GDBM_File`/`NDBM_File`/`ODBM_File` are disabled
   because `libgdbm-dev`/`libgdbm-compat-dev` are not in the target sysroot.
   `perl`, `libperl5.38t64`, `perl-debug`, `libperl-dev` are built and kept
   under `data/processed/w3-build/perl/` for future full-Perl use; only
   `perl-base` is staged. `DB_File.so` and Compress/Raw/{Zlib,Bzip2} were
   built. If full Perl is needed, build gdbm dev packages and run a full
   (non-`-B`, non-`nodoc`) arch+indep perl build.
6. **Not tested:** network/NTP synchronization, clock control (the test uses
   chronyd `-x`, isolated `local stratum 10`), AppArmor profile loading
   (guarded), PAM authentication/`/etc/pam.d/common-*`, login/uidmap/libsubid
   (built as auxiliaries, not staged), and any access to the Loongson test
   host (lead's final step).
7. Shared paths: no sysroot/shlibs changes in T41; no cleanup required.

## 7. Evidence/log index

| Purpose | Path |
|---|---|
| Fetch (sensible-utils, sysvinit) | `reports/work/m2-closure-deps-fetch.log` |
| shadow build (rc=0) | `reports/work/m2-closure-shadow.log` |
| perl unpack | `reports/work/m2-closure-perl-unpack.log` |
| perl cross config generation (incl. riscv64 tool sha) | `reports/work/m2-closure-perl-cross-config.log` |
| perl clean host miniperl/config step | `reports/work/m2-closure-perl-host-config.log` |
| perl final arch build (rc=0) | `reports/work/m2-closure-perl.log` |
| debconf build (rc=0) | `reports/work/m2-closure-debconf.log` |
| sensible-utils build (rc=0) | `reports/work/m2-closure-sensible-utils.log` |
| sysvinit build (rc=0) | `reports/work/m2-closure-sysvinit.log` |
| libaudit-common arch-all build (rc=0) | `reports/work/m2-closure-libaudit-common.log` |
| closure rootfs assembly | `reports/work/m2-closure-rootfs.log` |
| closure dependency/ELF check | `reports/work/m2-closure-deps-check.log` |
| closure manifest TSV | `reports/work/m2-closure-deps-manifest.tsv` |
| qemu-user chroot helper test | `reports/work/m2-closure-chroot.log` |
| closure initramfs build | `reports/work/m2-closure-initramfs.log` |
| local QEMU 9.1 closure test | `reports/work/m2-closure-qemu.log` |
| closure staging package list | `data/processed/rootfs-w3-m2-closure/etc/m2-closure-staging-packages.txt` |
| new scripts | `scripts/bootstrap/assemble-m2-closure-rootfs.sh`, `scripts/test/m2-perl-cross-config.py`, `scripts/test/m2-closure-deps-check.py`, `scripts/test/qemu-chroot-m2-closure.sh`, `scripts/test/m2-closure-init.c`, `scripts/test/build-m2-closure-initramfs.sh`, `scripts/test/qemu-m2-closure.sh` |

No git add/commit was performed; README/docs/handoff were not edited; no host
packages were installed.
