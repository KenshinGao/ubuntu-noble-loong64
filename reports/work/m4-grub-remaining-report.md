# M4a 后续报告：EDK2 固件源码构建、目标架构 grub-install/ESP 验证与剩余依赖

> 负责人：`m4-grub`（向 `lead`）
> 日期：2026-12-27（Asia/Shanghai）
> 范围：本地 x86 构建宿主；未 SSH/使用龙芯主机，未使用 kexec/BMC，未安装宿主包，
> 未修改共享 `target-sysroot`/`target-shlibs.local`，未做 git 提交，未修改 README/docs。
> 本报告是 [m4-grub-report.md](m4-grub-report.md) 的续篇；所有新产物在
> `data/processed/m4-grub/`（git 忽略）与 `reports/work/`。
>
> 更新（2026-12-27 18:24）：并入 m4-live 的 ISO/virtio-scsi 与当前集成状态
> FYI（见 0.6、3.3、第 5 节）；本 agent 未重新执行其 ISO 流程。

## 0. 结论摘要

1. **EDK2 LoongArchVirt 固件已从源码构建成功并可启动。** 来源为 Debian
   `edk2 2025.02-8+deb13u1` 源码包（orig tar + Debian 补丁，共 14 个 series
   条目由 `dpkg-source` 应用；上游 2025.02 系列），在本地用 Ubuntu Noble 的
   `acpica-tools 20230628-1`（工作区解包 `iasl`）和 LoongArch GCC 13 交叉编译。
   产物 `firmware-built/QEMU_EFI.fd`（16 MiB，SHA256 `9984779e…`）、
   `QEMU_VARS.fd`（`adbfcb31…`）与 `Shell.efi`（`d4e04518…`）。
   用该源码固件 + 已由目标 `grub-install` 安装的磁盘实际 QEMU 9.1 TCG/UEFI
   启动通过（`M4_GRUB_QEMU_OK`，GRUB 2.12 → vmlinuz.efi/LoadFile2 initrd →
   W3 全部标记）。不再只能用 Debian 预编译的 test-only `QEMU_EFI.fd`。
2. **目标架构 GRUB 工具链已交叉构建并验证 `grub-install` 行为。** 由于目标
   sysroot 缺少完整 Build-Depends，本次用**功能裁剪但真实的 Ubuntu Noble
   2.12 + 项目补丁源码**（`--host=loongarch64-linux-gnu`）构建了 LoongArch
   `grub-install`（2,079,384 B）、`grub-mkimage`、`grub-probe` 及 220 个
   `loongarch64-efi` 模块；在 QEMU 内（GPT + 64 MiB FAT32 ESP）运行：
   ```text
   grub-install --target=loongarch64-efi --efi-directory=/mnt/esp \
     --boot-directory=/mnt/esp/boot --bootloader-id=ubuntu \
     --removable --no-nvram --directory=/usr/lib/grub/loongarch64-efi
   ```
   返回 0，写入 `/EFI/BOOT/BOOTLOONGARCH64.EFI`（172,032 B）及
   `/boot/grub/{grubenv,fonts,locale,loongarch64-efi,...}`；随后从该 GPT ESP
   用 UEFI 固件启动 GRUB → W3 initramfs **通过**（源码构造固件与 Debian
   测试固件均验证）。这验证了 `grub-install.c` 的 loongarch64 `efi_suffix`
   修复与 `--removable`/`--no-nvram` 路径。
3. **未完成（明确）**：`libefivar-dev`/`libefiboot-dev` 缺失使该目标
   `grub-install` 未编译 `HAVE_EFIVAR`，所以**非 removable/NVRAM BootOrder
   写入未验证**（`--removable --no-nvram` 已通过）；目标完整 dpkg 包
   `grub-common`/`grub2-common`/`grub-efi-loong64` 仍未产出（缺 target
   Build-Depends，见第 2.5 节）；已有的是目标工具 install 树
   `target-stage/` 和上一报告的 `grub-efi-loong64-bin/-dbg` 本地原型。
4. **QEMU 变量存储 wiring 已验证**：用 `-drive if=pflash,unit=0`（代码）+
   `unit=1`（`QEMU_VARS.fd` 副本）可启动并让固件改写变量文件；这为后续
   NVRAM/BootOrder 测试提供了 QEMU 命令基础，但“grub-install 写 BootOrder +
   重启持久化”仍需 libefivar 目标构建后测试。
5. m4-live 的 QEMU-only grub-install/NVRAM/ESP 集成测试见第 3 节；可直接复用
   本报告的 `install-test/disk.img`、`install-test/initramfs.cpio.gz`、
   `build-target/`、`target-stage/` 与既有 `scripts/test/qemu-m4-grub-uefi.sh`。
