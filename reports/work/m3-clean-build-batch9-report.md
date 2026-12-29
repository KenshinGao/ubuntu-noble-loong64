# M3 T81 — batch 9: arch-only-satisfied sources with `-B`

Date: 2026-12-28 (T81 window ~04:31–04:35 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** advance beyond the closed 37/37 full-satisfied set by clean-building
five of the eleven T69 arch-only-satisfied-but-not-full sources using
`dpkg-buildpackage -B` (arch-only binary semantics) and the T80/T77
`-isystem` harness. This is partial clean-build coverage, **not** a full M3
clean closure or release claim.

Constraints observed: build host only; **no host package installs**, no
SSH/BMC/kexec, no host QEMU, no git mutations/commits, no docs/README/handoff
edits, no candidate/ISO changes. No writes were made to T62/T67b/T70/
T64-attempt4/T59/T52/T53/T58 artifacts, canonical shared
`target-sysroot`/`target-shlibs`, or T69/T71/T72/T73/T74/T75/T76/T77/T78/T79/
T80 outputs. T81 outputs are new files under `reports/work/t81-*`,
`data/processed/m3-t81-clean/`, and `scripts/test/m3-*`.

## 1. Headline results

| Item | Exact result |
|---|---:|
| Remaining T69 arch-only-satisfied-but-not-full sources | **11** |
| T81 selected sources | **5**: `bzip2`, `gzip`, `libgpg-error`, `libassuan`, `npth` |
| T81 clean-build results | **5 / 5 SUCCESS** using `-B`; all `check_arch_only_rc=0`, `build_rc=0` |
| Full `dpkg-checkbuilddeps` | `check_rc=1` for all 5, only Build-Depends-Indep/doc/mingw gaps (expected under arch-only semantics) |
| Local-rule status | All 5 T72 `rules_diff=no`, no `patches/<source>/`; no local patches/series applied |
| Clean debs produced | **11** |
| Clean debs matching T62 package names/versions | **6** (`bzip2`, `libbz2-1.0`, `gzip`, `libgpg-error0`, `libassuan0`, `libnpth0t64`) |
| Clean debs outside T62 closure | **5** (`libbz2-dev`, `libgpg-error-dev`, `gpgrt-tools`, `libassuan-dev`, `libnpth0-dev`) |
| Byte-identical T62 matches | **3** (`libgpg-error0`, `libassuan0`, `libnpth0t64`) |
| Clean ELF audit | **9 ELF files total; 0 non-LoongArch** |
| Target header style | **`-isystem` for all 5**; no `-I` fallback |
| `-d` used | **No** |
| Cumulative clean sources (T69–T80 + T81, excluding T73 zero) | **42 / 81** |
| Cumulative T62 package matches | **46 / 140** |
| Cumulative clean debs / extras / byte-identical | **109 / 63 / 21** |
| T69 arch-only-satisfied remaining unbuilt | **6 / 11** |
| T69 arch-only Build-Depends-blocked remaining | **33 / 81** |
| Full-satisfied sources clean-built | **37 / 37** (unchanged) |
| Full M3 clean closure | **No** |

Key findings:

1. **All five selected arch-only sources build successfully with `-B` and no
   `-d`.** Their full Build-Depends checks fail only on
   Build-Depends-Indep/doc/mingw entries; `dpkg-buildpackage -B` skips those
   and builds the arch-dependent packages cleanly.
2. **Three matched packages are byte-identical** (`libgpg-error0`,
   `libassuan0`, `libnpth0t64`). `bzip2`, `libbz2-1.0`, and `gzip` differ only
   in `Depends`/`Pre-Depends` using `libc6` vs `libc6:loong64`.
3. **No T72 local-rule source was silently used.** All five are T72
   `rules_diff=no` and have no local `patches/<source>/` directory; no patch
   series was applied.
4. **Coverage advances to 42/81 sources**, while full-satisfied remains
   37/37 and arch-only-satisfied is 42/48. Six arch-only-satisfied sources
   remain, and 33/81 T69 arch-only Build-Depends-blocked sources remain.

## 2. Selection and preflight

T81 selected five of the 11 T69 arch-only-satisfied-but-not-full sources:

| source | version | full check | full missing | arch-only check |
|---|---|---|---|---:|
| `bzip2` | `1.0.8-5.1ubuntu0.1` | rc=1 | `docbook-xml docbook2x xsltproc` | rc=0 |
| `gzip` | `1.12-1ubuntu3` | rc=1 | `mingw-w64` | rc=0 |
| `libgpg-error` | `1.47-3build2.1` | rc=1 | `mingw-w64` | rc=0 |
| `libassuan` | `2.5.6-1build1` | rc=1 | `libgpg-error-mingw-w64-dev mingw-w64` | rc=0 |
| `npth` | `1.6-3.1build1` | rc=1 | `mingw-w64` | rc=0 |

All full check failures are Build-Depends-Indep/doc/mingw requirements; the
arch-only `-B` checks return rc=0. All five have T72 `rules_diff=no`, no
`patches/<source>/`, and no local patch files.

Remaining 6 arch-only-satisfied-but-not-full sources:

| source | full missing | T72 rules | patchdir |
|---|---|---|---|
| `debconf` | `perl python3` | no | no |
| `gnutls28` | `gtk-doc-tools texlive-latex-base texlive-plain-generic` | no | no |
| `libgcrypt20` | `libgpg-error-mingw-w64-dev mingw-w64 texlive-latex-base texlive-plain-generic` | no | no |
| `libtasn1-6` | `gtk-doc-tools texlive-latex-base` | no | no |
| `tzdata` | `python3 (>= 3.9) python3-natsort python3-polib` | no | no |
| `xz-utils` | `doxygen` | no | no |

`sed` is already clean-built (T80) and is full-satisfied, not part of this
arch-only-satisfied remainder. `libpsl`/`libdeflate` are not T69 source-set
entries.

## 3. Harness and exact commands

Runner: `scripts/test/m3-clean-build-t81-isystem.sh`, a T81 copy of the T80/
T77 `-isystem` harness with the build command changed to
`dpkg-buildpackage --admindir=<temp> -a loong64 -B -uc -us -j2` (arch-only
binary build) and no `-d`/`-nc`. It retains the optional-series capability but
**no series was used** for T81.

For each source:

- fresh `dpkg-source --no-check -x <dsc>
  data/processed/m3-t81-clean/<source>/src`
- temporary dpkg admin = host status with target package names shadowed plus
  T69's 221-package reconstructed target status; `--admindir` passed to
  checks and `dpkg-buildpackage`; no canonical target sysroot/shlibs writes
- explicit `CC=loongarch64-linux-gnu-gcc`,
  `CXX=loongarch64-linux-gnu-g++`
- `DEB_BUILD_PROFILES="nocheck nodoc"`,
  `DEB_BUILD_OPTIONS="nocheck nodoc"`
- target headers:
  `DEB_CPPFLAGS_APPEND="-isystem $TARGET_SYSROOT/usr/include
  -isystem $TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"`
  plus target `-L`/`-Wl,-rpath-link`
- `dpkg-buildpackage --admindir=<temp> -a loong64 -B -uc -us -j2`
  with **no `-d`, no `-nc`**
- no host installs; no canonical target sysroot/shlibs writes

Exact command/log evidence: `reports/work/t81-clean-build-commands.txt`.
All logs record `include_style: isystem`; verifier summary has
`sources_needing_include_fallback=[]`.

## 4. Per-source results

### 4.1 bzip2

- `check_rc=1` (full missing `docbook-xml docbook2x xsltproc`),
  `check_arch_only_rc=0`, `build_rc=0`; 3 debs: `bzip2`, `libbz2-1.0`,
  `libbz2-dev`. Log: `reports/work/t81-clean-bzip2.log`.
- T62 matches:
  - `bzip2`: clean SHA256
    `f58772a3a584e96a2df16c91b983487a8c2409f91b655778c8ce1331ec6b0adb`
    vs reference `c68fd9ba2af21f39e1c5438f4af40e390cba10558efad0f4d4d4d34b48086c77`;
    **not byte-identical**; file list yes; ELF EXEC LoongArch; size 89/89.
    Only control difference: `Depends` clean
    `libbz2-1.0 (= 1.0.8-5.1ubuntu0.1), libc6 (>= 2.39)` vs ref
    `..., libc6:loong64 (>= 2.39)`.
  - `libbz2-1.0`: clean SHA256
    `df85bd189bf10f6c261d47943a9f2aeafa6991c6872b0e5818283843fa7d74a1`
    vs reference `09a43b731042bdf58a9e76df6ed07a85415aa9cda59a886aa8d13bbc792fc6e7`;
    **not byte-identical**; file list yes; shlibs same
    (`libbz2 1.0 libbz2-1.0`); ELF DYN LoongArch; size 103/103;
    only `Depends` `libc6` vs `libc6:loong64`.
- Extra: `libbz2-dev` (no ELF).

### 4.2 gzip

- `check_rc=1` (full missing `mingw-w64`), `check_arch_only_rc=0`,
  `build_rc=0`; 1 deb: `gzip`. Log:
  `reports/work/t81-clean-gzip.log`.
- T62 match `gzip`: clean SHA256
  `0a32cfe4a4a741c959492e59f5c1db96053a2445af4dd0a43e489b06b247bee4`
  vs reference `f264e8bb04f5790ffc8abb36cd8afcc786f49e027f33a9e26d06ef06f4c5a8ff`;
  **not byte-identical**; file list yes; ELF EXEC LoongArch; size 235/235.
  Only control difference: `Pre-Depends` `libc6 (>= 2.39)` vs
  `libc6:loong64 (>= 2.39)`; `Depends` same
  (`dpkg (>= 1.15.4) | install-info`).
- No extras.

### 4.3 libgpg-error

- `check_rc=1` (full missing `mingw-w64`), `check_arch_only_rc=0`,
  `build_rc=0`; 3 debs: `libgpg-error0`, `libgpg-error-dev`,
  `gpgrt-tools`. Log: `reports/work/t81-clean-libgpg-error.log`.
- T62 match `libgpg-error0`: clean/reference SHA256
  `9f51c6a7f0812f2665362883a61b85f4563fe3b7cb48dc3e95dc0433dacf1104`;
  **byte-identical**; file list yes; shlibs same
  (`libgpg-error 0 libgpg-error0 (>= 1.47)`; udeb line same); ELF DYN
  LoongArch; size 198/198.
- Extras: `libgpg-error-dev` (no ELF), `gpgrt-tools` (2 ELF, EXEC).

### 4.4 libassuan

- `check_rc=1` (full missing
  `libgpg-error-mingw-w64-dev mingw-w64`), `check_arch_only_rc=0`,
  `build_rc=0`; 2 debs: `libassuan0`, `libassuan-dev`. Log:
  `reports/work/t81-clean-libassuan.log`.
- T62 match `libassuan0`: clean/reference SHA256
  `452b66c5f7a2434b8ec71b092c4afa5c9999c496ec91fd4720ae3d38c8d4d7d9`;
  **byte-identical**; file list yes; shlibs same
  (`libassuan 0 libassuan0 (>= 2.5.6)`); ELF DYN LoongArch; size 104/104.
- Extra: `libassuan-dev` (no ELF).

### 4.5 npth

- `check_rc=1` (full missing `mingw-w64`), `check_arch_only_rc=0`,
  `build_rc=0`; 2 debs: `libnpth0t64`, `libnpth0-dev`. Log:
  `reports/work/t81-clean-npth.log`.
- T62 match `libnpth0t64`: clean/reference SHA256
  `21fb91973239aaa358d72123b304b230c40e62eb15529ee780f53bdde2541d8d`;
  **byte-identical**; file list yes; shlibs same
  (`libnpth 0 libnpth0t64 (>= 1.6)`); ELF DYN LoongArch; size 38/38.
- Extra: `libnpth0-dev` (no ELF).

### 4.6 Comparison summary

| source | T62 package(s) | byte-identical | control difference | file list | shlibs | ELF |
|---|---|---|---|---|---|---|
| `bzip2` | `bzip2`, `libbz2-1.0` | no (both) | `Depends` `libc6` vs `libc6:loong64` | same | same for lib | EXEC/DYN LoongArch |
| `gzip` | `gzip` | no | `Pre-Depends` `libc6` vs `libc6:loong64` | same | n/a | EXEC LoongArch |
| `libgpg-error` | `libgpg-error0` | **yes** | none | same | same | DYN LoongArch |
| `libassuan` | `libassuan0` | **yes** | none | same | same | DYN LoongArch |
| `npth` | `libnpth0t64` | **yes** | none | same | same | DYN LoongArch |

Extras outside T62's 140-package closure:
`libbz2-dev`, `libgpg-error-dev`, `gpgrt-tools`, `libassuan-dev`,
`libnpth0-dev`.

All matched packages have identical file lists and matching shlibs where
applicable. All T81 clean ELF is LoongArch: **9 ELF files total, 0
non-LoongArch**.

## 5. Standardized `-isystem` outcome

- All five T81 arch-only final builds used `-isystem` with no `-I` fallback,
  explicit target CC/CXX, T69 status, profiles `nocheck,nodoc`, and no `-d`.
- T74–T81 now total **34 sources** clean-built under the `-isystem` harness
  in the recent batches. Earlier T69/T71/T72 outputs remain unchanged and
  were not re-tested under `-isystem`.

## 6. Cumulative coverage and remaining blockers

| Batch | Sources clean-built | T62 matches | Clean debs | Extras | Byte-identical |
|---|---:|---:|---:|---:|---:|
| T69 | 3 | 4 | 7 | 3 | 1 (`dash`) |
| T71 | 4 | 5 | 12 | 7 | 1 (`libbsd0`) |
| T72 | 1 | 1 | 5 | 4 | 0 |
| T73 | 0 (libseccomp/gnupg2 blocked) | 0 | 0 | 0 | 0 |
| T74 | 5 | 5 | 13 | 8 | 2 |
| T75 | 5 | 6 | 17 | 11 | 3 |
| T76 | 4 (p11-kit failed) | 4 | 12 | 8 | 1 (`libedit2`) |
| T77 | 5 (p11-kit success after patch) | 5 | 12 | 7 | 3 |
| T78 | 5 | 5 | 8 | 3 | 4 |
| T79 | 4 | 4 | 11 | 7 | 3 |
| T80 | 1 | 1 | 1 | 0 | 0 |
| T81 | 5 | 6 | 11 | 5 | 3 |
| **Total** | **42 / 81** | **46 / 140** | **109** | **63** | **21** |

Coverage:

- **37 / 37** full-satisfied sources are clean-built (closed at T80).
- **42 / 48** T69 arch-only-satisfied sources are clean-built.
- **6 / 11** arch-only-satisfied-but-not-full sources remain
  (`debconf`, `gnutls28`, `libgcrypt20`, `libtasn1-6`, `tzdata`, `xz-utils`;
  exact full-missing fields in `reports/work/t81-remaining-arch-only.tsv`).
- **33 / 81** T69 arch-only Build-Depends-blocked sources remain (includes
  T73's libseccomp/gnupg2, gcc-14, glibc, etc.; exact rows in
  `reports/work/t81-remaining-arch-only.tsv`).

Exact remaining arch-only-satisfied list:

| source | full missing | T72 rules | patchdir |
|---|---|---|---|
| `debconf` | `perl python3` | no | no |
| `gnutls28` | `gtk-doc-tools texlive-latex-base texlive-plain-generic` | no | no |
| `libgcrypt20` | `libgpg-error-mingw-w64-dev mingw-w64 texlive-latex-base texlive-plain-generic` | no | no |
| `libtasn1-6` | `gtk-doc-tools texlive-latex-base` | no | no |
| `tzdata` | `python3 (>= 3.9) python3-natsort python3-polib` | no | no |
| `xz-utils` | `doxygen` | no | no |

The 33 arch-only Build-Depends-blocked sources (exact missing fields in
`t81-remaining-arch-only.tsv`) remain: `apparmor`, `apt`, `audit`,
`base-passwd`, `bash`, `chrony`, `coreutils`, `cryptsetup`, `curl`, `db5.3`,
`dbus`, `dpkg`, `expat`, `gcc-14`, `glibc`, `gnupg2`, `iproute2`, `json-c`,
`kmod`, `libcap-ng`, `libcap2`, `libffi`, `libidn2`, `libseccomp`,
`libselinux`, `lvm2`, `ncurses`, `pam`, `perl`, `shadow`, `systemd`, `unbound`,
`util-linux`.

Other blockers:

- T73 `libseccomp`/`gnupg2` remain Build-Depends-blocked.
- T72 local-rule provenance: `zlib`, `gnupg2`, `sed` now have governed paths;
  other rule sources still need explicit series; 16/19 rule sources remain
  ungoverned. `gcc-14`/`glibc` remain high-risk metadata gaps.
- T81 all patch-free; no local rule changes silently used.
- Review items: bzip2/gzip `libc6` vs `libc6:loong64` differences, prior
  T74–T80 control differences, OpenSSL `afalg.so`, p11-kit patch/payload,
  and T69's `base-files` x86-64 `locale-check` defect.
- No T81 deb was adopted; no full M3 closure claim.

## 7. Recommended next steps

1. **Continue the six remaining arch-only-satisfied sources** with arch-only
   semantics, checking each for `-B` vs arch:all package behavior; document
   any source that needs a different build mode or dependency acquisition.
2. **Resolve T69's 33/81 arch-only Build-Depends blockers** (including T73
   libseccomp/gnupg2) through target/host dependency acquisition; do not use
   `-d`.
