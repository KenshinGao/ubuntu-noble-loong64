# T47: libpam-runtime 1.5.3-5ubuntu5.7 (arch: all) + login + bsdutils/logger for qa-dpkg T48

- Date: 2026-12-27 (Asia/Shanghai); owner: `m2-chrony-runtime`.
- Follow-up to T41/T42: T42's merged chrony closure failed at layer 13 in
  `chrony.postinst` -> `adduser --comment ... _chrony` -> `/bin/chfn` PAM
  critical error exit 82 because `/etc/pam.d/common-auth`, `common-account`,
  `common-session` were absent (libpam-runtime not built in T41).
- Scope: build `libpam-runtime` (all) from the existing Ubuntu Noble PAM
  source; verify its metadata/contents and ability to overlay the closure
  rootfs; report `login` and `bsdutils`/`logger` artifact paths and the exact
  overlay list for qa-dpkg T48.
- Constraints respected: read-only against the shared target sysroot; **no
  target-sysroot or target-shlibs writes**; no host package installs; no
  SSH/BMC/kexec; no git commits; no README/docs edits; JOBS=2. Existing
  loong64 PAM artifacts were not rebuilt (timestamps still Dec 27 02:15).

## 0. Bottom line

| Item | Result |
|---|---|
| `libpam-runtime_1.5.3-5ubuntu5.7_all.deb` | **Built rc=0** from existing `pam 1.5.3-5ubuntu5.7` source. Path `data/processed/w3-build/pam/libpam-runtime_1.5.3-5ubuntu5.7_all.deb`, SHA256 `59301e1b90bf4ec62d2530a47518b1fe7c575004bc1f14b52b7ae7e266a35bbd`, size 146728 bytes. Architecture **all**, Multi-Arch foreign. |
| `login_4.13+dfsg1-4ubuntu3.4_loong64.deb` | Already built (T41/W3): `data/processed/w3-build/shadow/login_4.13+dfsg1-4ubuntu3.4_loong64.deb`, SHA256 `9c53266fd673eca8a34c2bfbc4e20250a0241e82308f448a3d3a72f82f47c66a`; contains `/usr/sbin/nologin` (and `/usr/bin/login`, `/etc/login.defs`, `/etc/pam.d/login`). **Not rebuilt.** |
| `bsdutils_2.39.3-9ubuntu6.7_loong64.deb` | Already built (W3): `data/processed/w3-build/util-linux/bsdutils_2.39.3-9ubuntu6.7_loong64.deb`, SHA256 `77920930aa76c3d1212f4ca6dded8f55f5c0875eac4b17c9dae6ee60f4233638`; provides `/usr/bin/logger` (and script/wall/scriptlive/scriptreplay). **Not rebuilt.** |
| Overlay compatibility | `dpkg-deb -x` of `libpam-runtime`, `login`, and `bsdutils` onto a copy of `rootfs-w3-m2-closure`: **0 existing-file conflicts** for all three (libpam-runtime 102 files, login 52, bsdutils 15). |
| T42 PAM failure fix | In the overlayed copy, `DEBIAN_FRONTEND=noninteractive /usr/sbin/pam-auth-update --package --force` (the command libpam-runtime.postinst runs, with `--root` in real dpkg) exited 0 and created `/etc/pam.d/common-{auth,account,session,password,session-noninteractive}`. The exact failing `adduser --system --group --quiet --comment "Chrony daemon" --home /var/lib/chrony --no-create-home _chrony` then exited **0**, creating `_chrony` in `/etc/passwd`/`/etc/group`/`/etc/shadow` with shell `/usr/sbin/nologin`; no chfn/PAM error and no logger warning. |
| Shared paths | **No target-sysroot/target-shlibs changes**; `git diff` of `reports/work/toolchain-cross-bin/target-shlibs.local` is empty. No `add-w3-sysroot-debs.sh` invocation. |
| Originals | `rootfs-w3-m2-closure` was **not modified**; overlay was tested on `/tmp/m2-pam-overlay-test` (removed afterwards). M1/M2 original rootfs/initramfs untouched. |

## 1. Source, build command and logs

