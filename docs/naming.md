# 架构与发布命名（Architecture & Release Naming）

- 日期：2026-12-27（用户指示）
- 状态：生效；负责人：lead
- 适用范围：构建、安装后系统、最终发布 ISO/rootfs/安装器/APT 仓库与用户可见菜单/标签。

## 1. 内核 `uname` 架构与 Debian/Ubuntu 包架构不同（不要混改）

| 层次 | 正确值 | 验证方式/证据 |
|---|---|---|
| 内核 machine / `uname -m` / systemd 检测 | **`loongarch64`** | T61 guest 日志 `systemd[1]: Detected architecture loongarch64.`；`M2_APT_VERIFY_KERNEL=Linux 6.8.0-124-generic loongarch64`、`Linux 6.8.12 loongarch64`；硬件采集报告 `uname -m` = `loongarch64` |
| Debian/Ubuntu 用户态/包架构 | **`loong64`** | `dpkg --print-architecture` = `loong64`；包文件名 `systemd_255.4-1ubuntu8.19_loong64.deb`；`dpkg-deb -f <deb> Architecture` = `loong64`；APT architecture = `loong64` |
| GNU 工具链 triplet | **`loongarch64-linux-gnu`** | 内核日志 `loongarch64-linux-gnu-gcc-13`；configure triplet |
| systemd 单位/检测 | `loongarch64`（来自 uname） | `Detected architecture loongarch64.` |

结论：

- `loongarch64` 与 `loong64` **同时存在且都是正确的**：前者是内核 UTS machine，后者是 Debian/Ubuntu 的 dpkg/apt 架构名。这是 Debian/Ubuntu loong64 移植的标准约定。
- **不要把 dpkg/apt 架构、`.deb` 文件名后缀、仓库 `Architectures:` 从 `loong64` 改成 `loongarch64`**，否则与 Ubuntu Noble 的包元数据/APT 架构不匹配，会破坏安装/升级。
- 如果将来某镜像的实际 `uname -m` 显示 `loong64`，那是内核 UTS 构建异常，需要修内核；不是改包架构。当前全部已检查日志均显示 `loongarch64`。
- 日志中的 `loong64` 常见于包文件名、sysroot 路径、构建目录、内部 hostname/测试服务名；这些不是 `uname -a`。最终发布命名见第 2 节，内部测试名不得带入用户可见发布产物。

## 2. 最终发布命名规范（用户 2026-12-27 23:37 指示）

目标：最终打包/安装后的用户可见部分向 **Ubuntu 24.04 LTS (Noble) loong64 正式版风格**靠拢，**不出现 M1–M4、Txx 任务号、`m2-systemd`、`m4-live`、`m4-grub`、`t60`/`t61`/`t63` 等内部标记**。项目仍保持“社区/自维护移植，不代表 Canonical 官方支持”的声明，不冒充官方镜像。

最终产物必须做到：

- ISO/镜像文件名：采用 Ubuntu 风格基础名，例如 `ubuntu-24.04-live-server-loong64.iso`（点版本用构建变量，禁止 `M1`–`M4`/`Txx`/`m4-live` 等）；校验文件同名加 `.sha256`。
- ISO volume label / 启动菜单：`Ubuntu 24.04 LTS loong64`（受 ISO 长度限制时截短）；GRUB 菜单使用正式准确选项：默认 live `Try Ubuntu Server`、自动安装 `Install Ubuntu Server (automated)`、安装后 `Ubuntu Server`（T66 attempt3；不写 `Try or Install` 除非存在交互安装器）；不得出现 T61/“full systemd”/任务号/调试标记。
- 主机名与系统身份：默认 `ubuntu-server`（或 `ubuntu`），不得使用 `loong64-m2-systemd-full-t60` 等内部名；`/etc/os-release`、`/etc/issue` 使用 Ubuntu 字段；不添加带任务号的 `/etc/m4-*` 用户可见文件。
- rootfs/initramfs 中不得默认启用仅用于里程碑验证的 smoke service/unit（例如 `m2-systemd-*-smoke.service`）或把 `M1_`/`M2_`/`M4_` 标记打印到正常启动串口；内部诊断仅保留在构建日志/CI，不进入发布镜像默认启动路径。
- 安装器/目标系统启动项：使用正式 Ubuntu 风格名称，如 `Ubuntu 24.04 LTS`（可带 `loong64`），不能出现“installed via M4 B2”等。
- APT 仓库（与 T62 协作）：`Origin: Ubuntu`、`Label: Ubuntu`（或 `Ubuntu 24.04 LTS loong64`）、`Suite: noble`、`Codename: noble`、`Architectures: loong64`、`Components: main`；密钥/签名正常；Release/InRelease/Packages 中不得出现内部任务号；包名/版本沿用 Ubuntu Noble 版本体系，不改架构名。
- 内部文档、任务报告、提交信息、构建日志可继续使用 M1–M4/Txx 任务号；它们不是用户可见发布产物。

