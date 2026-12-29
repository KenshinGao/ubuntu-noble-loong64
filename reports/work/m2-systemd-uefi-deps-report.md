# M2 T53 — UEFI/full systemd missing target dependencies (loong64 cross build)

Date: 2026-12-27 (work window ~21:13–22:06 +08:00)
Owner: `m2-deps-build` (subagent). Lead integrates/commits; **no git mutations were made by this task.**
Workspace: `/data/dsh/ubuntu-loongarch64`
Scope: build missing target **dev** dependencies for the full/UEFI systemd build (and their local
dependency closure) from Ubuntu noble sources using the W3 cross flow; stage only the needed
headers/libraries in `data/processed/w3-build/target-sysroot`; record `DEBIAN/shlibs` mappings.
Not in scope / not attempted: the full systemd UEFI build itself, `systemd-container`
(`libnss-mymachines`), T49/T52/T55/T57 rootfs/initramfs, apt/chrony artifacts.

## Result at a glance

| Requested item | Before | After |
|---|---|---|
| `libapparmor-dev` | missing | **available** — apparmor 4.0.1really4.0.1-0ubuntu0.24.04.9 (library-only build) |
| `libiptc-dev` | missing | **available** — iptables 1.8.10-3ubuntu2 (+ `libip4tc-dev`, `libip6tc-dev`, `libxtables-dev`) |
| `libcryptsetup-dev` | missing | **available** — cryptsetup 2.7.0-1ubuntu4.2 (built via lvm2 + argon2/json-c/popt/libssh) |
| `libcurl4-openssl-dev` | missing | **available** — curl 8.5.0-2ubuntu10.17 (minimal feature set, see deviations) |
| `libmicrohttpd-dev` | missing | **available** — libmicrohttpd 1.0.0-2.1ubuntu2 |
| `libdw-dev` | missing | **available** — elfutils 0.190-1.1ubuntu0.2 (+ `libelf-dev`, `libasm-dev`) |
| `libpolkit-gobject-1-dev` | missing | **STILL MISSING** — see Remaining/blockers (glib2.0 → gobject-introspection → duktape → policykit-1 chain not built) |
| `libtss2-dev` | missing | **available** — tpm2-tss 4.0.1-7.1ubuntu5.1 (all 15 runtime/dev debs staged) |
| `libfido2-dev` | missing | **available** — libfido2 1.14.0-1build3 (built with workspace mandoc) |
| `libqrencode-dev` | missing | **available** — qrencode 4.1.1-1build2 (original rules, no patch) |
| `python3-pyelftools` (workspace/host) | missing | **built** — python-pyelftools 0.30-1 (`all` deb); staged at `data/processed/w3-build/python-pyelftools/root/`, **not** in target sysroot; use `PYTHONPATH=$PWD/data/processed/w3-build/python-pyelftools/root/usr/lib/python3/dist-packages` |
| `libnss-mymachines` / `systemd-container` | missing | **not built** — full non-stage1 systemd build by systemd-eng; see Remaining |

Helper packages built/needed along the way (now staged in target sysroot): `libnfnetlink-dev`,
`libnftnl-dev`, `libnetfilter-conntrack-dev`, `libip4tc-dev`, `libip6tc-dev`, `libxtables-dev`,
`libelf-dev`, `libasm-dev`, `libpng-dev`, `libcbor-dev`, `libargon2-dev`, `libpopt-dev`,
`libtpms-dev`, `libjson-c-dev`, `libssh-dev`, `libdevmapper-dev`, `liblvm2-dev`, `libaio-dev`,
`libcmocka-dev`, plus `systemd-dev` (all-arch build metadata, 255.4-1ubuntu8.19).

## Artifacts and provenance

- Built `.deb` manifest (90 debs, package/version/arch/SHA256/Depends/shlibs + `in_target_sysroot`):
  [`reports/work/m2-uefi-deps-artifacts.tsv`](m2-uefi-deps-artifacts.tsv)
  - 70 of the 90 built debs were staged in the sysroot; plus 1 existing external all-arch deb
    (`systemd-dev`) = **71 packages staged**.
  - 20 built debs intentionally not staged (runtime binaries / alternate variants / duplicate libmnl /
    python all-deb / conflicting `libssh-gcrypt-dev` / docs): `argon2`, `curl`, `libcurl3t64-gnutls`,
    `libcurl4-gnutls-dev`, `libssh-gcrypt-dev`, `cryptsetup`, `cryptsetup-bin`, `cryptsetup-ssh`,
    `cryptsetup-suspend`, `elfutils` (binaries), `iptables`, `libmnl0`, `libmnl-dev`, `libpng-tools`,
    `fido2-tools`, `dmeventd`, `dmsetup`, `lvm2`, `python3-pyelftools`, `qrencode` (binary).
- Source versions + SHA256s of all `.dsc` and source/debian tarballs (24 sources):
  [`reports/work/m2-uefi-deps-sources.tsv`](m2-uefi-deps-sources.tsv)
- Fetch log: [`reports/work/m2-uefi-deps-fetch.log`](m2-uefi-deps-fetch.log)
- Sysroot additions log: [`reports/work/m2-uefi-deps-sysroot-additions.log`](m2-uefi-deps-sysroot-additions.log)
- Build logs: `reports/work/w3-extra-<pkg>*.log` (gitignored, listed per package below; every
  successful log ends with `===== EXIT <pkg> rc=0 =====`).
- Source trees/artifacts: `data/processed/w3-build/<source>/` for all 24 sources; outputs in
  each source dir; logs in `reports/work/`.

Sources fetched this task: `elfutils, libmnl, libnfnetlink, libnftnl, libnetfilter-conntrack,
iptables, libmicrohttpd, libpng1.6, qrencode, python-pyelftools` (first batch), and
`curl, cryptsetup, glib2.0, policykit-1, tpm2-tss, libfido2, libcbor, argon2, json-c, popt,
libssh, libtpms, libaio, cmocka` (second wave, plus `lvm2` fetched manually). `glib2.0` and
`policykit-1` sources are fetched but **unbuilt**. Failed fetch attempts under wrong names left
empty dirs `data/raw/w3/polkit/` and `data/raw/w3/libargon2/` (no content; successful sources are
`policykit-1/` and `argon2/`).

