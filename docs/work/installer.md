# Ubuntu Noble 安装器/镜像链审计与 M4 最小可行方案（T6）

> 负责人：`installer-eng`（向 `lead` 汇报）
> 审计日期：2026-12-26（Asia/Shanghai；所有 URL 与本地快照均于该日访问/下载）
> 状态：**M4 前置静态审计完成**；本文不制作 ISO、不安装/替换/升级宿主系统；
> 运行时结论均标注“待验证”，不代表已经在 loong64 上运行通过。
> 关联文档：[m0-progress.md](../m0-progress.md)、[package-compatibility.md](../package-compatibility.md)、
> [hardware-requirements.md](../hardware-requirements.md)、[m1-plan.md](../m1-plan.md)。

## 0. 结论摘要

1. **Ubuntu Server 安装器链在 Noble 中不是源码包，而是以 snap 分发的 Subiquity + Curtin。**
   本地 Noble 5-suite 源码快照（37,752 个唯一源码包）中没有 `subiquity`、`curtin`、
   `ubuntu-image`、`ubuntu-desktop-installer`；存在旧版桌面安装器 `ubiquity`（24.04.5），
   但不是 Ubuntu Server 使用的安装器。
2. **Subiquity 的官方 snap 没有 loong64：**
   - Snap Store `subiquity` 的 `24.04/stable`（revision 7424，版本 24.04.5）只有
     `amd64 arm64 ppc64el riscv64 s390x`；全部 track（18.04–27.04 与 latest）及
     各风险通道都没有 `loong64`。
   - `core22`、`core24`、`snapd` 的 snap 也没有 `loong64`。
   - Subiquity snap 声明 `base: core22`、`confinement: classic`，内置 `curtin 23.1.1`；
     源码 `snapcraft.yaml` 固定 `curtin` 到 commit `8c8ca80d22572e068a89badbbd53d6590ab9f17d`。
   - Debian sid main loong64 二进制索引中也没有 `snapd`、`subiquity`、`curtin`、`casper`、
     `livecd-rootfs`，说明“现成 loong64 snap 安装器生态”目前也不存在。
3. **Curtin（Subiquity 的安装后端）存在明确的 loong64 代码缺口（静态核实）：**
   - `PRIMARY_ARCHES = ['amd64', 'i386']`、`PORTS_ARCHES = ['s390x', 'arm64',
     'armhf', 'powerpc', 'ppc64el', 'riscv64']`，均无 `loong64`；
     `get_default_mirrors('loong64')` 直接抛出 `ValueError("No default mirror known for arch loong64")`。
   - UEFI 启动器映射 `get_grub_package_name()` 只列出了 `amd64/i386/arm64/riscv64`；
     其他架构（含 `loong64`）抛出 `ValueError('Unsupported UEFI arch ...')`。
     `curthooks` 在 loongarch64 上 `uses_grub(machine)` 返回真，因此静态路径会走到该错误。
   - `install_missing_packages()` 会按 `grub-efi-%s` 找 `grub-efi-loong64`；若
     `shim-signed` 或 `grub-efi-loong64-signed` 在仓库中存在才会安装签名包（Noble 两者都没有）。
4. **镜像构建链在多个入口硬编码了架构白名单/默认镜像：**
   - `livecd-rootfs 24.04.102` 入口 `live-build/auto/config` 的 `$ARCH:$SUBARCH`
     白名单没有 `loong64`，遇到即 `Unknown architecture target ...` 退出；
     默认镜像对非 `amd64/i386` 一律用 `ports.ubuntu.com/ubuntu-ports`（没有 loong64）。
   - `live-build`（Ubuntu 3.0~a57-1ubuntu49.1 的补丁）只为 `arm64`、`riscv64`
     增加内核 flavour 默认值；其 ISO 启动器脚本 `lb_binary_syslinux`/`lb_binary_grub2`
     只允许 `amd64/i386`。
   - `ubuntu-cdimage` 的 `etc/default-arches` 中 `ubuntu-server-live * noble-` 与
     `ubuntu-server daily-preinstalled noble` 均无 loong64；发布/日构建流水线未覆盖。
5. **`casper`、`cloud-init`、`netplan.io`：未发现 loong64 专用代码或显式架构排除，但都未构建/运行验证。**
   - `casper 1.498`（`Architecture: any all`）源码无 `loong64` 引用，live 启动脚本按
     `dpkg --print-architecture`/运行时探测工作；但重装/刷新 ISO 的 URL 与自测只覆盖
     部分架构（`amd64` 等），不是 loong64 可用性的证明。
   - `cloud-init 26.2-0ubuntu1~24.04.3`（`Architecture: all`）源码无 loong64 引用，
     但内部镜像表 `PRIMARY_ARCHES`/`PORTS_ARCHES` 同样缺 loong64 且
     `get_default_mirrors('loong64')` 会抛错；live server 的 `cloud.cfg`
     `package_mirrors` 只有 `i386/amd64`、`arm64/armel/armhf` 与
     `arches: [default] -> http://ports.ubuntu.com/ubuntu-ports`，loong64 会落到不含
     loong64 的 ports 镜像。需要自定义 mirror/seed 或打补丁。
   - `netplan.io 1.1.2-8ubuntu1~24.04.3`（`Architecture: linux-any`）源码无 loong64 引用；
     `Build-Depends` 的 `openvswitch-switch` 未排除 loong64（`<!nocheck>`，跳过测试可避开，
     完整构建需先有 `openvswitch-switch` loong64）。需要实际构建/运行验证。
6. **`debootstrap 1.0.134ubuntu2` 本身没有 loong64 专用 suite 脚本，可用 `--arch=loong64`，但默认镜像和检查有坑：**
   - `scripts/noble` 对非 `amd64/i386` 默认使用 `ports.ubuntu.com/ubuntu-ports`，
     必须显式 `--mirror` 指向项目本地仓库（并准备签名 keyring）。
   - Noble 的 `arch-test 0.21-1` 不含 `loong64` helper（Debian 0.22-1.1 才加入
     `/usr/libexec/arch-test/loong64`）。如果构建/目标系统安装了 Noble `arch-test`，
     第二阶段 `arch-test "$ARCH"` 会因不认识 `loong64` 返回 2（`I don't know how to
     detect arch`）；按 `debootstrap` 672-676 行的分支，这会走 `ARCHEXECUNKNOWN`
     （非硬失败），只有返回 1 才报 `ARCHNOTEXEC` 并失败。未安装 `/usr/bin/arch-test`
     时 debootstrap 跳过该检查。以上均需实测确认，并建议为 loong64 准备可用的
     arch-test（回移植 0.22+）。
   - `setup_merged_usr()` 中写的是 `loongarch64*`，而 dpkg 架构名是 `loong64`；
     该函数注释说明 debootstrap 自身不调用它（供 mmdebstrap 使用）；debootstrap 自身的
     `merge_usr()` 是通用循环，不受影响。若采用 mmdebstrap 需要验证/修补。
7. **启动链前置缺口（M0 已指出，本次复核）：** Noble `grub2 2.12-1ubuntu7.3` 打包没有
   `grub-efi-loong64`；Debian sid loong64 有 `grub-efi-loong64 2.14-5`（目标目录
   `/usr/lib/grub/loongarch64-efi/`，依赖 `grub-efi-loong64-bin`/`-unsigned`，没有
   `-signed`），`shim-signed` 也没有 loong64；Ubuntu Noble `systemd-boot` 架构列表不含 loong64
   （Debian systemd 263-1 有 `systemd-boot` loong64）。
