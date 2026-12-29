# M4b/M4c B2 最小 live / 安装器 / ISO：方案、脚手架与 QEMU 原型结果

- 日期：2026-12-27（Asia/Shanghai）
- 负责人：`m4-live`（向 `lead` 汇报）
- 状态：**B2 脚本脚手架完成；本地 x86 构建宿主 QEMU 9.1 TCG 下 7 种模式全链路通过（最终套件 `M4_FINAL_SUITE_ALL_OK`：ISO UEFI 引导、从 ISO 安装到 GPT 磁盘、UEFI 重启进入已安装系统）。按 ADR 0005 这只是构建宿主上的 QEMU 冒烟，不是最终验收；龙芯试验机 QEMU 复跑由 lead/QA 执行（本代理遵守不 SSH/不用试验机的约束）。**
- 相关：[README.md](../../README.md) 的 M4b/M4c 门槛、[installer.md](../docs/work/installer.md) 的 B2 推荐、[w3-rootfs.md](../docs/work/w3-rootfs.md)、[m4-grub-report.md](m4-grub-report.md)、[m4-grub-remaining-report.md](m4-grub-remaining-report.md)。

---

## 0. 结论摘要

1. **B2 最小路径已落地并可运行**：不依赖 `casper`、`initramfs-tools`、`busybox-initramfs`、`systemd`、`cloud-init`、`netplan`，而是用两个很小的静态 C 程序 + POSIX sh 替换 live init 与安装器：
   - `m4-live-init.c` + 295,745 B 的最小 initramfs（仅 `/init`、`/dev/*`、`/modules/virtio_scsi.ko`）；
   - W3 runtime rootfs + util-linux/fdisk/e2fsprogs 工具 + 38 个已构建 W2/W3 `.deb`（与 M1-vm 相同的 `manifests/w3-dpkg-install-manifest.csv` 5 层集合）+ 内核/模块 → xz squashfs（69,287,936 B）；
   - `m4-installer.sh` 在 live 内建 GPT（64 MiB ESP + ext4 root）、写入预构建 ESP、从内嵌 `.deb` 在目标 chroot 中分层 `dpkg -i`、写目标 `grub.cfg`，然后重启；
   - GRUB EFI 直接消费 **m4-grub** 的 `loongarch64-efi` 模块目录（`data/processed/m4-grub/build-effi/grub-core`），不重复 GRUB 工作。
2. **完整 QEMU 链路（本机 x86 TCG，QEMU 9.1.0）已通过**：
   - `uefi-iso`：EDK2 固件 → ISO El Torito → GRUB 2.12 → 打包的 `vmlinuz-6.8.0-163-generic` + initrd → live overlay；
   - `uefi-iso-install`：**直接以该 ISO 启动并安装到目标 GPT 磁盘**（38/38、`dpkg --audit` clean），关机后再次 EDK2 引导已安装磁盘的 ESP/GRUB → ext4 目标 `grub.cfg` → `root=PARTUUID=...` → 目标 init → `M4_TARGET_BOOT_OK`；
   - 另有 `squashfs`、`iso-direct`、`install-direct`、`uefi-bootdisk`、`uefi-install` 共 7 种模式（见第 5 节）。
3. **可复现构建（本机）已初步达成**：两次完整重建（GRUB/ESP → live rootfs/squashfs → ISO → QEMU bootdisk，默认变体）的 SHA256 完全一致（`SOURCE_DATE_EPOCH=315532800`、`mkfs.fat --invariant -i`、`mksquashfs -mkfs-time/-all-time`、`xorriso --modification-date`、ISO 树 touch 固定时间、固定 GPT GUID）。ISO `43419b50…`、squashfs `f10b6819…` 等，见第 5.1 节和 `reports/work/m4-final-artifacts.sha256`。**跨主机/跨工具版本尚未声称可复现**；M4c 的正式可复现性仍需 CI/干净环境复核。
4. **仍不是“正式可安装 ISO / M4c 验收”**：内嵌的是未签名的 W2/W3 `.deb`（不是 M3 签名本地仓库），目标系统没有 systemd/apt/initramfs-tools/kmod，ESP 是预构建镜像（未用目标 `grub-install`），固件是 Debian EDK2 测试夹具（非目标仓库内容、无 Secure Boot），且龙芯 QEMU 主机尚未复跑。物理机安装按用户 2026-12-27 17:02 指示不作要求。
5. **建议的首个 QEMU-testable ISO 里程碑**：`B2-QEMU-1`（详见第 6 节）——在龙芯试验机 QEMU 9.1 TCG 上跑 `uefi-iso` + `uefi-iso-install`（上传本报告所列最终产物与测试固件，执行 `scripts/test/m4-live-qemu-host.sh`），通过后即可宣称“QEMU 中可引导并可从 ISO 安装到磁盘、重启进入已安装系统”；后续再补 M3 签名仓库、目标 `grub-install`、systemd/initramfs-tools/kmod 与物理机验证。

---

## 1. 约束、边界与未执行事项

本任务遵守 lead 的约束：

- **没有 SSH/使用龙芯主机、BMC 或 kexec**；没有安装/升级/删除宿主包，没有改宿主 `/etc`、`/usr`、`/boot`、磁盘或网络；没有 git commit；没有改 `README.md`/`docs/`；没有改 `target-sysroot`/`target-shlibs`、没有重复 GRUB 构建工作。
- 只在 `data/processed/m4-live/`（git 忽略）生成/组装产物；新增脚本均在 `scripts/bootstrap/m4-*`、`scripts/test/m4-*`；新增报告/日志在 `reports/work/m4-*`。
- **QEMU-only 验收**：所有通过标准均在 QEMU 内检查；不要求物理安装（用户 2026-12-27 17:02）；不做 Secure Boot/shim（Noble/loong64 无 `shim-signed`）。
- 宿主工具缺失时使用**工作区本地解包**（Ubuntu Noble amd64 `.deb` 解到 `data/processed/tools/iso/`），不安装宿主包。来源与校验见 [m4-tools-fetch.log](m4-tools-fetch.log)。
- 没有运行 `scripts/test/m4-live-qemu-host.sh`；它只写给 lead/QA。

---

## 2. B2 方案设计

### 2.1 live rootfs 组成

`scripts/bootstrap/build-m4-live-rootfs.sh` 以 `data/processed/rootfs-w3-boot`（W3 仅运行时 rootfs）为底，**不修改共享 rootfs 组装脚本**：

| 内容 | 来源 | 说明 |
|---|---|---|
| W3 runtime rootfs（glibc 2.39、dash/coreutils/dpkg/mawk/tar/grep 等） | `data/processed/rootfs-w3-boot` 拷贝 | 拷贝到 `data/processed/m4-live/rootfs`；删除旧 `/init` |
| 安装器工具：`util-linux`、`mount`、`libblkid1`、`libmount1`、`libsmartcols1`、`libuuid1`、`libfdisk1`、`fdisk`（提供 `sfdisk`）、`libreadline8t64`、`libcap-ng0`、`e2fsprogs`、`logsave`、`libext2fs2t64`、`libcom-err2`、`libss2` | `data/processed/w3-build/*` 已构建 `.deb`，`dpkg-deb -x` | 提供 `findmnt` 不需要的 `blkid`、`blockdev`、`sfdisk`、`mkfs.ext4`、`mount/umount` |
| `/sbin/m4-live-init`（sh） | `scripts/bootstrap/m4-live-init.sh` | live 启动后期脚本：打印标记、可选执行安装器、交互 shell |
| `/sbin/m4-installer`（sh） | `scripts/bootstrap/m4-installer.sh` | GPT/ESP/ext4 + 目标 dpkg 安装 + 目标 GRUB 配置 |
| `/sbin/m4-target-init`、`/sbin/m4-powerctl`（静态 LoongArch） | `m4-target-init.c`、`m4-powerctl.c` | 目标最小 init 与电源/重启辅助 |
| `/m4/debs/*.deb`（38 个）与 `/m4/debs/layers.tsv` | `manifests/w3-dpkg-install-manifest.csv` | 与 M1-vm dpkg 验证完全相同包集合/版本/层（5 层）；全部 `loong64`（`ncurses-base` 为 `all`）；**未签名** |
| `/m4/target-dpkg.sh`、`/m4/target-esp.img` | 上表脚本 + `build-m4-grub-efi.sh` | 目标 chroot dpkg 脚本；64 MiB FAT16 ESP（仅 `EFI/BOOT/BOOTLOONGARCH64.EFI`） |
| `/boot/vmlinuz-6.8.0-163-generic` | `linux-image-6.8.0-163-generic_..._loong64.deb` 解出 | 12,378,624 B；PE32+ EFI stub；UEFI/目标使用 |
| `/lib/modules/6.8.0-163-generic/` | `linux-modules-6.8.0-163-generic_..._loong64.deb` | 默认 `M4_WITH_MODULES=1`，~20 MiB；供目标复制（live 自身不依赖 kmod） |
| `/etc/hostname`=`m4-live` 等 live 标识 | 构建脚本 | 不影响目标 |

