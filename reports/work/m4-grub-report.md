# M4a 启动链：Ubuntu Noble grub2 2.12 的 loong64 UEFI 构建与 QEMU 测试报告

> 负责人：`m4-grub`（向 `lead` 汇报）
> 日期：2026-12-27（Asia/Shanghai）
> 范围：只在本地 x86 构建宿主工作；未 SSH/使用龙芯试验机，未使用 kexec/BMC，
> 未安装宿主包，未修改共享 target-sysroot/target-shlibs.local，未做 git 提交，
> 未修改 README/docs。仅新增本报告、`scripts/test/qemu-m4-grub-uefi.sh` 及
> `data/processed/m4-grub/`（git 忽略）下的构建/测试产物。

## 0. 结论摘要

1. **Ubuntu Noble 的 `grub2 2.12-1ubuntu7.3` 源码包经既有补丁草案
   `patches/grub2/0001-ubuntu-noble-add-grub-efi-loong64-platform.patch`
   （不改动）应用后，已经在本地交叉构建出 loong64 EFI GRUB 并成功在
   QEMU 9.1 TCG + EDK2（UEFI）下启动到 W3 内核/initramfs。**
   这补上了 `patches/grub2/README.md` 中“未编译 GRUB、未运行”的空白；
   最终验收仍需 `lead` 在龙芯试验机 QEMU 复跑（本报告的测试计划见第 8 节）。
2. 本地结果：串口出现 `GNU GRUB  version 2.12`、全部 `M4_GRUB_*` 标记、
   `EFI stub: Decompressing Linux Kernel...` /
   `EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID device path`、
   `W3_INIT_START`、`W3_SHELL_OK`、`W3_INIT_DONE`；QEMU 以 ACPI poweroff 正常退出，
   `qemu_rc=0`，脚本输出 `M4_GRUB_QEMU_OK`（日志
   `reports/work/m4-grub-qemu-uefi.log`）。
3. 使用 Ubuntu 打包脚本 `debian/build-efi-images` 生成了 Ubuntu 风格的三个 monolithic
   镜像（`gcdloongarch64.efi`、`grubloongarch64.efi`、`grubnetloongarch64.efi`），
   并用 `grubloongarch64.efi` 作为 `/EFI/BOOT/BOOTLOONGARCH64.EFI` + `/EFI/ubuntu/grub.cfg`
   再次完成 QEMU/UEFI 启动。另有最小测试镜像 `artifacts/BOOTLOONGARCH64.EFI`
   （内嵌 early config）+ `artifacts/esp.img` 也同样通过。
4. 本地原型 `.deb`：`grub-efi-loong64-bin` 与 `grub-efi-loong64-dbg`
   （由 Ubuntu `debian/control` 元数据经 `dpkg-gencontrol` 生成 control、按 Ubuntu
   `install-bin.in`/`install-dbg.in` 布局暂存后 `dpkg-deb --build`）。
   **它们是本地原型，不是最终仓库包**：未走完整 `dpkg-buildpackage`（缺目标依赖与
   跨编译打包规则支持），不含文档/maintainer scripts；`grub-efi-loong64` 元包、
   目标架构 `grub-common`、`grub2-common` 尚未构建。因此当前 `-bin` 的
   `Depends: grub-common (>= 2.02~beta2-9)` 在 loong64 仓库中尚未满足；
   **QEMU 启动测试不安装这些 .deb，而是直接使用预生成的 EFI + ESP 镜像。**
5. **仍待解决（不阻塞首个 QEMU 启动冒烟，但阻塞 M4b/安装器与“可安装 ISO”）：**
   - 目标架构 `grub-common`、`grub2-common`（含 `grub-install`/`grub-mkimage` 等
     loong64 可执行文件）和 `grub-efi-loong64` 元包构建；需要目标库
     `libfreetype-dev`、`libefivar-dev`、`libefiboot-dev`、`libfuse3-dev`、
     `libdevmapper-dev`（共享 sysroot 目前只有 `liblzma-dev` 已构建）以及构建期的
     loong64 工具执行方式（qemu-user 或原生 loong64 构建）。
   - Ubuntu `debian/rules` 没有跨编译支持（详见 3.4）；本项目用
     `dpkg-buildpackage -a loong64` 的常规跨构建方式需要后续补丁或在 loong64
     qemu-user chroot 中构建。
   - `grub-install` 的 EFI 行为（NVRAM/`--removable`）尚无 loong64 可执行文件可测；
     本次只静态核对补丁并验证了 EFI 文件名与可移动介质路径规则。
   - QEMU UEFI 固件是 test-only 资产（当前用 Debian edk2 2025.02 包提取），
     不在最终仓库/ISO 中；是否接受外部固件作测试夹具或另立 EDK2 源码构建任务
     需 `lead`/用户定夺（见 8.4）。
   - Secure Boot 不在首版范围：无 loong64 shim，未签名 GRUB 由固件直接加载。

## 1. 输入、版本与来源

### 1.1 已存在并可用的源码/参考

| 对象 | 版本/文件 | SHA256 | 本地路径 | 用途 |
|---|---|---|---|---|
| Ubuntu Noble grub2 原码 | `grub2_2.12.orig.tar.xz` | `f3c97391f7c4eaa677a78e090c7e97e6dc47b16f655f04683ebd37bef7fe0faa` | `data/raw/sources/ubuntu/grub2_2.12.orig.tar.xz` | 构建基线 |
| Ubuntu Noble grub2 打包 | `2.12-1ubuntu7.3`，`grub2_2.12-1ubuntu7.3.debian.tar.xz` | `1e78cbb97d86461e8cb4789658cdeffeef32a784a006253dcc3b1b97d7056338` | `data/raw/sources/ubuntu/grub2_2.12-1ubuntu7.3.debian.tar.xz` | 打包基线 |
| 既有项目补丁 | `patches/grub2/0001-ubuntu-noble-add-grub-efi-loong64-platform.patch` | `97a911d47270655dc3719a0585bb621333cb95468a615b922c7402a59a908600` | `patches/grub2/` | 用于本次构建，未改动 |
| 新增 quilt 补丁（在上述补丁内） | `loongarch64-efi-support.patch` | `b3a6bc8bf8c69394a9f5f3c836e5922fa024cd798675a9da5eb8aa57e8aaabe2` | `patches/grub2/loongarch64-efi-support.patch` | 修 `grub-install`/`peimage` 下游缺口 |
| Debian 参考（只读、静态对照） | `grub2 2.12-9+deb13u4`（trixie） | — | `data/raw/work/kernel/debian/grub2-2.12-9+deb13u4/` | 同 2.12 的 loong64 打包对照 |
| Debian 参考（只读） | `grub2 2.14-5`（sid） | — | `data/raw/work/kernel/debian/grub2-2.14-5/`、`data/raw/work/installer/grub-efi-loong64*.deb` | 包结构/内容对照 |
| 内核 | Linux 6.8.12，`vmlinuz.efi`，12,325,376 B，PE32+ LoongArch，MajorImageVersion=3 | `b94d6cf0ad9a90c375026b26693b364adfc9426adcbd72f5ea1e7941a84187d8` | `data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/arch/loongarch/boot/vmlinuz.efi` | 启动内核 |
| W3 initramfs | `w3-initramfs.cpio.gz`，27,797,216 B | `54fee75d33846bb8b542ccade44a168137507b17b9a6d56b63fc6a31843774ed` | `data/processed/w3-initramfs.cpio.gz` | 启动 initramfs（`rdinit=/init`） |
| QEMU | 9.1.0（仅 loongarch64-softmmu，opts） | — | `data/processed/qemu-9.1-install/bin/qemu-system-loongarch64` | 本地测试模拟器 |
| 工具链 | `loongarch64-linux-gnu-gcc-13`（Ubuntu cross），PATH wrapper 目录 | — | `reports/work/toolchain-cross-bin/` | 目标模块编译 |

