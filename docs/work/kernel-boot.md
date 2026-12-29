# T2 审计报告：Ubuntu Noble Linux 6.8 loong64 内核与启动链

> 任务：T2（M1 准备期，不依赖龙芯服务器开机）
> 第二轮：T8（按 ADR 0002 更新配置并推进 linux-loong / linux-meta-loong 打包骨架）
> 负责人：`kernel-boot-eng`
> 完成日期：2026-12-26（Asia/Shanghai）
> 基线：Ubuntu Noble `linux` 6.8.0-31.31 与 6.8.0-163.163；
> 参考：Linux 上游 6.8、Loongson 维护分支、Debian sid `linux` 7.3.11-1、
> Ubuntu/Debian GRUB、systemd-boot、shim。
>
> **状态说明**：本文所有“已核实”均指 2026-12-26 对本工作区下载/解包的官方源码、
> 官方包索引和补丁文本做了直接检查，或在本机对补丁做 `patch` 应用检查。
> 除特别注明外，**没有在龙芯真机上构建/启动验证**；QEMU 也未作为本任务验收条件。
> 配置草案和补丁草稿均标注“未在真机验证”。

## 1. 结论摘要（TL;DR）

1. **Ubuntu Noble 的 `linux` 6.8 源码没有 loong64 内核打包支持**：
   - 源码包 `Architecture` 字段（Sources 索引）为 `all amd64 armhf arm64 ppc64el s390x i386 riscv64`，无 `loong64`；
   - `debian.master/config/annotations` 的 `# ARCH:` 行无 `loongarch`/`loong64`，
     且 14,991 个 policy 条目中 **loong64 策略数为 0**（riscv64 为 9,879）；
   - `debian.master/rules.d/` 没有 `loong64.mk`；
   - `debian/control` 的 `linux-libc-dev`、`linux-tools-6.8.0-163` 等显式架构列表无 `loong64`；
   - `debian/scripts/misc/kernelconfig` 的架构映射没有 `loong64 -> loongarch`；
   - `debian/rules.d/0-common-vars.mk` 的 `GCC_BUILD_DEPENDS` 没有 `gcc-13-loongarch64-linux-gnu [loong64] <cross>`。
2. **内核源码不是从零移植**：Linux 6.8 已有 `arch/loongarch/`（LA464/LA664 的 CPU probe、
   EFI stub、EFI zboot、ACPI、KVM、e1000/igb/r8169、AHCI/NVMe 等驱动）。
   缺的是 Ubuntu 的**内核配置与打包**，不是 CPU 架构代码。
3. **已采纳的打包路线（ADR 0002）**：仿照 Noble 已有的 `linux-riscv` /
   `linux-meta-riscv` 模式，新建独立的 `linux-loong`（`debian.loong/`）+ `linux-meta-loong`；
   原 `linux` 源码只增加 `linux-libc-dev` 的 loong64 架构声明和构建资格（M1 W5 要求）。
   这样不会影响 Noble 现有 amd64/arm64 等架构的官方内核打包。
   T8 已产出 `patches/linux/0001-*.patch`（主 `linux`）、`0002-*.patch`
   （`linux-loong`）和 `0003-*.patch`（`linux-meta-loong`）以及应用脚本；
   T11 已用 `-d` 交叉构建出 `linux-loong` 的 image/modules/headers/buildinfo 与
   `linux-meta-loong` 的四个 meta `.deb`（未安装，见第 10 节）；主 `linux` 的
   `linux-libc-dev` 草案 `.deb` 见第 4 条。
4. **配置草案（ADR 0002 更新）**：以 6.8 上游 `arch/loongarch/configs/loongson3_defconfig`
   为基线，叠加 `patches/linux/loong64-minimal.fragment`（LBT、DEVTMPFS_SAFE；
   **M1 关闭 MODULE_SIG 与 LOCKDOWN**；不嵌入 Canonical 证书）。已用 Ubuntu
   6.8.0-163.163 源码 + `loongarch64-linux-gnu-gcc-13` 生成 `.config`，并用
   Ubuntu annotations 工具导入、`--check` 通过（`check-config: all good`）；
   早先版本已交叉编译 `vmlinuz.efi + modules` 成功（退出码 0，971 个 `.ko`），
   但该二进制对应旧配置（启用签名/lockdown）；M1 配置（关闭签名/lockdown）的
   重建结果见 4.3 节。
   **内核仅交叉编译通过；均未 QEMU/真机启动验证**。
   另外，主 `linux` 源码（打 0001 补丁后）已用
   `dpkg-buildpackage -b -a loong64 --build-profiles=stage1 -d -uc -us`
   构建出 `linux-libc-dev_6.8.0-163.163_loong64.deb`（2.3 MiB，1,016 个文件，
   `Architecture: loong64`；**未安装**；`-d` 跳过了 Build-Depends 检查，
   因此是草案构建，不是干净的 buildd 结果）。
   `linux-loong` 的 image/modules/headers/buildinfo `.deb` 与 `linux-meta-loong`
   的四个 meta `.deb` 也已用 `-d` 交叉构建成功（见第 10 节）。
5. **GRUB 2.12 上游已含 `loongarch64-efi` 平台代码**，但 Ubuntu Noble 的 grub2 打包
   （2.12-1ubuntu7.3）没有 `grub-efi-loong64`；并且 Ubuntu 的两个下游补丁遗漏了
   loong64：
   - `ubuntu-install-signed.patch` 没有为 `GRUB_INSTALL_PLATFORM_LOONGARCH64_EFI`
     设置 `efi_suffix`（安装可移动介质时会报 “You've found a bug”）；
   - `secure-boot/efi-use-peimage-shim.patch` 没有在 peimage 模块中启用
     `loongarch64_efi`，也没有识别 `GRUB_PE32_MACHINE_LOONGARCH64`。
   已产出补丁草稿 `patches/grub2/`；在原始 2.12 源码上应用打包补丁和完整 187 个
   Debian/Ubuntu quilt 补丁系列后，三处改动均成功落地（仅 `patch` 级验证，未编译 GRUB）。
   Debian 的 **2.12-9+deb13u4** 打包已包含完全相同的 loong64 改动，可作直接参照。
6. **systemd-boot**：systemd 255.4 上游 `src/boot/efi/meson.build` 的 `efi_arch` 映射
   已包含 `loongarch64`；Noble 的 `systemd-boot`/`systemd-boot-efi` 架构列表没有
   `loong64`，且 `python3-pyelftools` Build-Depends 架构列表没有 `loong64`，导致当前
   loong64 构建不会产生 systemd-boot EFI 文件。Debian 257.2-2 已启用 loong64 UEFI，
   可作为改动清单模板。该改动属于 systemd 打包，不在本任务写入范围，应交给
   `seccomp-systemd-eng` / `lead` 排期。
7. **Secure Boot 当前不可行**：Ubuntu Noble `shim 15.8-0ubuntu1` 只有
   `Architecture: amd64 arm64`；上游 shim 15.8 也没有 loongarch 移植代码；
   Debian loong64 没有 `shim-signed` 二进制包（只有与架构无关的 `shim-signed-common`）；
   Ubuntu grub2 的 peimage 也不支持 loong64。M1 必须按“**不做 Secure Boot**”处理，
   或由用户明确要求后单独立项。
8. **启动链建议**：
   - M1 最小 rootfs 启动不阻塞在 GRUB 打包上：优先用 QEMU + `vmlinuz.efi`/内置
     initramfs 或目标机现有引导器（若机器已有 Debian GRUB）做 bring-up；
   - M2/M4 正式方案选 **GRUB 2.12 `grub-efi-loong64`**（应用 `patches/grub2/`），
     与 Debian loong64 的惯例一致；
   - `systemd-boot` 作为后续可选/备用方案，需先完成 systemd 打包适配和 UKI 集成验证；
   - Secure Boot 推迟，不在 M1 范围内。

## 2. 证据基线（版本与来源）

详细来源 URL、访问日期和本地路径/哈希见
[`docs/work/kernel-boot-evidence.md`](kernel-boot-evidence.md)。本节只列结论所依赖的版本：

