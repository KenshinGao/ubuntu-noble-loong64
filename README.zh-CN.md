# Noble Loong64

**Ubuntu 24.04 LTS（Noble）龙架构（LoongArch64）社区移植项目。**

**作者与维护者：** [KenshinGao](https://github.com/KenshinGao)  && DSH DeepSeek v4.1 Flash 1214

[English](README.md) | 简体中文

> **当前状态（2026-12-29）：QEMU 验证通过的可安装预览版（第 5 次候选 / attempt 5），不是正式发布版，不是 Ubuntu 官方发行版，也不属于 Canonical。**
>
> 当前镜像可以在 QEMU 中启动、安装到虚拟磁盘并重启进入已安装系统；但仍有下方列出的正式发布阻塞缺口。

**下载当前 ISO：** [GitHub Releases — iso-attempt5](https://github.com/KenshinGao/ubuntu-noble-loong64/releases/tag/iso-attempt5)

## 项目概述

Noble Loong64 是一个社区项目，目标是用 Ubuntu 24.04 LTS（Noble）的源码包、补丁、包元数据和构建/验证工具，建立可在 LoongArch 上运行的原生系统。本仓库包含用于生成 140 包最小系统、制作可安装 ISO 并在 QEMU 中验证的补丁、脚本、清单、测试与工程报告。

架构命名遵循发行版惯例：

- 内核、`uname -m`、systemd：**`loongarch64`**
- Debian/Ubuntu 包架构（`dpkg`、`apt`、`.deb`）：**`loong64`**
- GNU triplet：**`loongarch64-linux-gnu`**

项目当前明确处于工程预览阶段，不是受支持的发行版，不应部署到生产系统。

## 当前状态

截至 **2026-12-29**，当前候选为 **attempt 5**（2026-12-28 构建）。已在构建机和一台 LoongArch64 验证主机上通过 QEMU 9.1/TCG 测试。

| 项目 | 状态 |
|---|---|
| 从 ISO 通过 UEFI/GRUB 启动 | QEMU 已验证 |
| `Try Ubuntu Server` live 路径 | QEMU 已验证 |
| `Install Ubuntu Server (automated)` | QEMU 已验证 |
| 安装到虚拟磁盘并重启进入目标系统 | QEMU 已验证 |
| 目标系统 systemd 启动 | QEMU 已验证 |
| 包集合 | 140 个 dpkg 包；测试目标 140/140 安装 |
| 正式用户可见标签 | 当前候选已验证 |
| 从干净的 Ubuntu Noble 源码重建 | 部分完成；仍有正式发布阻塞缺口 |
| 交互式安装界面 | 未实现 |
| 安装后的网络 / OpenSSH | 未包含 |
| 内核模块打包（`linux-modules`、`/lib/modules`） | 未包含 |
| Secure Boot / UKI / systemd-boot | 未实现 |
| 物理机验证 | 未进行 |

当前 ISO 是 **140 包最小系统**。网络、OpenSSH 和内核模块打包的缺失符合当前自动化验证范围的设定，但不足以构成通用 Ubuntu Server 正式版。

## 当前候选 ISO

- 文件：`release-assets/ubuntu-24.04-live-server-loong64.iso`
- 大小：**133,468,160 字节**
- SHA-256：**`3ac551ee124ef8f342e6338848fd45969fc0a42e293fd5b15396e2b35cb6f470`**
- 启动链路：UEFI 固件 → GRUB → Linux 6.8.0-163-generic + initrd
- 启动菜单：`Try Ubuntu Server`、`Install Ubuntu Server (automated)`

ISO 已作为 prerelease（tag `iso-attempt5`）发布。`release-assets/` 仍是配套发布文件的本地暂存目录，已被 `.gitignore` 排除；发布工作流会从 `release-src/attempt5/` 重组 ISO 并附加到 prerelease。ESP、initrd、target ESP 和源码 tarball 目前仍只在本地暂存集合中。

## 已知限制与正式发布待办

以下缺口均明确公开：

1. **干净源码闭合未完成。** 当前 clean rebuild 覆盖 53/81 个 source、66/140 个包；28 个 source 仍因 Build-Depends 缺失而阻塞；19 个含本地补丁规则的 source 中仍有 14 个未完成受治理的补丁序列。上游 `.dsc` 签名校验/密钥环覆盖、完整可复现性仍未完成。
2. **没有生产签名。** 当前 release 校验和由社区/项目测试密钥签名，不是正式发布密钥；也没有 Canonical 签名或背书。
3. **安装后的 target 尚不完整，不能作为通用服务器使用。** 目标系统没有 `openssh-server`、`openssh-client`、`netplan.io`、`network-manager`、`ifupdown`，也没有网络配置。内核文件 `/boot/vmlinuz-6.8.0-163-generic` 存在，但 dpkg 中没有 `linux-image-*`/`linux-modules-*` 包，`/lib/modules` 不存在。
4. **安装器与启动链未完全闭合。** 没有交互式安装界面；完整的目标 GRUB 包及 NVRAM/BootOrder 处理尚未完成；当前候选不支持 Secure Boot、UKI、systemd-boot，也没有 LoongArch `shim`。
5. **未做物理机验证。** 目前所有验收都在 QEMU 中完成，真实 LoongArch 硬件上的启动与安装仍待验证。
6. **QEMU 验证夹具。** 当前测试使用外部 EDK2 UEFI 固件测试夹具；它不是生产固件交付物，也没有嵌入 ISO。

在宣称正式发布前，需要补齐上述缺口，然后重新构建、重新签名并再做一轮 host QEMU 验收。

## 仓库结构

| 路径 | 用途 |
|---|---|
| `patches/` | 应用于 Ubuntu 24.04 源码包的补丁 |
| `scripts/` | 构建、打包、发布与 QEMU/测试脚本 |
| `docs/` | 架构、决策、启动/安装器说明与工作交接记录 |
| `manifests/` | 包/源码映射与构建清单 |
| `tests/` | 验证辅助脚本与测试用例 |
| `reports/` | 历史工程报告、日志与证据 |
| `release-src/attempt5/` | GitHub Actions 发布工作流使用的 ISO 分片与 release notes |
| `release-assets/` | 本地 GitHub Releases 暂存目录（gitignore；不进入仓库历史） |
| `AUTHORS` / `MAINTAINERS` | 项目作者与维护者 |
| `README.zh-CN.md` | 简体中文 README |
| `NOTICE.md` | 许可与第三方声明 |
| `PUBLIC_EXPORT.md` | 本公开快照的范围与脱敏说明 |

历史报告可能包含内部任务/里程碑编号和中间实验状态；当前公开状态以本 README 为准。

## 构建与验证

本仓库是工程工作树，不是开箱即用的发行版构建器。构建以 Ubuntu 24.04 LTS 源码包为起点，需要装有 LoongArch 交叉工具链、target sysroot 和打包辅助工具的 Ubuntu 构建主机；验证需要支持 LoongArch 的 QEMU 9.1 以及外部 EDK2 UEFI 固件夹具。

建议从以下文档开始：

- [docs/architecture.md](docs/architecture.md) — 总体结构与启动链路
- [docs/handoff.md](docs/handoff.md) — 详细构建/工作状态与命令
- [docs/decisions/](docs/decisions/) — 设计决策与已接受约束
- [scripts/](scripts/) — 构建、发布与测试入口
- [reports/](reports/) — 验证证据与历史结果

部分测试脚本曾用于私有实验室验证主机。本公开导出已把硬编码的内网地址替换为文档保留地址，使用者需按自身环境调整。目前没有开箱即用的 CI 工作流。

## Release 资产与验证

当前 ISO 已附加到 GitHub prerelease `iso-attempt5`，同时上传了 `.sha256` 校验文件。本地 `release-assets/` 暂存区仍包含完整的 attempt 5 release 集合：

- `ubuntu-24.04-live-server-loong64.iso`
- `ubuntu-24.04-live-server-loong64.esp.img`
- `ubuntu-24.04-live-server-loong64.initrd`
- `ubuntu-24.04-live-server-loong64-target-esp.img`
- `release-bundle/`：源码仓库 tarball、`SHA256SUMS`、分离签名、release keyring 文件及签名声明

ISO 的 SHA-256 见上。签名校验文件位于 `release-assets/release-bundle/SHA256SUMS`，引用核心产物的相对路径；验证时请保持目录结构。签名使用社区项目密钥，指纹为 `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`；该密钥不是 Canonical 密钥，不代表 Ubuntu 官方状态。

源码仓库 tarball 包含当前源码元数据与包，用于 provenance 与许可证合规；它的存在不改变上文所述 clean-source 尚未闭合的状态。

## 公开导出说明

本 GitHub 副本来自私有工作树的脱敏导出。凭据、私钥、硬件清单、原始主机日志归档以及大型构建缓存均已排除；内网 IPv4 地址已替换为文档保留地址。详情见 [PUBLIC_EXPORT.md](PUBLIC_EXPORT.md)。历史工程报告仍可能包含内部任务编号和记录；这些内容作为项目证据保留，不构成兼容性保证。

## 许可与声明

项目尚未选定全局许可证。在加入 `LICENSE` 文件之前，项目自有代码和文档不授予任何许可。第三方源码包、Linux、QEMU、EDK2、GRUB、Ubuntu 等组件仍遵循各自许可证；详见 [NOTICE.md](NOTICE.md)。

Ubuntu 与 Canonical 是 Canonical Ltd. 的商标。本项目与 Canonical 没有关联，也未获得其认可或支持。

## 总结

- **这是什么：** 一个处于 QEMU 验证预览阶段的 Ubuntu 24.04 LTS LoongArch 社区移植。
- **这不是什么：** 不是 Ubuntu 官方发行版，不是生产级服务器镜像，也不是完全可复现的发行版。
- **下一步：** 完成 clean-source 闭合、补齐目标系统功能、建立正式签名密钥、重新构建并重复验证。