`data/raw/work/kernel/grub2-verify/` 里已有一份“Ubuntu 2.12 + 补丁”的源码树
（M1 准备期留下）；本次没有依赖它，而是从原始 tar + `.debian.tar.xz` 重新解包、
应用补丁并重新 autogen/configure/build，避免污染或误用旧树。

### 1.2 本次为测试临时提取的外部测试夹具（不进入最终仓库/ISO）

| 夹具 | 版本 | SHA256 | 本地路径 | 说明 |
|---|---|---|---|---|
| EDK2 LoongArchVirt UEFI 固件（来自 Debian `qemu-efi-loongarch64`） | edk2 `2025.02-8+deb13u1`（包文件） | 包 `2a1bd3b00413af313d6105f38bda3f8156be514f5026f3ec29ba8e81b68f0633`；`QEMU_EFI.fd` `572759adf3285d5c9583ea294dd78786bbaca0a2347d56d08e5a028954fee2cd` | `data/processed/m4-grub/tools/edk2-fw/usr/share/qemu-efi-loongarch64/` | 仅 QEMU 测试夹具；含 `QEMU_EFI.fd`/`QEMU_VARS.fd` 各 16 MiB；未用 `QEMU_VARS.fd` |
| mtools（宿主测试工具） | Debian `4.0.48-1` amd64 | 包 `e7069109ce49f5a450caeca681e454f24dc412f9fdb289cde54e115162203760` | `data/processed/m4-grub/tools/mtools/usr/bin/` | 仅用于生成 FAT ESP 镜像；未安装到宿主；不进入产物 |
| xfonts-unifont（字体源） | Ubuntu Noble `15.1.01-1build1`（all） | 包 `4368409c0835eb6d48da4818c874bb9cdaed054c453d4f6cdc5da430419965d8` | `data/processed/m4-grub/tools/xfonts-unifont/usr/share/fonts/X11/misc/unifont.pcf.gz` | 生成 `unicode.pf2` 供 monolithic 镜像；Ubuntu 包来源 |

> 约束说明：以上外部夹具只放在 git 忽略的 `data/processed/`，不会进入最终仓库；
> 目标 `.deb` 与 EFI 镜像本身全部由 Ubuntu Noble grub2 源码 + 项目补丁构建。
> 没有使用 Loongnix 或 Debian 的 GRUB 二进制。

## 2. 差距审计（Noble 2.12-1ubuntu7.3）

### 2.1 Ubuntu 打包中缺少 loong64 的位置（已由既有补丁补齐）

以下按未打补丁的 2.12-1ubuntu7.3 说明，均已由
`patches/grub2/0001-ubuntu-noble-add-grub-efi-loong64-platform.patch`
修改并在本次构建中实际生效：

1. `debian/control`
   - `Build-Depends` 架构列表：`squashfs-tools` 缺 `any-loong64`；
     `libefiboot-dev`/`libefivar-dev` 缺 `loong64`。
   - `Package: grub-efi` 的 `Architecture` 与 `Depends` 缺 `grub-efi-loong64`。
   - `grub-common` 的 `Suggests: mtools`、`grub2-common` / `grub-theme-starfield`
     的 `Architecture` 缺 `any-loong64`。
   - 不存在 `grub-efi-loong64-bin`、`grub-efi-loong64-dbg`、`grub-efi-loong64`
     三个包定义（补丁按 Ubuntu 的 riscv64/arm64 模式新增，不拆 `-unsigned`）。
2. `debian/rules`
   - `REAL_PACKAGES` 缺 `grub-efi-loong64`；
   - `COMMON_PLATFORM` 缺 `loong64 -> efi-loong64`；
   - `FLICKER_FREE_BOOT` 缺 `loong64 -> no`（与 riscv64 对齐）；
   - `SB_PLATFORM := loongarch64-efi`、`SB_EFI_NAME := loongarch64`
     （用于 monolithic 生成/命名，不代表签名）；
   - `configure-grub-efi-*`、`build-grub-efi-*`、`install/grub-efi-*`、
     `PLATFORM_PACKAGES` 列表缺 `grub-efi-loong64`；
   - `debian/rules` 中 monolithic 镜像的分发：`install/grub-efi-*` 把
     `obj/monolithic/$(package)/*.efi` 安装到 `package_bin` 的
     `/usr/lib/grub/$(SB_PLATFORM)/monolithic/`；补丁让 loong64 走同一路径，
     进入 `grub-efi-loong64-bin`。
3. `debian/postinst.in`
   - EFI case 分支缺 `grub-efi-loong64`；`case @PACKAGE@` 缺
     `grub-efi-loong64) target=loongarch64-efi`。
4. Ubuntu 下游源码补丁的两个缺口（均由新增 quilt 补丁
   `debian/patches/loongarch64-efi-support.patch` 修复，并加入 `series`）：
   - `util/grub-install.c` 的 `GRUB_INSTALL_PLATFORM_LOONGARCH64_EFI` 缺
     `efi_suffix = "loongarch64"` / `efi_suffix_upper = "LOONGARCH64"`；
     否则可移动介质安装路径会因 `efi_suffix == NULL` 报 “You've found a bug”。
   - `secure-boot/efi-use-peimage-shim.patch` 未在 `peimage` 模块启用
     `loongarch64_efi`，也未在 `loader/efi/peimage.c` 加入
     `GRUB_PE32_MACHINE_LOONGARCH64`（常量本身在 2.12 `pe32.h` 已存在）。
5. `debian/changelog`
   - 补丁未加入 changelog 条目（遵循草案“避免伪造上传版本”）；**进入项目仓库前
     必须由 lead 决定并加入版本/changelog**。

### 2.2 上游 GRUB 2.12 已具备、无需再改的部分

- `grub-core/Makefile.core.def` 已有 `loongarch64_efi` 的启动、内核 ELF 路径、
  `grub-core/loader/efi/linux.c` 的 `loongarch64` Linux 装载支持
  （`Makefile.core.def` 第 1868 行附近 `loongarch64 = loader/efi/linux.c`），
  EFI 模块目录为 `loongarch64-efi`。
