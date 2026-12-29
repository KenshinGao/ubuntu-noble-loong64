# T64 release-final full-systemd ISO/installer integration — draft report (attempt 2 after host timing fix)

**Status: attempt-2 T64 candidate built and locally accepted under QEMU-only UEFI. Lead's host attempt 1 installed successfully but failed two target verification timing checks (`is-system-running=starting`) because the test verification service was `Type=oneshot`. Attempt 2 changes it to `Type=simple`, extends the wait, and fixes the host manifest-check cwd. Host attempt-2 rerun, formal M4c sign-off, and several release blockers remain open.**

> **Community port disclaimer.** This work is part of an experimental community port of Ubuntu 24.04 LTS to LoongArch64 (`loong64`). It is **not an official Ubuntu release** and must not be presented as one. Ubuntu and Ubuntu Server are trademarks of Canonical; no Canonical endorsement or support is claimed or implied.

## 1. Result summary

- T64 used the T63 release profile and sanitized release rootfs as inputs and created a **new** output tree under `data/processed/release-final/`. T60/T61/T62/T63 originals (including the T63 release rootfs and all existing T63 scripts/templates/reports) were read-only inputs and remain unchanged.
- Attempt 1 (host-tested) is preserved at `data/processed/release-final-t64-attempt1/ubuntu-24.04-live-server-loong64/`; its report/manifests/local logs and host log/bundle/logs are preserved under `reports/work/m4c-release-attempt1/`. Host attempt-1 result: install phase PASS; target functional checks PASS except `UBUNTU_TARGET_IS_SYSTEM_RUNNING` and `..._FINAL` were `starting`; the cosmetically failing host manifest check was a cwd bug. Both are fixed in attempt 2.
- The final-profile rootfs has **140 dpkg packages**, a valid signed APT source, the packaged kernel under `/boot`, and a clean release installer payload.
- The final ISO and ESP were built with the T63 profile naming/branding. The ISO has two GRUB entries:
  - `Try or Install Ubuntu Server` (default; boots live)
  - `Install Ubuntu Server (automated)` (adds `ubuntu.autoinstall=1`)
- Attempt-2 local QEMU 9.1 UEFI TCG tests passed both phases:
  - **install:** final ISO → automated installer → GPT/ESP/ext4 target, full 140-package rootfs copy, target GRUB config, clean target finalization
  - **target:** installed disk → UEFI GRUB → ext4 `/boot/grub/grub.cfg` → kernel → full systemd → verification service → poweroff
- Attempt-2 local target evidence: systemd PID 1, `is-system-running=running`, 0 failed units, 140/140 dpkg packages, `dpkg --audit` and `dpkg -C` clean before/after APT reinstall, chrony active, no chrony drop-ins, `MemoryDenyWriteExecute=yes`, signed APT update and `chrony` reinstall from the local archive both rc 0, target hostname `ubuntu-server`, target GRUB menu `Ubuntu Server`, installer payload absent from target.
- **Not claimed:** official Ubuntu release status, production installer UX, Secure Boot/UKI, systemd-boot support, target module/hardware coverage, formal M3 clean-build/Sources/key-trust closure, host QEMU confirmation.

### Important initrd finding

The gzip release initrd at ~130 MB triggers a LoongArch kernel initrd placement overlap under GRUB/UEFI:

```
INITRD: 0x03990000+0x07c38000 overlaps in-use memory region
 - disabling initrd
...
Kernel panic - not syncing: VFS: Unable to mount root fs on unknown-block(0,0)
```

This was reproduced at 3 GiB and 4 GiB QEMU memory (`reports/work/m4c-release-install-gzip-overlap.log`). T61's ~70 MB gzip initrd had booted under GRUB; this is a size/placement limit, not an installer bug. An xz initrd (~98 MB) avoided the overlap but the kernel rejected the xz settings (`rootfs image is not initramfs ... XZ decoder`); it was not used. The final initrd is zstd-compressed (~102.9 MB); the kernel has `CONFIG_RD_ZSTD=y`, unpacks it, and reaches userspace. **This is a workaround, not a structural fix**; the systemd-boot initrd-memory blocker from T61 and the underlying placement issue remain open.

## 2. Final artifacts and SHA-256 records

Manifests:

- `reports/work/m4c-release-artifacts.sha256` — main release artifact and release-rootfs records (13 lines)
- `reports/work/m4c-release-host-artifacts.sha256` — flattened host bundle manifest (7 lines)
- `reports/work/m4c-release-preservation.sha256` — original T60/T61/T62/T63/B2 inputs plus preserved attempt-1 tree/evidence hashes (59 lines)
- `reports/work/m4c-release-target-inspection.txt` — read-only target-image fstab/GRUB/APT/payload inspection

