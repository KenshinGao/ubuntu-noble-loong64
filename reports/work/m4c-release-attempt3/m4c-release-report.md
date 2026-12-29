# T64 release-final full-systemd ISO/installer integration — attempt 3 report

**Status: attempt 3 built with the T65 default-label defect fixed. Local T64 verify-mode install+target PASS and both T66 no-flag installer paths PASS with menu label `Try Ubuntu Server`. Host QEMU remains OFF/pending; no official release or M4c completion is claimed.**

> **Community port disclaimer.** This is an internal validation report for an experimental community port of Ubuntu 24.04 LTS to LoongArch64. It is **not an official Ubuntu release** and must not be presented as one. Canonical endorsement/support is not claimed.

## 1. Attempt history / preservation

- **Attempt 1** remains at `data/processed/release-final-t64-attempt1/ubuntu-24.04-live-server-loong64/`; its evidence is under `reports/work/m4c-release-attempt1/`.
- **Attempt 2** (ISO `5a21673a...`) is preserved at `data/processed/release-final-t64-attempt2/ubuntu-24.04-live-server-loong64/`. Its evidence is in `reports/work/m4c-release-attempt2/`: attempt-2 report and manifests, local build/validation logs, T65 label-defect report/result evidence, old full-builder/host-script copies, and a relocated artifact manifest. T65's report remains at `reports/work/m4c-release-installer-paths-report.md`.
- **Attempt 3** is the current `data/processed/release-final/ubuntu-24.04-live-server-loong64/` tree. Its ISO/ESP/config were rebuilt; the zstd initrd was rebuilt and has a new hash. Rootfs package state, target ESP, and test flag image match attempt 2.
- T63/T62/T61/T60 originals and the T63 release profile/templates were not modified. `m4c-release-preservation.sha256` now has 99 entries covering originals, attempt-1, and attempt-2 tree/evidence. No test host/SSH/BMC/kexec, host package install, git commit, or README/docs edit was used.
- Integrity note: four inherited attempt-1 log/inspection entries in the older preservation record were stale when T66 re-verified it. The attempt-1 files themselves have attempt-1 00:31 headers and pre-T66 mtimes (01:00:44); T66 did not write them. Those four manifest entries were refreshed to the current attempt-1 files. Attempt-2 evidence verifies independently via its relocated manifest, and attempt-3 files were not involved.

### T65 defect resolution

T65 found that attempt 2's default GRUB entry `Try or Install Ubuntu Server` only booted live; there is no interactive installer UI. Attempt 3 removes that inaccurate label:

- New T64-owned file `scripts/release/release-profile-full.env` sets and exports `GRUB_MENU_TITLE="Try Ubuntu Server"`.
- `scripts/release/build-release-iso-full.sh` sources that override after T63's `release-profile.env`; the T63 profile and T63 templates remain untouched.
- T64's full GRUB template still uses `@GRUB_MENU_TITLE@`; rendered live menu now has:
  - entry 0: `Try Ubuntu Server`
  - entry 1: `Install Ubuntu Server (automated)` (unchanged)
- `set timeout=5` and `set default=0` are unchanged. The installed-target menu remains `Ubuntu Server`.
- The T63 profile checker passes with the override (`GRUB_MENU_TITLE=Try Ubuntu Server`, `RELEASE_PROFILE_OK`). The T64 test script for attempt 3 checks both menu titles from the built config.
- No old `Try or Install Ubuntu Server` label remains in the generated config or ISO tree.

## 2. Attempt-3 artifacts / manifests

