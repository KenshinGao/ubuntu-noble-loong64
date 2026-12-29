# M2 T61：full/UEFI systemd rootfs 的 UEFI 固件 / ESP / ISO 启动验证

- 日期：2026-12-27（Asia/Shanghai）
- 执行：`m4-live`（T61；延续 M4a/B2 的 UEFI 启动链工作）
- 范围：用已有 M4a/B2 工具 + T60 full/UEFI systemd rootfs/initramfs 构建**新的** UEFI 可引导 ESP/ISO 工件，在本地 x86 QEMU 9.1 TCG + EDK2 source 固件下验证真实 UEFI 固件能引导进入 full systemd；另尝试 T59 systemd-boot。**不改** T60/T59/T57/M4a/B2 原工件，不 SSH/真机，不做物理机/安全启动验收。
- 状态：**GRUB ESP 与 GRUB ISO 两条 UEFI 启动链在本地 QEMU PASS**（`M2_SYSTEMD_UEFI_T61_grub_esp_OK`、`M2_SYSTEMD_UEFI_T61_grub_iso_OK`，checks_failed=0），guest 内 T60 的 systemd/chrony/dpkg 140 包 smoke 标记全部通过；**直接 systemd-boot 尝试 FAIL（精确 blocker 见 §6）**，GRUB 路径保持有效。**龙芯试验机 QEMU 的最终复跑由 lead/QA 执行**（本代理不 SSH；脚本与上传命令见 §7），因此这里仍是构建宿主 QEMU 冒烟，不是最终主机/物理验收。

## 0. 摘要

| 项目 | 结果 |
|---|---|
| GRUB ESP（EDK2 源固件 → GRUB 2.12 loong64-efi → 打包 vmlinuz + T60 initramfs → systemd） | **PASS**，`M2_SYSTEMD_UEFI_T61_grub_esp_OK`，`checks_failed=0` |
| GRUB ISO（EDK2 → ISO El Torito EFI → GRUB → 打包 vmlinuz + T60 initramfs → systemd） | **PASS**，`M2_SYSTEMD_UEFI_T61_grub_iso_OK`，`checks_failed=0` |
| 直接 systemd-boot（T59 255.4 的 `systemd-bootloongarch64.efi` + `/loader/entries/t61.conf`） | **FAIL**：kernel EFI stub 已加载 initrd，但 Linux 因 `INITRD ... overlaps in-use memory region` 禁用 initrd → `VFS: Cannot open root device ""` → kernel panic；2G/4G 内存均如此（§6） |
| Guest systemd | `M2_SYSTEMD_PID1_COMM=systemd`、`M2_SYSTEMD_PID1_EXE=/usr/lib/systemd/systemd`、`M2_SYSTEMD_IS_SYSTEM_RUNNING=running`、`M2_SYSTEMD_IS_SYSTEM_RUNNING_FINAL=running`、`M2_SYSTEMD_DPKG_FAILED_UNIT_COUNT=0` |
| Real dpkg | `M2_SYSTEMD_DPKG_PACKAGE_COUNT=140`、`INSTALLED=140`、`EXPECTED=140`、`COUNTS_OK=yes`、`PACKAGE_LIST=exact`、`AUDIT=clean`、`CRC=clean` |
| Stock chrony | `M2_SYSTEMD_DPKG_CHRONY_STATUS=install ok installed`、`M2_SYSTEMD_DASH_NO_CHRONY_DROPINS=yes`、`M2_SYSTEMD_DPKG_CHRONY_MDWX=yes`、`M2_SYSTEMD_DPKG_CHRONY_BOOT_STATE=active`、`M2_SYSTEMD_DPKG_CHRONY_SERVICE_STATE=active`、`START_RC=0` |
| UEFI/systemd-boot 文件 | `M2_SYSTEMD_UEFI_T60_SYSTEMD_BOOT_EFI_FILE=yes`、`LINUX_EFI_STUB_FILE=yes`、`BOOT_EFI_FILES=yes`、`BOOTCTL_BIN=yes`、`SYSTEMD_BOOT_PACKAGE=yes`、`SYSTEMD_BOOT_EFI_PACKAGE=yes` |
| 固件（仅 QEMU 测试） | `data/processed/m4-grub/firmware-built/QEMU_EFI.fd`，SHA256 `9984779e…`（m4-grub 从 Debian edk2 2025.02-8+deb13u1 **源码**构建）；**Debian 源固件夹具 vs Ubuntu 源固件决策仍未定**，不进 ISO/ESP，无 Secure Boot |
| 本地 QEMU | `/data/dsh/ubuntu-loongarch64/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64` 9.1.0，TCG，x86 构建宿主；非 Loongson 主机 |
| 新产物目录 | `data/processed/m2-systemd-uefi-t61/`（新目录；未覆盖原 M4/B2/T60/T59 目录） |
| 主机复跑 | `scripts/test/m2-systemd-uefi-t61-host.sh grub-esp grub-iso`（未执行，供 lead/QA） |