3. **Govern the remaining local-rule sources** (`systemd`, `util-linux`,
   `apparmor`, etc.) with explicit series/SHA manifests; preserve the T80
   sed governed series.
4. **Review clean differences** (bzip2/gzip libc qualifiers, OpenSSL, p11-kit,
   earlier batches) before any adoption; continue `-isystem` standardization.
5. Preserve T67b/T62 immutability and all prior outputs; no full M3 claim.

## 8. Artifacts

- `reports/work/m3-clean-build-batch9-report.md` (this report)
- `reports/work/t81-clean-build-commands.txt`
- `reports/work/t81-clean-build-results.tsv` (5 successes)
- `reports/work/t81-clean-builds-manifest.tsv` (11 clean debs)
- `reports/work/t81-clean-build-summary.json`
- `reports/work/t81-clean-build-verify.log`
- `reports/work/t81-remaining-arch-only.tsv` (6 remaining arch-only-satisfied +
  33 arch-only Build-Depends-blocked)
- Logs:
  `reports/work/t81-clean-{bzip2,gzip,libgpg-error,libassuan,npth}.log`
- Scripts:
  `scripts/test/m3-clean-build-t81-isystem.sh`,
  `scripts/test/m3-verify-t81-clean-builds.py`
- Isolated outputs:
  `data/processed/m3-t81-clean/{bzip2,gzip,libgpg-error,libassuan,npth}/`
  (11 debs plus per-source status/changes/buildinfo)

No new patch files were created for T81. T80's sed patch and all earlier
outputs were left untouched. No T62/T67b/T70/T64-attempt4/T59/T52/T53/T58,
canonical target sysroot/shlibs, or T69/T71/T72/T73/T74/T75/T76/T77/T78/T79/
T80 outputs were modified.