Source: existing `data/processed/w3-build/pam/src` from
`data/raw/w3/pam/pam_1.5.3-5ubuntu5.7.dsc` (`pam 1.5.3-5ubuntu5.7`, Ubuntu
Noble). The prior W3 PAM build used `DEB_BUILD_PROFILES="nocheck nodoc
stage1"` (its configure line contains `--disable-audit`, which PAM's rules
only add when `stage1` is active; the rules always pass `--disable-logind
--disable-db --disable-econf --disable-prelude --disable-doc`). T47 reused
that profile and did **not** call `build-w3-simple.sh` (which only supports
`-b`/`-B`), so the existing loong64 PAM debs (`libpam0g`,
`libpam0g-dev`, `libpam-modules`, `libpam-modules-bin`) were not rebuilt or
overwritten (timestamps still `Dec 27 02:15`).

```bash
cd data/processed/w3-build/pam/src
export PATH=$PWD/reports/work/toolchain-cross-bin:$PATH   # from repo root
export TARGET_SYSROOT=$PWD/data/processed/w3-build/target-sysroot
export DEB_BUILD_PROFILES="nocheck nodoc stage1"
export DEB_BUILD_OPTIONS="nocheck nodoc"
export DEB_CPPFLAGS_APPEND="-I$TARGET_SYSROOT/usr/include -I$TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"
export DEB_LDFLAGS_APPEND="-L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"
export QEMU_LD_PREFIX=/usr/loongarch64-linux-gnu

# First attempt: -A builds all arch-all packages (libpam-runtime + libpam-doc).
dpkg-buildpackage -a loong64 -d -A -uc -us -j2
# -> failed only in libpam-doc: its HTML/TXT docs are not generated because
#    PAM's rules always pass --disable-doc. Log:
#    reports/work/m2-pam-runtime.log

# Retry: skip the doc-only arch-all package, reuse the already-built tree.
export DH_OPTIONS=-Nlibpam-doc
dpkg-buildpackage -a loong64 -d -A -uc -us -j2 -nc
# -> rc=0; dpkg-deb: building package 'libpam-runtime' ...
#    Log: reports/work/m2-pam-runtime-retry.log
```

`libpam-doc` is not needed for closure; it was skipped with
`DH_OPTIONS=-Nlibpam-doc`. No sysroot package was added or changed; the
build only wrote under `data/processed/w3-build/pam/` and its `src/` build
state.

## 2. libpam-runtime verification

Metadata (`dpkg-deb -f` / `-I`):

```text
Package: libpam-runtime
Version: 1.5.3-5ubuntu5.7
Architecture: all
Depends: debconf (>= 0.5) | debconf-2.0, debconf (>= 1.5.19) | cdebconf, libpam-modules (>= 1.0.1-6)
Multi-Arch: foreign
Conflicts: libpam0g-util
Replaces: libpam0g-dev, libpam0g-util
```

