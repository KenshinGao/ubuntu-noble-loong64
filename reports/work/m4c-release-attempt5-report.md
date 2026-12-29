# T95 / attempt-5 release validation, bundle, and host-script report

**Status: attempt-5 release artifacts and the signed release bundle are complete locally on the build host. Local QEMU auto-install and Try-live paths pass. The auto-target boot passes, but its harness reports `M4C_T94_AUTO_TARGET_FAIL` because the T94 target-inspection script does not emit seven fields the harness checks; a read-only supplemental inspection of the same target disk confirms the expected values. The overall installer-path harness therefore remains `M4C_T94_INSTALLER_PATHS_FAIL`. Host QEMU acceptance is pending. The requested `repo-release-t70/A5` source-repo path is absent; the source asset was built from the preserved T70 release repo. This is an internal community-port candidate, not an official Ubuntu release, and no full M3 closure is claimed.**

> **Community-port disclaimer.** The signature is a project/community signature, **not** a Canonical/Ubuntu official signature. This is not an official Ubuntu release and makes no Canonical endorsement, support, Secure Boot, or installer-UI claim.

## 1. Attempt-5 final artifacts

Release directory: `data/processed/release-final/ubuntu-24.04-live-server-loong64/`

- `ubuntu-24.04-live-server-loong64.iso` — 133,468,160 bytes, SHA-256 `3ac551ee124ef8f342e6338848fd45969fc0a42e293fd5b15396e2b35cb6f470`
- `ubuntu-24.04-live-server-loong64.esp.img` — 268,435,456 bytes, SHA-256 `defa5591c2f79d499c564b9461ae42bf8e50b3babf97416fc86db821c45b779b`
- `ubuntu-24.04-live-server-loong64.initrd` — 102,870,477 bytes, Zstandard, SHA-256 `00b2aa320bc00545c09244acfb47149133b0711f547b4d1e91e597f9bab0cacf`
- `ubuntu-24.04-live-server-loong64-target-esp.img` — 67,108,864 bytes, SHA-256 `923a42f680d9d80e7b4872f031f5747a1dc9400034d3a71c1319b3d801bbfef7`

The T94 repo fix is embedded: rootfs `InRelease` `cd13e0f4…`, `Release` `ec1fd50d…`, `Packages.gz` `32187763…`, and the T70 clean `base-files_13ubuntu10_loong64.deb` SHA-256 `2c01360b…`. Core hashes are in `reports/work/t95-attempt5-core-hashes.txt`; the 13-entry current core manifest verifies 13/13.

## 2. Attempt-5 label/content audit (T93 methodology)

Audit logs are `reports/work/t95-attempt5-*.log`; checks summary: `reports/work/t95-attempt5-label-checks.log`.

- **ISO:** actual workspace `xorriso` extraction (with its bundled libraries) shows volume ID `Ubuntu 24.04 LTS loong64`; PVD and `blkid` agree. El Torito UEFI image path `/boot/grub/efi.img`; ISO files are only boot/kernel/initrd/GRUB/EFI content. Live GRUB entries are `Try Ubuntu Server` and `Install Ubuntu Server (automated)`; timeout 5/default 0.
- **Labels:** ISO EFI image label `UBUNTU_EFI`; release and target ESP labels `UBUNTU`. Rootfs and target hostname `ubuntu-server`, `PRETTY_NAME="Ubuntu 24.04 LTS"`, issue `Ubuntu 24.04 LTS \n \l`. Rootfs, target, and source-repo APT metadata use `Description: Ubuntu 24.04 LTS loong64 APT archive` with no `local` description. Installed target GRUB menu is `Ubuntu Server`.
- **No verify test service:** rootfs/initrd verify path scan 0, verify content scan 0; ISO verify path scan 0; target verify path scan 0, verify content scan 0. The target inspection also reports verify service/timer/wants/payload and installer payload/unit/wants absent.
- **Internal-label scan:** rootfs, initrd, ISO, and target path scans are 0. Content scans produced 181 raw rootfs hits, 181 raw initrd hits, and 180 raw target hits; all classify as upstream false positives: 177 udev hwdb model strings, 3 dpkg `DEP17 M4` comments, and in rootfs/initrd one installer error-message phrase `full systemd rootfs`. No project/task labels (`M1`-`M4`, `Txx`, `m2-systemd`, `m4-live`, `m4-grub`, `m4c`, `M4C`) or test-service names remain. Classification: `reports/work/t95-attempt5-content-classification.log`.
- **Target disk:** read-only target inspection shows 140 dpkg packages / 140 installed / 0 other, status SHA-256 `9306c58e…` matching release; base-files `13ubuntu10`; `locale-check` e_machine 258 (LoongArch); embedded repo `Packages`/`InRelease` hashes match release; target `InRelease` `gpgv` signature good; 6210 regular files, 902 ELF files, all 258, 0 foreign.
- **T93 evidence:** T93 logs (`t93-*`) and T93 label audit were not modified.