## 1. 工件与来源（新目录，原文件只读）

输出目录：`data/processed/m2-systemd-uefi-t61/`（gitignored）。校验清单：
`reports/work/m2-systemd-uefi-t61-artifacts.sha256`（`sha256sum -c` 实测通过），另有 `inputs.sha256`、`m2-systemd-uefi-t61.env`。

| 产物 | 字节数 | SHA256 |
|---|---|---|
| `grub-esp.img`（FAT32 256 MiB；GRUB EFI + `/boot/grub/grub.cfg` + vmlinuz + T60 initrd） | 268,435,456 | `79ce0cacd0616e8d710c84814a7fa512d39599c084adb44b7b6d7c02d60a4601` |
| `grub-iso.iso`（ISO9660/El Torito EFI，含同一 kernel/initrd/grub.cfg） | 100,450,304 | `a27904fd20b5c8ac98c2873348b964f2e78c58c1aaec26854de1816fcf5b1ff6` |
| `systemd-boot-esp.img`（FAT32 256 MiB；T59 systemd-boot + loader entries） | 268,435,456 | `fddfcfa253a9c9c6b127a569b7f719cc3130456a6eee274ebf9314e0f92b4abf` |
| `efi.img`（16 MiB El Torito FAT16 EFI 镜像） | 16,777,216 | `551e8b205033f8dacc50936c40070299b680264674912fe44a22056a92112fa8` |
| `boot/vmlinuz-6.8.0-163-generic`（打包内核，来自 M4a/B2 复用） | 12,378,624 | `f0819a5b133701ff61edf03d22457c8a050f0213bb1fd430a616acd136965fcb` |
| `boot/initrd.img`（T60 full systemd initramfs 逐字节拷贝） | 69,852,457 | `ad452161b7df5b9be4d5540a4377db8711c2e2712c864bc35183c4cb628c0b81` |
| `EFI/BOOT/BOOTLOONGARCH64.EFI`（GRUB 2.12 loong64-efi，M4a/B2 复用） | 1,052,672 | `e25f1cafc23fb31e4ecdce9addc85c4bfa093b8a5f74454a1092c68206452895` |
| systemd-boot EFI（T60 rootfs `/usr/lib/systemd/boot/efi/systemd-bootloongarch64.efi`，T59 deb 产物） | 91,136 | `4dc222c42f9ab6f6fe5fdc30f179e28da8f51151504bcb7b0e137bcd791d447b` |
| QEMU 测试固件 `QEMU_EFI.fd`（不在上述目录、不进 ISO/ESP） | 16,777,216 | `9984779e662c2009f2740ed2e85f586e4c6ac6de7dea63986a09e74c76af2443` |

来源与原件保护（T61 结束复核）：

- T60 initramfs：`data/processed/m2-systemd-full-t60-initramfs.cpio.gz`，SHA `ad452161…`，未变；T60 rootfs `/var/lib/dpkg/status` SHA `dfe105fac63feb41fac537d74fc96f45fe7bf287aa7cbaee8dcff4afe12ab87c`，未变；**没有修改 T60 rootfs/initramfs**。
- T59 systemd-boot deb：`data/processed/m2-t59/systemd/systemd-boot-efi_255.4-1ubuntu8.19_loong64.deb` SHA `0d68829a…`，未变；本 T61 使用的 systemd-boot EFI 是从 T60 rootfs 中读取/拷贝，未改 T59/T60。
- M4a/B2 原产物：`data/processed/m4-live/BOOTLOONGARCH64.EFI` SHA `e25f1caf…`、`m4-live.iso` SHA `43419b50…` 等未变；T61 只读取这些文件并复制到新 T61 目录，未重建/覆盖 M4/B2 的 ISO、ESP、rootfs。
- 未修改 `README.md`/`docs/`/`handoff`、未 git commit、未安装宿主包、未 SSH/使用龙芯主机、未使用 BMC/kexec、未写共享 `target-sysroot`/`target-shlibs`；没有构建软件包（仅复制/组装已有内核、initramfs、GRUB EFI、systemd-boot EFI）。
- T61 使用的内核为打包 `vmlinuz-6.8.0-163-generic`（EFI stub，`uname -r`=`6.8.0-163-generic`）；T60 原直接 QEMU 用 draft `vmlinux`（`6.8.12`）。两者都包含相同 6.8 源；T61 的 UEFI 启动用打包内核成功（见 §5）。

### 固件来源说明（决策仍开放）

