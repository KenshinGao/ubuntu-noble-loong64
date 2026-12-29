# M3 T91 — libnsl/libtirpc/krb5 dependency chain (build host only)

**Direct answer:** T91 built the feasible minimal chain from official Ubuntu noble sources:
**keyutils, libverto, docbook-to-man, e2fsprogs, krb5, libtirpc, and libnsl**.
Seven target source builds produced **42 target debs** with **75 ELF files and 0 foreign
ELF** (all LoongArch). **libkrb5-dev, libtirpc-dev, and libnsl-dev are now present** in
`data/processed/m3-t91-builddeps/`, and **libnsl's full and arch-only Build-Depends
checks pass** (`rc=0`) in the T91 temp admin. **gnupg2 remains blocked**
(libldap2-dev and libusb-1.0-0-dev; full adds mingw cross packages), and
**openldap/libldap2-dev was not built** and remains blocked by eight arch-only
Build-Depends. No downstream clean build was run, no candidate/repo/rootfs/ISO was
changed, and no full M3 claim is made.

## 1. Scope and constraints

- Build-host only; test host OFF; no SSH/BMC/kexec; no host QEMU.
- No host package installs and no host `/etc` or `/usr` changes.
- No `-d`; all target builds used `dpkg-buildpackage -B` with the target sysroot and
  explicit target CC/CXX (`loongarch64-linux-gnu-gcc` / `g++`).
- T91 temp admin: host + T69 target + T83 + T86 + T88 + prior T91 debs.
- T91 used isolated workspace staging for headers/libraries, host-native tool wrappers,
  and fresh source extraction; the canonical target sysroot/shlibs were read-only.
- T69–T90 outputs were not modified; T91 writes are under `t91-*` and
  `data/processed/m3-t91-*` paths. No candidate adoption or repository/rootfs/ISO changes.
- Normal build profiles used: `nocheck,nodoc` for leaf packages; e2fsprogs additionally
  used `pkg.e2fsprogs.no-fuse2fs`; krb5 additionally used `stage1` to skip
  `libldap2-dev` and `libsasl2-dev`. These are source-supported profiles, not `-d`.

## 2. What was built

All builds are target (`-B`), Architecture: loong64. Full deb SHA256 values are in
`reports/work/t91-chain-debs-manifest.tsv` (42 rows).

| source | version | source profile(s) | check_rc | mode_check_rc | build_rc | debs | ELF | status |
|---|---|---:|---:|---:|---:|---:|---:|---|
| keyutils | 1.6.3-3build1 | `nocheck,nodoc` | 0 | 0 | 0 | 3 | 4 | SUCCESS |
| libverto | 0.3.1-1.2ubuntu3 | `nocheck,nodoc` | 0 | 0 | 0 | 4 | 3 | SUCCESS |
| docbook-to-man | 1:2.0.0-46 | `nocheck,nodoc` | 0 | 0 | 0 | 1 | 1 | SUCCESS |
| e2fsprogs | 1.47.0-2.4~exp1ubuntu4.1 | `nocheck,nodoc,pkg.e2fsprogs.no-fuse2fs` | 0 | 0 | 0 | 9 | 22 | SUCCESS |
| krb5 | 1.20.1-6ubuntu2.13 | `nocheck,nodoc,stage1` | 1 | 0 | 0 | 21 | 43 | SUCCESS |
| libtirpc | 1.3.4+ds-1.1build1 | `nocheck,nodoc` | 0 | 0 | 0 | 2 | 1 | SUCCESS |
| libnsl | 1.3.0-3build3 | `nocheck,nodoc` | 0 | 0 | 0 | 2 | 1 | SUCCESS |

`check_rc=1` for krb5 is the **full** check against Build-Depends-Indep documentation
tools (`doxygen`, `doxygen-latex`, `python3-cheetah`, `python3-lxml`, `python3-sphinx`,
`tex-gyre`); the arch-only `-B` check with `nocheck,nodoc,stage1` is `rc=0`, and the build
succeeded. No full krb5 doc build is claimed. e2fsprogs' unprofiled full check fails only
on `libfuse-dev`; the profile-gated arch build succeeded.