6. **m4-live 交叉验证 FYI（本 agent 未执行；18:24 收到）**：m4-live 已验证
   QEMU LoongArch `virt` 可通过 **virtio-scsi + scsi-cd** 从 ISO 启动
   EDK2/GRUB（命令见 3.3），并在本地 QEMU 9.1 TCG 完成 ISO 安装到
   `/dev/vda` GPT（38/38 dpkg）→ 目标磁盘仅从已安装 ESP 的 GRUB UEFI 启动
   （`M4_TARGET_BOOT_OK`）。他们仍使用 Debian EDK2 测试夹具
   `QEMU_EFI.fd`（`572759ad…`）与预构建 64 MiB `target-esp.img`；**尚未**
   集成本报告的目标 `grub-install`/`target-stage`，也尚未采用源码构建固件
   （`9984779e…`，记录为 documented alternative）。他们确认未修改本 agent
   的文件，仍消费 `build-effi/grub-core` + 宿主 `grub-mkimage`；详见其
   `reports/work/m4-live-report.md` 与 `reports/work/m4-qemu-uefi-iso-install-*`。

## 1. EDK2 LoongArchVirt 固件源码构建

### 1.1 源码、版本、哈希

| 文件 | 版本/说明 | SHA256 |
|---|---|---|
| `edk2_2025.02.orig.tar.xz`（29,646,336 B） | Debian edk2 源码包 2025.02；上游 EDK2 2025.02（`edk2-stable202502` 系列） | `b63b6053d6d89c74d9291f9e96fde1584be99e6fb9c169ba9511505129d6b049` |
| `edk2_2025.02-8+deb13u1.debian.tar.xz`（53,652 B） | Debian 打包 + 14 个 series 补丁（CVE/安全/构建修正）；由 `dpkg-source -x` 自动应用 | `e2a7f6fc58640818416a028d6d5e9dfc255697a7cdc60c14566c236df6bd9b08` |
| `edk2_2025.02-8+deb13u1.dsc` | Debian source control | `9e2115e7d75a3930b082216ef3378cca040fde049c86f4547e8ed6da1515ffee` |
| `acpica-tools_20230628-1_amd64.deb`（919,728 B，工作区解包） | Ubuntu Noble `iasl 20230628`；仅作为构建工具，未安装宿主 | `1282c3e0f5f3e53759350e98e68b96bf31d1f381aaf1e0abdbd750f7a131841c` |

原始下载件在 `data/processed/m4-grub/firmware-src/downloads/`，解包树
`firmware-src/edk2-2025.02/`（1.7 GiB）。无 git commit 可取（来自 Debian
orig tarball）；以来源包版本 + tar/dsc/debian tar SHA256 作为可复现标识。

### 1.2 构建环境、工作区级 workaround

宿主缺失且**未安装**：`iasl`、`nasm`、`python3-pexpect`、`xorriso`。实际只用了
工作区解包的 `iasl`；LoongArch 构建不需要 `nasm`，BaseTools 用已有 `make`/
`python3`/`gcc` 构建（`ARCH=X64`）。

沙箱中 `/dev/shm` 不可写（`touch /dev/shm/x` EACCES），EDK2 `build.py` 的
`multiprocessing.Queue/Lock/Event` 创建信号量失败。为不修改宿主、继续完成
有来源的源码构建，使用了仅影响 EDK2 **构建编排程序**（不改固件 C 源码）的
两处工作区 workaround，记录为：

- `firmware-src/pytools/sitecustomize.py`（SHA256
  `4163d77aa7ca99f9196db0372ca2cf6a16285e81cbd0446596735578c1da6115`）：
  当 `EDK2_THREAD_SHIM=1` 时，把 `multiprocessing` 的 Queue/Lock/Event/Process
  替换为线程版，避免 `/dev/shm` 信号量。
- `firmware-src/patches/edk2-buildtools-thread-shim.patch`（SHA256
  `1fd76e039f83e0ce12cfa8e26d8d66f857f2f2fde34934ef8ae0e7bf8d0ddc2f`）：
  对 `BaseTools/Source/Python/AutoGen/AutoGenWorker.py` 的两处线程模式修正：
  线程模式下不替换共享 `os.environ._data`；不把父进程的真实
  `GlobalData.gFdfParser` 覆盖成 DataPipe 的布尔存在标记（否则 GenFds
  报 `'bool' object has no attribute 'CycleReferenceCheck'`）。
- 还创建了 `firmware-src/tools/cross-bin/loongarch64-linux-gnu-{gcc,g++,cpp,gcc-ar,gcc-nm,gcc-ranlib}`
  符号链接（指向宿主 `/usr/bin/*-13`），因为 EDK2 GCC5 需要 `gcc-ar` 等
  无版本命令（原 `reports/work/toolchain-cross-bin` 没有这些别名）。
- `BaseTools` 预构建一次：`make -C BaseTools ARCH=X64 -j4`（rc=0）；
  `iasl` 位于 `firmware-src/tools/iasl/usr/bin/`，直接进入本次构建 PATH。