## Build method (W3 cross flow)

Standard invocation:

```sh
W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/w3-extra-<pkg>.log W3_JOBS=3 \
  scripts/bootstrap/build-w3-simple.sh <source>:<version>
```

`W3_ARCH_ONLY=1` maps to `dpkg-buildpackage -B` (arch-only; doc/udeb indep outputs skipped where
possible). Defaults from the script: `DEB_BUILD_PROFILES="nocheck nodoc"`,
`DEB_BUILD_OPTIONS="nocheck nodoc"`, `TARGET_SYSROOT` + target include/lib flags, cross
`PATH`, `QEMU_LD_PREFIX`. Three packages needed direct `dpkg-buildpackage -a loong64 -d -B -uc -us -j3`
invocations because of the known sysroot-header `-isystem` issue (libfido2, lvm2, cryptsetup);
details per package. `add-w3-sysroot-debs.sh` was extended (see deltas) only to allow arch-all
build-metadata packages under `W3_SYSROOT_ALLOW_ALL=1`.

## Per-package results

All package versions below are the exact binary versions in the `.deb` filenames; source versions
are in the source TSV. Logs in `reports/work/`.

1. **libmnl 1.0.5-2build1** — `w3-extra-libmnl.log`, rc=0. Rebuilt (`W3_ARCH_ONLY=1`) even though
   the same version was already built/staged by the earlier `m2-chrony-runtime` task. Debs
   `libmnl0`, `libmnl-dev`. **Sysroot helper refused both (10 conflicts) — expected, already
   present; no overwrite, no new shlibs entry** (existing `libmnl 0 libmnl0 (>= 1.0.5)` untouched).
   Duplicate output in `data/processed/w3-build/libmnl/`; harmless but avoid reusing.
2. **libnfnetlink 1.0.2-2build1** — `w3-extra-libnfnetlink.log`, rc=0. `libnfnetlink0`,
   `libnfnetlink-dev`; 2 pkgs/11 files staged; shlibs `libnfnetlink 0 libnfnetlink0 (>= 1.0.2)`.
3. **libnftnl 1.2.6-2build1** — `w3-extra-libnftnl.log`, rc=0. `libnftnl11`, `libnftnl-dev`;
   2/22 staged; `libnftnl 11 libnftnl11 (>= 1.2.6)`.
4. **libnetfilter-conntrack 1.0.9-6build1** — `w3-extra-libnetfilter-conntrack.log` failed at
   `dh_shlibdeps` because `libnetfilter_conntrack` shlibs mapping was not yet in
   `target-shlibs.local`. Appended the actual mapping, retried with `W3_NC=1`:
   `w3-extra-libnetfilter-conntrack-retry.log` rc=0. `libnetfilter-conntrack3`,
   `libnetfilter-conntrack-dev`; 2/18 staged; `libnetfilter_conntrack 3 libnetfilter-conntrack3 (>= 1.0.9)`.
5. **iptables 1.8.10-3ubuntu2** — first `w3-extra-iptables.log` failed at `dh_shlibdeps`
   (missing conntrack mapping); after appending entries, `W3_NC=1` retry
   `w3-extra-iptables-retry.log` rc=0. 8 debs: `iptables`, `libip4tc2`, `libip4tc-dev`,
   `libip6tc2`, `libip6tc-dev`, `libiptc-dev`, `libxtables12`, `libxtables-dev`. Staged 7 pkgs
   (not `iptables` binary), 41 files; shlibs `libip4tc 2 …`, `libip6tc 2 …`, `libxtables 12 …`.
6. **elfutils 0.190-1.1ubuntu0.2** — first `w3-extra-elfutils.log` failed compiling native
   `i386_initreg.c`: `DEB_CPPFLAGS_APPEND` target `-I` made the *native* gcc see the target
   `<sys/user.h>` (no `rax/rip`). Added
   [`patches/elfutils/0001-bootstrap-native-phase-no-target-flags.patch`](../../patches/elfutils/0001-bootstrap-native-phase-no-target-flags.patch)
   wrapping the native pre-build `./configure`/`$(MAKE)` with
   `env -u CPPFLAGS -u CFLAGS -u CXXFLAGS -u LDFLAGS`, and built with
   `DEB_BUILD_PROFILES="nocheck nodoc pkg.elfutils.nodebuginfod"`:
   `w3-extra-elfutils-retry.log`, rc=0. 7 debs; 6 staged (`libdw1t64`, `libdw-dev`, `libelf1t64`,
   `libelf-dev`, `libasm1t64`, `libasm-dev`; 54 files); shlibs `libdw 1`, `libelf 1`, `libasm 1`.
   Executable packages (`elfutils`) not staged.
7. **libmicrohttpd 1.0.0-2.1ubuntu2** — `w3-extra-libmicrohttpd.log`, rc=0. `libmicrohttpd12t64`,
   `libmicrohttpd-dev`; 2/15 staged; `libmicrohttpd 12 libmicrohttpd12t64 (>= 1.0.0)`.
8. **libpng1.6 1.6.43-5ubuntu0.7** — `w3-extra-libpng1.6.log` rc=0; `libpng16-16t64`,
   `libpng-dev`, `libpng-tools`. Initial staging 2/26 files. During audit a dangling symlink
   `libpng-config.1.gz -> libpng16-config.1.gz` was found: `dh_installman` skips when the `nodoc`
   profile/option is active (`nodoc` is in the script defaults), while `dh_link` still created
   the link. Rebuilt clean with `DEB_BUILD_PROFILES=nocheck DEB_BUILD_OPTIONS=nocheck`
   (`w3-extra-libpng1.6-nonodoc.log`, rc=0; prior reproductions `-retry.log`). New debs have the
   manpage (and docs); previously staged 26 files verified byte-identical; appended **only** the
   missing `usr/share/man/man1/libpng16-config.1.gz` (append-only, logged as a repair addendum;
   new deb SHA256s recorded there). Final `libpng-dev` deb contains 8 extra doc/example files not
   staged in sysroot. Shlibs `libpng16 16 libpng16-16t64 (>= 1.6.2)`.
