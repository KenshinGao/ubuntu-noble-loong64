# Ubuntu Noble Loong64 可行性审计报告（M0）

> 审计日期：2026-12-26（UTC）
> 数据快照：Ubuntu Noble 五个套件的源码索引、Noble amd64 二进制索引、
> Debian sid loong64 二进制索引、Debian sid 主源码索引。
> 审计范围：只做调研、统计和审计；**不制作 ISO，不安装、替换或升级宿主系统**。

## 1. 执行摘要

**结论：M0 可行性成立，建议进入 M1，但路线必须按“先交叉 bootstrap、再原生自举”设计，并先把内核和启动链风险单列。**

主要依据：

1. **Ubuntu 没有官方 loong64 发行版/软件包。** Noble 官方 `Release` 的
   `Architectures` 只有 `amd64 arm64 armhf i386 ppc64el riscv64 s390x`；
   `ports.ubuntu.com` 同样没有 loong64。Ubuntu 的 Launchpad 记录也明确说明
   不提供该架构的 Ubuntu 包/镜像。
2. **Ubuntu Noble 源码本身有相当好的 LoongArch 基础。** `binutils`、`gcc-13`、
   `glibc` 的 Noble 源码包含 loong64 包定义或 sysdeps 支持；`dpkg` 已支持 loong64；
   同版本 Debian 与 Ubuntu 的关键工具链补丁集高度一致。
3. **Ubuntu 官方仓库已经提供 amd64 宿主用的 LoongArch 交叉工具链。**
   noble-updates/security 中的 `gcc-13/14-loongarch64-linux-gnu`、
   `libc6-dev-loong64-cross`、`linux-libc-dev-loong64-cross`、
   `binutils-loongarch64-linux-gnu` 和 `qemu-user-static` 可以直接作为
   M1 的 bootstrap 输入，目标 ABI 与 Noble 的 glibc 2.39 对齐。
4. **Debian loong64 已相当成熟，可作为可移植性证据。** 2026-12-26 的 Debian
   sid 主仓库已包含 loong64；Noble release 37,306 个源码包中，33,283 个（89.2%）
   在 Debian loong64 有同名已构建源码包。但 Debian 版本普遍更新，二进制不能混入
   最终 Ubuntu 仓库。
5. **主要阻塞项明确且可分解：**
   - Linux 6.8 内核没有 loong64 配置/打包；
   - GRUB 2.12 上游有 loongarch64 代码，但 Ubuntu Noble 打包没有 `grub-efi-loong64`；
   - `shim` 无 loong64，Secure Boot 链待设计；
   - `libseccomp` 2.5.5 缺少 loong64 回移植，影响 systemd/apt/chrony 的 seccomp；
   - systemd 的 `systemd-boot` 架构列表不含 loong64，UEFI 支持需回移植；
   - 安装器 Subiquity/Curtin 是 snap，不在 Noble 源码索引中；`casper`/`livecd-rootfs`
     未发现 loong64 支持。
6. **Bootstrap 不能按完整 Build-Depends 拓扑排序。** 50 个核心源码包的完整
   Build-Depends 闭包为 3,267 个源码包，最大强连通分量 3,087 个包；
   最小集合中仍有 15 个源码包的自举环。必须使用阶段 A 宿主工具、
   build profiles（`stage1`、`nocheck`、`nodoc`）和裁剪依赖。

## 2. 审计方法与数据

### 2.1 数据来源