| Artifact (under `data/processed/release-final/ubuntu-24.04-live-server-loong64/`) | Bytes | SHA-256 | Notes |
|---|---:|---|---|
| `ubuntu-24.04-live-server-loong64.iso` | 133,478,400 | `5a21673ac3c2a84d0c3b33cbadf006f04bc9dccd4d79025cc8c852240a2c36d3` | ISO9660/El Torito EFI; volume label readback `Ubuntu 24.04 LTS loong64` |
| `ubuntu-24.04-live-server-loong64.esp.img` | 268,435,456 | `5ed87dd3f8d9fd170156e1acaf764039de7d1e533470f176f3aa068fd72fa68e` | 256 MiB FAT32, label `UBUNTU` |
| `ubuntu-24.04-live-server-loong64.initrd` | 102,880,946 | `44f5f16e459f2a2eafbc9c48dc5eaaace8083b4ff6ca1e72dd229c7556123bf3` | **zstd** compressed full live rootfs (not gzip) |
| `ubuntu-24.04-live-server-loong64-target-esp.img` | 67,108,864 | `923a42f680d9d80e7b4872f031f5747a1dc9400034d3a71c1319b3d801bbfef7` | 64 MiB FAT16 target ESP, label `UBUNTU`; GRUB EFI only |
| `test/ubuntu-autoinstall-flag.img` | 2,097,152 | `2bfdddf1889c406f11e6fe6b0bec2380964b1e69179ceed27678e5bfa0ad8360` | **test-only** 2 MiB FAT12 flag, label `UBUNTU_AUTO`; not in the ISO |
| `config/grub.cfg` | 706 | `176ee0844c2e26e0ef06b07f961fb5d9a8e94ceae551162ed3d124b7ac7713e5` | live ISO GRUB config (two entries) |
| `config/grub-installed.preview.cfg` | 288 | `df654c11f4a86ba0ea5afff2f3243122d9e27715110b1b293c56c6e3278501b0` | preview of installed target GRUB; target instance is generated per install |
| `rootfs/var/lib/dpkg/status` | — | `dfe105fac63feb41fac537d74fc96f45fe7bf287aa7cbaee8dcff4afe12ab87c` | final live rootfs, 140 packages |
| `rootfs/etc/apt/sources.list.d/ubuntu.sources` | 181 | `224d69ac840de81434aeb2252adcd82bec675f88b25dbdaa76837eebf88ff536` | signed-by local source, only `noble` |
| `rootfs/usr/share/keyrings/ubuntu-noble-loong64-archive-keyring.gpg` | — | `ec94361dabfca9cd5629944cc6ac89d0dd13b5d756820c9b75e920fc807421d7` | T62 archive keyring, unmodified |
| `rootfs/var/lib/ubuntu-apt/repo/dists/noble/InRelease` | — | `133a71814a865ad9839f0de9327bfddc42c2d357df4f79288884e0aa104ff45b` | same SHA as original T62 InRelease |
| `rootfs/var/lib/ubuntu-apt/repo/dists/noble/Release` | — | `f7ad8f808ed71717b0290848f255c75fc122f1725019654cbf0c92e841efeb37` | same SHA as original T62 Release |
| `rootfs/var/lib/ubuntu-apt/repo/dists/noble/main/binary-loong64/Packages.gz` | — | `ec8747e85b62ecc1b2aeccfc929f9b188a1e8388e4364172b59801bca60824a0` | same SHA as original T62 Packages.gz |

Other final artifacts/data:

- `config/loader.conf`, `config/loader-entry.conf`, `config/efi.img`, `config/grub-installed.preview.cfg` are rendered/built by the release-profile tooling.
- The APT repository embedded in the live rootfs and installed target is `/var/lib/ubuntu-apt/repo` (not `/opt/ubuntu-apt`), and the keyring is at `/usr/share/keyrings/ubuntu-noble-loong64-archive-keyring.gpg`.
- The final target test disk image is preserved at `data/processed/release-final/ubuntu-24.04-live-server-loong64/test/target.img` (2 GiB; test fixture). It is not a release artifact.
- **Attempt-1 preserved artifacts** are under `data/processed/release-final-t64-attempt1/ubuntu-24.04-live-server-loong64/`: ISO `99b35b7ec4eb47d371109185e3740fcaa94eeaa6edb3394fc52aa83dae6dd582` (133,476,352 bytes), ESP `b9278fdae150a3b4bee1655d694f8ebd45d8c0aceae2fd86f53ad1932cdbd505`, initrd `4a977522de60c54eca8ef0ea4c89961196f6e20eb2189e10cdb01cefe4070fbd` (102,877,874 bytes), target ESP `923a42f680d9d80e7b4872f031f5747a1dc9400034d3a71c1319b3d801bbfef7`, flag `2bfdddf1889c406f11e6fe6b0bec2380964b1e69179ceed27678e5bfa0ad8360`, target image, and attempt-1 report/manifests/local logs under `reports/work/m4c-release-attempt1/`. Host attempt-1 log/bundle/logs copies are in that evidence directory as well.

T62 original inputs preserved unchanged:

- keyring SHA-256: `ec94361dabfca9cd5629944cc6ac89d0dd13b5d756820c9b75e920fc807421d7`
- `InRelease`: `133a71814a865ad9839f0de9327bfddc42c2d357df4f79288884e0aa104ff45b`
- `Release`: `f7ad8f808ed71717b0290848f255c75fc122f1725019654cbf0c92e841efeb37`
- `Packages.gz`: `ec8747e85b62ecc1b2aeccfc929f9b188a1e8388e4364172b59801bca60824a0`
- keyring fingerprint: `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`
- APT metadata checked: `Origin: Ubuntu`, `Label: Ubuntu 24.04 LTS loong64`, `Suite: noble`, `Codename: noble`, `Arch: loong64`, `Components: main`. The repository `Description` includes the word `local`; this is not an internal task/milestone token and the checker accepts it.

