# M3 T77 — p11-kit systemd-unit remediation and batch 5

Date: 2026-12-28 (T77 window ~04:00–04:10 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`

**Scope:** retry `p11-kit` with explicit systemd unit-directory handling and
continue batch 5 with up to four additional T69 full-satisfied, patch-free
clean builds, using the T74–T77 `-isystem` no-`-d` harness. This is partial
clean-build coverage, **not** a full M3 clean closure or release claim.

Constraints observed: build host only; **no host package installs**, no
SSH/BMC/kexec, no host QEMU, no git mutations/commits, no docs/README/handoff
edits, no candidate/ISO changes. No writes were made to T62/T67b/T70/
T64-attempt4/T59/T52/T53/T58 artifacts, canonical shared
`target-sysroot`/`target-shlibs`, or T69/T71/T72/T73/T74/T75/T76 outputs. T77
outputs are new files under `reports/work/t77-*`,
`data/processed/m3-t77-clean/`, `patches/p11-kit/`, and `scripts/test/m3-*`.

Inputs used: T76 report and `t76-clean-p11-kit.log`, T69 eligibility,
T72 provenance audit, and the T74/T76 `-isystem` harness. No file matching
`*R42*` was present in the workspace; if R42 is a separate external document
it was not available, and no R42-specific change was assumed.

## 1. Headline results

| Item | Exact result |
|---|---:|
| T77 selected sources | **5**: `p11-kit`, `libunistring`, `libmicrohttpd`, `argon2`, `hostname` |
| T69 eligibility | All 5 are T69 merged host+target `-B` **and** full satisfied; preflight rc=0 |
| T77 final clean-build results | **5 / 5 SUCCESS**: all final `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0` |
| p11-kit final remediation | env override + new governed `patches/p11-kit/series` (one patch); **unit path verified inside deb** |
| p11-kit failure history | Prior failures preserved: T76 (`t76-clean-p11-kit.log`), T77 attempt A (`t77-clean-p11-kit-systemdoverride-failed.log`) |
| Clean debs produced | **12** |
| Clean debs matching T62 package names/versions | **5** (`libp11-kit0`, `libunistring5`, `libmicrohttpd12t64`, `libargon2-1`, `hostname`) |
| Clean debs outside T62 closure | **7** |
| Byte-identical T62 matches | **3** (`libunistring5`, `libmicrohttpd12t64`, `libargon2-1`) |
| Clean ELF audit | **12 ELF files total; 0 non-LoongArch** |
| Target header style | **`-isystem` for all final builds**; no `-I` fallback |
| T77 Build-Depends blockers | **0**; all 5 passed full and arch-only checks |
| Cumulative clean sources (T69+T71+T72+T74+T75+T76+T77) | **27 / 81** |
| Cumulative T62 package matches | **30 / 140** |
| Cumulative clean debs / extras / byte-identical | **78 / 48 / 11** |
| Full M3 clean closure | **No** |

Key findings:

1. **The p11-kit configure issue was fixed with `systemduserunitdir` env
   override, then required one governed packaging patch.** With the override,
   configure records `/usr/lib/systemd/user` instead of the target-sysroot
   path. The source `debian/p11-kit.install` still did not list the generated
   unit files, so `dh_missing` continued to abort. A new governed patch adds
   the two unit entries; the final p11-kit build succeeds.
2. **The unit path is verified in the clean `p11-kit` package:** the deb
   contains `./usr/lib/systemd/user/p11-kit-server.service` and
   `./usr/lib/systemd/user/p11-kit-server.socket`.
3. **T62 p11-kit was built `With systemd: no`, while the T77 clean build has
   `With systemd: yes`.** The T62 reference closure contains only
   `libp11-kit0`; the clean build adds `p11-kit`, `p11-kit-modules`, and
   `libp11-kit-dev`. `libp11-kit0` has identical control/file list/shlibs but
   its payload differs in `libp11-kit.so.0.3.1`, so it is not byte-identical.
4. **The four additional T77 sources clean-build cleanly and patch-free.**
   `libunistring5`, `libmicrohttpd12t64`, and `libargon2-1` are byte-identical
   to their T62 references; `hostname` differs only in `Pre-Depends` using
   `libc6` vs `libc6:loong64`.
5. **Cumulative coverage is now 27/81 sources**, with all final T77 builds
   using `-isystem`. No full M3 closure or adoption is claimed.

## 2. Selection and preflight

Selected T77 sources:

| source | version | dsc | T69 `-B` | T69 full | T72 rules diff | T72 patchdir |
|---|---|---|---|---|---|---|
| `p11-kit` | `0.25.3-4ubuntu2.2` | `data/raw/w3/p11-kit/p11-kit_0.25.3-4ubuntu2.2.dsc` | yes | yes | no | no |
| `libunistring` | `1.1-2build1.1` | `data/raw/w3/libunistring/libunistring_1.1-2build1.1.dsc` | yes | yes | no | no |
| `libmicrohttpd` | `1.0.0-2.1ubuntu2` | `data/raw/w3/libmicrohttpd/libmicrohttpd_1.0.0-2.1ubuntu2.dsc` | yes | yes | no | no |
| `argon2` | `0~20190702+dfsg-4build1` | `data/raw/w3/argon2/argon2_0~20190702+dfsg-4build1.dsc` | yes | yes | no | no |
| `hostname` | `3.23+nmu2ubuntu2` | `data/raw/w3/hostname/hostname_3.23+nmu2ubuntu2.dsc` | yes | yes | no | no |

Preflight against the T69 reconstructed host+target status returned rc=0 for
all five. The final T77 runs recorded:

- `check_rc=0` and `check_arch_only_rc=0` for all five
- `build_rc=0` for all five
- `include_style=isystem` for all five; `sources_needing_include_fallback=[]`

`libpsl` and `libdeflate` were not in the T69 source set (not in T69
eligibility/provenance), so those requested examples were not selected.
`libunistring`, `libmicrohttpd`, `argon2`, and `hostname` were corroborated
T69 full-satisfied, patch-free entries. `sed` remains skipped because T72
identifies a local `debian/rules` change and `patches/sed/`; `bzip2`/`gzip`
remain full-Build-Depends-Indep-blocked; `chrony`, `libseccomp`, `gnupg2`,
`gcc-14`, and `glibc` were excluded by task or known blockers.

## 3. T77 harness and exact commands

Runner: `scripts/test/m3-clean-build-t77-isystem.sh`, a T77 copy of the T76
`-isystem` harness with an optional third argument for an ordered governed
patch series. It uses:

- fresh `dpkg-source --no-check -x <dsc>
  data/processed/m3-t77-clean/<source>/src`
- temporary dpkg admin = host status with target names shadowed + T69's
  221-package reconstructed target status; `--admindir` passed to both
  `dpkg-checkbuilddeps` and `dpkg-buildpackage`; no canonical sysroot writes
- explicit `CC=loongarch64-linux-gnu-gcc`,
  `CXX=loongarch64-linux-gnu-g++`
- `DEB_BUILD_PROFILES="nocheck nodoc"`,
  `DEB_BUILD_OPTIONS="nocheck nodoc"`
- target headers with:
  `DEB_CPPFLAGS_APPEND="-isystem $TARGET_SYSROOT/usr/include
  -isystem $TARGET_SYSROOT/usr/include/loongarch64-linux-gnu"`
  plus target `-L`/`-Wl,-rpath-link`
- `dpkg-buildpackage --admindir=<temp> -a loong64 -b -uc -us -j2`
  with **no `-d`, no `-nc`**
- no host package installs

The p11-kit retry additionally used the inherited environment variable
`systemduserunitdir=/usr/lib/systemd/user`; the T77 runner logs it as
`systemduserunitdir_env`, and configure's `config.log` records
`ac_cv_env_systemduserunitdir_value=/usr/lib/systemd/user` and
`systemduserunitdir='/usr/lib/systemd/user'`. No T67b/T62 source was edited.

Detailed command history and evidence paths:
`reports/work/t77-clean-build-commands.txt`.

## 4. p11-kit remediation detail

### 4.1 Preserved failure history

1. **T76 initial failure** (no override): clean build found target `libsystemd`
   and resolved `systemduserunitdir` through the M1 pkg-config wrapper to
   `/data/dsh/ubuntu-loongarch64/data/processed/w3-build/target-sysroot/usr/lib/systemd/user`.
   Units were installed under `debian/tmp/<target-sysroot>/usr/lib/systemd/user`;
   `dh_missing` aborted and no deb was produced. Preserved:
   - `reports/work/t76-clean-p11-kit.log`
   - `data/processed/m3-t76-clean/p11-kit/` (source tree, no deb)
2. **T77 attempt A** with
   `systemduserunitdir=/usr/lib/systemd/user` but no packaging patch:
   configure used `/usr/lib/systemd/user` correctly, but
   `debian/p11-kit.install` listed only `/usr/libexec/p11-kit/*`,
   `usr/bin/*`, locale, and the trust module. The two units existed in
   `debian/tmp/usr/lib/systemd/user/` but were not installed to any package;
   `dh_missing` still aborted (`build_rc=2`, no deb). Preserved:
   - `reports/work/t77-clean-p11-kit-systemdoverride-failed.log`
   - `data/processed/m3-t77-clean/p11-kit-systemdoverride-failed/`
3. **T77 final** used the env override plus the governed patch below; it
   succeeded (`build_rc=0`, 4 debs). Log:
   `reports/work/t77-clean-p11-kit.log`.

### 4.2 New governed p11-kit patch and series

The source package's `debian/p11-kit.install` did not install the generated
systemd user units even though the clean build now enables systemd. A
minimal governed packaging patch was added:

- `patches/p11-kit/0001-install-systemd-user-units.patch`
  - SHA256 `96a106d8ef2d49f5a7e7919c2db0899f6eba169b8b5872d26ba63137a0c5221d`
  - adds to `debian/p11-kit.install`:
    - `usr/lib/systemd/user/p11-kit-server.service`
    - `usr/lib/systemd/user/p11-kit-server.socket`
- `patches/p11-kit/series`
  - SHA256 `5e3943381a0079a32708bfe0153629f0d1579543673fc55198442133d2d08d86`
  - contains `0001-install-systemd-user-units.patch`

The patch applies with `patch -p1 --batch --forward` (`patch_rc=0`) to the
fresh T77 source; it does not modify T67b/T62 sources. The final build command:

```text
systemduserunitdir=/usr/lib/systemd/user \
  bash scripts/test/m3-clean-build-t77-isystem.sh p11-kit \
    data/processed/m3-t77-clean patches/p11-kit/series
```

The log records `series_sha256`, `applying_patch_sha256`, and
`patch_rc[0001-install-systemd-user-units.patch]=0`.

### 4.3 Final p11-kit debs, unit path, and T62 comparison

- Final debs (4): `libp11-kit0`, `libp11-kit-dev`, `p11-kit`,
  `p11-kit-modules`; no `p11-kit-doc` under `nodoc`.
- `dpkg-deb -c` on
  `data/processed/m3-t77-clean/p11-kit/p11-kit_0.25.3-4ubuntu2.2_loong64.deb`
  confirms:
  - `./usr/lib/systemd/user/p11-kit-server.service`
  - `./usr/lib/systemd/user/p11-kit-server.socket`
  The directory `./usr/lib/systemd/user/` is also present.
- T62 reference comparison:
  - T62 only has `libp11-kit0` for this source, not the extra `p11-kit`,
    `p11-kit-modules`, and `libp11-kit-dev`.
  - T62 log/config show `With systemd: no` and
    `systemduserunitdir=''`; T77 shows `With systemd: yes` and
    `/usr/lib/systemd/user`. The unit-containing `p11-kit` package is an
    expected clean-build addition relative to T62.
  - Clean `libp11-kit0` SHA256
    `6d2f97ea9e95256db1e206c6d10f78a9c3f6dc6ce2222b94cba259dc94defff0`
    vs T62 reference
    `fe2dcf7900c4364ae52160bc5266e87833fe6f3046c012fffa08cc6fb5f627749`:
    **not byte-identical**; file list match yes; shlibs same
    (`libp11-kit 0 libp11-kit0 (>= 0.25.3)`); control fields same (no
    `control_diff_fields`); ELF DYN LoongArch; Installed-Size 1579/1579.
    Only `./usr/lib/loongarch64-linux-gnu/libp11-kit.so.0.3.1` differs in
    payload (clean SHA256 `fdb06165...` vs ref `0f80486d...`); all other
    members match. This is not byte-identical and remains a review item
    (expected possible effect of systemd-enabled vs T62 systemd-disabled
    build or build-id/environment difference).
- Extras outside T62: `libp11-kit-dev`, `p11-kit`, `p11-kit-modules`.

## 5. Additional T77 source results

### 5.1 libunistring

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 2 debs:
  `libunistring5`, `libunistring-dev`. Log:
  `reports/work/t77-clean-libunistring.log`.
- T62 match `libunistring5`:
  - clean/ref SHA256
    `dbbb1df9cb346f507df81e7a3afa60e81217c71700812a4a07944446f75b639e`
  - **byte-identical**; file list yes; shlibs same
    (`libunistring 5 libunistring5 (>= 1.1)`); ELF DYN LoongArch;
    Installed-Size 1758/1758.
- Extra: `libunistring-dev`.

### 5.2 libmicrohttpd

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 2 debs:
  `libmicrohttpd12t64`, `libmicrohttpd-dev`. Log:
  `reports/work/t77-clean-libmicrohttpd.log`.
- T62 match `libmicrohttpd12t64`:
  - clean/ref SHA256
    `09c689a3f7b07c7e192fffa6e7c2522993bdc0d2664a4c2104c0fd8860482138`
  - **byte-identical**; file list yes; shlibs same
    (`libmicrohttpd 12 libmicrohttpd12t64 (>= 1.0.0)`); ELF DYN LoongArch;
    Installed-Size 250/250.
- Extra: `libmicrohttpd-dev`.

### 5.3 argon2

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 3 debs:
  `libargon2-1`, `argon2`, `libargon2-dev`. Log:
  `reports/work/t77-clean-argon2.log`.
- T62 match `libargon2-1`:
  - clean/ref SHA256
    `498b91b4481d25009d47efa5d69198edc7baa1de4cb64bd4a7b64fc3d496429e`
  - **byte-identical**; file list yes; shlibs same
    (`libargon2 1 libargon2-1 (>= 0~20190702+dfsg)`; udeb line same); ELF
    DYN LoongArch; Installed-Size 72/72.
- Extras: `argon2`, `libargon2-dev`; `argon2` has 1 ELF (EXEC) and
  `libargon2-dev` has no ELF.

### 5.4 hostname

- `check_rc=0`, `check_arch_only_rc=0`, `build_rc=0`; 1 deb: `hostname`. Log:
  `reports/work/t77-clean-hostname.log`.
- T62 match `hostname`:
  - clean SHA256 `260e19c780d3585607f082098cf52a66ef49e30fcba945602b65e591f6ccd5a9`
  - reference `data/processed/w3-build/hostname/hostname_3.23+nmu2ubuntu2_loong64.deb`
    SHA256 `eec6caaea7abe0b6727719c88191867aee104470eeb318591181e2b9cb10a984`
  - **not byte-identical**; file list yes; shlibs n/a; ELF EXEC LoongArch;
    Installed-Size 42/42.
  - only control difference: `Pre-Depends` clean `libc6 (>= 2.39)` vs ref
    `libc6:loong64 (>= 2.39)`.
- No extras.

### 5.5 Comparison summary

| source | T62 package | byte-identical | control difference | file list | shlibs | ELF |
|---|---|---|---|---|---|---|
| `p11-kit` | `libp11-kit0` | no | none; payload differs in `libp11-kit.so.0.3.1` | same | same | DYN LoongArch |
| `libunistring` | `libunistring5` | **yes** | none | same | same | DYN LoongArch |
| `libmicrohttpd` | `libmicrohttpd12t64` | **yes** | none | same | same | DYN LoongArch |
| `argon2` | `libargon2-1` | **yes** | none | same | same | DYN LoongArch |
| `hostname` | `hostname` | no | `Pre-Depends` `libc6` vs `libc6:loong64` | same | n/a | EXEC LoongArch |

Extras outside T62's 140-package closure (do not silently add):
`libp11-kit-dev`, `p11-kit`, `p11-kit-modules`, `libunistring-dev`,
`libmicrohttpd-dev`, `argon2`, `libargon2-dev`.

All 5 T62 matches have identical file lists; shlibs match where applicable.
All T77 clean ELF is LoongArch: **12 ELF files total, 0 non-LoongArch**.

## 6. Standardized `-isystem` outcome

- All five T77 final builds used `-isystem` target headers with
  `CC=loongarch64-linux-gnu-gcc`, `CXX=loongarch64-linux-gnu-g++`, T69 target
  status, profiles `nocheck,nodoc`, and no `-d`.
- No T77 source needed an `-I` fallback; summary records
  `include_style=isystem`, `sources_needing_include_fallback=[]`.
- The p11-kit retry required a **systemd directory environment override plus
  governed packaging patch**, not an include-style change. This is a new
  source-specific build condition to carry forward if p11-kit is rebuilt.
- T74 (5), T75 (5), T76 (4), and T77 (5) now total 19 sources clean-built
  under the `-isystem` harness in the last four batches. Earlier T69/T71/T72
  outputs remain unchanged and were not re-tested under `-isystem`.

## 7. Cumulative coverage and blockers

| Batch | Sources clean-built | T62 matches | Clean debs | Extras | Byte-identical |
|---|---:|---:|---:|---:|---:|
| T69 | 3 | 4 | 7 | 3 | 1 (`dash`) |
| T71 | 4 | 5 | 12 | 7 | 1 (`libbsd0`) |
| T72 | 1 | 1 | 5 | 4 | 0 |
| T73 | 0 (libseccomp/gnupg2 blocked at Build-Depends) | 0 | 0 | 0 | 0 |
| T74 | 5 | 5 | 13 | 8 | 2 |
| T75 | 5 | 6 | 17 | 11 | 3 |
| T76 | 4 (p11-kit failed at dh_missing) | 4 | 12 | 8 | 1 (`libedit2`) |
| T77 | 5 (p11-kit success after patch) | 5 | 12 | 7 | 3 |
| **Total** | **27 / 81** | **30 / 140** | **78** | **48** | **11** |

All 27 successful cumulative sources are among T69's 37 full-satisfied and
48 arch-only-satisfied sources; 10 full-satisfied and 21 arch-only-satisfied
T69 sources remain not successfully clean-built.

Remaining blockers and review items:

- **p11-kit policy/governance:** T77 adds a new governed packaging patch
  (`patches/p11-kit/0001-install-systemd-user-units.patch`) and requires
  `systemduserunitdir=/usr/lib/systemd/user` for clean builds. This needs
  review/acceptance as a governed local patch/series; without it the source
  still fails `dh_missing` or installs units under the target-sysroot path.
  T62 had no systemd and only `libp11-kit0`; clean output now includes the
  unit-bearing `p11-kit` package.
- **p11-kit payload difference:** clean `libp11-kit0` is not byte-identical to
  T62; only `libp11-kit.so.0.3.1` differs while control/file list/shlibs are
  identical. Review whether this is expected from systemd-enabled build or
  build determinism.
- **T73 governed sources:** `libseccomp` and `gnupg2` patch layers are ready
  but clean builds remain blocked by Build-Depends
  (`python3-all-dev:any libpython3-all-dev cython3:native`;
  arch-only `gpgrt-tools libldap2-dev libsqlite3-dev libusb-1.0-0-dev` plus
  full mingw-related dependencies).
- **T69 Build-Depends:** 33/81 arch-only blockers remain; `bzip2`/`gzip` are
  full-Build-Depends-Indep-blocked.
- **Local rule provenance:** T72 identified 19 local `debian/rules` sources;
  `zlib`, `gnupg2`, and `libseccomp` have governed patch paths, while the
  other rule sources (`sed`, `systemd`, `util-linux`, `apparmor`, etc.) still
  need explicit series/provenance. `gcc-14` and `glibc` remain high-risk core
  metadata gaps.
- **Other control differences:** T76 `libpcre2-8-0`, `libmd0`, `mawk`,
  T77 `hostname` (`Pre-Depends`), T75 `libsepol2`/`libzstd1`/`libhogweed6t64`,
  and T74 `grep`/`findutils`/`tar` differences remain unreviewed. T69's
  `base-files` x86-64 `locale-check` defect remains open.
- No T77 deb was adopted into T62/T67b/T70/T64-attempt4; no full M3 closure
  claim.

## 8. Recommended next steps

1. **Review and accept/reject the p11-kit governed patch and environment
   override.** If accepted, carry `patches/p11-kit/` plus
   `systemduserunitdir=/usr/lib/systemd/user` in the harness; if rejected,
   use a documented alternative (`--without-systemd` to match T62 or an
   upstream packaging fix). Do not silently count a p11-kit rebuild without
   the unit install path decision.
2. **Review p11-kit `libp11-kit0` payload difference** (`libp11-kit.so.0.3.1`)
   and the expected `p11-kit` systemd units relative to T62.
3. **Continue with remaining full-satisfied, patch-free sources** such as
   `adduser`, `debianutils`, `hostname` is complete, `libpsl`/`libdeflate`
   are not in T69, plus `sensible-utils`, `sysvinit`, `ucf`, `ubuntu-keyring`,
   `xxhash`, `init-system-helpers`, etc.; verify T72 rules before each.
4. **Unblock T73 libseccomp/gnupg2** with exact missing Build-Depends and
   rerun governed series clean builds.
5. **Adopt `-isystem` as standard** after retesting a representative subset of
   older T69/T71/T72 outputs under it.
6. **Govern remaining local patch layers** (priority `gcc-14`, `glibc`,
   `cryptsetup`, then `sed`/`systemd`/`util-linux`/`apparmor`, etc.).

## 9. Artifacts

- `reports/work/m3-clean-build-batch5-report.md` (this report)
- `reports/work/t77-clean-build-commands.txt`
- `reports/work/t77-clean-build-results.tsv` (5 final successes)
- `reports/work/t77-clean-builds-manifest.tsv` (12 clean debs)
- `reports/work/t77-clean-build-summary.json`
- `reports/work/t77-clean-build-verify.log`
- Logs:
  - `reports/work/t77-clean-p11-kit.log` (final success)
  - `reports/work/t77-clean-p11-kit-systemdoverride-failed.log` (attempt A)
  - `reports/work/t77-clean-libunistring.log`
  - `reports/work/t77-clean-libmicrohttpd.log`
  - `reports/work/t77-clean-argon2.log`
  - `reports/work/t77-clean-hostname.log`
- New governed patch files:
  - `patches/p11-kit/0001-install-systemd-user-units.patch`
  - `patches/p11-kit/series`
- Scripts:
  - `scripts/test/m3-clean-build-t77-isystem.sh`
  - `scripts/test/m3-verify-t77-clean-builds.py`
- Isolated outputs:
  - `data/processed/m3-t77-clean/{p11-kit,libunistring,libmicrohttpd,argon2,hostname}/`
  - preserved failed attempt:
    `data/processed/m3-t77-clean/p11-kit-systemdoverride-failed/`

No T62/T67b/T70/T64-attempt4/T59/T52/T53/T58, canonical target
sysroot/shlibs, or T69/T71/T72/T73/T74/T75/T76 outputs were modified.

## 9. Lead correction note (2026-12-28)

- `R42` is not a standalone workspace file; it is the risk-register entry in `docs/team/risks.md` (p11-kit sysroot path issue, now mitigated by T77's governed p11-kit patch + systemdunitdir handling). The T69 `base-files` x86-64 `/usr/bin/locale-check` defect was fixed in T70 attempt 4 (clean `base-files` `2c0136...`); any T77 wording listing it as open is stale relative to T70. Attempt3 remains defect evidence only and is not the host candidate. No T77 clean deb was adopted; p11-kit's new governed patch and payload/extra-package differences require lead review (R43).
