# ADR 0001：M1 Bootstrap 路线

- 状态：提议（M0 审计结论；等待人工确认）
- 日期：2026-12-26
- 决策范围：M1（Bootstrap 与基础工具链），不影响 M3/M4 的最终仓库/ISO 方案

## 背景

- Ubuntu Noble 没有官方 loong64 发行版/软件包，但 Noble 源码中 `binutils`、`gcc-13`、
  `glibc` 已有 loong64 支持，且 Ubuntu updates/security 提供 amd64 宿主用的完整
  loong64 交叉工具链（GCC 13.3 / glibc 2.39 / binutils 2.42 / linux headers 6.8）。
- Debian sid 已把 loong64 纳入主仓库，构建基础设施成熟（buildd 页面 Installed 19,697），
  但 Debian sid 的 glibc 更新，且 Debian 二进制不能混入最终 Ubuntu 仓库。
- 核心包 Build-Depends 存在自举环（最小集合中 15 个源码包 SCC；完整闭包 3,267 个源码包），
  不能机械地全量拓扑排序。

## 决策

**M1 采用“Ubuntu Noble amd64 宿主 + Ubuntu 官方 loong64 交叉工具链 +
qemu-user-static”的交叉 bootstrap 为主路线；Debian loong64 机器/porterbox 作为
补丁验证和原生构建验证的辅助环境。**

具体：

1. 宿主使用 Ubuntu Noble amd64，锁定交叉工具链版本（见 `docs/sources.md`）。
2. 交叉构建最小运行时和工具链，组装最小 rootfs。
3. 在 rootfs 中（QEMU 或真机）切换到原生构建。
4. 最终 rootfs/仓库不包含 Debian 二进制；Debian 只作为构建环境或补丁参考。
5. 所有补丁、构建命令、日志、产物校验值可追溯。

## 理由

- **ABI 对齐**：使用 Ubuntu Noble 交叉工具链，目标 glibc 2.39 / linux headers 6.8，
  与 Noble 基线一致；避免 Debian sid 的较新 glibc 污染最终二进制。
- **可复现**：工具链来自 Ubuntu 仓库，版本可锁定；QEMU user-mode 可在 amd64 上做冒烟测试。
- **降低前置依赖**：不需要先有可运行的 LoongArch 系统即可开始；适合作为 M1 起点。
- **保留验证能力**：Debian loong64 宿主可用于验证补丁和构建行为，但不作为最终用户空间。

## 后果

### 正面

- M1 可以在没有龙芯硬件的情况下完成 QEMU 部分的 bootstrap 验证；
- 目标 ABI 与 Noble 一致；
- 工具链来源清晰。

### 负面/风险

- 并非所有 Ubuntu 源码包都能直接交叉构建，部分包需 QEMU 原生构建或 patch；
- 交叉构建时 Build-Depends 的架构限定（`[amd64 ...]`）需要逐项处理；
- 需要额外的宿主准备和日志记录；
- 真机验收仍然不可省略。

## 备选方案

1. **纯 Debian loong64 宿主原生构建**：上手快，但 glibc 版本污染风险高，且容易混入
   Debian 二进制；仅作为辅助/验证。
2. **纯 QEMU 系统模拟**：可用于开发，但性能差且不能替代真机；仅作为验证。
3. **等待 Ubuntu 官方支持 loong64**：当前无官方计划/支持，不满足项目目标。

## 相关文件

- [docs/bootstrap-design.md](../bootstrap-design.md)
- [docs/m1-plan.md](../m1-plan.md)
- [manifests/bootstrap-package-set.yaml](../../manifests/bootstrap-package-set.yaml)
- [manifests/build-priorities.yaml](../../manifests/build-priorities.yaml)