## 3. What T64 added

New T64 files (T63 originals untouched):

- `scripts/release/prepare-release-full.sh` — copies the T63 sanitized rootfs into `release-final`; adds T62 repo/keyring/sources, packaged kernel, installer/finalizer/verification payload, target ESP, installer tools, and target-format libs; runs branding checks.
- `scripts/release/build-release-initramfs-zstd.sh` — new zstd initrd builder needed for boot.
- `scripts/release/build-release-iso-full.sh` — copy of the T63 ISO builder using `grub.cfg.full.in`.
- `scripts/release/build-target-esp.sh` — builds the 64 MiB FAT16 target ESP with a formal `UBUNTU` label.
- `scripts/release/templates/branding.env.in` — embedded branding values.
- `scripts/release/templates/grub.cfg.full.in` — live ISO GRUB config with the two entries.
- `scripts/release/templates/ubuntu-offline.sources.in` — local embedded-repo APT source, `Suites: noble` only.
- `scripts/release/payload/ubuntu-installer.sh` — live automated installer/finalizer orchestration.
- `scripts/release/payload/finalize-installed-root.sh` — clean embedded finalizer (no internal task labels); uses shell/sed because the target rootfs has no Python.
- `scripts/release/payload/verify-service.sh` — target verification (test-only, only installed in verify mode).
- `scripts/release/payload/ubuntu-installer.service` — live installer unit.
- `scripts/release/payload/ubuntu-release-verify.service` and `.timer` — test-only target verification unit/timer; service is now `Type=simple` and the script waits for `running` (see attempt-2 changes).
- `scripts/test/m4c-release-qemu.sh` — local QEMU two-phase harness with marker checks.
- `scripts/test/m4c-release-qemu-host.sh` — lead/QA host upload-and-run script (not executed).

T63 originals include the existing T63 release scripts, templates, `reports/work/release-naming-report.md`, and the T63 sanitized staging rootfs `data/processed/release/ubuntu-24.04-live-server-loong64/rootfs`. The preservation manifest records their current hashes; T63's `build-release-initramfs.sh` (gzip) remains in place but is **not** the final initrd builder for this payload.

### Attempt-2 changes after host attempt 1

- `ubuntu-release-verify.service` changed from `Type=oneshot` to `Type=simple`; its start job now completes immediately, so it no longer holds the systemd startup transaction open while the test script waits for `running`.
- `ubuntu-release-verify.timer` now uses `OnBootSec=1s`; the service remains ordered after `multi-user.target`. Local attempt 2 deliberately starts verification while `systemd-update-utmp-runlevel.service` is still finishing and still reaches `running`.
- `verify-service.sh` waits up to 600 s for `is-system-running` to leave `starting`/`initializing`, then performs the unchanged checks.
- `m4c-release-qemu-host.sh` now runs the bundle manifest check from inside the bundle: `( cd "$B" && sha256sum -c m4c-release-host-artifacts.sha256 )`. A local flattened-bundle manifest check with all seven entries passed.
- Attempt-1 tree, report, manifests, local logs, host log, 322 MB host bundle, and host logs tar are preserved under `data/processed/release-final-t64-attempt1/` and `reports/work/m4c-release-attempt1/`.

### Rootfs preparation facts

- Source: `data/processed/release/ubuntu-24.04-live-server-loong64/rootfs` (T63 sanitized staging; 140 packages).
- Output: `data/processed/release-final/ubuntu-24.04-live-server-loong64/rootfs`.
- Added:
  - `/var/lib/ubuntu-apt/repo` (T62 signed repo copy; 46 MB-class archive)
  - `/usr/share/keyrings/ubuntu-noble-loong64-archive-keyring.gpg`
  - `/etc/apt/sources.list.d/ubuntu.sources`
  - `/boot/vmlinuz-6.8.0-163-generic` (packaged kernel, 12,378,624 bytes)
  - `/usr/lib/ubuntu-installer/` (scripts, templates, `branding.env`, `mke2fs.conf`, target ESP, e2fsprogs/partition tools and needed libs)
  - enabled `ubuntu-installer.service` in the live image
- The installer tools and target ESP are unmanaged payload files; dpkg package count remains **140**.
- `/opt` is left empty; the repository is under `/var/lib/ubuntu-apt/repo` so T63's generic `/opt` task-token scan does not flag stock package metadata.
- Live installer service is enabled via `/etc/systemd/system/multi-user.target.wants/ubuntu-installer.service` → `/usr/lib/systemd/system/ubuntu-installer.service`.
- Final rootfs branding check:

```
ROOTFS_INTERNAL_TOKEN_CHECK=clean
ROOTFS_TASK_ID_CHECK=clean
ROOTFS_FILENAME_CHECK=clean
ROOTFS_HOSTNAME=ubuntu-server
ROOTFS_HOSTS=ok
ROOTFS_OS_RELEASE=ok
ROOTFS_MACHINE_ID=empty
CONFIG_TOKEN_CHECK=clean <final config/grub.cfg>
RELEASE_BRANDING_CHECK_OK
RELEASE_APT_METADATA_OK
release_dpkg_packages=140
```