| 数据 | 来源 | 访问日期 |
|---|---|---|
| Ubuntu Noble 源码索引 | `http://archive.ubuntu.com/ubuntu/dists/{noble,noble-updates,noble-security,noble-backports,noble-proposed}/{main,restricted,universe,multiverse}/source/Sources.gz` | 2026-12-26 |
| Ubuntu Noble amd64 二进制索引 | `http://archive.ubuntu.com/ubuntu/dists/noble/{main,restricted,universe,multiverse}/binary-amd64/Packages.xz`；noble-updates main/universe | 2026-12-26 |
| Ubuntu Noble Release 元数据 | `http://archive.ubuntu.com/ubuntu/dists/noble/Release` 等 | 2026-12-26 |
| Ubuntu ports Release | `http://ports.ubuntu.com/ubuntu-ports/dists/noble/Release` | 2026-12-26 |
| Debian sid Release / Packages | `https://deb.debian.org/debian/dists/sid/Release`；`.../sid/{main,contrib,non-free,non-free-firmware}/binary-loong64/Packages.xz` | 2026-12-26 |
| Debian sid Sources | `https://deb.debian.org/debian/dists/sid/main/source/Sources.xz` | 2026-12-26 |
| Debian trixie Release | `https://deb.debian.org/debian/dists/trixie/Release` | 2026-12-26 |
| Debian ports Release | `https://deb.debian.org/debian-ports/dists/sid/Release` | 2026-12-26 |
| Debian buildd | `https://buildd.debian.org/status/architecture.php?a=loong64&suite=sid` | 2026-12-26 |
| 关键源码包 | Ubuntu pool + Debian snapshot（同版本） | 2026-12-26 |

原始索引保存在 `data/raw/`（不纳入 Git）；快照文件见
[manifests/ubuntu-noble-sources.csv.xz](../manifests/ubuntu-noble-sources.csv.xz)。

### 2.2 架构声明判定

按 Debian `Architecture` 字段语义对 `loong64`（kernel `linux`）求值：

- `Architecture: all`（单独出现）：架构无关源码包，可按任意架构构建；
- `any`、`linux-any`、`any-*`：通配，视为可按 loong64 构建；
- 显式架构列表：必须含 `loong64` 才视为可构建；
- 组合字段如 `all amd64 arm64 ...` 中的 `all` **不**赋予未列架构构建资格；
- 否定形式 `!loong64` 等按 Debian 语义处理。

**限制**：该判定只看 `Architecture` 字段，不检查 `Build-Depends` 中的架构限制、
代码中的架构假设、上游支持状态或测试结果。因此“需改架构声明”的数量是下限。

### 2.3 复现脚本

```bash
cd /data/dsh/ubuntu-loongarch64
python3 scripts/analyze_ubuntu_sources.py
python3 scripts/map_debian.py
python3 scripts/analyze_core.py
```

## 3. Ubuntu Noble 官方状态

### 3.1 官方架构列表

Noble `Release` 文件（2024-04-25 发布，2026-12-26 访问）：

```text
Origin: Ubuntu
Suite: noble
Version: 24.04
Codename: noble
Architectures: amd64 arm64 armhf i386 ppc64el riscv64 s390x
Components: main restricted universe multiverse
```

`noble-updates`、`noble-security`、`noble-backports`、`noble-proposed` 的
`Architectures` 同样不包含 `loong64`。`ports.ubuntu.com` 的 Noble Release 也相同。
来源：<http://archive.ubuntu.com/ubuntu/dists/noble/Release>（访问 2026-12-26）。

### 3.2 官方/社区定位

- Ubuntu 官方支持架构页面：<https://wiki.ubuntu.com/UbuntuSupportedArchitectures>。
- Launchpad bug #2146540（edk2，2026-03-27）中明确写到：
  “loongarch64 support has been removed ... because we do not provide Ubuntu packages/image
  for this architecture”。
  来源：<https://bugs.launchpad.net/ubuntu/+source/edk2/+bug/2146540>（访问 2026-12-26）。
- 结论：本项目应定位为**社区/自维护的 Ubuntu Noble 源码基线移植**，不是 Canonical
  官方支持或认证的架构移植。交叉工具链/交叉构建记录的存在不等于完整原生发行版存在。

### 3.3 Ubuntu 已提供的 LoongArch 交叉工具链

在 noble-updates/security 的 amd64 仓库中确认到（2026-12-26）：

