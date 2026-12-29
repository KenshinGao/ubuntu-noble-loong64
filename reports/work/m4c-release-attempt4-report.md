# T70 / T64 attempt 4 — clean base-files replacement, governed repo update, validation, and bundle

**Status: attempt 4 is built and locally validated. The T69 wrong-arch `base-files` defect is fixed in the T64 rootfs, embedded binary repo, governed T70 repos, installed targets, and attempt-4 source-repo asset. Attempt 3 is preserved as historical evidence and is **not** the final host candidate. Host QEMU remains pending because the test host is OFF. No official Ubuntu/Canonical signing or release claim is made.**

> **Community port disclaimer.** Internal community-port candidate. This is **not** an official Ubuntu release and makes no Canonical endorsement, Secure Boot, or interactive installer-UI claim.

## 1. T69 finding and T70 fix

T69 (`reports/work/m3-clean-build-audit.md`, `reports/work/t69-closure-elf-foreign.tsv`) found that T62/T64 attempt-3 `base-files` shipped an x86-64 `/usr/bin/locale-check`. T70 replaces only the clean-built `base-files` package; T69's optional clean `acl`/`dash` rebuilds were not adopted (T69 says `acl` needs differential review and `dash` is byte-identical).

- Clean package: `data/processed/m3-t69-clean/base-files/base-files_13ubuntu10_loong64.deb`
- SHA-256: `2c01360b1cc3fb25ede62f190b8cf4253cf9b9183e7feda2868f2713db9f7f6f`
- Version `13ubuntu10`; Installed-Size 423; `Depends: libc6 (>= 2.39), libcrypt1 (>= 1:4.4.10-10ubuntu3)`
- Installed clean `/usr/bin/locale-check`: LoongArch, SHA-256 `37fab5452a998298332e47d701608dd24a688e9e9b225aaf79be472ef1ff555b`
- Source name/version is unchanged (`base-files` `13ubuntu10`); T67b source `dsc`/`tar.xz`, `Sources` and `Sources.gz` are unchanged.
- T62 and T67b originals were not modified.

## 2. Governed T70 repository copies

New copies (not overwrites):

- `data/processed/ubuntu-noble-loong64-apt-repo-t70` — binary-only repo used for the T64 embedded APT repo.
- `data/processed/ubuntu-noble-loong64-apt-repo-release-t70` — binary+source release repo used for the attempt-4 source asset/bundle.

Both copies replace `pool/main/b/base-files/base-files_13ubuntu10_loong64.deb` with the clean deb, regenerate `main/binary-loong64/Packages` and `Packages.gz` with `apt-ftparchive packages`, regenerate `Release`, and re-sign `InRelease` and `Release.gpg` with the T62 project key.

- Release repo: 140 binary package entries; 411-entry top-level SHA256SUMS verifies; source metadata unchanged; `Sources` SHA `2993a212...`, `Sources.gz` SHA `63c7d91f...`, 81 source packages.
- Binary repo: 140 binary entries; 152-entry top-level SHA256SUMS verifies; source pool/source metadata not embedded.
- T70 release `InRelease`/`Release` hashes: `6b89d278...` / `910e82cb...`.
- T70 binary `InRelease`/`Release` hashes: `6aeb87fa...` / `da3088a4...`.
- Both repo signatures verify with the T62 public key (fingerprint `03F7...D60B`); original T67b/T62 repo manifests still verify (411/411 and 152/152).
- Log: `reports/work/m4c-release-attempt4-repo-verify.log`.

## 3. Attempt-4 rootfs and artifacts

The T63 source rootfs was copied to `data/processed/release-t70-src-rootfs/ubuntu-24.04-live-server-loong64/rootfs` and the clean base-files deb was installed there via a real chroot `dpkg -i` with the host qemu-loongarch64 binfmt. The source rootfs and T63 original were not modified.

- `dpkg -i` succeeded; base-files status `install ok installed`; rootfs package count remains **140**; `dpkg --audit` clean.
- Staged rootfs ELF audit: 902 ELF files, all e_machine 258 (LoongArch), **0 foreign**.
- Logs: `reports/work/m4c-attempt4-base-files-install.log`, `reports/work/m4c-attempt4-staged-rootfs-elf-audit.txt`.

Attempt 4 was built with `SRC_ROOTFS` set to that staged rootfs and `T62_REPO` set to the T70 binary repo. T64 label override remains: first menuentry **`Try Ubuntu Server`**, second **`Install Ubuntu Server (automated)`**; `timeout=5`, `default=0`.