- 对 EFI stub 内核，`grub_arch_efi_linux_load_image_header` 接受 PE/COFF
  （`MZ`）并检查 native magic。本次使用的 6.8 `vmlinuz.efi` 是
  PE32+（machine `0x6264`，OptionalHeader magic `0x20b`，
  **MajorImageVersion=3**）；GRUB 因此走 `LINUX_EFI_INITRD_MEDIA_GUID` 的
  LoadFile2 initrd 路径，不需要 FDT/ACPI 下的 FDT 注入。串口日志中的
  `EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID device path` 证实了这一点。
- `debian/build-efi-images`：基础模块列表对 `loongarch64-efi` 可直接使用；
  `case $platform` 只给 `x86_64-efi|i386-efi` 加 `cpuid/play`、给 `arm64-efi`
  加 `fdt`，loongarch64 不需要额外平台模块。已用该脚本实际生成三个 monolithic 镜像。
- `debian/platform-subst`、`install-bin.in`、`install-dbg.in` 是通用的：
  CPU platform 从 `debian/tmp-<pkg>/usr/lib/grub/` 下扫描得到，loong64 的
  configure `--host`/`--target` 产出 `loongarch64-efi` 目录，因此无需为
  `loongarch64-efi` 硬编码改动。
- `grub-efi-loong64`/`grub-install` 的目标映射：补丁后的
  `postinst.in` 目标为 `loongarch64-efi`；`grub-install` 可移动路径文件名为
  `BOOTLOONGARCH64.EFI`（`efi_suffix_upper=LOONGARCH64`），与 Ubuntu 安装逻辑
  `/EFI/BOOT/BOOT%s.EFI` 对应（静态核对，未运行 loong64 `grub-install`）。

### 2.3 Secure Boot / shim

- 首版不做 Secure Boot。Ubuntu `shim 15.8-0ubuntu1`/`shim-signed` 无 loong64；
  Debian loong64 亦无 `shim-signed`；上游 shim 15.8 也无 loongarch 移植。
- 已核对：本补丁仅补齐 `peimage` 支持与无签名 monolithic 镜像，不生成/不声明
  任何 signed 包；Ubuntu `grub2` 签名流程（`SB_PACKAGE`/`SB_SUBMIT`）在 loong64
  上不适用。`debian/signing-template.generate` 会尝试生成
  `grub-efi-loong64-signed-template` 目录，但 `debian/control` 没有该包，
  不会进入构建产物，留待日后 Secure Boot 立项。

### 2.4 与 Debian loong64 参考的差异（只作参考）

- Debian `2.12-9+deb13u4`（同为 GRUB 2.12）具有与上述补丁等价的 loong64
  打包/源码改动（`COMMON_PLATFORM=efi-loong64`、`SB_PLATFORM=loongarch64-efi`、
  `efi_suffix`、`peimage` 权限等），证实补丁方向与 Debian 2.12 一致。
- Debian 把 EFI 镜像拆为 `grub-efi-loong64-bin`（模块）+ `grub-efi-loong64-unsigned`
  （monolithic）；Ubuntu 2.12 的 riscv64/arm64 模式把 monolithic 放在 `-bin`，
  本草案跟随 Ubuntu 模式，不新增 `-unsigned`/`-signed` 包。
- Debian `2.14-5` 的包内容确认模块目录为 `/usr/lib/grub/loongarch64-efi/`，
  monolithic 文件为 `gcdloongarch64.efi`/`grubloongarch64.efi`/
  `grubnetloongarch64.efi`；与本次 Ubuntu 2.12 生成结果一致。

### 2.5 构建/打包环境缺口（本次实际遇到）

宿主（Ubuntu 24.04 amd64）**缺少**：

- `/usr/share/lzo/minilzo/`（`liblzo2-dev` 未安装）：Ubuntu `debian/rules`
  的 `override_dh_autoreconf` 会从该路径复制 minilzo 到 `grub-core/lib/minilzo/`。
  本次改用上游 tar 自带的 `grub-core/lib/minilzo/`（构建成功）；
  走完整 `debian/rules` 前需提供 `liblzo2-dev` 或等价复制。
- `xfonts-unifont`（未安装）：Ubuntu 构建用它生成 `unicode.pf2`。本次从 Ubuntu
  Noble 归档取包解包（`tools/xfonts-unifont/`），用构建产生的宿主
  `build-effi/grub-mkfont -s 16 -o build-effi/unicode.pf2
  tools/xfonts-unifont/usr/share/fonts/X11/misc/unifont.pcf.gz` 生成，再运行
  `debian/build-efi-images`。产物 `unicode.pf2` 为 2,411,806 B、
  SHA256 `662eb86fc1ea89635e4bba8413590b79eb714ade5a2b5a5aa3dc5cf5f53a4463`。
- `mtools`（未安装）：只用于造 FAT ESP，本次提取 Debian 二进制到
  `tools/mtools` 使用；不是宿主安装。本环境无 loop 挂载权限
  （`mount -o loop` 失败）。
- `xorriso`（未安装）：本次 QEMU ESP 测试不需要；M4b ISO 需要，属 `m4-live`。
- `iasl`/EDK2 构建工具（未安装）：仅用于从源码构建固件；本次未构建，使用
  外部 test-only 固件。

目标架构（loong64）Build-Depends 缺包（共享 sysroot 只读检查发现只有
`liblzma5`/`liblzma-dev` 已存在；**未修改**共享 sysroot/shlibs）：

| 目标包（Ubuntu Noble 版本参考） | 用途 | 状态 |
|---|---|---|
| `libfreetype-dev`/`libfreetype6`（`2.13.2+dfsg-1ubuntu0.2`） | `grub-mkfont` 等 | 未构建 |
| `libefivar-dev`/`libefivar1t64`（source `efivar`，`38-3.1build1`） | `grub-install` EFI NVRAM | 未构建 |
| `libefiboot-dev`/`libefiboot1t64`（同上） | `grub-install` EFI | 未构建 |
| `libfuse3-dev`/`libfuse3-3`（`3.14.0-5build1`） | `grub-mount` | 未构建 |
| `libdevmapper-dev`/`libdevmapper1.02.1`（lvm2，`2:1.02.185-3ubuntu3`） | device-mapper 支持 | 未构建 |
| `liblzma-dev`/`liblzma5` | xz | 已有 W3 构建产物/共享 sysroot 中可见 |

**关于 Ubuntu `debian/rules` 的跨编译限制：**
该 rules 面向“在目标架构上原生构建”（Debian/Ubuntu archive 的 arm64/riscv64/loong64
builder 都是原生）。在 x86 上直接 `dpkg-buildpackage -a loong64` 时，
`dh_auto_configure` 会传 `--host=loongarch64-linux-gnu --build=x86_64-linux-gnu`，
GRUB configure 因而把 utilities 也按 target 交叉编译，而且 `debian/build-efi-images`
会在构建过程中执行这些 loong64 工具；同时 rules 的 `confflags` 强制
`CC=$(CC) TARGET_CC=$(CC)`。因此“全流程 `dpkg-buildpackage -a loong64`”
在无 qemu-user/目标库且不改 rules 时不可行。本次的解决方式是：用
`--target=loongarch64-linux-gnu` 只构建宿主工具（x86_64 `grub-mkimage` 等）+
loong64 模块/镜像；目标架构 utilities 留待后续（见第 9 节）。

## 3. 补丁状态与核对