live squashfs 用 `mksquashfs -noappend -comp xz -b 256K -all-root -processors 2 -mkfs-time 315532800 -all-time 315532800 -quiet` 生成（内核 `CONFIG_SQUASHFS=y`、`CONFIG_SQUASHFS_XZ=y`、无 zstd squashfs）。

### 2.2 live initramfs 与启动流程

- `m4-live-init.c` 编译为静态 `/init`（`loongarch64-linux-gnu-gcc-13 -static -O2 -Wall -Wextra -Wno-format-truncation`）。
- initramfs 只含：`/init`、`/dev/{console,null,zero,tty,random,urandom}`、空目录、`/modules/virtio_scsi.ko`（30,216 B，从 `linux-modules` `.deb` 解压，非压缩，供 `init_module()`；内核 `CONFIG_SCSI=y/SCSI_MOD=y/VIRTIO=y/VIRTIO_PCI=y` 但 **`CONFIG_SCSI_VIRTIO=m`**，见 2.6）。
- 启动序列：
  1. 挂载 `/proc`、`/sys`、devtmpfs `/dev`、`/dev/pts`、`/run` tmpfs、`/cow` tmpfs；
  2. 解析 cmdline `m4.live.media=auto|<dev>`、`m4.live.squashfs=/live/rootfs.squashfs`；
  3. 加载 `/modules/virtio_scsi.ko`（`Finit/init_module` syscall；打印 `M4_LIVE_MODULE_LOADED=...`）；
  4. 扫描 `/dev/sr0`、`/dev/vda..vdb..`、`/dev/vda1/vda2`、`/dev/sda*`、NVMe 等：
     - 若设备本身是 squashfs（分区直写场景）→ 直接挂 `/lower`；
     - 若设备是 ISO9660（QEMU `sr0` 或直挂的 ISO 镜像）→ 挂到 `/media`，通过 `/dev/loop-control`/`loopN` + `LOOP_SET_FD` 将 `/media/live/rootfs.squashfs` 挂到 `/lower`；
  5. 以 `/lower` 为 lowerdir、`/cow/{upper,work}` 为 tmpfs upper 的 overlay 挂 `/newroot`；失败时回退只读 bind；
  6. 把 `/proc`、`/sys`、`/dev`、`/run` 移动到 `/newroot`，`chroot` 并 `exec /sbin/m4-live-init`（缺省 `/bin/sh`）；
  7. 任何失败打印 `M4_LIVE_INIT_FAILED reason=...` 并暂停（不 panic 重启循环）。
- `/sbin/m4-live-init` 打印 `M4_LIVE_INIT_OK`、`M4_LIVE_BOOT_OK`、`M4_LIVE_MEDIA/SQUASHFS`、`M4_LIVE_RWROOT=yes` 等；若 cmdline 有 `m4.autoinstall=1` 且 `m4.target=/dev/xxx` 则调用安装器，成功后 `m4-powerctl poweroff`（有 UEFI/ACPI 时会真正断电并退出 QEMU）；否则 `exec /bin/sh`（QEMU 直串口交互）。
- 这是 **casper 的替代物**，不是完整 live 体验（无 casper 的持久化/恢复/ISO 刷新、cloud-init、netplan），见 2.4。

### 2.3 安装器流程（`m4-installer.sh`）

命令行：`/sbin/m4-installer TARGET [ESP_PART] [ROOT_PART]`（由 `m4-live-init` 从 cmdline 传入 `m4.target`/`m4.target.esp`/`m4.target.root`）。

1. **安全前置**：`TARGET` 必须是显式 `/dev/...` 块设备整盘（不能是分区，`/sys/class/block/<base>/partition` 存在即拒绝）；拒绝等于/位于 live 媒体（`M4_LIVE_MEDIA`）；要求容量 ≥ 2,097,152 sectors（1 GiB）；不提供默认目标盘。
2. **分区**：`sfdisk --quiet --wipe always --wipe-partitions always "$TARGET"`，GPT：
   - p1 `start=2048`（1 MiB）、`size=131072` sectors（64 MiB）、type `C12A7328-F81F-11D2-BA4B-00A0C93EC93B`（EFI System）；
   - p2 `start=133120`（65 MiB）到盘尾、type `0FC63DAF-8483-4772-8E79-3D69D8477DE4`（root）。
   - 等待/`blockdev --rereadpt` 出现分区节点。
3. **写入预构建 ESP**：`dd if=/m4/target-esp.img of=$ESP bs=1M conv=fsync`（64 MiB FAT16；内含 `EFI/BOOT/BOOTLOONGARCH64.EFI`，early config 顺序 `search /boot/grub/grub.cfg`、`search /EFI/BOOT/grub.cfg`）。
4. **root**：`mkfs.ext4 -F -q -L ubuntu-root $ROOT`；`blkid` 取 `ROOT_UUID/PARTUUID`、`ESP_UUID`；挂到 `/target`。
5. **目标基础**：`dpkg-deb -x` 预解压 38 个 `.deb` 到 `/target`（让目标先有 `/bin/sh`、libc、`/usr/bin/dpkg`）；复制 live 的 `/usr/lib/loongarch64-linux-gnu` 作为 bootstrap runtime（W2/W3 cross runtime/target libs，同 W3 记录；目标 dpkg 数据库只登记 38 个包）；写入 `/etc/{passwd,group,shadow,hostname,hosts,nsswitch.conf,shells,resolv.conf,ld.so.conf,ld.so.conf.d/loong64.conf,mtab,fstab,m4-installed-by}`。
6. **chroot 安装**：只读/writable bind 挂载目标 `/proc`、`/sys`、`/dev`；`chroot /target /bin/sh /m4/target-dpkg.sh`：
   - 读取 `/m4/debs/layers.tsv`（`<layer>\t<pkg>\t/m4/debs/<file>`，5 层、38 包）；
   - 每层 `dpkg --force-confdef --force-confold -i <layer debs> </dev/null`；记录每层 rc，随后 `dpkg --audit` 必须为空；不用 `--force-depends`/`--force-architecture`；
   - 结束后关键命令检查（`dpkg --print-architecture=loong64`、`dpkg --version`、sh/bash/awk/tar/grep/ldconfig/id），最终 38/38、`M4_TARGET_DPKG_OK`。
7. **目标启动件**：复制 live `/boot/vmlinuz-6.8.0-163-generic` 到目标 `/boot/`；`/lib/modules`（存在时）；安装静态 `/sbin/m4-target-init`、`/sbin/m4-powerctl`；写目标 `/boot/grub/grub.cfg`：
   ```grub
   menuentry 'Ubuntu Noble loong64 (installed via M4 B2)' {
     search --no-floppy --file --set=root /boot/vmlinuz-6.8.0-163-generic
     linux /boot/vmlinuz-6.8.0-163-generic root=PARTUUID=<ROOT_PARTUUID> rw \
           console=ttyS0 init=/sbin/m4-target-init m4.target.poweroff=1
     boot
   }
   ```
   并清理 `/target/m4`、卸载并 `sync`；打印 `M4_INSTALL_DONE`、`M4_INSTALL_ROOT_UUID=`、`M4_INSTALL_ROOT_PARTUUID=`、`M4_INSTALL_OK`。
8. **目标首次启动**（`m4-target-init.c`）：挂载 proc/sys/dev/pts，打印 cmdline、`/etc/os-release`、hostname、`/etc/m4-installed-by`；打印 `M4_TARGET_BOOT_OK`；写 `/m4-target-result.txt`；通过 `/bin/sh` 执行 `uname`/`ls`/`dpkg --version`/`dpkg --audit` 验证用户态；打印 `M4_TARGET_SH_OK`、`M4_TARGET_SHELL_DONE`、`M4_TARGET_INIT_DONE`；`m4.target.poweroff=1` 时 `reboot(RB_POWER_OFF)`。它是 **M4b/QEMU 里程碑用的最小 init，不是 systemd**；M2 完成后改回目标 `/sbin/init`（系统 rootfs/systemd 就绪后）。

> 说明：`m4-installer` 的 38 包安装逻辑与 M1-vm 的 `m1-vm-dpkg-test.sh` 同源，但运行在真实 live 系统的 `chroot /target` 中；目标根在 QEMU 中经 `root=PARTUUID=...` 内核参数挂载并启动。
>
> **非致命告警**（记录在 install 日志）：`update-alternatives: error: alternative path /usr/share/man/man7/bash-builtins.7.gz doesn't exist`——来自 W3 `bash` 的 bootstrap 补丁（跳过 `bash-doc`）导致的替代项残留；不影响安装结果，属 M2/M3 恢复项。

### 2.4 以自定义 live init 替代 casper 的取舍