| Artifact (under `data/processed/release-final/ubuntu-24.04-live-server-loong64/`) | Bytes | SHA-256 | Notes |
|---|---:|---|---|
| `ubuntu-24.04-live-server-loong64.iso` | 133,478,400 | `5ed704d40f7b583b6999fbc83afea26eea883cd36dbd39cc043e2acc2f02dc2f` | rebuilt with label fix; ISO9660/El Torito EFI |
| `ubuntu-24.04-live-server-loong64.esp.img` | 268,435,456 | `67455a061a9bed3393e094899922c72eba18a8990a58a0be47b0e9525f1b947e` | 256 MiB FAT32, label `UBUNTU` |
| `ubuntu-24.04-live-server-loong64.initrd` | 102,881,026 | `66c67c8f6c261be114a4e1902894f209d89ac9f87279d8e78277be8ca97e0f56` | rebuilt zstd initrd |
| `ubuntu-24.04-live-server-loong64-target-esp.img` | 67,108,864 | `923a42f680d9d80e7b4872f031f5747a1dc9400034d3a71c1319b3d801bbfef7` | 64 MiB FAT16 target ESP, label `UBUNTU` |
| `test/ubuntu-autoinstall-flag.img` | 2,097,152 | `2bfdddf1889c406f11e6fe6b0bec2380964b1e69179ceed27678e5bfa0ad8360` | test-only flag, label `UBUNTU_AUTO` |
| `config/grub.cfg` | 706 | `05714aed2669d426b2b4c7d487f205a4319f1f43bd793e8d5540d408e1d83dc5` | live config, new labels |
| `config/grub-installed.preview.cfg` | 288 | `df654c11f4a86ba0ea5afff2f3243122d9e27715110b1b293c56c6e3278501b0` | unchanged installed preview |
| `rootfs/var/lib/dpkg/status` | — | `dfe105fac63feb41fac537d74fc96f45fe7bf287aa7cbaee8dcff4afe12ab87c` | 140 packages |
| `rootfs/etc/apt/sources.list.d/ubuntu.sources` | 181 | `224d69ac840de81434aeb2252adcd82bec675f88b25dbdaa76837eebf88ff536` | signed-by local source, `noble` only |
| `rootfs/usr/share/keyrings/ubuntu-noble-loong64-archive-keyring.gpg` | — | `ec94361dabfca9cd5629944cc6ac89d0dd13b5d756820c9b75e920fc807421d7` | T62 archive keyring, unchanged |
| `rootfs/var/lib/ubuntu-apt/repo/dists/noble/InRelease` | — | `133a71814a865ad9839f0de9327bfddc42c2d357df4f79288884e0aa104ff45b` | T62 InRelease, unchanged |
| `rootfs/var/lib/ubuntu-apt/repo/dists/noble/Release` | — | `f7ad8f808ed71717b0290848f255c75fc122f1725019654cbf0c92e841efeb37` | T62 Release, unchanged |
| `rootfs/var/lib/ubuntu-apt/repo/dists/noble/main/binary-loong64/Packages.gz` | — | `ec8747e85b62ecc1b2aeccfc929f9b188a1e8388e4364172b59801bca60824a0` | T62 Packages.gz, unchanged |

Manifests:

- `reports/work/m4c-release-artifacts.sha256` (13 lines, attempt 3)
- `reports/work/m4c-release-host-artifacts.sha256` (7 lines, attempt 3; host bundle manifest)
- `reports/work/m4c-release-preservation.sha256` (99 lines; originals + attempt 1 + attempt 2 tree/evidence)

Attempt-2 preserved hashes (for reference): ISO `5a21673a...`, ESP `5ed87dd3...`, initrd `44f5f16e...`, target ESP `923a42f6...`, flag `2bfddf...`. The attempt-2 tree remains untouched.

## 3. Local validation — T64 verify mode (attempt 3)

Command used (fresh test target/log dirs):

```bash
M4C_LOGDIR="$PWD/reports/work/m4c-release-attempt3/verify" \
M4C_TARGET_IMG="$PWD/data/processed/release-t66-test/verify-target.img" \
scripts/test/m4c-release-qemu.sh --phase all
```

Result: **PASS**.

- Install: `M4C_RELEASE_INSTALL_OK`, all install checks; marker `UBUNTU_INSTALLER_VERIFY=1`, `TRIGGER=flag`, `VERIFY_SERVICE_INSTALLED=yes`; live signed APT update/reinstall rc 0.
- Target: `M4C_RELEASE_TARGET_OK`, all checks; `UBUNTU_TARGET_IS_SYSTEM_RUNNING=running`, `..._FINAL=running`, 0 failed units, 140/140 packages, dpkg audit/CRC clean before and after APT reinstall, chrony active/0 drop-ins/MDWX=yes, signed APT update/reinstall rc 0, installed GRUB menu `Ubuntu Server`, installer payload absent, root=PARTUUID.
- Logs/results: `reports/work/m4c-release-attempt3/verify/m4c-release-install.log`, `m4c-release-install-result.txt`, `m4c-release-target.log`, `m4c-release-target-result.txt`.

This confirms the corrected attempt-3 ISO still supports the T64 flag/verify-mode path after the label change.

## 4. Local validation — T66 no-flag installer paths (attempt 3)

New T66 script: `scripts/test/m4c-release-attempt3-installer-paths-qemu.sh` (attempt-3 copy of the T65 path harness with corrected labels and attempt-3 output defaults). Test command:

```bash
scripts/test/m4c-release-attempt3-installer-paths-qemu.sh --phase all
```

Result markers:

```
M4C_T66_AUTO_INSTALL_OK
M4C_T66_AUTO_TARGET_OK
M4C_T66_TRY_LIVE_OK
M4C_T66_INSTALLER_PATHS_OK
```

### 4.1 Explicit automated entry, no flag