| 二进制包 | 版本 | 源码包 | 套件 |
|---|---|---|---|
| `binutils-loongarch64-linux-gnu` | 2.42-4ubuntu2.12 | `binutils` | noble-updates/main |
| `gcc-13-loongarch64-linux-gnu` | 13.3.0-6ubuntu2~24.04cross1 | `gcc-13-cross-ports` 16ubuntu3.3 | noble-updates/universe |
| `g++-13-loongarch64-linux-gnu` | 13.3.0-6ubuntu2~24.04cross1 | `gcc-13-cross-ports` | noble-updates/universe |
| `gcc-14-loongarch64-linux-gnu` | 14.2.0-4ubuntu2~24.04cross1 | `gcc-14-cross-ports` 5ubuntu4.2 | noble-updates/universe |
| `libc6-dev-loong64-cross` | 2.39-0ubuntu8.2cross1 | `cross-toolchain-base-ports` 64ubuntu4.3 | noble-updates/universe |
| `linux-libc-dev-loong64-cross` | 6.8.0-39.39cross1 | `cross-toolchain-base-ports` | noble-updates/universe |
| `qemu-user-static` | 1:8.2.2+ds-0ubuntu1.20 | `qemu` | noble-updates/universe |

已通过 `dpkg-deb -c` 确认：

- `qemu-user-static` 含 `/usr/bin/qemu-loongarch64-static` 和
  `/usr/lib/binfmt.d/qemu-loongarch64.conf`；
- `qemu-system-misc` 含 `/usr/bin/qemu-system-loongarch64`。

> 这些是 amd64 宿主上的交叉包，不是 loong64 原生包；它们只能作为 M1 的 bootstrap 输入。

## 4. Ubuntu Noble 源码快照与架构统计

### 4.1 规模

- Noble release：**37,306** 个源码包
  - main 2,390；restricted 23；universe 34,387；multiverse 506
- 合并 noble / noble-updates / noble-security / noble-backports / noble-proposed
  后唯一源码包：**37,752**
- 各套件源码条目数：noble 37,306；noble-updates 2,187；noble-security 1,278；
  noble-backports 24；noble-proposed 147。

### 4.2 架构声明统计（Noble release）

| 组件 | 源码包 | 仅 all | 通配/any | 显式含 loong64* | 显式排除 loong64 | 按声明可构建 | 需改架构声明 |
|---|---:|---:|---:|---:|---:|---:|---:|
| main | 2,390 | 1,170 | 1,133 | 6 | 85 | 2,305 | 85 |
| restricted | 23 | 0 | 0 | 0 | 23 | 0 | 23 |
| universe | 34,387 | 18,258 | 15,699 | 63 | 404 | 33,983 | 404 |
| multiverse | 506 | 266 | 166 | 2 | 73 | 433 | 73 |
| **合计** | **37,306** | **19,694** | **16,998** | **71** | **585** | **36,721** | **585** |

\* 按 `Architecture` 字段是否出现 `loong64` 词元计数，包含同时含 `any` 通配符的包；
其中无通配符的纯显式列表为 29 个（合并快照口径）。该列与前面几列有重叠，不能直接相加。

合并快照（37,752 个唯一源码包）分类：`all_only` 19,827；`wildcard_any` 17,026；
`explicit_loong64` 29；`explicit_excludes_loong64` 870；按声明可构建 36,882。

> 585 只是 `Architecture` 字段层面的下限；`Architecture: any` 的包仍可能在
> `Build-Depends` 中用 `[amd64 arm64 ...]` 排除 loong64，或代码中包含架构相关假设。
> 完整统计见 [manifests/architecture-stats.csv](../manifests/architecture-stats.csv) 和
> [reports/architecture-stats.md](../reports/architecture-stats.md)。

### 4.3 归档规模（用于资源估算）

- Noble release 源码文件合计：**116.0 GB**
  - main 10.9 GB；restricted 2.9 GB；universe 87.4 GB；multiverse 14.7 GB
- Noble amd64 二进制包（release 四组件）：**72,500** 个包，归档文件合计 **158.1 GB**
  - main 6,099 包 / 8.86 GB；restricted 492 / 3.62 GB；
    universe 64,755 / 137.24 GB；multiverse 1,154 / 8.40 GB

以上为归档下载大小，不是安装后大小；用于规划镜像/构建产物存储。

## 5. Debian loong64 现状与映射

### 5.1 Debian 架构状态

- Debian **sid 主仓库** `Release`：`Architectures: all amd64 arm64 armhf i386 loong64 ppc64el riscv64 s390x`。
  来源：<https://deb.debian.org/debian/dists/sid/Release>（访问 2026-12-26）。