- T61 本地测试使用 **m4-grub 从 Debian edk2 源构建**的 `data/processed/m4-grub/firmware-built/QEMU_EFI.fd`（SHA `9984779e…`，16 MiB；m4-grub 报告：Debian edk2 2025.02-8+deb13u1，14 个 Debian 补丁，orig 包 SHA `b63b6053…`）。这是 **Debian source 构建的测试夹具**，不是 Ubuntu Noble 源 EDK2/OVMF，也**不是**之前 B2 用的 Debian 预构建 `qemu-efi-loongarch64` 文件（其 QEMU_EFI.fd SHA `572759ad…`）。
- 该固件仅通过 QEMU `-bios` 使用，**不写入 ISO/ESP/目标仓库**；没有 Secure Boot/shim，也没有 NVRAM/持久化 BootOrder 写入（`QEMU_VARS.fd` 未使用）。
- lead 仍需明确：接受 Debian edk2 源构建夹具作为 UEFI QEMU 证据，或排期 Ubuntu Noble 源 EDK2/OVMF LoongArchVirt 构建；在此之前不能把 T61 结果写成“Ubuntu 官方固件”验证。

## 2. 启动链设计

### 2.1 GRUB ESP（主路径，PASS）

```text
QEMU 9.1 TCG -bios firmware-built/QEMU_EFI.fd (-machine virt -cpu la464 -m 2G)
  → EDK2 (UEFI, removable path) → ESP: /EFI/BOOT/BOOTLOONGARCH64.EFI  (M4a/B2 GRUB 2.12 loong64-efi)
  → GRUB early config: search /boot/grub/grub.cfg; configfile ...
  → menuentry: linux /boot/vmlinuz-6.8.0-163-generic console=ttyS0 rdinit=/sbin/init panic=-1
                              systemd.unit=multi-user.target systemd.show_status=1 systemd.log_level=info
               initrd /boot/initrd.img   (T60 full systemd initramfs, 69,852,457 B)
  → kernel EFI stub → /sbin/init (T60 initramfs /init -> /sbin/init; systemd PID 1)
  → T60 in-guest smoke service (m2-systemd-uefi-t60-smoke.service) emits markers + QEMU_DONE
```

- `grub-esp.img` 是 FAT32 superfloppy ESP（无 GPT），含 `EFI/BOOT/BOOTLOONGARCH64.EFI`、`boot/grub/grub.cfg`、`boot/vmlinuz-6.8.0-163-generic`、`boot/initrd.img`；`-drive if=none,id=hd0,file=... -device virtio-blk-pci,drive=hd0`。
- GRUB early config 来自 M4a/B2 的 `BOOTLOONGARCH64.EFI`（顺序 `search /boot/grub/grub.cfg` / `search /EFI/BOOT/grub.cfg`；不使用 `if`，因 GRUB early 环境不支持该命令，见 B2 报告）。
- 启动证据：`M2_SYSTEMD_UEFI_T61_GRUB_MENU_START`、`GRUB_ROOT_SET`、`GRUB_ROOT=hd0`、`GRUB_LINUX_OK`、`GRUB_INITRD_OK`；`EFI stub` 3 行；`Linux version 6.8.0-163-generic ... #163.1`；`Run /sbin/init as init process`；随后 systemd/smoke 标记全部出现。

### 2.2 GRUB ISO（PASS）

```text
QEMU 9.1 TCG -bios firmware-built/QEMU_EFI.fd
  → EDK2 → "UEFI QEMU QEMU CD-ROM" (virtio-scsi-pci + scsi-cd, ISO El Torito EFI)
  → GRUB 2.12 loong64-efi (from /boot/grub/efi.img, 16 MiB FAT16 El Torito image)
  → ISO9660/El Torito 中的 /boot/grub/grub.cfg → GRUB_ROOT=cd0
  → linux /boot/vmlinuz-6.8.0-163-generic + initrd /boot/initrd.img (T60)
  → 同上 systemd + T60 smoke
```

- `grub-iso.iso` 是 ISO9660+Joliet+RockRidge，含 `/boot/grub/efi.img`（16 MiB FAT16，`EFI/BOOT/BOOTLOONGARCH64.EFI` + `/EFI/BOOT/grub.cfg` 回退）、`/boot/grub/grub.cfg`、`/boot/vmlinuz-6.8.0-163-generic`、`/boot/initrd.img`，以及 ISO9660 的 `/EFI/BOOT/BOOTLOONGARCH64.EFI`、`/EFI/BOOT/grub.cfg`。
- QEMU 命令：`-drive if=none,id=cd0,media=cdrom,file=...iso,format=raw -device virtio-scsi-pci,id=scsi0 -device scsi-cd,drive=cd0,bus=scsi0.0`。Linux 从 initramfs 启动，**不需要**挂载 CD-ROM（不需要 virtio_scsi 模块）。
- 证据：EDK2 日志含 `UEFI QEMU QEMU CD-ROM`；GRUB `ROOT=cd0`；`M2_SYSTEMD_UEFI_T61_GRUB_*` 与 `EFI stub` 3 行；systemd/smoke 标记全部出现。
- 这是 **UEFI-bootable ISO（kernel + T60 initramfs 内的完整 systemd rootfs）**，不是 casper/squashfs live ISO；若以后需要 squashfs+overlay live ISO，可在此 initramfs 基础上另做。