| 方案 | 优点 | 缺点/风险 | 当前状态 |
|---|---|---|---|
| **自定义 `m4-live-init.c` + sh（本方案）** | 无新目标包依赖；295 KB initramfs；行为完全受控、可加标记、QEMU 可调试；启动快；直接控制媒体探测（ISO9660/raw squashfs/loop/overlay）；不引入 casper/initramfs-tools/busybox 构建链 | 没有 casper 的持久化/恢复/“带 casper 参数”的 live 行为、无 cloud-init/netplan、无 systemd；硬件驱动需手工模块列表；后续若要求 Ubuntu Server live 体验需要另建 casper 路径 | **已实现并通过 QEMU 原型** |
| 官方 `casper` + `initramfs-tools` + `busybox-initramfs` | 接近 Ubuntu live 体验；自动处理模块 | `casper` 未构建；依赖 `libplymouth-dev`、`initramfs-tools`、`busybox-initramfs`、`dmsetup`、`user-setup`、`sudo`、`uuid-runtime`、`finalrd`、`fdisk` 等；Noble 无 loong64 镜像默认值；工作量大；本阶段无收益 | 未取源码/未构建；后续可选 |
| Subiquity/Curtin（A2）/livecd-rootfs（B1） | 官方安装体验 | 已在 `installer.md` 评估：snap 无 loong64、snapd/core22 无 loong64、Curtin 架构表/GRUB 映射缺 loong64、livecd-rootfs/live-build 白名单无 loong64；工作量高 | 不采用 |

**建议**：M4b/M4c 首个 QEMU 可安装 ISO 保持自定义 init（可快速闭环）；若 lead 要求官方 Server live/云体验，再排期构建 `casper`/`initramfs-tools`/`busybox-initramfs`/`cloud-init`/`netplan.io`，但不必阻塞当前里程碑。

### 2.5 GRUB / 固件 / ISO 布局

- **GRUB**：使用 **m4-grub** 的 `loongarch64-efi` 模块目录 `data/processed/m4-grub/build-effi/grub-core`（220 个 `.mod` + `moddep.lst`/`command.lst`/`fs.lst`/…）。宿主 `/usr/bin/grub-mkimage` 2.12 已验证支持 `-O loongarch64-efi`（m4-grub 也确认）。`scripts/bootstrap/build-m4-grub-efi.sh` 生成：
  - `data/processed/m4-live/early.cfg`：`insmod part_gpt/part_msdos/fat/iso9660/ext2/search_fs_file`，**顺序**执行 `search --no-floppy --file --set=root /boot/grub/grub.cfg; configfile ($root)/boot/grub/grub.cfg; search ... /EFI/BOOT/grub.cfg; configfile ...`。**注意**：最初用 `if ... then ... fi` 的 early config 在本 GRUB 的 early 环境报 `Unknown command 'if'`（menu 在 live-bootdisk 上只因 ESP 同目录配置容错才偶然工作；目标 ESP 只有 EFI 时暴露），已改为 m4-grub 的 sequential 写法并在目标/UEFI 复测通过。
  - `BOOTLOONGARCH64.EFI`（1,052,672 B；模块：normal/configfile/search/search_fs_file/search_fs_uuid/search_label/part_gpt/part_msdos/fat/iso9660/ext2/linux/echo/test/cat/boot/sleep/serial/terminal/terminfo/minicmd；内嵌 early.cfg；`file` 显示 `PE32+ executable (EFI application) LoongArch 64-bit`）。
  - `efi-boot.img`：16 MiB FAT16，含 `EFI/BOOT/BOOTLOONGARCH64.EFI` + `EFI/BOOT/grub.cfg`（live menu），作为 ISO 的 El Torito EFI 启动镜像。
  - `target-esp.img`：64 MiB FAT16，仅 `EFI/BOOT/BOOTLOONGARCH64.EFI`，安装器 `dd` 到目标 ESP。
  - GRUB 目标 BSP 盘（64 MiB ESP）已由 m4-grub 的 `grub-install` 目标版在其 QEMU 测试中验证（`--removable --no-nvram`）；本报告原型暂未使用目标 `grub-install`（用预构建 ESP），见第 7 节后续。
- **固件（仅 QEMU 测试夹具）**：Debian `qemu-efi-loongarch64 2025.02-8+deb13u1`（deb SHA256 `2a1bd3b0…`），含 `QEMU_EFI.fd`/`QEMU_VARS.fd`（各 16 MiB）。本地 QEMU 9.1 TCG probe：EDK2 v2.70 → `UEFI Interactive Shell v2.2`（`reports/work/m4-edk2-probe.log`）。**不进 ISO、不进目标仓库**。m4-grub 也从 Debian edk2 源构建出 `data/processed/m4-grub/firmware-built/QEMU_EFI.fd`（SHA `9984779e…`，见其报告），可作为替代测试固件；无论哪种，Ubuntu Noble 源 EDK2 构建或 lead 明确接受测试夹具都需决策。
- **ISO 布局**（`scripts/bootstrap/build-m4-iso.sh`，`xorriso -as mkisofs -r -J -joliet-long -V M4_LIVE --modification-date=1980010100000000 -e boot/grub/efi.img -no-emul-boot -isohybrid-gpt-basdat`）：

  ```text
  M4_LIVE.iso (ISO9660 + Rock Ridge + Joliet; El Torito EFI entry -> boot/grub/efi.img)
  ├── boot/vmlinuz-6.8.0-163-generic
  ├── boot/initrd.img-m4-live                 (m4-live-initramfs.cpio.gz, 295,745 B)
  ├── boot/grub/grub.cfg                      (live menu; interactive 或 autoinstall 变体)
  ├── boot/grub/efi.img                       (16 MiB FAT16 El Torito EFI boot image)
  ├── EFI/BOOT/BOOTLOONGARCH64.EFI            (ISO9660 副本，便于 USB/镜像约定)
  ├── EFI/BOOT/grub.cfg
  └── live/rootfs.squashfs + live/m4-live.env
  ```
  `xorriso -indev ... -report_el_torito plain` 验证 El Torito `UEFI /boot/grub/efi.img`；ISO 大小 100,188,160 B（三个变体同大小）。
- **QEMU-only 引导夹具**：QEMU LoongArch `virt` 机器 `no_cdrom=1`；ISO 可用用户自建 `virtio-scsi-pci` + `scsi-cd` 在 EDK2 中引导（见 2.6）。另生成 GPT boot-disk fixture `m4-live-qemu-boot*.img`（p1 64 MiB ESP 含 EFI/grub.cfg/vmlinuz/initrd；p2 raw squashfs；固定 GPT GUID），用于不依赖 CD 的 UEFI/GRUB/live 路径与安装测试（`uefi-bootdisk`/`uefi-install`）。**该 fixture 仅 QEMU 测试用，不是交付 ISO**。
- **内核模块**：打包内核 `CONFIG_SCSI_VIRTIO=m`、`CONFIG_VIRTIO_BLK=y`、`CONFIG_VIRTIO_PCI=y`、`CONFIG_ISO9660_FS=y`、`CONFIG_SQUASHFS=y`（XZ）、`CONFIG_OVERLAY_FS=y`、`CONFIG_BLK_DEV_LOOP=y`、`CONFIG_EXT4_FS=y`、`CONFIG_EFI_PARTITION=y`、`CONFIG_BLK_DEV_SR=y`、`CONFIG_ATA=y/SATA_AHCI=y`、`CONFIG_VFAT_FS=m`。因此：
  - 直挂 ISO 到 virtio-blk（`iso-direct`）/raw squashfs 分区无需额外模块；
  - **UEFI 经 `virtio-scsi` + `scsi-cd` 引导 ISO 时，Linux 需要 `virtio_scsi.ko`**（`CONFIG_SCSI_VIRTIO=m`）；我们在 initramfs 中放了非压缩 `virtio_scsi.ko` 并由 `m4-live-init.c` `init_module` 加载，日志 `M4_LIVE_MODULE_LOADED=/modules/virtio_scsi.ko`，随后 `/dev/sr0` 出现。真实硬件/SATA/NVMe 的模块集合与 `kmod` 由后续 initramfs-tools/kmod 构建覆盖。

### 2.6 QEMU-only 验收标准（明确不要求物理安装）