8. **M4 最小可行建议（详见第 4 节）：** 先走 **自定义最小 live ISO + 本地仓库 + 面向 loong64 的最小安装器**
   （B2 方案，可结合 `casper`/`cloud-init`/`netplan.io`），把 Subiquity/Curtin 完整移植
   （A2）作为满足“Ubuntu Server 安装体验”的升级路径；不要依赖官方 Subiquity snap
   （A1，受 core22/snapd 无 loong64 阻塞）。M4 的硬前置是：可启动的 loong64
   内核/initramfs、`grub-efi-loong64` 打包、M3 签名仓库，以及真机/固件信息。

---

## 1. 审计范围、方法与环境

- 目标发行版基线：Ubuntu Noble 24.04（`noble`/`noble-updates`/`noble-security` 等；
  具体版本见第 2 节表和本地快照）。
- 审计方法：
  1. 复核 M0 的 Ubuntu Noble 源码索引快照（`manifests/ubuntu-noble-sources.csv.xz`），
     确认安装器相关源码包是否存在、版本、`Architecture` 字段；
  2. 下载并解包 Ubuntu 官方源码包与 Snap，对关键代码做静态阅读（检查架构白名单、
     默认镜像、GRUB/ESP、cloud-init、debootstrap 行为）；
  3. 查询 Snap Store API 的架构与修订信息、下载对应 Subiquity snap 并解包核对
     `meta/snap.yaml` 与内置 curtin/subiquity 源码；
  4. 下载 Debian sid loong64 索引/参考包做对照（只作参考，**不混用 Debian 二进制**）；
  5. 查阅官方文档/源码仓库 URL，全部记录在第 6 节。
- 本审计**没有**：制作 ISO、运行安装器、修改宿主 APT/系统配置、执行真机刷写。
- “已核实”仅表示源码/索引/包元数据静态检查结果；“待验证”表示必须在构建、QEMU 或
  真机上实测后才能下结论。

---

## 2. 审计对象与快照版本

> 访问/下载日期均为 2026-12-26（Asia/Shanghai）；本地证据目录为
> `/data/dsh/ubuntu-loongarch64/data/raw/work/installer/`（Git 忽略）。下载件校验值见
> `data/raw/work/installer/SHA256SUMS.txt`，清单见同目录 `README.md`。

| 组件 | 审计版本（来源 suite） | 类型/分发 | 本次关键结论 |
|---|---|---|---|
| `subiquity` | 24.04/stable rev 7424，版本 24.04.5 | Snap（core22，classic） | Store 无 loong64；Noble 源码索引无源码包 |
| `curtin` | 23.1.1（Subiquity snap 内置）；源码 commit `8c8ca80…` | 随 Subiquity snap 分发 | 架构表、默认镜像、`install_grub` 均有缺口 |
| `core22` / `core24` / `snapd`（snap） | Snap Store 当前 latest 等 | Snap | 均无 loong64 |
| `snapd`（deb 源码） | 2.78+ubuntu24.04（noble-updates） | 源码包 | 打包中无 loong64 支持；Debian sid main loong64 无 snapd 二进制 |
| `livecd-rootfs` | 24.04.102（noble-updates） | 源码包（Architecture: any） | 入口白名单无 loong64；默认 mirror 指向 ports |
| `live-build` | 3.0~a57-1ubuntu49.1（noble-updates） | 源码包（all） | 补丁仅加 arm64/riscv64；ISO 启动器仅 amd64/i386 |
| `ubuntu-cdimage` | Launchpad `02623b7`（2026-12-26 clone） | 构建/发布脚本 | `default-arches` 无 loong64 |
| `casper` | 1.498（noble） | 源码包（any all） | 无 loong64 引用；需构建/运行验证 |
| `cloud-init` | 26.2-0ubuntu1~24.04.3（noble-updates） | 源码包（all） | 无 loong64 引用；内部镜像表缺 loong64；live cloud.cfg 默认 ports |
| `netplan.io` | 1.1.2-8ubuntu1~24.04.3（noble-updates） | 源码包（linux-any） | 无 loong64 引用；Build-Depends 有 openvswitch（nocheck 可跳过） |
| `debootstrap` | 1.0.134ubuntu2（noble-updates） | 源码包（all） | 可用 `--arch=loong64`，默认 mirror/arch-test 有坑 |
| `arch-test` | 0.21-1（noble universe） | 二进制包（all） | 无 loong64 helper；Debian 0.22-1.1 有 |
| `grub2` | 2.12-1ubuntu7.3（noble-updates） | 源码包 | 无 `grub-efi-loong64` 平台包/打包 |
| `shim` / `shim-signed` | 15.8-0ubuntu1 / 1.58（noble） | 源码包 | `Architecture: amd64 arm64`，无 loong64 |
| Debian 参考 | sid main loong64 索引（2026-12-26） | 参考 | `grub-efi-loong64 2.14-5`、`systemd-boot 263-1`；无 snapd/casper/livecd-rootfs/subiquity/curtin |

### 2.1 源码索引复核要点

- Noble 源码快照中 `livecd-rootfs`（`any`）、`casper`（`any all`）、`debootstrap`（`all`）、
  `cloud-init`（`all`）、`netplan.io`（`linux-any`）、`live-build`（`all`）均存在；
  `subiquity`、`curtin`、`ubuntu-image`、`ubuntu-desktop-installer` 不存在。
- `ubiquity 24.04.5`（`any all`）存在，但它是旧版桌面安装器；Ubuntu Server Noble 的安装器是
  Subiquity snap（见第 3.1 节），不能把 `ubiquity` 当作 Server 安装器方案。
- 以上只说明源码索引情况，不代表这些源码包已为 loong64 构建。

---

## 3. 逐组件审计与证据

### 3.1 Subiquity / Curtin（snap 分发）

**分发与架构（已核实，2026-12-26）：**

- Snap Store API `https://api.snapcraft.io/v2/snaps/info/subiquity`（`Snap-Device-Series: 16`）
  返回 `snap-id = ba2aj8guta0zSRlT3QM5aJNAUXPlBtf9`；`24.04/stable` 的 amd64 修订为
  `7424`，版本 `24.04.5`。24.04 track 的 channel-map 架构集合：
  `amd64, arm64, ppc64el, riscv64, s390x`。全部 70 条 channel-map 记录（18.04–27.04、
  latest、edge/candidate/stable 等）均没有 `loong64`。
- 下载的 `subiquity_24.04.5_amd64.snap`：
  - `meta/snap.yaml`：`name: subiquity`、`version: 24.04.5`、`architectures: [amd64]`、
    `confinement: classic`；
  - 内置 Python 包 `curtin 23.1.1`（`curtin-23.1.1.dist-info`）、`probert 0.0.18`。
  - 源码 `snapcraft.yaml`：`base: core22`、`confinement: classic`；
    `curtin` part `source-commit: 8c8ca80d22572e068a89badbbd53d6590ab9f17d`；
    还声明了 `package-repositories: ppa: subiquity/core22`。
- `core22`/`core24` snap 的 latest 轨道均只有
  `amd64 arm64 armhf ppc64el riscv64 s390x`；`snapd` snap 只有
  `amd64 arm64 armhf i386 ppc64el riscv64 s390x`。没有任何一个为 loong64 提供基础运行时。
- Debian sid main loong64 二进制索引（参考）没有 `snapd`、`subiquity`、`curtin`、`casper`、
  `livecd-rootfs` 包；说明 snap 相关生态在 loong64 上也未成体系。

**Subiquity 自身代码检查（静态）：**

- `subiquity/server/controllers/source.py:32`：安装源目录固定为
  `/cdrom/casper/install-sources.yaml`；`models/source.py` 支持 `CatalogEntry`
  （`type` 可为 `cp`、`fsimage`、`fsimage-layered` 等；`curtin/commands/extract.py:192-204`
  根据 `cp://`、`fsimage`、`fsimage-layered` 选择 handler）。
  因此“自定义镜像 + 自定义 catalog/seed”在设计上是可配的；但**执行 Subiquity 的运行时**
  本身仍有下述架构/发包问题。