- 现有两个补丁文件**未修改**，SHA256 见 1.1 表。
- 应用方式：在从原始 tar 展开并覆盖 `.debian.tar.xz` 的
  `grub2-2.12-1ubuntu7.3` 上执行 `patch -p1 < patches/grub2/0001-...`；
  再用 `patch -p1` 顺序应用 `debian/patches/series` 全部条目（含新增的
  `loongarch64-efi-support.patch`）——**187 个条目全部应用成功，无 reject**。
- 验证点（实际编译后）：
  - `util/grub-install.c` 中 `GRUB_INSTALL_PLATFORM_LOONGARCH64_EFI` 的
    `efi_suffix = "loongarch64"` / `efi_suffix_upper = "LOONGARCH64"` 已编译进
    宿主 `grub-install`（x86_64 ELF，仅作编译验证；不是 loong64 运行时）；
  - `grub-core/Makefile.core.def` 的 `peimage` 模块在 loongarch64_efi 使能；
    `grub-core/peimage.mod` 已生成（LoongArch ELF）；
  - `grub-core/loader/efi/peimage.c` 的 `GRUB_PE32_MACHINE_LOONGARCH64` 分支编译通过。
- `patches/grub2/README.md`（非 docs）仍写“未编译 GRUB/未验证”；按分工未改，
  建议 lead 更新其状态说明。
- 建议后续补丁（尚未编写）：
  1. `debian/changelog` 增加项目版本条目（版本方案由 lead 定）；
  2. `debian/rules` 跨编译支持（区分 BUILD/HOST/TARGET CC、处理构建期
     grub-mkimage 执行、允许仅构建平台包或全量构建），或选择原生 loong64
     /qemu-user chroot 构建路线；
  3. 若要求严格由 Ubuntu 源码构建 UEFI 固件，另立 EDK2 任务（见 8.4）。

## 4. 本地构建记录（可复现）

本地工作根：`data/processed/m4-grub/`。

1. 解包与应用补丁：
   ```bash
   cd data/processed/m4-grub
   mkdir -p src && cd src
   tar -xf ../../../raw/sources/ubuntu/grub2_2.12.orig.tar.xz
   mv grub-2.12 grub2-2.12-1ubuntu7.3 && cd grub2-2.12-1ubuntu7.3
   tar -xf ../../../../raw/sources/ubuntu/grub2_2.12-1ubuntu7.3.debian.tar.xz
   patch -p1 < ../../../../patches/grub2/0001-ubuntu-noble-add-grub-efi-loong64-platform.patch
   ```
   构建树另复制为 `data/processed/m4-grub/grub-2.12`，应用全部 quilt 补丁后执行
   `PYTHON=python3 ./autogen.sh`（Ubuntu 补丁修改了 `configure.ac`，必须重新
   autoconf；原始 tar 自带 `configure` 不能直接用）。
2. 配置（去掉本次不需要/缺依赖的可选特性；保留 `grub-mkfont` 用于字体）：
   ```bash
   mkdir -p data/processed/m4-grub/build-effi && cd data/processed/m4-grub/build-effi
   export PATH=/data/dsh/ubuntu-loongarch64/reports/work/toolchain-cross-bin:$PATH
   ../grub-2.12/configure \
     --target=loongarch64-linux-gnu --with-platform=efi \
     --prefix=/usr --bindir=/usr/bin --sbindir=/usr/sbin \
     --libdir=/usr/lib --libexecdir=/usr/lib \
     --disable-werror --disable-efiemu --disable-grub-mount \
     --disable-device-mapper --disable-grub-themes --enable-grub-mkfont \
     --with-dejavufont=/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf
   make -j4
   ```
   configure 摘要：`Platform: loongarch64-efi`、`With devmapper support: No`、
   `efiemu runtime: No`、`grub-mkfont: Yes`、`grub-mount: No`、
   `starfield theme: No`、`With libzfs support: No`、`With liblzma: Yes`、
   `With stack smashing protector: No`。`--disable-grub-emu-usb` 被 configure
   报为未识别（无害，已忽略）。
   结果：`build-effi/grub-mkimage` 等 utilities 为 **x86_64 宿主 ELF**；
   `grub-core/*.mod` 为 **LoongArch ELF**（220 个 `.mod`）；
   `grub-core/kernel.img` 232,608 B。
   日志：`reports/work/m4-grub-configure.log`、`reports/work/m4-grub-build.log`
   （2.3 MB，完整编译日志）。
3. `make install DESTDIR=.../stage-install` 的安装树用于核对包布局
   （完整日志 `reports/work/m4-grub-install.log`）：
   `/usr/lib/grub/loongarch64-efi/` 下 220 `.mod`、220 `.module`、`kernel.img`、
   `kernel.exec`、`gdb_grub`、9 个 `.lst`、`config.h`、`modinfo.sh` 等。
4. 定制测试镜像 `artifacts/BOOTLOONGARCH64.EFI`：
   ```bash
   cd data/processed/m4-grub/build-effi
   MODS="part_gpt part_msdos fat ext2 normal configfile linux peimage gzio xzio \
     search search_fs_file search_fs_uuid search_label echo ls test true sleep halt \
     reboot boot serial terminfo all_video video efi_gop efifwsetup loadenv"
   ./grub-mkimage -O loongarch64-efi -d grub-core -p /EFI/BOOT \
     -c ../artifacts/early.cfg -o ../artifacts/BOOTLOONGARCH64.EFI $MODS
   ```
   `file`：`PE32+ executable (EFI application) LoongArch 64-bit`；
   大小 1,200,128 B；SHA256 `d23a0a81...a4c77df`（全长见 artifacts 表）。
5. Ubuntu 风格 monolithic 镜像（使用 Ubuntu 的 `debian/build-efi-images`）：
   ```bash
   cd data/processed/m4-grub/grub-2.12
   sed -e 's/@DEB_VERSION@/2.12-1ubuntu7.3/g' -e 's/@UPSTREAM_VERSION@/2.12/g' \
     debian/sbat.ubuntu.csv.in > ../artifacts/sbat.ubuntu.csv
   PATH=../build-effi:$PATH sh debian/build-efi-images \
     ../build-effi/grub-mkimage ../build-effi/grub-core \
     ../artifacts/monolithic loong64 loongarch64-efi loongarch64 \
     ../artifacts/sbat.ubuntu.csv ubuntu
   ```
   生成 `artifacts/monolithic/{gcd,grub,grubnet}loongarch64.efi`（均 PE32+
   EFI application LoongArch，含嵌入的 memdisk/squashfs/SBAT）；脚本会读取
   `build-effi/unicode.pf2`（见 2.5 的字体生成）。