| 编号 | 验收项（QEMU 内） | 通过标记/证据 |
|---|---|---|
| M4b-0 | 直核启动 live squashfs（/dev/vda raw）→ overlay switch_root → `/sbin/m4-live-init` | `M4_LIVE_INIT_START`、`M4_LIVE_OVERLAY=yes`、`M4_LIVE_ROOT_READY`、`M4_LIVE_INIT_OK`、`M4_LIVE_BOOT_OK`、`M4_LIVE_SHELL_READY` |
| M4b-1 | 直核 + ISO 作为 virtio-blk：ISO9660 → loop squashfs → overlay | 上述 + `M4_LIVE_SQUASHFS=/media/live/rootfs.squashfs` |
| M4b-2 | EDK2 → GRUB EFI（ESP/El Torito）→ 打包内核/initrd → live overlay | `GNU GRUB 2.12`、`M4_GRUB_LIVE_MENU_START/ROOT_SET/LINUX_OK/INITRD_OK`、`EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID`、`M4_LIVE_*` |
| M4b-3 | EDK2 → GRUB（ISO El Torito，virtio-scsi）→ live | 上述 + `M4_LIVE_MODULE_LOADED=/modules/virtio_scsi.ko`、`M4_LIVE_MEDIA=/dev/sr0` |
| M4b-4 | 从 live（内嵌 38 `.deb`）安装到目标 GPT：64 MiB ESP + ext4 root；5 层 dpkg、`dpkg --audit` clean | `M4_INSTALL_PARTITIONS_OK`、`M4_INSTALL_ESP_WRITTEN`、`M4_TARGET_DPKG_LAYER_OK layer=1..5`、每层 `M4_TARGET_DPKG_AUDIT_CLEAN`、`M4_TARGET_DPKG_OK`、`M4_TARGET_DPKG_INSTALLED_COUNT=38`、`M4_INSTALL_OK` |
| M4c-0 | 重启进入已安装系统（QEMU）：目标盘 ESP/GRUB → `/boot/grub/grub.cfg` → `root=PARTUUID=...` → `m4-target-init` → 用户态检查 | `M4_TARGET_GRUB_LINUX_START/OK`、`M4_TARGET_INIT_START`、`M4_TARGET_BOOT_OK`、`M4_TARGET_SH_OK`、`M4_TARGET_INIT_DONE`；`/etc/m4-installed-by` 含 `target=...` |
| M4c-1 | 从 **ISO 本身** 在 UEFI/QEMU 下安装（`uefi-iso-install`）并重启（同上） | 2.6 的 ISO 启动标记 + 安装标记 + 目标启动标记；目标 `target=/dev/vda` |
| M4c-2 | 构建可复现（同一工作区、同一 epoch、同输入） | 两次完整重建的 ISO/squashfs/EFI/ESP/bootdisk/initrd SHA256 相同（5.1 节） |

**不属于上述验收**：物理机安装/启动、Secure Boot、shim 签名、真实硬盘/网卡/固件兼容性、NVMe/HBA/RAID、网络安装、Subiquity 体验。全部留待后续或按用户指示不做。

---

## 3. 组件清单、状态与最小路径（相对现有 W3/M2 产物）

> 构建顺序建议（不重复 m2-*/m4-grub 工作）：先判断是否必须；必须的按“host 工具/目标包/启动链”三组排；M3 签名仓库与 M2 基础包（apt/gpgv/chrony 等）由相应 owner 继续。

| 组件 | 现状（本地证据） | 是否已具备 | 最小可行路径/本原型用法 | 后续构建/缺口 |
|---|---|---|---|---|
| W3 runtime rootfs | `data/processed/rootfs-w3-boot`（~50–71 MiB） | ✅ | live rootfs 底包 | 无（bootstrap 输入固定） |
| 38 个基础 `.deb`（5 层） | `manifests/w3-dpkg-install-manifest.csv` + W2 glibc + W3 产物 | ✅ | 内嵌 `/m4/debs`，M1-vm 同源 dpkg 安装 → 38/38 audit clean | M3 需改为签名本地仓库 + 干净构建；当前未签名 |
| 内核 6.8（`linux-image`/modules debs） | `data/processed/kernel-build/linux-loong-m1/linux-image-6.8.0-163-generic_..._loong64.deb`、`linux-modules-...deb`、`linux-loong-m1/linux-6.8.0-163/debian/build/build-generic/arch/loongarch/boot/vmlinuz.efi` | ✅ | ISO/UEFI/目标用 `vmlinuz-6.8.0-163-generic`；直核 QEMU 测试用 `build-loong64-draft/vmlinux` | 注意两者 `uname -r`：打包 `vmlinuz` 为 `6.8.0-163-generic #163.1`、draft `vmlinux` 为 `6.8.12`（W3 既有偏差，建议统一打包内核）；模块 `modules.dep`/签名/固件后续 |
| `util-linux`/`fdisk`/`e2fsprogs`/`readline`/`libcap-ng0` 等 | `data/processed/w3-build/.../*.deb` | ✅ | 加入 live rootfs，提供 `sfdisk`、`blkid`、`blockdev`、`mkfs.ext4`、`mount/umount` | 无（bootstrap 偏差同 W3） |
| `squashfs-tools` | 宿主 `mksquashfs 4.6.1` 已有；目标包未构建 | host ✅ / target ❌ | 仅构建 host 用（`mksquashfs` XZ） | 目标系统若要 remaster/live 需构建 `squashfs-tools` loong64；非首里程碑必需 |
| `dosfstools`（`mkfs.vfat`） | 宿主 `mkfs.fat 4.2` 有；目标未构建 | host ✅ / target ❌ | 原型的 ESP 用**预构建 `target-esp.img`** 写入，避免目标 `mkfs.vfat` | 构建 `dosfstools` 目标包；最终安装器/`grub-install` 需要目标 `mkfs.vfat`（当前 gitignored 数据无） |
| `mtools` | 宿主原本缺；已从 Ubuntu Noble amd64 `.deb` 解包到 `data/processed/tools/iso/`（4.0.43，SHA `deb50411…`） | host（workspace）✅ / target ❌ | 仅 host 生成 FAT ESP / El Torito efi.img；目标不使用 | 目标可选；如目标需要 mcopy 再构 loong64 |
| `xorriso`/`libisoburn1t64`/`libburn4t64`/`libisofs6t64` | 宿主缺；已解包 Noble amd64 `.deb` 到 `data/processed/tools/iso/`（1.5.6，SHA 见 `m4-tools-fetch.log`） | host（workspace）✅ / target 不需要 | ISO 生成；El Torito 验证 | 龙芯宿主无 xorriso/mtools；ISO 在 x86 构建后上传；最终发布可固定在构建农场/镜像 |
| GRUB EFI（`grub-efi-loong64` 等） | **m4-grub** 已构建 `loongarch64-efi` 模块目录 + host `grub-mkimage`；已有目标架构 `grub-install`（`data/processed/m4-grub/build-target/`，`target-stage/`；无 efivar）；完整 `.deb` 包未构建 | 模块 ✅ / 目标工具原型 ✅ / 完整包 ❌ | ISO/ESP 使用 m4-grub 模块 + host `grub-mkimage` 生成 `BOOTLOONGARCH64.EFI`、`efi-boot.img`、`target-esp.img`；目标暂用预构建 ESP | 集成目标 `grub-install --removable --no-nvram`（m4-grub 已 QEMU 验证）替代 `dd target-esp.img`；`grub-common`/`grub2-common`/`grub-efi-loong64` 完整包及 `libefivar-dev`/`freetype`/`fuse3`/devmapper 等依赖；NVRAM/BootOrder 未验证 |
| `casper` | 未取源码/未构建 | ❌ | **由自定义 `m4-live-init` 替代**（2.4） | 如要求官方 live 体验再构建；依赖多 |
| `initramfs-tools`、`busybox-initramfs` | 未取源码/未构建；`busybox` 不存在于 `data/raw/w3` | ❌ | 由自定义 295 KB initramfs 替代 | 目标系统正式 initrd/硬件驱动需构建；当前目标无 initrd（ext4/virtio_blk 内建） |
| `kmod`（modprobe/insmod） | `data/raw/w3` 无；未构建；W3 无 `kmod` 目标包 | ❌ | live 直接 `init_module` 加载 `virtio_scsi.ko`；目标 `/lib/modules` 仅复制未 depmod | 目标 `/lib/modules` 的 `depmod`/`modprobe`、模块压缩/签名、真实硬件模块集；构建 `kmod` |
| `cloud-init`、`netplan.io` | 未取源码/未构建 | ❌ | B2 首版不需要 | 可选；构建后需为 loong64 配置本地镜像/NoCloud（installer.md 3.5/3.6） |
| `debootstrap`/`arch-test` | 宿主无 `debootstrap`；未取源码 | ❌ | 不使用：用内嵌 `.deb` + chroot dpkg（M1-vm 同源） | M3/后续 apt+签名仓库路径；`arch-test` 需 0.22+ 或避开（installer.md 3.7） |
| `apt`/`gpgv`/`ubuntu-keyring` 等 | 部分源码已取（m2）；`apt` 未构建；M2 队列 | ❌ | 首版目标不需要 apt（38 基础包不含 apt 依赖） | 见 `m2-apt-dependency-report.md` / `m2-shared-deps-report.md`；M2/M3 队列，勿重复 |
| `systemd` | W3 seccomp 阶段 19 `.deb` 已构建（`HAVE_KMOD=0/HAVE_DBUS=0`）；未纳入当前 live/目标 | 部分 | 首版用自定义 init（无 systemd 依赖） | 完整 systemd/依赖包、UEFI 阶段、dbus/kmod 恢复；M2 目标 |
| EDK2 LoongArch 固件 | Debian `qemu-efi-loongarch64 2025.02-8+deb13u1` 测试夹具（deb SHA `2a1bd3b0…`）；m4-grub 源构建 `9984779e…` 可用 | 测试夹具 ✅ | QEMU `-bios QEMU_EFI.fd`；**不进 ISO/目标** | lead 决策接受测试夹具或用 Ubuntu 源 EDK2 构建；无 Secure Boot |

