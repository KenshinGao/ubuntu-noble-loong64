# Noble Loong64 AI 团队工作约定

> 更新时间：2026-12-27
> 项目经理/技术负责人：`lead`
> 当前阶段：M0 已完成并提交；M1 进行中（W2/W3 已构建，W3 rootfs 已通过本地 QEMU 9.1
> 启动冒烟；2026-12-27 已 SSH 接入龙芯 openEuler 主机并完成只读硬件采集；QEMU 9.1 已在
> `/home/m1-vm/` 隔离构建；M1-vm 启动与 dpkg 基础包安装已在专用 VM（TCG）通过；systemd
> seccomp 阶段构建成功；用户已授予龙芯试验机完全试验授权并提供备份盘，已完成整机备份；
> M1-baremetal 本地 QEMU 通过、真机 kexec 未通过（无结果文件）；用户指示禁用 BMC、只在
> 试验机跑 QEMU 测试，M1-baremetal 暂停；M2 共享依赖 11 源包/35 `.deb` 已构建、apt 依赖
> 闭包分析完成，unbound/gnutls28/chrony/apt 待构建）

## 1. 团队结构

| 角色 | 名称 | 主要职责 |
|---|---|---|
| 项目经理/技术负责人 | `lead` | 目标拆解、任务分配、架构决策、Git 集成、用户沟通 |
| 工具链/交叉 Bootstrap 工程师 | `toolchain-eng` | 交叉工具链、工具链源码构建、最小 rootfs |
| 内核与启动链工程师 | `kernel-boot-eng` | Linux 6.8 loong64 内核配置/打包、GRUB/systemd-boot/shim |
| 核心包补丁工程师 | `seccomp-systemd-eng` | libseccomp/systemd/apt/chrony 等补丁与 Build-Depends |
| 构建基础设施工程师 | `buildfarm-eng` | 构建脚本、sbuild/debootstrap、本地仓库、可追溯性 |
| QA/硬件验证工程师 | `qa-hw-eng` | 硬件信息采集、QEMU/真机测试、验收清单 |
| 安装器/镜像审计工程师 | `installer-eng` | Subiquity/Curtin、casper、livecd-rootfs、debootstrap |

所有 AI 员工与 `lead` 使用同一模型（`workbuddy-global/deepseek-v4.1-flash`），
共享同一工作目录 `/data/dsh/ubuntu-loongarch64`。

## 2. 工作区与文件所有权

- 所有员工在同一个 Git 工作区工作；**只有 `lead` 执行 `git add` / `git commit` / 分支操作**。
- 员工不得执行 `git checkout`、`git reset`、`git clean`、`git rebase` 等会改变他人工作的命令。
- 每个员工只写自己负责的目录/文件（见 `docs/team/backlog.md` 的“写入范围”）。
- 需要修改他人负责的文件时，先通过 `send_message` 通知 `lead`，由 `lead` 协调。
- 原始数据放 `data/raw/`（Git 忽略），解包源码放 `data/processed/`（Git 忽略）；
  最终交付物放 `docs/`、`manifests/`、`reports/`、`scripts/`、`patches/`、`tests/`。
- 不得把大体积原始数据、构建产物、`.deb` 提交进 Git。

## 3. 宿主与权限

- 用户已授予全部权限；但为了可复现和避免冲突，**默认只做只读/工作区内操作**。
- 除 `toolchain-eng` 的 W1 任务外，任何员工不得执行 `apt install/remove/upgrade`、
  修改 `/etc`、修改系统目录、安装内核模块或启动服务。
- `toolchain-eng` 的 W1 仅允许安装 `docs/team/backlog.md` 中列出的固定版本交叉工具链包，
  不得升级/删除其他系统包；执行前后记录 `dpkg-query -W` 和日志。
- 不制作 ISO；不修改宿主用户空间；不把 Debian 二进制包混入最终仓库。
- 遇到需要更高权限或破坏性操作时，停止并在最终消息中报告 `lead`，由 `lead` 决策。

## 4. 事实与来源规则

- 结论必须附来源 URL、访问日期、适用发行版/版本；优先官方 Release/Packages/Sources、
  Launchpad、Debian Ports/Wiki、Linux 上游、Loongson 官方。
- 区分“官方支持”“社区移植”“交叉编译支持”“完整原生发行版”。
- 不确定的结论标记“待验证”；不得编造包数量、成功率、硬件兼容性或工期。
- 不要重复 M0 已完成的统计；直接引用 `docs/m0-progress.md`、`manifests/`、`reports/`。

## 5. 沟通与交付

- 员工启动后先读：`docs/team/README.md`、`docs/team/backlog.md`、`docs/m0-progress.md`、
  与自身任务相关的 M0 文档。
- 任务完成时返回：产出文件清单、关键结论（带来源）、阻塞项、下一步建议。
- 阻塞或需要决策时用 `send_message` 给 `lead`，不要自行扩大范围。
- 员工不直接向用户汇报；最终由 `lead` 汇总。
- 产出文档使用中文，路径/命令/包名保留英文原文。

## 6. 当前优先级

1. **P0（立即）**：为 M1 做可离线准备——交叉工具链 W1 验证、libseccomp 补丁、
   内核/启动链方案、构建脚本、测试/硬件清单。
2. **P1（服务器可用后）**：真机信息采集、最小 rootfs 启动、原生构建验证。
3. **P2（后续）**：M2 基础服务器、M3 构建农场/仓库、M4 安装器/ISO。

## 7. 当前决策

- M1 主路线：Ubuntu Noble amd64 + Ubuntu 官方 loong64 交叉工具链 + qemu-user-static；
  Debian loong64 宿主仅作验证（见 `docs/decisions/0001-bootstrap-strategy.md`）。
- 目标服务器：龙芯 openEuler 主机已通过 SSH 接入（2026-12-27，密码按用户明确指示记录在
  README），已完成只读硬件采集；M1-vm 在专用 KVM/QEMU 虚拟机中验证（TCG 已通过）。
  2026-12-27 用户另授予试验机完全试验授权并提供备份盘，已完成整机备份；M1-baremetal
  本地 QEMU 通过，真机 kexec 未通过（16:22 重启恢复但无结果文件）；用户指示禁用 BMC、
  只在试验机跑 QEMU 测试，M1-baremetal 暂停（见 ADR 0005、
  `docs/work/m1-baremetal.md`）。