| 对象 | 版本 | 检查内容/状态 |
|---|---|---|
| Ubuntu Noble `linux` 发布版 | 6.8.0-31.31 | 上游基线 6.8.1；`debian.master` 无 loong64 |
| Ubuntu Noble `linux` 更新版 | 6.8.0-163.163 | 上游稳定基线 6.8.12；仍无 loong64 |
| Linux 6.8 上游 | 6.8.0 | `arch/loongarch/configs/loongson3_defconfig`（965 行） |
| Ubuntu `linux-riscv` | 6.8.0-60.63.1 | 独立 `debian.riscv/`、`linux-meta-riscv` 的同源模式 |
| Debian sid `linux` | 7.3.11-1 | loong64 内核打包参考；`config/loong64/config` |
| Loongson 维护分支 | `chenhuacai/linux-loongson` `loongarch-next` | 当前 `configs/` 为 `loongson32_defconfig`、`loongson64_defconfig`；`loongson64_defconfig` 启用 16K 页、`CONFIG_EFI_ZBOOT=y` |
| Ubuntu Noble `grub2` | 2.12-1ubuntu7.3 | 无 `grub-efi-loong64`；两处下游补丁缺陷 |
| Debian sid `grub2` | 2.14-5 | 有 `grub-efi-loong64`（含 `-unsigned` 分包） |
| Debian/trixie `grub2` | 2.12-9+deb13u4 | 有 `grub-efi-loong64`；与 Ubuntu 同为 GRUB 2.12，补丁改动可直接对照 |
| Ubuntu Noble `systemd` | 255.4-1ubuntu8.19 | systemd-boot 架构列表无 loong64；上游源码支持 loongarch64 EFI |
| Debian sid `systemd` | 257.2-2 | changelog 明确 “Enable UEFI on loong64”；可作打包模板 |
| Ubuntu Noble `shim` | 15.8-0ubuntu1 | `Architecture: amd64 arm64`；上游无 loongarch |
| Debian sid `shim` | 16.1-2 | `Architecture: amd64 arm64`；loong64 无 `shim-signed` |

## 3. Ubuntu `linux` 6.8 内核打包审计

### 3.1 已核实的缺口 checklist

| 文件/位置 | 现状（6.8.0-31.31 / 163.163） | 新增 loong64 所需改动 |
|---|---|---|
| `debian.master/config/annotations` 头部 | `# ARCH: amd64 arm64 armhf ppc64el riscv64 s390x`，`# FLAVOUR` 无 loong64 | 若在 `linux` 主源码内加入：ARCH/FLAVOUR 加 loong64，并为最终 `.config` 的每个符号补 loong64 policy；若独立 `linux-loong`：在 `debian.loong/config/annotations` 头部写 `loong64` 并 `include` 共享 annotations，再导入全量 loong64 配置策略 |
| `debian.master/config/` 目录 | 只有 `annotations`、`README.rst`；源码目录无按架构的 config chunk | 不需要新增 `config.loong64` 之类 chunk；配置来自 annotations（Open: `config/README.rst` 明确“compile annotations”生成 .config） |
| `debian.master/rules.d/` | 无 `loong64.mk` | 新增 `loong64.mk`（见 3.3） |
| `debian.master/control.d/vars.generic` | `arch="amd64 armhf arm64 ppc64el s390x"` | 若主源码直接加 loong64 镜像：必须把 loong64 加入 `arch`；若独立 `linux-loong`：使用 `debian.loong/control.d/vars.generic`，`arch="loong64"` |
| `debian.master/control.stub.in` 的 Build-Depends | `pahole`、`clang-18`、`rustc`、`rust-src`、`rustfmt`、`bindgen-0.65` 等架构列表均无 loong64；`libnuma-dev`、`libunwind8-dev` 等也排除 loong64 | 仅当启用 tools/Rust/BTF 时需要逐项评估并添加；M1 最小内核（无 Rust/BTF、tools 关闭）可不改，但要在 M2 明确记录 |
| `debian/control` 的 `linux-libc-dev` | `Architecture: amd64 armhf arm64 i386 ppc64el riscv64 s390x` | 加 `loong64`（M1 W5 要求 `linux-libc-dev` 最终由 Ubuntu `linux` 源码构建） |
| `debian/control` 的 `linux-tools-6.8.0-163`、`linux-bpf-dev` | 无 loong64 | 若 `do_tools`/`do_bpf` 开启才需要；建议 M1 关闭，列出未来任务 |
| `debian/control` 的 cloud-tools | 仅 amd64/armhf（x86 特性） | 不需要 loong64 |
| `debian/rules.d/0-common-vars.mk` `GCC_BUILD_DEPENDS` | 无 `gcc-13-loongarch64-linux-gnu [loong64] <cross>`；生成的 `debian/control` 同样缺 | 添加交叉编译器条目（也供 `linux-riscv`/共享规则使用；只在 `<cross>` profile 且 host arch=loong64 生效） |
| `debian/scripts/misc/kernelconfig` | `case` 映射无 `loong64` | 加 `loong64) kern_arch="loongarch" ;;`（维护者 `genconfigs`/`updateconfigs` 目标需要） |
| `debian/rules` 的 `gcc`/`kmake` | `CROSS_COMPILE ?= $(DEB_HOST_GNU_TYPE)-`；`CC=$(CROSS_COMPILE)$(gcc)`；默认 `gcc-13` | 交叉构建用 `loongarch64-linux-gnu-gcc-13`；原生构建需要先有 loong64 的 `gcc-13` 包（T1/W2 范围） |
| `linux-libc-dev` 之外的架构相关二进制包 | 由 `vars.generic` 的 `arch` 和 flavour stake 生成 | 独立 `linux-loong` 使用自己的 `vars.generic` 即可，不动主 `linux` 的其他 flavour |
| `debian/rules.d/2-binary-arch.mk` | `install-arch-headers` 使用 `headers_install`；镜像安装用 `kernel_file`/`install_file` | `linux-loong` 需要设置 `build_image=vmlinuz.efi`、`kernel_file=arch/loongarch/boot/vmlinuz.efi`、`install_file=vmlinuz`；与 Debian 的 `IMAGE_FILE` 一致 |

### 3.2 annotations 和 config-check 的关键陷阱（已核实）

`debian/scripts/misc/kconfig/run.py` 的 `do_check()` 会把最终 `.config` 的每个符号与
annotations 中该 arch/flavour 的策略比较；如果某符号在 loong64 没有 policy，`expected`
被当作 `"-"`，而实际配置是 `y/m/字符串`，因此会报
`check-config: ... changed from - to ...` 并失败。也就是说：

- **不能只加几行 loong64 覆盖**就通过 Ubuntu 的 `config-prepare-check-*`；
- 必须为最终 `.config` 中出现的每个符号建立 loong64 policy，或显式设置
  `do_skip_checks=true`（仅建议用于 M1 初次冒烟构建）；
- 已在本地验证：
  - 创建 `loong64` annotations（`# ARCH: loong64`、`# FLAVOUR: loong64-generic`、
    `include "../../debian.master/config/annotations"`）；
  - 对本任务生成的 `.config` 执行
    `python3 debian/scripts/misc/annotations -f ... --arch loong64 --flavour generic --import <config>`；
  - 再执行 `--check`，输出 `check-config: all good`（rc=0）。
  - 导入结果 6,056 行、约 413 KiB（5,774 条 loong64 policy，含 Ubuntu 工具自动插入的 `TODO: update note`
    占位 note；本任务的脚本默认在导入后删除这些占位 note；删除后 `--check` 仍通过）。
- 本任务提供的生成/导入脚本：
  - `patches/linux/scripts/gen-loong64-config.sh`
  - `patches/linux/scripts/import-loong64-annotations.sh`
  - 生成物快照：`patches/linux/config/loong64-draft.config`、
    `patches/linux/config/loong64-annotations.draft`。

### 3.3 `loong64.mk`（最终骨架见 `patches/linux/linux-loong/debian.loong/rules.d/loong64.mk`）

下面的内容为**草案**，尚未执行完整 deb 构建：

```make
human_arch     = LoongArch
build_arch     = loongarch
defconfig      = loongson3_defconfig
flavours       = generic
build_image    = vmlinuz.efi
kernel_file    = arch/$(build_arch)/boot/vmlinuz.efi
install_file   = vmlinuz

vdso           = vdso_install
no_dumpfile    = true

# M1: no modules-extra split, no DTBs (Loongson-3 uses ACPI), no tools
do_extras_package         = false
do_dtbs                   = false
do_tools                  = false
do_tools_common           = false
do_tools_usbip            = false
do_tools_cpupower         = false
do_tools_perf             = false
do_tools_perf_jvmti       = false
do_tools_perf_python      = false
do_tools_bpftool          = false
```

说明：

- 6.8 的 `arch/loongarch/Makefile` 在 `CONFIG_EFI_STUB=y` + `CONFIG_EFI_ZBOOT=y` 时
  `KBUILD_IMAGE` 是 `arch/loongarch/boot/vmlinuz.efi`；因此 `build_image` 必须用
  `vmlinuz.efi`，不能照搬 riscv64 的 `Image`。