- 启动类型探测 `subiquity/models/filesystem.py:1557-1568`：存在 `/sys/firmware/efi`
  即返回 `Bootloader.UEFI`，否则 ppc64 → PREP、s390x → NONE、其他 → BIOS。
  LoongArch 目标通常是 UEFI，因此静态上会走 UEFI 分支（**待真机验证固件是否提供标准 EFI 环境**）。
- 安装源/网络镜像：`subiquity/models/mirror.py:100-121` 从 curtin 的
  `PRIMARY_ARCHES`/`PORTS_ARCHES` 构造默认候选；`mirror.py:267` 调用
  `curtin.distro.get_architecture()`（Debian 体系下取 `dpkg --print-architecture`，即
  `loong64`）；`mirror.py:374-430` 按 arch 过滤候选。`loong64` 不在两个 arch 表中，
  静态上只能撞到 `arches=None` 的国家镜像/默认候选，其 URI 仍指向
  `ports.ubuntu.com/ubuntu-ports`（无 loong64）。Subiquity 的 autoinstall 支持在
  `apt` 配置中显式给出 `primary`/`mirror-selection`（`load_autoinstall_data`），
  可绕过默认候选；但这是**配置级绕行**，不修复默认行为。
- 与 snap 强绑定：
  - `$SNAP` / `SUBIQUITY_ROOT` 路径被入口脚本和 `subiquitycore/i18n.py:23` 等使用；
  - `subiquity/server/server.py:226`、`subiquity/client/client.py:77` 硬编码
    `/run/snapd.socket`；
  - `subiquity/models/proxy.py:52` 操作 `snapd.service.d` drop-in；
  - `subiquity/server/controllers/install.py:443` 写入目标 `/var/lib/snapd/modeenv`；
  - `snaplist`/`refresh` 控制器依赖 snapd API。
  若不走 snap（把 Subiquity/Curtin 作为普通文件/包放进 live rootfs），需要处理
  Python 版本/依赖（snap 使用 Python 3.10，而 Noble 默认 Python 3.12）、`$SNAP` 路径、
  snapd 可选功能与 systemd/agetty 启动等；**未验证**能否以有限补丁稳定运行。

**Curtin 代码缺口（snap 内置 23.1.1 与源码 commit 一致，行号见本地证据）：**

1. `curtin/commands/apt_config.py:44-45`：
   ```python
   PRIMARY_ARCHES = ['amd64', 'i386']
   PORTS_ARCHES = ['s390x', 'arm64', 'armhf', 'powerpc', 'ppc64el', 'riscv64']
   ```
   `get_default_mirrors(arch)`（同文件 59-69）对不在表中的 arch 抛
   `ValueError("No default mirror known for arch %s" % arch)`；同文件 249 行
   `convert_sources_to_deb822()` 会调用 `get_default_mirrors()`（不传 arch 时使用当前
   `dpkg --print-architecture`）。因此 loong64 在 apt sources 转换/生成路径会遇到异常或
   错误默认镜像。
2. `curtin/commands/install_grub.py` 的 `get_grub_package_name()`（30-85 行）：
   UEFI 分支只支持 `amd64`、`arm64`、`i386`、`riscv64`；`loong64` 走到
   83 行 `raise ValueError('Unsupported UEFI arch %s for OS %s' ...)`。
   `curthooks.py:1999-2008` 的 `uses_grub(machine)` 只排除 `armv7*`、`s390x`、
   非 UEFI 的 `aarch64`，所以 `loongarch64` 返回真；`curthooks.py:2188` 在
   `setup_grub()` 中调用 `install_grub()`。静态路径会在安装目标系统时失败。
3. `curthooks.py:1312-1378` 的 `install_missing_packages()`：若 `util.is_uefi_bootable()`，
   会加入 `efibootmgr`、`grub-efi-<arch>`，并检查 `grub-efi-<arch>-signed` 与
   `shim-signed` 是否可用才加入。对 loong64 即需要 `grub-efi-loong64`；Noble 无此包，
   需要新增打包。即使补上 `grub-efi-loong64`，`install_grub.py` 的架构分支和
   `grub_target`（应为 `loongarch64-efi`，见 3.3 节）仍必须修改。
4. 以上为静态代码确认；**实际触发与修复后的运行结果待验证**（需要 loong64 rootfs/VM）。

**snapd（若坚持 snap 路线必须解决）：**

- Noble `snapd 2.78+ubuntu24.04` 源码的 `debian/` 与 `cmd/` 未发现 loong64 专门配置；
  仅 vendored Go x/sys 等存在 loong64 定义。`debian/control` 的 `snapd` 为
  `Architecture: any`，Build-Depends 含 `libseccomp-dev`（Noble 的 libseccomp 缺 loong64
  支持，见 M0/T3）。
- Snap Store 的 `snapd` snap 与 `core22`/`core24` 均无 loong64 修订；即使源码能编译，
  也没有官方 loong64 base snap 来运行 classic snap。
- **结论：** 依赖“官方 Subiquity snap + core22 + snapd”的方案（A1）在当前 Noble/loong64
  资产下不可行；要走 snap 必须自建 loong64 base、snapd、Subiquity snap 与分发渠道，
  工作量和风险都高。

### 3.2 livecd-rootfs / live-build / ubuntu-cdimage（镜像构建链）

**`livecd-rootfs 24.04.102`（本地 `sources/ex/livecd-rootfs/`）：**

- `live-build/auto/config:4-19` 的入口白名单只接受：
  `amd64`、`i386`、`arm64`、`armhf`、`ppc64el`、`riscv64`、`s390x` 及其已列出的
  `SUBARCH` 组合；没有 `loong64`。其他值直接输出
  `Unknown architecture target $ARCH:$SUBARCH` 并 `exit 1`。
- `live-build/auto/config:41-48`：若未设置 `MIRROR`，非 `amd64/i386` 默认使用
  `http://ports.ubuntu.com/ubuntu-ports/`；构建时需要显式覆盖为项目本地/镜像仓库
  （`MIRROR`、`SEEDMIRROR`、密钥等还要按脚本确认）。
- `ubuntu-server` 项目（`config:936` 起）的 `SUBPROJECT=live` 路径会把
  `IMAGEFORMAT=plain`（`config:387`），安装 `ubuntu-server-minimal`、`casper`（见
  `config:700`）、`cloud-init`、`linux-generic` 系列内核 metapackage 以及多层
  squashfs (`IMAGEFORMAT=plain` + `PASSES_TO_LAYERS=true`)。`03-kernel-metapkg.chroot_early`
  与 `04-kernel-bits.binary` 从 chroot 的 `/boot` 提取 `vmlinux`/`initrd`，需要系统提供
  `linux-generic`/`linux-image-generic` 等 loong64 包；目前 Noble 的 `linux` 源码不构建
  loong64（见 M0、T2）。
- `ubuntu-server/hooks/02-installer-bits.chroot:13` 仅在 `s390x` 上做串口 getty 调整；
  `05-netboot-tarball.binary:25-118` 的 netboot 分支只列 `s390x`/`amd64`/`arm64`；
  `03-kernel-metapkg.chroot_early:5-48` 的内核 flavour 映射也没有 loong64 专用分支。
- `casper` 作为 live 启动 initramfs 组件被 `config:700` 加入（`add_package ... casper`），
  `auto/build:421-422` 识别 `LB_INITRAMFS=casper` 并输出 `casper` 文件系统。
- **结论：** `livecd-rootfs` 需要至少新增 loong64 白名单/架构键、镜像与种子配置、内核
  metapackage/ flavour、bootloader/ISO 相关分支；不能原样用于 loong64。

**`live-build 3.0~a57-1ubuntu49.1`（本地 `sources/ex/live-build-3.0~a57/` 与 `sources/lbdeb/`）：**

