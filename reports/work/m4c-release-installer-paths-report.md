# T65 local validation of T64 installer paths — report

**Status: both previously untested installer paths were exercised on the local build host and behaved correctly. One user-facing label/UX defect was found (inaccurate default GRUB entry label); it is reported here, not silently accepted. T64 attempt-2 final artifacts were not rebuilt or modified; no attempt 3 was created. Host QEMU acceptance remains paused/pending.**

> **Community port disclaimer.** This is an internal validation report for an experimental community port of Ubuntu 24.04 LTS to LoongArch64. It is **not an official Ubuntu release** and must not be presented as one. No Canonical endorsement is claimed.

## 1. Scope and policy

- T65 was local-build-host-only. The Loongson test host was off by user request; **no SSH, BMC, kexec, host package installs, or host boot changes** were used.
- T64 attempt-2 final artifacts were preserved and verified unchanged:
  - ISO `data/processed/release-final/ubuntu-24.04-live-server-loong64/ubuntu-24.04-live-server-loong64.iso`
    - SHA-256 `5a21673ac3c2a84d0c3b33cbadf006f04bc9dccd4d79025cc8c852240a2c36d3`
  - initrd `.../ubuntu-24.04-live-server-loong64.initrd`
    - SHA-256 `44f5f16e459f2a2eafbc9c48dc5eaaace8083b4ff6ca1e72dd229c7556123bf3`
  - attempt 1 and T60/T61/T62/T63 originals were not modified.
- Test-only artifacts are under `data/processed/release-t65-test/`; new scripts are under `scripts/test/m4c-release-*`; logs/results are under `reports/work/m4c-release-installer-paths-*`.
- No product test service (including the T64 verify service) was added to either target. Target console login is not available: root is locked (`/etc/shadow` root field `*`), so the task relied on serial boot/console evidence plus read-only target-disk inspection, as requested.

## 2. Results at a glance

| Path / question | Result | Evidence |
|---|---|---|
| Explicit `Install Ubuntu Server (automated)` entry, no flag medium | **PASS — installs with `ubuntu.autoinstall=1`, `VERIFY=0`, `TRIGGER=cmdline`** | `m4c-release-installer-paths-auto-install-result.txt` and `.log` |
| Installed no-verify target boot | **PASS — full systemd reaches multi-user and login prompt; no verify-service markers** | `m4c-release-installer-paths-auto-target-result.txt` and `-auto-target-boot.log` |
| Installed target disk | **140/140 dpkg statuses installed, 0 other statuses; status SHA equals release rootfs; no chrony drop-in; no installer/verify payload or units; root fstab and `Ubuntu Server` GRUB** | `m4c-release-installer-paths-auto-target-inspection.txt` |
| Default `Try or Install Ubuntu Server` entry, no flag / no `ubuntu.autoinstall` | **PASS — boots live full systemd; does NOT auto-install; target disk remains all-zero** | `m4c-release-installer-paths-try-live-result.txt` and `.log` |
| GRUB menu selection | **Available and exercised**: serial ArrowDown + Enter selected the second entry; `GRUB_TIMEOUT=5`, `default=0`, 2 entries | auto-install log/result; try result config lines |
| Is the `Try or Install Ubuntu Server` label accurate? | **No — real user-facing UX/labeling defect**: the default entry only boots live; there is no interactive installer UI | Section 5 |
| Product test service added? | **None** | Target inspection: absence of all verify/installer paths; installer marker `VERIFY_SERVICE_INSTALLED=no` |

No functional defect was found in either installer path. The only product defect found is the inaccurate default-entry label.

## 3. Path A — explicit automated GRUB entry, no flag medium

Tested the **final T64 ISO itself** (not a test-ISO copy) with EDK2 firmware and local QEMU 9.1 TCG. No flag disk was attached. The GRUB menu was displayed, and a serial FIFO sent ArrowDown then Enter to select the second entry (`Install Ubuntu Server (automated)`). The menu log shows `*Install Ubuntu Server (automated)` highlighted and the following kernel command line:

```
Kernel command line: ... systemd.unit=multi-user.target systemd.show_status=1 ubuntu.autoinstall=1
```