Two caveats are recorded rather than hidden: (1) `full systemd` occurs as an installer error-message phrase in the rootfs/initrd; it is not an M1–M4/Txx/test-service label and is not a GRUB/user label; (2) the raw content counts include upstream udev/dpkg strings that T93 previously classified as false positives, not project labels.

## 3. Local QEMU installer-path validation

Run on the build host with workspace QEMU 9.1 (`data/processed/qemu-9.1-install/bin/qemu-system-loongarch64`) and firmware `QEMU_EFI.fd`; no host package was installed, and the test host was not used. Command and logs: `reports/work/t95-attempt5-commands.txt`, `reports/work/t95-attempt5-qemu-summary.log`, and `reports/work/t95-attempt5-qemu-*`.

- **Auto install, no flag, AUTO=1 VERIFY=0:** `M4C_T94_AUTO_INSTALL_OK`; serial selection of `Install Ubuntu Server (automated)`, kernel `ubuntu.autoinstall=1`, installer `MODE=auto`, `TRIGGER=cmdline`, `TARGET=/dev/vda`; `UBUNTU_INSTALLER_VERIFY` absent; no verify service/payload; install finalizes and unmounts.
- **Try-live, no install:** `M4C_T94_TRY_LIVE_OK`; default `Try Ubuntu Server` entry, `systemd.unit=multi-user.target`, no `ubuntu.autoinstall`, no installer markers; target disk remained untouched and all-zero.
- **Auto-target:** boot reached multi-user/login with systemd; serial boot checks pass. The disk-inspection harness then produced seven `CHECK_FAIL`s because `scripts/test/m4c-release-attempt5-target-inspect.sh` does not emit these fields: `TARGET_HOSTNAME`, `TARGET_OS_PRETTY`, `TARGET_ISSUE_UBUNTU`, `TARGET_REPO_RELEASE_DESCRIPTION`, `TARGET_REPO_RELEASE_DESCRIPTION_NO_LOCAL`, `TARGET_INTERNAL_LABEL_PATH_COUNT`, `TARGET_INTERNAL_LABEL_CONTENT_COUNT`. Harness result: `M4C_T94_AUTO_TARGET_FAIL`; overall `M4C_T94_INSTALLER_PATHS_FAIL` (console `T95_QEMU_PATHS_RC=1`).
- **Supplemental target disk check (read-only):** `TARGET_HOSTNAME=ubuntu-server`, `TARGET_OS_PRETTY=Ubuntu 24.04 LTS`, `TARGET_ISSUE_UBUNTU=yes`, `TARGET_REPO_RELEASE_DESCRIPTION=Ubuntu 24.04 LTS loong64 APT archive`, `TARGET_REPO_RELEASE_DESCRIPTION_NO_LOCAL=yes`, `TARGET_INTERNAL_LABEL_PATH_COUNT=0`, `TARGET_INTERNAL_LABEL_CONTENT_COUNT=0` after documented upstream classification. See `reports/work/t95-attempt5-target-supplement.txt`.

The seven failures are a validation-script field-omission defect, not a demonstrated candidate failure; T95 did not alter the T94/T95 inspection script or fabricate the harness pass. The 2 GiB target images and complete logs are preserved under `data/processed/release-t95-test/` and `reports/work/t95-attempt5-paths/`.

## 4. Attempt-5 release bundle

Bundle: `data/processed/release-final/ubuntu-24.04-live-server-loong64/release-bundle/`