Depends satisfaction in the T41 closure rootfs: `debconf 1.5.86ubuntu1`
(layer 7 in qa-dpkg's manifest), `libpam-modules 1.5.3-5ubuntu5.7`
(layer 10); both satisfy the constraints. The Debian-generated metadata has
two debconf alternatives (the second from `dh_installdebconf`); both are
satisfied by `debconf`.

Selected contents (102 files total):

| Path | Notes |
|---|---|
| `/etc/pam.conf` | base PAM config |
| `/etc/pam.d/other` | default PAM service |
| `/usr/share/pam/common-{auth,account,session,password,session-noninteractive}` (+ `.md5sums`) | **template files**; not active `/etc/pam.d/common-*` |
| `/usr/share/pam-configs/unix` | profile read by pam-auth-update |
| `/usr/sbin/pam-auth-update` | Perl script (21465 bytes) that generates `/etc/pam.d/common-*` |
| `/usr/sbin/pam_getenv` | helper |
| `/usr/share/locale/*/LC_MESSAGES/Linux-PAM.mo` | translations |
| `/var/lib/pam/`, man pages, docs | |

**Important:** the `.deb` itself does **not** contain
`/etc/pam.d/common-auth|common-account|common-session`; those are generated
at configure time by `libpam-runtime.postinst`:

```sh
. /usr/share/debconf/confmodule
...
pam-auth-update --root "$DPKG_ROOT" --package $force   # fresh install: force=--force
```

`pam-auth-update` starts with `#!/usr/bin/perl -w`, uses
`Debconf::Client::ConfModule`, and needs `/usr/share/pam-configs/unix` and the
`/usr/share/pam/common-*` templates. The closure rootfs has `perl-base`,
`debconf`, `libpam-modules`; the test below confirms it runs there.

`login` (already built): `Pre-Depends: libaudit1 (>= 1:3.1.2), libc6 (>= 2.39),
libcrypt1 (>= 1:4.4.10), libpam0g (>= 1.5.3), libpam-runtime,
libpam-modules`; provides `/usr/sbin/nologin` (also `/usr/bin/login`,
`/etc/login.defs`, `/etc/pam.d/login`). `bsdutils` (already built):
`Pre-Depends: libc6 (>= 2.39)`; provides `/usr/bin/logger`.

## 3. Overlay / postinst / adduser verification (qemu-user chroot copy)

Commands/logs:

```bash
# 1. conflict scan against data/processed/rootfs-w3-m2-closure
#    -> existing_conflicts=0 for libpam-runtime, login, bsdutils
#    log: reports/work/m2-pam-runtime-overlay.log
# 2. copy closure rootfs to /tmp/m2-pam-overlay-test and dpkg-deb -x the 3 debs
# 3. copy qemu-loongarch64-static into the copy, then:
chroot /tmp/m2-pam-overlay-test /usr/bin/qemu-loongarch64-static /bin/sh -c \
  'DEBIAN_FRONTEND=noninteractive /usr/sbin/pam-auth-update --package --force'
#    -> rc=0; created /etc/pam.d/common-{account,auth,password,session,session-noninteractive}
#    log: reports/work/m2-pam-runtime-pam-auth-update-test.log
chroot /tmp/m2-pam-overlay-test /usr/bin/qemu-loongarch64-static /bin/sh -c \
  'DEBIAN_FRONTEND=noninteractive adduser --system --group --quiet \
   --comment "Chrony daemon" --home /var/lib/chrony --no-create-home _chrony'
#    -> rc=0; /etc/passwd:_chrony:x:100:101:Chrony daemon,,,:/var/lib/chrony:/usr/sbin/nologin
#       /etc/group:_chrony:x:101: ; /etc/shadow:_chrony:!:...
#    log: reports/work/m2-pam-runtime-adduser-test.log
```

This reproduces the T42 failure path (minus the full dpkg database/chrony
postinst): the PAM common files are now generated, `login` supplies
`/usr/sbin/nologin`, and `bsdutils` supplies `/usr/bin/logger`; `adduser`
creates `_chrony` successfully without a PAM critical error or logger
warning. (`pam-auth-update` was invoked with `--package --force`, the same
arguments libpam-runtime's postinst uses on a fresh install with
`DPKG_ROOT` empty; in real dpkg the postinst adds `--root "$DPKG_ROOT"`.)

## 4. Exact overlay list for qa-dpkg T48

QA's current merged closure (`reports/work/m2-apt-chrony-install-layers.tsv`)
contains `passwd` (L11), `libpam-modules` (L10), `libpam-modules-bin` (L9),
`libpam0g` (L8), `debconf` (L7), `perl-base` (L6), `ucf` (L8), `adduser` (L12),
`chrony` (L13); it does **not** currently contain `libpam-runtime`, `login`
or `bsdutils`. Add these debs (paths relative to repo root):

### Required (PAM failure fix)

1. `data/processed/w3-build/pam/libpam-runtime_1.5.3-5ubuntu5.7_all.deb`
   SHA256 `59301e1b90bf4ec62d2530a47518b1fe7c575004bc1f14b52b7ae7e266a35bbd`
2. `data/processed/w3-build/shadow/login_4.13+dfsg1-4ubuntu3.4_loong64.deb`
   SHA256 `9c53266fd673eca8a34c2bfbc4e20250a0241e82308f448a3d3a72f82f47c66a`

### Recommended (silences adduser `logger` warnings; provides `/usr/bin/logger`)

3. `data/processed/w3-build/util-linux/bsdutils_2.39.3-9ubuntu6.7_loong64.deb`
   SHA256 `77920930aa76c3d1212f4ca6dded8f55f5c0875eac4b17c9dae6ee60f4233638`

### Ordering / layer placement

- `libpam-runtime` Depends: `debconf (>= 0.5) | debconf-2.0`,
  `debconf (>= 1.5.19) | cdebconf`, `libpam-modules (>= 1.0.1-6)`.
  It must be configured **after** `libpam-modules` (current L10; if placed
  in L11 it is after L10), and **before** `chrony` postinst (L13) and
  before/around `adduser` (L12) so `/etc/pam.d/common-*` exist when `chfn`
  runs.
- `login` Pre-Depends: `libaudit1 (>= 1:3.1.2)`, `libc6 (>= 2.39)`,
  `libcrypt1 (>= 1:4.4.10)`, `libpam0g (>= 1.5.3)`, `libpam-runtime`,
  `libpam-modules`; it must be configured after `libpam-runtime`.
- `bsdutils` Pre-Depends: `libc6 (>= 2.39)`; no ordering constraint beyond
  L1; put it with the other two before `adduser`/`chrony`.
- Recommended: add a new layer between current L11 (`apt-utils`, `passwd`)
  and L12 (`adduser`) containing, in this order:
  `libpam-runtime`, `login`, `bsdutils` (or put `libpam-runtime` in L11 and
  `login`/`bsdutils` in a following/new layer before L12). Keep
  `libpam-runtime` after `libpam-modules` (L10).
- QA's harness must run maintainer scripts (it already ran chrony.postinst in
  T42): `libpam-runtime.postinst` invokes
  `pam-auth-update --root "$DPKG_ROOT" --package --force`; without postinst
  `/etc/pam.d/common-*` will not exist and the PAM critical error remains.
  `DEBIAN_FRONTEND=noninteractive` avoid prompts; the standalone test above
  confirms the mechanism.