Installer evidence (from `m4c-release-installer-paths-auto-install.log`):

```
UBUNTU_INSTALLER_START
UBUNTU_INSTALLER_MODE=auto
UBUNTU_INSTALLER_VERIFY=0
UBUNTU_INSTALLER_TRIGGER=cmdline
UBUNTU_INSTALLER_TARGET=/dev/vda
UBUNTU_INSTALLER_PARTITIONS_OK esp=/dev/vda1 root=/dev/vda2
UBUNTU_INSTALLER_ESP_WRITTEN
UBUNTU_INSTALLER_ROOT_FS_WRITTEN
UBUNTU_INSTALLER_ROOT_UUID=4c4724a0-da07-4bf2-bdb2-b3e665f11d35
UBUNTU_INSTALLER_ROOT_PARTUUID=980bbd65-afe0-4430-9563-3e8021681ca5
UBUNTU_INSTALLER_ROOTFS_COPIED
UBUNTU_INSTALLER_FINALIZE_OK
UBUNTU_INSTALLER_VERIFY_SERVICE_INSTALLED=no
UBUNTU_INSTALLER_ROOTFS_UMOUNTED
UBUNTU_INSTALLER_DONE
```

Confirmed for this path:

- No `UBUNTU_INSTALLER_LIVE_APT_UPDATE_RC` / `...REINSTALL_RC` markers (correct for `VERIFY=0`; no live APT test was run).
- No `UBUNTU_INSTALLER_FAILED=` and no kernel panic.
- Installer `VERIFY_SERVICE_INSTALLED=no`.

### Installed target boot (no verify service)

The installed 2 GiB target disk was booted alone with firmware; no ISO, no flag, no serial key input. The target boots via its ESP GRUB to the installed `Ubuntu Server` entry:

```
Booting `Ubuntu Server'
Kernel command line: BOOT_IMAGE=/boot/vmlinuz-6.8.0-163-generic root=PARTUUID=980bbd65-afe0-4430-9563-3e8021681ca5 ro console=tty0 console=ttyS0
Run /sbin/init as init process
...
Started chrony.service - chrony, an NTP client/server.
Reached target multi-user.target - Multi-User System.
Ubuntu 24.04 LTS ubuntu-server ttyS0
ubuntu-server login:
```

- `systemd[1]:` boot messages and `/sbin/init` show systemd is PID 1.
- The target reaches multi-user and the serial login prompt.
- No `UBUNTU_TARGET_*` markers and no `UBUNTU_INSTALLER_*` markers appear on target boot.
- No `Failed to start` or `Failed with result` lines appear in the serial boot log.
- The target has no verification service, timer, verify payload, installer payload, or installer unit (see inspection below).

### Target disk inspection (read-only)

`m4c-release-installer-paths-auto-target-inspection.txt` records:

```
DPKG_PACKAGE_COUNT=140
DPKG_INSTALLED_STATUS_COUNT=140
DPKG_OTHER_STATUS_COUNT=0
DPKG_STATUS_SHA256=dfe105fac63feb41fac537d74fc96f45fe7bf287aa7cbaee8dcff4afe12ab87c
DPKG_STATUS_MATCHES_RELEASE=yes
FSTAB_ROOT_LINE=yes
FSTAB_ESP_PRESENT=no
GRUB_MENU_UBUNTU_SERVER=yes
GRUB_ROOT_PARTUUID=yes
GRUB_INITRD_PRESENT=no
CHRONY_DROPIN_DIR_PRESENT=absent
VERIFY_SERVICE_PRESENT=absent
VERIFY_TIMER_PRESENT=absent
VERIFY_SERVICE_WANT_PRESENT=absent
VERIFY_TIMER_WANT_PRESENT=absent
VERIFY_PAYLOAD_PRESENT=absent
INSTALLER_PAYLOAD_PRESENT=absent
INSTALLER_UNIT_PRESENT=absent
INSTALLER_WANT_PRESENT=absent
```

Target `/etc/fstab` (root only; no ESP mount):

```
# /etc/fstab: static file system information.
UUID=4c4724a0-da07-4bf2-bdb2-b3e665f11d35 / ext4 defaults 0 1
```

Target `/boot/grub/grub.cfg` (single installed menu; no initrd):

```
set timeout=5
set default=0
set pager=0
menuentry 'Ubuntu Server' --id ubuntu-server {
  search --no-floppy --file --set=root /boot/vmlinuz-6.8.0-163-generic
  linux /boot/vmlinuz-6.8.0-163-generic root=PARTUUID=980bbd65-afe0-4430-9563-3e8021681ca5 ro console=tty0 console=ttyS0
  boot
}
```

Additional inspection:

- `/var/lib/dpkg/updates` is empty.
- The target dpkg status database is bit-identical to the release rootfs status (`dfe105...`), and all 140 status records are `install ok installed`; no package operation was performed in the `VERIFY=0` install.
- No `/etc/systemd/system/chrony.service.d` directory; stock chrony only.
- No `/usr/lib/ubuntu-verify`, `/etc/systemd/system/ubuntu-release-verify.service`/`.timer` or their enablement symlinks.
- No `/usr/lib/ubuntu-installer`, `/usr/lib/systemd/system/ubuntu-installer.service`, or multi-user enablement symlink.

## 4. Path B — default `Try or Install` entry, no flag

Booted the same final T64 ISO with a fresh all-zero 2 GiB target, **no flag medium and no serial input/selection**. GRUB timed out on default entry 0 and booted `Try or Install Ubuntu Server`.

Evidence:

```
Booting `Try or Install Ubuntu Server'
Kernel command line: BOOT_IMAGE=/boot/vmlinuz-6.8.0-163-generic console=tty0 console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1
Run /sbin/init as init process
...
Reached target multi-user.target - Multi-User System.
ubuntu-server login:
```