- `linux-libc-dev` 由主 `linux` 源码构建（ADR 0002）；6.8.0-163 中旧的
  `do_libc_dev_package` 变量已被移除，`debian/rules` 只在 `src_pkg_name == linux`
  时包含 `debian/control.d/linux-libc-dev.stub`，因此 `linux-loong` 不会产出
  `linux-libc-dev`，不需要额外变量。
- `do_flavour_image_package`、`do_flavour_header_package`、`do_common_headers_indep`
  保持默认 true，以产出 `linux-image-6.8.0-163-generic`、
  `linux-headers-6.8.0-163-generic` 和 `linux-loong-headers-6.8.0-163`。
- `do_tools=false` 是 M1 最小化的取舍；loong64 的 perf/cpupower/bpftool 上游大多
  支持，但用到的依赖和架构列表尚未审计，列为 M2 任务。
- M1 可以先 `do_dtbs=false`（Loongson 3 系列服务器以 ACPI 启动）；若目标主板/固件
  走设备树，需改为 true 并验证。

### 3.4 两种内核源码组织方案

**方案 A（推荐）：独立 `linux-loong` + `linux-meta-loong`**

- 以 Ubuntu Noble 的 `linux` 6.8 源码（或 `linux-riscv` 的打包骨架）为基线，
  新增 `debian.loong/`，`DEBIAN=debian.loong`；
- `debian.loong/` 的关键文件从 `debian.riscv/` 演化：
  - `config/annotations`（本任务已生成 loong64 全量策略草案）
  - `rules.d/loong64.mk`（见 3.3）
  - `control.d/vars.generic`（`arch="loong64"`，bootloader 待 grub 包落地后填
    `grub-efi-loong64`）
  - `control.stub.in`、`control.d/flavour-control.stub`（从 riscv 骨架保留所需
    镜像/模块/headers package；云工具等 x86 专属包不需要）
  - `changelog`（`Source: linux-loong`；ABI 与主 `linux` 6.8.0-163.163 同步。
    Ubuntu 的 `linux-riscv` 使用独立 upload 号，例如 `6.8.0-60.63.1`；
    loong 可按同样惯例使用 `6.8.0-163.163.1` 或在首批自建包中直接从
    `6.8.0-163.163` 起步；具体版本号由 lead/构建农场统一约定）
- 主 `linux` 源码只做最小增量：`debian.master/rules.d/loong64.mk`（只构建
  `linux-libc-dev`，镜像相关开关关闭）+ `linux-libc-dev`/相关 stub 的 loong64
  架构声明 + 交叉编译器 Build-Depends + `kernelconfig` 映射；
- `linux-meta-loong` 从 `linux-meta-riscv` 的 `debian/` 骨架派生，建议产出
  `linux-image-loong64`、`linux-headers-loong64`、`linux-loong64`（可选
  `linux-tools-loong64`）。
- 优点：与 Ubuntu 现有 riscv64 惯例一致；不触碰官方 `linux` 的共享 annotations
  和 flavour 生成逻辑；loong64 专属配置可以整体放进 `debian.loong`。
- 成本：需要维护两个源码包并保持版本/ABI 同步；meta 包命名需要 lead 决定。

**方案 B：直接向主 `linux` 源码加 loong64**

- 修改共享 `debian.master/config/annotations`（ARCH/FLAVOUR + 为全部目标符号加
  loong64 policy，等于把本任务的 5,774 条 loong64 策略合入共享文件）；
- 新增 `debian.master/rules.d/loong64.mk`，把 loong64 加入
  `debian.master/control.d/vars.generic` 的 `arch`，以及 `linux-libc-dev`、
  `linux-tools-*`、`linux-bpf-dev` 等架构列表；
- 更新 `linux-meta` 的 `control.d/generic` 等架构列表；
- 优点：包的来源少，版本天然同步；缺点：对 Noble 共享打包的侵入更大，
  每次官方 `linux` 更新都可能冲突，且 `linux-image-generic` 等 meta 包的
  跨源同名需要额外确认。M1 阶段不建议。

> ADR 0002 已决策：采用方案 A；`linux-libc-dev` 由主 `linux` 产出；meta 包采用
> Debian 风格 `linux-image-loong64`/`linux-headers-loong64`/
> `linux-modules-loong64`/`linux-loong64`。T8 的打包骨架按此实现。

### 3.5 T8 新增：linux-loong / linux-meta-loong 打包骨架

已产出（均为**草案**，仅打包文件级/静态验证；`linux-loong`/`linux-meta-loong`
**未构建 `.deb`**；主 `linux` 的 `linux-libc-dev` 草案构建见下文）：

- `patches/linux/0001-main-linux-enable-libc-dev-loong64.patch`：主 `linux` 源码最小改动
  - `debian/control.d/linux-libc-dev.stub` 与生成的 `debian/control` 的
    `linux-libc-dev` 加 `loong64`；
  - `debian/rules.d/0-common-vars.mk` 的 `GCC_BUILD_DEPENDS` 与生成 control 加
    `gcc-13-loongarch64-linux-gnu [loong64] <cross>`；
  - 新增 `debian.master/rules.d/loong64.mk`（只构建 `linux-libc-dev` 和 arch-all
    包，镜像/模块交给 `linux-loong`）；
  - `debian/scripts/misc/kernelconfig` 加 `loong64) kern_arch="loongarch"`。
- `patches/linux/0002-create-linux-loong-source.patch`：在 0001 之上创建 `linux-loong`
  - 新增 `debian.loong/`：`config/annotations`（本任务的 5,900 行 M1 草案）、
    `control.stub.in`、`control.d/{vars.generic,flavour-control.stub}`、
    `rules.d/loong64.mk`、`changelog`、`copyright`、`modprobe.d`、`reconstruct` 等；
  - `debian/debian.env` 改为 `DEBIAN=debian.loong`；
  - 生成的 `debian/control` 替换为 `linux-loong` control；
  - M1 包：`linux-image-6.8.0-163-generic`、`linux-modules-6.8.0-163-generic`、
    `linux-headers-6.8.0-163-generic`、`linux-loong-headers-6.8.0-163`、
    `linux-image-6.8.0-163-generic-dbgsym`、`linux-buildinfo-6.8.0-163-generic`；
  - M1 刻意缩减 Build-Depends 为内核镜像/模块/headers 所需的最小集合
    （debhelper-compat、cpio、kmod、rsync、gawk、python3、flex、bison、bc、
    openssl、libssl-dev、zstd）；tools/perf/bpftool、Rust、BTF/pahole、dkms、
    doc 依赖留到后续阶段；
  - `debian.loong/control.d/flavour-control.stub` 去掉 M1 不构建的
    tools/cloud-tools 包；`bootloader="grub-efi-loong64"`。
- `patches/linux/0003-create-linux-meta-loong.patch`：创建 `linux-meta-loong`
  - 包：`linux-image-loong64`、`linux-headers-loong64`、
    `linux-modules-loong64`、`linux-loong64`（Debian 风格命名）；
  - Build-Depends-Arch：`linux-loong-headers-6.8.0-163`、
    `linux-headers-6.8.0-163-generic`。
- 审阅用副本：`patches/linux/linux-loong/debian.loong/`、
  `patches/linux/linux-meta-loong/debian/`。
- 应用脚本：`patches/linux/scripts/apply-linux-loong-packaging.sh`
  - `--mode main|loong|meta`；只修改指定目录，不安装宿主包、不运行
    `dpkg-buildpackage`；
  - loong 模式会自动复制 `debian.loong/changelog` 到 `debian/changelog`、
    创建空 `debian.loong/dkms-versions`、`chmod +x` copy-files，并运行
    `make -f debian/rules debian/control`。

**已做的打包文件级验证**（日志：
`data/processed/kernel-build/logs/linux-loong-packaging-static-20261226-144444.log`）：

- `main`：control 的 `linux-libc-dev` 与 `linux-libc-dev.stub` 含 `loong64`；
  交叉编译器条目存在；`debian.master/rules.d/loong64.mk` 存在；
- `loong`：`dpkg-parsechangelog` 解析出 `Source: linux-loong`、
  `Version: 6.8.0-163.163.1`；生成的 control 包含预期包名；
  `debian.loong/config/annotations --arch loong64 --flavour generic --export`
  可生成配置，且显示 `CONFIG_LOONGARCH=y`、`CONFIG_EFI_ZBOOT=y`、
  `CONFIG_PAGE_SIZE_16KB=y`、`CONFIG_CPU_HAS_LBT=y`、
  `# CONFIG_MODULE_SIG is not set`、`# CONFIG_SECURITY_LOCKDOWN_LSM is not set`；
- `meta`：生成的 control 含四个 `Architecture: loong64` meta 包。

**额外：`linux-libc-dev` `.deb` 草案构建（已核实）**：

