# 软件包兼容性评估（M0）

> 快照：2026-12-26。M0 只做静态评估，不代表任何包已构建、安装或运行。
> 完整数据见 [manifests/package-status.csv](../manifests/package-status.csv)、
> [manifests/core-package-list.yaml](../manifests/core-package-list.yaml)、
> [manifests/debian-loong64-to-ubuntu-noble.csv.xz](../manifests/debian-loong64-to-ubuntu-noble.csv.xz)。

## 1. 兼容性等级

沿用项目简报定义：

| 等级 | 状态 | 验收条件 |
|---|---|---|
| L0 | 未评估 | 尚未分析 |
| L1 | 可构建 | 生成 LoongArch DEB |
| L2 | 可安装 | APT 依赖完整，安装/卸载成功 |
| L3 | 可运行 | 核心功能测试通过 |
| L4 | 生产验证 | 稳定性、升级、安全和性能测试通过 |
| BLOCKED | 阻塞 | 缺少源码、依赖、上游支持或硬件条件 |

**M0 阶段所有包均为 L0（未评估/静态评估），没有任何包达到 L1。** 下表的
“初步难度”是静态审计结论，不是兼容性等级。

## 2. 评估方法

对每个源码包检查：

1. Ubuntu Noble 源码包名、版本、组件、`Architecture` 字段；
2. 按 Debian 语义对 `loong64` 求值 `Architecture` 字段；
3. 解析 `Build-Depends`/`Build-Depends-Indep`/`Build-Depends-Arch`，对 `loong64`
   求值架构限制，启用 `nocheck`/`nodoc` 过滤测试/文档依赖，记录所有替代方案都排除
   loong64 的依赖组；
4. 与 Debian sid loong64 索引做同名源码包映射，记录 Debian 是否已构建及版本关系；
5. 对关键包检查 Ubuntu 与 Debian 同版本源码的 `debian/patches`、`debian/control`、
   `debian/rules`，确认是否存在 loong64 专用补丁或包定义；
6. 记录已知阻塞原因和“待验证”项。

## 3. 总体统计

### 3.1 Ubuntu Noble 源码架构声明

Noble release 共 37,306 个源码包：

- 仅 `Architecture: all`：19,694
- `any`/`linux-any`/`any-*` 通配：16,998
- 显式包含 `loong64` 词元：71（其中 29 个为无通配符的纯显式列表，按合并快照口径）
- 显式排除 `loong64`：585（main 85 / restricted 23 / universe 404 / multiverse 73）
- 按 `Architecture` 字段可构建：36,721

合并五个套件后的 37,752 个唯一源码包中：`all_only` 19,827；`wildcard_any` 17,026；
`explicit_loong64` 29；`explicit_excludes_loong64` 870；按声明可构建 36,882。

### 3.2 Debian loong64 映射

- Noble release 37,306 个源码包中，33,283 个（89.2%）在 Debian loong64 有同名已构建源码包；
  32,949 个（88.3%）在 Debian main 已构建。
- 组件映射：main 1,831/2,390；restricted 0/23；universe 31,098/34,387；
  multiverse 354/506（任一组件口径）。
- 版本关系：Debian 更高 27,609；相同 5,539；Ubuntu 更高 135。
- **限制**：Debian 版本普遍新于 Noble，Debian 二进制不能混入最终仓库；映射只作为
  “可移植性证据”。

### 3.3 核心包集合

- 审计清单：50 个源码包；核心包之间直接构建依赖 171 条。
- 完整 Build-Depends 闭包：3,267 个源码包；5 个 SCC；最大 SCC 3,087 个包。
- 最小运行时：73 个二进制包 / 50 个源码包。

## 4. 第一批核心包初步评估

> 完整字段（版本、架构、Debian 映射、被排除的 Build-Depends）见
> [manifests/package-status.csv](../manifests/package-status.csv)。下表只列关键项。

