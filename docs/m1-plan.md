# M1 实施计划：Bootstrap 与基础工具链

> 状态：**计划，未开始**。进入 M1 前需要人工确认 M0 结论和硬件信息。
> 目标：可复现的构建宿主、LoongArch GCC/Binutils/Glibc、dpkg/apt 基础能力、
> 最小 Noble Loong64 RootFS、构建日志和测试报告；能在真实龙芯硬件上运行该 RootFS，
> 并原生构建、安装和运行基础 Ubuntu 源码包。

## 1. 入口条件

- M0 报告和 ADR 经人工确认；
- 用户提供目标硬件信息（见 [hardware-requirements.md](hardware-requirements.md)）；
- 至少 1 台 amd64 构建管理机（可联网获取 Ubuntu Noble 包/源码）；
- 目标 LoongArch 机器或 QEMU 环境可用；
- 明确是否接受“先交叉 bootstrap，再真机原生构建”的路线。

## 2. 范围

### 做

- 固定版本的构建宿主说明与校验值；
- 使用 Ubuntu Noble 官方交叉工具链做 loong64 交叉构建；
- 最小 rootfs（Essential + required + dpkg/apt 等）；
- 在 rootfs 中切换原生构建；
- 最小测试与日志；
- 补丁记录（libseccomp、内核配置、必要的 Build-Depends 修改等）。

### 不做

- 不制作 ISO（M4）；
- 不构建完整 Universe；
- 不建立正式生产仓库/签名（M3）；
- 不承诺所有包都能移植。

## 3. 工作包

### W1：宿主准备与可复现性

任务：

1. 在 amd64 宿主安装并锁定以下包（记录版本和 SHA256）：
   `binutils-loongarch64-linux-gnu`、`gcc-13-loongarch64-linux-gnu`、
   `g++-13-loongarch64-linux-gnu`、`gcc-14-loongarch64-linux-gnu`、
   `libc6-dev-loong64-cross`、`linux-libc-dev-loong64-cross`、`qemu-user-static`。
2. 记录宿主 `dpkg-query -W`、`/etc/os-release`、apt 源、时间；
3. 验证交叉编译器：

```bash
loongarch64-linux-gnu-gcc-13 -static -o /tmp/hello hello.c
qemu-loongarch64-static /tmp/hello
```

验收：交叉编译器可用；qemu-loongarch64-static 可运行目标二进制；宿主变更清单记录完整。

### W2：工具链源码构建

任务：

1. 交叉构建 `binutils`（目标 loong64 原生）；
2. 构建 `gcc-14`（至少 `gcc-14-base`）与 `gcc-13`（C/C++）；
3. 构建 `glibc` 2.39（按 stage1/stage2 配置）；
4. 记录每个包的源码版本、补丁、构建命令、日志和 SHA256；
5. 遇到交叉构建失败时记录失败原因和所需补丁，不在宿主上“就地修补”。

验收：产出 loong64 的 binutils/gcc/glibc .deb；可编译并运行 hello world。

### W3：最小 rootfs

任务：

1. 交叉构建 `dpkg` 与最小运行时源码集合（见
   [minimal-rootfs-packages.csv](../manifests/minimal-rootfs-packages.csv) 的 50 个源码包）；
2. 组装 rootfs；不要安装 Debian 二进制包；
3. 验证 `dpkg --print-architecture` = `loong64`；
4. 验证 `dpkg -i` 安装/卸载本地 .deb；
5. 记录 rootfs 中每个包的来源和版本。

验收：rootfs 能在 QEMU 中启动并运行基本命令；能在真机上启动（如硬件可用）。

### W4：原生自举与构建工具

任务：

1. 在 rootfs 中构建 `apt`、`perl`、`python3.12`、`python3-defaults`、`debhelper`、
   `make-dfsg`、`pkgconf`、`systemd`、`util-linux`；
2. 使用 `stage1`/`nocheck`/`nodoc` 和宿主 `:any`/`:native` 工具打破自举环；
3. 建立本地临时 APT 仓库（reprepro 或简单 `dpkg-scanpackages`），验证 `apt update`；
4. 记录失败包、失败阶段和阻塞原因。