- Ubuntu 补丁集只有 `ubuntu-arm64-support.patch`（arm64 内核 flavour 默认值）与
  `add-riscv64.patch`（riscv64 内核 flavour 默认值）涉及架构；没有 loong64 补丁。
- `scripts/build/lb_binary_syslinux:47` 与 `scripts/build/lb_binary_grub2:50` 均执行
  `Check_architectures amd64 i386`（ISO 启动器生成脚本仅支持 amd64/i386）；
  其他架构需要另行处理。
- **待验证：** Ubuntu Server live 的实际 ISO 组装是否还有 Scripts/Hook 依赖这些路径；
  若采用 live-build 直接出 ISO，必须改造或改用自研 ISO 组装脚本。

**`ubuntu-cdimage`（Launchpad 仓库，commit `02623b7`，2026-12-26 clone）：**

- `etc/default-arches:59-63` 的 `ubuntu-server-live` 架构行，`noble-` 为
  `amd64 arm64 arm64+largemem ppc64el s390x riscv64`（无 loong64）；
  `etc/default-arches:48-57` 的 `ubuntu-server daily-preinstalled noble` 也没有 loong64。
- `etc/livefs-launchpad:19` 将 `ubuntu-server-live` 映射到发布流水线；
  `etc/livefs-launchpad:16` 映射 `ubuntu-server` preinstalled。官方发布/QA/日构建不会
  自动产出 loong64 镜像。
- **结论：** 不能依赖官方 cdimage 流水线；M4 若自建镜像，需要自建构建脚本/发布路径，
  或在后续阶段给上述仓库提交补丁（并维护 fork）。

### 3.3 启动链（GRUB / shim / systemd-boot）

- Noble `grub2 2.12-1ubuntu7.3` 的 `debian/rules:72` `REAL_PACKAGES` 只有
  `grub-efi-ia32/amd64/ia64/arm/arm64/riscv64` 等，没有 `grub-efi-loong64`；
  `debian/control` 也没有对应 Package。GRUB 2.12 上游已含 loongarch64 EFI 代码（M0 已核）。
- Debian sid loong64 提供参考实现：
  - `grub-efi-loong64 2.14-5`（`Architecture: loong64`），依赖
    `grub-efi-loong64-bin`、`grub-efi-loong64-unsigned`、`grub2-common`、`ucf` 等；
  - `grub-efi-loong64-bin` 将模块安装到 `/usr/lib/grub/loongarch64-efi/`，说明
    GRUB target 名称是 `loongarch64-efi`（**不是** `loong64-efi`）；
  - Debian loong64 没有 `grub-efi-loong64-signed`，也没有 `shim-signed`。
- Noble `shim 15.8-0ubuntu1`、`shim-signed 1.58` 为 `Architecture: amd64 arm64`；
  M0 已确认 Debian loong64 也无 `shim-signed`。
- Noble `systemd 255.4-1ubuntu8.19` 的 `systemd-boot`/`systemd-boot-efi` 不含 loong64
  （M0 已核）；Debian `systemd 263-1` 有 loong64 `systemd-boot`/`systemd-boot-efi` 参考。
- **影响：** M4 至少要交付 `grub-efi-loong64`（或选定其他可用的 UEFI loader）并验证
  固件能直接加载未签名 EFI 文件；Secure Boot/shim 链当前无 loong64 资产，必须单独决策。

### 3.4 casper

- 版本 `1.498`（noble），源码包 `Architecture: any all`，无 loong64 引用。
- `casper/debian/control`：`casper` 为 `Architecture: any`，Build-Depends 含
  `libplymouth-dev`、`pkg-config` 等；运行 Depends 含 `initramfs-tools`、
  `busybox-initramfs`、`dmsetup`、`user-setup`、`sudo`、`uuid-runtime`、
  `localechooser-data | ubiquity`、`util-linux`、`lzma`、`udev`、`cifs-utils`、`finalrd`、
  `fdisk` 等。需要这些依赖的 loong64 构建。
- `casper/bin/casper-stop:62-72` 用 `archdetect` 识别子架构（仅特判 arm*/imx51）；其他
  未知子架构走默认提示/弹出流程；`scripts/casper` 用 `DPKG_ARCH` 判断桌面镜像/下载地址
  （386-402 行），只有 `amd64` 走 `releases.ubuntu.com`，其他走
  `cdimage.ubuntu.com` 且拼接 `$DPKG_ARCH`，loong64 没有对应官方镜像。
- `casper/debian/tests/run-image` 的 QEMU 架构分支只有 x86_64/ppc64le/aarch64；
  `debian/tests/boot` 只在 amd64/i386 运行；缺少 loong64 自测。
- **结论：** 未发现 casper 在 live 启动路径上对 loong64 的显式阻塞；但“重装/刷新 ISO”
  等外围功能需要适配；casper 的编译、initramfs 集成、casper-premount/bottom 脚本必须
  在 loong64 内核上实际验证。

### 3.5 cloud-init

- 版本 `26.2-0ubuntu1~24.04.3`（noble-updates），`Architecture: all`；源码无 loong64 引用。
- `cloudinit/config/cc_apt_configure.py:61-70`：
  `PRIMARY_ARCHES = ["amd64", "i386"]`、
  `PORTS_ARCHES = ["s390x", "arm64", "armhf", "powerpc", "ppc64el", "riscv64"]`；
  85-97 行 `get_default_mirrors(arch)` 对未知 arch 抛出
  `ValueError("No default mirror known for arch %s")`。
- 相同文件 936-1021 行还包含 apt mirror 解析；`get_default_mirrors` 在 280 行、957 行
  等处被调用。如果 cloud-init 以空 `apt` 配置走到默认镜像逻辑，loong64 会触发异常。
- live server 的 `cloud.cfg`（`livecd-rootfs/live-build/ubuntu-server/includes.chroot.../
  etc/cloud/cloud.cfg:92-116`）：
  - `arches: [i386, amd64]` → archive.ubuntu.com/security.ubuntu.com；
  - `arches: [arm64, armel, armhf]` → ports.ubuntu.com；
  - `arches: [default]` → ports.ubuntu.com/ubuntu-ports。
  因此 loong64 默认落到 `default` → ports（无 loong64）。`datasource` 默认会按
  Subiquity/NoCloud 配置，但 apt 源仍需自定义。
- **结论：** cloud-init 本身可构建，但默认 apt 镜像在 loong64 上不可用；必须在
  autoinstall/user-data 中显式提供本地仓库的 `apt.primary`/`security` 与 GPG key，
  或回移植 cloud-init 的 arch 表（并验证 `get_default_mirrors` 行为）。NoCloud 数据源
  与 Subiquity autoinstall 的交互需在 loong64 上验证。

### 3.6 netplan.io

- 版本 `1.1.2-8ubuntu1~24.04.3`（noble-updates），`Architecture: linux-any`；
  源码无 loong64 引用（`src/`、`python/` 均未命中 `loong`）。
- `debian/control` Build-Depends 中有
  `openvswitch-switch [ !armel !armhf !i386 !hppa !m68k !powerpc !sh4 !x32 ] <!nocheck>`：
  loong64 不在排除列表中，所以**正常（检查测试）构建**需要 `openvswitch-switch` loong64；
  使用 `nocheck` profile 可跳过该测试依赖（需构建验证）。其余依赖为 `libyaml-dev`、
  `libglib2.0-dev`、`uuid-dev`、`python3`、`libsystemd-dev`、`systemd-dev`、`meson`、
  `pandoc` 等。
- **结论：** 静态无架构阻塞；需实际构建 `netplan.io`/`libnetplan` 并在 loong64 上验证
  `netplan generate/apply` 与 `systemd-networkd`。

### 3.7 debootstrap / arch-test

- `debootstrap 1.0.134ubuntu2`（noble-updates），`Architecture: all`，无 `scripts/loong64`
  专用脚本（debootstrap 的架构处理主要在 `debootstrap`/`functions` 通用代码中）。