| 源码包 | 分类 | 初步难度 | 主要依据/风险 |
|---|---|---|---|
| binutils | 工具链 | 低 | Noble 控制文件已定义 loong64 原生 binutils 包；交叉二进制在 noble-updates |
| gcc-13 | 工具链 | 中 | 源码含 loong64 原生 gcc/g++ 包定义；交叉编译器可用；需处理 gcc-14-base 与自举顺序 |
| gcc-14 | 工具链 | 低 | gcc-13 Build-Depends 需要 `gcc-14-base` |
| glibc | 工具链 | 中 | 有 `debian/sysdeps/loong64.mk`；需 stage1/stage2 构建 |
| linux | 工具链/内核 | **高** | `Architecture` 不含 loong64；内核配置 annotations 无 loongarch64；需新增内核配置/打包 |
| dpkg | 包管理 | 低 | loong64 架构支持已在 dpkg ≥1.21.21 中恢复 |
| apt | 包管理 | 低 | 无 loong64 专用补丁；`libseccomp-dev` 架构列表排除 loong64 |
| debhelper | 包管理 | 低（宿主工具就绪后） | 与 dpkg/perl/po4a 存在自举环 |
| make-dfsg / cmake / pkgconf | 包管理 | 低 | 无 loong64 显式排除 |
| debootstrap / sbuild / autopkgtest / reprepro | 构建工具 | 低 | Architecture: all；需在 LoongArch 宿主验证脚本逻辑 |
| aptly | 构建工具 | 中 | Go 实现，需要 Go loong64 工具链及较多依赖 |
| libseccomp | 系统库 | 中 | Noble 2.5.5 无 loong64 补丁；Debian 2.5.5-2 已回移植 |
| grub2 | 启动 | 中高 | 上游 2.12 含 loongarch64 EFI 代码；Ubuntu 打包无 `grub-efi-loong64` |
| shim | 启动 | 高 | 仅 amd64/arm64；Secure Boot 链待确认 |
| casper / livecd-rootfs | 安装器/镜像 | 中 | 源码中未发现 loong64 引用；需单独适配 |
| bash / coreutils / diffutils 等基础工具 | 基础 | 低 | 常规 C 构建；需自举顺序 |
| systemd | 基础 | 中 | `systemd-boot` 架构列表无 loong64；`libseccomp-dev` 排除 loong64；Debian 257.2-2 才启用 loong64 UEFI/seccomp |
| util-linux / procps / iproute2 / net-tools / kmod | 基础 | 低 | procps 的 libnuma-dev 排除 loong64（可选特性） |
| initramfs-tools | 基础 | 低 | 脚本为主；需验证 LoongArch 内核模块/固件收集 |
| openssh / openssl / curl / wget / ca-certificates | 服务器 | 低 | `any`/`all`；需运行测试 |
| chrony | 服务器 | 低 | libseccomp-dev 架构列表排除 loong64 |
| rsyslog | 服务器 | 中 | 构建依赖较多；需验证测试依赖 |
| sudo | 服务器 | 低 | 常规 C 构建 |
| python3-defaults / python3.12 | 运行时 | 低/中 | 测试集大；自举需要宿主 python3 工具 |
| perl | 运行时 | 中 | perl-base 是 Essential；完整 perl 需先有构建工具 |
| nginx | 应用 | 低 | 常规 C 构建 |
| postgresql-16 / mariadb / redis | 应用 | 中/中/低 | 数据库需回归、并发、恢复测试；mariadb 的 libpmem-dev 排除 loong64 |
| openjdk-21 | 应用 | 高 | 源码 Architecture 含 loong64，但需确认 LoongArch 端口与引导 JDK；构建时间长 |
| docker.io-app / containerd-app / runc-app | 容器 | 中 | Go 实现；需 Go loong64、seccomp/cgroup、容器运行测试 |
| qemu | 模拟 | 中 | 已确认 `qemu-user-static`/`qemu-system-misc` 含 loongarch64；不能替代真机 |

## 5. 关键包详细分析

### 5.1 binutils / gcc-13 / glibc

- Ubuntu Noble `binutils` 的 `debian/control` 定义了 `binutils-loongarch64-linux-gnu`
  （`Architecture: loong64 amd64 i386 x32 arm64 ppc64el`），说明源码支持 loong64 目标。
- Ubuntu Noble `gcc-13` 的 `debian/control` 定义了 `gcc-13-loongarch64-linux-gnu`
  等原生 loong64 包（`Architecture: loong64`）；`debian/rules.conf` 的 `any_archs`
  包含 `loong64`。
- Ubuntu Noble `glibc` 源码有 `debian/sysdeps/loong64.mk`。
- 与 Debian 同版本对比：binutils 补丁集相同；gcc-13 的 Ubuntu 额外补丁为 Ada/PR114533，
  非 LoongArch 专用；glibc 的 Ubuntu 额外补丁主要是 AppArmor/Ubuntu 专用。
- **风险**：gcc-13 依赖 `gcc-14-base`；gcc-13/gcc-14 存在环；glibc 依赖 binutils 与
  linux-libc-dev；需按阶段构建。

### 5.2 linux

- Noble `linux`（6.8.0-31.31 与 updates 6.8.0-163.163）的 `Architecture` 字段为
  `all amd64 armhf arm64 ppc64el s390x i386 riscv64`，不含 loong64。
- `debian.master/config/annotations` 的 `# ARCH:` 行只有
  `amd64 arm64 armhf ppc64el riscv64 s390x`。
- Linux 6.8 上游已有 LoongArch 支持，`cpu-probe.c` 识别 LA464/LA664；
  `Kconfig` 提到 Loongson-2K2000/2K3000/3A5000/3C5000/3D5000。