| Attempt-4 artifact (under `data/processed/release-final/ubuntu-24.04-live-server-loong64/`) | Bytes | SHA-256 |
|---|---:|---|
| `ubuntu-24.04-live-server-loong64.iso` | 133,462,016 | `cfad5212fe3c8ae8caa98d01e391b806162097ce77a833c58ded953b6a8844d0` |
| `ubuntu-24.04-live-server-loong64.esp.img` | 268,435,456 | `1c0f6aea5afb5258209d56c0f12d197d16fd400087c4d4e962c27ba1ef1ed14e` |
| `ubuntu-24.04-live-server-loong64.initrd` | 102,862,973 | `2b5ff43b688a7fea35feb7b2c8d15d8cdc8367b248b7d88118db461f501fad61` |
| `ubuntu-24.04-live-server-loong64-target-esp.img` | 67,108,864 | `923a42f680d9d80e7b4872f031f5747a1dc9400034d3a71c1319b3d801bbfef7` |
| `test/ubuntu-autoinstall-flag.img` | 2,097,152 | `2bfdddf1889c406f11e6fe6b0bec2380964b1e69179ceed27678e5bfa0ad8360` |
| `config/grub.cfg` | — | `05714aed2669d426b2b4c7d487f205a4319f1f43bd793e8d5540d408e1d83dc5` |
| `rootfs/var/lib/dpkg/status` | — | `9306c58e177c6b915b71a161a45dd1114010ebd0ffe274c0c1b7de780533f342` |
| `rootfs/var/lib/ubuntu-apt/repo/dists/noble/InRelease` | — | `6aeb87fab71663fadccc78b00d793c44cbb29541a78a41c22a60bd475cadb232` |
| `rootfs/var/lib/ubuntu-apt/repo/dists/noble/Release` | — | `da3088a415a325ae9cf29204b38a744c8ca7401448ccbc4b406743046a195f31` |
| `rootfs/var/lib/ubuntu-apt/repo/dists/noble/main/binary-loong64/Packages.gz` | — | `3218776336b803aba4003a4989af05880e726992d9b0c5012f5c87b8d138ce8e` |

Rootfs checks:

- 140 packages; base-files `13ubuntu10`, Installed-Size 423, clean Depends; embedded repo base-files `2c0136...`.
- Embedded repo is binary-only: no source pool in the ISO/initrd.
- Final rootfs ELF audit: 913 ELF files, all e_machine 258 (LoongArch), **0 foreign**. Log: `reports/work/m4c-attempt4-final-rootfs-elf-audit.txt`.

## 4. Local QEMU validation

### 4.1 T64 verify-mode install + target — PASS

Command used:

```bash
M4C_LOGDIR="$PWD/reports/work/m4c-release-attempt4/verify" \
M4C_TARGET_IMG="$PWD/data/processed/release-t70-test/verify-target.img" \
scripts/test/m4c-release-qemu.sh --phase all
```

Results: `M4C_RELEASE_QEMU_OK`; install `M4C_RELEASE_INSTALL_OK` (`VERIFY=1`, trigger flag, verify service installed, live signed APT update/reinstall rc 0); target `M4C_RELEASE_TARGET_OK` (systemd running, 0 failed units, 140/140 dpkg, audit/CRC clean before and after APT, chrony active/0 drop-ins/MDWX, signed local APT update/reinstall rc 0, installed GRUB menu `Ubuntu Server`, installer payload absent). Logs: `reports/work/m4c-release-attempt4/verify/`.

Verify-target disk inspection (`reports/work/m4c-release-attempt4/verify/verify-target-inspection.txt`) additionally showed:

- base-files installed `13ubuntu10`, clean Depends/Installed-Size; `TARGET_LOCALE_CHECK_MACHINE=258`, LoongArch, hash matches release rootfs (`37fab545...`);
- target embedded repo base-files pool and Packages SHA `2c0136...`; target Packages/InRelease match release; InRelease `gpgv` signature good;
- target full-root ELF scan: 902 ELF files, all e_machine 258, **0 foreign**;
- verify service/timer/payload present as expected on the verify-mode target.

### 4.2 T70 no-flag installer paths — PASS

New script: `scripts/test/m4c-release-attempt4-installer-paths-qemu.sh` (T66 path harness copy with attempt-4 markers and base-files/ELF/repo target checks); new inspector: `scripts/test/m4c-release-attempt4-target-inspect.sh`. T66 and earlier scripts were left untouched.

Results: `M4C_T70_AUTO_INSTALL_OK`, `M4C_T70_AUTO_TARGET_OK`, `M4C_T70_TRY_LIVE_OK`, `M4C_T70_INSTALLER_PATHS_OK`.

- Explicit automated entry with no flag: serial selected entry 2; kernel cmdline has `ubuntu.autoinstall=1`; installer `MODE=auto`, `VERIFY=0`, `TRIGGER=cmdline`; 140-package install completes; no verify service/payload.
- Installed auto-target: full systemd/multi-user/login; no verify-service markers; disk inspection 140/140, status hash matches release; **base-files clean**, locale-check LoongArch (`37fab545...`); embedded repo base-files pool/Packages `2c0136...`; repo InRelease signature good; target ELF scan **902 ELF, all LoongArch, 0 foreign**.
- Default Try entry with no flag: boots live only, no `ubuntu.autoinstall`, no installer/verify markers, target remains all-zero (2 GiB).
- Menu labels: `Try Ubuntu Server` and `Install Ubuntu Server (automated)`; `GRUB_TIMEOUT=5`, `default=0`; serial selection of entry 2 exercised.
- Logs: `reports/work/m4c-release-attempt4/paths/`; test images: `data/processed/release-t70-test/{verify-target,auto-target,try-target}.img`.