在 `data/processed/kernel-build/main-linux-m1/linux-6.8.0-163`（Ubuntu linux
6.8.0-163.163 源码副本 + 0001 补丁）上执行：

```bash
DEB_BUILD_OPTIONS=parallel=4 dpkg-buildpackage -b -a loong64 \
  --build-profiles=stage1 -d -uc -us
```

退出码 0；产物：
`data/processed/kernel-build/main-linux-m1/linux-libc-dev_6.8.0-163.163_loong64.deb`
（2.3 MiB，1,016 个文件，`Architecture: loong64`，包含
`usr/include/loongarch64-linux-gnu/asm/{unistd,ptrace,sigcontext}.h` 与
`usr/include/linux/version.h`；sha256
`86dfc2040566f5b23099f091c6cca5da64beda3f0a5d9cde43e8ccd41b4695e1`）。
日志：`data/processed/kernel-build/logs/linux-libc-dev-deb-build.log`。
**该 `.deb` 未安装**；`-d` 跳过了 Build-Depends 检查（本机没有 loong64 的
`gcc-13`、`libnl-3-dev`、`libnl-genl-3-dev`），所以这是草案构建，不是干净的
buildd 结果。

T8 时尚未做 `linux-loong`/`linux-meta-loong` 的 `dpkg-buildpackage`；
**T11 已用 `-d` 交叉构建出两者的 `.deb`（见第 10 节）**，但仍未安装/升级、
未做 QEMU/真机启动。
`dpkg-checkbuilddeps -a loong64` 当前报告缺 `gcc-13`、`python3`、`libssl-dev`
（`linux-loong`）或 `gcc-13`、`libnl-3-dev`、`libnl-genl-3-dev`（主 `linux`
stage1）；meta 的干净构建需要 `linux-loong-headers-6.8.0-163` 和
`linux-headers-6.8.0-163-generic`（已由 linux-loong 产出，未安装）。

## 4. loong64 内核配置草案与生成方案

### 4.1 基线配置的事实

- Linux 6.8 上游 `arch/loongarch/configs/loongson3_defconfig` 共 965 行；
- 默认配置中已启用（本任务生成并检查）：
  - `CONFIG_LOONGARCH=y`、`CONFIG_64BIT=y`
  - `CONFIG_MACH_LOONGSON64=y`、`CONFIG_PAGE_SIZE_16KB=y`、`CONFIG_NR_CPUS=256`
  - `CONFIG_EFI=y`、`CONFIG_EFI_STUB=y`、`CONFIG_EFI_ZBOOT=y`
  - `CONFIG_ACPI=y`、`CONFIG_ACPI_SPCR_TABLE=y`、`CONFIG_ACPI_HOTPLUG_CPU=y`
  - `CONFIG_SMP=y`、`CONFIG_NUMA=y`、`CONFIG_KVM=m`
  - `CONFIG_MODULES=y`、`CONFIG_SECCOMP=y`、`CONFIG_SECCOMP_FILTER=y`
  - `CONFIG_EXT4_FS=y`、`CONFIG_XFS_FS=y`、`CONFIG_BLK_DEV_NVME=y`、
    `CONFIG_SATA_AHCI=y`、`CONFIG_R8169=y`
  - `CONFIG_SERIAL_8250_CONSOLE=y`、`CONFIG_DEVTMPFS=y`、`CONFIG_DEVTMPFS_MOUNT=y`
- 上游 defconfig **未启用** `CONFIG_MODULE_SIG`、`CONFIG_SECURITY_LOCKDOWN_LSM`、
  `CONFIG_CPU_HAS_LBT`；本草案 fragment 启用 `CONFIG_CPU_HAS_LBT` 与
  `CONFIG_DEVTMPFS_SAFE`。按 ADR 0002，M1 保持 `CONFIG_MODULE_SIG` 与
  `CONFIG_SECURITY_LOCKDOWN_LSM` 关闭（没有项目自管签名密钥；避免不可复现的自动密钥）。

### 4.2 本任务交付的配置草案

- `patches/linux/loong64-minimal.fragment`：在 `loongson3_defconfig` 之上增加：
  - `CONFIG_CPU_HAS_LBT=y`（Debian loong64 7.3.11 配置也启用；是否适用于 3A5000
    LA464 需真机/CPUCFG 确认）
  - `CONFIG_DEVTMPFS_SAFE=y`（Ubuntu 现有所有架构的 annotations 要求）
  - `CONFIG_MODULE_SIG`、`CONFIG_SECURITY_LOCKDOWN_LSM`、
    `CONFIG_SECURITY_LOCKDOWN_LSM_EARLY` 均不启用（ADR 0002；M2/M4 建立项目密钥
    管理后再评估启用）
  - `CONFIG_SYSTEM_TRUSTED_KEYS=""`、`CONFIG_SYSTEM_REVOCATION_KEYS=""`
    （明确不嵌入 Canonical 官方证书）
- 生成脚本：`patches/linux/scripts/gen-loong64-config.sh`，对
  6.8.0-163.163 源码运行后得：
  - `.config` 已用新 fragment 重新生成（7,250 行；快照 sha256
    `2f559f1a14beb6069c6d27d87004af89691d264cc1162b5e958b86fad9974439`）；
  - 关键检查项：`LOONGARCH`、`EFI_STUB`、`EFI_ZBOOT`、`PAGE_SIZE_16KB`、
    `MODULES`、`SECCOMP`、`DEVTMPFS`、`CPU_HAS_LBT` 为 `y`；
    `MODULE_SIG`、`SECURITY_LOCKDOWN_LSM`、`SECURITY_LOCKDOWN_LSM_EARLY` 为关闭；
  - 生成物快照：`patches/linux/config/loong64-draft.config`（2026-12-26 更新，
    对应 ADR 0002）；annotations 草案同步更新为 `loong64-annotations.draft`
    （5,900 行，5,754 条 loong64 policy）。
- 导入 annotations 的脚本：`patches/linux/scripts/import-loong64-annotations.sh`；
  已实测 `--import` 后 `--check` 返回 `check-config: all good`。
- **基线版本差异**：`6.8.0-31.31` 的 Makefile 基线是 6.8.1，`6.8.0-163.163`
  是 6.8.12；本任务在 163.163 上生成配置。31.31 上也能运行同一脚本，但
  options 集合会有差异，需重新导入 annotations（脚本可重跑）。

### 4.3 本次实际执行的交叉编译（已核实）

2026-12-26 在 amd64 宿主上用 Ubuntu Noble 交叉工具链
`loongarch64-linux-gnu-gcc-13`（13.3.0-6ubuntu2~24.04cross1）执行：

```bash
cd data/raw/work/kernel/linux-6.8.0-163
make -j12 ARCH=loongarch CROSS_COMPILE=loongarch64-linux-gnu- \
  CC=loongarch64-linux-gnu-gcc-13 HOSTCC=gcc-13 \
  O=build-loong64-draft vmlinuz.efi modules
```

- 退出码 0；生成 971 个 `*.ko`；
- `arch/loongarch/boot/vmlinuz.efi`：12 MiB，`file` 识别为
  `PE32+ executable (EFI application) LoongArch 64-bit`；
  sha256 `b94d6cf0ad9a90c375026b26693b364adfc9426adcbd72f5ea1e7941a84187d8`；
- 说明：这只是**交叉编译验证**，没有构造 `linux-loong` deb、没有 initramfs/rootfs
  集成、没有 QEMU 启动、没有 Loongson 真机启动。

**M1 配置重建（-j4）**：在 ADR 0002 更新 fragment 后，用
`data/processed/kernel-build/loong64-config-check/.config` 覆盖
`build-loong64-draft/.config` 并执行 `make -j4 ... olddefconfig vmlinuz.efi modules`。
日志：`data/processed/kernel-build/logs/kbuild-m1-j4.log`。结果：`build_rc=0`；
生成 972 个 `*.ko`；`vmlinuz.efi` 为 12 MiB PE32+ LoongArch EFI 应用，sha256
`2ab028fad929ecfd89018212e57efb6eb599c218aae8f86e7b911c0db0c732da`。
构建后的 `.config` 与快照一致（sha256 `2f559f1a...`）。M1 配置关闭了
`MODULE_SIG`/`LOCKDOWN`；旧配置遗留的 `certs/signing_key.pem` 已从构建目录删除，
M1 不再生成自动签名密钥。

**linux-libc-dev 核心步骤（headers_install）**：2026-12-26 执行
`make ARCH=loongarch CROSS_COMPILE=loongarch64-linux-gnu- CC=loongarch64-linux-gnu-gcc-13
HOSTCC=gcc-13 O=... INSTALL_HDR_PATH=data/processed/kernel-build/headers-loong64
headers_install`，退出码 0；输出 `include/linux/version.h` 为 6.8.12，
`include/asm/` 为 LoongArch 头文件（38 个）。日志：
`data/processed/kernel-build/logs/headers-install-20261226-144504.log`。
这验证了 `linux-libc-dev` 的头文件生成路径，但**没有构建 `.deb`**。