6. FAT ESP（mtools，superfloppy FAT16；本环境无 loop 挂载）：
   - `artifacts/esp.img`（定制镜像）：`/EFI/BOOT/BOOTLOONGARCH64.EFI`（定制
     镜像）、`/EFI/BOOT/grub.cfg`、`/vmlinuz.efi`、`/initramfs.cpio.gz`。
   - `artifacts/esp-monolithic.img`（Ubuntu monolithic 镜像）：
     `/EFI/BOOT/BOOTLOONGARCH64.EFI`（= `grubloongarch64.efi` 的副本）、
     `/EFI/ubuntu/grub.cfg`、`/vmlinuz.efi`、`/initramfs.cpio.gz`。
   ```bash
   export PATH=$PWD/tools/mtools/usr/bin:$PATH MTOOLSRC=/dev/null
   dd if=/dev/zero of=artifacts/esp-monolithic.img bs=1M count=64 status=none
   mformat -i artifacts/esp-monolithic.img -F ::
   mmd -i artifacts/esp-monolithic.img ::/EFI ::/EFI/BOOT ::/EFI/ubuntu
   mcopy -i artifacts/esp-monolithic.img artifacts/monolithic/grubloongarch64.efi \
     ::/EFI/BOOT/BOOTLOONGARCH64.EFI
   mcopy -i artifacts/esp-monolithic.img artifacts/grub.cfg ::/EFI/ubuntu/grub.cfg
   mcopy -i artifacts/esp-monolithic.img <vmlinuz.efi> ::/vmlinuz.efi
   mcopy -i artifacts/esp-monolithic.img \
     data/processed/w3-initramfs.cpio.gz ::/initramfs.cpio.gz
   ```
   `early.cfg`（定制镜像内嵌）搜索 `/EFI/BOOT/grub.cfg`；
   `grub.cfg`（两套 ESP 共用）内容：3 秒菜单，选中后依次 `search` root、
   `linux /vmlinuz.efi console=ttyS0,115200 earlycon rdinit=/init panic=-1`、
   `initrd /initramfs.cpio.gz`、`boot`，并在各步打印 `M4_GRUB_*` 标记。

> 本次为“最小可启动验证”关闭了 device-mapper / grub-mount / themes，且未启用
> Ubuntu 的 `--enable-ubuntu-recovery`、quick-boot 等特性；正式仓库包必须用
> Ubuntu `debian/rules` 的完整 `confflags` 重新构建（届时补齐 2.5 的依赖）。

## 5. 本地产物清单（均在 `data/processed/m4-grub/`，git 忽略）

完整校验清单：`reports/work/m4-grub-artifacts.sha256`。

| 产物 | 大小 | SHA256（前 16 位） | 说明 |
|---|---:|---|---|
| `artifacts/BOOTLOONGARCH64.EFI` | 1,200,128 B | `d23a0a8108095fd2` | 定制最小 EFI（内嵌 early.cfg + 必需模块），PE32+ LoongArch |
| `artifacts/early.cfg` | — | `f4ef702d102ce6f2` | 内嵌 early config：search `/EFI/BOOT/grub.cfg` |
| `artifacts/grub.cfg` | 421 B | `cb52eda888024f08` | M4 测试菜单（Linux+initramfs 启动与标记） |
| `artifacts/esp.img` | 64 MiB | `09230819c06d2133` | 定制 EFI + grub.cfg + 6.8 `vmlinuz.efi` + W3 initramfs |
| `artifacts/esp-monolithic.img` | 64 MiB | `4c14b05ad84f0ebf` | 推荐测试夹具：Ubuntu monolithic `grubloongarch64.efi` + `/EFI/ubuntu/grub.cfg` + kernel/initramfs |
| `artifacts/monolithic/gcdloongarch64.efi` | 2,994,176 B | `23d41cdbf10819d2` | Ubuntu `debian/build-efi-images` 生成 |
| `artifacts/monolithic/grubloongarch64.efi` | 3,452,928 B | `14eea8518218cc8f` | 同上；ESP 中用作 `BOOTLOONGARCH64.EFI` |
| `artifacts/monolithic/grubnetloongarch64.efi` | 3,026,944 B | `e7e81790e7d81dd3` | 同上 |
| `build-effi/unicode.pf2` | 2,411,806 B | `662eb86fc1ea8963` | 由 Ubuntu `xfonts-unifont` 经宿主 `grub-mkfont` 生成（测试/打包中间物） |
| `build-effi/grub-core/` | 220 个 `.mod` + `.lst` 等 | — | **`grub-mkimage -d` 可用的模块目录**；也含 `moddep.lst`/`fs.lst`/`command.lst`/`partmap.lst`/`terminal.lst`/`modinfo.sh` 等 |
| `build-effi/grub-mkimage`、`grub-mkstandalone` 等 | — | — | x86_64 宿主工具（GRUB 2.12，支持 `-O loongarch64-efi`） |
| `deb/grub-efi-loong64-bin_2.12-1ubuntu7.3_loong64.deb` | 1,820,048 B | `c444d74f473a3138` | 原型；模块 + 三个 monolithic + `kernel.img` 等 |
| `deb/grub-efi-loong64-dbg_2.12-1ubuntu7.3_loong64.deb` | 4,467,216 B | `24ea4a9111bc4923` | 原型；`.module` + `kernel.exec` + `gdb_grub` |
| `stage-install/` | — | — | `make install DESTDIR` 安装树（核对包布局） |
| `src/grub2-2.12-1ubuntu7.3/`、`grub-2.12/` | — | — | 源码树（后者已应用 187 个 quilt 补丁并 autogen） |

### 5.1 `.deb` 原型核对

- `grub-efi-loong64-bin`：`dpkg-gencontrol` 由打过补丁的 `debian/control` 生成
  `Architecture: loong64`、`Depends: grub-common (>= 2.02~beta2-9)`、
  `Recommends: efibootmgr`、`Multi-Arch: foreign`、`Efi-Vendor: ubuntu`、
  `Installed-Size: 13092`；内容布局遵循 Ubuntu `debian/install-bin.in`：
  ```text
  /usr/lib/grub/loongarch64-efi/*.mod
  /usr/lib/grub/loongarch64-efi/*.lst
  /usr/lib/grub/loongarch64-efi/*.img
  /usr/lib/grub/loongarch64-efi/config.h
  /usr/lib/grub/loongarch64-efi/modinfo.sh
  /usr/lib/grub/loongarch64-efi/monolithic/{gcd,grub,grubnet}loongarch64.efi
  ```
  `file` 抽检：`.mod` 为 `ELF 64-bit LSB relocatable, LoongArch`；
  `monolithic/*.efi` 为 `PE32+ executable (EFI application) LoongArch 64-bit`。
- `grub-efi-loong64-dbg`：`Depends: grub-efi-loong64-bin (= 2.12-1ubuntu7.3)`，
  含 `.module`、`kernel.exec`、`gdb_grub`。
- **限制**：两个包由手工暂存 + `dpkg-deb --build` 得到，未经过 `dpkg-buildpackage`
  的 debhelper 文档/bug 脚本/maintainer scripts 流程，且 `grub-common` 尚未构建，
  所以现在**不能**作为可安装包使用；它们只用于核对 control/文件布局，为后续正式
  打包提供证据。`grub-efi-loong64` 元包、`grub-common`、`grub2-common` 未构建。
- 没有新增 `-unsigned` / `-signed` / `-signed-template` 包（符合首版无 Secure Boot）。
- 未向 `.deb` 写入任何 Debian/Loongnix 文件（Debian 包只作参考；测试夹具
  mtools/EDK2 仅在 `tools/` 下，未进入 `.deb`/ESP 的目标内容——ESP 内的
  `BOOTLOONGARCH64.EFI`/ kernels 全部来自本项目构建）。