- Debian **trixie 13.8** `Release`：`Architectures: all amd64 arm64 armel armhf i386 ppc64el riscv64 s390x`，
  **不含 loong64**。来源：<https://deb.debian.org/debian/dists/trixie/Release>。
- Debian **ports sid** `Release` 已不再列 loong64（`alpha hppa hurd-amd64 hurd-i386 m68k powerpc ppc64 sh4 sparc64 x32`）；
  loong64 已转入主仓库。来源：<https://deb.debian.org/debian-ports/dists/sid/Release>。

> Debian wiki 的 Ports/loong64 页面（<https://wiki.debian.org/Ports/loong64>）
> 部分内容仍写“unofficial/not released”，与 2026-12-26 的 sid 主仓库索引不一致；
> 正式数据以 Release/Packages 索引为准，wiki 作为背景参考。

### 5.2 Debian 构建规模

- Debian sid main `Sources`：43,840 个源码包，其中 `Architecture: all` 22,573 个，
  非 all（架构相关）21,267 个。
- Debian sid loong64 二进制包：74,728 个（main 74,003；contrib 248；
  non-free 395；non-free-firmware 82），覆盖 42,159 个唯一源码包名；
  其中 main 覆盖 41,769 个。
- buildd loong64(sid) 页面（<https://buildd.debian.org/status/architecture.php?a=loong64&suite=sid>，2026-12-26）：
  页面标题 20,711 packages；Installed 19,697；Build-Attempted 94；Failed 59；
  Needs-Build 95；Uploaded 32；BD-Uninstallable 219；Auto-Not-For-Us 508；Building 6。
  该页面口径与源码索引非 all 的 21,267 不完全一致，引用时应注明。
- buildd 机器：loongson-conova-01/02/03、loongson-tecnico-01/02/03。
- Debian loong64 启动链包（sid）：`grub-efi-loong64 2.14-5`、
  `linux-image-loong64 7.3.11-1`、`systemd-boot 263-1`；无 `shim-signed` loong64 包。

### 5.3 映射结果（Ubuntu Noble release 37,306 为分母）

| 指标 | 数量 | 比例 |
|---|---:|---:|
| 同名源码包在 Debian loong64 任一组件已构建 | 33,283 | 89.2% |
| 同名源码包在 Debian main loong64 已构建 | 32,949 | 88.3% |

| Ubuntu 组件 | Noble release 源码包 | Debian loong64 任一组件映射 | Debian main 映射 |
|---|---:|---:|---:|
| main | 2,390 | 1,831 | 1,822 |
| restricted | 23 | 0 | 0 |
| universe | 34,387 | 31,098 | 31,075 |
| multiverse | 506 | 354 | 52 |

版本关系（33,283 个已映射 release 源码包）：Debian sid 更高 27,609；完全相同 5,539；
Ubuntu Noble 更高 135。

> 限制：Debian sid 版本普遍新于 Ubuntu Noble；映射只表示“该源码包在 Debian loong64
> 已被构建/维护”，不等于 Ubuntu Noble 对应版本可直接复用，也不代表补丁/ABI 兼容。
> 完整映射见 [manifests/debian-loong64-to-ubuntu-noble.csv.xz](../manifests/debian-loong64-to-ubuntu-noble.csv.xz)
> 和 [reports/debian-mapping.md](../reports/debian-mapping.md)。

## 6. 关键源码包与补丁差异

对以下包比较了 Ubuntu Noble 基线与 Debian 同版本（或最近可比较版本）的
`debian/patches`：

| 包 | Ubuntu Noble 基线 | Debian 对比版本 | 观察 |
|---|---|---|---|
| binutils | 2.42-4ubuntu2 | 2.42-4 | 补丁文件数 29/29，集合相同；Ubuntu 无额外 loong64 专用补丁；控制文件已定义 loong64 原生包 |
| gcc-13 | 13.2.0-23ubuntu4 | 13.2.0-23 | Ubuntu 多 4 个 Ada/PR114533 补丁；无 loong64 专用差异；控制文件已定义 loong64 原生 gcc/g++ 包 |
| glibc | 2.39-0ubuntu8 | 2.39-1 | 补丁数 111/91；Ubuntu 多 AppArmor/Ubuntu 补丁；loong64 支持在 `debian/sysdeps/loong64.mk` 和 `git-updates.diff` 中 |
| dpkg | 1.22.6ubuntu6 | 1.22.6 | 无 `debian/patches`；changelog 记录 loong64 架构支持已恢复（1.21.21 起） |
| apt | 2.7.14build2 | 2.7.14 | 无 `debian/patches`；无 loong64 专用补丁；Build-Depends 的 libseccomp-dev 排除 loong64 |
| systemd | 255.4-1ubuntu8 | 255.4-1 | Ubuntu 补丁集含 16 个 Ubuntu 专用补丁；无 loong64 专用补丁；`systemd-boot` 架构列表不含 loong64 |