---

## 4. 新增脚本/文件

所有新脚本都只写 `data/processed/m4-live/`（或 `data/processed/tools/iso`/`firmware` 等 gitignored 目录），不修改共享脚本/共享 sysroot。

| 文件 | 作用 | 关键说明 |
|---|---|---|
| `scripts/bootstrap/m4-env.sh` | source 后把 workspace 解包的 xorriso/mtools 加入 PATH/LD_LIBRARY_PATH | `SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-315532800}`（1980-01-01Z，FAT 纪元）、`MTOOLS_SKIP_CHECK=1` |
| `scripts/bootstrap/m4-live-init.c` | 静态 `/init`：伪文件系统、媒体探测、`virtio_scsi.ko` 加载、loop squashfs、overlay、switch_root | 编译警告已用 `-Wno-format-truncation` 消除；错误只打印并 pause |
| `scripts/bootstrap/m4-target-init.c` | 目标最小静态 init：验证、写 `/m4-target-result.txt`、shell 用户态检查、可选 poweroff | 仅 QEMU 里程碑；M2 后替换 systemd |
| `scripts/bootstrap/m4-powerctl.c` | 静态 `poweroff/reboot/halt` | direct boot 无 ACPI 时 poweroff 只 halt；UEFI 下可 ACPI 断电退出 QEMU |
| `scripts/bootstrap/m4-live-init.sh` | live `/sbin/m4-live-init` | 打印标记；`m4.autoinstall=1` 时调用安装器并 poweroff；否则 shell |
| `scripts/bootstrap/m4-installer.sh` | 最小安装器（GPT/ESP/ext4、写 ESP、预解包、chroot dpkg、目标 grub.cfg） | 安全保护：拒绝分区/live 媒体/过小盘；仅显式 `m4.target` |
| `scripts/bootstrap/m4-target-dpkg.sh` | 目标 chroot 内 5 层 dpkg 安装脚本 | 与 M1-vm 同一 manifest/层；`--force-confdef --force-confold`，`dpkg --audit` 每层检查 |
| `scripts/bootstrap/build-m4-grub-efi.sh` | 生成 early.cfg、live grub.cfg、`BOOTLOONGARCH64.EFI`、`efi-boot.img`、`target-esp.img` | 消费 m4-grub 模块目录；不构建 GRUB；FAT 用 `--invariant -i` 固定 |
| `scripts/bootstrap/build-m4-live-rootfs.sh` | 编译静态 init/target/powerctl、生成最小 initramfs、组装 live rootfs、复制 38 debs/layers.tsv、生成 xz squashfs | 若缺 `target-esp.img` 会调用 GRUB EFI 脚本；默认含模块（`M4_WITH_MODULES=1`）；`mksquashfs` 显式 1980 时间戳 |
| `scripts/bootstrap/build-m4-iso.sh` | 生成 ISO（可选 `/EFI/BOOT` 副本）、El Torito 验证、QEMU GPT boot-disk fixture | 缺 live 产物时按需重建；固定 GPT GUID/GPT label-id、touch ISO 树、`--modification-date`；支持 `M4_AUTOINSTALL`、`M4_TARGET`、`M4_SUFFIX`；修掉 `need` 名单错误后不再每次 ISO 都重建 live rootfs |
| `scripts/test/m4-qemu-live.sh` | QEMU 测试驱动器：7 种模式、结果文件、标记检查、artifact SHA 记录 | 只读模式对 live disk 用 `readonly=on`；安装模式新建 2 GiB sparse target；wait-launch kill；失败时打印日志尾部 |
| `scripts/test/m4-live-qemu-host.sh` | **未执行**：通过 `loongson-ssh.sh`/`loongson-scp.sh` 上传产物并在龙芯试验机 QEMU 上跑同一 harness | 默认模式含全部 7 种；远程目录 `/home/m1-vm/m4-live`；`M4_HOST_QEMU` 默认 `/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64`；EDK2 固件随包上传为测试夹具 |
| `reports/work/m4-live-report.md` | 本报告 | — |
| `reports/work/m4-tools-fetch.log` | 工具/固件下载、URL、SHA256、loongson host 工具盘点 | — |
| `reports/work/m4-edk2-probe.log` | 本机 QEMU 9.1 + EDK2 `QEMU_EFI.fd` 到 UEFI Shell 的原始日志 | — |
| `reports/work/m4-final-artifacts.sha256` | 最终产物 SHA 列表 | 与 `data/processed/m4-live/m4-live.env`、`m4-iso*.env` 对应 |

主要构建文件（`data/processed/m4-live/`，git 忽略）：`BOOTLOONGARCH64.EFI`、`early.cfg`、`grub-live.cfg`、`efi-boot.img`、`target-esp.img`、`esp-live*.img`、`m4-live-initramfs.cpio.gz`、`rootfs.squashfs`、`m4-live.env`、`m4-iso.env`、`m4-iso-auto.env`、`m4-iso-isoauto.env`、`vmlinuz-6.8.0-163-generic`、`vmlinux-6.8.0-163`、`m4-live.iso`、`m4-live-auto.iso`、`m4-live-isoauto.iso`、`m4-live-qemu-boot*.img`、`m4-qemu-target.img`（最近一次 UEFI ISO 安装的系统盘，2 GiB sparse）。

---

## 5. 构建命令、最终产物与 QEMU 测试结果

### 5.1 最终产物（本机确定性构建）

```bash
cd /data/dsh/ubuntu-loongarch64
scripts/bootstrap/build-m4-grub-efi.sh
scripts/bootstrap/build-m4-live-rootfs.sh
scripts/bootstrap/build-m4-iso.sh                                     # 交互 live ISO
M4_AUTOINSTALL=1 M4_TARGET=/dev/vdb M4_SUFFIX=-auto \
  scripts/bootstrap/build-m4-iso.sh                                   # 自动安装到 /dev/vdb（boot-disk fixture）
M4_AUTOINSTALL=1 M4_TARGET=/dev/vda M4_SUFFIX=-isoauto \
  scripts/bootstrap/build-m4-iso.sh                                   # 从 ISO 自动安装到 /dev/vda（scsi-cd + virtio-blk 目标盘）
```

两次完整重建（grub-efi + live-rootfs + iso 默认）逐文件比对 `sha256sum -c` 全部 OK（**DETERMINISTIC_OK** 实测）：

| 产物（`data/processed/m4-live/`） | 字节数 | SHA256 |
|---|---|---|
| `m4-live.iso`（交互） | 100,188,160 | `43419b500fe231facf93139edf5d5438daaf1e4d136d4bc18ccd6cd6bddc10f9` |
| `m4-live-auto.iso`（自动安装 /dev/vdb） | 100,188,160 | `b361236a74cb7420a61e23ab84d1e41905636bc50f25786a0fd4e32b7cb14a8b` |
| `m4-live-isoauto.iso`（自动安装 /dev/vda） | 100,188,160 | `9fc9a49e5551bd761b2279bda8c1093665f972547a5f995aadd3beb36e832a4b` |
| `m4-live-qemu-boot.img`（交互 boot-disk fixture） | 140,509,184 | `758026e49ed842300d3de2f9cbe766596241749149739c19b41dd4f648e0b326` |
| `m4-live-qemu-boot-auto.img` | 140,509,184 | `5e659dddc4fac6ed447a454a2376bd248a8ed584035b516cf7372d7c08c19c03` |
| `m4-live-qemu-boot-isoauto.img` | 140,509,184 | `051ab937bc5e94835b3dc8345899ec9429c55644458f0f0bffff72ee91fbe945` |
| `rootfs.squashfs` | 69,287,936 | `f10b6819416dda9a33d1cd4dd601e0d3d7d77da695f953f52aca5c75a6be2b41` |
| `m4-live-initramfs.cpio.gz` | 295,745 | `3a5f47ca9be79d93949956b9b33c8430ede959976bdd40fbbcca24cca33bbfff` |
| `BOOTLOONGARCH64.EFI` | 1,052,672 | `e25f1cafc23fb31e4ecdce9addc85c4bfa093b8a5f74454a1092c68206452895` |
| `efi-boot.img`（当前中间文件，最后为 isoauto 变体；各 ISO 内置自己的副本） | 16,777,216 | `6b64bcc3cbf3488d1d65b88896a13b8dc8ef963264cf7082df7db35652cf03a2` |
| `target-esp.img`（嵌入 squashfs 的快照） | 67,108,864 | `d5079e8451fb68859456eb9bb185c7727d17c86602231f06f6c1037ead33a4ea` |
| `esp-live.img` / `-auto` / `-isoauto` | 67,108,864 | `df283735…` / `a149a15f…` / `4747e0ee…` |
| `vmlinuz-6.8.0-163-generic` | 12,378,624 | `f0819a5b133701ff61edf03d22457c8a050f0213bb1fd430a616acd136965fcb` |
| `vmlinux-6.8.0-163`（draft，直核测试） | 34,205,176 | `60232e5fea9c0bfc770d0cdbe78a5ea4f82592a9bf467dc5649e1c6d5a2290ee` |