验收：rootfs 中可原生构建至少一个 Ubuntu Noble 源码包；`apt update` 可用。

### W5：内核头文件与内核配置

任务：

1. 先产出 `linux-libc-dev`（loong64）——可先用交叉包临时验证，但最终必须由 Ubuntu
   `linux` 源码构建；
2. 新增/验证 loong64 内核配置（基于 Noble 6.8，参考上游 `arch/loongarch/configs/`）；
3. 构建内核镜像和模块（如硬件可用则启动）；
4. 记录缺失驱动/特性（ECC、RAS、PCIe、网卡、存储）。

验收：linux-libc-dev 由 Ubuntu 源码构建；内核能在 QEMU/真机启动到用户空间（按硬件可用性）。

### W6：补丁与 Build-Depends 调整

任务：

1. 回移植 `libseccomp` loong64 补丁（参考 Debian 2.5.5-2 / 2.6.0）；
2. 评估并修改 `systemd`/`apt`/`chrony` 的 `libseccomp-dev` 架构限制；
3. 记录所有 patch：来源、原因、适用版本、上游状态；
4. 对每个 Build-Depends 架构排除项给出“启用/裁剪/阻塞”结论。

验收：补丁记录完整；修改后的包可构建（至少 libseccomp）。

### W7：真机与 QEMU 测试

任务：

1. QEMU user-mode 冒烟测试；
2. 真机启动、网络、存储、重启测试（如硬件可用）；
3. 记录测试日志和硬件信息；
4. 形成 M1 测试报告。

验收：QEMU 测试通过；真机验收通过（如硬件可用，否则标记为未完成，不降级为通过）。

### W8：文档与交付

任务：

1. 更新 `docs/`、`manifests/`、构建日志；
2. 提交 M1 结果，等待人工确认进入 M2；
3. 建立问题清单和下一步优先级。

## 4. 建议的构建顺序（首轮）

1. 宿主准备（W1）
2. `binutils`（W2）
3. `linux-libc-dev`（先用交叉包验证；最终 W5 替换）
4. `glibc`（W2）
5. `gcc-14`（base）→ `gcc-13`（W2）
6. `dpkg` + 基础运行时（W3）
7. `perl` / `python3.12` / `debhelper` / `make-dfsg` / `pkgconf`（W4）
8. `apt` / `systemd` / `util-linux`（W4）
9. 其余基础服务器包（M2 范围）

> 该顺序是计划；实际必须依据构建日志和依赖检查调整。不要机械执行。

## 5. 风险与缓解

| 风险 | 缓解 |
|---|---|
| 交叉构建包不支持 | 用 QEMU 原生构建；记录并 patch；不修改宿主系统 |
| glibc/ABI 污染 | 只用 Ubuntu Noble 交叉工具链或 Noble 目标 chroot |
| Build-Depends 架构排除 | 逐项审查；回移植 libseccomp；必要时 patch 并记录 |
| 内核无法启动 | 先做 QEMU 验证；硬件问题单列；不把 QEMU 成功当硬件成功 |
| 自举环 | 宿主工具 + stage1/nocheck/nodoc + 裁剪依赖 |
| 真机不可用 | M1 可完成 QEMU 部分；真机验收必须等待硬件 |
| 范围蔓延 | M1 只做最小集合，不碰 Universe/ISO/生产仓库 |

## 6. M1 交付物

- 可复现的构建宿主说明（版本、校验值、命令）
- loong64 `binutils` / `gcc-13` / `glibc` 构建日志与产物
- 最小 Noble Loong64 RootFS（可启动）
- `dpkg`/`apt` 基础能力验证
- 补丁记录（libseccomp、内核配置等）
- 构建日志和测试报告
- 更新后的包状态数据库

## 7. M1 退出标准

- 真实龙芯硬件上可运行 RootFS（如硬件可用；否则明确标记未完成）；
- 可原生构建、安装、运行基础 Ubuntu Noble 源码包；
- 所有构建可复现，所有失败有记录；
- 人工确认后进入 M2。