### 2.3 直接 systemd-boot（尝试，FAIL）

- 使用 T59/T60 的 systemd 255.4 `systemd-bootloongarch64.efi`（91,136 B，PE32+ LoongArch；`4dc222c4…`）作为 ESP `/EFI/BOOT/BOOTLOONGARCH64.EFI`（并复制到 `/EFI/systemd/systemd-bootloongarch64.efi`），ESP 另含 `/loader/loader.conf`、`/loader/entries/t61.conf`、`/boot/vmlinuz-6.8.0-163-generic`、`/boot/initrd.img`。
- loader entry：`linux /boot/vmlinuz-6.8.0-163-generic`、`initrd /boot/initrd.img`、`options console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1 systemd.log_level=info`。
- 结果：EDK2 从 ESP 启动 systemd-boot；EFI stub 成功加载了内核和 initrd（日志有 `EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID device path`），但随后内核日志：

  ```text
  [    0.000000] INITRD: 0x032b0000+0x042a0000 overlaps in-use memory region
  [    0.000000]  - disabling initrd
  [    0.000000] Kernel command line: initrd=\boot\initrd.img console=ttyS0 rdinit=/sbin/init ...
  [    1.364188] VFS: Cannot open root device "" or unknown-block(0,0): error -19
  [    1.368115] Kernel panic - not syncing: VFS: Unable to mount root fs on unknown-block(0,0)
  ```

  （`-m 2G`；`-m 4G` 时地址变为 `0x032a0000+0x042a0000`，仍 overlap，同样 panic。）因此 **systemd-boot 能加载内核/initrd（不是“kernel 没有 EFI stub”或“systemd-boot 不能加载 vmlinuz”），但 Linux EFI stub 把 initrd 放在与 in-use 内存区域重叠的位置，内核禁用 initrd 后找不到 root 而 panic**。
- 与 GRUB 的对比：同一打包内核 `vmlinuz-6.8.0-163-generic`、同一 T60 initramfs、同一固件/内存（`-m 2G`）在 GRUB ESP/ISO 路径均成功；差别在 loader 的 initrd 装载方式/内存位置（GRUB 路径成功，systemd-boot 路径触发 overlap）。这不是 T60 rootfs/initramfs 的内容错误。
- T61 未使用 `initrd=\boot\initrd.img` 之外的自定义 kernel cmdline；该 `initrd=` 项由 systemd-boot 写入 cmdline（systemd-boot 的 loader entry 语义）；**不能**通过简单去掉/改写 T60 initramfs 来绕过（会失去 full rootfs）。
- 结论：**GRUB 路径作为可用 UEFI 启动链保留**；systemd-boot 支持需另行修复/验证，不在 T61 中伪造通过。

## 3. 构建脚本与命令

新增脚本（均只写新目录 `data/processed/m2-systemd-uefi-t61/` 与 `reports/work/m2-systemd-uefi-*`；不修改原工件）：

- `scripts/test/m2-systemd-uefi-t61-build.sh`：读取 T60 initramfs、打包 vmlinuz、M4a/B2 GRUB EFI、T60 rootfs 的 systemd-boot EFI、m4-grub 源固件（只读）；生成 `grub-esp.img`、`grub-iso.iso`、`systemd-boot-esp.img`（以及 `boot/`、`EFI/`、`efi.img`、`loader.conf`、`loader-entry.conf`、`m2-systemd-uefi-t61.env`）。
- `scripts/test/m2-systemd-uefi-t61-qemu.sh`：本地 QEMU 9.1 TCG UEFI 启动 + T60 smoke 标记检查；模式 `grub-esp`、`grub-iso`、`systemd-boot-esp`。
- `scripts/test/m2-systemd-uefi-t61-host.sh`：**未执行**（本代理不 SSH），供 lead/QA 上传工件 + 固件 + harness 到龙芯主机并在 `/home/m1-vm/qemu-9.1-install` 上复跑；见 §7。
- 日志：`reports/work/m2-systemd-uefi-t61-build.log`、`m2-systemd-uefi-t61-{grub-esp,grub-iso,systemd-boot-esp,systemd-boot-esp-4g}.log` 与对应 `*-result.txt`。
- 构建没有运行宿主包管理/没有联网/没有编译软件包；`JOBS 2-3` 约束未触发（仅文件复制/FAT/ISO 组装）。