Key target packages now present (SHA256 from the manifest):

| package | version | SHA256 |
|---|---|---|
| libkeyutils-dev | 1.6.3-3build1 | `49474f4802c4342ba674cb0bdf8274323138b9da0aa590c75120d26a227fc51f` |
| libverto-dev | 0.3.1-1.2ubuntu3 | `cc3c4707e85659fcb8798fb6cfa31b191e1199ed4d12d3e7615774c7853316a0` |
| comerr-dev | 2.1-1.47.0-2.4~exp1ubuntu4.1 | `631b956961a71d5682681a9ff5cc163efc3df2c239337cf9821e4025c86f190b` |
| ss-dev | 2.0-1.47.0-2.4~exp1ubuntu4.1 | `da72890600eb33ae4e740a8afd5f5b7a417aca4e7be618cd1102e751f4ae1248` |
| docbook-to-man | 1:2.0.0-46 | `d47e70377f279ce50f1cab543c8061dfa0a2c0ad2fe6717ebf347cb7a500f2b7` |
| libkrb5-dev | 1.20.1-6ubuntu2.13 | `1cfe64a89a27b9998c7202a8ed0b3e14e30484d364b6b83f39fb73f2a50ed3d6` |
| libtirpc-dev | 1.3.4+ds-1.1build1 | `19f97e3acc842d0c61eafbc44ac0b6e8295bb2138483673a435fce1f71a85a3a` |
| libnsl-dev | 1.3.0-3build3 | `2247c50cb46becbdec31c7ce72f0ecdb714641eaa429c5c54693ef2161737c4f` |

The chain order actually exercised was:
`keyutils/libverto/e2fsprogs -> krb5 (stage1) -> libtirpc -> libnsl`.
`docbook-to-man` is a common krb5 Build-Depends tool; it was built as a target package for
the admin check and separately as a host-native tool for the krb5 build step.

## 3. Host tooling and cross-build fixes

T91 did not install any host package. All helper artifacts are isolated in
`data/processed/m3-t91-host-tools/` and recorded in `reports/work/t91-host-tools.tsv`.

- **T91 staging overlay:** extracted successful T91 debs into
  `data/processed/m3-t91-staging`; the builder added its include/library dirs ahead of the
  read-only target sysroot. This was required for com_err, ss, keyutils, libverto, and
  libtirpc headers and for `dpkg-shlibdeps` resolution.
- **T91 pkg-config wrapper:** `t91-pkg-config` searches staging and target `.pc` files
  with `PKG_CONFIG_SYSROOT_DIR=/`; it was needed for `libverto.pc` and libtirpc metadata.
- **Host `docbook-to-man`:** built from the same official source (host `-B` build; package
  SHA `b047de0e...`), wrapped to use the staged `instant`/DTD. The official noble
  `docbook_4.5-10_all.deb` DTD helper (`SHA256 52e8d483...`) was extracted from the
  verified universe Packages index; no host install. `onsgmls` was preinstalled on the
  host. `sgml-data` was not staged, so `onsgmls` printed non-fatal ISO-entity warnings
  while generating the krb5 manpage; the build still completed with `build_rc=0`.
- **Host `mk_cmds`:** target `ss-dev` provides a shell script at `/usr/bin/mk_cmds`; a
  workspace wrapper supplied `_SS_DIR_OVERRIDE` to the staged templates so krb5's build
  could invoke it. The host already provided `compile_et`; it was not modified.
- **Shlib resolution:** generated `reports/work/t91-shlibs.local` from T91 package control
  `shlibs` files and added `dpkg-shlibdeps`/`dh_shlibdeps` wrappers that include the
  staging libdir. This allowed krb5 packaging to resolve `libcom_err.so.2` and
  `libss.so.2` without writing to the canonical shlibs.