完整清单见 `reports/work/m4-final-artifacts.sha256`；每变体的 ISO/ESP/boot-disk 哈希同时写入 `m4-iso*.env`。可复现要点：`SOURCE_DATE_EPOCH=315532800`；`mkfs.fat --invariant -i <fixed>`；mtools 时间戳来自 SOURCE_DATE_EPOCH；`mksquashfs -mkfs-time/-all-time 315532800`；xorriso `--modification-date` + ISO 树 touch；`-isohybrid-gpt-basdat` 的 boot-disk fixture 用固定 `label-id`/分区 UUID。确定性构建下 `m4-live.env` 的 `target_esp_sha256` 与 `target-esp.img` 文件哈希一致（`d5079e84…`）；`m4-live-auto.iso` 为 `/dev/vdb` 自动安装变体，未直接作为 CD 镜像测试（`uefi-install` 使用其 auto boot-disk fixture）；`m4-live.iso` 与 `m4-live-isoauto.iso` 已作为 `scsi-cd` 镜像实测。

> `m4-live-isoauto.iso` 与 `m4-live-auto.iso` 是同一 live payload 的不同 GRUB cmdline 变体（autoinstall target `/dev/vda` vs `/dev/vdb`）。`m4-live.iso` 默认交互；`M4_REBOOT=0` 不自动重启；自动安装完成后 live 关机，由测试 harness 启动第二次 QEMU 引导目标盘。当前所有自动安装 ISO 都是 **unsigned embedded debs**，不能作为最终 M4c 可安装 ISO。

### 5.2 QEMU 环境与最终测试矩阵

- QEMU：`data/processed/qemu-9.1-install/bin/qemu-system-loongarch64` 9.1.0（workspace 本地构建，见 `docs/work/w3-rootfs.md` 第 8 节），TCG（x86 构建宿主无 LoongArch KVM），`-machine virt -cpu la464 -m 2G -smp 1 -nographic -no-reboot -nic none`。
- 内核：直核模式用 `vmlinux-6.8.0-163`（`-kernel` ELF，`rdinit=/init`）；UEFI 模式由 GRUB 加载打包 `vmlinuz-6.8.0-163-generic`（PE32+ EFI stub）+ initrd。
- 固件：Debian `qemu-efi-loongarch64 2025.02` 测试夹具，`-bios QEMU_EFI.fd`。
- 最终套件命令与逐模式日志见 `reports/work/m4-qemu-final-suite.log` 和 `reports/work/m4-qemu-<mode>*-result.txt`。
- **最终 7 模式结果（本机 x86 QEMU TCG，2026-12-27 18:12–18:21 +08）**：全部通过（`M4_FINAL_SUITE_ALL_OK`，套件退出码 0）。每个 `-result.txt` 顶部 `M4_QEMU_ARTIFACT` 行记录实际使用的 vmlinux/vmlinuz/initrd/squashfs/ISO/bootdisk/固件 SHA256；最终固件文件 `QEMU_EFI.fd` SHA256 为 `572759adf3285d5c9583ea294dd78786bbaca0a2347d56d08e5a028954fee2cd`。

| 模式 | 引导/操作 | 关键标记 | 结果（本地） |
|---|---|---|---|
| `squashfs` | 直核 + initrd + raw squashfs（/dev/vda） | `M4_LIVE_INIT_START/ROOT_READY/INIT_OK/BOOT_OK/SHELL_READY` | **PASS**（6 s）`M4_QEMU_squashfs_OK`；见 `m4-qemu-squashfs-result.txt` |
| `iso-direct` | 直核 + initrd + ISO 作 /dev/vda | `M4_LIVE_SQUASHFS=/media/live/rootfs.squashfs`、ISO9660 loop mount | **PASS**（7 s）`M4_QEMU_iso-direct_OK`；见 `m4-qemu-iso-direct-result.txt` |
| `install-direct` | 直核 + live squashfs /dev/vda + 目标 /dev/vdb | `M4_INSTALL_OK`、38/38、`dpkg --audit` clean；第二次直核启动目标盘 `M4_TARGET_BOOT_OK` | **PASS**（安装 158 s，目标启动 5 s）`M4_QEMU_install-direct_OK`；root_uuid `19bc8024-1dd2-11b2-aa9d-31889c3787dd`、partuuid `750500fc-bc6c-4c59-aee7-6a4cbf221223` |
| `uefi-bootdisk` | EDK2 + boot-disk fixture（ESP+vmlinuz+initrd+raw squashfs） | `GNU GRUB 2.12`、`M4_GRUB_LIVE_*`、`M4_LIVE_BOOT_OK` | **PASS**（13 s）`M4_QEMU_uefi-bootdisk_OK`；见 `m4-qemu-uefi-bootdisk-result.txt` |
| `uefi-iso` | EDK2 + ISO（virtio-scsi `scsi-cd`） | 上述 + `M4_LIVE_MODULE_LOADED=/modules/virtio_scsi.ko`、`M4_LIVE_MEDIA=/dev/sr0` | **PASS**（20 s）`M4_QEMU_uefi-iso_OK`；见 `m4-qemu-uefi-iso-result.txt` |
| `uefi-install` | EDK2 + boot-disk auto（/dev/vdb）安装 → EDK2 启动目标盘 | 安装 + 目标盘 `M4_TARGET_GRUB_LINUX_*`、`M4_TARGET_BOOT_OK`、`target=/dev/vdb` | **PASS**（安装 113 s，目标启动 8 s）`M4_QEMU_uefi-install_OK`；root_uuid `829ca486-01de-11f2-b7ad-27bc581f77ef`、partuuid `d24f0dd5-bdb5-4088-9b1d-87dee5c81356` |
| `uefi-iso-install` | EDK2 + `m4-live-isoauto.iso`（`scsi-cd`）安装到 /dev/vda → EDK2 启动目标盘 | ISO live 标记 + `M4_INSTALL_OK` + 目标 `M4_TARGET_BOOT_OK`、`target=/dev/vda` | **PASS**（安装 165 s，目标启动 8 s）`M4_QEMU_uefi-iso-install_OK`；root_uuid `d0528e7a-01de-11f2-8951-45b113aed19b`、partuuid `34b967e9-e2c0-47cd-a6c5-5e80c42a0c12` |

**典型证据摘录（最终 `uefi-iso-install` 日志）**：

- `m4-qemu-uefi-iso-install-install.log`：`GNU GRUB version 2.12`；`M4_GRUB_LIVE_LINUX_OK`/`INITRD_OK`；`EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID device path`；`Linux version 6.8.0-163-generic ... #163.1`；`M4_LIVE_MODULE_LOADED=/modules/virtio_scsi.ko`；`sr0` CD-ROM；`M4_LIVE_MEDIA=/dev/sr0`；`M4_LIVE_SQUASHFS=/media/live/rootfs.squashfs`；`M4_LIVE_INIT_OK`/`M4_LIVE_BOOT_OK`；`M4_INSTALL_START target=/dev/vda esp=/dev/vda1 root=/dev/vda2`；`M4_TARGET_DPKG_LAYER_OK layer=1..5`、每层 `M4_TARGET_DPKG_AUDIT_CLEAN`；`M4_TARGET_DPKG_EXPECTED_PACKAGES=38`、`M4_TARGET_DPKG_INSTALLED_COUNT=38`、`M4_TARGET_DPKG_FAILURES=0`、`M4_TARGET_DPKG_OK`；`M4_INSTALL_ROOT_PARTUUID=34b967e9-e2c0-47cd-a6c5-5e80c42a0c12`；`M4_INSTALL_OK`；ACPI `Power down`（UEFI 下 QEMU 正常退出）。
- `m4-qemu-uefi-iso-install-target.log`：`BdsDxe: loading Boot0001 "UEFI Misc Device"`（目标盘 ESP）；目标 `/boot/grub/grub.cfg` 的 `M4_TARGET_GRUB_LINUX_START`/`M4_TARGET_GRUB_LINUX_OK`；`Linux version 6.8.0-163-generic`；`Kernel command line: ... root=PARTUUID=34b967e9-e2c0-47cd-a6c5-5e80c42a0c12 rw console=ttyS0 init=/sbin/m4-target-init m4.target.poweroff=1`；`M4_TARGET_BOOT_OK`；`M4_TARGET_SH_OK`；`M4_TARGET_SHELL_DONE`；`M4_TARGET_INIT_DONE`；`target=/dev/vda`（`/etc/m4-installed-by`）。当前 `m4-qemu-target.img` 即此次 UEFI ISO 安装的目标盘（另一次 `uefi-install`/`install-direct` 亦各自通过，见 result）。
- 已知非致命告警：`update-alternatives: error: alternative path /usr/share/man/man7/bash-builtins.7.gz doesn't exist`（W3 `bash` bootstrap 补丁残留；不影响 38/38 与 audit）；`/etc/m4-installed-by` 的 `installed_at=1970-01-01T…`（QEMU 无有效 RTC/未设时间；仅记录时间字段，不影响安装）。