构建命令（已执行）：

```bash
cd /data/dsh/ubuntu-loongarch64
scripts/test/m2-systemd-uefi-t61-build.sh
```

本地 QEMU 命令（已执行；结果见 §4/§5）：

```bash
TIMEOUT=900 scripts/test/m2-systemd-uefi-t61-qemu.sh --mode grub-esp
TIMEOUT=900 scripts/test/m2-systemd-uefi-t61-qemu.sh --mode grub-iso
TIMEOUT=600 scripts/test/m2-systemd-uefi-t61-qemu.sh --mode systemd-boot-esp
# 4G 复测（保留 2G 失败日志）：
MEM=4G TIMEOUT=600 T61_QEMU_LOG=$PWD/reports/work/m2-systemd-uefi-t61-systemd-boot-esp-4g.log \
  T61_QEMU_RESULT=$PWD/reports/work/m2-systemd-uefi-t61-systemd-boot-esp-4g-result.txt \
  scripts/test/m2-systemd-uefi-t61-qemu.sh --mode systemd-boot-esp
```

精确 QEMU 参数（GRUB ESP；来自 result/log 头部）：

```bash
qemu-system-loongarch64 -machine virt -cpu la464 -m 2G -smp 1 -accel tcg \
  -nographic -no-reboot -nic none \
  -bios /data/dsh/ubuntu-loongarch64/data/processed/m4-grub/firmware-built/QEMU_EFI.fd \
  -drive if=none,id=hd0,file=/data/dsh/ubuntu-loongarch64/data/processed/m2-systemd-uefi-t61/grub-esp.img,format=raw \
  -device virtio-blk-pci,drive=hd0
```

GRUB ISO 将最后三行替换为：

```bash
  -drive if=none,id=cd0,media=cdrom,file=/data/dsh/ubuntu-loongarch64/data/processed/m2-systemd-uefi-t61/grub-iso.iso,format=raw \
  -device virtio-scsi-pci,id=scsi0 -device scsi-cd,drive=cd0,bus=scsi0.0
```

## 4. 本地 QEMU 验证结果

环境：x86 构建宿主（非龙芯），QEMU 9.1.0（`data/processed/qemu-9.1-install/bin/qemu-system-loongarch64`），TCG；EDK2 source 固件（SHA `9984779e…`，`-bios`）；无 KVM、无物理机。

- **grub-esp PASS**：`qemu_wait_rc=0 qemu_rc=0 marker_found=1 kernel_panic=0`；`checks_failed=0`；`M2_SYSTEMD_UEFI_T61_grub_esp_OK`。日志 `reports/work/m2-systemd-uefi-t61-grub-esp.log`、结果 `…-result.txt`。
- **grub-iso PASS**：`qemu_wait_rc=0 qemu_rc=0 marker_found=1 kernel_panic=0`；`checks_failed=0`；`M2_SYSTEMD_UEFI_T61_grub_iso_OK`；EDK2 日志中 `UEFI QEMU QEMU CD-ROM`、GRUB `ROOT=cd0`。日志 `…grub-iso.log`、结果 `…-result.txt`。
- **systemd-boot-esp FAIL**：`marker_found=0`、`Kernel panic`；`checks_failed=33`；`M2_SYSTEMD_UEFI_T61_systemd_boot_esp_FAIL`；2G 日志 `…systemd-boot-esp.log`；4G 复测日志 `…systemd-boot-esp-4g.log` 同样 panic，结果 `…-4g-result.txt`。
- 本代理没有在龙芯试验机 QEMU 上复跑（见 §7）；按 ADR 0005，本机结果只是构建宿主 QEMU 冒烟，不是最终 UEFI/主机验收。

## 5. Guest 启动标记与证据

GRUB ESP/ISO 两次启动均在 guest 内运行 T60 `m2-systemd-uefi-t60-smoke.service`，日志包含（`grub-esp.log` 行号为例；ISO 同）：