### 4.4 与 Debian loong64 7.3.11 的对照（仅参考，不直接套用）

从 `linux-config-7.3_7.3.11-1_loong64.deb` 解出
`/usr/src/linux-config-7.3/config.loong64_none_loong64.xz` 后核实（限定为打包参考，
Debian 内核 7.3.11 远新于 Noble 6.8）：

- Debian `debian/config/loong64/config` 显式启用：
  `CONFIG_DMI=y`、`CONFIG_EFI=y`、`CONFIG_EFI_STUB=y`、`CONFIG_EFI_ZBOOT=y`、
  `CONFIG_SMP=y`、`CONFIG_NR_CPUS=64`、`CONFIG_NUMA=y`、
  `CONFIG_CPU_HAS_LSX=y`、`CONFIG_CPU_HAS_LASX=y`、`CONFIG_CPU_HAS_LBT=y`、
  `CONFIG_KVM=y`、`CONFIG_ACPI_*`、`CONFIG_SERIAL_8250_CONSOLE=y` 等；
- Debian 生成的 `.config` 中 `CONFIG_PAGE_SIZE_16KB=y`、`CONFIG_EFI_ZBOOT=y`、
  `CONFIG_MODULE_SIG=y`、`CONFIG_SECURITY_LOCKDOWN_LSM=y`、
  `CONFIG_MODULE_SIG_SHA256=y`、`CONFIG_R8169=m`；
- Debian `rules.gen` 对 loong64 使用：
  `KERNEL_ARCH='loongarch'`、`IMAGE_FILE='arch/loongarch/boot/vmlinuz.efi'`、
  `KCONFIG='debian/config/config debian/config/loong64/config'`，
  元包名为 `linux-image-loong64`、`linux-headers-loong64`、
  `linux-modules-loong64`；
  这些是本项目 `linux-loong` 打包设计和镜像文件名的主要参照。
- Debian 的 `loong64` 配置并未强制 4K 页；其生成配置是 16K 页，与上游 Loongson
  defconfig 相同。**不能用 4K 页假设编写用户态/安装器测试**。

### 4.5 Loongson 维护分支与已知硬件限制

- M0 引用的 `https://github.com/loongson/linux` 在 2026-12-26 返回 HTTP 404；
  当前可用的官方维护树是
  `https://git.kernel.org/pub/scm/linux/kernel/git/chenhuacai/linux-loongson.git`
  （`loongarch-next` / `master` 分支）。
- 该树当前 `loongarch-next` 的 `arch/loongarch/configs/` 已是
  `loongson32_defconfig`、`loongson64_defconfig`（6.8 里叫 `loongson3_defconfig`）；
  `loongson64_defconfig` 启用 16K 页、`CONFIG_NR_CPUS=2048`、`CONFIG_EFI_ZBOOT=y`。
  说明 6.8 之后 Loongson 默认配置还在调整，**6.8 的配置不能直接当长期最终值**。
- 6.8 不包含 `loongson_edac`（M0 记录其进入 6.14 合并队列，支持 3A5000/3C5000/
  3D5000/3A6000/3C6000）；若 M1/M2 要 ECC/RAS 报告，需要回移植或升级内核基线。
- 3C6000 系列（LA664）与 3A5000/3C5000/3D5000（LA464）的板级/固件/外设差异未定；
  内核配置不能在没有目标机器信息时最终确定。

## 5. 启动链审计

### 5.1 GRUB 2.12 上游代码（已核实）

Ubuntu `grub2_2.12.orig.tar.xz`（上游 2.12）中直接存在：

- `configure.ac`：`loongarch64) target_cpu=loongarch64`，
  `--with-platform=efi` 时自动选 `platform=efi`，支持 `loongarch64-efi`；
- `grub-core/Makefile.core.def`：`loongarch64_efi_cflags/ldflags/stripflags`、
  `kern/loongarch64/efi/startup.S`、`kern/loongarch64/efi/init.c`、
  `loader/efi/linux.c` 等；
- `grub-core/kern/loongarch64/{cache.c,cache_flush.S,dl.c,dl_helper.c}`、
  `include/grub/loongarch64/*`、`grub-core/lib/loongarch64/setjmp.S`；
- `util/grub-install.c` 已处理 `GRUB_INSTALL_PLATFORM_LOONGARCH64_EFI`
  和 `loongarch64-efi` target 名称；
- 上游测试脚本使用 `qemu-system-loongarch64`。
- 结论：**平台代码不是阻塞项**；阻塞在 Ubuntu 打包/下游补丁。

### 5.2 Ubuntu Noble grub2 打包（2.12-1ubuntu7.3）缺口

已核实：

- `debian/rules` 的 `REAL_PACKAGES`、`COMMON_PLATFORM`、configure/build/install
  列表和 `PLATFORM_PACKAGES` 都没有 `grub-efi-loong64`；
- `debian/control` 无 `grub-efi-loong64*` package stanza；`grub-efi` 的
  `Architecture` 和 `Depends` 无 loong64；`grub2-common`/`grub-theme-starfield`
  架构列表无 `any-loong64`；`squashfs-tools`、`libefiboot-dev`、`libefivar-dev`
  Build-Depends 无 loong64；
- `debian/postinst.in` 的 EFI 分支和 target 映射无 `grub-efi-loong64`/
  `loongarch64-efi`；
- `debian/patches/ubuntu-install-signed.patch`：设置 `efi_suffix` 的 switch
  没有 `GRUB_INSTALL_PLATFORM_LOONGARCH64_EFI`，且后续将 `efi_file` 改成
  `xasprintf("BOOT%s.EFI", efi_suffix_upper)`，因此 removable 安装时
  `efi_suffix == NULL` 会触发 `grub_util_error("You've found a bug")`；
- `debian/patches/secure-boot/efi-use-peimage-shim.patch` 中的 `peimage`
  模块仅 `enable` arm/arm64/i386/x86_64/riscv32/riscv64，且
  `peimage.c` 的 `machines[]` 不含 `GRUB_PE32_MACHINE_LOONGARCH64`。
  非 Secure Boot 启动通常由固件 `LoadImage` 装载内核，所以这不阻塞普通启动，
  但会阻塞 shim/签名链。

### 5.3 Debian 可借鉴点

- Debian **2.12-9+deb13u4**（trixie，GRUB 版本与 Ubuntu Noble 完全相同）已有：
  - `grub-efi-loong64-bin`、`grub-efi-loong64-unsigned`、
    `grub-efi-loong64-dbg`、`grub-efi-loong64` 包；
  - `rules` 的 `COMMON_PLATFORM := efi-loong64`、`SB_PLATFORM := loongarch64-efi`、
    `SB_EFI_NAME := loongarch64`、configure/build/install/PLATFORM_PACKAGES 条目；
  - `install-signed.patch` 中 `efi_suffix = "loongarch64"` /
    `efi_suffix_upper = "LOONGARCH64"`；
  - `secure-boot/efi-use-peimage-shim.patch` 中 `enable = loongarch64_efi` 与
    `GRUB_PE32_MACHINE_LOONGARCH64`。
- Debian 2.14-5 进一步保持相同结构（含 `-unsigned` 分包）。
- Ubuntu 与 Debian 的差异：Ubuntu 2.12 把 monolithic EFI 镜像放在
  `grub-efi-riscv64-bin` 等 `-bin` 包、没有 `-unsigned` 分包；本草案沿用
  Ubuntu 的 riscv64 模式（`grub-efi-loong64-bin` 内含 monolithic 镜像），
  不照搬 Debian 的 `-unsigned` 拆分。后续若做签名，需要重新评估分包。

### 5.4 本次产出的 GRUB 补丁草案（静态验证）

文件：

- `patches/grub2/0001-ubuntu-noble-add-grub-efi-loong64-platform.patch`
  - 对 Ubuntu Noble grub2 2.12-1ubuntu7.3 的 `debian/` 打包改动：
    `debian/control`、`debian/rules`、`debian/postinst.in`、`debian/patches/series`，
    并新增 `debian/patches/loongarch64-efi-support.patch`；
  - 新增软件包：`grub-efi-loong64-bin`、`grub-efi-loong64-dbg`、
    `grub-efi-loong64`；未增加 `-unsigned`（见上）；
  - `grub-efi` meta 依赖 `grub-efi-loong64`；`grub2-common`/theme 架构加
    `any-loong64`；Build-Depends 架构列表加 loong64；postinst target 加
    `loongarch64-efi`。