The local QEMU serial logs for the final install and target phases were also scanned with the T63 forbidden-pattern regexes: **0 explicit internal-token hits and 0 generic task-ID hits**.

## 4. Live ISO, installer and installed target behavior

### GRUB/live ISO

`config/grub.cfg` (also embedded in the ISO at `/boot/grub/grub.cfg`) has:

```
menuentry 'Try or Install Ubuntu Server' --id ubuntu-server {
  search --no-floppy --file --set=root /boot/vmlinuz-6.8.0-163-generic
  linux /boot/vmlinuz-6.8.0-163-generic console=tty0 console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1
  initrd /boot/initrd.img
  boot
}
menuentry 'Install Ubuntu Server (automated)' --id ubuntu-server-automated {
  search --no-floppy --file --set=root /boot/vmlinuz-6.8.0-163-generic
  linux /boot/vmlinuz-6.8.0-163-generic console=tty0 console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1 ubuntu.autoinstall=1
  initrd /boot/initrd.img
  boot
}
```

- The default entry boots the live system and does **not** install unless the flag medium is present. This is the current automated-install design; there is no interactive installer UI.
- The second entry adds `ubuntu.autoinstall=1`; the installer also accepts an explicit `ubuntu.target=/dev/...`.
- The test flag medium (`UBUNTU_AUTO`) is read-only as a QEMU disk and triggers the same automated path with verification mode enabled. It is a test hook and is not part of the ISO.
- The ISO volume label is `Ubuntu 24.04 LTS loong64`. xorriso emits warnings that the label is problematic for Joliet (24 > 16) and does not comply with ISO 9660 naming rules; the PVD readback is correct. The EFI El Torito boot path does not depend on the volume label. This should be reviewed against the final naming policy if Joliet label compliance is required.
- `scripts/release/check-apt-release-metadata.sh` passes against the T62 archive metadata.

### Installer flow (live)

1. `ubuntu-installer.service` runs at multi-user. It exits silently unless `ubuntu.autoinstall=1` or the `UBUNTU_AUTO` flag medium is present.
2. In verify mode it runs live `apt-get update` and `apt-get install --reinstall -y chrony` against the signed local archive. Final log: `UBUNTU_INSTALLER_LIVE_APT_UPDATE_RC=0`, `UBUNTU_INSTALLER_LIVE_APT_REINSTALL_RC=0`.
3. Selects `/dev/vda` in QEMU (first whole disk ≥ 1 GiB, excluding the flag disk); writes GPT with:
   - ESP: 2048 sectors start, 131072 sectors (64 MiB)
   - root: starts at sector 133120, rest of disk
4. `dd`s the embedded 64 MiB target ESP image (formal `UBUNTU` label) to the ESP; `mkfs.ext4 -F -q -L ubuntu-root` on root; reads root UUID, root PARTUUID, ESP UUID. This follows the previously verified B2/M4a target-ESP mechanism (prebuilt formal-label target ESP written to the GPT ESP window) rather than a target-stage `grub-install`.
   - Partition/format tooling is carried only by the live installer: `sfdisk`, `mke2fs`/`mkfs.ext4`, and the required libfdisk/libsmartcols/libtinfo/libreadline/libext2fs/libcom_err/libblkid/libuuid/libe2p libraries are copied from the B2 live rootfs into `/usr/lib/ubuntu-installer/bin` and `/usr/lib/ubuntu-installer/lib`, with `LD_LIBRARY_PATH` and `MKE2FS_CONFIG` set. The target rootfs does not retain these payload copies after finalization.
5. Mounts root at `/target`, copies the full live rootfs top-level trees (excluding virtual `/proc`, `/sys`, `/dev`, `/run`, `/tmp`), creates fresh runtime directories, and calls the clean embedded finalizer with the real root PARTUUID, kernel name, root UUID and ESP UUID.
6. Finalizer removes `/usr/lib/ubuntu-installer`, the live installer unit and its enablement symlink from the target; writes target hostname/hosts/os-release/issue/machine-id; writes target `/boot/grub/grub.cfg` (menu `Ubuntu Server`, `root=PARTUUID=... ro`, no initrd); writes target `/etc/fstab` with only the root ext4 line.
7. In verify mode only, installs `/usr/lib/ubuntu-verify/verify-service.sh`, `/etc/systemd/system/ubuntu-release-verify.service` and `.timer`, and enables the timer. The verifier is `Type=simple`; its start job completes immediately and the script waits up to 600 s for `is-system-running=running` before checking. Normal automated mode does not install the verification service.
8. Syncs, unmounts target, prints `UBUNTU_INSTALLER_DONE`, powers off.

Final run root/ESP identity (example; values change per install):

```
UBUNTU_INSTALLER_TARGET=/dev/vda
UBUNTU_INSTALLER_ROOT_UUID=ef037132-6c36-419b-8217-84b78f64a0ac
UBUNTU_INSTALLER_ROOT_PARTUUID=1e3600c0-cc4c-414d-bb46-fd2a7f6f9e48
UBUNTU_INSTALLER_ESP_UUID=5542-5554
UBUNTU_INSTALLER_FINALIZE_OK
UBUNTU_INSTALLER_VERIFY_SERVICE_INSTALLED=yes
UBUNTU_INSTALLER_DONE
```