T66/T64 caveat: the no-verify auto target has no console credentials and no product test service, so exact in-guest `systemctl --failed`/direct `dpkg --audit` are not queried there; the T64 verify-mode target does exact in-guest audit/failed-unit checks. Target ELF/base-files/repo checks are from read-only disk inspection/extraction.

## 5. Attempt-4 release bundle

Attempt-4 bundle path: `data/processed/release-final/ubuntu-24.04-live-server-loong64/release-bundle/`.

- `SHA256SUMS` SHA-256 `c1bedf0ca1865811d88af6fae70264b1f1356210f4cfc927f0ca7cbe8e6e8b93`
- `SHA256SUMS.asc` SHA-256 `25842aeaa174feee65282ccb8cc6c7ec5db0d56b224f62ef26fd256c5883baf1`
- Source-repo asset `ubuntu-24.04-live-server-loong64-source-repo.tar.zst`: 373,047,139 bytes, SHA-256 `4dce8d9897da17aa184c126d6ff1659299282ec3844cfdc86806e09be6503b6d`; 634 members / 404 files; `repo/` layout; 81 source packages; clean base-files `2c0136...`; extracted 404/404 files match T70 release repo; InRelease/Release.gpg signatures good; `Sources`/`Sources.gz` hashes match `Release`.
- Public key exports/notice/fingerprint are the same T62 project-key artifacts (`release-keyring.gpg` `ec94361d...`, `.asc` `01d35f15...`, fingerprint `f854b8fd...`; notice `d68b6e61...`); fingerprint `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`.
- `gpgv` with the exported public keyring: **Good signature**; `sha256sum -c SHA256SUMS`: **9/9 OK**; no private-key material in public exports. Signature is a project/community signature, not Canonical/official.
- T68 bundle logs/manifests were refreshed to attempt 4; old attempt-3 T68 bundle and logs are preserved under `data/processed/release-final-t64-attempt3/` and `reports/work/m4c-release-attempt3/`.

## 6. Host rerun — pending

Host script defaults now target attempt 4:

- remote dir `/home/m1-vm/m4c-release-attempt4`
- local bundle `reports/work/m4c-release-host-bundle-attempt4.tar.gz`
- local host log `reports/work/m4c-release-host-attempt4.log`
- pulled logs archive `reports/work/m4c-release-host-logs-attempt4.tar.gz`

Exact rerun command (not run in T70):

```bash
scripts/test/m4c-release-qemu-host.sh
```

Host QEMU acceptance remains pending because the test host is OFF. No SSH/BMC/kexec, host package install, or host QEMU was used. T70 no-flag paths were local-build-host only.

## 7. Preservation and manifests

- Attempt 3 preserved at `data/processed/release-final-t64-attempt3/ubuntu-24.04-live-server-loong64/`, including its T68 `release-bundle/`. Attempt-3 evidence is under `reports/work/m4c-release-attempt3/` (T64/T68 reports, manifests, old T68 logs, relocated artifact/bundle manifests, T66 path logs, T65/T66 scripts). Attempt 3 is historical evidence and **not** the final candidate.
- Attempt 1/2 preserved; T62/T67b/T63 originals unchanged; T62 keyring was not modified (T70 signing used a temp GPG home copy removed afterward).
- Attempt-4 manifests:
  - `reports/work/m4c-release-artifacts.sha256` — 13/13 OK
  - `reports/work/m4c-release-host-artifacts.sha256` — 7/7 OK (flattened local bundle check)
  - `reports/work/m4c-release-bundle-artifacts.sha256` — 7/7 OK
  - `reports/work/m4c-release-preservation.sha256` — 156/156 OK
- Note: three attempt-2 T65 raw log copies under `reports/work/m4c-release-attempt2/` differ from the main T65 raw logs only by stripped trailing spaces (21 bytes); the preservation manifest now hashes the actual attempt-2 copies. T65 evidence manifest still verifies the main raw logs. No attempt-2 tree or T65 result changed.
- T64/T68 main reports were updated to attempt 4; attempt-3 copies remain in the attempt-3 evidence directory.

## 8. Remaining blockers

- Host QEMU acceptance for attempt 4 is pending (host OFF). The T64 verify-mode host script is the acceptance path; no host run was performed.
- Full M3 clean closure is not achieved: T70 adopted the clean base-files rebuild only. T69's clean `acl`/`dash` candidates were not adopted; T69 reports 0/140 original no-`-d` builds and 33/81 arch-only Build-Depends blockers remain.
- Official Canonical/Ubuntu signing, Secure Boot, installer UI, and full M3/M4 clean closure remain out of scope; T70 closes the specific wrong-arch `base-files` defect in attempt 4.
- No attempt-5 tree was created.

This is an internal community-port candidate report; it does not declare an official Ubuntu release or host acceptance.