## 6. 本地 QEMU/UEFI 验证（x86 构建宿主，可选冒烟）

> 这是本地 TCG 冒烟证据，不是最终验收；最终必须在龙芯试验机 QEMU 9.1 TCG 复跑
> （见第 7 节）。二者都是 QEMU 的 LoongArch 软模拟，预期结果一致。

### 6.1 命令（与 `scripts/test/qemu-m4-grub-uefi.sh` 一致）

```bash
cd /data/dsh/ubuntu-loongarch64/data/processed/m4-grub
Q=/data/dsh/ubuntu-loongarch64/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64
timeout 170 "$Q" \
  -machine virt -cpu la464 -m 2G -smp 1 \
  -bios tools/edk2-fw/usr/share/qemu-efi-loongarch64/QEMU_EFI.fd \
  -drive if=none,id=hd0,file=artifacts/esp-monolithic.img,format=raw \
  -device virtio-blk-pci,drive=hd0 \
  -nographic -no-reboot -nic none
```

实际脚本运行（输出日志 `reports/work/m4-grub-qemu-uefi.log`，34,960 B）：
```bash
cd /data/dsh/ubuntu-loongarch64
./scripts/test/qemu-m4-grub-uefi.sh
# 结果末尾：
# M4_GRUB_MENU_START_FOUND=yes
# M4_GRUB_ROOT_SET_FOUND=yes
# M4_GRUB_LINUX_OK_FOUND=yes
# M4_GRUB_INITRD_OK_FOUND=yes
# M4_GRUB_BOOTING_FOUND=yes
# W3_INIT_START_FOUND=yes
# W3_SHELL_OK_FOUND=yes
# W3_INIT_DONE_FOUND=yes
# GRUB_2_12_BANNER_FOUND=yes
# EFI_STUB_LOADFILE2_INITRD_FOUND=yes
# qemu_rc=0
# M4_GRUB_QEMU_OK
```

### 6.2 串口证据（摘自 `reports/work/m4-grub-qemu-uefi.log`）

```text
BdsDxe: loading Boot0001 "UEFI Non-Block Boot Device" from PciRoot(0x0)/Pci(0x1,0x0)
BdsDxe: starting Boot0001 "UEFI Non-Block Boot Device" from PciRoot(0x0)/Pci(0x1,0x0)
GNU GRUB  version 2.12
  Booting `Noble Loong64 M4 GRUB test (6.8 vmlinuz.efi + W3 initramfs)'
M4_GRUB_MENU_START
M4_GRUB_ROOT_SET
M4_GRUB_LINUX_OK
M4_GRUB_INITRD_OK
M4_GRUB_BOOTING
EFI stub: Decompressing Linux Kernel...
EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID device path
EFI stub: Exiting boot services
Linux version 6.8.12 ... (loongarch64-linux-gnu-gcc-13 ...) #1 SMP ...
Kernel command line: BOOT_IMAGE=/vmlinuz.efi console=ttyS0,115200 earlycon rdinit=/init panic=-1
W3_INIT_START
...
W3_SHELL_OK
...
W3_INIT_DONE
...
ACPI: PM: Preparing to enter system sleep state S5
reboot: Power down
```

定制最小镜像 `artifacts/esp.img` 也同样通过（日志
`reports/work/m4-grub-qemu-uefi-custom-image.log`）；该次使用
`/EFI/BOOT/BOOTLOONGARCH64.EFI` + `/EFI/BOOT/grub.cfg`，无 monolithic/memdisk。
两次都来自同一个已打补丁的 Ubuntu 2.12 源码构建。

### 6.3 关键观察

- EDK2 将 virtio-blk 上的无分区表 FAT ESP 识别为 “UEFI Non-Block Boot Device”，
  并自动加载 `/EFI/BOOT/BOOTLOONGARCH64.EFI`；说明“可移动介质路径 + FAT ESP”
  对 M4a QEMU 测试可用，不需要 `grub-install`/NVRAM。
- GRUB 2.12 正确识别 PE32+ 的 `vmlinuz.efi`（MajorImageVersion=3）并通过
  LoadFile2 协议把 27 MiB initramfs 交给 Linux 6.8 EFI stub；内核 cmdline 中
  `BOOT_IMAGE=/vmlinuz.efi` 被正确传入。
- 此流程没有使用 Secure Boot（固件默认关闭；未加载 shim，未签名 GRUB 被直接执行）。
- 未测试 NVRAM 持久化：`QEMU_EFI.fd` 通过 `-bios` 直接加载，未提供
  `QEMU_VARS.fd` 或 pflash 变量盘；M4b 安装器需要重启后 NVRAM 启动项时另行验证。

## 7. QEMU-only 测试计划（由 lead 在龙芯试验机执行）

### 7.1 需要传到试验机的文件

只需两个二进制 + 一个脚本（kernel/initramfs 已内嵌在 ESP 中）：

| 文件（x86 构建机路径） | 大小 | 用途 |
|---|---:|---|
| `data/processed/m4-grub/artifacts/esp-monolithic.img` | 64 MiB | 推荐测试 ESP（Ubuntu monolithic GRUB + `/EFI/ubuntu/grub.cfg` + `vmlinuz.efi` + W3 initramfs） |
| `QEMU_EFI.fd`（测试夹具；来源见 8.4） | 16 MiB | EDK2 UEFI 固件；x86 机上位于 `data/processed/m4-grub/tools/edk2-fw/usr/share/qemu-efi-loongarch64/QEMU_EFI.fd` |
| `scripts/test/qemu-m4-grub-uefi.sh` | — | 测试驱动（可在任意目录带环境变量运行） |

可选备选：`data/processed/m4-grub/artifacts/esp.img`（定制最小 EFI 镜像，同样通过）。
不宜总是使用 Debian 固件作为最终资产；见 8.4 的来源选择。
`QEMU_VARS.fd` 本次不需要。

### 7.2 试验机命令

在龙芯试验机（QEMU 9.1.0 位于 `/home/m1-vm/qemu-9.1-install/bin/`，由已有环境提供）：
```bash
mkdir -p /home/m1-vm/m4-grub
# 先由 lead 通过既有 scp 通道把上面三个文件放入该目录（本 agent 未 SSH）
chmod +x /home/m1-vm/m4-grub/qemu-m4-grub-uefi.sh
cd /home/m1-vm/m4-grub
QEMU=/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64 \
FIRMWARE=/home/m1-vm/m4-grub/QEMU_EFI.fd \
ESP=/home/m1-vm/m4-grub/esp-monolithic.img \
LOG=/home/m1-vm/m4-grub/m4-grub-qemu-uefi.log \
TIMEOUT=240 \
bash qemu-m4-grub-uefi.sh
echo "script_rc=$?"
```

等价的直接命令（不依赖脚本）：
```bash
Q=/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64
timeout 240 "$Q" -machine virt -cpu la464 -m 2G -smp 1 \
  -bios /home/m1-vm/m4-grub/QEMU_EFI.fd \
  -drive if=none,id=hd0,file=/home/m1-vm/m4-grub/esp-monolithic.img,format=raw \
  -device virtio-blk-pci,drive=hd0 \
  -nographic -no-reboot -nic none | tee /home/m1-vm/m4-grub/m4-grub-qemu-uefi.raw.log