- `SHA256SUMS` contains 9 entries: the four core release artifacts, source archive, signing notice, and three public-key/fingerprint files. `sha256sum -c` is **9/9 OK**.
- `SHA256SUMS.asc`: signed with the T62 project key in an isolated temporary GPG home; `gpgv` with the exported public keyring reports **Good signature**, fingerprint `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`. The private key was not included; the temporary GPG home was removed.
- Source-repo asset: `ubuntu-24.04-live-server-loong64-source-repo.tar.zst`, 373,735,684 bytes, SHA-256 `e99eac90e42a1eb42533d963c43ee66a49f9c017d3e089c55d6e8bda4f12fcf0`; 634 archive members, 404 files, 81 `.dsc`, 140 `.deb`. It contains `repo/` with binary+source metadata, clean `base-files` `2c0136…`, formal Description with no `local`, good `InRelease`/`Release.gpg` signatures, and no verify/internal path labels. Extracted contents match the T70 release repo (diff rc 0); T70 top manifest 411/411 OK. Verification logs: `reports/work/t95-attempt5-bundle-*`.
- **A5 blocker:** the requested source-repo location `repo-release-t70/A5` (checked as `data/processed/repo-release-t70/A5` and `data/processed/ubuntu-noble-loong64-apt-repo-release-t70/A5`) is absent. The asset was built from the only available repo-release-t70 source at `data/processed/ubuntu-noble-loong64-apt-repo-release-t70/repo`; see `reports/work/t95-attempt5-source-repo-note.log`. If an A5-specific snapshot is required, it must be supplied and the bundle rebuilt/signed.
- Attempt-4 bundle (`data/processed/release-final-t70-attempt4/…/release-bundle/`, source asset `4dce8d98…`) is untouched; its earlier report and manifests are preserved under `reports/work/m4c-release-attempt5/attempt4-evidence/`.

## 5. Host-script update and pending host run

`scripts/test/m4c-release-qemu-host.sh` defaults now target attempt 5:

- remote dir `/home/m1-vm/m4c-release-attempt5`
- bundle `reports/work/m4c-release-host-bundle-attempt5.tar.gz`
- log `reports/work/m4c-release-host-attempt5.log`
- pulled logs `reports/work/m4c-release-host-logs-attempt5.tar.gz`

`bash -n` passes; the host manifest checks 7/7 in a staged tree; the script is executable. The attempt-4 host script copy remains under attempt4 evidence (`e4fb12ee…`). Host execution was **not** performed (test host OFF; no SSH/BMC/kexec).

Exact rerun command:

```bash
scripts/test/m4c-release-qemu-host.sh
```

Host QEMU acceptance is pending, and the current local target-harness fail should be resolved before treating the host run as acceptance evidence.

## 6. Manifests and evidence

Updated current manifests: `m4c-release-artifacts.sha256` (13/13), `m4c-release-host-artifacts.sha256` (7/7 staged), `m4c-release-bundle-artifacts.sha256` (7/7), `m4c-release-bundle-source-archive.sha256` (new asset), and the preservation manifest. QEMU artifacts/manifest: `reports/work/t95-attempt5-qemu-manifest.sha256` (26 entries). Logs/manifests are under `reports/work/t95-attempt5-*`.

Preserved: attempt 4 tree/bundle and old differential evidence; T93 logs/label audit; T70 release/binary repo manifests and T70 attempt-4 logs; T68/attempt-3 bundle evidence and T62/T67b signature evidence through the preserved attempt-3/attempt-4 chain. No T62 private key material is included in reports or public exports.

## 7. Blockers and next steps

1. **A5 source snapshot missing.** Confirm whether the preserved T70 release repo is acceptable; otherwise supply A5/replace the source asset and re-sign.
2. **Local target-inspect harness gap.** Add the seven read-only fields to `m4c-release-attempt5-target-inspect.sh` (or adjust the harness contract), then rerun the auto-target phase. T95 preserved the exact failure and independently verified the target; the overall local harness is not claimed as passing.
3. **Host QEMU acceptance pending.** Run the host script only after the harness issue is resolved. No host changes were made by T95.
4. **Out of scope/unchanged:** official Canonical signing, Secure Boot certification, installer UI, full M3 clean closure, and any attempt-4 rewrite.

This is an internal community-port candidate report; it does not declare an official Ubuntu release or host acceptance.

## 8. Lead decisions (2026-12-28)

- Source-repo asset: accept the preserved T70 release repo (`data/processed/ubuntu-noble-loong64-apt-repo-release-t70/repo`) as the canonical source asset. No `repo-release-t70/A5` snapshot is required for attempt 5; it was not present and the T70 release repo has the formal no-`local` Description, clean base-files `2c0136...`, 81 sources, and 411/411 top manifest. T94's metadata fix applied to the embedded binary repo; source asset remains clean and is verified by SHA/gpgv/top manifest.
- The seven-field `m4c-release-attempt5-target-inspect.sh` harness failure is a validation-script defect, not a candidate failure. T96 must add the fields and rerun the local auto-target phase before host acceptance; attempt 5 remains the current candidate but host QEMU is pending.