- `debootstrap/scripts/noble`（本地 `sources/ex/debootstrap/scripts/noble`）：
  - `case $ARCH in amd64|i386) ... archive.ubuntu.com ...; *) default_mirror
    http://ports.ubuntu.com/ubuntu-ports ;; esac`
  - keyring 默认 `/usr/share/keyrings/ubuntu-archive-keyring.gpg`。
  因此必须显式 `--mirror` 指向项目仓库，并准备仓库签名 key（或使用 `--keyring`）；
  不要对 `archive.ubuntu.com`/`ports.ubuntu.com` 直接运行 loong64 bootstrap。
- `debootstrap` 的宿主/目标架构来自 `dpkg --print-architecture` 或 `--arch=loong64`；
  `dpkg 1.22.6` 已支持 loong64（M0）。`--foreign` 交叉 bootstrap 需要 `qemu-user-static`
  与 binfmt（M0 已确认 Noble 有 `qemu-loongarch64-static`）。
- 第二阶段检查（`debootstrap` 662-667 行）：
  ```sh
  if [ -x /usr/bin/arch-test ] && am_doing_phase second_stage; then
      arch-test "$ARCH" ...
  elif arch-test --version >/dev/null 2>&1; then
      arch-test -c "$TARGET" "$ARCH" ...
  fi
  ```
  - Noble `arch-test 0.21-1` 的 helper 目录是 `/usr/lib/arch-test/`，内容无 `loong64`
    （只有 amd64/riscv64 等）；调用 `arch-test loong64` 会返回
    `I don't know how to detect arch 'loong64', sorry.` 并退出非零；
  - Debian `arch-test 0.22-1.1` 增加了 `/usr/libexec/arch-test/loong64`（目录也改为
    `/usr/libexec/arch-test`）；
  - 若目标/宿主装有 Noble `arch-test 0.21-1`，debootstrap 第二阶段调用
    `arch-test loong64` 返回 2，按 `debootstrap` 672-676 行的分支走 `ARCHEXECUNKNOWN`
    （输出无法验证目标架构，但不会硬失败）；只有返回 1 才会报 `ARCHNOTEXEC` 失败。
    若完全不装 `arch-test`（且命令不存在），则 `elif` 也不成立、检查被跳过。以上均为
    源码逻辑推断的**待验证**行为。建议 M1/M4 准备 loong64 可用的 arch-test（回移植
    0.22+ 或从源码构建，不能把 Debian 二进制混入最终仓库）。
- `functions` 的 `setup_merged_usr()`（1533 行起，`loongarch64*` 分支在 1568 行）使用 `loongarch64*` 匹配 `$ARCH`；
  而 `--arch`/dpkg 架构名是 `loong64`，两者不匹配。该函数注释明确“debootstrap 自身不使用，
  由 mmdebstrap 的 merged-usr hook 使用”；debootstrap 自身调用的 `merge_usr()` 是通用
  目录循环（`merge_usr()`，1489 行起），不依赖此分支。若选 `mmdebstrap` 需验证此 helper。
- **结论：** debootstrap 可以作为 M4 安装后端，但必须解决：自定义本地镜像与 keyring、
  arch-test 兼容、以及在 loong64 目标/交叉环境下的实测。

### 3.8 其他相关项

- `systemd-boot`：Noble `systemd 255.4` 不含 loong64；若选 systemd-boot 而不是 GRUB，
  需要回移植 UEFI/loong64 支持并打包（Debian systemd 263 可参考，但不能混用二进制）。
- `ubuntu-image`：不在 Noble 源码索引中；官方镜像生成/预装镜像流程不能假定可用。
- `lxd-installer`：`ubuntu-server:live` 会加入此包（`livecd-rootfs/live-build/auto/config:942`），
  需要在 M2/M4 的 loong64 仓库中构建或裁剪。

---

## 4. M4 最小可行安装方案选项比较

> 说明：下表的“工作量/风险”是基于本次静态审计的**定性判断**，不是工期或成功率承诺；
> 每个方案都依赖 M1/M2/M3 的内核、GRUB、基础包与仓库前置。

### 4.1 方案 A：复用 Subiquity/Curtin + 自定义镜像/seed

**A1 — 官方 snap 路线（Subiquity snap + core22 + snapd）**

- 需要：loong64 `core22` base snap、loong64 `snapd`、loong64 Subiquity snap（重新构建）、
  以及可在目标上分发/挂载它们的渠道；同时修补 curtin/Subiquity 的架构与 GRUB 代码。
- 现实：Snap Store 没有上述 loong64 修订；Noble 源码与打包没有 loong64 snapd 支持；
  `core22` base 也无 loong64。**当前不可行/极高风险**，不建议 M4 依赖。
- 体验：若完成则与官方 Ubuntu Server Subiquity 体验最接近（TUI + autoinstall）。

**A2 — 非 snap 化 Subiquity/Curtin（源码打包进 live rootfs/自定义镜像）**

- 思路：把 Subiquity 24.04.5 与 Curtin 23.1.1 从源码作为普通文件/loong64 包放入 live
  rootfs，提供自定义 `/cdrom/casper/install-sources.yaml`（可指向我们自己的
  `fsimage`/`fsimage-layered` 或 `cp://` 源），用 cloud-init/autoinstall 配置本地仓库。
- 必须工作：
  1. 让 Subiquity/Curtin 的 Python 依赖在 loong64 上可用（snap 用 Python 3.10；Noble
     默认 Python 3.12，需要移植/兼容或打包 Python 3.10）；
  2. 去掉/绕过 `$SNAP`/`/run/snapd.socket`/snapd seed 路径等假设，或实现最小兼容层；
  3. 修 `curtin/commands/apt_config.py` 架构表与默认镜像；
  4. 修 `curtin/commands/install_grub.py`，加入 `loong64` → `grub-efi-loong64`+
     `loongarch64-efi` 映射；
  5. 提供 `grub-efi-loong64`、`efibootmgr`、必要的 `shim` 决策（当前无 shim）；
  6. 提供 `/cdrom/casper/install-sources.yaml` 与本地仓库/seed；处理 Subiquity
     TUI/服务启动（agetty、subiquity-server）和 systemd 单元。
- 评价：**工作量中高、风险高**（snap 绑定 + Python 版本 + 多个未验证点）；若完成，
  体验接近官方 Server 安装器；适合作为“必须保留 Subiquity 体验”时的目标路径，不建议
  作为 M4 第一个可用版本。**待验证**：在去除 snap 后 Subiquity 的最小可运行子集、
  哪些 snapd 功能为必需、Python 版本兼容成本。

### 4.2 方案 B：改造/组合镜像构建链 + 自定义安装器

**B1 — 完整移植 livecd-rootfs + live-build + ubuntu-cdimage**

- 需要：给 livecd-rootfs 增加 loong64 白名单与镜像/种子配置；给 live-build 增加
  loong64 内核 flavour/ISO 启动支持（或证明 Ubuntu Server 路径不走这些脚本）；
  给 ubuntu-cdimage 增加 `default-arches` 与 server-live 配置；准备 loong64 的
  `cd-boot-images`/GRUB/ESP 资产；提供 `linux-generic` 等 metapackage。
- 评价：**工作量大、风险中高**，但最接近“官方 Ubuntu 镜像构建/发布流程”，适合作为
  M4 之后的长期 CI/发布路线。没有现成的 loong64 配置，不能直接运行。

**B2 — 自研最小 live ISO + 最小安装器（建议的 M4 最小可行）**