Target read-only host inspection (`reports/work/m4c-release-target-inspection.txt`) confirms:

- `/etc/fstab` contains only the root line; **no ESP mount line**.
- `/boot/grub/grub.cfg` has only the installed `Ubuntu Server` entry with `root=PARTUUID=1e3600c0-cc4c-414d-bb46-fd2a7f6f9e48 ro`.
- `/etc/apt/sources.list.d/ubuntu.sources` is present in the target.
- `/usr/lib/ubuntu-installer` is absent in the target.

The target ESP is used by firmware/GRUB; the target rootfs has no `/lib/modules` tree and `vfat` is `m`, so Linux intentionally does not mount the ESP. `/boot/efi` exists but is empty/unmounted. This is fine for the tested QEMU target (0 failed units) but is a **hardware/module support limitation** for broader real-hardware use.

### Target verification (test-only)

The verification service is installed only in verify mode. It waits for systemd and checks systemd, dpkg, chrony, signed APT update/reinstall, branding, GRUB menu, and installer-payload absence, then powers off. Target phase markers all passed, including:

```
UBUNTU_TARGET_PID1_COMM=systemd
UBUNTU_TARGET_PID1_EXE=/usr/lib/systemd/systemd
UBUNTU_TARGET_IS_SYSTEM_RUNNING=running
UBUNTU_TARGET_FAILED_UNIT_COUNT=0
UBUNTU_TARGET_DPKG_TOTAL=140
UBUNTU_TARGET_DPKG_INSTALLED=140
UBUNTU_TARGET_DPKG_AUDIT=clean
UBUNTU_TARGET_DPKG_CRC=clean
UBUNTU_TARGET_CHRONY_ACTIVE=active
UBUNTU_TARGET_CHRONY_DROPIN_COUNT=0
UBUNTU_TARGET_CHRONY_MDWX=yes
UBUNTU_TARGET_APT_SOURCE_SIGNED_BY=yes
UBUNTU_TARGET_APT_UPDATE_RC=0
UBUNTU_TARGET_APT_SIGNED=yes
UBUNTU_TARGET_APT_SOURCE=file:/var/lib/ubuntu-apt/repo
UBUNTU_TARGET_APT_REINSTALL_RC=0
UBUNTU_TARGET_DPKG_TOTAL_AFTER=140
UBUNTU_TARGET_DPKG_INSTALLED_AFTER=140
UBUNTU_TARGET_DPKG_AUDIT_AFTER=clean
UBUNTU_TARGET_DPKG_CRC_AFTER=clean
UBUNTU_TARGET_HOSTNAME=ubuntu-server
UBUNTU_TARGET_OS_PRETTY=Ubuntu 24.04 LTS
UBUNTU_TARGET_GRUB_MENU_TITLE=Ubuntu Server
UBUNTU_TARGET_INSTALLER_PAYLOAD_ABSENT=yes
UBUNTU_TARGET_IS_SYSTEM_RUNNING_FINAL=running
UBUNTU_TARGET_DONE
```

Attempt 1 on the host failed only the two `running` checks: its `Type=oneshot` verification service was itself an outstanding job in the boot transaction, so waiting for `is-system-running=running` inside it could not complete. In the attempt-2 local target log, `Started ubuntu-release-verify.service` and `UBUNTU_TARGET_START` occur before `systemd-update-utmp-runlevel.service` finishes, followed by `UBUNTU_TARGET_IS_SYSTEM_RUNNING=running` and `UBUNTU_TARGET_IS_SYSTEM_RUNNING_FINAL=running`. This exercises the early-start path that failed on the slower host; `Type=simple` lets systemd boot finish while the verify script waits, with no weakened checks.

The final target verification uses plain `apt-get update` / `apt-get install --reinstall -y chrony` (no date-check bypass). Live installer APT commands are likewise plain. Both rc 0.

### Autoinstall path coverage caveat

The local QEMU run used the default GRUB entry with the `UBUNTU_AUTO` flag disk, so it exercised the flag-triggered automated, verify-enabled path. The explicit `ubuntu.autoinstall=1` entry is present in the ISO and checked in the GRUB config, but was **not separately booted**. The non-verified normal automated path (`ubuntu.autoinstall=1`, `VERIFY=0`) is implemented but was **not separately QEMU-tested**. The default `Try or Install Ubuntu Server` entry alone only boots live and does not install.

## 5. APT signed archive details

Final rootfs `/etc/apt/sources.list.d/ubuntu.sources`:

```
Types: deb
URIs: file:///var/lib/ubuntu-apt/repo
Suites: noble
Components: main
Signed-By: /usr/share/keyrings/ubuntu-noble-loong64-archive-keyring.gpg
```

- The T62 repo is copied bit-for-bit into `/var/lib/ubuntu-apt/repo`; the T62 keyring and metadata hashes are unchanged.
- No `trusted=yes` and no `[trusted=yes]`; APT verification is keyring-based.
- `Suites: noble` only, because the T62 archive contains only `dists/noble`; the T63 `ubuntu.sources.in` template with `noble-updates noble-security` remains preserved but is not used for this embedded archive. Official updates/security suites are a remaining open item.
- `apt-get update` and `apt-get install --reinstall -y chrony` succeed in the live environment and in the installed target, with `apt-cache policy chrony` showing `file:/var/lib/ubuntu-apt/repo`.
- The local archive key is a project/community key, not an Ubuntu archive key; trust/provenance and key rotation/expiry need formal review.
- The T62 repo contains binary packages only; no `deb-src`/`Sources` support is included. M3 clean-build/Sources/licensing closure remains open.