## 5. Remaining notes / blockers

- `libpam-doc` (arch all) is not built: PAM's Debian rules always pass
  `--disable-doc`, so its `debian/tmp/usr/share/doc/Linux-PAM/*.{html,txt}`
  are absent; it is documentation-only and not part of closure.
- `login` and `bsdutils` are pre-existing artifacts (T41/W3); T47 did not
  rebuild them and wrote no sysroot/shlibs state. They were verified not to
  be in qa-dpkg's current layer TSV.
- After qa-dpkg adds the above overlay and reruns the merged closure, the
  remaining T42 blocker (`chfn` PAM critical error) should be gone. If
  qa-dpkg still sees `logger` warnings, check `bsdutils` is in the layer
  before `adduser` (L12); it is recommended, not required for the PAM fix.
- No host packages installed, no test-host access, no git add/commit, no
  README/docs edits. Only new files under `data/processed/w3-build/pam/`,
  `reports/work/m2-pam-*` and this report were produced.

## 6. Evidence index

| Purpose | Path |
|---|---|
| PAM arch-all first attempt (failed in `libpam-doc` docs) | `reports/work/m2-pam-runtime.log` |
| PAM arch-all retry (rc=0, built `libpam-runtime`) | `reports/work/m2-pam-runtime-retry.log` |
| New artifact | `data/processed/w3-build/pam/libpam-runtime_1.5.3-5ubuntu5.7_all.deb` |
| Existing login artifact | `data/processed/w3-build/shadow/login_4.13+dfsg1-4ubuntu3.4_loong64.deb` |
| Existing bsdutils artifact | `data/processed/w3-build/util-linux/bsdutils_2.39.3-9ubuntu6.7_loong64.deb` |
| Overlay conflict scan (0 conflicts each) | `reports/work/m2-pam-runtime-overlay.log` |
| `pam-auth-update` common-* generation test | `reports/work/m2-pam-runtime-pam-auth-update-test.log` |
| Exact `adduser ... _chrony` test | `reports/work/m2-pam-runtime-adduser-test.log` |