- 思路：
  1. 用 M1/M2 产出的 loong64 最小 rootfs（debootstrap + 本地仓库）组装 live rootfs，
     加入 `casper`、`initramfs-tools`、`busybox-initramfs`、`squashfs`/内核模块、
     `cloud-init`、`netplan.io`（按需裁剪）、安装器脚本/工具；
  2. 用内核 + `update-initramfs` 生成 casper initrd；将 rootfs 做成 squashfs；
  3. 用自研脚本（`grub-mkstandalone`/`grub-mkimage` + `mtools`/`dosfstools` +
     `xorriso`/`genisoimage` 等）制作 UEFI 可启动 ISO：ESP/GRUB EFI、GRUB 配置、
     内核/initrd、squashfs、可选 NoCloud/预置 YAML；
  4. live 启动后由安装器执行：分区（ESP + root，可选 LVM/RAID）、创建文件系统、挂载、
     用 `debootstrap` 或从本地 squashfs/仓库安装目标系统、配置 fstab/用户/SSH/网络/
     locale、安装 `grub-efi-loong64` 并生成 GRUB/initramfs、重启。
- 安装器形态：可先用“最小交互脚本/whiptail 菜单 + 预置 YAML 自动安装”实现；不追求
  Subiquity 的完整存储/网络向导。自动安装配置可参考 cloud-init NoCloud/Subiquity
  autoinstall 的 YAML 字段，但不需要 snap。
- 评价：**工作量相对低到中、风险可控**（自控组件，便于逐项调试和离线可复现）；
  **体验差异最大**：没有 Subiquity 图形/TUI 安装界面，存储/网络配置能力先做最小集合；
  后续可在 B2 的 live rootfs/镜像基础上逐步接入 A2（Subiquity）或迁移到 B1。
- 关键依赖：GRUB EFI loong64、可启动内核/initramfs、本地仓库与签名、真机固件验证。

### 4.3 方案 C：非 ISO 安装方式（用于 M1/M2 验证或兜底）

| 方式 | 描述 | 适用 | 局限 |
|---|---|---|---|
| C1 预装 rootfs/磁盘镜像 | `debootstrap`/rootfs 制成 ext4/img，写入目标盘，首次启动配置 | M1/M2 真机 bring-up、硬件验证 | 不是安装器；需要额外写盘和引导工具；用户需手工处理分区/启动 |
| C2 网络启动 / 直接 debootstrap | UEFI HTTP/网络启动（需 GRUB EFI），或从已有 Linux 直接 debootstrap 到磁盘 | 构建/QA、开发板、应急安装 | 依赖网络/已有系统；不满足“可安装 ISO”交付形态 |
| C3 复用 Debian 安装器 | 用 Debian installer/live 替代 | 不推荐 | 会引入 Debian 二进制/体验与版本偏差，违反项目“最终仓库由 Ubuntu Noble 源码构建”的约束 |

### 4.4 推荐路线

1. **M4 最小交付：B2 +（必要时）C1/C2 预研。** 先建立“可启动 + 可安装到磁盘 + 重启进入
   已安装系统”的闭环；安装器先覆盖最小功能，不承诺完整 Subiquity 体验。
2. **并行/后续：A2（Subiquity/Curtin 非 snap 化）**，在 B2 的内核/live rootfs 稳定后
   接入，以满足 Ubuntu Server 安装体验；A1（官方 snap）在当前 loong64 生态下不推荐。
3. **B1（livecd-rootfs/cdimage）** 等 M3 仓库与构建农场稳定后再做，或作为长期 CI
   路线；不要作为 M4 的首个阻塞点。
4. 若 `lead`/用户要求 M4 **必须**保留 Subiquity TUI/autoinstall 兼容，则需把 A2 的
   可行性验证前移并接受更大范围；当前审计不能承诺 A2 在 M4 前完成。

---

## 5. M4 前置任务、环境与验证要求

### 5.1 M4 前置任务清单

| 类别 | 前置项 | 当前状态/依赖 | 说明 |
|---|---|---|---|
| 内核/启动 | 6.8 loong64 内核配置、`linux-image`/`linux-generic` 等 metapackage、modules/firmware、initramfs-tools | 依赖 T2（kernel-boot-eng）与 M1 W5 | live/安装目标都需要；`livecd-rootfs` 路径会装 `linux-generic` |
| 启动链 | `grub-efi-loong64`、`grub-efi-loong64-bin` 打包（target `loongarch64-efi`）；UEFI 启动验证 | 当前 Noble 无包；Debian 2.14-5 可参考 | 最迟 M4 前；可能需要决定回移植 2.12 或引入 2.14 |
| Secure Boot | shim/签名链决策；未签名 GRUB 是否被固件接受 | 无 loong64 shim-signed | 需用户/lead 决策；见 5.4 |
| 基础软件 | systemd/apt/dpkg/netplan.io/cloud-init/openssh/内核模块等 M2 基础包 | M1/M2 | M4 安装器运行于 live rootfs，目标系统也要用 |
| live 组件 | `casper`、`initramfs-tools`、`busybox-initramfs`、`plymouth`、`squashfs-tools` 等 loong64 构建 | 需构建验证 | casper 静态无阻塞，但依赖链要齐全 |
| 安装后端 | `debootstrap`（或 `mmdebstrap`）在 loong64 目标/交叉环境的验证；自定义仓库与 keyring；arch-test 处理 | 部分依赖 M1/T4/T3 | 见 3.7；不要直接用 archive/ports 默认镜像 |
| 仓库/签名 | M3 本地/生产仓库、GPG key、Release/InRelease、apt 源配置 | M3（尚未建） | 安装器、cloud-init/seed、目标系统 apt 都要指向它 |
| 镜像组装 | 自研 ISO 组装脚本（B2）或 livecd-rootfs 改造（B1）；`xorriso`/`mtools`/`dosfstools` 等工具 | M4 新增 | 不制作 ISO 的本阶段只写方案；工具安装需 lead 批准 |
| 安装器逻辑 | 分区/ESP/文件系统、用户/SSH、网络（netplan）、GRUB 安装与 NVRAM、离线/重启恢复 | M4 新增 | B2 最小集合；A2 另加 Subiquity 适配 |
| 测试 | QEMU LoongArch 启动/安装冒烟；真机安装/重启/外设矩阵 | 硬件未提供 | 见 5.2/5.3；QEMU 不能替代真机 |

### 5.2 需要的构建/测试环境

- **amd64 构建宿主（现有工作目录宿主）**：Ubuntu Noble amd64；M1 交叉工具链
  （`gcc-13-loongarch64-linux-gnu`、`libc6-dev-loong64-cross`、`binutils-loongarch64-linux-gnu` 等）
  与 `qemu-user-static`；`debootstrap`/`mmdebstrap`；`squashfs-tools`；`xorriso`（源码包
  `libisoburn`）或 `genisoimage`；`mtools`；`dosfstools`；`gdisk`/`parted`；`cpio`；
  `gpg`/仓库工具（reprepro/aptly，M3 决定）。
  > 这些宿主工具安装/升级需 `lead` 批准；本审计未安装任何包。
- **loong64 构建/测试节点**：真机或可运行 loong64 用户空间的构建节点；用于原生构建
  `casper`/`cloud-init`/`netplan.io`/`grub` 等并运行安装器逻辑。
- **QEMU 系统环境**：`qemu-system-loongarch64`/`qemu-system-misc` 可用于内核/rootfs/
  ISO 冒烟；LoongArch `virt` 机器是否有可用的 UEFI 固件、能否模拟目标 UEFI+GRUB 流程
  **待验证**。不能用 QEMU 结果代替真机兼容性结论（见 `hardware-requirements.md`）。
- **真实龙芯服务器**：当前安装 openEuler，SSH/虚拟化接入方式待用户确认（ADR 0005）；
  需要 CPU/步进、主板/固件、磁盘/RAID/NVMe、网卡、BMC、固件版本等。安装前按 Debian wiki
  建议确认并（在获授权后）更新主板 EFI 固件；本审计不执行固件刷写。