## 6. Local QEMU acceptance (final run)

Environment:

- `qemu-system-loongarch64` 9.1 from `data/processed/qemu-9.1-install/bin/qemu-system-loongarch64`
- `-machine virt -cpu la464 -m 3G -smp 1 -accel tcg -nographic -no-reboot -nic none`
- EDK2 source firmware fixture `data/processed/m4-grub/firmware-built/QEMU_EFI.fd`
  - SHA-256 `9984779e662c2009f2740ed2e85f586e4c6ac6de7dea63986a09e74c76af2443`
  - This is a test fixture from the T61 Debian edk2 source build; firmware provenance/licensing remains open.
- ISO booted as `scsi-cd`; target as `virtio-blk` (`/dev/vda`, 2 GiB sparse image); flag as read-only second `virtio-blk` (`/dev/vdb`).

Final commands and results:

```
scripts/test/m4c-release-qemu.sh --phase install
  -> M4C_RELEASE_INSTALL_OK, checks_failed=0
scripts/test/m4c-release-qemu.sh --phase target
  -> M4C_RELEASE_TARGET_OK, checks_failed=0
```

Logs:

- `reports/work/m4c-release-install.log`
- `reports/work/m4c-release-install-result.txt`
- `reports/work/m4c-release-target.log`
- `reports/work/m4c-release-target-result.txt`
- `reports/work/m4c-release-target-inspection.txt`
- Build/prep logs: `reports/work/m4c-release-prepare.log`, `reports/work/m4c-release-initramfs-zstd.log`, `reports/work/m4c-release-iso-build.log`
- Preserved gzip-initrd failure evidence: `reports/work/m4c-release-install-gzip-overlap.log`

Install phase key markers:

```
UBUNTU_INSTALLER_START
UBUNTU_INSTALLER_MODE=auto
UBUNTU_INSTALLER_VERIFY=1
UBUNTU_INSTALLER_TRIGGER=flag
UBUNTU_INSTALLER_TARGET=/dev/vda
UBUNTU_INSTALLER_LIVE_APT_UPDATE_RC=0
UBUNTU_INSTALLER_LIVE_APT_REINSTALL_RC=0
UBUNTU_INSTALLER_PARTITIONS_OK esp=/dev/vda1 root=/dev/vda2
UBUNTU_INSTALLER_ESP_WRITTEN
UBUNTU_INSTALLER_ROOT_FS_WRITTEN
UBUNTU_INSTALLER_ROOTFS_COPIED
UBUNTU_INSTALLER_FINALIZE_OK
UBUNTU_INSTALLER_VERIFY_SERVICE_INSTALLED=yes
UBUNTU_INSTALLER_ROOTFS_UMOUNTED
UBUNTU_INSTALLER_DONE
```

Target boot log shows:

```
BdsDxe: starting Boot0001 "UEFI Misc Device" ...
Booting `Ubuntu Server'
Kernel command line: ... root=PARTUUID=1e3600c0-cc4c-414d-bb46-fd2a7f6f9e48 ro ...
Run /sbin/init as init process
```

The verification timer starts 1 s after boot; the verifier service is `Type=simple` and waits for systemd to reach `running`. In the local attempt-2 target log it starts while `systemd-update-utmp-runlevel.service` is still finishing and still reports `running`; this is the regression scenario that failed on the slower host in attempt 1.

## 7. Build reproduction

From the workspace root:

```bash
# 1) final-profile rootfs (new release-final tree; refuses existing output)
scripts/release/prepare-release-full.sh

# 2) zstd initrd (required for this payload size; gzip initrd boots fail)
export RELEASE_OUT_BASE="$PWD/data/processed/release-final"
scripts/release/build-release-initramfs-zstd.sh

# 3) live ESP + ISO (two-entry GRUB config)
scripts/release/build-release-iso-full.sh --build