9. **qrencode 4.1.1-1build2** — attempted rule patch removing `--with-tests`
   (`w3-extra-qrencode.log`) failed `dpkg-gensymbols` (29 symbols disappeared because
   `STATIC_IN_RELEASE` differs without tests) → patch removed. Fake workspace `sdl2.pc` stub
   (`w3-extra-qrencode-retry.log`) produced `HAVE_SDL=1` and missing `SDL.h` compile failure →
   stub removed. Final clean build with **unmodified rules, no stub**
   (`w3-extra-qrencode-retry2.log`, rc=0): `HAVE_SDL 0`, `WITH_TESTS 1`, debs `libqrencode4`,
   `libqrencode-dev`, `qrencode`. Staged 2/9; `libqrencode 4 libqrencode4 (>= 4.1.1)`. No qrencode
   patch remains.
10. **apparmor 4.0.1really4.0.1-0ubuntu0.24.04.9** — full source needs unavailable deps
    (`apache2-dev`, `swig`, `python3-all-dev`, `libpam-dev`, `dh-apache2`, host
    `autoconf-archive`). Created
    [`patches/apparmor/0001-bootstrap-library-only.patch`](../../patches/apparmor/0001-bootstrap-library-only.patch):
    control trimmed to source + `libapparmor1` + `libapparmor-dev`; minimal rules building only
    `libraries/libapparmor` via `autogen.sh`/`dh_auto_configure`. Built with
    `ACLOCAL_PATH=$PWD/data/processed/w3-build/apparmor/tools/autoconf-archive/usr/share/aclocal`:
    `w3-extra-apparmor.log`, rc=0. `libapparmor1`, `libapparmor-dev`; 2/12 staged; shlibs
    `libapparmor 1 libapparmor1 (>= 4.0.1really4.0.1)`. Workspace tool: extracted
    `autoconf-archive_20220903-3_all.deb` (SHA256
    `36b178ef82b4a7fe8c4b7c4992b569b6f61454f2d1ec7b17f28d2570174a95b7`) to
    `data/processed/w3-build/apparmor/tools/autoconf-archive/`.
11. **python-pyelftools 0.30-1** — first `w3-extra-python-pyelftools.log` failed pybuild install:
    `ModuleNotFoundError: No module named '_sysconfigdata__loongarch64-linux-gnu'`. Retried with
    host-provided `_PYTHON_SYSCONFIGDATA_NAME=_sysconfigdata__x86_64-linux-gnu`
    (`w3-extra-python-pyelftools-retry.log`, rc=0; pure-Python `Architecture: all`).
    `python3-pyelftools_0.30-1_all.deb`; extracted to
    `data/processed/w3-build/python-pyelftools/root/`; verified
    `PYTHONPATH=.../root/usr/lib/python3/dist-packages python3 -c 'import elftools'` works
    (version 0.30). Not added to cross sysroot (all-arch Python package; systemd-eng should set
    `PYTHONPATH` or extract at build time).
12. **libcbor 0.10.2-1.2ubuntu2** — `w3-extra-libcbor.log`, rc=0. `libcbor0.10`, `libcbor-dev`;
    2/26 staged; `libcbor 0.10 libcbor0.10 (>= 0.10.2)`.
13. **argon2 0~20190702+dfsg-4build1** — `w3-extra-argon2.log`, rc=0. `argon2`, `libargon2-1`,
    `libargon2-dev`; 2 staged; `libargon2 1 libargon2-1 (>= 0~20190702+dfsg)`.
14. **popt 1.19+dfsg-1ubuntu0.1** — `w3-extra-popt.log`, rc=0. `libpopt0`, `libpopt-dev`;
    2 staged; `libpopt 0 libpopt0 (>= 1.19+dfsg)`.
15. **libtpms 0.9.3-0ubuntu4.24.04.1** — `w3-extra-libtpms.log`, rc=0. `libtpms0`,
    `libtpms-dev`; 2 staged; `libtpms 0 libtpms0 (>= 0.9.3)`.
16. **json-c 0.17-1build1** — host lacks doxygen; patch
    [`patches/json-c/0001-bootstrap-skip-doxygen-doc-build.patch`](../../patches/json-c/0001-bootstrap-skip-doxygen-doc-build.patch)
    removes `cd build && $(MAKE) doc` from `override_dh_auto_build`. `w3-extra-json-c.log`,
    rc=0. `libjson-c5`, `libjson-c-dev`; 2/19 staged; `libjson-c 5 libjson-c5 (>= 0.17)`.