### 1.3 构建命令与产物

脚本 `firmware-src/build-firmware.sh`（SHA256
`a026f88d58bd84332c011cc155d339237c7af8e5e59679e094cfd62ded74b80c`）：
```bash
cd data/processed/m4-grub/firmware-src
JOBS=4 bash build-firmware.sh
# 关键命令（脚本内）：
# python3 BaseTools/Source/Python/build/build.py \
#   -a LOONGARCH64 -t GCC5 \
#   -p OvmfPkg/LoongArchVirt/LoongArchVirtQemu.dsc -n 4 -b RELEASE \
#   -DCC_MEASUREMENT_ENABLE=TRUE -DNETWORK_HTTP_BOOT_ENABLE=TRUE \
#   -DNETWORK_IP6_ENABLE=TRUE -DNETWORK_TLS_ENABLE \
#   --pcd 'PcdFirmwareVendor=LNoble Loong64 project EDK II build\0' \
#   --pcd 'PcdFirmwareVersionString=Ledk2-stable202502+debian2025.02-8+deb13u1\0' \
#   --pcd 'PcdFirmwareReleaseDateString=L12/27/2026\0'
```
`edksetup.sh` 需要 `PYTHON_COMMAND=python3`（脚本在 `set -u` 下先前的
`WORKSPACE`/`PYTHON_COMMAND` 未定义失败已修正为 `set -eo pipefail`），并直接
调用 `build.py`（若用 `BaseTools/BinWrappers/PosixLike/build` 包装器，它会
把 EDK2 的 Darwin-only `sitecustomize.py` 置于 PYTHONPATH 前面）。

构建结果（未截断的 FV 产物；按 Debian 做法截断到 16 MiB 供 QEMU flash 使用）：

| 产物 | 截断前 | 最终（`firmware-built/`） | SHA256 |
|---|---:|---:|---|
| `QEMU_EFI.fd` | 4,194,304 B | 16,777,216 B | `9984779e662c2009f2740ed2e85f586e4c6ac6de7dea63986a09e74c76af2443` |
| `QEMU_VARS.fd` | 786,432 B | 16,777,216 B | `adbfcb31d6470ef090220baeb53559e26323b6cfb5e7614f879e89608a3ed748` |
| `Shell.efi` | 1,015,808 B | — | `d4e0451859d276437b410aa296abc1db6a571f8dc68533c6683b89b4d0cdd022` |

完整构建日志：`reports/work/m4-grub-edk2-build.log`（最终 `- Done -`，包含
PCD 解析、模块编译、FV 生成；该日志为最终增量成功运行 00:01:24；此前完整
编译 4 分 40 秒时已到达 GenFds 阶段，失败原因即为上述线程模式
`gFdfParser` 覆盖，修正后增量完成）。

**与 Debian 官方 `qemu-efi-loongarch64 2025.02-8+deb13u1` 的二进制比较**：
Debian 包内 `QEMU_EFI.fd` SHA256 为
`572759adf3285d5c9583ea294dd78786bbaca0a2347d56d08e5a028954fee2cd`
（测试夹具，16 MiB）。本次源码构建产物不同，原因是 PCD
`PcdFirmwareVendor`（明确写为项目构建而非 `lsb_release` 的 “Ubuntu
distribution…”）、`PcdFirmwareVersionString`、`PcdFirmwareReleaseDateString`
不同，以及构建环境/日期；不是对 Debian 二进制重打包。两者均可启动。

### 1.4 源码固件 QEMU 验证结果

1. **源码固件 + grub-install 安装的 GPT ESP 磁盘**（`install-test/disk.img`，
   见第 2.3 节）：
   ```bash
   FIRMWARE=$PWD/data/processed/m4-grub/firmware-built/QEMU_EFI.fd \
   ESP=$PWD/data/processed/m4-grub/install-test/disk.img \
   LOG=$PWD/reports/work/m4-grub-qemu-uefi-srcfw-installed-disk.log \
   ./scripts/test/qemu-m4-grub-uefi.sh
   ```
   结果：`script_rc=0`、`qemu_rc=0`、`M4_GRUB_QEMU_OK`；全部
   `M4_GRUB_*`/`W3_*` 标记 `FOUND=yes`，`GNU GRUB  version 2.12` 与
   `EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID device path`
   出现。日志：[m4-grub-qemu-uefi-srcfw-installed-disk.log](m4-grub-qemu-uefi-srcfw-installed-disk.log)。