# 4) local QEMU install + target verification
scripts/test/m4c-release-qemu.sh --phase all
```

`build-release-iso-full.sh` is a T64 copy of the T63 builder with only the GRUB template selection changed to `grub.cfg.full.in`; the T63 script remains untouched. The final ISO's `/boot/grub/grub.cfg` is the two-entry config shown above.

## 8. Lead/QA host QEMU rerun (attempt-1 evidence preserved; attempt-2 pending)

Host attempt 1 was run by lead/QA, not by this release session; this work did not use SSH/BMC/kexec or host package installs. Its evidence is preserved under `reports/work/m4c-release-attempt1/` (host log, 322 MB host bundle, host logs tar, console log/rc, report/manifests, local logs). The original `reports/work/m4c-release-host.*` paths still hold attempt-1 files until the next host run overwrites them; the attempt-1 copies are the preserved reference.

Host attempt-1 result:

- install phase PASS (`M4C_RELEASE_INSTALL_OK`, all install checks)
- target phase functional checks passed but `M4C_RELEASE_TARGET_FAIL`: `UBUNTU_TARGET_IS_SYSTEM_RUNNING=starting` and `..._FINAL=starting`. The test verification unit was `Type=oneshot`, so its start job stayed pending in the systemd startup transaction while the script waited for `running`; the wait ended after 120 s.
- the host bundle manifest check printed seven `FAILED open or read` lines because `sha256sum -c` ran outside the bundle root. This was cosmetic and is fixed.
- the other target checks passed on the host: PID1 systemd, 0 failed units, 140/140 dpkg packages, audit/CRC clean, chrony active/no drop-ins/MDWX=yes, signed APT reinstall, hostname, GRUB menu, installer payload absent, and root PARTUUID.

Attempt-2 fixes:

- `ubuntu-release-verify.service` is now `Type=simple`; its start job completes immediately and no longer holds the startup transaction. `verify-service.sh` waits up to 600 s for `is-system-running` to leave `starting`/`initializing`, then runs the unchanged checks.
- `ubuntu-release-verify.timer` now uses `OnBootSec=1s`; the service remains ordered after `multi-user.target`. Local attempt 2 deliberately starts verification while `systemd-update-utmp-runlevel.service` is still finishing and still reaches `running`.
- `m4c-release-qemu-host.sh` now runs `( cd "$B" && sha256sum -c m4c-release-host-artifacts.sha256 )`; a local flattened-bundle manifest check with all seven entries passed.
- The host bundle will be rebuilt from the new attempt-2 artifacts when the runner is invoked; attempt-1 bundle is preserved.

Host attempt-2 rerun remains pending. Command:

```bash
scripts/test/m4c-release-qemu-host.sh
```

What it does:

- verifies local final artifacts and manifests exist
- builds `reports/work/m4c-release-host-bundle.tar.gz` containing the ISO, ESP, initrd, target ESP, test flag image, `scripts/test/m4c-release-qemu.sh`, the EDK2 firmware fixture, artifact manifest, and flattened host manifest
- uploads it with the existing `scripts/test/loongson-scp.sh` to default `/home/m1-vm/m4c-release` (override with `M4C_HOST_DIR`)
- extracts it on the host, creates a fresh 2 GiB sparse target image, verifies the bundle manifest from the bundle root, and runs the same harness on host QEMU 9.1
- pulls logs to `reports/work/m4c-release-host-logs.tar.gz`
- default host QEMU path: `/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64` (override `M4C_HOST_QEMU`)

The script reports `M4C_RELEASE_QEMU_HOST_OK` only if the host log contains `M4C_HOST_EXIT=0` and `M4C_RELEASE_QEMU_OK`. It does not install host packages, use the BMC, change host boot/NVRAM, or run kexec.

Lead checklist:

1. Run `sha256sum -c reports/work/m4c-release-artifacts.sha256` from the workspace root before upload (new attempt-2 hashes).
2. Run `scripts/test/m4c-release-qemu-host.sh` and confirm `M4C_RELEASE_QEMU_HOST_OK` / `M4C_HOST_EXIT=0`.
3. Confirm `reports/work/m4c-release-host.log` and the fetched target log show `M4C_RELEASE_INSTALL_OK`, `M4C_RELEASE_TARGET_OK`, `UBUNTU_TARGET_IS_SYSTEM_RUNNING=running`, and `UBUNTU_TARGET_IS_SYSTEM_RUNNING_FINAL=running`.
4. Observe the explicit `ubuntu.autoinstall=1` GRUB entry and, if required, the non-verified normal automated path; consider adding both to host acceptance.
5. Resolve the remaining gates below before any release/publication decision.

Host attempt-2 pending is the main acceptance gap: local attempt-2 proves the fix, but host confirmation and the M3/release gates are not closed. Attempt-1 host evidence remains preserved.

## 9. Preservation and boundaries

- No T60, T61, T62, T63/B2 original artifacts were overwritten. T63 staging rootfs remains at `data/processed/release/ubuntu-24.04-live-server-loong64/rootfs`; T62 originals remain at `data/processed/ubuntu-noble-loong64-apt-repo`; T60 rootfs/initrd, T61 logs/results, B2 target ESP/GRUB EFI/kernel, and T63 scripts/templates/report are recorded in `reports/work/m4c-release-preservation.sha256`.
- **Attempt-1 preservation:** the old tree was moved to `data/processed/release-final-t64-attempt1/ubuntu-24.04-live-server-loong64/` (old ISO/ESP/initrd/target ESP/flag/target image). Attempt-1 report/manifests/local logs and host log/bundle/logs are preserved under `reports/work/m4c-release-attempt1/`; the 322 MB host bundle is part of that evidence set.
- `reports/work/m4c-release-preservation.sha256` now has 59 entries: the original T60/T61/T62/T63/B2 input hashes plus attempt-1 tree release artifacts and attempt-1 evidence hashes.
- Selected preservation hashes:
  - T60 full rootfs dpkg status: `dfe105fac63feb41fac537d74fc96f45fe7bf287aa7cbaee8dcff4afe12ab87c`
  - T60 gzip initrd: `ad452161b7df5b9be4d5540a4377db8711c2e2712c864bc35183c4cb628c0b81`
  - T61 GRUB-ISO log: `3524f75488b984cbc9a66afb00fdf8ae2c2689f0465ce243382ea1f2a2449bab`
  - T62 keyring/InRelease/Release/Packages as above
  - T63 rootfs dpkg status: `dfe105fac63feb41fac537d74fc96f45fe7bf287aa7cbaee8dcff4afe12ab87c`
  - T63 `release-profile.env`: `a3cfd5819ebab95351debfd41b57db22d491ad50c50a6b54833554a7c90fb996`
  - T63 `reports/work/release-naming-report.md`: `dc0eec9447b7256186a0d8708a9cec680225e57a6fb876481f681ba679096ce2`
  - B2 target ESP: `d5079e8451fb68859456eb9bb185c7727d17c86602231f06f6c1037ead33a4ea`
  - T61 GRUB EFI: `e25f1cafc23fb31e4ecdce9addc85c4bfa093b8a5f74454a1092c68206452895`
  - packaged kernel: `f0819a5b133701ff61edf03d22457c8a050f0213bb1fd430a616acd136965fcb`
  - EDK2 firmware fixture: `9984779e662c2009f2740ed2e85f586e4c6ac6de7dea63986a09e74c76af2443`
  - attempt-1 ISO: `99b35b7ec4eb47d371109185e3740fcaa94eeaa6edb3394fc52aa83dae6dd582`
  - attempt-1 ESP: `b9278fdae150a3b4bee1655d694f8ebd45d8c0aceae2fd86f53ad1932cdbd505`
  - attempt-1 initrd: `4a977522de60c54eca8ef0ea4c89961196f6e20eb2189e10cdb01cefe4070fbd`
- T64 attempt 2 created only new files; no git commits, README/handoff/docs edits, host package installs, SSH/BMC/kexec, or network access were used.
- The target test flag image and target disk image are internal test fixtures under `release-final/.../test/`; they are not part of the ISO and must not be shipped as production release content. Attempt-1 copies of those fixtures are under the preserved attempt-1 tree.

## 10. Remaining blockers and open items

1. **Host QEMU acceptance** — host attempt 1 (lead) installed successfully but failed the two target `running` checks because the test verifier was a `oneshot` start job, and its manifest check ran outside the bundle root. Attempt 2 fixes both; local attempt-2 install+target pass. Host attempt-2 rerun remains pending; no formal M4c completion claim.
2. **M3 clean-build / Sources / key trust** — T62 supplies a locally signed binary archive with a project key; no Ubuntu archive key, no official archive/security suites, no source packages (`Sources`/`deb-src`), and no clean-build reproducibility sign-off in this report.
3. **APT suite coverage** — embedded source is `noble` only; `noble-updates`/`noble-security` are absent. The release-profile placeholder for official archive URI/keyring remains open for a real release.
4. **Firmware provenance** — EDK2 firmware fixture is from a Debian edk2 source build; formal firmware provenance/licensing/version decision and real-hardware firmware validation remain open.
5. **systemd-boot / UKI / Secure Boot** — T61 systemd-boot blocker (initrd memory overlap) is not solved; this candidate uses GRUB direct. No UKI, no Secure Boot/shim, no signed boot chain.
6. **Initrd placement** — zstd is a workaround for the large rootfs+repo payload; the underlying LoongArch initrd overlap issue remains. Any future payload growth or different firmware/kernel may reintroduce it.
7. **Target kernel modules/hardware** — target rootfs has no `/lib/modules`; only built-in ext4/virtio and the tested QEMU environment are covered. ESP is not mounted in Linux because `vfat` is modular and absent. Real-hardware storage/network/ESP support needs a module strategy.
8. **Installer UX/features** — no interactive Subiquity-style UI; default live entry does not install; automated entry and flag-only trigger; no user/password setup or disk-selection UI; first eligible disk is auto-selected (explicit `ubuntu.target=` is supported for testing); `VERIFY=0` path and explicit `ubuntu.autoinstall=1` menu selection were not separately QEMU-tested; flag medium is a test-only hook.
9. **Boot integration** — target ESP is a prebuilt formal-label image written to the ESP; target `grub-install`/NVRAM BootOrder is not performed. Removable-path GRUB works in QEMU; physical firmware boot-order behavior needs confirmation.
10. **Volume label warnings** — xorriso warns about the 24-character label for Joliet/ISO 9660 rules; PVD label is correct. Review naming policy/Joliet label behavior.
11. **Release surface** — no official ISO signing/gpg signing or formal release metadata/signature chain beyond the artifact SHA manifest; no official Ubuntu status; community-port disclaimer applies to all artifacts and messaging.
12. **T63 checklist items still relevant** — official archive URI/keyring; systemd-boot blocker; firmware provenance; full M3/M4 gates. Host QEMU is now the immediate lead action.

## 11. Final compliance statement

This is an internal T64 attempt-2 candidate report for a community LoongArch64 port. It does not declare an official Ubuntu release, does not claim Canonical support, and does not close M3/M4 release gates. The attempt-2 final-profile ISO/initrd/ESP/target ESP artifacts and local QEMU evidence are under `release-final/` and `reports/work/`; attempt-1 artifacts and evidence are preserved under `release-final-t64-attempt1/` and `reports/work/m4c-release-attempt1/` for lead/QA review. Attempt-2 host validation remains pending.