实现与审计：T63（`m4-live`）的 `reports/work/release-naming-report.md`，T62（`qa-dpkg`）的 `reports/work/m3-signed-repo-report.md`。在最终 ISO/安装器构建时，以上检查必须作为发布门槛，不能仅作为建议。

## 3. 快速自检

```bash
# guest / 安装后系统
uname -m                         # 期望 loongarch64
dpkg --print-architecture        # 期望 loong64
gcc -dumpmachine                 # 期望 loongarch64-linux-gnu
dpkg-deb -f pkg.deb Architecture # 期望 loong64

# 最终用户可见产物中不应出现内部里程碑标记
strings <iso/initrd/grub.cfg/os-release/installer> | grep -E 'M[1-4][^0-9]|T[0-9]{2}|m2-systemd|m4-live|m4-grub|loong64-m2' && echo "FOUND internal label"
```

（内部报告/构建日志中的任务号不计入上述发布产物检查。）

## 4. T63 实现状态（2026-12-27）

- `scripts/release/` 已实现 release profile、模板、校验、release rootfs prepare、
  initramfs/ISO 构建与 installed-root finalizer；详见
  `reports/work/release-naming-report.md`。
- 当前 profile 值：ISO `ubuntu-24.04-live-server-loong64.iso`（可用 `UBUNTU_VERSION=24.04.1`
  得到点版本名）、ISO volume label `Ubuntu 24.04 LTS loong64`、ESP/FAT labels
  `UBUNTU`/`UBUNTU_EFI`、live GRUB `Try Ubuntu Server` + `Install Ubuntu Server (automated)`（T66 T64-owned override；T63 default `Try or Install` 为历史）、installed GRUB
  `Ubuntu Server`、hostname `ubuntu-server`；release rootfs 为 140 包，已移除 T60 smoke/
  manifest/内部配置，`/etc/os-release`/`/etc/issue` 与 stock Ubuntu 字节一致，machine-id 为空。
- T62 仓库（`data/processed/ubuntu-noble-loong64-apt-repo`）Release/InRelease 已通过校验：
  `Origin: Ubuntu`、`Label: Ubuntu 24.04 LTS loong64`、`Suite: noble`、`Codename: noble`、
  `Architectures: loong64`、`Components: main`；lead 确认接受 versioned Label
  `Ubuntu 24.04 LTS loong64`（checker 同时接受 `Ubuntu`），旧 `m3-signed-repo` 的
  `M3 Local` 仅历史、不用于 release。
- 尚未完成：APT source URI/keyring 写入、full-systemd 安装器/target grub-install、最终
  release initrd/ISO/ESP 构建及主机 UEFI QEMU 复测 → T64；systemd-boot initrd overlap 与
  固件 provenance/Secure Boot 决策仍开放（见 R30/R32）。
- 非官方声明保持：这些命名是接近 Ubuntu 的社区 release-profile/候选，未经用户/lead
  明确签核不得对外宣称为官方 Ubuntu 发布。