2. **QEMU pflash 代码 + 变量存储**（源码固件 + `QEMU_VARS.fd` 副本，
   同时启动已安装磁盘）：
   ```bash
   cp firmware-built/QEMU_VARS.fd install-test/vars.fd
   QEMU -machine virt -cpu la464 -m 2G -smp 1 \
     -drive if=pflash,format=raw,unit=0,readonly=on,file=firmware-built/QEMU_EFI.fd \
     -drive if=pflash,format=raw,unit=1,file=install-test/vars.fd \
     -drive if=none,id=hd0,file=install-test/disk.img,format=raw \
     -device virtio-blk-pci,drive=hd0 -nographic -no-reboot -nic none
   ```
   通过：Pflash0/Pflash1 可直接替代 `-bios`；`install-test/vars.fd` 启动前
   SHA256 `adbfcb31…`、启动后被固件改写为 `0b0ff28435819b69429f77088c27788691bc4ee523e00e4467a7fc9222d55eb8`，
   说明 QEMU 变量存储可写。日志：
   [m4-grub-qemu-uefi-pflash-vars.log](m4-grub-qemu-uefi-pflash-vars.log)。
   **未验证**：`grub-install` 无 `--removable` 时向该变量存储写
   `BootOrder`/`Boot000x` 并重启生效（需 `libefivar`，见 2.4）。

> 该固件的源码、补丁应用、构建命令、PCD 与产物哈希全部在本次记录中；
> 是否在最终 ISO 中使用 Debian 2025.02 源码构建的固件（而非本报告早先的
> Debian 二进制测试夹具）由 lead/用户确认；它仍不是 Ubuntu 官方 edk2 包，
> 且 Secure Boot 不在首版范围。

## 2. 目标架构 GRUB 工具与 grub-install 验证

### 2.1 共享目标 sysroot 依赖审计（只读）

共享 sysroot `data/processed/w3-build/target-sysroot`（未修改）探测：

| 目标开发文件/pc | 状态 |
|---|---|
| `usr/include/efivar/efivar.h`、`efiboot.h`、pkgconfig `efivar`/`efiboot` | **缺** |
| `usr/include/freetype2/ft2build.h`、pkgconfig `freetype2` | **缺** |
| `usr/include/fuse3/fuse.h`、pkgconfig `fuse3` | **缺** |
| `usr/include/libdevmapper.h`、pkgconfig `devmapper` | **缺** |
| `usr/include/popt.h` | **缺**（efivar 构建的常见传递依赖） |
| pkgconfig `liblzma`、`lzma.h`、`liblzma.so*` | **有**（W3 xz-utils 产物） |

根因：M2/M3 尚未构建/加入这些目标库；本报告没有修改共享 sysroot/
`target-shlibs.local`。

### 2.2 目标工具构建（真实 Ubuntu 源码；功能裁剪，非最终包）

在 `build-target/` 从 `grub-2.12`（已应用 Ubuntu 2.12-1ubuntu7.3 全部 187 个
quilt 补丁）交叉配置：
```bash
export PATH=$REPO/reports/work/toolchain-cross-bin:$PATH
S=$REPO/data/processed/w3-build/target-sysroot
export CC=loongarch64-linux-gnu-gcc \
  CPPFLAGS="-I$S/usr/include -I$S/usr/include/loongarch64-linux-gnu" \
  LDFLAGS="-L$S/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$S/usr/lib/loongarch64-linux-gnu" \
  PKG_CONFIG_LIBDIR="$S/usr/lib/loongarch64-linux-gnu/pkgconfig" PKG_CONFIG_PATH=
../grub-2.12/configure --build=x86_64-linux-gnu \
  --host=loongarch64-linux-gnu --target=loongarch64-linux-gnu \
  --with-platform=efi --prefix=/usr --bindir=/usr/bin --sbindir=/usr/sbin \
  --libdir=/usr/lib --libexecdir=/usr/lib --disable-werror --disable-efiemu \
  --disable-grub-mount --disable-device-mapper --disable-grub-themes \
  --disable-grub-mkfont
make -j4
make install DESTDIR=$REPO/data/processed/m4-grub/target-stage
```
configure 摘要：`Platform: loongarch64-efi`；`With devmapper support: No`、
`grub-mkfont: No (explicitly disabled)`、`grub-mount: No`、
`starfield theme: No`、`With liblzma: Yes`、`checking for efivar efiboot... no`。
这是**功能裁剪的本地验证构建**：不是最终 Ubuntu 包配置；未启用
`grub-mkfont`/`grub-mount`/device-mapper/efivar/Ubuntu recovery/主题。

产物（`CC/TARGET_CC=loongarch64-linux-gnu-gcc`、`BUILD_CC=gcc`）：

| 文件 | 大小 | 说明 |
|---|---:|---|
| `build-target/grub-install` | 2,079,384 B | LoongArch ELF，动态链接 `liblzma.so.5`、`libc.so.6` |
| `build-target/grub-mkimage` | 371,912 B | LoongArch ELF，`liblzma.so.5`、`libc.so.6` |
| `build-target/grub-probe` | 1,685,240 B | LoongArch ELF，`libc.so.6` |
| `build-target/grub-core/*.mod` | 220 个 | LoongArch relocatable |
| `target-stage/` | 57 MiB | `make install` 的 `/usr/{bin,sbin,lib/grub/loongarch64-efi,share/grub}` 树；含 220 `.mod`、`modinfo.sh`、`kernel.img`、`*.lst` |