17. **libssh 0.10.6-2ubuntu0.6** — host lacks `libkrb5-dev`.
    - Patch [`patches/libssh/0001-bootstrap-disable-gssapi-no-krb5-dev.patch`](../../patches/libssh/0001-bootstrap-disable-gssapi-no-krb5-dev.patch)
      sets CMake `-DWITH_GSSAPI=OFF` and removes the two GSSAPI symbols
      (`ssh_gssapi_get_creds`, `ssh_gssapi_set_creds`) from both
      `debian/libssh-4.symbols` and `debian/libssh-gcrypt-4.symbols`.
    - `w3-extra-libssh.log` failed CMake `Could NOT find ZLIB` (CMake depth-first find_library
      doesn't see target sysroot) → retried with
      `CMAKE_LIBRARY_PATH=$S/usr/lib/loongarch64-linux-gnu` and
      `CMAKE_INCLUDE_PATH=$S/usr/include:$S/usr/include/loongarch64-linux-gnu`
      (`w3-extra-libssh-retry.log`) → failed `dpkg-gensymbols` on the removed GSSAPI symbols →
      symbols patched, `W3_NC=1` retry `w3-extra-libssh-retry2.log` rc=0.
    - 4 debs: `libssh-4`, `libssh-dev`, `libssh-gcrypt-4`, `libssh-gcrypt-dev`. Staged
      `libssh-4`, `libssh-dev`, `libssh-gcrypt-4` (5 pkgs in that batch incl. json-c dev/runtime).
      `libssh-gcrypt-dev` was **refused (14 conflicts)** because Debian's `libssh-dev` and
      `libssh-gcrypt-dev` `Conflicts:` each other (same headers); not needed (curl/cryptsetup use
      `libssh-dev`). Shlibs entries added for `libssh 4` and `libssh-gcrypt 4`.
18. **libfido2 1.14.0-1build3** — host lacks `mandoc`; extracted workspace tool
    `mandoc_1.14.6-1_amd64.deb` (Ubuntu universe `pool/universe/m/mdocml/`, SHA256
    `16ccf2f2bf71c27daa16fdb2755a5972e1a7080ce5112940e860cd4bdec4dbb6`) to
    `data/processed/w3-build/libfido2/tools/root/`; `mandoc -V` verified working (only glibc/zlib).
    - `w3-extra-libfido2.log` failed: debhelper hardcodes
      `/usr/bin/loongarch64-linux-gnu-pkg-config` for `-a loong64`, which does not exist; CMake
      `FindPkgConfig` then failed zlib. Patch
      [`patches/libfido2/0001-bootstrap-cmake-cross-pkgconfig.patch`](../../patches/libfido2/0001-bootstrap-cmake-cross-pkgconfig.patch)
      adds `-DPKG_CONFIG_EXECUTABLE=$(shell command -v loongarch64-linux-gnu-pkg-config)` to
      `debian/rules`. Retry `w3-extra-libfido2-retry.log` (with mandoc on `PATH`) configured but
      failed compiling due to target sysroot headers passed via `-I` plus `-Werror/-pedantic`
      (glibc warnings). Rebuilt directly with `DEB_CPPFLAGS_APPEND="-isystem $S/usr/include
      -isystem $S/usr/include/loongarch64-linux-gnu"` and mandoc on `PATH`:
      `w3-extra-libfido2-retry2.log` rc=0.
    - `libfido2-1`, `libfido2-dev`, `fido2-tools`; staged 2/19 (`libfido2-1`, `libfido2-dev`);
      shlibs `libfido2 1 libfido2-1 (>= 1.14.0)`.
19. **curl 8.5.0-2ubuntu10.17** — host lacks many optional dev libs (krb5, ldap, nghttp2, psl,
    brotli, rtmp, ssh2), so used a minimal-feature bootstrap build:
    [`patches/curl/0001-bootstrap-minimal-openssl-only-deps.patch`](../../patches/curl/0001-bootstrap-minimal-openssl-only-deps.patch):
    - `CONFIGURE_ARGS`: `--without-gssapi --without-nghttp2 --without-ldap --without-brotli
      --without-libpsl --without-librtmp --without-libssh --without-libssh2` (keeps OpenSSL, zlib,
      zstd, idn2; `--with-lber-lib=lber` left but LDAP off).
    - `debian/curl.install`: removed `<!cross> usr/share/zsh/*` because the installed
      `dh-exec` 0.29 does not implement `<!cross>` filtering and cross builds cannot generate
      zsh completion (`curl.install` still runs its shebang; line only).
    - Logs: `w3-extra-curl.log` failed `dh_install` missing zsh files; `w3-extra-curl-retry.log`
      succeeded with `DEB_BUILD_PROFILES="pkg.curl.openssl-only nocheck nodoc"` but left empty
      GnuTLS debs (Ubuntu control has no Build-Profiles gating for them); `w3-extra-curl-retry2.log`
      failed because `W3_NC=1` skipped configuring build-gnutls; final clean build without profile
      `w3-extra-curl-retry3.log` rc=0 builds both variants properly.
    - Debs: `curl`, `libcurl4t64`, `libcurl4-openssl-dev`, `libcurl3t64-gnutls`,
      `libcurl4-gnutls-dev`. Staged `libcurl4t64` + `libcurl4-openssl-dev` (2/26); GnuTLS dev not
      staged (conflicts with OpenSSL dev); runtime gnutls not staged. Shlibs `libcurl 4
      libcurl4t64 (>= 8.5.0)`, `libcurl-gnutls 4 libcurl3t64-gnutls (>= 8.5.0)`.
20. **cmocka 1.1.7-3** — `w3-extra-cmocka.log`, rc=0. Built only because tpm2-tss's
    `--enable-unit` is required for its exported-symbol ABI (see #21). `libcmocka0`,
    `libcmocka-dev`; 2/17 staged; `libcmocka 0 libcmocka0 (>= 1.1.7)`.
21. **tpm2-tss 4.0.1-7.1ubuntu5.1** —
    [`patches/tpm2-tss/0001-bootstrap-nodoc-no-xsltproc.patch`](../../patches/tpm2-tss/0001-bootstrap-nodoc-no-xsltproc.patch):
    removes `--enable-doxygen-doc` (host lacks doxygen) and removes the xsltproc manpage
    prerequisites from `override_dh_auto_build` (host lacks xsltproc/docbook-xsl; those manpages
    are not installed by the built arch packages).
    - `w3-extra-tpm2-tss.log` failed `configure`: `--enable-unit` requires cmocka → built/staged
      cmocka (#20).
    - `w3-extra-tpm2-tss-retry.log` (first build with `--enable-unit` removed) compiled but
      failed `dpkg-gensymbols` for `libtss2-tcti-cmd0t64` and `libtss2-tcti-spi-helper0t64`: upstream
      Makefile applies its `--version-script` only when `!UNIT`, and Ubuntu's symbols files list
      the internal symbols exported in UNIT builds. Restored `--enable-unit` (keeping doxygen/manpage
      removals) in the patch; clean rebuild `w3-extra-tpm2-tss-retry2.log` rc=0.
    - 15 debs; **all staged** (15 pkgs/121 files): `libtss2-dev`, `libtss2-esys-3.0.2-0t64`,
      `libtss2-fapi1t64`, `libtss2-mu-4.0.1-0t64`, `libtss2-policy0t64`, `libtss2-rc0t64`,
      `libtss2-sys1t64`, `libtss2-tcti-cmd0t64`, `libtss2-tcti-device0t64`, `libtss2-tctildr0t64`,
      `libtss2-tcti-libtpms0t64`, `libtss2-tcti-mssim0t64`, `libtss2-tcti-pcap0t64`,
      `libtss2-tcti-spi-helper0t64`, `libtss2-tcti-swtpm0t64`. (`libtss2-doc` not built.)
    - Shlibs: 15 entries `libtss2-esys/fapi/mu/policy/rc/sys/tcti-*` appended from actual
      `DEBIAN/shlibs`. Runtime deps include `tpm-udev` (all-arch runtime pkg, not built/staged) and
      `libcurl4-openssl-dev`/`libjson-c-dev`/`libssl-dev`/`libtpms-dev` (all present in sysroot
      except tpm-udev, which is not a build dep of the packages we need).
22. **libaio 0.3.113-6build1.1** — `w3-extra-libaio.log`, rc=0. `libaio1t64`, `libaio-dev`;
    2/9 staged; `libaio 1t64 libaio1t64 (>= 0.3.113)`.
23. **lvm2 2.03.16-3ubuntu3.2** — needed for `libdevmapper-dev`.
    - Fetch: the fetch script derives the dsc from the *binary* version; libdevmapper's binary
      version is `2:1.02.185-3ubuntu3.2`, which has no source dsc. Fetched `lvm2` manually with
      explicit source version `lvm2:2.03.16-3ubuntu3.2` (recorded in fetch log).
    - Host has `/usr/sbin/thin_check|thin_dump|thin_repair`; `libaio-dev` built (#22);
      `systemd-dev` all-arch metadata staged (see deltas) for `--enable-notify-dbus`.
    - Patch [`patches/lvm2/0001-bootstrap-no-lvmlockd-no-udeb.patch`](../../patches/lvm2/0001-bootstrap-no-lvmlockd-no-udeb.patch):
      trims control to `lvm2`, `libdevmapper-dev`, `libdevmapper1.02.1`, `dmsetup`,
      `libdevmapper-event1.02.1`, `dmeventd`, `liblvm2cmd2.03`, `liblvm2-dev` (drops
      `lvm2-lockd`, `lvm2-dbusd`, udebs), drops `--enable-lvmlockd-dlm`/`--enable-lvmlockd-sanlock`
      (would require unavailable `libdlm-dev`/`libsanlock-dev` closure) and removes udeb/dbusd
      references from rules overrides. Kept internal thin pool, dmeventd, lvm2cmd, notify-dbus,
      udev sync/rules.
    - `w3-extra-lvm2.log` failed `dh_install` for missing systemd units: the shared cross
      pkg-config wrapper prefixes `--variable=` results with the sysroot, so lvm2 installed service
      files under `debian/build/install_deb/data/dsh/.../target-sysroot/usr/lib/systemd/system`.
      Created a package-local wrapper
      `data/processed/w3-build/lvm2/tools/loongarch64-linux-gnu-pkg-config` (unsetting
      `PKG_CONFIG_SYSROOT_DIR` for `--variable=` queries only, keeping it for cflags/libs) and
      rebuilt directly with it first on `PATH` (also with the `nocheck nodoc` profiles,
      `ACLOCAL_PATH` workspace autoconf-archive, target `-I`/`-L` env):
      `w3-extra-lvm2-retry.log` rc=0.
    - 8 debs: `lvm2`, `dmsetup`, `dmeventd`, `libdevmapper-dev`, `libdevmapper1.02.1` (binary
      version `2:1.02.185-3ubuntu3.2`), `libdevmapper-event1.02.1`, `liblvm2cmd2.03`,
      `liblvm2-dev`. Staged 5 (`libdevmapper1.02.1`, `libdevmapper-dev`,
      `libdevmapper-event1.02.1`, `liblvm2cmd2.03`, `liblvm2-dev`); binaries not staged. Shlibs
      `libdevmapper 1.02.1`, `libdevmapper-event 1.02.1`, `liblvm2cmd 2.03`.
    - **Deviation:** no lvmlockd support (`liblvmlockd`/`lvmlockd`/`lvmlockctl`) and no udeb/dbusd
      packages; `lvm2-dbusd` all-arch Python daemon not built.
24. **cryptsetup 2.7.0-1ubuntu4.2** —
    - Patch [`patches/cryptsetup/0001-bootstrap-add-loong64-to-suspend-arch.patch`](../../patches/cryptsetup/0001-bootstrap-add-loong64-to-suspend-arch.patch)
      adds `loong64` to `Package: cryptsetup-suspend`'s explicit `Architecture:` list
      (`amd64 arm64 armhf ppc64el riscv64 s390x` → `... loong64`). Without it dpkg does not stage
      `debian/cryptsetup-suspend`, but rules' `execute_after_dh_fixperms-arch` unconditionally
      chmods `debian/cryptsetup-suspend/lib/cryptsetup/scripts/suspend/cryptsetup-suspend-wrapper`.
    - Logs: `w3-extra-cryptsetup.log` failed compiling `debian/askpass` (rules compile it with
      `-Wall -Werror -pedantic`; target sysroot headers via `-I` triggered glibc warnings/errors).
      Rebuilt directly with `-isystem` target headers: `w3-extra-cryptsetup-retry.log` failed at
      the suspend-wrapper chmod (missing loong64 in suspend arch). Added loong64 and clean
      direct rebuild with `-isystem`: `w3-extra-cryptsetup-retry2.log` rc=0.
    - `DEB_BUILD_OPTIONS=nocheck nodoc` makes rules pass `--disable-asciidoc`; no xsltproc
      needed. 6 debs: `cryptsetup`, `cryptsetup-bin`, `cryptsetup-ssh`, `cryptsetup-suspend`,
      `libcryptsetup12`, `libcryptsetup-dev`. Staged `libcryptsetup12` + `libcryptsetup-dev`
      (2/14 files). Note the built library is installed under `/lib/loongarch64-linux-gnu/`
      (`libcryptsetup.so*`) with `libcryptsetup.pc` under `/usr/lib/loongarch64-linux-gnu/pkgconfig`;
      header `usr/include/libcryptsetup.h`. Shlibs `libcryptsetup 12 libcryptsetup12 (>= 2:2.7.0)`.
      `cryptsetup-suspend`/`cryptsetup-initramfs` runtime dependencies are not part of the build
      sysroot.
25. **systemd-dev 255.4-1ubuntu8.19 (all)** — existing artifact built by systemd-eng
    (`data/processed/w3-build/systemd/systemd-dev_255.4-1ubuntu8.19_all.deb`, SHA256
    `125fae3dd6351636965957bb18be826f6a3ddfeaa107c40235bcd4f5af5c5d98`), staged via the extended
    helper for lvm2's `pkg-config systemd >= 221` check (`systemd.pc`/`udev.pc`, 1 pkg/42 files).

Workspace tool provenance (all under `data/processed/w3-build/`, not host installs):
- `apparmor/tools/autoconf-archive`: extracted from `autoconf-archive_20220903-3_all.deb` (SHA256
  `36b178ef82b4a7fe8c4b7c4992b569b6f61454f2d1ec7b17f28d2570174a95b7`), used via `ACLOCAL_PATH` for
  apparmor, tpm2-tss, lvm2.
- `libfido2/tools/root`: extracted from `mandoc_1.14.6-1_amd64.deb` (Ubuntu universe
  `pool/universe/m/mdocml/`, SHA256
  `16ccf2f2bf71c27daa16fdb2755a5972e1a7080ce5112940e860cd4bdec4dbb6`), `mandoc -V` verified; used
  on `PATH` for libfido2 man pages.
- `lvm2/tools/loongarch64-linux-gnu-pkg-config`: package-local wrapper for lvm2 install dirs.

## Deltas to shared state (from this task)

### Target sysroot (`data/processed/w3-build/target-sysroot`, append-only)

- 19 successful `add-w3-sysroot-debs.sh` batches: **71 packages / 659 files added**, 0 overwritten.
- 2 refused debs (expected; **not** staged this task):
  - `libmnl0` + `libmnl-dev` (10 conflicts; already present from earlier task; duplicate build).
  - `libssh-gcrypt-dev` (14 conflicts; `Conflicts: libssh-dev`; not needed).
- One append-only repair added the missing `usr/share/man/man1/libpng16-config.1.gz` (1 file +
  addendum in `m2-uefi-deps-sysroot-additions.log`; superseded libpng debs rebuilt non-nodoc;
  26 earlier staged libpng files re-verified byte-identical).
- Final footprint: **71 packages / 660 files** appended by T53 (including systemd-dev all-arch).
- Helper change (tracked, uncommitted):
  [`scripts/bootstrap/add-w3-sysroot-debs.sh`](../../scripts/bootstrap/add-w3-sysroot-debs.sh) now
  accepts `W3_SYSROOT_ALLOW_ALL=1` to permit `Architecture: all` build-metadata debs (default
  still rejects non-loong64).

### `reports/work/toolchain-cross-bin/target-shlibs.local` (append-only, tracked, uncommitted)

44 added lines: 1 section comment `# M2 T53 UEFI/full deps …` + 43 shlibs mappings (all taken
from actual `DEBIAN/shlibs` of built debs; existing entries untouched, including `libmnl`):
`libnfnetlink 0`, `libnftnl 11`, `libnetfilter_conntrack 3`, `libip4tc 2`, `libip6tc 2`,
`libxtables 12`, `libapparmor 1`, `libqrencode 4`, `libcbor 0.10`, `libargon2 1`, `libpopt 0`,
`libtpms 0`, `libjson-c 5`, `libssh 4`, `libssh-gcrypt 4`, `libfido2 1`, `libcurl 4`,
`libcurl-gnutls 4`, `libcmocka 0`, 15 × `libtss2-*` entries, `libaio 1t64`, `libdevmapper 1.02.1`,
`libdevmapper-event 1.02.1`, `liblvm2cmd 2.03`, `libcryptsetup 12`, `libdw 1`, `libelf 1`,
`libasm 1`, `libmicrohttpd 12`, `libpng16 16`.
`libssh-gcrypt`/`libcurl-gnutls` entries correspond to built but unstaged variants; all 42
non-udeb shlibs mappings of the staged debs are present.

### New patches (untracked; lead review/commit)

- `patches/elfutils/0001-bootstrap-native-phase-no-target-flags.patch`
- `patches/apparmor/0001-bootstrap-library-only.patch`
- `patches/json-c/0001-bootstrap-skip-doxygen-doc-build.patch`
- `patches/libssh/0001-bootstrap-disable-gssapi-no-krb5-dev.patch`
- `patches/libfido2/0001-bootstrap-cmake-cross-pkgconfig.patch`
- `patches/curl/0001-bootstrap-minimal-openssl-only-deps.patch`
- `patches/tpm2-tss/0001-bootstrap-nodoc-no-xsltproc.patch`
- `patches/lvm2/0001-bootstrap-no-lvmlockd-no-udeb.patch`
- `patches/cryptsetup/0001-bootstrap-add-loong64-to-suspend-arch.patch`

No patch remains for qrencode; no systemd patch was touched.

## Verification / audit

- All **660** paths recorded as added in `m2-uefi-deps-sysroot-additions.log` exist in the target
  sysroot (659 helper-added + 1 libpng repair).
- Staged dev headers/`.so`/`.pc` are present for every target dev package (verified through the
  staged file records and spot checks, e.g. `aio`, `argon2`, `cbor`, `cryptsetup`,
  `devmapper`, `dw`, `elf`, `fido2`, `json-c`, `microhttpd`, `nftnl`, `nfnetlink`, `popt`,
  `qrencode`, `ssh`, `tss2`, `apparmor`, `png`, `curl`).
- ELF audit: 42 regular shared objects added are all `Machine: LoongArch` (`readelf -h`), 0
  non-LoongArch.
- Shlibs audit: 42 non-udeb `DEBIAN/shlibs` mappings from staged debs all present in
  `target-shlibs.local`, 0 missing.
- Broken symlinks in target sysroot after repair: 8, all pre-existing unrelated docs
  (`libmpfr-dev` 5 × doc links + `liblzma-dev` 3 × doc links). The temporary libpng manpage
  symlink defect was repaired; 0 new broken symlinks remain.
- Build/fail evidence logs retained; successful logs have `rc=0`, failed logs retained for
  transparency (see per-package list).
- Not done here (intentionally): full systemd UEFI build and any QEMU/kexec boot test; that is
  systemd-eng/lead next.

## Deviations / workarounds (summary)

| Package | Deviation / workaround | Follow-up if full parity required |
|---|---|---|
| apparmor | library-only (`libapparmor1`/`libapparmor-dev`) via trimmed control+rules; full source needs absent `apache2-dev`, `swig`, `python3-all-dev`, `libpam-dev`, `dh-apache2` | build full apparmor closure later |
| elfutils | nodebuginfod profile; native-phase env-unset patch; executables not staged | build libarchive/microhttpd/curl/sqlite/profile deps for debuginfod if needed |
| qrencode | final build uses unmodified rules; tests not run (`nocheck`); no SDL (`HAVE_SDL 0`) | no action |
| curl | built with GSSAPI/LDAP/nghttp2/brotli/libpsl/librtmp/libssh/libssh2 disabled; zsh completion omitted due to dh-exec 0.29 `<!cross>` + cross generation; both OpenSSL/GnuTLS variants built, OpenSSL dev staged | build missing dev libs (krb5, ldap, nghttp2, brotli, psl, rtmp, ssh2, ssh) and restore options |
| libssh | `WITH_GSSAPI=OFF`; removed 2 GSSAPI symbols from symbols files; `libssh-gcrypt-dev` not staged (conflicts) | build krb5-dev and restore GSSAPI |
| tpm2-tss | `--enable-unit` kept (needs cmocka); doxygen/manpage xsltproc steps skipped; doc package not built | build docs tools if needed |
| lvm2 | control trimmed to 8 packages; lvmlockd/dlm/sanlock, udebs, dbusd not built; local variable-safe pkg-config wrapper | build `libdlm-dev`, `libsanlock-dev`, `libcorosync-common-dev` etc. to restore lockd |
| cryptsetup | added `loong64` to cryptsetup-suspend arch; docs disabled via `nodoc`; initramfs/suspend runtime deps not staged | no action for build deps |
| libfido2 | workspace mandoc; CMake pkg-config override; direct build with `-isystem` | no action |
| all nodoc builds | `dh_installman` skips `.manpages` under `nodoc` (script default); only libpng-dev had a dangling link and was repaired. Other built debs may lack `.manpages`-listed man pages; runtime/build function unaffected | rebuild with `DEB_BUILD_PROFILES=nocheck`/`DEB_BUILD_OPTIONS=nocheck` when docs are wanted (libpng rebuilt this way) |
| libmnl | accidentally rebuilt duplicate 1.0.5-2build1; sysroot refused overwrite; no staging change | ignore/use prior artifacts |

## Remaining list / blockers

1. **`libpolkit-gobject-1-dev` (policykit-1) — not built.** Required chain and concrete gaps:
   - `libffi-dev` is **not** in the target sysroot (`ffi.pc` missing); source
     `data/raw/w3/libffi/libffi_3.4.6-1build1.dsc` exists. Build/stage `libffi8` + `libffi-dev`
     first (glib2.0 needs it).
   - `glib2.0` 2.80.0-6ubuntu3.10 source is fetched (unbuilt). Host has meson 1.3.2, ninja,
     python3-packaging 24.0, bison/flex; host **lacks** `dh-sequence-gnome`
     (`/usr/share/perl5/Debian/Debhelper/Sequence/gnome.pm` missing), `xmllint`/`xsltproc`, and
     doxygen; sysroot has libmount/libpcre2/libselinux/libelf/libdbus/expat/pam dev data (libelf
     newly added) except libffi. Profiles intended: `nocheck nodoc nogir noinsttest`; glib rules
     include cross-file/cross-tools and gobject-introspection emulation. Need to resolve the
     `dh-sequence-gnome` addon (extract workspace `dh-gnome` if available, or patch
     control/rules to drop the sequence) and validate meson cross/tools. Also `xsltproc`/docbook
     may still be required by unconditional Build-Depends if rules invoke them.
   - `gobject-introspection` 1.80.1-1 (host `g-ir-scanner` missing) is needed by polkit
     (Build-Depends `gobject-introspection (>= 1.78.1-9~)`, `gir1.2-gio-2.0-dev`,
     `gir1.2-glib-2.0-dev`); must be built/workspace-tooled after glib2.0.
   - `duktape` 2.7.0+tests-0ubuntu3 (for `duktape-dev`) is not fetched/built; `libpam0g-dev`
     (pam.pc 1.5.3), `libexpat1-dev`, `libselinux1-dev`, `systemd-dev` are already in sysroot.
   - `policykit-1` 124-2ubuntu1.24.04.4 source is fetched (unbuilt); its rules use
     `--cross-file=$(DEB_HOST_GNU_TYPE)-gobject-introspection.ini` and `-Dintrospection=true`,
     `dh-sequence-gir`; verify profiles (`nogir`/`nodoc`/`nocheck`) and cross-file tooling.
   - No `dh-gnome`/`xsltproc` host installs were made (forbidden).
2. **`libnss-mymachines` needs `systemd-container` / full non-stage1 systemd build** — not
   attempted here; owned by systemd-eng/lead. `systemd` source is present under `data/raw/w3/systemd`.
3. **`libpolkit` GIR/agent/runtime** — not required for the requested `libpolkit-gobject-1-dev`
   alone but comes with the same policykit-1 build; no GIR packages built yet.
4. Runtime packages not staged because only build sysroot was required: e.g. `iptables` binary,
   `qrencode` CLI, `fido2-tools`, `libpng-tools`, `lvm2`/`dmsetup`/`dmeventd`, `curl`,
   `cryptsetup` binaries, `python3-pyelftools` (staged separately as a root), `libssh-gcrypt-dev`
   (conflict), `libcurl3t64-gnutls`, `tpm-udev`, `cryptsetup-initramfs`/`cryptsetup-suspend`
   deps. If systemd's build does not need them, no action; otherwise build/rootfs-stage them.

### Exact next commands (for the remaining polkit chain)

```sh
# 1. libffi (source already present)
W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/w3-extra-libffi.log W3_JOBS=3 \
  scripts/bootstrap/build-w3-simple.sh libffi:3.4.6-1build1
# inspect dpkg-deb -f ... Package Version Architecture Depends / DEBIAN/shlibs, then:
# scripts/bootstrap/add-w3-sysroot-debs.sh reports/work/m2-uefi-deps-sysroot-additions.log \
#   data/processed/w3-build/libffi/libffi8_*_loong64.deb data/processed/w3-build/libffi/libffi-dev_*_loong64.deb
# append the real `libffi 8 libffi8 (>= ...)` line(s) to target-shlibs.local

# 2. glib2.0 (fetched); first resolve host-missing dh-sequence-gnome / docs tools
W3_ARCH_ONLY=1 DEB_BUILD_PROFILES="nocheck nodoc nogir noinsttest" \
  W3_LOG=$PWD/reports/work/w3-extra-glib2.0.log W3_JOBS=3 \
  scripts/bootstrap/build-w3-simple.sh glib2.0:2.80.0-6ubuntu3.10
# stage libglib2.0-0t64/libglib2.0-dev (and required dev packages) to sysroot + shlibs

# 3. gobject-introspection 1.80.1-1 (fetch source; build arch-only; inspect cross/gi tooling)
python3 scripts/bootstrap/fetch-w3-sources.py gobject-introspection:gobject-introspection
W3_ARCH_ONLY=1 DEB_BUILD_PROFILES="nocheck nodoc" W3_LOG=$PWD/reports/work/w3-extra-gobject-introspection.log \
  W3_JOBS=3 scripts/bootstrap/build-w3-simple.sh gobject-introspection:1.80.1-1

# 4. duktape (fetch), build/stage duktape-dev
python3 scripts/bootstrap/fetch-w3-sources.py duktape:duktape-dev
W3_ARCH_ONLY=1 W3_LOG=$PWD/reports/work/w3-extra-duktape.log W3_JOBS=3 \
  scripts/bootstrap/build-w3-simple.sh duktape:2.7.0+tests-0ubuntu3

# 5. policykit-1 (fetched)
W3_ARCH_ONLY=1 DEB_BUILD_PROFILES="nocheck nodoc nogir" \
  W3_LOG=$PWD/reports/work/w3-extra-policykit-1.log W3_JOBS=3 \
  scripts/bootstrap/build-w3-simple.sh policykit-1:124-2ubuntu1.24.04.4
# stage libpolkit-gobject-1-dev + runtime libs; append actual shlibs entries
```

Notes for the next agent: `json-c`/`argon2`/`libtpms`/`libcurl4-openssl-dev`/`libcbor-dev`/`libssh-dev`
are already in the sysroot. `DEB_BUILD_PROFILES=nocheck nodoc nogir noinsttest` for glib2.0 and
`policykit-1` need inspection against the exact `Build-Profiles` fields; verify xmllint/xsltproc/
dh-sequence-gnome requirements before a full attempt. The `curl` and `libssh` feature reductions
mean the systemd build will link against reduced-feature (but API/ABI-symbol-compatible except the
noted libssh symbols) libraries; document this to systemd-eng.

## Files changed/added by this task

Tracked (modified; **not committed**):
- `scripts/bootstrap/add-w3-sysroot-debs.sh` (optional `W3_SYSROOT_ALLOW_ALL=1` support)
- `reports/work/toolchain-cross-bin/target-shlibs.local` (44 appended lines)

Untracked / new (lead to review/commit as desired):
- `reports/work/m2-systemd-uefi-deps-report.md` (this report)
- `reports/work/m2-uefi-deps-artifacts.tsv`
- `reports/work/m2-uefi-deps-sources.tsv`
- `reports/work/m2-uefi-deps-fetch.log`
- `reports/work/m2-uefi-deps-sysroot-additions.log`
- `patches/apparmor/`, `patches/cryptsetup/`, `patches/curl/`, `patches/elfutils/`,
  `patches/json-c/`, `patches/libfido2/`, `patches/libssh/`, `patches/lvm2/`,
  `patches/tpm2-tss/` (each with the named patch files above)
- Build artifacts and source trees under `data/processed/w3-build/<source>/` (including
  `target-sysroot` additions, workspace tool dirs, and the append-only sysroot repair).
- Build logs under `reports/work/w3-extra-<pkg>*.log` (gitignored).

No commits were made and no accepted/T57 artifacts or systemd sources/patches were modified.

## Resumable state

- Nothing is mid-build; every started build either completed rc=0 or its failure is documented
  above. The target sysroot is in a usable state for the 9 of 10 requested dev packages listed as
  available (all except `libpolkit-gobject-1-dev`).
- Fetched but unbuilt sources: `glib2.0`, `policykit-1` (and pre-existing `libffi` source).
  Sources to fetch next: `gobject-introspection`, `duktape`.
- To resume: start with `libffi` → `glib2.0` → `gobject-introspection` → `duktape` →
  `policykit-1` as above; then systemd-eng can rebuild full/UEFI systemd against the updated
  sysroot and build `systemd-container` for `libnss-mymachines`.