- Kernel command line has **no** `ubuntu.autoinstall=1`.
- No `UBUNTU_INSTALLER_*` or `UBUNTU_TARGET_*` markers.
- No `Failed to start` / `Failed with result` lines.
- Live system reaches full systemd and the login prompt.
- The target disk remained untouched: size `2147483648`, first MiB nonzero bytes `0`, `blkid -p` produced no filesystem/partition data.
- GRUB config reported: `set timeout=5`, `set default=0`, 2 menu entries.

### Menu selection and label accuracy

- **Menu selection is actually available.** The first path successfully selected the second entry using serial ArrowDown + Enter, and the log shows the selection highlight moving to `Install Ubuntu Server (automated)` before boot. The final ISO has two entries and `timeout=5`, `default=0`.
- **The default label is not accurate.** `Try or Install Ubuntu Server` implies that the selected entry can install, but selecting it only boots the live system; the release has no interactive installer UI and does not offer installation from that entry. Installation requires selecting the separate `Install Ubuntu Server (automated)` entry (or the flag/test trigger). The second entry's label is accurate.

This is a **real user-facing labeling/UX defect**, even though the two tested functional paths behave as designed. It is the known "no interactive installer UI / default entry only boots live" limitation recorded in T64, now directly confirmed by T65.

## 5. Product defect and fix recommendation

### Open defect: inaccurate default GRUB label