> 说明：`install-direct` 的第二次**直核**启动仍用宿主 `vmlinux`（draft，`uname -r=6.8.12`）+ `root=PARTUUID=…` 载入已安装 root，因此只作快速安装/根盘冒烟；真正使用已安装磁盘 `/boot/vmlinuz-6.8.0-163-generic` 经 ESP/GRUB 启动的路径由 `uefi-install` 与 `uefi-iso-install`（`M4_TARGET_KERNEL=6.8.0-163-generic #163.1`）验证。最终 `m4-qemu-target.img` 为最后一次 `uefi-iso-install` 的 UEFI 安装盘（`root_uuid=d0528e7a…`、`PARTUUID=34b967e9…`）。

> 之前几轮调试（非最终产物）还包括：UEFI 首次 target boot 因 early config `Unknown command 'if'` 失败 → 改为 sequential search/configfile → 用重建的 `target-esp.img` 刷新目标 ESP 后通过（见 2.5）；`uefi-bootdisk` 首次因 QEMU fixture 把 squashfs 写到 68 MiB 而分区 2 在 65 MiB 开始，`find no squashfs on vda2` → 修正偏移后通过（`build-m4-iso.sh` 已用 `ROOT_START_SECTORS` 计算）。这些调试日志被最终运行覆盖，但值得作为实现注意事项保留。

### 5.3 龙芯试验机 QEMU 复跑（待 lead/QA 执行）

**本代理没有执行**（约束：不 SSH/不用龙芯主机）。已提供 `scripts/test/m4-live-qemu-host.sh`：

```bash
cd /data/dsh/ubuntu-loongarch64
# 语法检查已通过；实际运行由 lead/QA 在可 SSH 的会话执行
scripts/test/m4-live-qemu-host.sh squashfs iso-direct uefi-bootdisk uefi-iso \
  install-direct uefi-install uefi-iso-install
```

脚本行为：在本地 `data/processed/m4-live/` 打 tar 包（initrd、vmlinux/vmlinuz、default/auto/isoauto ISO 与 boot-disk、`QEMU_EFI.fd`、harness 脚本）→ `loongson-scp.sh` 上传到 `/home/m1-vm/m4-live/bundle.tar` → `loongson-ssh.sh` 在主机上用 `/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64` 运行 harness（远程日志/结果在 `/home/m1-vm/m4-live/logs`）→ 拉回 `reports/work/m4-live-host-logs.tar.gz` 和 `reports/work/m4-live-qemu-host.log`；全部 `M4_QEMU_*_OK` 时打印 `M4_LIVE_QEMU_HOST_OK`。主机没有 xorriso/mtools/edk2，**不重建 ISO**，只运行已上传产物和测试固件；目标盘在远程用 `truncate` 稀疏创建（2 GiB/模式）。若 lead 接受 m4-grub 的源构建固件，可在 bundle 中替换为 `data/processed/m4-grub/firmware-built/QEMU_EFI.fd`（sha `9984779e…`）并同步做一次复测。

**正式 M4c QEMU 验收建议命令**（主机上）：至少 `uefi-iso`（ISO 引导）和 `uefi-iso-install`（ISO 安装 + 重启）；其余模式为回归。通过后才算 M4b/M4c QEMU 门槛；不能以本机 x86 QEMU 结果替代（ADR 0005）。

---

## 6. 推荐的首个 QEMU-testable ISO 里程碑（B2-QEMU-1）

**里程碑定义（QEMU-only，无物理机要求）**：

1. 用 `scripts/bootstrap/build-m4-live-rootfs.sh` + `build-m4-iso.sh` 生成 `m4-live.iso` / `m4-live-isoauto.iso`（当前产物 SHA 见 5.1；同输入可复现）；
2. 在龙芯试验机 QEMU 9.1 TCG + 测试固件下：
   - `uefi-iso`：ISO（El Torito EFI，virtio-scsi scsi-cd）→ GRUB 2.12 → 打包内核 + initrd → overlay live → `M4_LIVE_BOOT_OK`；
   - `uefi-iso-install`：同一 ISO autoinstall 到 GPT 目标盘，38/38 dpkg、`dpkg --audit` clean、`M4_INSTALL_OK`；
   - 关机后仅接目标盘再次 UEFI 启动：目标 ESP GRUB → ext4 `/boot/grub/grub.cfg` → `root=PARTUUID` → `M4_TARGET_BOOT_OK`；
3. 全部标记通过并归档到 `reports/work/m4-qemu-*.log`/`*-result.txt` + `m4-live-host-logs.tar.gz`；明确声明：测试固件是 Debian EDK2 夹具（或 lead 批准的其他测试固件）、内嵌 debs 未签名、自定义 init、非物理安装。

**当前状态**：上述 1/2/3 已在本机 x86 QEMU 9.1 TCG 全部通过（第 5.2 节最终套件）；**只差龙芯试验机 QEMU 复跑（第 5.3 节）与固件接受决策**。因此本报告推荐 **B2-QEMU-1** 作为首个 QEMU-testable ISO 里程碑（不是最终 M4c“可安装 ISO”验收；M4c 正式门槛仍要求 M3 签名仓库、可复现流水线、目标 `grub-install`/systemd/initramfs-tools 以及物理/主机证据）。

**升级到正式可安装 ISO（M4c）的差距**（按建议顺序）：

1. **龙芯 QEMU 主机复跑**（第 5.3 节）并把日志归档为 QEMU 验收证据；
2. **固件决策**：接受 Debian EDK2 测试夹具或排期 Ubuntu-source EDK2 构建（无 Secure Boot/shim 首版）；
3. **M3 签名本地仓库**：替换内嵌 38 `.deb` 为项目签名仓库；目标通过 apt/gpgv（M2/M3 owner）；恢复 `bash-doc`/bootstrap 裁剪等（非致命告警清理）；
4. **目标 `grub-install` 集成**：使用 m4-grub `target-stage` 的 `grub-install --target=loongarch64-efi --efi-directory=... --removable --no-nvram` 替代预构建 ESP 的 `dd`；构建完整 `grub-common`/`grub2-common`/`grub-efi-loong64` 包及 `libefivar-dev`/freetype/fuse3/devmapper 等目标依赖；NVRAM/BootOrder 后续验证；
5. **目标系统正式化**：纳入 systemd/apt/initramfs-tools/kmod 目标包（M2）；目标 `/lib/modules` 做 `depmod`；把 `init=/sbin/m4-target-init` 换为目标 `/sbin/init`（或保留救援入口）；构建目标 `dosfstools`/`squashfs-tools`/可选 `mtools`；
6. **可复现流水线**：本机确定性已验证；在干净环境/CROSS 盒或构建农场重复（同 `SOURCE_DATE_EPOCH`/工具版本），将 ISO/`rootfs.squashfs`/ESP/initrd SHA 纳入 `reports/work/` 与发布记录；
7. **物理安装/硬件**：按用户 17:02 暂不要求；后续单独排期（UEFI 固件/Secure Boot、磁盘控制器/网卡、BMC/串口等）。

---

## 7. 阻塞/风险/决策清单