```text
M2_SYSTEMD_UEFI_T61_GRUB_MENU_START
M2_SYSTEMD_UEFI_T61_GRUB_ROOT_SET
M2_SYSTEMD_UEFI_T61_GRUB_ROOT=hd0                 (ISO: =cd0)
M2_SYSTEMD_UEFI_T61_GRUB_LINUX_OK
M2_SYSTEMD_UEFI_T61_GRUB_INITRD_OK
EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID device path
Linux version 6.8.0-163-generic ... #163.1 SMP ... (Ubuntu 6.8.0-163.163.1-generic 6.8.12)
Run /sbin/init as init process
M2_SYSTEMD_PID1_COMM=systemd
M2_SYSTEMD_PID1_EXE=/usr/lib/systemd/systemd
M2_SYSTEMD_VERSION=systemd 255 (255.4-1ubuntu8.19)
M2_SYSTEMD_IS_SYSTEM_RUNNING=running
M2_SYSTEMD_DPKG_PACKAGE_COUNT=140
M2_SYSTEMD_DPKG_INSTALLED=140
M2_SYSTEMD_DPKG_EXPECTED=140
M2_SYSTEMD_DPKG_COUNTS_OK=yes
M2_SYSTEMD_DPKG_PACKAGE_LIST=exact
M2_SYSTEMD_DPKG_AUDIT=clean
M2_SYSTEMD_DPKG_CRC=clean
M2_SYSTEMD_DPKG_FAILED_UNIT_COUNT=0
M2_SYSTEMD_IS_SYSTEM_RUNNING_FINAL=running
M2_SYSTEMD_DPKG_CHRONY_STATUS=install ok installed
M2_SYSTEMD_DASH_NO_CHRONY_DROPINS=yes
M2_SYSTEMD_DASH_NO_T55_DROPIN=yes
M2_SYSTEMD_DASH_CHRONY_STOCK_WRAPPER=yes
M2_SYSTEMD_DPKG_CHRONY_MDWX=yes
M2_SYSTEMD_DPKG_CHRONY_ENABLED=enabled
M2_SYSTEMD_DPKG_CHRONY_BOOT_STATE=active
M2_SYSTEMD_DPKG_CHRONY_SERVICE_STATE=active
M2_SYSTEMD_DPKG_CHRONY_START_RC=0
M2_SYSTEMD_UEFI_T60_SYSTEMD_BOOT_EFI_FILE=yes
M2_SYSTEMD_UEFI_T60_LINUX_EFI_STUB_FILE=yes
M2_SYSTEMD_UEFI_T60_BOOT_EFI_FILES=yes
M2_SYSTEMD_UEFI_T60_BOOTCTL_BIN=yes
M2_SYSTEMD_UEFI_T60_SYSTEMD_BOOT_EFI_PACKAGE=yes
M2_SYSTEMD_UEFI_T60_SYSTEMD_BOOT_PACKAGE=yes
M2_SYSTEMD_UEFI_T60_QEMU_DONE
```

- 注：GRUB 菜单的 echo 标记与 T60 smoke service 的输出交错出现（`/dev/console`），且系统登录提示 `loong64-m2-systemd-full-t60 login:` 可能与 smoke 行同一行；核心标记仍全部被 harness 检出、`checks_failed=0`。
- 日志中存在完整内核/固件/GRUB 输出；`bootlog_contains[GNU GRUB]=0` 是因为 GRUB 菜单在串口上未打印版本横幅（markers 已证明菜单执行）；固件日志包含 `EFI v2.7 by Noble Loong64 project EDK II build`（系统固件字符串）及 UEFI `BdsDxe` 行。`grub-iso.log` 还包含 `UEFI QEMU QEMU CD-ROM`。
- T60 smoke 脚本不执行 poweroff，写完 `M2_SYSTEMD_UEFI_T60_QEMU_DONE` 后退出；T61 harness 在检测到该标记后终止 QEMU（`qemu_wait_rc=0` 记录为 `qemu_rc=0`）。**没有**把“未关机”误报为失败或成功；通过标准是标记完整 + 无 kernel panic + `checks_failed=0`。

## 6. systemd-boot 失败的确切 blocker

- 失败链：EDK2 → ESP `/EFI/BOOT/BOOTLOONGARCH64.EFI`（systemd-boot 255.4）→ 内核 `vmlinuz-6.8.0-163-generic` 的 EFI stub 报告 `Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID device path`，但在内核初始化时：

  ```text
  INITRD: 0x032b0000+0x042a0000 overlaps in-use memory region   (-m 2G)
  INITRD: 0x032a0000+0x042a0000 overlaps in-use memory region   (-m 4G)
  - disabling initrd
  Kernel command line: initrd=\boot\initrd.img console=ttyS0 rdinit=/sbin/init ...
  Kernel panic - not syncing: VFS: Unable to mount root fs on unknown-block(0,0)
  ```

- 这是 **LoongArch Linux EFI stub 对 systemd-boot 装载的 69,852,457 B initrd 的内存区间判定 overlap**（initrd 起始约 0x032b0000，大小 0x042a0000），内核禁用 initrd 后找不到 root；不是 `vmlinuz` 缺少 EFI stub（stub 成功加载 initrd），也不是 systemd-boot 找不到/不能加载内核（内核确实运行）。同一 kernel+initrd 在 GRUB 路径成功，说明 T60 initramfs 本身未被改坏。
- 2G/4G 均复现；未尝试用 systemd-ukify/UKI（T60 rootfs 明确缺 `python3`/`python3-pefile`，`systemd-ukify` 未安装，T60 报告或 T60 marker 有记录）或修改内核 EFI stub；这些留作后续。**T61 不将 systemd-boot 记为通过。**
- 可能后续方向（未在本任务验证）：修复 LoongArch EFI stub initrd memory overlap / 调整 systemd-boot initrd 分配；用 `linuxloongarch64.efi.stub` 构造 UKI（需 ukify/python 或等价 PE/objcopy 工具）；或让 systemd-boot 使用不同的 initrd 传递机制。需单独立项和验证，不能仅凭本次结果宣称支持。

