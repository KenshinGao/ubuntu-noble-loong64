# M2 T52：systemd 255.4 PIE 修复（DT_TEXTREL/MemoryDenyWriteExecute）与 T49 无 drop-in 复测

- Date: 2026-12-27 (Asia/Shanghai); T52 initiated by `systemd-eng`, completed and verified by `lead`.
- Scope: diagnose the T46 systemd `DT_TEXTREL` defect, rebuild systemd 255.4 PIE, rebuild the T49 staging rootfs/initramfs without `MemoryDenyWriteExecute=no` drop-ins, and verify local + Loongson test-host QEMU.
- Constraints respected: no shared target-sysroot/target-shlibs writes; no host package installs; no SSH/BMC/kexec for the build; no overwrite of accepted T46/T49 artifacts or protected rootfs; no git/docs edits by subagent. T52 candidate outputs stay isolated under `data/processed/m2-t52/` and `rootfs-w3-m2-systemd-t52`.
- T52 build interruption note: the subagent's build process stopped mid-compile at 2026-12-27 20:10:35 (log at 9.8 MB, target ~490/1447, no error line). Lead resumed the existing configured tree with `scripts/test/m2-systemd-textrel-resume.sh` (`dpkg-buildpackage -b -nc`, no clean) and completed the build/verification.

## 1. Diagnosis

T46 systemd target executables were `ET_EXEC` (non-PIE) and carried `DT_TEXTREL`; the T49 staging rootfs could only start `systemd-journald`, `systemd-udevd`, and `systemd-logind` after adding `MemoryDenyWriteExecute=no` drop-ins. Under the stock `MemoryDenyWriteExecute=yes` policy, ld.so's text-relocation mprotect fails with EPERM; this was a real target artifact problem, not a QEMU-only oddity.

The cross build lacked `b_pie=true`: Ubuntu's native path had PIE enabled, but the loong64 cross `debian/rules` CONFFLAGS in this build did not. T52 adds `-Db_pie=true` to `CONFFLAGS`.

Representative comparison (T46 accepted under `data/processed/w3-build/systemd` vs T52 candidate under `data/processed/m2-t52/systemd`):

| ELF | T46 | T52 |
|---|---|---|
| `usr/lib/systemd/systemd` | `EXEC`, TEXTREL present | `DYN (PIE)`, 0 TEXTREL |
| `usr/lib/systemd/systemd-journald` | `EXEC`, TEXTREL present | `DYN (PIE)`, 0 TEXTREL |
| `usr/lib/systemd/systemd-logind` | `EXEC`, TEXTREL present | `DYN (PIE)`, 0 TEXTREL |
| `usr/bin/udevadm` | `EXEC`, TEXTREL present | `DYN (PIE)`, 0 TEXTREL |
| `usr/bin/systemd-analyze` | `EXEC`, TEXTREL present | `DYN (PIE)`, 0 TEXTREL |

## 2. Fix and build

- Patch: `patches/systemd/0006-enable-pie-for-loong64-cross.patch` (SHA256 `4357d0ef08734147a8df250bbbf00fbc54edee2bbcb53e74cb3ffe46065466b2`), adding `-Db_pie=true` to `debian/rules` `CONFFLAGS`. Also needed for cross builds: existing `patches/systemd/0005-enable-cross-dbus-interfaces.patch` (SHA256 `3ee8123605595ebd15081b1d16c4c7ce1993657597a2e62e706d39180dfaf97c`).
- Isolated candidate output: `data/processed/m2-t52/systemd/`; shared `data/processed/w3-build/systemd/` (T46 accepted) was not overwritten.
- Build resolver: `scripts/test/m2-systemd-textrel-build.sh` (build script; it removes/rebuilds its output) and `scripts/test/m2-systemd-textrel-resume.sh` (lead continuation from the existing configured tree, no clean, used after the interruption).
- Final build markers and log (log is large/local-only; SHA256 `6f6688a1777beb1dac41559ea825b08cb547c6473e3bf8e25a80af1beae96a0a`):
  - `T52_RESUME_DPKG_RC=0`
  - `deb_count=19`
  - `elf_files_checked=112`
  - `textrel_count=0`
  - `M2_SYSTEMD_T52_TEXTREL_CHECK=OK`
  - `M2_SYSTEMD_T52_BUILD_OK`
- Meson `b_pie=true` verified; `systemd`, `systemd-journald`, `systemd-logind`, `udevadm`, `systemd-analyze` are all DYN/PIE with zero TEXTREL.

## 3. T52 staging rootfs/initramfs

- Rootfs: `data/processed/rootfs-w3-m2-systemd-t52` (171 MiB, extraction-only; base `rootfs-w3-m2-closure` copied; protected originals untouched). T52 script adds systemd 19-deb set minus `libnss-mymachines` + T46 kmod/libkmod2 + T46 dbus runtime set + util-linux/login/bsdutils/related runtime helpers so serial-getty has `/sbin/agetty` and `/bin/login`.
- Overlay: 39 packages; closure audit `overlay_packages=39`, `elf_files_checked=818`, `missing_elf_libs=0`, `missing_interpreter=0`, `package_dependency_gaps: none`; manifest `reports/work/m2-systemd-t52-closure.tsv` and package list `reports/work/m2-systemd-t52-packages.tsv`.
- Initramfs: `data/processed/m2-systemd-t52-initramfs.cpio.gz`, 59,984,695 bytes, SHA256 `6fef54ad2e7f1532888c8521d4f824e02a1698e8c38f8f39853de6aaa06955cc`; SHA file `reports/work/m2-systemd-t52-initramfs.sha256`.
- No `MemoryDenyWriteExecute=no` and no `t49-console.conf` drop-ins exist in `rootfs-w3-m2-systemd-t52/etc/systemd/system` (grep/find empty). No stray x86-64 `/usr/bin/locale-check` in this T52 rootfs.
- Build script: `scripts/test/m2-systemd-textrel-rootfs.sh`; logs `reports/work/m2-systemd-t52-rootfs.log` / `-rootfs-console.log` (rc files retained).