Preserved failed attempts (not counted as successes):
`t91-builddeps-e2fsprogs-failed-pkgconfig-prefix.log`,
`t91-builddeps-krb5-failed-no-staging.log`,
`t91-builddeps-krb5-failed-cross-ctor.log`,
`t91-builddeps-krb5-failed-verto-pkgconfig.log`,
`t91-builddeps-krb5-failed-host-mk-cmds.log`,
`t91-builddeps-krb5-failed-shlibdeps-missing-staging.log`,
`t91-builddeps-libnsl-failed-missing-tirpc-include.log`.
The successful e2fsprogs retry used a plain target pkg-config setup (no sysroot prefix)
and the `pkg.e2fsprogs.no-fuse2fs` profile. The successful krb5 retry additionally set
the cross-compile cache values `krb5_cv_attr_constructor_destructor=yes,yes`,
`ac_cv_func_regcomp=yes`, and `ac_cv_printf_positional=yes`. The final libnsl retry added
the staged `usr/include/tirpc` include directory.

## 4. Source provenance

Full URLs, dsc SHA256s, release index verification, and combined source rows are in
`reports/work/t91-chain-source-provenance.tsv`;
source files are listed in `reports/work/t91-source-files.tsv`.

T69 target status and the actual T86/T88 build outputs were inspected directly; T91's
missing-dependency messages come from `dpkg-checkbuilddeps` against that merged temp
admin, not from an assumed list. T86 supplied the krb5/openldap source trees and built
deps; T88 supplied the libtirpc/libnsl source trees and built deps. T91 built krb5,
libtirpc, and libnsl from those sources; openldap was not built.

| source | version | pocket | dsc SHA256 (prefix) | dsc GPG | files |
|---|---|---|---|---:|---|
| keyutils | 1.6.3-3build1 | noble/main | `d81679165d93...` | rc 0 (signing key expired; valid signature) | 3/3 verified |
| libverto | 0.3.1-1.2ubuntu3 | noble/main | `296829c3b61a...` | rc 0 | 3/3 verified |
| docbook-to-man | 1:2.0.0-46 | noble/universe | `258509477da...` | rc 0 | 3/3 verified |
| e2fsprogs | 1.47.0-2.4~exp1ubuntu4.1 | noble-updates/main | `215fe7b95c24...` | rc 2 (no public key in keyring) | 4/4 verified |
| krb5 | 1.20.1-6ubuntu2.13 | noble-updates/main | `b931304a325d...` | rc 2 (no public key in keyring) | 3/3 verified |
| libtirpc | 1.3.4+ds-1.1build1 | noble/main | `454da7bf0822...` | rc 0 | 3/3 verified |
| libnsl | 1.3.0-3build3 | noble/main | `d07665841427...` | rc 0 | 3/3 verified |

- T91 fetched/verified keyutils, libverto, docbook-to-man, and e2fsprogs from the signed
  `noble` / `noble-updates` source indexes; release checks for
  `noble`, `noble-updates`, and `noble-security` returned `gpgv_rc=0`.
- krb5 and libtirpc/libnsl were reused from the already verified T86 and T88 source
  trees (rows included in the combined provenance TSV); all source files are SHA-verified.
- The e2fsprogs and krb5 dsc signatures have no public key in the installed Debian
  keyring (`rc=2`) and are **not** claimed as verified signatures; all indexed source
  files were SHA256-verified. The keyutils signing key was reported expired, but its
  signature check returned `rc=0`. e2fsprogs was fetched at
  `1.47.0-2.4~exp1ubuntu4.1`, matching the T69 source dsc.

## 5. Downstream preflights and blockers

From `reports/work/t91-downstream-preflight.log` (temp admin: host + T69 target + T83 +
T86 + T88 + T89 sqlite3 + T91 successful debs; no build):

- **libnsl:** full `rc=0`, arch-only `-B` `rc=0` — satisfied after `libtirpc-dev`.
- **gnupg2:** full `rc=1`; arch-only `-B` `rc=1` — missing
  `libldap2-dev` and `libusb-1.0-0-dev`. The full check additionally reports the mingw
  cross build-dependencies (`binutils-multiarch`, `libassuan-mingw-w64-dev`,
  `libgcrypt-mingw-w64-dev`, `libgpg-error-mingw-w64-dev`,
  `libksba-mingw-w64-dev`, `libnpth-mingw-w64-dev`, `libz-mingw-w64-dev`,
  `mingw-w64`). `gpgrt-tools`/`libsqlite3-dev` are now satisfied in this admin.