- **Current behavior:** default entry `Try or Install Ubuntu Server` boots live only; no interactive installer exists; no install occurs without flag/cmdline or choosing the second entry.
- **Impact:** user-facing misleading label/UX; not a functional failure of the automated install path or the no-autoinstall behavior of the default entry.
- **Fix options (exact):**
  1. **Minimal, recommended:** change the first live-menuentry title in the T64 full GRUB template (`scripts/release/templates/grub.cfg.full.in`, currently `@GRUB_MENU_TITLE@` fed from T63's `GRUB_MENU_TITLE=Try or Install Ubuntu Server`) to `Try Ubuntu Server` (or `Try Ubuntu Server (live only)`). The second entry remains `Install Ubuntu Server (automated)`. Because T63 profile/original template must not be overwritten, this should be a T64-owned template/profile override, with any relevant checker expectation updated. Then rebuild the ISO/ESP and rerun T65 plus host acceptance.
  2. **Larger:** implement an interactive installer/autoinstall UI reachable from the default entry, making the existing label accurate.
- **Disposition:** reported, not silently accepted. **No attempt 3 was built in T65.** The defect is label/behavior-scope UX, the two installer paths are functionally validated, and the lead requested T64 attempt-2 preservation while host acceptance is paused. Correcting the label requires an ISO/ESP rebuild, so it is an open release decision for the next candidate. T64 attempt 2 and attempt 1 remain preserved and unchanged.

No other functional defect was found in the two tested paths.

## 6. Evidence limits / remaining untested

- **Console login unavailable:** root is locked and no account credentials are available. No service or login bypass was added to the target, per the task instruction.
- **Direct in-guest commands not runnable:** `systemctl --failed`, `dpkg --audit`, and `systemctl is-active chrony` were not directly queried in the target. Evidence is serial boot/console plus read-only disk inspection:
  - Failed units: no `Failed to start`/`Failed with result` serial lines; systemd reached `multi-user.target` and the login prompt. Exact `systemctl --failed` count is not claimed.
  - dpkg: 140/140 status records installed, 0 other status records, target status DB identical to release rootfs, no package operations; exact `dpkg --audit` output is not claimed.
  - chrony: serial boot shows `Started chrony.service`; no chrony drop-in directory; stock `chrony.service` (the release rootfs unit has `MemoryDenyWriteExecute=yes`). Exact `systemctl is-active` output is not claimed.
- **Host acceptance:** T64 attempt-2 host QEMU acceptance remains paused/pending; T65 was local only.
- **Interactive installer:** still absent; default entry only boots live.
- **Other T64 blockers remain unchanged:** M3 clean-build/Sources/key trust, firmware provenance, systemd-boot/UKI/Secure Boot, target kernel module tree/ESP vfat limitation, official archive/signing. See `reports/work/m4c-release-report.md`.

## 7. Artifacts, logs, and reproduction

New T65 test scripts:

- `scripts/test/m4c-release-installer-paths-qemu.sh`
  - serial-selects the automated GRUB entry, checks `ubuntu.autoinstall=1` install with `VERIFY=0`, boots the installed target with no verify service, inspects its disk, and separately boots the default Try entry with no flag/autoinstall.
  - phases: `auto-install`, `auto-target`, `try-live`, or `all`.
- `scripts/test/m4c-release-installer-paths-inspect.sh`
  - read-only QEMU/loop/debugfs target inspection (fstab, GRUB, dpkg counts/hash, chrony drop-in, verify/installer payload/unit absence).

Logs/results:

- `reports/work/m4c-release-installer-paths-auto-install.log`
- `reports/work/m4c-release-installer-paths-auto-install-result.txt`
- `reports/work/m4c-release-installer-paths-auto-target-boot.log`
- `reports/work/m4c-release-installer-paths-auto-target-result.txt`
- `reports/work/m4c-release-installer-paths-auto-target-inspection.txt`
- `reports/work/m4c-release-installer-paths-try-live.log`
- `reports/work/m4c-release-installer-paths-try-live-result.txt`

Test disks (preserved, test-only, not release artifacts):

- `data/processed/release-t65-test/auto-target.img` — installed no-verify target used for Path A boot/inspection
- `data/processed/release-t65-test/try-target.img` — untouched all-zero target from Path B

T65 evidence SHA-256 manifest: `reports/work/m4c-release-installer-paths-artifacts.sha256`.

Commands run:

```bash
scripts/test/m4c-release-installer-paths-qemu.sh --phase auto-install
scripts/test/m4c-release-installer-paths-qemu.sh --phase auto-target
scripts/test/m4c-release-installer-paths-qemu.sh --phase try-live
```

Result markers:

```
M4C_T65_AUTO_INSTALL_OK
M4C_T65_AUTO_TARGET_OK
M4C_T65_TRY_LIVE_OK
```

T64 attempt-2 final hashes were rechecked after T65 and are unchanged (`5a21673a...` ISO, `44f5f16e...` initrd). No T64, T63, T62, T61, T60, B2, M4a, or attempt-1 artifacts were overwritten; no attempt-3 tree was created. No official Ubuntu release claim is made.