补充核实：

- Ubuntu `grub2` 2.12-1ubuntu7 / updates 2.12-1ubuntu7.3 的打包平台列表无
  `grub-efi-loong64`；但 GRUB 2.12 上游源码含 `grub-core/kern/loongarch64/`。
- Ubuntu `libseccomp` 2.5.5-1ubuntu3 / updates .1 无 loong64 补丁；
  Debian 2.5.5-2 changelog 明确“Backport support for syscalls ... and loongarch64”，
  并包含 `arch_Add_64-bit_LoongArch_support.patch` 等补丁。
- Debian systemd 257.2-2 changelog：“Enable libseccomp on loong64 and hppa”
  “Enable UEFI on loong64”。
- Ubuntu `shim` 15.8-0ubuntu1 的 `Architecture: amd64 arm64`。
- Ubuntu `linux` 6.8.0-31.31 / updates 6.8.0-163.163 的 `Architecture` 字段均为
  `all amd64 armhf arm64 ppc64el s390x i386 riscv64`，不含 loong64；
  `debian.master/config/annotations` 的 ARCH 行同样无 loongarch64。
- Linux 6.8 上游 `arch/loongarch/kernel/cpu-probe.c` 已识别 LA464/LA664；
  `arch/loongarch/Kconfig` 文本提到 Loongson-2K2000/2K3000/3A5000/3C5000/3D5000。
- Linux 6.14 合并队列中的 `loongson_edac` 驱动支持 3A5000/3C5000/3D5000/3A6000/3C6000
  （Phoronix 2025-01-05），说明 6.8 基线缺少该 ECC 支持。

## 7. Bootstrap 可行性

### 7.1 推荐路线

**主路线：Ubuntu Noble amd64 宿主 + Ubuntu 官方 loong64 交叉工具链 + qemu-user-static，
先交叉构建最小运行时，再在 loong64 rootfs 中切换到原生构建。**

理由：

- 目标 ABI 与 Noble 对齐：交叉工具链自带 glibc 2.39、linux headers 6.8、GCC 13.3；
- 避免在 Debian sid（glibc 更新）上链接最终 Ubuntu 二进制导致 GLIBC 符号版本不兼容；
- 可直接使用 QEMU user-mode 运行/测试 loong64 二进制；
- 官方交叉工具链来自 Ubuntu 仓库，来源清晰、版本可锁定。

**辅助路线：Debian loong64 机器/porterbox 原生验证。** 用于验证补丁和构建行为，
但 Debian 二进制不得进入最终仓库；Debian sid 宿主 glibc 较新，不能直接链接最终二进制。

### 7.2 最小 Bootstrap 集合

- 最小运行时（Essential + Priority required）：**73 个二进制包 / 50 个源码包**，
  见 [manifests/minimal-rootfs-packages.csv](../manifests/minimal-rootfs-packages.csv)。
- 自举种子（在最小运行时基础上增加工具链和包管理）：
  `binutils, gcc-13, apt, debhelper, make-dfsg, pkgconf, python3-defaults,
  python3.12, libseccomp, debootstrap, sbuild`。
- 详细阶段与验收见 [docs/bootstrap-design.md](bootstrap-design.md) 和
  [manifests/bootstrap-package-set.yaml](../manifests/bootstrap-package-set.yaml)。

### 7.3 依赖环

- 50 个核心源码包的完整 Build-Depends 闭包：3,267 个源码包（启用 stage1/nocheck/nodoc），
  5 个 SCC，最大 SCC 3,087 个包。