日志：`reports/work/m4-grub-target-configure.log`、
`m4-grub-target-build.log`、`m4-grub-target-install.log`。
运行环境 `runroot/` 仅用指向共享 sysroot 的符号链接（`lib`/`lib64`/`usr`/
`etc`），用于 `qemu-user`；不改共享 sysroot。

### 2.3 QEMU 内 grub-install / ESP 实际验证

为绕开宿主无 loop/无法挂载 FAT 的限制（宿主以 ext4 目录作 `--efi-directory`
时 `grub-install` 正确报 `... doesn't look like an EFI partition`），在 QEMU
内用真实 vfat ESP 测试：

1. 建立 96 MiB GPT 磁盘 `install-test/disk.img`：单分区 ESP 起点 2048 扇区
   （1 MiB）、64 MiB、类型 `C12A7328-F81F-11D2-BA4B-00A0C93EC93B`；用
   `mkfs.vfat -F 32` 生成 FAT32 后用 `dd` 写入。
2. 测试 rootfs = `rootfs-w3-boot` 的副本 + `target-stage` 的 LoongArch
   GRUB 工具/模块 + 内核的 `fat.ko`/`vfat.ko` + 静态测试 init
   `install-test/m4-grub-install-init`（C 源 `m4-grub-install-init.c`，约
   606,368 B；`finit_module` 加载 fat/vfat、`mount -t vfat -o
   iocharset=utf8 /dev/vda1 /mnt/esp`）。
3. QEMU 9.1.0 直接内核启动（`vmlinux` ELF、`-initrd
   initramfs.cpio.gz`、`-drive ... virtio-blk-pci`）运行 init；随后将
   `artifacts/grub.cfg`（复制到 ESP 的 `/boot/grub/grub.cfg`）与
   `vmlinuz.efi`、`w3-initramfs.cpio.gz`（复制到 ESP 根）加入，再用 UEFI
   固件启动该磁盘。

实测日志与结果：
- `reports/work/m4-grub-grub-install-qemu.log`（QEMU 直接内核启动；verbose）：
  `M4_GI_START`、`M4_GI_VDA1=yes`、`M4_GI_INSMOD /fat.ko rc=0`、
  `M4_GI_INSMOD /vfat.ko rc=0`、`M4_GI_MOUNT_RC=0 errno=ok`、3 个
  `M4_GI_CMD_RC=0`、`M4_GI_DONE`。`grub-install` 输出确认：
  `copying '/mnt/esp/boot/grub/loongarch64-efi/core.efi' ->
  '/mnt/esp/EFI/BOOT/BOOTLOONGARCH64.EFI'`。
- 用 mtools 检查 `install-test/disk.img@@1048576`：`/EFI/BOOT/BOOTLOONGARCH64.EFI`
  172,032 B；`/boot/grub/{grubenv (1024 B), fonts, locale, loongarch64-efi/}`；
  `--removable` 模式没有 `/EFI/ubuntu/` 目录。
- 该磁盘的 UEFI 启动日志：
  - Debian 测试固件：`reports/work/m4-grub-grub-install-boot.log`
    （`BdsDxe ... UEFI Misc Device`、`GNU GRUB  version 2.12`、全部
    `M4_GRUB_*`、`EFI stub ... LoadFile2`、`W3_INIT_DONE`）。
  - 源码构建固件：`reports/work/m4-grub-qemu-uefi-srcfw-installed-disk.log`
    （`M4_GRUB_QEMU_OK`，见 1.4）。

### 2.4 NVRAM / EFI 变量当前限制

- 本次目标 configure 输出 `checking for efivar efiboot... no`；源码中
  `grub_install_register_efi()` 在未定义 `HAVE_EFIVAR` 时直接报
  `GRUB was not built with efivar support; cannot register EFI boot entry`。
  因此本次只验证了 `--removable --no-nvram`（跳过注册）路径；**未验证**
  非 removable 安装/NVRAM BootOrder 写入。
- QEMU pflash 变量存储本身已验证可写（1.4）；待 libefivar 目标构建后，才能
  验证 `grub-install` 写 BootOrder 并在重启后持久化。

### 2.5 完整目标 dpkg 包状态与构建计划

**未产出** `grub-common`、`grub2-common`、`grub-efi-loong64` 的完整最终
dpkg 包；原因是目标 Build-Depends 缺失，且 Ubuntu `debian/rules` 的完整
流程会要求这些特性（`--enable-grub-mkfont` 等）。已有本地原型：
`deb/grub-efi-loong64-bin_2.12-1ubuntu7.3_loong64.deb`、
`...-dbg...deb`（上一报告）；`target-stage/` 是目标工具安装树，非 `.deb`。