- `patches/grub2/loongarch64-efi-support.patch`（也就是上述新增 quilt patch）
  - `util/grub-install.c`：为 `GRUB_INSTALL_PLATFORM_LOONGARCH64_EFI` 设置
    `efi_suffix="loongarch64"`、`efi_suffix_upper="LOONGARCH64"`；
  - `grub-core/Makefile.core.def`：`peimage` 模块 enable `loongarch64_efi`；
  - `grub-core/loader/efi/peimage.c`：`machines[]` 增加
    `GRUB_PE32_MACHINE_LOONGARCH64`（`__loongarch__ && __loongarch_grlen == 64`）。
- 静态验证：
  - 在原始 2.12 源码上应用 `0001-...patch` 成功（rc=0）；
  - 然后按 Ubuntu `debian/patches/series` 顺序应用全部 187 个补丁成功（含新增
    patch），最终源码包含 `efi_suffix = "loongarch64"`、peimage enable 和
    `GRUB_PE32_MACHINE_LOONGARCH64`；
  - **未运行 `dpkg-buildpackage`/GRUB 编译/GRUB 启动验证**。
- 备注：本草案没有更新 `debian/changelog`（避免伪造版本号和日期）；实际打包时
  应增加 changelog 条目；`grub-efi-loong64` 没有签名，不能用于 Secure Boot。

### 5.5 systemd-boot 审计

已核实：

- Ubuntu Noble `systemd 255.4-1ubuntu8.19` 的 `debian/control`：
  - `systemd-boot`、`systemd-boot-efi` 均为
    `Architecture: amd64 i386 arm64 armhf riscv64`，无 loong64；
  - `python3-pyelftools` Build-Depends 架构列表
    `[amd64 i386 arm64 armhf riscv64]`，无 loong64；
- Ubuntu `debian/rules` 使用
  `-Dbootloader=$(if $(filter x32,$(DEB_HOST_ARCH)),disabled,auto)`，没有强制
  指定 loong64；`debian/systemd.install` 和 `debian/systemd.manpages` 中有大量
  riscv64 限定的 systemd-bootctl/pcr/tpm2 条目未包含 loong64（约 59 行 riscv64
  相关引用，而 loong64 只有 3 行，主要在 udev 的 dmi_memory_id）；
- systemd 255.4 上游 `meson.build` 的 `efi_arch` 字典包含
  `'loongarch64' : 'loongarch64'`；`bootloader=auto` 的条件是
  `pyelftools.found() and get_option('efi') and efi_arch != ''`；
  `efi_arch` 还有 loongarch32/64；所以**上游代码具备条件**，Ubuntu 缺的是打包声明
  和 pyelftools 构建依赖；
- Debian 257.2-2 的 packaging 是现成模板：
  - `control` 中 `python3-pyelftools [amd64 i386 arm64 armhf loong64 riscv64]`；
  - `systemd-boot`/`systemd-boot-efi` 的 Architecture 加 `loong64`；
  - `rules` 对 `amd64 i386 arm64 armhf loong64 riscv64` 显式
    `-Dbootloader=enabled`；
  - `systemd.install`/`systemd.manpages`/`tests/control` 的 UEFI/TPM2/bootctl
    条目加 loong64；
  - changelog：“Enable libseccomp on loong64 and hppa”“Enable UEFI on loong64”。
- 建议交给 `seccomp-systemd-eng`（或 lead 安排）的最小改动清单：
  1. `debian/control`：`python3-pyelftools` 加 loong64；`systemd-boot`、
     `systemd-boot-efi` 加 loong64；
  2. `debian/systemd.install`：至少为 `systemd-bootctl.socket`、
     `systemd-bootctl@.service`、`sockets.target.wants/systemd-bootctl.socket`
     加 loong64；若 UEFI/TPM2 功能要启用，再对齐 Debian 的 pcr/tpm2 条目；
  3. `debian/systemd.manpages`：`sd-stub.7`、`systemd-stub.7`、TPM2 相关 man
     按 Debian 模板加 loong64；
  4. `debian/tests/control`：`systemd-boot-efi` 等测试依赖加 loong64；
  5. 可能需要在 `debian/rules` 显式 `-Dbootloader=enabled`（Debian 257 的做法），
     以避免 `auto` 在某些构建环境静默关闭；
  6. 不包含签名：`systemd-boot-efi-amd64-signed-template`/arm64 签名模板没有 loong64；
     loong64 只能产出未签名 `systemd-boot-efi`。
- systemd-boot 能否在 Loongson 固件上启动尚未验证；需要 `kernel-install`/UKI
  或 ESP 手工安装测试。

### 5.6 shim / Secure Boot

已核实：

- Ubuntu Noble `shim` 源码（15.8-0ubuntu1）的 `Architecture: amd64 arm64`；
  上游 `shim_15.8.orig.tar.bz2` 无 loongarch 架构目录/代码；
- Debian sid `shim 16.1-2` 的 `Architecture: amd64 arm64`；Debian sid loong64
  Packages 中无 `shim-signed` 二进制包（仅存在架构无关的
  `shim-signed-common`，不能替代 shim 本体）；
- 因此：
  - **M1 不可行**：没有 loong64 shim，无法建立“固件信任 -> shim -> 签名 GRUB ->
    签名内核”的 Secure Boot 链；
  - 上述 GRUB peimage 的 loong64 缺口也只是 Secure Boot 链的前置条件之一；
  - 若用户要求 Secure Boot，需要单独设计：shim 的 loongarch64 移植、固件密钥管理、
    GRUB/内核签名与仓库签名流程、SBAT 策略，且必须在目标固件上验证。
    当前只能标记为“不可行/高风险、需用户决策”。

## 6. 启动链决策建议

| 方案 | 上游支持 | Ubuntu Noble 打包现状 | 建议 |
|---|---|---|---|
| **GRUB 2.12 `grub-efi-loong64`** | 2.12 上游有 loongarch64-efi；本任务补丁补齐 Ubuntu 下游缺口 | 需应用 `patches/grub2/`；未编译未真机验证 | **M2/M4 正式引导器首选**；与 Debian loong64 惯例一致 |
| systemd-boot | systemd 255.4 上游 `efi_arch` 有 loongarch64；`bootloader=auto` 需 pyelftools | 缺 loong64 架构/pyelftools/install 清单；需另做打包补丁 | **后续可选/备用**；等 systemd 打包适配和 UKI 集成验证后再启用 |
| 无引导器直接 EFI stub | 内核 `vmlinuz.efi` (EFI_ZBOOT) + 内置 initramfs 可作为 EFI 应用直接启动 | 可自行构建，不依赖 GRUB/shim | **M1 bring-up 可选**：把 `vmlinuz.efi` 作为 `BOOTLOONGARCH64.EFI` 放到 ESP，或 QEMU `-kernel`；不能代替正式安装器方案 |
| shim + Secure Boot | shim 无 loong64；GRUB peimage 下游无 loong64 | 无 | **M1 不做**；用户若强制要求则单独立项 |

**M1 建议**：先不把 GRUB/systemd-boot 打包作为启动最小 rootfs 的阻塞条件；
用 QEMU（或目标机已有引导器/固件直接加载 `vmlinuz.efi` + initramfs）完成内核与
rootfs bring-up；同时把 `patches/grub2/` 作为 M2/M4 的输入交给构建/安装器任务。
**M2/M4 建议**：正式采用 GRUB 2.12 `grub-efi-loong64`（需要编译验证并通过目标机
固件测试），等 systemd-boot 打包和 UKI 测试通过后再考虑提供备选；
Secure Boot 仅在用户明确要求且资源允许时单独立项。

## 7. 已验证 / 待验证清单

### 7.1 已核实（静态/本机工具级）

- Ubuntu Noble `linux` 6.8.0-31.31 / 163.163 的 `Architecture`、annotations、
  rules、control、kernelconfig 映射、GCC Build-Depends 缺失 loong64；
- 163.163 的上游基线是 6.8.12，31.31 是 6.8.1（本地 Makefile）；
- Linux 6.8 `arch/loongarch/` 与 `loongson3_defconfig` 的存在及其关键配置；
- 本任务配置生成脚本在 163.163 源码上成功运行，`.config` 生成并检查关键项；
- 用该 `.config` 交叉编译 `vmlinuz.efi` 与 `modules` 成功（退出码 0，971 个 `.ko`，
  `vmlinuz.efi` 为 PE32+ LoongArch EFI 应用）；仅编译，未启动；
- M1 配置（关闭签名/lockdown）用 `-j4` 重新交叉编译成功（`build_rc=0`，972 个
  `.ko`，`vmlinuz.efi` sha256 `2ab028fa...`）；未启动；