- 最小集合中仍有 15 个源码包的自举环：
  `bzip2, debhelper, dpkg, libmd, libselinux, libsepol, libxcrypt, libzstd, lz4,
  ncurses, pcre2, perl, pkgconf, xz-utils, zlib`。
- 因此：M1 必须使用阶段 A 宿主工具（宿主 debhelper/perl/python 等）、
  build profiles（`stage1`、`nocheck`、`nodoc`）和裁剪 Build-Depends；
  不能机械地满足所有 Build-Depends。

## 8. 关键阻塞项与移植难点

| 阻塞项 | 证据 | 影响 | 建议 |
|---|---|---|---|
| Linux 6.8 内核 | `linux` 源码 Architecture 不含 loong64；config annotations 无 loongarch64 | 无法生成目标内核/headers；服务器特性缺失 | M1/M2 新增 loong64 内核配置与打包；按目标硬件回移植 6.14+ EDAC/RAS 等 |
| GRUB | 上游 2.12 有 loongarch64 EFI 代码；Ubuntu grub2 无 `grub-efi-loong64` 平台包 | 无法生成可启动 ESP 的 GRUB | M4 前增加 grub2 loong64 平台打包，参考 Debian `grub-efi-loong64` |
| shim / Secure Boot | Ubuntu `shim` 仅 amd64/arm64；Debian loong64 无 shim-signed | Secure Boot 链缺失 | 明确是否必须 Secure Boot；否则采用直接 UEFI 启动并记录限制 |
| libseccomp | Ubuntu 2.5.5-1ubuntu3.1 无 loong64 补丁；Debian 2.5.5-2 已回移植 | systemd/apt/chrony seccomp 不可用或需禁用 | 回移植 Debian loong64 补丁；更新相关 Build-Depends 架构列表 |
| systemd UEFI/seccomp | `systemd-boot` Architecture 不含 loong64；Debian 257.2-2 才启用 loong64 UEFI/seccomp | 影响启动管理/沙箱 | 评估 systemd 255.4 回移植范围；M2/M4 处理 |
| 安装器 | Subiquity/Curtin 不在 Noble 源码索引；casper/livecd-rootfs 无 loong64 引用 | M4 无法直接复用官方安装器 | M4 单独评估 snap/Subiquity 或替代安装流程 |
| 架构声明 | 585 个 Noble release 源码包 Architecture 显式排除 loong64（字段层面） | 需逐包修改/验证 | 优先处理 main；建立包状态数据库 |
| Build-Depends 架构排除 | apt/systemd/chrony/libseccomp/linux/qemu 等 | 功能裁剪或构建失败 | 逐项审查并回移植/放宽限制 |

## 9. 硬件兼容性摘要

- 目标硬件信息尚未提供；在硬件明确前不确定内核配置、启动方式或 ISO 方案。
- 候选 CPU 家族：3A5000/3C5000/3D5000（LA464）、3A6000/3C6000 系列（LA664）；
  Loongson 2025-06-26 发布 3C6000 系列（3C6000/S 16C32T、3C6000/D 32C64T、
  3C6000/Q 60/64C 120/128T）。
- Linux 6.8 已识别 LA464/LA664，但 Ubuntu Noble 内核未启用 loong64；
  Debian sid 已有 `linux-image-loong64`、`grub-efi-loong64`、`systemd-boot`，
  可作为参考实现。
- 必须真机验证：安装、重启、网络、存储 I/O、故障恢复、压力场景；不能仅凭 QEMU。
- 详细清单与待提供信息见 [docs/hardware-requirements.md](hardware-requirements.md)。

## 10. 风险与资源估算

### 10.1 主要风险

1. **内核/启动链风险（高）**：Noble 6.8 内核无 loong64 配置；GRUB/systemd-boot/shim
   支持不完整；真机固件差异大。
2. **ABI/版本风险（中高）**：若使用 Debian sid 宿主直接构建，可能链接到更新的 glibc；
   必须坚持 Ubuntu Noble 交叉工具链或 Noble 目标 chroot。
3. **自举环风险（中高）**：debhelper/dpkg/perl 等环；需要阶段 A 宿主工具和裁剪依赖。
4. **补丁维护风险（中高）**：libseccomp、systemd、grub2、内核等需要回移植；
   Ubuntu Noble 版本固定，安全更新需持续合并。