## 7. 龙芯试验机最终 QEMU 复跑（lead/QA；本代理未执行）

本代理按约束**没有 SSH/使用龙芯主机**。已提供 `scripts/test/m2-systemd-uefi-t61-host.sh`（语法检查通过，未执行）：

```bash
cd /data/dsh/ubuntu-loongarch64
scripts/test/m2-systemd-uefi-t61-host.sh grub-esp grub-iso
# 可选（预期复现 initrd overlap blocker，不要求通过）：
scripts/test/m2-systemd-uefi-t61-host.sh systemd-boot-esp
```

脚本行为：

1. 本地打包 `data/processed/m2-systemd-uefi-t61/` 的 `grub-esp.img`、`grub-iso.iso`、`systemd-boot-esp.img`、`boot/`、`EFI/`、`m2-systemd-uefi-t61.env`，以及 `scripts/test/m2-systemd-uefi-t61-qemu.sh` 和测试固件 `QEMU_EFI.fd`（源固件 SHA `9984779e…`），上传到 `/home/m1-vm/m2-systemd-uefi-t61/bundle.tar.gz`；
2. 在主机用 `ssh ... bash -s` 解包到 `/home/m1-vm/m2-systemd-uefi-t61/bundle`，以 `QEMU=/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64`、`T61_OUT=$REMOTE/bundle`、`T61_FIRMWARE=$REMOTE/bundle/QEMU_EFI.fd`、`TIMEOUT=1200` 运行 harness；日志/结果在 `/home/m1-vm/m2-systemd-uefi-t61/logs/`；
3. 拉回 `reports/work/m2-systemd-uefi-t61-host-logs.tar.gz`，本地汇总 `reports/work/m2-systemd-uefi-t61-host.log`；全部模式 OK 时输出 `M2_SYSTEMD_UEFI_T61_HOST_OK`。

**主机执行前注意**：主机没有 xorriso/mtools/edk2，不需要重建；只跑已上传 ESP/ISO + 源固件夹具。若 lead 决定用 Debian 预构建固件 `572759ad…` 或进一步构建 Ubuntu 源固件，需替换 bundle 中 `QEMU_EFI.fd` 并复跑（T61 本地用的是 m4-grub 源构建 `9984779e…`）。主机 QEMU 9.1 TCG 的 T60 direct boot 已由 T60 owner 验证；本次 T61 的 UEFI 启动链尚未在主机上验证，**主机复跑通过后才能作为 M4/T61 的最终 QEMU 验收**。

预期主机结果：`grub-esp`、`grub-iso` 为 `M2_SYSTEMD_UEFI_T61_*_OK`、`checks_failed=0`；`systemd-boot-esp` 预期复现 §6 的 panic（若主机固件/内存布局不同导致不同结果，以实际日志为准，不应假报成功）。

## 8. 原件保护与变更清单

新增（只写新文件/目录）：

- `scripts/test/m2-systemd-uefi-t61-build.sh`（构建 ESP/ISO/systemd-boot ESP）
- `scripts/test/m2-systemd-uefi-t61-qemu.sh`（本地 QEMU UEFI boot harness）
- `scripts/test/m2-systemd-uefi-t61-host.sh`（主机上传/运行脚本；未执行）
- `data/processed/m2-systemd-uefi-t61/`（新产物目录，gitignored）：`grub-esp.img`、`grub-iso.iso`、`systemd-boot-esp.img`、`efi.img`、`boot/`、`EFI/`、`loader.conf`、`loader-entry.conf`、`m2-systemd-uefi-t61.env`、`inputs.sha256`、`iso-tree/`
- `reports/work/m2-systemd-uefi-boot-report.md`（本报告）
- `reports/work/m2-systemd-uefi-t61-build.log`、`m2-systemd-uefi-t61-artifacts.sha256`、`m2-systemd-uefi-t61-{grub-esp,grub-iso,systemd-boot-esp,systemd-boot-esp-4g}.log`、`…-result.txt`

未改（复核 SHA）：