- 按 ADR 0002 更新 fragment 后，重新生成 `.config`（7,250 行）并验证
  `MODULE_SIG`、`SECURITY_LOCKDOWN_LSM`、`SECURITY_LOCKDOWN_LSM_EARLY` 关闭；
  annotations 导入 `--check` 通过；
- `headers_install` 路径成功（rc=0，`linux/version.h` 6.8.12，LoongArch `asm/`
  头文件 38 个）；该步骤本身不打包，`.deb` 构建见下一条；
- 主 `linux` + 0001 补丁在 `--build-profiles=stage1 -d` 下构建出
  `linux-libc-dev_6.8.0-163.163_loong64.deb`（`Architecture: loong64`，2.3 MiB，
  1,016 个文件，含 `loongarch64-linux-gnu/asm/*`）；未安装；`-d` 跳过依赖检查；
- `linux-loong`、`linux-meta-loong` 打包骨架（0001/0002/0003）在 Ubuntu
  6.8.0-163.163 打包目录副本上应用成功；生成 control 的包名/架构、changelog
  解析、annotations `--export` 均通过静态检查；
- T11：`linux-loong`（image/modules/headers/buildinfo 共 5 个 `.deb`）与
  `linux-meta-loong`（4 个 meta `.deb`）用 `-d` 交叉构建成功（退出码 0）；
  `linux-image` 内 `/boot/vmlinuz-6.8.0-163-generic` 为 PE32+ LoongArch EFI
  应用，`linux-modules` 含 972 个 `.ko`；`linux-meta-loong` 依赖名与 linux-loong
  产物匹配；**均未安装/未启动**；
- Ubuntu annotations 的 `--check` 行为及全量导入后 `check-config: all good`；
- Debian sid `linux` 7.3.11-1 的 loong64 配置、镜像文件名、元包；
- Loongson 维护树当前 `loongarch-next`/`master` 的 defconfig 名称与关键值；
- GRUB 2.12 上游 loongarch64-efi 代码与 `grub-install` 平台支持；
- Ubuntu Noble grub2 2.12-1ubuntu7.3 缺 `grub-efi-loong64` 及两个下游补丁缺陷；
- Debian grub2 2.12-9+deb13u4 / 2.14-5 的 loong64 打包和补丁内容；
- 本任务 GRUB 打包补丁及完整 187 个 quilt 补丁的 `patch` 应用通过；
- systemd 255.4 上游 efi_arch 含 loongarch64，Noble systemd-boot 架构列表无
  loong64；Debian 257.2-2 的模板改动；
- shim 15.8 上游与 Ubuntu/Debian 打包均无 loong64；Debian loong64 无
  `shim-signed`。

### 7.2 待验证（硬件/构建/运行）

- 上述内核产物能否在 QEMU loongarch64 中启动到用户空间，以及在目标 Loongson
  硬件上启动（`vmlinuz.efi` 已交叉编译成功，但未构造 initramfs/rootfs，未 QEMU/真机启动）；
- `linux-loong` 的 `.deb` 已用 `-d` 构建；未做依赖完整的干净 buildd 构建；
- `linux-libc-dev` 的干净 buildd 构建（已做 stage1 + `-d` 草案构建，未做依赖完整的
  构建，也未安装/运行测试）；
- `linux-loong` 的 `dpkg-checkbuilddeps -a loong64` 当前缺 `gcc-13`、`python3`、
  `libssl-dev`；主 `linux` stage1 缺 `gcc-13`、`libnl-3-dev`、`libnl-genl-3-dev`；
  meta 依赖 `linux-loong-headers-6.8.0-163`、`linux-headers-6.8.0-163-generic`；
- `linux-loong` + `linux-meta-loong` 的实际 apt 安装/升级；
- GRUB 补丁的实际编译、`grub-install` 在 ESP 上安装、在 Loongson 固件上的启动；
- systemd-boot EFI 文件构建及在 Loongson 固件上的启动；
- Secure Boot 全链（当前无 shim/signing，结论为不可行，除非另行立项）；
- 目标机器 CPU 型号/步进、LBT/LSX/LASX 支持、ACPI/DT、PCIe、存储控制器、
  R8169 等网卡、BMC、ECC/RAS；
- QEMU loongarch64 启动（本任务未作为验收）；
- EDAC `loongson_edac`（6.14+，本 6.8 基线缺失）；
- 3C6000（LA664）与 3A5000/3C5000（LA464）的板级/固件差异；
- 用户是否要求 Secure Boot、目标启动方式；
- `linux-tools`/Rust/BTF/BPF 在 loong64 的构建依赖与可用性。

## 8. 阻塞项与需要 lead/用户决策的事项

### 阻塞项

1. **无目标机器硬件信息**：CPU、主板、固件、存储、网卡、BMC 未知；无法最终确定
   内核配置、驱动清单和真机验收标准（与 M0 一致）。
2. **无 loong64 的 shim/签名链**：Secure Boot 不可行；若用户强制要求则阻塞。
3. **GRUB 打包未编译/未真机验证**：当前仅静态补丁验证；M2/M4 前需实际构建。
4. **systemd-boot 打包不在本任务写入范围**：需要 `seccomp-systemd-eng` 或 lead
   协调；在完成前不能把 systemd-boot 作为启动前提。
5. **内核 `.deb` 已做 `-d` 草案构建但未安装/未做干净构建**：
   `linux-libc-dev`（stage1 + `-d`）、`linux-loong`（image/modules/headers/
   buildinfo，`-d`）、`linux-meta-loong`（四个 meta 包，`-d`）均已构建成功；
   **均未安装**，`-d` 跳过了 Build-Depends 检查。
   当前 `dpkg-checkbuilddeps -a loong64` 缺少的构建依赖：
   - `linux-loong`：`gcc-13`（原生 loong64）、`python3`、`libssl-dev`；
   - 主 `linux` stage1：`gcc-13`、`libnl-3-dev`、`libnl-genl-3-dev`；
   - `linux-meta-loong`（干净构建）：需要 `linux-loong-headers-6.8.0-163` 和
     `linux-headers-6.8.0-163-generic`（已由 linux-loong 产出但未安装）。
   这些依赖的 loong64 版本需由 T1/T7/T9 等构建流程提供；本任务未安装宿主包。
6. **目标机启动路径未知**：需要用户确认固件是否支持 ESP 启动、当前引导器、
   是否必须 UEFI Secure Boot、是否接受 GRUB 为正式方案。

### 需要 lead/用户决策

1. （已决策，ADR 0002）内核源码组织采用方案 A（独立 `linux-loong` + `linux-meta-loong`）。
2. （已决策，ADR 0002）`linux-libc-dev` 由主 `linux` 产出。
3. （已决策，ADR 0002）meta 包采用 Debian 风格 `linux-image-loong64`/
   `linux-headers-loong64`/`linux-modules-loong64`。
4. （已决策，ADR 0002）M1 关闭 `CONFIG_MODULE_SIG` 与 lockdown；M2/M4 建立项目
   自管签名密钥后再启用；明确不使用 Canonical 官方证书。
5. （已决策，ADR 0002）M1 先用 QEMU/直接 EFI stub，不阻塞在 GRUB 打包；
   M2/M4 正式采用 GRUB 2.12；M1 不启用 Secure Boot，若用户后续要求则单独立项。
6. 是否把 systemd-boot 作为 M2/M3 的可选方案，并把 systemd 打包改动排给
   `seccomp-systemd-eng`。
7. 目标硬件信息（CPU 型号/步进、核心数、内存/ECC、主板/固件版本、磁盘/RAID/HBA/
   NVMe、网卡、BMC、现有系统、第二台测试机、x86 构建机）。
8. 是否启用 3C6000（LA664）优先或 3A5000/3C5000（LA464）优先；影响 `CPU_HAS_LBT`、
   EDAC/RAS 回移植和内核基线选择。

## 9. 交付文件

- `docs/work/kernel-boot.md`（本文件）
- `docs/work/kernel-boot-evidence.md`（来源 URL、访问日期、版本、哈希、本地路径、
  验证命令）
- `patches/linux/README.md`
- `patches/linux/loong64-minimal.fragment`
- `patches/linux/config/loong64-draft.config`
- `patches/linux/config/loong64-annotations.draft`
- `patches/linux/scripts/gen-loong64-config.sh`
- `patches/linux/scripts/import-loong64-annotations.sh`
- `patches/linux/scripts/apply-linux-loong-packaging.sh`
- `patches/linux/0001-main-linux-enable-libc-dev-loong64.patch`
- `patches/linux/0002-create-linux-loong-source.patch`
- `patches/linux/0003-create-linux-meta-loong.patch`
- `patches/linux/linux-loong/debian.loong/`（审阅用副本）
- `patches/linux/linux-meta-loong/debian/`（审阅用副本）
- `patches/linux/linux-loong/README.md`、`patches/linux/linux-meta-loong/README.md`
- `patches/grub2/README.md`
- `patches/grub2/0001-ubuntu-noble-add-grub-efi-loong64-platform.patch`
- `patches/grub2/loongarch64-efi-support.patch`