5. **硬件不可用风险（高）**：没有目标龙芯服务器就无法完成 M1 验收和 M4 验证。
6. **范围风险（高）**：Universe 34,387 个源码包，不能承诺全覆盖；先 Main。
7. **安装器风险（高）**：Subiquity/Curtin 为 snap，且无 loong64 适配证据。
8. **法律/许可风险（中）**：restricted/multiverse 的再分发限制需单独审查。

### 10.2 资源估算（粗略，待硬件到位后修正）

- 团队：1 名内核/硬件工程师、2–3 名发行版/包维护工程师、1 名构建基础设施/发布工程师、
  1 名 QA（可兼职）。
- 时间量级：
  - M1：约 4–8 人周（交叉工具链 + 最小 rootfs + 真机启动）
  - M2：约 6–10 人周
  - M3：约 6–12 个月（构建农场 + 仓库 + Main 覆盖）
  - M4：约 3–6 个月
  - Main-only 可用服务器总计约 12–24 人月；Universe 全覆盖远大于此，不应承诺。
- 存储：源码约 116 GB、单架构二进制约 158 GB（amd64 口径）；构建产物、日志、
  多套件、测试镜像建议预留 1–2 TB。
- 构建机：至少 1 台 amd64 构建管理机；LoongArch 构建节点数量取决于范围，
  Debian loong64 使用 6 台 buildd 机器作为参考。

> 以上为规划估算，不是承诺；不得据此宣称构建成功率或完成时间。

## 11. 结论与决策请求

### 结论

M0 可行性成立：Ubuntu Noble 源码 + Ubuntu 官方交叉工具链 + Debian loong64 经验，
足以启动一个自维护的 Noble Loong64 移植；但必须把内核、启动链、libseccomp/systemd、
安装器作为独立高风险工作包，并采用分阶段 bootstrap，而不是直接全量构建。

### 需要人工确认

1. 是否接受 **交叉 bootstrap 为主、Debian loong64 宿主为辅** 的 M1 路线（见 ADR）。
2. 目标龙芯硬件信息（CPU 型号/步进、主板、固件、存储、网卡、内存、测试机）。
3. 是否优先 3C6000（LA664）还是 3C5000/3A5000（LA464）。
4. 是否有 Secure Boot 硬性要求。
5. 是否接受“Main 优先、Universe 分批评估”的范围策略。

## 12. 主要来源

- Ubuntu Noble Release：<http://archive.ubuntu.com/ubuntu/dists/noble/Release>
- Ubuntu Noble Sources/Packages：`http://archive.ubuntu.com/ubuntu/dists/noble/...`
- Ubuntu 架构：<https://wiki.ubuntu.com/UbuntuSupportedArchitectures>
- Launchpad edk2 bug #2146540：<https://bugs.launchpad.net/ubuntu/+source/edk2/+bug/2146540>
- Debian sid Release：<https://deb.debian.org/debian/dists/sid/Release>
- Debian trixie Release：<https://deb.debian.org/debian/dists/trixie/Release>
- Debian ports README：<https://deb.debian.org/debian-ports/README>
- Debian buildd loong64：<https://buildd.debian.org/status/architecture.php?a=loong64&suite=sid>
- Debian wiki LoongArch：<https://wiki.debian.org/LoongArch>
- Debian wiki Ports/loong64：<https://wiki.debian.org/Ports/loong64>
- Debian snapshot：<https://snapshot.debian.org/package/systemd/257.2-2/>、
  <https://snapshot.debian.org/package/libseccomp/2.5.5-2/>
- Loongson 3C6000 发布：<https://www.loongson.cn/index.php/news/show?id=757>
- 中科院计算所 3C6000：<http://english.ict.cas.cn/events/annu/202504/t20250411_1041052.html>
- Linux 6.8 cpu-probe：<https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/arch/loongarch/kernel/cpu-probe.c?h=v6.8>
- Phoronix EDAC：<https://www.phoronix.com/news/LoongArch-ECC-EDAC-Driver>
- Loongson 固件：<https://github.com/loongson/Firmware>

更完整的来源列表见 [docs/sources.md](sources.md)。