目标依赖缺口（Ubuntu Noble 版本参考）：

| 目标包（需为 loong64 构建） | 版本参考 | 用途 |
|---|---|---|
| `libefivar-dev` + `libefivar1t64`（source `efivar`） | `38-3.1build1` | `HAVE_EFIVAR`/NVRAM、`grub-install` |
| `libefiboot-dev` + `libefiboot1t64`（source `efivar`） | 同上 | EFI 设备路径/NVRAM |
| `libfreetype-dev` + `libfreetype6`（source `freetype`） | `2.13.2+dfsg-1ubuntu0.2` | `grub-mkfont`/主题 |
| `libfuse3-dev` + `libfuse3-3`（source `fuse3`） | `3.14.0-5build1` | `grub-mount` |
| `libdevmapper-dev` + `libdevmapper1.02.1`（source `lvm2`） | `2:1.02.185-3ubuntu3` | device-mapper |
| `liblzma-dev` + `liblzma5`（source `xz-utils`） | 已在 W3/共享 sysroot | 已有 |
| `libpopt-dev` 等 efivar 传递 Build-Depends | 由 efivar 源包决定 | 构建 efivar 时需要 |

完整打包所需（除上述 target 包外，宿主工具）：`liblzo2-dev`（Ubuntu
`debian/rules` 的 `/usr/share/lzo/minilzo` 复制；工作区目前用上游自带
minilzo 绕过）、`xfonts-unifont`（Ubuntu 规则生成 `unicode.pf2`）、
`xorriso`（只与 ISO/`grub-mkrescue` 相关，不由本报告需要）、以及
`qemu-user` binfmt 执行构建期的目标 `grub-mkimage`/`grub-mkfont`（当前宿主
已注册 `qemu-loongarch64` binfmt；需设置 `QEMU_LD_PREFIX` 指向包含目标
sysroot loader/库的 `runroot`）。

建议构建顺序：
1. 由 M2/M3 或独立任务从 Ubuntu Noble 源码构建上述 target 库/头；
   在参考当前 sysroot 的副本/新增 sysroot 中提供（由 sysroot owner 执行，
   本 agent 不写共享 sysroot）。
2. 用 Ubuntu `debian/rules` 在 loong64（原生或 qemu-user chroot）构建
   `grub-common`、`grub2-common`、`grub-efi-loong64`、`grub-efi-loong64-bin`、
   `grub-efi-loong64-dbg`；或按本 agent 的交叉环境加 `--host`、`CC`、
   目标 sysroot flags 并加补丁（规则跨构建支持、minilzo/unifont 路径）。
   `build-efi-images` 会调用目标 `grub-mkimage`，务必确认 binfmt/QEMU_LD_PREFIX。
3. 验证 `dpkg -i`/apt 安装到 loong64 rootfs；运行完整
   `grub-install`（含 `--no-nvram` 与无 `--no-nvram`）与 `efibootmgr`/UEFI
   Shell 的 BootOrder 持久化。

## 3. 给 m4-live 的 QEMU-only grub-install/NVRAM/ESP 集成测试

### 3.1 已验证、可立即复用的输入

| 路径 | 说明 |
|---|---|
| `data/processed/m4-grub/install-test/disk.img` | 96 MiB GPT，64 MiB FAT32 ESP；已由目标 `grub-install` 安装（含 `/EFI/BOOT/BOOTLOONGARCH64.EFI`，以及放进 ESP 的 `/boot/grub/grub.cfg`、`/vmlinuz.efi`、`/initramfs.cpio.gz`）；SHA256 `e51343f9…` |
| `data/processed/m4-grub/install-test/initramfs.cpio.gz` | 可在 QEMU 直接内核启动中执行目标 `grub-install` 的测试 initramfs（非最终 live rootfs；含 `rootfs-w3-boot`、`target-stage`、fat/vfat 模块、静态 init） |
| `data/processed/m4-grub/install-test/m4-grub-install-init.c` / `m4-grub-install-init` | 静态测试 init：挂载 devtmpfs/vfat ESP、运行 `grub-install`、打印 `M4_GI_*`；可直接改造为 m4-live 的测试 hook |
| `data/processed/m4-grub/build-target/`、`target-stage/` | LoongArch GRUB 工具与模块（功能裁剪版）；`target-stage` 可复制进 live rootfs 做 `--removable --no-nvram` 实验 |
| `data/processed/m4-grub/firmware-built/QEMU_EFI.fd`、`QEMU_VARS.fd` | 从 Debian edk2 2025.02 源码构建的 UEFI 固件及变量模板（见第 1 节） |
| `scripts/test/qemu-m4-grub-uefi.sh` | 现有 QEMU 启动测试脚本；通过 `FIRMWARE`/`ESP`/`LOG` 环境变量即可直接测试已安装磁盘 |