- `data/processed/m2-systemd-full-t60-initramfs.cpio.gz` = `ad452161…`（原 SHA 不变）
- `data/processed/rootfs-m2-systemd-full-t60/var/lib/dpkg/status` = `dfe105fa…`（原 SHA 不变）
- `data/processed/m2-t59/systemd/systemd-boot-efi_255.4-1ubuntu8.19_loong64.deb` = `0d68829a…`（未改）
- `data/processed/m4-live/BOOTLOONGARCH64.EFI` = `e25f1caf…`、`m4-live.iso` = `43419b50…`（未改）
- T57/T55/T49/T52/T54/T56/T58 及其他 M4a/B2 原文件均未写；T61 仅从 T60 rootfs 读取 systemd-boot EFI、从 M4-live 读取 GRUB EFI/内核、从 m4-grub 读取固件（只读）。
- 自检：`sha256sum -c reports/work/m2-systemd-uefi-t61-artifacts.sha256`（10/10 OK）；`bash -n` 对三个新脚本通过；未 git commit；未改 `README.md`/`docs/`/`handoff`；未装宿主包、未 SSH/主机操作、未写共享 `target-sysroot`/`target-shlibs`。

## 9. 阻塞/风险/后续

| 级别 | 项 | 状态/建议 |
|---|---|---|
| 验收阻塞 | 龙芯主机 QEMU 未复跑 T61 UEFI | 本机 x86 TCG 通过；lead/QA 执行 §7 脚本并归档日志；执行前确认固件夹具选择 |
| 决策 | EDK2 固件来源 | 本地使用 m4-grub Debian edk2 **源码构建**夹具 `9984779e…`；不是 Ubuntu Noble 源固件；需 lead 接受或排期 Ubuntu 源 EDK2/OVMF |
| 功能缺口 | systemd-boot 路径 | GRUB 路径可用；systemd-boot 失败于 EFI stub initrd overlap（§6）；若需 systemd-boot 支持，需内核 EFI stub/内存布局修复或 UKI 方案；当前不得宣称 systemd-boot 通过 |
| 范围 | UEFI 启动的 rootfs 来源 | T61 用 T60 **initramfs（内含完整 rootfs）** 作为 root；未用 T60 rootfs 单独作为 ext4/squashfs 根；T60 rootfs 未改动；若需要持久根/安装到磁盘，后续另做（T60 已含 140 包，T61 验证的是 UEFI 引导链 + full systemd） |
| 范围 | 非物理/无 Secure Boot | 仅 QEMU 9.1 TCG + 测试固件；未做真机、Secure Boot/shim、NVRAM/BootOrder、物理安装；按用户指示物理暂不要求 |
| 内核差异 | 打包 `vmlinuz-6.8.0-163-generic` vs T60 直接 boot 的 draft `vmlinux`（6.8.12） | T61 成功用打包 vmlinuz；记录差异，后续 M2 内核统一时一并处理 |
| 文档/提交 | README/docs/handoff | 按约束未改，由 lead 汇总/提交；本报告只写 `reports/work/` |

## 10. 快速重跑命令（收尾/续作状态）

本地已完成，全部结果在 repositories（无运行中 job）：

```bash
cd /data/dsh/ubuntu-loongarch64
# 重新构建 T61 工件（新目录；不覆盖 M4/B2/T60/T59）
scripts/test/m2-systemd-uefi-t61-build.sh
# 本地验证（GRUB ESP/ISO 应 OK；systemd-boot 预期 FAIL with initrd overlap）
TIMEOUT=900 scripts/test/m2-systemd-uefi-t61-qemu.sh --mode grub-esp
TIMEOUT=900 scripts/test/m2-systemd-uefi-t61-qemu.sh --mode grub-iso
TIMEOUT=600 scripts/test/m2-systemd-uefi-t61-qemu.sh --mode systemd-boot-esp
# 主机最终复跑（由 lead/QA；本代理未执行）
scripts/test/m2-systemd-uefi-t61-host.sh grub-esp grub-iso
```

**当前独立结果文件**：

- `reports/work/m2-systemd-uefi-t61-grub-esp-result.txt` → `M2_SYSTEMD_UEFI_T61_grub_esp_OK`
- `reports/work/m2-systemd-uefi-t61-grub-iso-result.txt` → `M2_SYSTEMD_UEFI_T61_grub_iso_OK`
- `reports/work/m2-systemd-uefi-t61-systemd-boot-esp-result.txt` → `M2_SYSTEMD_UEFI_T61_systemd_boot_esp_FAIL`
- `reports/work/m2-systemd-uefi-t61-systemd-boot-esp-4g-result.txt` → `M2_SYSTEMD_UEFI_T61_systemd_boot_esp_FAIL`（同上 blocker）
- 主机复跑结果待生成：`reports/work/m2-systemd-uefi-t61-host.log`、`-host-logs.tar.gz`。

**未完成/待 lead**：主机 QEMU 复跑、固件来源决策、是否要求修复 systemd-boot（若要求，需另立内核/sd-boot/UKI 任务）；以上未完成前不要把 T61 写成最终 UEFI/物理验收完成。