原始/中间工作数据（不提交 Git）：`data/raw/work/kernel/` 下的
`linux_6.8.0.orig.tar.gz`、`linux-6.8.0-31/`、`linux-6.8.0-163/`、
`linux-6.8.0-riscv/`、`grub2-2.12-upstream/`、`grub2-ubuntu-patched/`、
`grub2-verify/`、`systemd-255.4/`、`shim-ubuntu/`、`debian/`、
`packaging-work/` 等；以及 `data/processed/kernel-build/`（配置/日志/
headers_install 输出，ignored）。

T11 构建产物（ignored，未提交 Git）：

- `data/processed/kernel-build/linux-loong-m1/*.deb`（5 个）与 `.changes`/`.buildinfo`
- `data/processed/kernel-build/linux-meta-loong-m1`（源码树）及
  `data/processed/kernel-build/linux-{headers,modules,image}-loong64_6.8.0-163.163.1_loong64.deb`、
  `data/processed/kernel-build/linux-loong64_6.8.0-163.163.1_loong64.deb`
- `data/processed/kernel-build/main-linux-m1/linux-libc-dev_6.8.0-163.163_loong64.deb`
- 日志：`data/processed/kernel-build/logs/linux-loong-deb-build.log`、
  `linux-meta-loong-deb-build.log`、`linux-libc-dev-deb-build.log` 等

## 10. T11 实际打包验证（2026-12-26）

按 lead 决策：版本号采用 `6.8.0-163.163.1`；接受 M1 最小 Build-Depends 裁剪；
先用 `-d` 交叉构建验证。**未安装任何宿主包，未安装生成的 `.deb`。**

### 10.1 构建环境与资源

- 宿主 amd64；交叉编译器 `loongarch64-linux-gnu-gcc-13`；`HOSTCC=x86_64-linux-gnu-gcc-13`；
- `linux-loong` 构建使用 `DEB_BUILD_OPTIONS=parallel=4 dpkg-buildpackage -b -a loong64 -d -uc -us`；
- 构建期间 `toolchain-eng` 的 W2 `gcc-13` 构建也在运行（`-j4`）。观察到 load
  average 约 6–8、可用内存约 2.7–5 GiB；未达到需要暂停的程度，未与 W2 争抢到
  失败。`linux-loong` 编译日志显示 `rustavailable` 因无 Rust 返回错误，但规则中
  为 `|| true`，属于预期且不影响构建。
- 日志：`data/processed/kernel-build/logs/linux-loong-deb-build.log`。

### 10.2 `linux-loong` 结果（成功）

源码树：`data/processed/kernel-build/linux-loong-m1/linux-6.8.0-163`（Ubuntu
6.8.0-163.163 副本 + 0001 + 0002；已生成 `debian.loong/config/annotations`）。
`check-config: all good` 通过。`dpkg-buildpackage` 退出码 **0**。

生成的 `.deb`（均在 `data/processed/kernel-build/linux-loong-m1/`）：

| 包 | 大小 | SHA-256 |
|---|---:|---|
| `linux-image-6.8.0-163-generic_6.8.0-163.163.1_loong64.deb` | 12M | `1d7d5e341443284988e5ea60e29d5dea5b7d727c71f50d6e9d82e3a739764ffe` |
| `linux-modules-6.8.0-163-generic_6.8.0-163.163.1_loong64.deb` | 22M | `fd03087d625ef8fe850824440101b7d02c80c45631e7d4b3caf674b7d956de3a` |
| `linux-headers-6.8.0-163-generic_6.8.0-163.163.1_loong64.deb` | 794K | `a256ac47cca42c4c377ba7332378a413a630e9f0f398ac4e947af30f6aca764b` |
| `linux-loong-headers-6.8.0-163_6.8.0-163.163.1_all.deb` | 13M | `d2316e39f3998d11c50de74263d0eb1e5d0d8e41c7100509ea04abc86ed29e40` |
| `linux-buildinfo-6.8.0-163-generic_6.8.0-163.163.1_loong64.deb` | 281K | `8c94deecb65b3a1bbbb97089a04ec4c152a945b768926c38e6c7ca98c4361e1d` |

校验：

- `linux-image` 的 `/boot/vmlinuz-6.8.0-163-generic` 为 12,378,624 字节的
  `PE32+ executable (EFI application) LoongArch 64-bit`（解包后 sha256
  `f0819a5b133701ff61edf03d22457c8a050f0213bb1fd430a616acd136965fcb`）；
- `linux-modules` 包含 **972 个 `.ko`**；
- `linux-headers-6.8.0-163-generic` Depends `linux-loong-headers-6.8.0-163,
  libc6 (>= 2.38)`；`linux-image` Recommends `grub-efi-loong64,
  initramfs-tools | linux-initramfs-tool`。
- `.changes`/`.buildinfo`：`linux-loong_6.8.0-163.163.1_loong64.changes`
  （sha256 `f42d80f4e95e28f65df24a8920b4fcfe930d91c40043cd105655f004e3dd53b8`）。
- `dpkg-genchanges` 警告 `linux-image-6.8.0-163-generic-dbgsym` 在 control 中但不在
  files 列表：因为非 full build 下 `do_dbgsym_package=false`，该包未构建；不是
  构建失败，M2 可决定 buildd 是否生成 dbgsym。

**未做**：未安装这些 `.deb`，未做 QEMU/真机启动，未做干净（无 `-d`）buildd 构建。

### 10.3 `linux-meta-loong` 结果（成功）

源码树：`data/processed/kernel-build/linux-meta-loong-m1`（由 0003 创建，
`make -f debian/rules debian/control` 通过）。构建命令：

```bash
DEB_BUILD_OPTIONS=parallel=4 dpkg-buildpackage -b -a loong64 -d -uc -us
```

退出码 **0**；日志：`data/processed/kernel-build/logs/linux-meta-loong-deb-build.log`。
生成 4 个 2.0K 的 meta `.deb`（位于 `data/processed/kernel-build/`）：

| 包 | SHA-256 |
|---|---|
| `linux-headers-loong64_6.8.0-163.163.1_loong64.deb` | `97f5762732a5dc13380b5cc8b4dba0f71ee0a9bd51c869a46010b6133ca06da6` |
| `linux-modules-loong64_6.8.0-163.163.1_loong64.deb` | `92f97022c42737ea184260250aa98168fc059984d55283e6104ed39a57b46721` |
| `linux-image-loong64_6.8.0-163.163.1_loong64.deb` | `5fc44cc1a4992e2210e31e7d3c05df3bce822842d6aa8c54b96bdb35b0b1c3ba` |
| `linux-loong64_6.8.0-163.163.1_loong64.deb` | `bd638ba1e6100fb1727513d30317dd94d55856b3daf49e82ec7850d3bdfd6af1` |

元数据确认：

- `linux-headers-loong64` Depends `linux-headers-6.8.0-163-generic`；
- `linux-modules-loong64` Depends `linux-modules-6.8.0-163-generic`；
- `linux-image-loong64` Depends `linux-image-6.8.0-163-generic,
  linux-modules-6.8.0-163-generic`；
- `linux-loong64` Depends 上述三个 meta 包（带 `= 6.8.0-163.163.1`）。

这些依赖名与 10.2 产出的 `linux-loong` 包匹配。`linux-meta-loong` 构建同样使用
`-d` 跳过 `Build-Depends-Arch`（`linux-loong-headers-6.8.0-163` 与
`linux-headers-6.8.0-163-generic` 未安装，仅在构建产物中存在）。
依赖名核对日志：`data/processed/kernel-build/logs/linux-meta-loong-dep-check.log`。

### 10.4 当前仍待验证

- 未安装任何生成的 `.deb`，未用 apt 验证依赖解析/安装/升级/卸载；
- 未做无 `-d` 的干净 buildd 构建（loong64 的 `gcc-13`、`python3`、`libssl-dev`、
  `libnl-3-dev`、`libnl-genl-3-dev` 仍未就绪/未安装）；
- 未做 QEMU loongarch64 启动或真机启动（M1 不阻塞在 GRUB）；
- `linux-image-...-dbgsym` 未构建（非 full build）；
- `linux-meta-loong` 的依赖包目前只在构建产物目录，尚未进入本地仓库。