### 3.2 安装器步骤（在 live rootfs 内，已用 QEMU 测试）

1. 安装器准备 GPT 磁盘及 ESP（如 `disk.img` 的布局），并挂载，例如
   `/mnt/esp`；`grub-common`/`grub2-common`/`grub-efi-loong64` 的最终
   loong64 包安装后（当前可先用 `target-stage` 中的工具/模块做裁剪验证）。
2. 执行：
   ```sh
   grub-install --target=loongarch64-efi \
     --efi-directory=/mnt/esp --boot-directory=/mnt/esp/boot \
     --bootloader-id=ubuntu --removable --no-nvram \
     --directory=/usr/lib/grub/loongarch64-efi
   ```
   预期 rc=0，写入 `/mnt/esp/EFI/BOOT/BOOTLOONGARCH64.EFI` 和
   `/mnt/esp/boot/grub/{grubenv,fonts,locale,loongarch64-efi/,...}`。
   当前目标工具无 `HAVE_EFIVAR`，**不要省略 `--removable`/`--no-nvram`**。
3. 安装器写 `/mnt/esp/boot/grub/grub.cfg`（或约定的 `/boot/grub/grub.cfg`）
   及内核/initramfs 到 ESP 的可读路径；`sync`、卸载。
4. 用 QEMU 9.1 TCG 从该磁盘启动（二选一）：
   ```sh
   # A. -bios 简单路径
   QEMU ... -bios firmware-built/QEMU_EFI.fd \
     -drive if=none,id=hd0,file=install-test/disk.img,format=raw \
     -device virtio-blk-pci,drive=hd0 -nographic -no-reboot -nic none

   # B. pflash code + vars（已验证可启动，并会改写 vars）
   QEMU ... \
     -drive if=pflash,format=raw,unit=0,readonly=on,file=firmware-built/QEMU_EFI.fd \
     -drive if=pflash,format=raw,unit=1,file=install-test/vars.fd \
     -drive if=none,id=hd0,file=install-test/disk.img,format=raw \
     -device virtio-blk-pci,drive=hd0 -nographic -no-reboot -nic none
   ```
   直接复用现有脚本：
   ```sh
   FIRMWARE=$PWD/data/processed/m4-grub/firmware-built/QEMU_EFI.fd \
   ESP=$PWD/data/processed/m4-grub/install-test/disk.img \
   LOG=$PWD/reports/work/m4-grub-qemu-uefi-m4live.log \
   scripts/test/qemu-m4-grub-uefi.sh
   ```
   通过标志：`M4_GRUB_QEMU_OK`、`qemu_rc=0`、`GNU GRUB  version 2.12`、
   `M4_GRUB_*`、`EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID
   device path`、`W3_INIT_START`/`W3_SHELL_OK`/`W3_INIT_DONE`。
   该路径已实测通过（`reports/work/m4-grub-grub-install-boot.log` 与
   `m4-grub-qemu-uefi-srcfw-installed-disk.log`）。

### 3.3 NVRAM 集成测试（libefivar 目标构建后执行）

- 前置：完成 2.5 的 `efivar`/`grub` 目标完整构建，使目标
  `grub-install` 具有 `HAVE_EFIVAR`（`grub-common`/`grub2-common` 等完整包）。
- 使用 `-drive if=pflash,unit=0,readonly=on,file=QEMU_EFI.fd` 和可写
  `unit=1,file=QEMU_VARS.fd`（1.4 已验证固件可启动并写变量）。首次启动前
  记录 `QEMU_VARS.fd` SHA256。
- 在 live rootfs 内省略 `--removable --no-nvram`（或只省略 `--no-nvram`）
  运行 `grub-install ... --bootloader-id=ubuntu`，预期写入 NVRAM
  `BootOrder`/`Boot000x`；关机/退出后重启同一 QEMU（同一 vars 文件），
  检查：
  - 目标 `efibootmgr -v`（或 UEFI Shell `bcfg boot dump`）出现 `ubuntu`
    启动项且 BootOrder 正确；
  - 或不带 `--removable` 生成的 ESP 文件仍能由固件从 NVRAM 启动项引导；
  - `QEMU_VARS.fd` SHA256 改变且跨重启保持。
- 预期失败点（在 libefivar 未构建前）：`grub-install` 应报
  `GRUB was not built with efivar support; cannot register EFI boot entry`；
  这正是当前限制，不应作为最终安装器路径。