- Serial FIFO selected the second menu entry (`*Install Ubuntu Server (automated)`); no flag medium attached.
- Kernel cmdline contained `ubuntu.autoinstall=1`.
- Installer: `UBUNTU_INSTALLER_MODE=auto`, `VERIFY=0`, `TRIGGER=cmdline`, target `/dev/vda`, full rootfs/finalize, `VERIFY_SERVICE_INSTALLED=no`, `DONE`; no live-APT markers and no failure markers.
- Attempt-3 target identifiers from this run: root UUID `12b4e3ce-d4e2-496c-8c37-9d5a083077e7`, root PARTUUID `550ffbb7-d447-4ed6-876b-cab651ee010a`, ESP UUID `5542-5554`.
- Target boot with no verify service: full systemd, `Run /sbin/init`, `systemd[1]:`, `Reached target multi-user.target`, `Started chrony.service`, login prompt; no `UBUNTU_TARGET_*` or `UBUNTU_INSTALLER_*` markers; no `Failed to start`/`Failed with result` lines.
- Target disk inspection: 140/140 dpkg statuses installed, 0 other statuses, target status SHA equals release rootfs; `/var/lib/dpkg/updates` empty; fstab root-only/no ESP; installed GRUB menu `Ubuntu Server` with default target kernel and no initrd; no chrony drop-in directory; all verify-service/timer/wants/payload paths absent; all installer payload/unit/wants absent.

### 4.2 Default `Try Ubuntu Server` entry, no flag

- No serial input; default entry 0 selected after `timeout=5`.
- Boots live full systemd to login prompt; kernel cmdline lacks `ubuntu.autoinstall`; no installer markers; no target verification markers; target disk remains untouched (2 GiB all-zero; `blkid` no data).
- Config checks: `GRUB_CONFIG_TIMEOUT=set timeout=5`, `GRUB_CONFIG_DEFAULT=set default=0`, two menu entries, first `Try Ubuntu Server`, second `Install Ubuntu Server (automated)`.
- Serial ArrowDown+Enter selection of the second entry was exercised in the automated path, confirming menu selection works.
- The T65 label defect is resolved: `Try Ubuntu Server` now accurately describes the default live-only entry.

### 4.3 T66 evidence-limits note

T66 targets deliberately have no verification service and no console credentials (`root` locked). Direct in-guest `systemctl --failed`, `dpkg --audit`, and `systemctl is-active chrony` were not run on the no-verify target, per the task instruction not to add product test services. Serial boot evidence plus read-only disk inspection are the evidence for that path; the T64 verify-mode run above does execute the full in-guest marker checks.

T66 logs: `reports/work/m4c-release-attempt3/paths/m4c-release-installer-paths-*.log`, `*-result.txt`, and `*-inspection.txt`; test disks: `data/processed/release-t66-test/verify-target.img`, `auto-target.img`, `try-target.img`.

## 5. Final checks

- T63 branding token/filename checks pass for the attempt-3 release rootfs and GRUB/live configs; `RELEASE_BRANDING_CHECK_OK`.
- T63 profile check with the T64 label override passes; `RELEASE_PROFILE_OK`.
- APT archive metadata check passes; `RELEASE_APT_METADATA_OK`.
- Live config, ISO-tree GRUB configs, and menu label contain no old `Try or Install Ubuntu Server` string and no internal M1-M4/Txx labels; labels are `Try Ubuntu Server` and `Install Ubuntu Server (automated)`.
- T64 verify-mode and T66 path logs are recorded; serial logs have no product-path label regressions.

## 6. Host rerun command (pending; host is OFF)

Host script defaults were updated for attempt 3:

- default remote dir: `/home/m1-vm/m4c-release-attempt3`
- local bundle: `reports/work/m4c-release-host-bundle-attempt3.tar.gz`
- local host log: `reports/work/m4c-release-host-attempt3.log`
- pulled logs archive: `reports/work/m4c-release-host-logs-attempt3.tar.gz`

Command:

```bash
scripts/test/m4c-release-qemu-host.sh
```

The script uploads the attempt-3 ISO/ESP/initrd/target ESP/flag, T64 verify harness, firmware, and current manifests; runs T64 verify-mode install+target on host QEMU 9.1; and pulls logs. It was **not run** in T66. Host QEMU acceptance remains pending until the test host is powered on; no host/SSH/BMC/kexec was used.

## 7. Remaining blockers

- Host QEMU attempt-3 acceptance is pending (test host OFF by request). No host or M4c completion claim.
- T66 no-verify path relies on serial + disk inspection for exact `systemctl --failed`/direct `dpkg --audit` (no credentials; no test service added). The T64 verify-mode path covers exact in-guest audit/failed-unit/chrony checks.
- Earlier T64 release blockers remain: M3 clean-build/Sources/key trust, firmware provenance, systemd-boot/UKI/Secure Boot, target kernel module tree/ESP vfat limitation, no interactive installer UI beyond the automated entry, and no official ISO signing. See attempt-2 report and T64 known blockers; attempt 3 only fixes the default GRUB label.
- No attempt-4 tree was created.

## 8. Build reproduction

```bash
scripts/release/prepare-release-full.sh
export RELEASE_OUT_BASE="$PWD/data/processed/release-final"
scripts/release/build-release-initramfs-zstd.sh
scripts/release/build-release-iso-full.sh --build
```

`build-release-iso-full.sh` sources `release-profile-full.env` (T64-owned label override); T63 `release-profile.env`, T63 templates, and T63 originals are untouched.

This is an internal community-port candidate report. It does not declare an official Ubuntu release and does not close host/M3/M4 gates.