- **离线/在线仓库**：需要可访问的本地 HTTP 仓库或 ISO 内置仓库，以及对应的 GPG 公钥/
  keyring；部署前验证 `apt update` 与签名校验。

### 5.3 真机必须验证的项目（全部为“待真机验证”）

| # | 验证项 | 通过标准 |
|---|---|---|
| 1 | 固件/UEFI 启动介质 | 从 ISO/USB/虚拟媒体启动；记录固件版本与 Secure Boot 状态 |
| 2 | GRUB EFI 加载 | 固件加载 `grub-efi-loong64`（未签名）；能读 ISO/ESP 中的 kernel/initrd；NVRAM 条目行为符合预期 |
| 3 | live 启动 | casper overlay/导出根文件系统启动成功；serial/console 可交互；无缺驱动/固件错误 |
| 4 | 安装器分区与写盘 | 创建 ESP + root（及选定 LVM/RAID）；目标盘写入成功；无分区表/对齐错误 |
| 5 | 包安装 | 从本地仓库安装目标系统包；GPG 校验通过；依赖解析成功；离线/在线场景分别验证 |
| 6 | 引导安装与重启 | 在目标盘安装 GRUB 并生成 initramfs/GRUB 配置；移除 ISO 后从磁盘重启进入系统 |
| 7 | 网络 | 板载/PCIe 网卡识别，netplan/cloud-init 配置生效，DHCP/静态地址、SSH、DNS/NTP 可用 |
| 8 | 存储/RAID/HBA | SATA/SAS/NVMe/RAID/HBA 读写、重启后持久化；initramfs 包含所需驱动/固件 |
| 9 | 包管理与升级 | `apt update`/`install`/`upgrade`/`remove` 正常；签名与回滚流程可用 |
| 10 | 故障恢复 | 断电/强制重启/安装中断后可恢复或重装；文件系统检查正常；日志可收集 |
| 11 | 稳定性/压力 | 按 `hardware-requirements.md` 做并发/磁盘/网络压力与 24–72h 观察；记录错误/ECC/RAS 限制 |
| 12 | Secure Boot | 若启用 Secure Boot，记录是否拒绝未签名 GRUB；该结果反馈 5.4 决策 |
| 13 | BMC/串口 | BMC 虚拟介质/远程控制台、串口重定向（如使用）可用 |

> QEMU 通过只作为前置门槛；没有真机实测不能把兼容性标为通过。

### 5.4 待验证 / 待决策清单（明确区分）

**待验证（技术问题，需构建/实验后确认）：**

- [ ] A2（非 snap 的 Subiquity/Curtin）能否在 loong64 上以最小补丁运行；Python 3.10/3.12
      依赖如何解决；snapd 相关功能是否可裁剪。
- [ ] `curtin` 修复后 `install_grub` 是否能以 `grub-efi-loong64` + `loongarch64-efi`
      完成 UEFI 安装并正确更新 NVRAM。
- [ ] `debootstrap 1.0.134ubuntu2` 在 loong64 原生/交叉环境 + 本地仓库 + `arch-test`
      安装/未安装两种情况下的行为。
- [ ] `casper`/`initramfs-tools`/`cloud-init`/`netplan.io` 的 loong64 构建与 live 运行；
      `cloud-init` 在 loong64 上自定义 apt mirror/NoCloud 的行为。
- [ ] `livecd-rootfs` 的 `ubuntu-server:live` 路径在 loong64 上的最小改动范围
      （或确认 B2 完全绕开它）；`linux-generic` 等 metapackage 命名/生成方式。
- [ ] QEMU LoongArch 系统模拟是否具备可用 UEFI 固件以复现 GRUB/ESP 流程。
- [ ] 目标固件是否接受未签名 GRUB EFI；是否支持从 ISO/虚拟媒体启动。
- [ ] 目标机器上的内核驱动/initramfs/外设矩阵（见 5.3）。

**待决策（`lead`/用户）：**

- [ ] **安装器体验**：M4 是否接受 B2（最小自定义安装器/自动安装）先交付，将 Subiquity
      TUI/autoinstall 兼容（A2）后移？还是 M4 必须保留 Subiquity 体验（需扩大 A2 范围）？
- [ ] **Secure Boot**：是否为硬性要求？当前无 loong64 `shim-signed`/签名 GRUB；若要求
      Secure Boot，需要签名链/密钥/固件策略，风险与工作量显著增加。
- [ ] **启动器选择**：GRUB EFI（`grub-efi-loong64`）还是 systemd-boot？是否接受
      未签名 GRUB；是否要求 2.12 回移植还是允许引入 2.14 打包基线。
- [ ] **安装器形态**：交互式最小菜单、完全自动安装（YAML/内核参数/NoCloud），或两者都要；
      需要支持的存储布局（GPT/ESP、LVM、软 RAID、加密）、网络配置（DHCP/静态）与
      用户/SSH 策略。
- [ ] **snap 路线是否投入**：是否为 snapd/core22/Subiquity snap 的 loong64 移植投入资源，
      或明确放弃 snap 依赖。
- [ ] **仓库与发布**：M4 使用 M3 何种仓库/签名方案；是否要求 ISO 离线包含全部包；
      是否需要兼容 `ubuntu-cdimage`/livecd-rootfs 的最终流水线（B1）及其时间点。
- [ ] **构建环境授权**：是否批准在 amd64 宿主安装 M4 所需打包/ISO 工具（`xorriso`、
      `mtools`、`dosfstools`、`squashfs-tools`、`debootstrap`/`mmdebstrap` 等）。
- [ ] **硬件信息与固件**：提供目标龙芯服务器信息、是否已有/可有第二台测试机、是否允许
      在获授权后更新主板 UEFI 固件。
- [ ] **目标硬件范围**：优先支持 3C6000/3A6000（LA664）还是先 3C5000/3A5000（LA464）；
      ECC/RAS 等 6.8 缺失特性是否属于 M4 验收范围。

---

## 6. 来源、版本与访问日期

> 访问/下载日期：**2026-12-26（Asia/Shanghai）**。本表同时列出本地证据位置；
> 原始下载件位于 `data/raw/work/installer/`，校验值见 `SHA256SUMS.txt`。
> 所有结论以当时快照为准；后续版本变化需重新核对。