- QEMU LoongArch `virt` 直接 `-cdrom` 不可用（`no_cdrom`），但 m4-live 已
  验证 **virtio-scsi + scsi-cd** 可启动 ISO：
  `-drive if=none,id=cd0,media=cdrom,file=ISO,format=raw -device
  virtio-scsi-pci,id=scsi0 -device scsi-cd,drive=cd0,bus=scsi0.0`；EDK2 识别
  “UEFI QEMU QEMU CD-ROM”，GRUB 2.12 从 ISO9660 加载 kernel/initrd；Linux
  侧的 initrd 需加载 `virtio_scsi.ko`（`CONFIG_SCSI_VIRTIO=m`）、挂载
  `/dev/sr0` 并处理 `/live/rootfs.squashfs`。本报告的 grub-install 测例仍用
  virtio-blk ESP 磁盘；ISO 安装全流程见 m4-live 报告与日志
  `reports/work/m4-qemu-uefi-iso-install-*`（未在本报告重新执行）。

## 4. 新增产物与校验和

完整校验清单：[m4-grub-remaining-artifacts.sha256](m4-grub-remaining-artifacts.sha256)
（26 项）。关键项：

| 产物/日志 | SHA256/说明 |
|---|---|
| `data/processed/m4-grub/firmware-built/QEMU_EFI.fd` | `9984779e…af2443`，16 MiB，源码构建固件 |
| `data/processed/m4-grub/firmware-built/QEMU_VARS.fd` | `adbfcb31…3ed748`，16 MiB |
| `data/processed/m4-grub/firmware-built/Shell.efi` | `d4e04518…0cdd022` |
| `data/processed/m4-grub/install-test/disk.img` | `e51343f9…acf2108`，96 MiB GPT/FAT32 ESP（安装后并含测试启动文件） |
| `data/processed/m4-grub/install-test/initramfs.cpio.gz` | `fc6023f7…5958db` |
| `data/processed/m4-grub/install-test/m4-grub-install-init` | `a0a0031c…86d2c6` |
| `reports/work/m4-grub-edk2-build.log` | 241,960 B 最终 EDK2 构建日志 |
| `reports/work/m4-grub-grub-install-qemu.log` | 502,456 B，QEMU 内目标 `grub-install` 完整 verbose 日志 |
| `reports/work/m4-grub-grub-install-boot.log` | 33,702 B，Debian 测试固件启动已安装磁盘的结果 |
| `reports/work/m4-grub-qemu-uefi-srcfw-installed-disk.log` | 34,693 B，源码固件启动已安装磁盘，`M4_GRUB_QEMU_OK` |
| `reports/work/m4-grub-qemu-uefi-pflash-vars.log` | pflash 代码+vars 启动日志，vars 被改写 |

其余未在表中列出的路径（`target-stage/`、`build-target/`、`install-test/`、
`firmware-src/`）都在 `data/processed/m4-grub/`（git 忽略），不是最终仓库内容。
没有新增/修改仓库内 docs/README；没有 git commit。

## 5. 阻塞、风险与下一步

| 项 | 状态 | 下一步 |
|---|---|---|
| EDK2 固件 provenance | **源码构建成功**（Debian edk2 2025.02 源码 + 工作区构建编排 workaround） | lead 决定最终 ISO 是否采用该源码构建；如要求 Ubuntu 源，另行决定；当前不是 Ubuntu 官方 edk2 包 |
| EDK2 构建期间 `/dev/shm` 不可用 | 已用线程 shim 绕过，仅影响 BaseTools 编排（不是固件 C） | 生产构建可在 `/dev/shm` 可用环境重跑并对比/记录；补丁与日志已保存 |
| 目标 `grub-common`/`grub2-common`/`grub-efi-loong64` 完整 dpkg | **未完成** | 按 2.5 构建 target 依赖（efivar/freetype/fuse3/lvm2 + libpopt 传递）并走完整 rules；宿主补 liblzo2-dev/xfonts-unifont |
| NVRAM BootOrder 写入/重启持久化 | **未验证**（无 libefivar 目标构建） | 完成 efivar 目标构建后按 3.3 用 pflash vars 测试 |
| QEMU ISO/El Torito | m4-live 已用 virtio-scsi + scsi-cd 在本地 QEMU 9.1 TCG 通过 ISO 启动/安装全流程（`M4_TARGET_BOOT_OK`）；直接 `-cdrom` 不可用 | 本报告的 ESP 磁盘路径同时可用；需注意 Linux initrd 加载 `virtio_scsi.ko`；见 m4-live 报告 |
| 目标完整包的 `grub-install`（无裁剪特性） | 仅裁剪版 `--removable --no-nvram` 验证 | 完整构建后再跑 3.2/3.3；确认主题/mkfont/device-mapper |
| 共享 sysroot/target-shlibs | 未修改（只读使用） | 由 sysroot owner 或后续任务添加 target 依赖 |

> 约束复核：本报告全部操作在本地 x86 宿主完成；没有 SSH 到龙芯主机、
> 没有 kexec/BMC、没有安装宿主包、没有改 `/etc`/`/usr`、没有提交 git、
> 没有修改 README/docs 或共享 sysroot/shlibs。外部只读下载件（Debian edk2
> 源、Ubuntu acpica-tools 测试工具）仅供本地构建；固件由源码重新构建。