## 4. Verification

### 4.1 Local QEMU 9.1 TCG (x86 host)

- Log: `reports/work/m2-systemd-t52-qemu.log`, SHA256 `d4ad7864679d4bf6aa1a1a6513de5144db053196582aa10d8f706a6c44859b0f`.
- Result: `qemu_rc=0`, `kernel_panic=no`, `M2_SYSTEMD_QEMU_OK`.
- Markers: `M2_SYSTEMD_PID1_COMM=systemd`, `M2_SYSTEMD_PID1_EXE=/usr/lib/systemd/systemd`, `M2_SYSTEMD_VERSION=systemd 255 (255.4-1ubuntu8.19)`, `M2_SYSTEMD_IS_SYSTEM_RUNNING=running`, `M2_SYSTEMD_UDEV_STATE=active`, `M2_SYSTEMD_JOURNALD_STATE=active`, `M2_SYSTEMD_MODULES_LOAD_STATE=active`, `M2_SYSTEMD_DBUS_PING_OK=yes`, `M2_SYSTEMD_KMOD_VERSION=kmod version 31`; failed-unit block empty.

### 4.2 Loongson test-host QEMU 9.1 TCG

- Upload: `/home/m1-vm/m2-systemd-t52/` contains `m2-systemd-t52-initramfs.cpio.gz` (SHA `6fef54ad…`) and `m2-systemd-qemu.sh` (SHA `91d7b7b911e6197aada92f935b7b21756988416f8630ab79fc40974a57bc686c`).
- Host command used by lead:
  `QEMU=/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64 KERNEL=/home/m1-vm/artifacts/vmlinux INITRAMFS=/home/m1-vm/m2-systemd-t52/m2-systemd-t52-initramfs.cpio.gz M2_SYSTEMD_QEMU_LOG=/home/m1-vm/m2-systemd-t52/m2-systemd-t52-qemu-host.log TIMEOUT=420 bash m2-systemd-qemu.sh`
- Result: `qemu_rc=0`, `kernel_panic=no`, `M2_SYSTEMD_QEMU_OK`; `M2_SYSTEMD_PID1_COMM=systemd`, `M2_SYSTEMD_PID1_EXE=/usr/lib/systemd/systemd`, `M2_SYSTEMD_IS_SYSTEM_RUNNING=running`, `M2_SYSTEMD_JOURNALD_STATE=active`, `M2_SYSTEMD_UDEV_STATE=active`, `M2_SYSTEMD_MODULES_LOAD_STATE=active`, `M2_SYSTEMD_DBUS_PING_OK=yes`, kmod 31; failed-unit summary empty; serial-getty started normally. Host log `reports/work/m2-systemd-t52-qemu-host.log` SHA256 `9be41d53b12bff72c0e2c7ddb76f7d49278fc2b15beb69cb80c66555ae9cffe7`.
- QEMU script probe fix: `scripts/test/m2-systemd-qemu.sh` now normalizes CR/ANSI and splits lines before matching `M2_SYSTEMD_*`; the T49 host `PID1_EXE_MISSING=yes` probe issue is gone (`PID1_EXE` reads correctly on T52 host).

## 5. Scripts and evidence index

- `patches/systemd/0006-enable-pie-for-loong64-cross.patch`
- `patches/systemd/0005-enable-cross-dbus-interfaces.patch` (T46, required for D-Bus install cross build)
- `scripts/test/m2-systemd-textrel-build.sh`
- `scripts/test/m2-systemd-textrel-resume.sh`
- `scripts/test/m2-systemd-textrel-rootfs.sh`
- `scripts/test/m2-systemd-qemu.sh` (probe normalization)
- Logs/reports: `reports/work/m2-systemd-textrel-build.log` (local large), `m2-systemd-textrel-resume-console.log`, `m2-systemd-t52-rootfs.log`, `m2-systemd-t52-closure.tsv`, `m2-systemd-t52-packages.tsv`, `m2-systemd-t52-qemu*.log`, `m2-systemd-t52-qemu-host.log`, `m2-systemd-t52-initramfs.sha256`.
- Prior T49/T51 evidence remains unchanged: T49 local/host pass with drop-in workaround and host serial-getty/PID1 probe caveats is preserved as history; T52 is the clean-fix validation.

## 6. Remaining work / handoff

- T46 accepted `data/processed/w3-build/systemd/` still contains the old non-PIE/TEXTREL artifacts; T52 candidate is verified but not promoted. Future M2/M4 rootfs and full systemd builds must use the PIE candidate or rebuild with `0006` (T54 promotion/rebuild decision).
- T53 remains: UEFI/non-stage1 full systemd build is blocked by missing target dev packages (`libapparmor-dev`, `libiptc-dev`, `libcryptsetup-dev`, `libcurl4-openssl-dev`, `libmicrohttpd-dev`, `libdw-dev`, `libpolkit-gobject-1-dev`, `libtss2-dev`, `libfido2-dev`, `libqrencode-dev`) and host `python3-pyelftools`; `libnss-mymachines` needs `systemd-container`; patches 0002/0003 are not yet exercised.
- T52 rootfs is extraction-only (no dpkg DB/systemd package scripts, no chrony); M3 signed repo/apt closure and formal M4c remain separate.
- T52 build was interrupted once by the agent's turn ending; do not treat the missing T52 agent report as a build failure—lead resumed and verified as above.
