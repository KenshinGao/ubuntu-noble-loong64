# e2fsprogs M1 bootstrap patches

Both patches are M1-bootstrap-only and target Ubuntu Noble
`e2fsprogs 1.47.0-2.4~exp1ubuntu4.1` for loong64.

## 0001-bootstrap-systemd-udev-dirs.patch

Replaces the `pkg-config` lookups for the target systemd unit directory and
udev rules directory used by `dh_install` (`deb_systemdsystemunitdir`,
`deb_udevudevdir`) with the fixed paths `lib/systemd/system` and `lib/udev`.
The target `systemd`/`udev` development packages are not available yet, and
the host `pkg-config` would return host paths (or cross `pkg-config` fails).

## 0002-bootstrap-force-systemd-udev-dirs.patch

Passes explicit `--with-systemd-unit-dir=/lib/systemd/system` and
`--with-udev-rules-dir=/lib/udev/rules.d` to `configure` so that
`have_systemd=yes` and `have_udev=yes` are set without target
`systemd.pc`/`udev.pc`. This keeps the Ubuntu package file lists intact:
`scrub/Makefile` builds and installs `e2scrub_fail`, the five e2scrub
systemd units, and `96-e2scrub.rules`, which `debian/e2fsprogs.install`
unconditionally expects. Without it configure reports `HAVE_SYSTEMD=no` /
`HAVE_UDEV=no`, the assets are not built, and `override_dh_install` fails
with `dh_install: error: missing files`.

The paths match the fixed `deb_systemdsystemunitdir`/`deb_udevudevdir` in
0001. `/lib` is a symlink to `/usr/lib` in the merged-/usr Noble rootfs, so
the resulting files resolve to the same locations as Ubuntu's native
`/usr/lib/systemd/system` and `/usr/lib/udev/rules.d`.

Build with `DEB_BUILD_PROFILES="pkg.e2fsprogs.no-fuse2fs nocheck nodoc"`
(`nocheck nodoc` are also the `build-w3-simple.sh` defaults) to also disable
`fuse2fs` and tests/docs.

## Build result (2026-12-27)

```bash
W3_LOG=$PWD/reports/work/w3-extra-e2fsprogs-retry3.log \
  DEB_BUILD_PROFILES="pkg.e2fsprogs.no-fuse2fs nocheck nodoc" \
  W3_NC=1 W3_JOBS=4 \
  scripts/bootstrap/build-w3-simple.sh e2fsprogs:1.47.0-2.4~exp1ubuntu4.1
```

Result: `===== EXIT e2fsprogs rc=0 =====` using the already-patched source
tree (`-nc` kept the `0001`/`0002` changes in place). Built packages:
`e2fsprogs`, `libext2fs2t64`, `libcom-err2`, `libss2`, `libext2fs-dev`,
`comerr-dev`, `ss-dev`, `logsave`, `e2fsck-static`, `e2fsprogs-l10n`, plus
dbgsym `.ddeb`s. Logs: `reports/work/w3-extra-e2fsprogs-retry3.log`,
`reports/work/w3-extra-e2fsprogs-verify.log`.

The build's `dh_shlibdeps ... -- -Ldebian/e2fsprogs.shlibs.local` needs the
workspace `reports/work/toolchain-cross-bin/dpkg-shlibdeps` wrapper to merge
several `-L` files (Ubuntu dpkg-dev 1.22.6 keeps only the last one); the
wrapper concatenates caller files first and `target-shlibs.local` last.
Verification: `reports/work/w3-extra-e2fsprogs-shlibdeps-verify.log`.

Ubuntu's `dpkg-buildpackage` adds the `noudeb` profile by default, so
`e2fsprogs-udeb` is not built here (`Built-For-Profiles: noudeb ...`). The
`e2fsprogs` package contains `e2scrub_fail`, the five systemd units and
`96-e2scrub.rules` under `/usr/lib/systemd/system` and
`/usr/lib/udev/rules.d` after `dh_movetousr`.

## M2/M3 restoration

Once the target `systemd`/`udev` development packages (and `libsystemd`
pkg-config files) are available in the target sysroot:

1. Drop both patches (or at least the fixed paths in 0001 and the forced
   `--with-*` flags in 0002) and restore the original `pkg-config` lookups so
   the package uses the real target unit/rules directories (Ubuntu amd64
   packages ship `usr/lib/systemd/system` and `usr/lib/udev/rules.d`).
2. Remove `pkg.e2fsprogs.no-fuse2fs` from `DEB_BUILD_PROFILES` and rebuild
   with `fuse2fs` enabled.
3. Re-verify that `debian/e2fsprogs.install` entries for the systemd/udev
   assets are populated (e2scrub_fail, units, udev rules) instead of relying
   on the bootstrap forced values.
