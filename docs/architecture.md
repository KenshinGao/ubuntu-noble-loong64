# 总体架构与当前状态

> 快照：2026-12-26。本文描述项目四层架构以及 M0 审计对每一层的结论。
> M0 只做调研和审计，**不制作 ISO**。

## 1. 四层架构

### 第一层：Bootstrap 与工具链

目标：建立可在 LoongArch 上原生构建和运行的基础环境，包括 GCC/G++、Binutils、
Glibc、Linux headers、dpkg、apt、基础 shell/coreutils。

M0 结论：

- Ubuntu Noble 的 `binutils`、`gcc-13`、`glibc` 源码已包含 loong64 支持/包定义；
  `dpkg` 1.22.6 已支持 loong64；`apt` 无 loong64 专用补丁，但 seccomp 依赖被架构列表排除。
- Ubuntu Noble updates/security 提供完整的 amd64→loong64 交叉工具链
  （`gcc-13/14-loongarch64-linux-gnu`、`libc6-dev-loong64-cross`、
  `linux-libc-dev-loong64-cross`、`binutils-loongarch64-linux-gnu`）以及
  `qemu-user-static`。
- 主要缺口：Linux 6.8 内核的 loong64 配置/打包；libseccomp 的 loong64 支持；
  `Architecture`/`Build-Depends` 中的显式架构列表。

### 第二层：Ubuntu Noble Loong64 Build Farm

目标：源码获取与版本锁定、Build-Depends 解析、构建队列、隔离构建、日志与产物归档、
自动测试、失败分类与补丁追踪。

M0 结论：

- `sbuild`、`buildd`、`debootstrap`、`autopkgtest`、`reprepro`、`aptly` 在 Noble 源码中存在，
  但**尚未在 LoongArch 上验证**；`sbuild`/`debootstrap` 为 Architecture: all。
- `wanna-build` 未在 Noble 主仓库的 amd64 索引中确认到二进制包，需要单独评估替代方案
  （sbuild + 自建队列，或使用 Debian 的 buildd/wanna-build 组件）。
- 核心包完整 Build-Depends 闭包存在巨大环（3,267 个源码包，最大 SCC 3,087），
  因此构建队列必须支持“阶段化/裁剪 Build-Depends”的 bootstrap 模式，不能只做普通拓扑排序。
- M3 再确定最终 Build Farm 选型；M1 先用 `dpkg-buildpackage`/`sbuild` 做最小验证。

### 第三层：Noble Loong64 软件仓库

目标：`noble` / `noble-updates` / `noble-security` / `noble-backports` / `noble-proposed`，
组件对应 main/universe/restricted/multiverse，具备 Packages/Sources、Release/InRelease、
GPG 签名、版本与源码追踪、安全更新、可重复构建与回滚。

M0 结论：

- Noble 源码归档约 116 GB（release 四组件）；单架构二进制归档约 158 GB（amd64 口径）。
- 规划仓库时必须保留源码、构建日志、补丁和签名元数据；建议至少预留 1–2 TB。
- restricted/multiverse 涉及版权/许可/再分发限制，需单独审查；M0 不承诺全部覆盖。

### 第四层：可安装的 Ubuntu Noble LoongArch Server

目标：LoongArch 内核、initramfs、UEFI/固件、GRUB、systemd、网络/存储、SSH、安装器、ISO、
升级与恢复流程。

M0 结论：

- Ubuntu Noble `linux` 源码 `Architecture` 不含 loong64，内核配置 annotations 无 loongarch64；
  需要新增内核配置和打包。
- GRUB 2.12 上游含 loongarch64 EFI 代码，但 Ubuntu Noble 的 grub2 打包没有
  `grub-efi-loong64` 平台包；Debian sid 已有 `grub-efi-loong64`。
- `shim` 仅 amd64/arm64；Debian loong64 也无 `shim-signed`。Secure Boot 链待评估。
- Ubuntu Noble 源码索引中没有 Subiquity/Curtin；Ubuntu Server 安装器以 snap 提供。
  `casper`/`livecd-rootfs` 未发现 loong64 引用。
- **M4 才制作 ISO；M0/M1 不制作 ISO。**

## 2. 当前阶段边界

| 阶段 | 内容 | 状态 |
|---|---|---|
| M0 | 可行性审计 | 数据与报告完成，等待人工确认 |
| M1 | Bootstrap 与基础工具链、最小 Noble Loong64 RootFS | 未开始；见 `docs/m1-plan.md` |
| M2 | 基础服务器系统（systemd/OpenSSH/网络/存储/时间/Python/OpenSSL） | 未开始 |
| M3 | 软件仓库与自动构建 | 未开始 |
| M4 | 可安装 ISO 与生产验证 | 未开始；M0 明确不做 ISO |

## 3. 关键设计约束

1. 最终仓库中的二进制包应由 Ubuntu Noble 对应源码包构建；Debian 二进制不得混入正式仓库。
2. 保持 Noble 版本基线，不随意升级 glibc/GCC/OpenSSL/systemd 等核心组件。
3. 所有架构补丁必须记录来源、原因、适用版本和上游状态。
4. 必须区分“官方支持”“社区移植”“交叉编译支持”“完整原生发行版”。
5. 不以 QEMU 启动成功代替真实龙芯服务器兼容性测试。