```

### 7.3 预期标记与通过标准

日志中应出现（按顺序）：
1. `GNU GRUB  version 2.12`
2. `M4_GRUB_MENU_START`、`M4_GRUB_ROOT_SET`、`M4_GRUB_LINUX_OK`、
   `M4_GRUB_INITRD_OK`、`M4_GRUB_BOOTING`
3. `EFI stub: Decompressing Linux Kernel...`、
   `EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID device path`、
   `EFI stub: Exiting boot services`
4. `Linux version 6.8.12` 与 `Kernel command line: BOOT_IMAGE=/vmlinuz.efi
   console=ttyS0,115200 earlycon rdinit=/init panic=-1`
5. `W3_INIT_START`、`W3_SHELL_OK`、`W3_INIT_DONE`
6. 最后 `ACPI: PM: Preparing to enter system sleep state S5` / `reboot: Power down`，
   QEMU 自行以 `qemu_rc=0` 退出。

**通过标准**：`bash qemu-m4-grub-uefi.sh` 退出码 0，且日志末尾包含全部
`*_FOUND=yes`、`qemu_rc=0`、`M4_GRUB_QEMU_OK`。
脚本会写日志并给出 `M4_GRUB_QEMU_FAIL missing=N` 作为失败汇总；
若失败，检查是否只到 UEFI Shell（`Shell>`）、GRUB 是否报 `error:`/`grub>`、
以及固件是否被 `-bios` 正确加载。

注意：
- 命令不联网（`-nic none`）、不用 kexec/BMC、不改宿主；测试机目录放 `/home/m1-vm/`。
- 首次启动 UEFI 固件可能耗时数十秒（TCG）；`TIMEOUT=240` 足够。
- 试验机 QEMU 路径以现有 `/home/m1-vm/qemu-9.1-install/` 为准；若路径变化，
  改 `QEMU=` 即可。不要用系统自带 QEMU 8.2（ADR 0004）。
- 本测试只验证“固件→GRUB→Linux 6.8→initramfs”启动链；不验证磁盘安装、
  目标系统 rootfs、`grub-install` 写 ESP/NVRAM 或重启持久化（M4b）。

### 7.4 备选/扩展测试

- 备选 ESP：`artifacts/esp.img`（64 MiB；内含定制
  `/EFI/BOOT/BOOTLOONGARCH64.EFI` 与 `/EFI/BOOT/grub.cfg`）。
- 另一条 QEMU 启动路径（m4-live 正在研究）：ISO/El Torito。注意 QEMU 9.1
  LoongArch `virt` 设了 `mc->no_cdrom = 1`，直接 `-cdrom` 不可用；
  可考虑 virtio-scsi + `scsi-cd` 或把 ISO 内容放到 ESP/磁盘；
  本报告已验证的路线是 **ESP 作为 virtio-blk 磁盘**，不依赖光驱。
- NVRAM/efibootmgr：需要后续确定 `QEMU_VARS.fd`/pflash 变量存储用法并测试
  重启后 BootOrder；本 QEMU 固件包提供 `QEMU_VARS.fd`（16 MiB），本次未用。
- Secure Boot：首版不做；不要以 `-D SECURE_BOOT_ENABLE` 的固件替代本测试固件。

## 8. 固件来源与可选后续

### 8.1 当前测试夹具

`QEMU_EFI.fd` 来自 Debian 包 `qemu-efi-loongarch64_2025.02-8+deb13u1_all.deb`
（包 SHA256 `2a1bd3b0...68f0633`），解包后位于 `tools/edk2-fw/...`；
`QEMU_VARS.fd` 未使用。它只用于 QEMU 测试，**不进入最终仓库、目标 rootfs 或 ISO**。
`m4-live` 也独立取到同一版本并确认它能在 QEMU 9.1 TCG 下进入 UEFI Shell 2.2。

### 8.2 从源码构建固件（若要求严格 provenance）

EDK2 上游 `OvmfPkg/LoongArchVirt`（`LoongArchVirtQemu.dsc`）是 QEMU virt 的
LoongArch UEFI 平台；上游 Readme 给出在 x86 Linux 上交叉构建的步骤：
`git clone --recurse-submodule` edk2、`source edksetup.sh`、`make -C BaseTools`、
`build -a LOONGARCH64 -t GCC -p OvmfPkg/LoongArchVirt/LoongArchVirtQemu.dsc`，
产物 `FV/QEMU_EFI.fd`。本次**未执行**；需要 edk2 源码/submodules、BaseTools 和
`iasl`（宿主未安装），工作量和网络占用另计。若项目要求所有测试输入来自
Ubuntu Noble 构建，建议另立“EDK2 LoongArchVirt 固件测试夹具”任务（不由本报告
在 GRUB 任务中顺手完成）。

### 8.3 建议决策（lead）

- **最小路线（推荐先做 M4a）**：接受 Debian edk2 2025.02 作为 test-only 固件夹具，
  只用于 QEMU 测试，明确不进入交付物；并在报告中记录来源/哈希。这样 GRUB/内核/
  live/安装器任务不被固件源码构建阻塞。
- **严格路线**：在 M4 前另排 EDK2 源码构建，产出项目自建 `QEMU_EFI.fd`；
  本报告的 GRUB 产物与测试命令不变，只需替换 `FIRMWARE` 路径。
- 无论哪条路线，Secure Boot 首版不做；不把 shim/签名纳入 M4a 验收。

## 9. 打包/交付计划（最小）

### 9.1 已具备（本地原型）

- 补丁后的 Ubuntu 2.12 `grub-efi-loong64-bin` 文件布局与元数据可由
  Ubuntu `debian/control` 正确生成（Architecture `loong64`、`Efi-Vendor: ubuntu`、
  模块目录 `loongarch64-efi`、monolithic 目录）。
- 已产出两个原型 `.deb` 与可启动的 ESP/EFI 镜像；这些已足以支撑 M4a QEMU 冒烟
  以及 `m4-live` 的 ESP/ISO 装载实验（它已通过 `scripts/bootstrap/build-m4-grub-efi.sh`
  使用 `data/processed/m4-grub/build-effi/grub-core` 与宿主
  `/usr/bin/grub-mkimage` 生成自己的 live EFI/ESP）。

### 9.2 仍需构建/验证（M4b 及最终仓库）

1. **目标架构 utilities 包**：`grub-common`、`grub2-common`（loong64）
   - 前者含 `grub-mkimage`、`grub-probe`、`grub-mkconfig`、`grub-editenv` 等；
     后者含 `grub-install`/`grub-reboot`/`grub-set-default`/hooks 等。
   - 依赖目标库/头文件：`libfreetype-dev`、`libefivar-dev`、`libefiboot-dev`、
     `libfuse3-dev`、`libdevmapper-dev`、`liblzma-dev`（已有构建产物），运行时对应
     `libfreetype6`、`libefivar1t64`、`libefiboot1t64`、`libfuse3-3`、
     `libdevmapper1.02.1`、`liblzma5`。需从 Ubuntu Noble 源码为 loong64 构建并放入
     目标 sysroot/仓库（本次未改共享 sysroot）。
   - 构建方式二选一：(a) 在 loong64 原生/qemu-user chroot 中构建（依赖齐全后最接近
     Ubuntu 打包语义）；(b) 给 `debian/rules` 加跨编译补丁（区分 host/target CC，
     并用 qemu-user 执行构建期 `grub-mkimage`/`grub-mkfont`，设置
     `QEMU_LD_PREFIX` 指向目标 sysroot）。需实际验证。
2. **`grub-efi-loong64` 元包**：由 Ubuntu `debian/rules` 的 `install/grub-efi-loong64`
   生成 maintainer scripts（postinst/ucf 等）、bug 脚本、docs、目录；
   依赖 `grub2-common`、`grub-efi-loong64-bin`、`ucf`。需要目标
   `grub2-common` 与完整 rules 流程；本次未产出。
3. **`grub-install` 验证**（依赖 1）：
   - 预期命令（尚未执行）：`grub-install --target=loongarch64-efi
     --efi-directory=<ESP> --bootloader-id=ubuntu --removable`，以及
     `--no-nvram`；应把 `/EFI/BOOT/BOOTLOONGARCH64.EFI` 与
     `/EFI/ubuntu/grubloongarch64.efi` 写入 ESP，并在可写 NVRAM 时创建/更新
     `ubuntu` 启动项（QEMU 变量盘需先解决）。
   - 补丁已补齐 `efi_suffix`/`efi_suffix_upper`（否则 removable 路径报 bug）；
     `postinst` target=`loongarch64-efi`；这些只做了编译/静态验证，
     未运行 loong64 `grub-install`。
4. **工厂镜像签名/发布**：首版不做 Secure Boot；不创建 `-signed` 包。
   `debian/changelog` 版本条目与仓库纳入由 lead 决定。
5. **依赖补齐清单（按 Ubuntu Noble 版本参考）**：`efivar 38-3.1build1`
   （libefivar/libefiboot dev+runtime）、`freetype 2.13.2+dfsg-1ubuntu0.2`、
   `fuse3 3.14.0-5build1`、`lvm2 2:1.02.185-3ubuntu3`、已有 `xz-utils`；
   宿主 `liblzo2-dev`（或等价 minilzo 供给）与 `xfonts-unifont`。
   这些是 M2/M3 依赖构建或额外 M4a follow-up 的工作项，不属于本报告的已完成项。

### 9.3 推荐的最小交付顺序

1. **现在**：lead 在试验机复跑本报告第 7 节 QEMU 测试（三个文件 + 现有 QEMU 9.1），
   记录 `M4_GRUB_QEMU_OK`。
2. 将原型 `grub-efi-loong64-bin` 纳入 M4a 证据（注意它不是完整仓库包；
   正式仓库包等 9.2 依赖构建后由完整 `debian/rules` 产出）。
3. 并行启动目标 `efivar`/`freetype`/`fuse3`/`lvm2` 依赖构建，随后按 9.2 构建
   `grub-common`/`grub2-common`/`grub-efi-loong64` 并验证 `grub-install`。
4. 再做 M4b 的安装器/ISO 及 NVRAM/重启验收；Secure Boot 单独立项。

## 10. 阻塞、风险与未完成项（明确）

| 项 | 状态 | 影响/下一步 |
|---|---|---|
| Ubuntu `debian/rules` 跨编译 | **未解决** | 直接 `dpkg-buildpackage -a loong64` 不支持本环境；需补 rules 或 qemu-user chroot 原生构建 |
| 目标 grub 依赖库（freetype/efivar/efiboot/fuse3/devmapper） | **未构建**（仅 liblzma 可见） | 阻塞目标 `grub-common`/`grub2-common`/`grub-efi-loong64` |
| `grub-efi-loong64` 元包/maintainer scripts | **未构建** | 安装器 `apt install grub-efi-loong64` 尚不可用 |
| `grub-install` loong64 运行验证（NVRAM/removable） | **未做** | M4b 前必须；静态补丁已就绪 |
| QEMU NVRAM 持久化（QEMU_VARS.fd/pflash） | **未验证** | M4b 重启验收需要；当前 `-bios` 仅够首次启动 |
| UEFI 固件 provenance | **需决策** | 当前 Debian 2025.02 仅测试夹具；严格来源需另建 EDK2 源码构建或另取 Loongson 固件（不进入最终仓库） |
| ISO/El Torito 启动 | 不在本任务验证（`m4-live` 负责） | QEMU 9.1 virt 无 CD-ROM；本报告 ESP-disk 路径已通 |
| Secure Boot / shim | 明确不做（首版） | 无 loong64 shim；不生成 signed 包 |
| Ubuntu changelog/版本 | **未加** | lead 决定版本号与仓库纳入 |
| 宿主缺 `liblzo2-dev`、`xfonts-unifont`、`mtools`、`xorriso` | 已有工作区级 workaround（见 2.5） | 正式构建需补齐/用项目可接受方式提供 |
| `patches/grub2/README.md` 状态过时 | 未改（非 docs 但按分工未动） | lead 可更新为“已构建且本地 QEMU/UEFI 通过” |

## 11. 约束遵守与交接

- **未** SSH/使用龙芯主机，**未** 运行 kexec/BMC，**未** 安装/删除宿主包，
  **未** 修改宿主 `/etc`/`/usr`/`/boot`，**未** 修改共享
  `target-sysroot`/`target-shlibs.local`，**未** 做 git 提交，
  **未** 修改 README/docs。所有持久写仅位于：
  `data/processed/m4-grub/`（git 忽略）、`reports/work/m4-grub-*`（本报告及日志/校验和）、
  `scripts/test/qemu-m4-grub-uefi.sh`（新测试脚本）和 `/tmp` 临时日志。
- `m4-live` 已确认可使用：
  `data/processed/m4-grub/build-effi/grub-core/`（含 `moddep.lst`/`fs.lst`/
  `command.lst`/`partmap.lst`/`terminal.lst`/`modinfo.sh`）作为
  `grub-mkimage -O loongarch64-efi -d` 模块目录；
  `data/processed/m4-grub/build-effi/grub-mkimage` 或宿主 `/usr/bin/grub-mkimage`
  均可；`grub-efi-loong64-bin` 预期安装目录
  `/usr/lib/grub/loongarch64-efi/`；EFI 可移动路径文件名为
  `/EFI/BOOT/BOOTLOONGARCH64.EFI`（`efi_suffix_upper=LOONGARCH64`）。
  `m4-live` 的 `scripts/bootstrap/build-m4-grub-efi.sh` 已按此默认路径消费。
- 交接给 lead 的下一步：按第 7 节在试验机 QEMU 复跑并回填结果；决定固件来源路线；
  决定是否补 rules 跨编译 + 启动目标依赖构建；更新 `patches/grub2/README.md`
  与 docs/README 状态（由 lead 执行）。
