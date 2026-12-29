# M2 T58 — finish the `libpolkit-gobject-1-dev` dependency chain

Date: 2026-12-27 (T58 work window ~22:10–22:37 +08:00)
Owner: `m2-deps-build` (subagent). Lead integrates/commits; **no git mutations were made by this task.**
Workspace: `/data/dsh/ubuntu-loongarch64`
Scope: build/stage `libffi` (verified already present) → `glib2.0` →
`gobject-introspection` → `duktape` → `policykit-1`, so that
`libpolkit-gobject-1-dev` + `libpolkit-gobject-1-0` are available in the target
cross sysroot for the full/UEFI systemd build.

**Result:** the chain builds and the requested `libpolkit-gobject-1-dev` /
`libpolkit-gobject-1-0` files are staged and verified (pkg-config + compile/link
test). To get there, **GIR/introspection output was disabled** for glib2.0,
gobject-introspection and polkit (`nogir` profiles / polkit bootstrap patch):
`gir1.2-polkit-1.0`, `gir1.2-glib-2.0*` and `gir1.2-girepository-*` are **not**
built and the GIR dependency/files were removed from the polkit dev packages.
Details and the restoration path are below. No full systemd or
`systemd-container` build was done.

## Inventory before → after

| Item | Before T58 | After T58 |
|---|---|---|
| `libffi8` / `libffi-dev` | already in target sysroot and built earlier (`w3-extra-libffi.log`, 16:39, rc=0) | **verified present, not rebuilt/restaged** (the T53 report's "libffi-dev missing" was a false negative: T53 queried pkg-config module `ffi` instead of `libffi`; `libffi.pc` 3.4.6, `ffi.h` and `libffi.so` are present, and `target-shlibs.local` already has `libffi 8 libffi8`) |
| `glib2.0` | missing in sysroot | **built + staged 6 packages**: `libglib2.0-0t64`, `libglib2.0-bin`, `libglib2.0-dev`, `libglib2.0-dev-bin`, `libgirepository-2.0-0`, `libgirepository-2.0-dev` (no GIR/udeb/doc/tests packages) |
| `gobject-introspection` | missing in sysroot | **built + staged 4 packages**: `libgirepository-1.0-1`, `libgirepository-1.0-dev`, `gobject-introspection`, `gobject-introspection-bin` (no `gir1.2-*` / `libgirepository1.0-dev` metapackage / doc) |
| `duktape` | missing in sysroot | **built**; staged `libduktape207`, `duktape-dev`; CLI `duktape` built but not staged |
| `policykit-1` | missing in sysroot | **built**; staged `libpolkit-gobject-1-0`, `libpolkit-gobject-1-dev`; `libpolkit-agent-1-0`, `libpolkit-agent-1-dev`, `polkitd`, `polkitd-pkla`, `pkexec`, `policykit-1` built but not staged; `gir1.2-polkit-1.0` not built (removed by bootstrap patch) |
| **`libpolkit-gobject-1-dev`** | missing | **available in sysroot** (headers, `polkit-gobject-1.pc`, `libpolkit-gobject-1.so`); `pkg-config --modversion` = 124; compile/link test passes. Built deb `Depends: libglib2.0-dev, libpolkit-gobject-1-0 (= 124-2ubuntu1.24.04.4)` (GIR dep removed). |
| `libnss-mymachines` / `systemd-container` | missing | **not built** — owned by systemd-eng's full non-stage1 systemd build |

## Artifacts, source versions, SHAs

- T58 artifact manifest (23 deb rows: 21 built in T58 + 2 pre-existing libffi debs;
  package/version/arch/SHA256/Depends/shlibs/`in_target_sysroot`):
  [`reports/work/m2-uefi-deps2-artifacts.tsv`](m2-uefi-deps2-artifacts.tsv)
  - `in_target_sysroot=yes`: 16 rows (14 T58 staged + 2 libffi pre-existing);
    `no`: 7 rows (duktape CLI + 6 unstaged polkit packages).
- Source versions (Ubuntu noble; full `.dsc` + source tarball SHA256s in
  [`reports/work/m2-uefi-deps2-sources.tsv`](m2-uefi-deps2-sources.tsv)):
  `libffi 3.4.6-1build1`, `glib2.0 2.80.0-6ubuntu3.10`,
  `gobject-introspection 1.80.1-1`, `duktape 2.7.0+tests-0ubuntu3`,
  `policykit-1 124-2ubuntu1.24.04.4`.
- Selected artifact SHA256s:
  - `libglib2.0-dev_2.80.0-6ubuntu3.10_loong64.deb` `bd54b2239da387ccfd91f9b97f1f1476e7a85184033835334f95fb7d3dce80c8`
  - `libgirepository-1.0-dev_1.80.1-1_loong64.deb` `505a08b8a3b157e83d4086bbcaeacd5fee7e10c9d8ac9c2f7d941c2c6837838c`
  - `libduktape207_2.7.0+tests-0ubuntu3_loong64.deb` `c40442abbf2ab0ba8c84f29476b9016327a37ffa9d09f96af7100c5b106a4374`
  - `libpolkit-gobject-1-0_124-2ubuntu1.24.04.4_loong64.deb` `d16cce5d7fba04bd49bcc78f0fddf5e3b36d9fa2d608a740752fe45853ec0d4a`
  - `libpolkit-gobject-1-dev_124-2ubuntu1.24.04.4_loong64.deb` `325b2939d7b3180f7cfaa9ceab50cfa8c6fee37728b685a779c609daf44eaadf`
  - `libffi-dev_3.4.6-1build1_loong64.deb` `9aa5bb54038b4ddfc63bdf1c320f0729fd7a13eb06b92d88c9091037c02f26ac`
- Fetch log: [`reports/work/m2-uefi-deps2-fetch.log`](m2-uefi-deps2-fetch.log)
  (fetched `gobject-introspection` and `duktape`; `glib2.0` and `policykit-1`
  were already fetched in T53; `libffi` source was pre-existing).
- Build logs: `reports/work/w3-extra-<pkg>*.log` (listed in the per-package
  section; successful logs end with `===== EXIT <pkg> rc=0 =====`).

## T58 sysroot and shlibs deltas (append-only)

- `add-w3-sysroot-debs.sh` batches (log:
  [`reports/work/m2-uefi-deps2-sysroot-additions.log`](m2-uefi-deps2-sysroot-additions.log)):
  - 22:19:48 glib2.0 — **6 packages / 412 files**
  - 22:24:46 gobject-introspection — **4 packages / 166 files**
  - 22:25:38 duktape — **2 packages / 13 files**
  - 22:31:21 policykit-1 — **2 packages / 34 files**
  - **Total 14 packages / 625 files added, 0 conflicts/overwrites.**
- One **append-only repair file** (same pattern as T53 libpng): the
  `gobject-introspection` nodoc build skipped `rst2man` generation of
  `g-ir-inspect.1.gz`, leaving a dangling `loongarch64-linux-gnu-g-ir-inspect.1.gz`
  symlink. Generated `g-ir-inspect.1` from `debian/g-ir-inspect.rst` with
  workspace `python3-docutils` (`rst2man`) and appended
  `usr/share/man/man1/g-ir-inspect.1.gz` (1179 bytes; logged addendum in
  `m2-uefi-deps2-sysroot-additions.log`). Final T58 footprint: **14 packages /
  626 files**, 0 overwrites.
- `target-shlibs.local`: **11 appended lines** (1 section comment + 10 actual
  `DEBIAN/shlibs` mappings):
  `libgirepository-2.0 0`, `libgio-2.0 0`, `libglib-2.0 0`, `libgmodule-2.0 0`,
  `libgobject-2.0 0`, `libgthread-2.0 0` (all `libglib2.0-0t64 >= 2.80.0`),
  `libduktape 207 libduktape207 (>= 2.7.0+tests)`,
  `libgirepository-1.0 1 libgirepository-1.0-1 (>= 1.80.1)`,
  `libpolkit-gobject-1 0 libpolkit-gobject-1-0 (>= 124)`,
  `libpolkit-agent-1 0 libpolkit-agent-1-0 (>= 124)` (agent is built but not
  staged; mapping recorded for the built artifact).
- Prior T53 sysroot/shlibs entries and T53 artifacts were preserved; T53's
  helper/patches/report are already integrated in the workspace git state
  (current tracked diff is only the 11 T58 shlibs lines).

## Commands, logs, and workarounds

### 1. libffi 3.4.6-1build1 — already present, verified

- Evidence: `data/processed/w3-build/libffi/libffi8_3.4.6-1build1_loong64.deb`
  and `libffi-dev_3.4.6-1build1_loong64.deb` (built earlier; log
  `reports/work/w3-extra-libffi.log` rc=0); target sysroot has
  `usr/include/loongarch64-linux-gnu/ffi.h`, `ffi.h`, `libffi.so*`,
  `libffi.pc` (`pkg-config --modversion libffi` = 3.4.6), and
  `target-shlibs.local` has `libffi 8 libffi8`. No T58 rebuild/staging was
  needed (and none done).

### 2. glib2.0 2.80.0-6ubuntu3.10

```sh
GIROOT=$PWD/data/processed/w3-build/gobject-introspection/tools/root
GIBIN=$PWD/data/processed/w3-build/gobject-introspection/tools/bin
PATH="$GIROOT/usr/bin:$GIBIN:$PATH" \
PERL5LIB="$GIROOT/usr/share/perl5" \
PYTHONPATH="$GIROOT/usr/lib/python3/dist-packages:$GIROOT/usr/lib/x86_64-linux-gnu/gobject-introspection" \
W3_ARCH_ONLY=1 DEB_BUILD_PROFILES="nocheck nodoc nogir noinsttest" \
W3_LOG=$PWD/reports/work/w3-extra-glib2.0.log W3_JOBS=3 \
  scripts/bootstrap/build-w3-simple.sh glib2.0:2.80.0-6ubuntu3.10
```
- `w3-extra-glib2.0.log`: `===== EXIT glib2.0 rc=0 =====`.
- Patch [`patches/glib2.0/0001-bootstrap-no-dh-sequence-gnome.patch`](../../patches/glib2.0/0001-bootstrap-no-dh-sequence-gnome.patch):
  removed the `dh-sequence-gnome` Build-Depends line. Host has no
  `/usr/share/perl5/Debian/Debhelper/Sequence/gnome.pm`; glib's rules only have
  an empty `override_dh_gnome_clean:` (no gnome commands needed).
- Built with `W3_ARCH_ONLY=1` (`-B`), `nocheck nodoc nogir noinsttest`:
  - `nogir`: `gir1.2-glib-2.0`, `gir1.2-glib-2.0-dev`, `gir1.2-girepository-3.0*`
    packages excluded; rules set `-Dintrospection=disabled`, so **no GIR/typelib
    generation** and no `g-ir-scanner` host dependency for glib.
  - `nodoc`: `-Dman-pages=disabled`, `-Ddocumentation=false`, no xsltproc/xmllint;
    `dh_installman` skipped (all `.manpages` handling off; this is why we use
    `.install` files/repairs where links exist).
  - `noinsttest`/`nocheck`: tests package/tests skipped; `libglib2.0-data`
    (arch-all), `libglib2.0-doc`, `libglib2.0-tests`, `libglib2.0-udeb` not built.
- Staged 6 debs; actual shlibs mappings appended (6 entries above). Dev tree
  includes `glib-2.0.pc` 2.80.0, `gio-2.0.pc`, `gio-unix-2.0.pc`,
  `girepository-2.0.pc` (2.80.0), headers under `usr/include/glib-2.0/`.

### 3. gobject-introspection 1.80.1-1

```sh
GI=$PWD/data/processed/w3-build/gobject-introspection; TOOLS=$GI/tools
PYDEV=$TOOLS/pydev
PATH="$TOOLS/bin:$TOOLS/root/usr/bin:$PATH" \
PERL5LIB="$TOOLS/root/usr/share/perl5" \
PYTHONPATH="$TOOLS/root/usr/lib/python3/dist-packages:$TOOLS/root/usr/lib/x86_64-linux-gnu/gobject-introspection" \
CPATH="$PYDEV/root/usr/include/python3.12:$PYDEV/root/usr/include" \
W3_ARCH_ONLY=1 DEB_BUILD_PROFILES="nocheck nodoc nogir" \
W3_LOG=$PWD/reports/work/w3-extra-gobject-introspection-retry2.log W3_JOBS=3 \
  scripts/bootstrap/build-w3-simple.sh gobject-introspection:1.80.1-1
```
- Patch [`patches/gobject-introspection/0001-bootstrap-disable-cairo-tests.patch`](../../patches/gobject-introspection/0001-bootstrap-disable-cairo-tests.patch):
  `-Dcairo=disabled` (target `cairo.pc` absent; cairo is only for tests) and an
  `execute_after_dh_install` hook that adds
  `_giscanner.cpython-312-$(DEB_HOST_MULTIARCH).so -> _giscanner.cpython-312-x86_64-linux-gnu.so`
  in `gobject-introspection-bin` (see Python caveat below).
- Logs:
  - `w3-extra-gobject-introspection.log` — configure failed `C header 'Python.h'
    not usable`: host lacks python3-dev; extracted Ubuntu amd64 Python 3.12.3 dev
    headers, but `pyconfig.h` dispatches to
    `<loongarch64-linux-gnu/python3.12/pyconfig.h>`, which the amd64 package does
    not provide. Synthesized a `loongarch64-linux-gnu/python3.12/pyconfig.h`
    under workspace `tools/pydev/root/usr/include/` from the amd64 pyconfig
    (multiarch strings changed to loongarch64; X87 asm flag disabled) and added
    the include dirs to `CPATH`.
  - `w3-extra-gobject-introspection-retry.log` — compiled all 75 targets; failed
    at `debian/extra-substvars`: `dpkg-query -s libffi-dev:loong64` fails because
    target packages are staged in sysroot, not installed in the host dpkg DB.
    Added workspace `tools/bin/dpkg-query` translating
    `libffi-dev:loong64` → host `libffi-dev:amd64` (same `Depends: libffi8`),
    and a `x86_64-linux-gnu-gcc` wrapper adding extracted amd64
    `libelf-dev`/`libelf1t64` headers/libs for the native
    `deb-elf-get-needed-for-build` helper.
  - `w3-extra-gobject-introspection-retry2.log` — `===== EXIT gobject-introspection
    rc=0 =====`; 4 debs.
- Other workspace tools added: extracted amd64 `gobject-introspection` +
  `gobject-introspection-bin` (host `g-ir-scanner` — verified
  `g-ir-scanner 1.80.1`; `gir.pm` sequence and `dh_girepository`),
  `python3-mako`, `python3-markupsafe`, `libpython3.12-dev`, `python3.12-dev`,
  `libpython3.12t64`, `libelf-dev`, `libelf1t64`; qemu wrappers
  `qemu-loong64`/`qemu-loongarch64` pointing at host
  `/usr/bin/qemu-loong64-static` (GI rules use `qemu-$(DEB_HOST_ARCH)` =
  `qemu-loong64`); `python3-config` helper. Host Python 3.12.3 dev headers were
  only available as extracted amd64 packages — there are no target python3.12
  headers in the sysroot.
- Built with `W3_ARCH_ONLY=1`, `nogir`: rules set
  `-Dbuild_introspection_data=false` when no `gir1.2-%` packages are built, so
  `gir1.2-freedesktop*`, `gir1.2-girepository-2.0*` and the `libgirepository1.0-dev`
  metapackage are not built; installed `gobject-introspection` (target
  `g-ir-compiler`/`g-ir-generate`/`g-ir-inspect`, wrappers and cross .ini),
  `gobject-introspection-bin` (host-style `/usr/bin/g-ir-scanner`, giscanner
  Python/extension), `libgirepository-1.0-1` (shlibs `libgirepository-1.0 1`) and
  `libgirepository-1.0-dev` (headers `usr/include/gobject-introspection-1.0/girepository.h`,
  `gobject-introspection-1.0.pc` version 1.80.1). `-Ddoctool=enabled` worked
  with workspace mako/markupsafe on `PYTHONPATH`; docs/manpages skipped under
  `nodoc` (except the repair), `-Dgtk_doc=false`.
- **Caveat:** `_giscanner` is a target-architecture shared extension built with
  amd64 `pyconfig.h` headers (synthesized loongarch variant), producing filename
  `_giscanner.cpython-312-x86_64-linux-gnu.so`; the compatibility symlink with
  the expected `loongarch64-linux-gnu` suffix is installed in the deb/sysroot.
  It is Python 3.12 x86_64-header ABI; target Python 3.12 runtime behavior was
  **not** exercised (no target Python runtime in sysroot/no qemu run). Treat
  target GI tooling as build-time development tooling, not runtime-validated.

### 4. duktape 2.7.0+tests-0ubuntu3

```sh
REPO=$PWD
W3_ARCH_ONLY=1 W3_LOG=$REPO/reports/work/w3-extra-duktape.log W3_JOBS=3 \
  scripts/bootstrap/build-w3-simple.sh duktape:2.7.0+tests-0ubuntu3
```
- `w3-extra-duktape.log`: `===== EXIT duktape rc=0 =====`.
- 3 debs: `duktape`, `duktape-dev`, `libduktape207`. Staged `libduktape207` +
  `duktape-dev` (2 pkg/13 files); CLI `duktape` not staged. Actual shlibs
  `libduktape 207 libduktape207 (>= 2.7.0+tests)` appended. `duktape.pc`
  version 2.2.0 (upstream pkg-config version), header `duktape.h`.

### 5. policykit-1 124-2ubuntu1.24.04.4

```sh
X=$PWD/data/processed/w3-build/policykit-1/tools
PATH="$X/bin:$PATH" W3_ARCH_ONLY=1 DEB_BUILD_PROFILES="nocheck nodoc" \
W3_LOG=$PWD/reports/work/w3-extra-policykit-1-retry2.log W3_JOBS=3 \
  scripts/bootstrap/build-w3-simple.sh policykit-1:124-2ubuntu1.24.04.4
```
- Patch (untracked, history in one file)
  [`patches/policykit-1/0001-bootstrap-no-gir-no-tests-systemd-dirs.patch`](../../patches/policykit-1/0001-bootstrap-no-gir-no-tests-systemd-dirs.patch):
  - `debian/control`: remove `dh-sequence-gir`, `gir1.2-gio-2.0-dev`,
    `gobject-introspection (>= 1.78.1-9~)` Build-Depends; remove the
    `gir1.2-polkit-1.0` binary package stanza; remove `gir1.2-polkit-1.0`
    Depends and `${gir:Depends}`/`Provides` from `libpolkit-gobject-1-dev` and
    `libpolkit-agent-1-dev`.
  - `debian/libpolkit-*-dev.install`: drop `usr/share/gir-1.0/Polkit*.gir`;
    `debian/rules`: `-Dintrospection=false`, `-Dtests=false`, remove
    `--cross-file=$(DEB_HOST_GNU_TYPE)-gobject-introspection.ini`; keep
    `-Dman=true`.
  - `meson.build`: replace `dependency('systemd').get_pkgconfig_variable(...)`
    for `systemdsystemunitdir`/`sysusers_dir` with fixed
    `/usr/lib/systemd/system` and `/usr/lib/sysusers.d` (the shared cross
    pkg-config wrapper prefix these `--variable` values with the sysroot, which
    misdirected `polkit.service`/`polkit.conf` under
    `debian/tmp/data/.../target-sysroot/...` and failed `dh_install`).
  - `dh $@ --with xml-core` kept: host has `xml_core.pm` and
    `/usr/bin/dh_installxmlcatalogs` (xml-core installed); works.
- Logs:
  - `w3-extra-policykit-1.log` — meson configured (introspection=false,
    man=false then, tests=false), then `polkit-pkla-compat` configure failed
    `cannot find xsltproc`.
  - `w3-extra-policykit-1-retry.log` — with workspace xsltproc, configured and
    installed (`man=true` now), then `dh_install` failed: polkit man pages
    (pkaction/pkcheck/pkttyagent/polkit/polkitd/pkexec) were missing because
    `-Dman=false` and systemd unit/sysusers paths were under the sysroot path
    (purged by `dh_install` scanning `debian/tmp`).
  - `w3-extra-policykit-1-retry2.log` — `===== EXIT policykit-1 rc=0 =====`;
    8 debs.
- Workspace xsltproc: extracted amd64 `xsltproc` 1.1.39 and all-arch
  `docbook-xsl` 1.79.2 to `policykit-1/tools/root`; wrapper
  `policykit-1/tools/bin/xsltproc` rewrites
  `http://docbook.sourceforge.net/release/xsl/current/...` to the workspace
  `docbook-xsl` tree. Verified standalone generation for
  `polkit-pkla-compat/docs/pkla-admin-identities.xml` and used for both polkit
  docs/man and `polkit-pkla-compat` (configure hard-requires xsltproc; upstream
  Makefile uses the DocBook URL with `-nonet`). The XML DTD fetch emits a
  harmless `-nonet` warning but generation exits 0. Host `libxslt1.1`/`libxml2`
  runtimes are installed.
- Host `intltool` is absent; meson and `polkit-pkla-compat` configure did not
  invoke it. `xsltproc`/`docbook-xsl` remain in Build-Depends but effectively
  used from the workspace tool tree.
- 8 debs: `libpolkit-gobject-1-0`, `libpolkit-gobject-1-dev`,
  `libpolkit-agent-1-0`, `libpolkit-agent-1-dev`, `pkexec`, `policykit-1`,
  `polkitd`, `polkitd-pkla`. Staged only the requested library pair:
  `libpolkit-gobject-1-0` + `libpolkit-gobject-1-dev` (2 packages / 34 files);
  others not staged. Man pages and `pkla` tools are present in the unstaged
  binaries; no GIR/typelib is built.

### Verification of `libpolkit-gobject-1-dev` chain and semantics

- `pkg-config --modversion polkit-gobject-1` → **124**; `--cflags --libs` resolves
  the full `Requires` chain (`gio-2.0 >= 2.30.0`, `gio-unix-2.0 >= 2.30.0`,
  `glib-2.0 >= 2.30.0`) to target sysroot paths; target versions verified:
  `glib-2.0` 2.80.0, `gio-2.0` 2.80.0, `gio-unix-2.0` 2.80.0,
  `gobject-introspection-1.0` 1.80.1, `girepository-2.0` 2.80.0, `duktape` 2.2.0.
- `polkit-gobject-1.pc`: `prefix=/usr`, `includedir=${prefix}/include`,
  `libdir=${prefix}/lib/loongarch64-linux-gnu`,
  `Cflags: -I${includedir}/polkit-1`, `Libs: -L${libdir} -lpolkit-gobject-1`.
- Compile/link test (`/tmp/polkit-test.c` includes `<polkit/polkit.h>` and calls
  `polkit_authority_get_sync`) with `loongarch64-linux-gnu-gcc` + target
  pkg-config flags + `-L$S/usr/lib/loongarch64-linux-gnu`: **rc=0**, output
  `ELF64 Machine: LoongArch`; NEEDED includes `libpolkit-gobject-1.so.0`,
  `libgobject-2.0.so.0`, `libglib-2.0.so.0`. Runtime NEEDED of the library:
  `libgio-2.0.so.0`, `libgobject-2.0.so.0`, `libglib-2.0.so.0`,
  `libsystemd.so.0`, `libc.so.6`, `ld-linux-loongarch-lp64d.so.1` — all present
  in sysroot (libsystemd.so.0 verified).
- Dev file existence: `usr/include/polkit-1/polkit/polkit.h`,
  `usr/lib/loongarch64-linux-gnu/libpolkit-gobject-1.so`,
  `usr/lib/loongarch64-linux-gnu/pkgconfig/polkit-gobject-1.pc` (all present).
- `libpolkit-gobject-1-dev` built deb metadata: `Depends: libglib2.0-dev,
  libpolkit-gobject-1-0 (= 124-2ubuntu1.24.04.4)`; no `gir1.2-polkit-1.0`
  dependency and no `${gir}` substvars (deliberate reduction).

## Audit results

- T58 helper additions: **625/625** log paths present; repair adds 1 more
  (`g-ir-inspect.1.gz`) → 626/626 present.
- T58 added ELF audit (ELF magic on regular files): **30 ELF files, 30 LoongArch,
  0 non-LoongArch** (the earlier naive `.so`-substring count included two
  `*-gdb.py` text files; excluded by magic check).
- T58-staged deb `DEBIAN/shlibs` coverage: **9/9** non-udeb mappings present in
  `target-shlibs.local` (extra `libpolkit-agent-1` mapping is for the built but
  unstaged agent package).
- Sysroot broken symlinks: **8**, all pre-existing unrelated docs
  (`libmpfr-dev` 5, `liblzma-dev` 3). T53's libpng symlink remains fixed; T58's
  `g-ir-inspect.1.gz` symlink repaired by the appended manpage; GI `_giscanner`
  symlink resolves.
- Dev/header probe: `glib.h`, `duktape.h`, `gobject-introspection-1.0/girepository.h`,
  `polkit-1/polkit/polkit.h`, GI `g-ir-scanner`, duktape/glib/polkit `.pc` all
  present; pkg-config and link test above pass.
- Not verified here (explicit): running target GI tooling/target Python 3.12
  under qemu; full systemd UEFI build; actual target rootfs package
  installation for GIR/runtime-only packages.

## Feature reductions / deviations

| Component | Reduction / workaround | Impact / restoration |
|---|---|---|
| libffi | pre-existing, not rebuilt | none |
| glib2.0 | `nogir` (no GIR/typelib; no gir1.2-glib-2.0/-dev, no gir1.2-girepository-3.0); `nodoc` (no docs/man); `noinsttest`/`nocheck` (no tests); `-B` (no arch-all `libglib2.0-data`/doc/tests/udeb); `dh-sequence-gnome` removed from Build-Depends (host lacks gnome addon; unneeded) | C headers/libs/pkgconfig complete; GIR consumers not satisfiable; `libglib2.0-bin` metadata still depends on unstaged `libglib2.0-data` (arch-all) |
| gobject-introspection | `nogir` (no `gir1.2-freedesktop*`, `gir1.2-girepository-2.0*`, `libgirepository1.0-dev` metapackage; `-Dbuild_introspection_data=false`); `-Dcairo=disabled` (no cairo tests/support; target cairo absent); `nodoc` (no doc/manpages except repaired `g-ir-inspect.1.gz`); target `_giscanner` extension built with host-pyconfig-derived headers and x86_64 suffix + compatibility symlink | target runtime/dev libraries, `g-ir-*` tools, headers and `gobject-introspection-1.0.pc` available for build sysroot; target GI Python tooling has Python-3.12 ABI caveat and no GIR data |
| duktape | CLI `duktape` built not staged | `libduktape207` + dev headers/pc staged (sufficient for polkit) |
| policykit-1 | `-Dintrospection=false`; `gir1.2-polkit-1.0` package removed and GIR deps/Provides/GIR files removed from both dev packages; `-Dtests=false`; `-Dgtk_doc=false` (via nodoc); `-Dman=true` (workspace xsltproc/docbook-xsl); fixed systemd unit/sysusers dirs in `meson.build`; removed GI cross-file flag | `libpolkit-gobject-1-dev` C dev + pc + runtime work; `gir1.2-polkit-1.0` and GIR discovery unavailable; `libpolkit-agent-1-*`, `polkitd`, `polkitd-pkla`, `pkexec`, `policykit-1` built but not staged |
| target tools | host Python dev/libelf/docutils/mako etc. supplied as extracted amd64 workspace packages; synthetic loongarch pyconfig; qemu wrappers | no host installs; target Python 3.12 headers not in sysroot; GI tool runtime untested |

## Remaining blockers / missing (exact)

1. **GIR/introspection chain intentionally not built.** Specifically:
   - glib2.0 built `nogir`, so no `gir1.2-glib-2.0`, `gir1.2-glib-2.0-dev`,
     `gir1.2-girepository-3.0`, `gir1.2-girepository-3.0-dev`.
   - gobject-introspection built `nogir`/`-Dbuild_introspection_data=false`, so
     no `gir1.2-freedesktop`, `gir1.2-freedesktop-dev`,
     `gir1.2-girepository-2.0`, `gir1.2-girepository-2.0-dev`,
     `libgirepository1.0-dev` metapackage.
   - policykit-1 built `-Dintrospection=false` with `gir1.2-polkit-1.0` package
     and dev deps removed, so no `gir1.2-polkit-1.0` (.gir/.typelib) and
     `libpolkit-gobject-1-dev` does not depend on/provide GIR data.
   - Concrete host-tooling gaps for restoring GIR: host lacks target
     `python3.12-dev` headers (we have only synthetic amd64-derived pyconfig);
     `gir.pm`/`dh_girepository`/host `g-ir-scanner` exist only in the workspace
     extraction; target GI cross-file installed under sysroot points to
     `/usr/bin/loongarch64-linux-gnu-g-ir-*` absolute paths not present on the
     host; target GI `_giscanner` ABI is a synthetic cross build; no target
     Python runtime validation. Full GIR would require rebuilding glib with
     `--cross-file` + GIR and GI with `gir1.2-glib-2.0-dev` etc. plus workspace
     wrappers/cross-file adjustments.
2. **Arch-all / extra packages not built/staged** (by `-B`/profiles):
   `libglib2.0-data` (runtime dependency of `libglib2.0-bin`),
   `libglib2.0-doc`, `libglib2.0-tests`, `libglib2.0-udeb`,
   `libgirepository1.0-doc`, `libgirepository1.0-dev` metapackage,
   `gobject-introspection` docs, `gir1.2-*`, `policykit-1-doc`,
   `libpolkit-agent-1-0`/`libpolkit-agent-1-dev`, `polkitd`, `polkitd-pkla`,
   `pkexec`, `policykit-1` runtime binaries. (Build sysroot for systemd needs the
   libs/dev files; rootfs/ISO staging may need these runtime packages.)
3. **`libnss-mymachines` needs `systemd-container`** from the full non-stage1
   systemd build — owned by systemd-eng; not built here.
4. **GI target tool runtime deps not staged** (`gcc-loongarch64-linux-gnu`,
   `binutils-loongarch64-linux-gnu`, `python3-mako`, `python3-markdown`,
   `python3-setuptools`, etc. from the target `gobject-introspection` metadata);
   not needed for library/dev closure but needed if running GI tools in the
   target rootfs.
5. **No QEMU/target runtime validation** of GI tools or target Python; only
   build/dev/pkg-config/link semantics verified.

## Next steps for systemd-eng / lead

- The target sysroot now has `libglib2.0-dev` + `glib-2.0.pc` (2.80.0),
  `libgirepository-1.0-dev` + `gobject-introspection-1.0.pc` (1.80.1),
  `libduktape207` + `duktape-dev`, and **`libpolkit-gobject-1-dev`** +
  `libpolkit-gobject-1-0` + `polkit-gobject-1.pc` (124). Rebuild full/UEFI
  systemd against the updated sysroot using the normal W3 flow (no full systemd
  build was done in T58); ensure `TARGET_SYSROOT`/target pkg-config wrapper is
  active as in T53.
- If systemd/rootfs needs polkit runtime daemon/tools or arch-all glib data,
  build/stage `libglib2.0-data`, `libpolkit-agent-1-0`/`-dev`, `polkitd`,
  `polkitd-pkla`, `pkexec`, `policykit-1` (built debs already exist in
  `data/processed/w3-build/policykit-1` / `glib2.0` may need `-A`/full build for
  arch-all).
- If GIR/introspection is required later, do the separate restore path:
  unapply
  [`patches/policykit-1/0001-bootstrap-no-gir-no-tests-systemd-dirs.patch`](../../patches/policykit-1/0001-bootstrap-no-gir-no-tests-systemd-dirs.patch)
  (or rebuild from original control/rules/installs), rebuild glib2.0 without
  `nogir` and GI without `nogir` with workspace host GI tools and qemu wrappers,
  then build policykit-1 with `-Dintrospection=true`, `dh-sequence-gir`, and
  `gir1.2-gio-2.0-dev`/`gir1.2-glib-2.0-dev`. Otherwise keep the documented
  reduction (systemd's C dependency on `polkit-gobject-1` works).
- Build `systemd-container` for `libnss-mymachines` in the systemd full build;
  accepted T57 artifacts and previous T53 sysroot entries were untouched.

## Files changed/added by T58

Tracked modification (uncommitted):
- `reports/work/toolchain-cross-bin/target-shlibs.local` — 11 added lines
  (T58 section comment + 10 shlibs mappings; T53 changes already integrated).

New untracked (lead to review/commit as desired):
- `reports/work/m2-systemd-uefi-deps2-report.md` (this report)
- `reports/work/m2-uefi-deps2-artifacts.tsv`
- `reports/work/m2-uefi-deps2-sources.tsv`
- `reports/work/m2-uefi-deps2-fetch.log`
- `reports/work/m2-uefi-deps2-sysroot-additions.log`
- `patches/glib2.0/0001-bootstrap-no-dh-sequence-gnome.patch`
- `patches/gobject-introspection/0001-bootstrap-disable-cairo-tests.patch`
- `patches/policykit-1/0001-bootstrap-no-gir-no-tests-systemd-dirs.patch`
- Build artifacts/source trees under `data/processed/w3-build/{glib2.0,gobject-introspection,duktape,policykit-1}`,
  target sysroot additions/repair, and workspace tool extractions under those
  dirs (`tools/`).
- Build logs `reports/work/w3-extra-glib2.0.log`,
  `w3-extra-gobject-introspection{,-retry,-retry2}.log`,
  `w3-extra-duktape.log`, `w3-extra-policykit-1{,-retry,-retry2}.log`
  (gitignored), plus pre-existing `w3-extra-libffi.log` referenced.

No commits, no README/docs/handoff edits, no systemd/rootfs/ISO modifications,
no host package installs.

## Resumable state

- No build is mid-flight. All T58 builds either finished rc=0 or failed with
  logs and fixes documented above. The only intentional functional gap is the
  GIR/introspection reduction; the C dev/runtime/pkg-config chain for
  `libpolkit-gobject-1-dev` is complete and verified.