- **结论**：内核源码不是从零移植，但 Ubuntu 打包/配置需要新增 loong64；
  新服务器特性（ECC EDAC、RAS、3C6000 特定功能）可能需回移植 6.14+。
- **待验证**：目标主板 ACPI/设备树、PCIe、网卡、存储控制器、固件行为。

### 5.3 dpkg / apt

- dpkg 1.22.6 的 changelog 记录 loong64 架构支持已恢复（1.21.21 起）；
  Noble 无需额外 LoongArch 补丁。
- apt 2.7.14 无 loong64 专用补丁；但 Build-Depends 的 `libseccomp-dev` 架构列表
  排除 loong64，导致 apt 的 seccomp 沙箱在 loong64 上不启用。
- **结论**：包管理基础可用；seccomp 功能需 libseccomp 回移植后再启用。

### 5.4 libseccomp

- Ubuntu Noble 2.5.5-1ubuntu3 / updates .1 的补丁集中无 loong64 支持。
- Debian 2.5.5-2 changelog 明确回移植了 loongarch64 支持（含
  `arch_Add_64-bit_LoongArch_support.patch`、测试补丁等）。
- 受影响：`systemd`、`apt`、`chrony` 的 Build-Depends 显式排除 loong64 上的
  `libseccomp-dev`；`runc`/容器 seccomp 也依赖它。
- **建议**：M1 可先禁用 seccomp；M2/M3 回移植 Debian 补丁并更新 Build-Depends。

### 5.5 systemd

- Noble systemd 255.4-1ubuntu8 / updates .19 的 `systemd-boot`、`systemd-boot-efi`
  的 `Architecture: amd64 i386 arm64 armhf riscv64`，不含 loong64。
- `debian/*.install` 已有 loong64 条目（如 udev 的 dmi_memory_id），说明部分支持存在。
- Build-Depends 中 `libseccomp-dev` 架构列表排除 loong64；`libxen-dev`、
  `python3-pyelftools` 等也有架构限制。
- Debian systemd 257.2-2 changelog：“Enable libseccomp on loong64 and hppa”
  “Enable UEFI on loong64”。
- **结论**：需要评估 255.4 回移植范围；若不用 systemd-boot，可先验证 systemd/udev
  基础运行。

### 5.6 grub2 / shim

- GRUB 2.12 上游源码含 `grub-core/kern/loongarch64/`（EFI 平台）。
- Ubuntu Noble `grub2` 2.12-1ubuntu7 / updates .3 的 `debian/rules` 平台列表与
  `debian/control` 无 `grub-efi-loong64`。
- Debian sid 有 `grub-efi-loong64 2.14-5`，可作为打包参考。
- `shim` 在 Ubuntu Noble 仅 `amd64 arm64`；Debian loong64 也无 `shim-signed`。
- **结论**：GRUB loong64 平台打包是 M4 的前置工作；Secure Boot 需单独决策。

### 5.7 安装器

- Ubuntu Noble 源码索引中没有 `subiquity`、`curtin`、`ubuntu-desktop-installer`、
  `ubuntu-image`；Ubuntu Server 安装器（Subiquity）以 snap 提供
  （<https://snapcraft.io/subiquity>、<https://github.com/canonical/subiquity/releases>）。
- `casper`、`livecd-rootfs` 源码中未发现 `loong64` 引用。
- **结论**：M4 需要单独评估 Subiquity/Curtin 的 snap 打包和架构假设；
  不能假定现有安装器天然支持 loong64。

## 6. 状态数据库字段（建议）

`manifests/package-status.csv` 当前字段：

- `source`、`binaries`、`category`、`difficulty`
- `ubuntu_latest_version`、`latest_suite`、`ubuntu_component`
- `architecture`、`loong64_eligible_by_arch_field`
- `debian_loong64_built`、`debian_loong64_version`
- `build_depends_excluded_for_loong64`
- `notes`

后续 M1/M3 应扩展：源码下载位置与校验值、补丁来源/差异、构建日志、
autopkgtest 结果、运行时测试结果、当前等级（L0–L4/BLOCKED）、阻塞原因。

## 7. 待验证项（不得当作已确认事实）

- 目标龙芯服务器具体型号/固件/主板外设兼容性；
- Ubuntu Noble 交叉工具链对每个源码包的实际交叉构建支持；
- 内核 6.8 在 3C6000/3A6000 板级上的完整启动与外设支持；
- GRUB/systemd-boot 在目标固件上的实际启动行为；
- Secure Boot 是否有硬性要求；
- `debootstrap`/`sbuild` 在 loong64 上的脚本兼容性；
- 所有“低/中/高”难度均为静态评估，需 M1 实际构建验证。