| 级别 | 项 | 状态/影响 | 建议 |
|---|---|---|---|
| 验收阻塞 | 龙芯试验机 QEMU 尚未复跑 | 本机 x86 QEMU 通过仅为构建冒烟（ADR 0005）；脚本已提供但本代理禁止 SSH | lead/QA 执行 `scripts/test/m4-live-qemu-host.sh`，归档日志；接受后 B2-QEMU-1 成立 |
| 决策 | EDK2 测试夹具来源 | Debian `qemu-efi-loongarch64` 只作 QEMU 测试、不进目标仓库；m4-grub 已有 Debian edk2 源构建 | lead 明确接受测试夹具，或排期 Ubuntu Noble 源 EDK2 构建 |
| 高风险（正式 M4c） | 内嵌 debs 未签名、非仓库安装 | 本原型不能称“正式可安装 ISO”；W2/W3 bootstrap 偏差（`-d`、libc6 缺 libgcc-s1 Depends、bash-doc 告警） | 等 M3 签名仓库与 M2 apt/gpgv 完成；安装器改用 apt/仓库；保留紧急 dpkg 路径 |
| 中 | 目标无 systemd / initramfs-tools / kmod | 仅自定义 `m4-target-init`；目标无 initrd（ext4/virtio_blk 内建）；真实存储/网络驱动未覆盖 | M2 完成后替换；构建 kmod/initramfs-tools 并生成目标 initrd |
| 中 | 预构建 ESP / 未用目标 `grub-install` | 目标 ESP 是 host 生成的 FAT 镜像；NVRAM/BootOrder 未验证；m4-grub 目标 grub-install 已可用但无 efivar | 集成 target-stage grub-install（`--removable --no-nvram` 先行）；NVRAM 需完整 grub 包与 efivar |
| 中 | 内核版本/产物不一致 | 直核用 draft `vmlinux`（uname 6.8.12）；UEFI/目标用打包 `vmlinuz`（6.8.0-163-generic）；均为 W3/内核既有偏差 | 统一到打包内核；直核测试若可加载 PE 或保留 ELF 说明；记录到 M2/内核 owner |
| 低 | ISO `efi.img` 16 MiB / ESP 64 MiB | 仅 QEMU 里程碑够用；实体盘/工具链可能期望更大 ESP（512 MiB 等）与更完整的 GRUB 模块集 | 后续在 M4a 正式打包时调整大小/模块清单；当前不影响 QEMU 验证 |
| 低 | 无 Secure Boot / shim | 首版明确不做；loong64 无 shim-signed | 保持不承诺；物理验收前另议 |
| 低 | casper/cloud-init/netplan 缺位 | 自定义 init 替代；如后续要求官方 live 体验需另立任务 | 保持 B2 自定义；有需求再排期 |
| 低 | 目标日志非致命告警/时间戳 | `bash-builtins.7.gz` 替代项告警；QEMU RTC 无效导致 `installed_at=1970…` | 属 W3 bash 偏差/测试环境影响，记录不阻塞；M2 清理 |

---

## 8. 下一步命令（建议）

```bash
# 1) 本机快速回归（使用当前最终产物；无需重建）
cd /data/dsh/ubuntu-loongarch64
M4_TIMEOUT_UEFI=300 scripts/test/m4-qemu-live.sh --mode uefi-iso
M4_SUFFIX=-isoauto M4_TIMEOUT_INSTALL=700 M4_TIMEOUT_TARGET=300 \
  scripts/test/m4-qemu-live.sh --mode uefi-iso-install
# （完整 7 模式见 reports/work/m4-qemu-final-suite.log 的构造命令）

# 2) 龙芯试验机 QEMU 复跑（仅 lead/QA；本代理未执行）
scripts/test/m4-live-qemu-host.sh uefi-iso uefi-iso-install

# 3) 可选：用 m4-grub 源构建固件复测（不改 ISO；仅 QEMU 测试夹具替换）
M4_QEMU_FW=$PWD/data/processed/m4-grub/firmware-built/QEMU_EFI.fd \
  M4_SUFFIX=-isoauto scripts/test/m4-qemu-live.sh --mode uefi-iso-install
```

后续构建队列（由 lead 分派/确认，不与 M2/M3/M4a 已有 owner 重复；我未取源码/未构建）：

```bash
# 目标/安装器增强（候选顺序）
python3 scripts/bootstrap/fetch-w3-sources.py dosfstools:4.2-1.1build1 mtools:4.0.43-1build1 \
  kmod:31+20240202-2ubuntu7 initramfs-tools:0.142ubuntu25.5 busybox:1:1.36.1-6ubuntu3.1
# （以上版本/包名以本地 Noble 索引为准；先 fetch 再以 W3_JOBS=2 build-w3-simple.sh 构建；
#   注意读取 docs/work/m2-* 与 M4a owner 的进度，避免重复/重并发）
# 可选 casper/cloud-init/netplan.io 仅在决定保留官方 live 体验时排期
# M4a 集成：m4-grub target-stage grub-install（--removable --no-nvram），完整 grub 包依赖另列
```

> 说明：`scripts/bootstrap/fetch-w3-sources.py` 的实际参数/版本需按 `data/raw/ubuntu` 索引确认；未实际执行上述 fetch/build。M3 签名仓库/apt/gpgv/gcc-14 等见 `reports/work/m2-apt-dependency-report.md`、`m2-shared-deps-report.md`。

---

## 9. 证据/文件索引

- 最终产物哈希：`reports/work/m4-final-artifacts.sha256`；构建环境/版本：`data/processed/m4-live/m4-live.env`、`m4-iso.env`、`m4-iso-auto.env`、`m4-iso-isoauto.env`。
- 最终 7 模式套件日志：`reports/work/m4-qemu-final-suite.log`；逐模式结果 `reports/work/m4-qemu-{squashfs,iso-direct,install-direct,uefi-bootdisk,uefi-iso,uefi-install,uefi-iso-install}-result.txt`；对应 `m4-qemu-<mode>-*.log`（完整 QEMU 串口/GRUB/内核/安装输出）及 `.meta`。
- 构建日志：`reports/work/m4-live-rootfs.log`、`m4-live-iso.log`、`m4-grub-efi.log`（`m4-grub-efi.log` 名称虽以 m4-grub 开头，实际是本报告 `build-m4-grub-efi.sh` 的构建日志；该文件已被 lead 纳入提交，最近一次为 final 构建。m4-grub 自己的报告/日志是 `m4-grub-report.md`、`m4-grub-remaining-report.md` 等，勿混淆）。
- 工具/固件下载与 SHA：`reports/work/m4-tools-fetch.log`；EDK2 probe：`reports/work/m4-edk2-probe.log`。
- m4-grub 提供的 GRUB/固件/目标 grub-install 细节：`reports/work/m4-grub-report.md`、`reports/work/m4-grub-remaining-report.md`（不重复/不修改）。
- 共享 W3/M2 依据：`docs/work/w3-rootfs.md`、`reports/work/m2-shared-deps-report.md`、`reports/work/m2-apt-dependency-report.md`、`docs/work/installer.md`。

---

## 10. 最终套件结果汇总

最终套件（本机 x86 构建宿主，QEMU 9.1.0 TCG，2026-12-27 18:12–18:21 +08）运行：

```bash
run_mode() { mode="$1"; shift; echo "######## mode=$mode"; "$@" scripts/test/m4-qemu-live.sh --mode "$mode"; echo "SUITE_RC mode=$mode rc=$?"; }
run_mode squashfs env M4_TIMEOUT_LIVE=300 M4_TIMEOUT_UEFI=300
run_mode iso-direct env M4_TIMEOUT_LIVE=300 M4_TIMEOUT_UEFI=300
run_mode uefi-bootdisk env M4_TIMEOUT_UEFI=300
run_mode uefi-iso env M4_TIMEOUT_UEFI=300
run_mode install-direct env M4_TIMEOUT_INSTALL=700 M4_TIMEOUT_TARGET=300
run_mode uefi-install env M4_SUFFIX=-auto M4_TIMEOUT_INSTALL=700 M4_TIMEOUT_TARGET=300
run_mode uefi-iso-install env M4_SUFFIX=-isoauto M4_TIMEOUT_INSTALL=700 M4_TIMEOUT_TARGET=300
```

结果：`M4_QEMU_squashfs_OK`、`M4_QEMU_iso-direct_OK`、`M4_QEMU_uefi-bootdisk_OK`、`M4_QEMU_uefi-iso_OK`、`M4_QEMU_install-direct_OK`、`M4_QEMU_uefi-install_OK`、`M4_QEMU_uefi-iso-install_OK`，**`M4_FINAL_SUITE_ALL_OK`**，套件退出码 0；逐模式用时见 5.2 表。完整 log：`reports/work/m4-qemu-final-suite.log`。每个 result 的 `M4_QEMU_ARTIFACT` 行与第 5.1 节最终产物 SHA 一致（例如 `m4-qemu-uefi-iso-install-result.txt` 记录 iso `9fc9a49e…`、squashfs `f10b6819…`、initrd `3a5f47ca…`、固件 `572759ad…`）。

说明：本机 QEMU 通过按 ADR 0005 仅为构建宿主 QEMU 冒烟；**龙芯试验机 QEMU 的正式复跑仍未执行**（本代理禁止 SSH/使用试验机；见 5.3 的 `m4-live-qemu-host.sh`）。B2-QEMU-1 里程碑的成立条件 = 本套件结果 + 龙芯 QEMU 复跑通过 + lead 对 EDK2 测试固件的接受/替代。M4c 正式验收还需第 6 节升级项。

最终自检：

- `sha256sum -c reports/work/m4-final-artifacts.sha256`（从仓库根运行；最终产物确定性哈希）；
- `bash -n` 对新脚本全部通过；
- 未修改 `README.md`/`docs/`/`target-sysroot`/`target-shlibs`/共享 rootfs 脚本；未 git commit；未安装宿主包；未 SSH/使用龙芯主机。