- **openldap / libldap2-dev:** not built. Both full and arch-only checks report
  `dh-apparmor`, `heimdal-multidev (>= 7.4.0.dfsg.1-1~)`, `libcrack2-dev`,
  `libltdl-dev`, `libperl-dev (>= 5.8.0)`, `libsasl2-dev`, `libwrap0-dev`,
  `unixodbc-dev`.
- `libsasl2-dev` was not built; krb5 used the `stage1` profile and therefore omits the
  LDAP/SASL features. A later full krb5 build would need both openldap and cyrus-sasl2.

**T69 impact:** T69 blocked candidates remain 28/81; T91 built no T69 candidate. The only
T69 audit rows naming T91-built packages are audit and curl (both list libkrb5-dev);
those sources retain other missing dependencies. gnupg2 remains blocked as reported
above (libldap2-dev and libusb-1.0-0-dev). T91 therefore changes no T69 clean-candidate
or T62 match counts; the cumulative counters remain clean candidates 52/81, T62 matches
65/140, and T69 arch-only blocked 28/81.

**R46 / python3.12:** T90's R46 note listed `libbluetooth-dev`, `libnsl-dev`, and
`systemtap-sdt-dev`. T91 now supplies `libnsl-dev`; the remaining named packages are
`libbluetooth-dev` and `systemtap-sdt-dev` (full adds `python3-sphinx` and
`python3-docs-theme`). T91 did not rerun a python3.12 preflight or any downstream clean
build. libcap-ng remains blocked by missing `python3-config`/target python3.12 as before.

## 6. Artifacts

- Report: `reports/work/m3-libnsl-chain-report.md`
- Commands: `reports/work/t91-commands.txt`
- Source manifests: `reports/work/t91-source-manifest.tsv`,
  `reports/work/t91-source-files.tsv`, `reports/work/t91-release-verification.tsv`,
  `reports/work/t91-chain-source-provenance.tsv`
- Build logs/status: `reports/work/t91-builddeps-*.log` (including preserved failed
  attempts), `data/processed/m3-t91-builddeps/<source>/t91-build-status.txt`
- Deb/ELF audit: `reports/work/t91-chain-debs-manifest.tsv`,
  `reports/work/t91-chain-builds-results.tsv`, `reports/work/t91-chain-summary.json`
- Downstream checks: `reports/work/t91-downstream-preflight.log`
- Host tooling: `reports/work/t91-host-tools.tsv`,
  `reports/work/t91-host-docbook-build.log`,
  `reports/work/t91-host-docbook-extract.log`, `reports/work/t91-shlibs.local`
- Scripts: `scripts/test/m3-fetch-t91-chain.py`,
  `scripts/test/m3-builddeps-t91.sh`, `scripts/test/m3-verify-t91-chain.py`,
  `scripts/test/m3-check-t91-downstream.py`
- Outputs: `data/processed/m3-t91-builddeps/` (42 target debs),
  `data/processed/m3-t91-staging/`, `data/processed/m3-t91-host-tools/`,
  `data/raw/t91-sources/`, `data/raw/t91-bins/`

## 7. Next steps

1. **openldap/libldap2-dev:** satisfy its eight arch-only Build-Depends
   (`dh-apparmor`, `heimdal-multidev`, `libcrack2-dev`, `libltdl-dev`, `libperl-dev`,
   `libsasl2-dev`, `libwrap0-dev`, `unixodbc-dev`), then build openldap and rebuild
   krb5 without `stage1` if LDAP-enabled libkrb5 is needed.
2. **gnupg2:** build `libusb-1.0-0-dev` and libldap2-dev, then rerun the gnupg2
   preflight. `libsqlite3-dev` is already supplied by T89.
3. **python3.12 R46:** build `libbluetooth-dev` and `systemtap-sdt-dev`; then preflight
   python3.12 again. Do not run a downstream clean build until those pass.
4. T69's 28 arch-only blocked candidates and libcap-ng's Python3.12 blocker remain open;
   no full M3 claim. Host/test attempt4 remains pending.