| 来源 URL | 内容/适用版本 | 用途/本地位置 |
|---|---|---|
| https://api.snapcraft.io/v2/snaps/info/subiquity （Header `Snap-Device-Series: 16`） | Subiquity Snap Store 元数据；24.04/stable rev 7424 = 24.04.5 | `subiquity-snap-info.json`；架构集合核实 |
| https://snapcraft.io/subiquity | Subiquity snap 页面 | 分发方式参考 |
| https://api.snapcraft.io/api/v1/snaps/download/ba2aj8guta0zSRlT3QM5aJNAUXPlBtf9_7424.snap | Subiquity 24.04.5 amd64 snap | `subiquity_24.04.5_amd64.snap`；解包于 `subiquity-snap-24.04.5/` |
| https://github.com/canonical/subiquity/releases/tag/24.04.5 （下载：https://codeload.github.com/canonical/subiquity/tar.gz/refs/tags/24.04.5） | Subiquity 24.04.5 源码 | `subiquity-24.04.5.tar.gz`；`ex/subiquity-24.04.5/` |
| https://github.com/canonical/curtin/tree/8c8ca80d22572e068a89badbbd53d6590ab9f17d （下载：https://codeload.github.com/canonical/curtin/tar.gz/8c8ca80d22572e068a89badbbd53d6590ab9f17d） | Curtin 源码（Subiquity snapcraft 固定 commit） | `curtin-8c8ca80.tar.gz`；`ex/curtin/` |
| https://api.snapcraft.io/v2/snaps/info/core22 | core22 snap 元数据（latest：amd64 arm64 armhf ppc64el riscv64 s390x） | `core22-snap-info.json` |
| https://api.snapcraft.io/v2/snaps/info/core24 | core24 snap 元数据（无 loong64） | `core24-snap-info.json` |
| https://api.snapcraft.io/v2/snaps/info/snapd | snapd snap 元数据（无 loong64） | `snapd-snap-info.json` |
| http://archive.ubuntu.com/ubuntu/pool/main/l/livecd-rootfs/livecd-rootfs_24.04.102.tar.xz | Ubuntu Noble updates `livecd-rootfs 24.04.102` | `sources/livecd-rootfs_24.04.102.tar.xz`；`ex/livecd-rootfs/` |
| http://archive.ubuntu.com/ubuntu/pool/main/l/live-build/ | Noble updates `live-build 3.0~a57-1ubuntu49.1`（orig + debian 补丁） | `sources/live-build_*`；`ex/live-build-3.0~a57/`；`sources/lbdeb/` |
| https://git.launchpad.net/ubuntu-cdimage | ubuntu-cdimage 仓库，clone commit `02623b7`（2026-12-26） | `ubuntu-cdimage/` |
| http://archive.ubuntu.com/ubuntu/pool/main/c/casper/casper_1.498.tar.xz | Noble `casper 1.498` | 已由 M0 解包于 `data/processed/sources/ubuntu/casper_1.498/` |
| http://archive.ubuntu.com/ubuntu/pool/main/d/debootstrap/ | Noble updates `debootstrap 1.0.134ubuntu2` | `sources/debootstrap_1.0.134ubuntu2.tar.gz`；`ex/debootstrap/` |
| https://sources.debian.org/data/main/d/debootstrap/1.0.145/functions | Debian `debootstrap 1.0.145` 对照（仍含 `loongarch64*` 分支） | `debootstrap-1.0.145-functions` |
| http://archive.ubuntu.com/ubuntu/pool/universe/a/arch-test/arch-test_0.21-1_all.deb | Noble `arch-test 0.21-1`（无 loong64 helper） | `arch-test_0.21-1_all.deb`；`arch-test-021/` |
| http://deb.debian.org/debian/pool/main/a/arch-test/arch-test_0.22-1.1_all.deb | Debian `arch-test 0.22-1.1`（有 `/usr/libexec/arch-test/loong64`） | `arch-test-debian.deb`；`arch-test-022/` |
| http://archive.ubuntu.com/ubuntu/pool/main/c/cloud-init/ | Noble updates `cloud-init 26.2-0ubuntu1~24.04.3` | `sources/cloud-init_*`；`ex2/cloud-init-26.2/` |
| http://archive.ubuntu.com/ubuntu/pool/main/n/netplan.io/ | Noble updates `netplan.io 1.1.2-8ubuntu1~24.04.3` | `sources/netplan.io_*`；`ex2/netplan-1.1.2/` |
| http://archive.ubuntu.com/ubuntu/pool/main/s/snapd/snapd_2.78+ubuntu24.04.tar.xz | Noble updates `snapd 2.78+ubuntu24.04` | `sources/snapd_2.78+ubuntu24.04.tar.xz`；`ex3/snapd-2.78+ubuntu24.04/` |
| http://deb.debian.org/debian/dists/sid/main/binary-loong64/Packages.xz | Debian sid loong64 二进制索引（2026-12-26 快照） | `data/raw/debian/sid_main_loong64_Packages.xz`（M0） |
| http://deb.debian.org/debian/pool/main/g/grub2/grub-efi-loong64_2.14-5_loong64.deb | Debian `grub-efi-loong64 2.14-5` 参考（不混入最终仓库） | `grub-efi-loong64_2.14-5_loong64.deb` |
| http://deb.debian.org/debian/pool/main/g/grub2/grub-efi-loong64-bin_2.14-5_loong64.deb | Debian 参考：模块目录 `/usr/lib/grub/loongarch64-efi/` | `grub-efi-loong64-bin.deb` |
| http://archive.ubuntu.com/ubuntu/dists/noble/Release （及 `noble-updates`/`noble-security` 等） | Noble Release：Architectures 无 loong64 | 见 M0 `docs/m0-progress.md` 与 `manifests/ubuntu-noble-sources.csv.xz` |
| https://bugs.launchpad.net/ubuntu/+source/edk2/+bug/2146540 | Ubuntu 不为 loongarch64 提供包/镜像的引用（M0 记录） | 背景依据 |
| https://wiki.debian.org/Ports/loong64 及 https://wiki.debian.org/LoongArch | Debian loong64 硬件/固件提示（更新 EFI 固件） | 背景参考 |
| https://github.com/loongson/Firmware | Loongson 固件仓库 | 硬件固件验证参考 |

### 6.1 关键静态证据定位（本地路径）

- Subiquity snap 内容：`data/raw/work/installer/subiquity-snap-24.04.5/`
  - `meta/snap.yaml`（base/arch/confinement）、`lib/python3.10/site-packages/curtin/commands/{apt_config.py,install_grub.py,curthooks.py}`
  - 源目录：`data/raw/work/installer/ex/subiquity-24.04.5/subiquity/`（`models/mirror.py`、`models/source.py`、`server/controllers/source.py`、`models/filesystem.py` 等）
- livecd-rootfs：`data/raw/work/installer/sources/ex/livecd-rootfs/live-build/auto/config`
  （4-19 白名单；41-48 默认 mirror；936 起 `ubuntu-server`；986-1028 内核 flavour）
- livecd-rootfs ubuntu-server hooks：`.../live-build/ubuntu-server/hooks/{02-installer-bits.chroot,03-kernel-metapkg.chroot_early,04-kernel-bits.binary,05-netboot-tarball.binary}`；
  `.../includes.chroot.../etc/cloud/cloud.cfg`
- live-build：`data/raw/work/installer/sources/ex/live-build-3.0~a57/scripts/build/lb_binary_{syslinux,grub2}`；
  `data/raw/work/installer/sources/lbdeb/debian/patches/{add-riscv64.patch,ubuntu-arm64-support.patch}`
- ubuntu-cdimage：`data/raw/work/installer/ubuntu-cdimage/etc/default-arches`、
  `etc/livefs-launchpad`、`etc/crontab`
- debootstrap：`data/raw/work/installer/sources/ex/debootstrap/{scripts/noble,functions,debootstrap}`
- cloud-init：`data/raw/work/installer/sources/ex2/cloud-init-26.2/cloudinit/config/cc_apt_configure.py`
- netplan：`data/raw/work/installer/sources/ex2/netplan-1.1.2/debian/control`
- snapd：`data/raw/work/installer/sources/ex3/snapd-2.78+ubuntu24.04/`
- GRUB 参考：`grub-efi-loong64_2.14-5_loong64.deb`、`grub-efi-loong64-bin.deb`
- 所有校验值：`data/raw/work/installer/SHA256SUMS.txt`

---

## 7. 本次审计的边界与交接建议

- 本次未修改任何宿主包、未制作 ISO、未执行真机操作；仅下载源码/包元数据到
  `data/raw/work/installer/` 并写入本文件。
- **交接给 `lead` 的优先决策：** 见 5.4 的“待决策”，尤其是安装器体验（B2 vs A2）、
  Secure Boot 要求、GRUB/systemd-boot 选择、是否保留 snap 依赖、构建工具授权。
- **建议下一步（由 `lead` 分派）：**
  1. 等 M1 内核/启动链与 M2 基础包就绪后，先用 `debootstrap` + 本地仓库做 C1/C2
     真机/挂载验证，确认 `arch-test`、GRUB EFI、initramfs 行为；
  2. 启动 B2 的最小 ISO 组装与安装脚本原型（在 M4 批准范围内），同步收集真机反馈；
  3. 如果要求 Subiquity 体验，另立 A2 原型的可行性验证（先做“去 snap 后最小 TUI/自动安装”
     分析），不要直接依赖官方 snap。
