# M0 可行性审计执行记录与交接说明

> 更新时间：2026-12-26（Asia/Shanghai）
> 工作目录：`/data/dsh/ubuntu-loongarch64`
> 本文档用于：上下文不足时，新会话读完本文件即可继续完成 M0，不必重新抓取全部数据。
> 状态：**M0 数据、分析、正式文档均已生成并提交（commit 见 `git log --oneline -1`）；等待人工确认后进入 M1。**

---

## 1. 任务与约束

用户要求：阅读项目简报（附件 `ubuntu-noble-loong64-project-brief.md`），执行 **M0 可行性审计**，不做 ISO、不安装/替换/升级宿主系统。

M0 简报要求的交付：

- Ubuntu Noble 源码包清单和版本快照
- Noble 软件包架构声明统计
- Debian loong64 已构建包与 Ubuntu Noble 源码包映射
- 核心包依赖图
- 关键包移植难点分析
- 目标龙芯硬件兼容性清单
- Bootstrap 最小软件包集合
- 项目风险和资源估算
- 最终文档：`README.md`、`docs/feasibility-report.md`、`docs/bootstrap-design.md`、`docs/package-compatibility.md`、`docs/hardware-requirements.md`
- 第一批核心源码包清单、Bootstrap 依赖图、M1 实施计划
- Git 仓库，完成后提交并等待人工确认

简报原文路径（只读附件）：
`/root/.dsh/attachments/v1/files/fa/faead076aa3f51169d99266fe76bd02bf8a3aacf2a16924df5368afad3146d5c/ubuntu-noble-loong64-project-brief.md`

---

## 2. 宿主环境与仓库状态

- 宿主：Ubuntu 24.04.3 LTS，x86_64，内核 6.8.0-124-generic。
- 工作目录：`/data/dsh/ubuntu-loongarch64`，已 `git init`（分支 main），但**尚未提交任何 commit**。
- Git 用户配置已尝试设置：`M0 Audit Bot <audit@localhost>`（未验证是否生效）。
- 网络：可直连 archive.ubuntu.com、deb.debian.org、snapshot.debian.org、GitHub、Launchpad、wiki.debian.org。用户提供了一个代理 `http://192.0.2.9:7890`（测试时未确认可用，但直连已足够）。
- 宿主是 Ubuntu Noble，已安装 `git curl wget python3 apt apt-cache dpkg gcc jq sqlite3`；`python3-yaml` 可用（PyYAML 6.0.1）；**未安装 graphviz**，所以依赖图用 DOT + Mermaid 文本交付，没有渲染 PNG。
- 未对宿主执行 apt 安装/升级/删除；只做了只读的 `apt-cache policy` 查询。
- 已确认 `apt-cache policy` 中 Noble updates 提供交叉工具链：
  - `gcc-13-loongarch64-linux-gnu 13.3.0-6ubuntu2~24.04cross1`
  - `libc6-dev-loong64-cross 2.39-0ubuntu8.2cross1`
  - `qemu-user-static 1:8.2.2+ds-0ubuntu1.20`

---

## 3. 已执行步骤（按时间顺序）

### 3.1 初始化仓库

```bash
cd /data/dsh/ubuntu-loongarch64
git init -q -b main
git config user.name "M0 Audit Bot"
git config user.email "audit@localhost"
mkdir -p docs/decisions manifests data/raw data/processed scripts reports
```

`.gitignore` 当前内容：

```
data/raw/*
!data/raw/.gitkeep
__pycache__/
*.pyc
```

> 待办：把 `data/processed/` 也加入 `.gitignore`（目前 processed 约 85MB，不应提交）。

### 3.2 下载 Ubuntu 索引

下载了 noble、noble-updates、noble-security、noble-backports、noble-proposed 的 main/restricted/universe/multiverse 的 `Sources.gz` 到 `data/raw/ubuntu/`；同时下载：

- `noble_Release`、`noble_ports_Release` 及各 suite 的 Release 文件
- Noble amd64 的 `Packages.xz`：main、restricted、universe、multiverse（release）
- noble-updates amd64 的 main、universe `Packages.xz`
- 部分源码包（见 3.6）

关键 Release 字段（访问日期 2026-12-26）：

- `noble` Release：`Architectures: amd64 arm64 armhf i386 ppc64el riscv64 s390x`，`Date: Thu, 25 Apr 2024 15:10:33 UTC`，无 `loong64`。
- `noble-updates` / `noble-security` / `noble-backports` / `noble-proposed` 的 `Architectures` 同样为上述 7 个架构，无 `loong64`。
- `ports.ubuntu.com/ubuntu-ports/dists/noble/Release` 同样没有 `loong64`。

### 3.3 下载 Debian loong64 索引

- 探测 `deb.debian.org/debian-ports/dists/sid/Release`：`Architectures: all alpha hppa hurd-amd64 hurd-i386 m68k powerpc ppc64 sh4 sparc64 x32`，**debian-ports 已不再列 loong64**。
- 探测 `deb.debian.org/debian/dists/sid/Release`：`Architectures: all amd64 arm64 armhf i386 loong64 ppc64el riscv64 s390x`，**loong64 已在 Debian sid 主仓库**。
- 探测 `deb.debian.org/debian/dists/trixie/Release`：`Architectures: all amd64 arm64 armel armhf i386 ppc64el riscv64 s390x`，**trixie 13.8 没有 loong64**。
- 下载 Debian sid main/contrib/non-free/non-free-firmware 的 `binary-loong64/Packages.xz` 到 `data/raw/debian/`。
- 下载 Debian sid main `Sources.xz` 到 `data/raw/debian/sid_main_Sources.xz`。

### 3.4 解析 Ubuntu 索引并统计架构声明

编写并运行：

- `scripts/lib_control.py`：Debian control 索引解析、架构字段/构建依赖/profile 求值、Debian 版本比较。
- `scripts/analyze_ubuntu_sources.py`
- 输出：
  - `manifests/ubuntu-noble-sources.csv.xz`（526K）
  - `manifests/architecture-stats.csv`
  - `reports/architecture-stats.md`
  - `reports/snapshot-summary.md`

运行命令：

```bash
cd /data/dsh/ubuntu-loongarch64
python3 scripts/analyze_ubuntu_sources.py
```

**重要修正**：最初把 `Architecture` 字段里的 `all` 当作通配符，导致 `all amd64 arm64 ...` 被误判为可构建 loong64（例如 `linux` 被误判）。已修正为：

- 只有字段恰好是 `all` 时，表示架构无关源码包，可按任意架构构建；
- 组合字段如 `all amd64 arm64 ...` 中的 `all` 只描述架构无关二进制，不赋予未列架构构建资格；
- `any`、`linux-any`、`any-*` 才视为通配。

修正后 `linux` 被正确判为 `explicit_excludes_loong64`。

### 3.5 生成 Debian loong64 → Ubuntu Noble 映射

编写并运行：

- `scripts/map_debian.py`
- 输出：
  - `manifests/debian-loong64-to-ubuntu-noble.csv.xz`（608K）
  - `reports/debian-mapping.md`

运行命令：

```bash
python3 scripts/map_debian.py
```

### 3.6 下载并对比关键源码包补丁

Ubuntu 侧从 `archive.ubuntu.com/ubuntu/pool/...` 下载；Debian 侧从 `snapshot.debian.org` 下载**与 Ubuntu Noble 基线同版本**的 Debian 源码包，以便公平比较。

Ubuntu（提取到 `data/processed/sources/ubuntu/`）：

- `binutils_2.42-4ubuntu2.debian.tar.xz`
- `gcc-13_13.2.0-23ubuntu4.debian.tar.xz`
- `glibc_2.39-0ubuntu8.debian.tar.xz`
- `dpkg_1.22.6ubuntu6.tar.xz`（native 包，debian/ 在源码 tar 内）
- `apt_2.7.14build2.tar.xz`（同上）
- `systemd_255.4-1ubuntu8.debian.tar.xz`
- `libseccomp_2.5.5-1ubuntu3.debian.tar.xz`
- `grub2_2.12-1ubuntu7.debian.tar.xz` + `grub2_2.12.orig.tar.xz`
- `linux_6.8.0-31.31.diff.gz`（补丁文本，不是 tar）
- 更新版：`systemd_255.4-1ubuntu8.19.debian.tar.xz`、`libseccomp_2.5.5-1ubuntu3.1.debian.tar.xz`、`grub2_2.12-1ubuntu7.3.debian.tar.xz`、`linux_6.8.0-163.163.diff.gz`
- `casper_1.498.tar.xz`、`livecd-rootfs_24.04.69.tar.xz`

Debian（提取到 `data/processed/sources/debian/`）：

- `binutils_2.42-4.debian.tar.xz`
- `gcc-13_13.2.0-23.debian.tar.xz`
- `glibc_2.39-1.debian.tar.xz`
- `dpkg_1.22.6.tar.xz`
- `apt_2.7.14.tar.xz`
- `systemd_255.4-1.debian.tar.xz`
- 另下载 `systemd_257.2-2.debian.tar.xz`、`libseccomp_2.5.5-2.debian.tar.xz` 用于查看 Debian 后续 LoongArch 修复。

### 3.7 核心包状态与依赖图

编写并运行：

- `scripts/analyze_core.py`
- 输入：`manifests/core-package-list.yaml`（手工整理 50 个核心源码包）
- 输出：
  - `manifests/package-status.csv`
  - `manifests/minimal-rootfs-packages.csv`（由宿主 main amd64 Packages 的 Essential + Priority required 生成，73 二进制 / 50 源码）
  - `reports/core-build-deps.csv`
  - `reports/core-build-deps.dot`
  - `reports/core-build-deps.mmd`
  - `reports/dependency-analysis.md`

运行命令：

```bash
python3 scripts/analyze_core.py
```

> 说明：`scripts/analyze_core.py` 计算“核心包之间的直接构建依赖”时启用 build profiles `stage1 nocheck nodoc`；递归闭包统计使用同样 profiles。闭包结果 3,267 个源码包、5 个 SCC、最大 SCC 3,087 个包，**不能当构建顺序**，原因见第 5 节。

### 3.8 手工生成的清单

- `manifests/bootstrap-package-set.yaml`
- `manifests/build-priorities.yaml`

这两个文件已通过 PyYAML 解析验证。

---

## 4. 已生成文件清单

```
/data/dsh/ubuntu-loongarch64/
├── .gitignore
├── scripts/
│   ├── lib_control.py
│   ├── analyze_ubuntu_sources.py
│   ├── map_debian.py
│   ├── analyze_core.py
│   └── explore_deps.py          # 临时探索脚本，可删除
├── manifests/
│   ├── ubuntu-noble-sources.csv.xz
│   ├── architecture-stats.csv
│   ├── debian-loong64-to-ubuntu-noble.csv.xz
│   ├── core-package-list.yaml
│   ├── package-status.csv
│   ├── minimal-rootfs-packages.csv
│   ├── bootstrap-package-set.yaml
│   └── build-priorities.yaml
├── reports/
│   ├── architecture-stats.md
│   ├── snapshot-summary.md
│   ├── debian-mapping.md
│   ├── dependency-analysis.md
│   ├── core-build-deps.csv
│   ├── core-build-deps.dot
│   ├── core-build-deps.mmd
│   ├── _explore_deps.txt        # 临时文件，可删除
│   └── _closure.txt             # 临时文件，可删除
└── docs/
    └── m0-progress.md           # 本文档
```

原始数据：`data/raw/` 约 202MB；提取的源码树：`data/processed/` 约 85MB。两者不应提交。

---

## 5. 关键结论与数字（可直接写入正式报告）

### 5.1 Ubuntu Noble 官方架构状态

- Ubuntu Noble 官方 Release 的 `Architectures` 只有：`amd64 arm64 armhf i386 ppc64el riscv64 s390x`，**没有 loong64**。
- `ports.ubuntu.com` 的 noble Release 也没有 loong64。
- Ubuntu 官方 Launchpad bug #2146540（2026-03-27）中明确写到：loongarch64 支持被移除的原因是“we do not provide Ubuntu packages/image for this architecture”。这可以作为“Ubuntu 没有 loongarch64 发行版/软件包”的强证据。
  - URL: https://bugs.launchpad.net/ubuntu/+source/edk2/+bug/2146540
- 结论：不能把 Ubuntu amd64/arm64 ISO 或二进制包直接当作 LoongArch 系统；项目定位应是**社区/自维护的 Ubuntu Noble 源码基线移植**。

### 5.2 Ubuntu Noble 源码快照

- Noble release（noble 套件）：**37,306** 个源码包
  - main 2,390；restricted 23；universe 34,387；multiverse 506
- 合并 5 个 suite 后的唯一源码包：**37,752**
- 各 suite 源码条目数：
  - noble 37,306
  - noble-updates 2,187
  - noble-security 1,278
  - noble-backports 24
  - noble-proposed 147
- Noble release 源码文件总大小（按 Sources `Files` 字段求和）：**116.0 GB**
  - main 10.9 GB；restricted 2.9 GB；universe 87.4 GB；multiverse 14.7 GB
- Noble amd64 二进制包（release 4 组件）：**72,500** 个包，归档文件大小合计 **158.1 GB**
  - main 6,099 包 / 8.86 GB
  - restricted 492 / 3.62 GB
  - universe 64,755 / 137.24 GB
  - multiverse 1,154 / 8.40 GB

### 5.3 架构声明统计（Noble release）

按 `Architecture` 字段对 `loong64` 求值：

| 组件 | 源码包 | 仅 all | 通配/any | 显式含 loong64* | 显式排除 loong64 | 按声明可构建 | 需改架构声明 |
|---|---:|---:|---:|---:|---:|---:|---:|
| main | 2,390 | 1,170 | 1,133 | 6 | 85 | 2,305 | 85 |
| restricted | 23 | 0 | 0 | 0 | 23 | 0 | 23 |
| universe | 34,387 | 18,258 | 15,699 | 63 | 404 | 33,983 | 404 |
| multiverse | 506 | 266 | 166 | 2 | 73 | 433 | 73 |
| **合计** | **37,306** | **19,694** | **16,998** | **71** | **585** | **36,721** | **585** |

\* “显式含 loong64”按词元出现计数，包含同时含 `any` 通配符的包（例如 `any-amd64 ... loong64`）；其中无通配符的纯显式列表为 29 个（合并快照口径）。不要把这 71 与 19,694/16,998/585 直接相加，因为存在重叠。

- 合并快照（37,752 个唯一源码包）分类：
  - `all_only`: 19,827
  - `wildcard_any`: 17,026
  - `explicit_loong64`: 29
  - `explicit_excludes_loong64`: 870
  - 按声明可构建：36,882
- **重要限制**：`Architecture: any` 的包仍可能在 `Build-Depends` 中用 `[amd64 arm64 ...]` 排除 loong64，或代码有架构假设。因此 585 只是“架构声明层面”的下限，不是真正需要改的包总数。

### 5.4 Debian loong64 状态

- 2026-12-26 快照：**Debian sid 主仓库已包含 loong64**；`trixie 13.8` 不含 loong64；`debian-ports` 的 sid 不再列 loong64（已转入主仓库）。
- Debian sid main `Sources`：43,840 个源码包，其中 `Architecture: all` 22,573 个，非 all（架构相关）21,267 个。
- Debian sid loong64 二进制包：
  - main 74,003；contrib 248；non-free 395；non-free-firmware 82
  - 合计 **74,728** 个二进制包，覆盖 **42,159** 个唯一源码包名
  - 其中 Debian main 覆盖 **41,769** 个源码包名
- Debian buildd 页面（https://buildd.debian.org/status/architecture.php?a=loong64&suite=sid ，2026-12-26 访问）：
  - 页面标题“loong64 sid · 20,711 packages”
  - Installed 19,697
  - Build-Attempted 94
  - Failed 59
  - Needs-Build 95
  - Uploaded 32
  - BD-Uninstallable 219
  - Auto-Not-For-Us 508
  - Building 6
  - 说明：页面统计口径（20,711）与源码索引中非 all 的 21,267 不完全一致，报告中应注明“按 buildd 页面口径”。
- 6 台 buildd 机器：loongson-conova-01/02/03、loongson-tecnico-01/02/03。
- Debian loong64 启动链包（sid）：
  - `grub-efi-loong64 2.14-5`
  - `linux-image-loong64 7.3.11-1`
  - `systemd-boot 263-1`
  - 没有 `shim-signed` 的 loong64 包（与 Ubuntu 一样，Secure Boot 链待评估）
- Debian wiki：
  - https://wiki.debian.org/LoongArch
  - https://wiki.debian.org/Ports/loong64
  - wiki 页面有些内容滞后（仍写 unofficial/not released），但 2026-12-26 的 sid Release/Packages 是更新的权威数据；报告里要说明这个差异。
  - 硬件探测页面提到 LS3A5000-7A2000、LS3A6000-7A2000。
  - 要求安装前更新主板 EFI 到最新版本（https://github.com/loongson/Firmware）。

### 5.5 Debian loong64 → Ubuntu Noble 映射

以 Ubuntu Noble release 37,306 个源码包为分母：

- 同名源码包在 Debian loong64 任一组件已构建：**33,283 / 37,306 = 89.2%**
- 同名源码包在 Debian main loong64 已构建：**32,949 / 37,306 = 88.3%**
- 分组件：
  - main：1,831 / 2,390（任一组件）；1,822 / 2,390（main）
  - restricted：0 / 23
  - universe：31,098 / 34,387（任一组件）；31,075 / 34,387（main）
  - multiverse：354 / 506（任一组件）；52 / 506（main）
- 版本关系（33,283 个已映射的 Noble release 源码包）：
  - Debian sid 版本更高：27,609
  - 版本字符串相同：5,539
  - Ubuntu Noble 版本更高：135
- 结论：Debian loong64 的成熟度很高，可作为“该源码包已有 LoongArch 移植证明”的参考；但 Debian 版本普遍更新，且 Debian 二进制包不能混入最终 Ubuntu 仓库，不能直接复用。

### 5.6 核心包与依赖

- 核心审计清单：**50** 个源码包（`manifests/core-package-list.yaml`）
- 核心包之间直接构建依赖边：**171** 条
- 原始 Build-Depends 递归闭包（启用 stage1/nocheck/nodoc）：**3,267** 个源码包
- 未解析依赖组：3 个
  - `python3-distutils`
  - `node-jupyterlab`
  - `node-jupyterlab-rendermime-interfaces`
- 强连通分量（含环）：5 个；最大 SCC **3,087** 个源码包
- 核心包中 `Architecture` 字段明确排除 loong64 的：
  - `linux`: `Architecture: all amd64 armhf arm64 ppc64el s390x i386 riscv64`
  - `shim`: `Architecture: amd64 arm64`
- 最小运行时 rootfs（Essential + Priority required）：
  - **73 个二进制包 / 50 个源码包**，见 `manifests/minimal-rootfs-packages.csv`
- 最小集合中的 15 个源码包自举环（启用 stage1/nocheck/nodoc 后仍存在）：
  `bzip2, debhelper, dpkg, libmd, libselinux, libsepol, libxcrypt, libzstd, lz4, ncurses, pcre2, perl, pkgconf, xz-utils, zlib`
- 其他已知环：
  - `gcc-13 <-> gcc-14`（经 `gcc-14-base`）
  - `gcc-13` 自身经二进制包名解析出的自环
  - `glibc` 依赖 `binutils` 和 `linux-libc-dev`
  - `systemd` / `util-linux` 相互依赖开发包（上游使用 stage1 profile）
- **结论**：不能按“完整 Build-Depends 闭包”拓扑排序来启动构建；必须依赖阶段 A 宿主工具（Debian loong64 或 amd64 交叉工具链）和 build profiles / 裁剪 Build-Depends。

### 5.7 关键包移植难点（已核实的具体证据）

1. **Ubuntu 已有 LoongArch 交叉工具链（重要资产）**
   - noble-updates/security 的 amd64 仓库中有：
     - `gcc-13-loongarch64-linux-gnu`、`g++-13-loongarch64-linux-gnu`（13.3.0-6ubuntu2~24.04cross1，源码 `gcc-13-cross-ports` 16ubuntu3.3）
     - `gcc-14-loongarch64-linux-gnu`（14.2.0-4ubuntu2~24.04cross1）
     - `libc6-dev-loong64-cross`、`libc6-loong64-cross`、`linux-libc-dev-loong64-cross`（2.39-0ubuntu8.2cross1 / 6.8.0-39.39cross1，源码 `cross-toolchain-base-ports` 64ubuntu4.3）
     - `binutils-loongarch64-linux-gnu`（2.42-4ubuntu2.12，源码 `binutils`）
   - `qemu-user-static` 包含 `/usr/bin/qemu-loongarch64-static` 和 binfmt 配置；`qemu-system-misc` 包含 `/usr/bin/qemu-system-loongarch64`。
   - 结论：M1 可优先走 **amd64 宿主 + Ubuntu 官方交叉工具链 + qemu-user-static** 的交叉 bootstrap，ABI 与 Noble 的 glibc 2.39 / GCC 13.3 对齐，避免用 Debian sid 的新 glibc 链接最终二进制。

2. **binutils / gcc-13 / glibc 的源码已包含 loong64 支持**
   - Ubuntu `binutils` 的 `debian/control` 已定义 `binutils-loongarch64-linux-gnu`，`Architecture: loong64 amd64 i386 x32 arm64 ppc64el`。
   - Ubuntu `gcc-13` 的 `debian/control` 已定义 `gcc-13-loongarch64-linux-gnu` 等原生 loong64 包（`Architecture: loong64`），`debian/rules.conf` 的 `any_archs` 含 `loong64`。
   - Ubuntu `glibc` 源码有 `debian/sysdeps/loong64.mk`。
   - 同版本 Debian 补丁对比：binutils/gcc-13/glibc 的补丁集与 Ubuntu 高度一致；Ubuntu 多出的补丁不是 LoongArch 专用（gcc-13 多 4 个 Ada/PR114533 补丁；glibc 多 27 个 Ubuntu/AppArmor 等补丁）。
   - 结论：工具链本身不是最大障碍，难点在自举顺序、内核和启动链。

3. **linux 内核是核心阻塞项**
   - Ubuntu Noble `linux` 源码 `Architecture` 字段不含 loong64；`debian.master/config/annotations` 的 `# ARCH:` 行只有 `amd64 arm64 armhf ppc64el riscv64 s390x`（release 与 updates 6.8.0-163.163 均如此）。
   - Linux 6.8 上游 `arch/loongarch/kernel/cpu-probe.c` 已识别 `PRID_SERIES_LA464` 和 `PRID_SERIES_LA664`；`arch/loongarch/Kconfig` 文本提到 Loongson-2K2000/2K3000/3A5000/3C5000/3D5000。
   - 结论：需要新增 loong64 内核配置/打包，不能直接用 Ubuntu 现有内核二进制；6.8 对新服务器特性（ECC EDAC、RAS、3C6000 新特性）支持有限。
   - EDAC `loongson_edac` 驱动在 Linux 6.14 合并队列，支持 3A5000/3C5000/3D5000/3A6000/3C6000（Phoronix 2025-01-05）；M1/M2 若需要 ECC 报告需回移植。

4. **libseccomp 缺少 loong64 支持**
   - Ubuntu Noble `libseccomp 2.5.5-1ubuntu3` / updates `2.5.5-1ubuntu3.1` 的 `debian/patches` 只有 Python 相关补丁，没有 loong64 补丁。
   - Debian `libseccomp 2.5.5-2` changelog：“Backport support for syscalls up to kernel v6.12-rc5 and loongarch64”，包含 `arch_Add_64-bit_LoongArch_support.patch` 等。
   - 受影响包：`systemd`、`apt`、`chrony` 的 Build-Depends 用架构列表排除了 `libseccomp-dev`（见 `manifests/package-status.csv`）。
   - 结论：M1/M2 可先禁用 seccomp 构建，但生产前必须回移植 libseccomp loong64 补丁并修改相关 Build-Depends。

5. **systemd / systemd-boot**
   - Ubuntu Noble `systemd 255.4-1ubuntu8` / updates `...8.19` 的 `debian/control` 中 `systemd-boot`、`systemd-boot-efi` 的 `Architecture: amd64 i386 arm64 armhf riscv64`，**不含 loong64**。
   - 源码 `debian/*.install` 已出现 loong64（如 udev 的 dmi_memory_id），说明部分支持已存在。
   - Debian systemd `257.2-2` changelog：“Enable libseccomp on loong64 and hppa”“Enable UEFI on loong64”。
   - 结论：需要为 Noble systemd 255.4 回移植/启用 loong64 的 seccomp 和 UEFI 支持，或至少验证不使用 systemd-boot 时能否启动。

6. **GRUB**
   - GRUB 2.12 上游源码包含 `grub-core/kern/loongarch64/` 等 LoongArch EFI 平台代码（已检查 Ubuntu `grub2_2.12.orig.tar.xz`）。
   - Ubuntu Noble `grub2`（release 与 updates 2.12-1ubuntu7.3）的 `debian/rules` 平台列表和 `debian/control` 都没有 `grub-efi-loong64` 平台包。
   - Debian sid 已有 `grub-efi-loong64 2.14-5`（源码 grub2）。
   - 结论：需要为 Noble grub2 增加 loong64 平台打包，或采用其他引导方案；这是 M4 的关键工作，不是 M1 前置。

7. **shim / Secure Boot**
   - Ubuntu Noble `shim 15.8-0ubuntu1` 的 `Architecture: amd64 arm64`，没有 loong64。
   - Debian loong64 也没有 `shim-signed` 包。
   - 结论：LoongArch 启动链很可能不经过 shim；Secure Boot/签名启动方案必须单独设计并在目标固件上验证，当前标记为“待验证/高风险”。

8. **安装器**
   - Ubuntu Noble 源码索引中没有 `subiquity`、`curtin`、`ubuntu-desktop-installer`、`ubuntu-image`（已用快照确认）；Ubuntu Server 安装器以 snap 形式提供（Subiquity）。
   - `casper`、`livecd-rootfs` 源码中未发现 `loong64` 引用（已 grep 确认）。
   - 结论：安装器不是简单“改 Architecture 字段”；M4 需要单独评估 Subiquity/Curtin 的 snap 打包、架构假设和启动流程。

9. **其他核心包的架构排除（已自动提取）**
   - `apt`: `libseccomp-dev` 架构列表不含 loong64
   - `chrony`: `libseccomp-dev` 架构列表不含 loong64
   - `procps`: `libnuma-dev` 架构列表不含 loong64
   - `mariadb`: `libpmem-dev` 架构列表不含 loong64
   - `qemu`: 多个可选 UI/音频/加速库的架构列表不含 loong64
   - `linux`: `bindgen-0.65`、`clang-18`、`libnuma-dev`、`libtraceevent-dev`、`libtracefs-dev` 等架构列表不含 loong64
   - 完整列表见 `manifests/package-status.csv` 的 `build_depends_excluded_for_loong64` 列。

### 5.8 硬件信息

- Loongson 官方 2025-06-26 发布 3C6000 系列：
  - 3C6000/S：16 核 32 线程
  - 3C6000/D（又称 3D6000）：32 核 64 线程
  - 3C6000/Q（又称 3E6000）：60/64 核 120/128 线程
  - URL: https://www.loongson.cn/index.php/news/show?id=757
- 中科院计算所页面：3C6000 16 个 LA664 64 位六发射核心，支持虚拟化，2.2 GHz。
  - URL: http://english.ict.cas.cn/events/annu/202504/t20250411_1041052.html
- 待用户确认的硬件清单（简报第 11 节）：CPU 型号/步进、核心数、内存、磁盘/RAID/HBA/NVMe、网卡、主板/固件/UEFI 版本、当前系统、第二台测试机、x86_64 构建管理机、实际业务软件。
- 在硬件信息明确前，不应确定内核配置、启动方式或 ISO 方案。
- 硬件兼容性清单草稿（正式文档待写）：
  - 3A5000/3C5000/3D5000（LA464）：Linux 6.8 CPU probe 识别 LA464；Debian loong64 在 LS3A5000-7A2000 有硬件探测记录；服务器型号需逐项验证。
  - 3A6000/3C6000 系列（LA664）：Linux 6.8 CPU probe 识别 LA664；3C6000 2025 年发布；需真机验证板级支持、固件、PCIe、网卡、存储；6.8 缺少 6.14 的 ECC EDAC 驱动。
  - 2K2000/2K3000：非服务器主目标，待验证。
- 必须强调：QEMU 启动成功不等于服务器兼容；必须真机测试安装、重启、网络、磁盘 I/O、故障恢复、压力场景。

### 5.9 资源估算（可写入正式报告，注意标注为估算）

- 团队角色建议：1 名内核/硬件工程师、2–3 名发行版/包维护工程师、1 名构建基础设施/发布工程师、1 名 QA（可兼职）。
- 时间量级（粗略，需按硬件到位时间修正）：
  - M1（交叉工具链 + 最小 rootfs + 真机启动）：约 4–8 人周
  - M2（基础服务器系统）：约 6–10 人周
  - M3（构建农场 + 仓库 + Main 覆盖）：约 6–12 个月
  - M4（安装器/ISO/生产验证）：约 3–6 个月
  - 总计（Main-only 可用服务器）：约 12–24 人月；Universe 全覆盖远大于此，不应承诺。
- 存储/算力：
  - Noble 源码归档约 116 GB；单架构二进制归档约 158 GB（amd64 口径）；构建产物、日志、多套件快照、测试镜像至少预留 1–2 TB。
  - 需要至少 1 台 amd64 构建管理机；LoongArch 构建节点数量取决于目标范围，Debian loong64 使用 6 台 buildd 机器作为参考。
- 明确不承诺：构建成功率、完成时间、全部 Universe 可移植。

---

## 6. 尚未完成的 M0 交付物（下一步）

1. **正式文档（已完成）**：
   - `README.md`
   - `docs/feasibility-report.md`
   - `docs/bootstrap-design.md`
   - `docs/package-compatibility.md`
   - `docs/hardware-requirements.md`
   - `docs/m1-plan.md`
   - `docs/architecture.md`
   - `docs/sources.md`
   - `docs/decisions/0001-bootstrap-strategy.md`
   - `manifests/raw-data-sha256.txt`
2. **清理临时文件（已完成）**：
   - 已删除 `reports/_explore_deps.txt`、`reports/_closure.txt`、`scripts/explore_deps.py`
   - 已将 `data/processed/*` 加入 `.gitignore`
3. **验证脚本可重复运行**：在干净环境按顺序运行 `analyze_ubuntu_sources.py` → `map_debian.py` → `analyze_core.py`，确认输出一致。
4. **Git 提交（已完成）**：提交信息 `M0: complete feasibility audit for Ubuntu Noble Loong64`（hash 见 `git log --oneline -1`）。
5. **最终回复用户**：总结 M0 结论、关键阻塞项、需要用户提供的硬件信息、下一步确认点。

---

## 7. 新会话续作指令（直接照做）

```bash
cd /data/dsh/ubuntu-loongarch64
# 1) 先读本文件
# 2) 读项目简报（只读附件）
# 3) 清理临时文件并更新 .gitignore（本会话已完成）
# 4) 检查生成物是否完整
ls manifests reports
# 5) 正式文档（本会话已完成，内容可从本文件第 5 节核对）
# 6) 重新运行脚本验证
python3 scripts/analyze_ubuntu_sources.py
python3 scripts/map_debian.py
python3 scripts/analyze_core.py
# 7) git add/commit
git add README.md docs manifests reports scripts .gitignore
git commit -m "M0: complete feasibility audit for Ubuntu Noble Loong64"
git status --short
```

> M0 已完成并提交；新会话可先检查 `git log --oneline -1`，然后等待/处理人工确认和 M1 启动。

---

## 8. 数据来源 URL（访问日期：2026-12-26）

### Ubuntu

- Noble Release：http://archive.ubuntu.com/ubuntu/dists/noble/Release
- Noble Sources：http://archive.ubuntu.com/ubuntu/dists/noble/main/source/Sources.gz 等
- Noble amd64 Packages：http://archive.ubuntu.com/ubuntu/dists/noble/main/binary-amd64/Packages.xz 等
- Noble updates/security/backports/proposed Release 与索引：http://archive.ubuntu.com/ubuntu/dists/<suite>/...
- Ubuntu 架构支持页面：https://wiki.ubuntu.com/UbuntuSupportedArchitectures
- Ubuntu Server 系统需求：https://documentation.ubuntu.com/server/reference/system-requirements/ （官方文档，建议正式报告引用）
- Ubuntu 24.04.5 ISO 列表：https://cdimage.ubuntu.com/ubuntu/releases/24.04.5/release/
- Launchpad edk2 bug #2146540：https://bugs.launchpad.net/ubuntu/+source/edk2/+bug/2146540
- Ubuntu 包页面（示例）：https://packages.ubuntu.com/noble-updates/gcc-13-cross-ports 、https://packages.ubuntu.com/noble-updates/cross-toolchain-base-ports

### Debian

- Debian sid Release：https://deb.debian.org/debian/dists/sid/Release
- Debian trixie Release：https://deb.debian.org/debian/dists/trixie/Release
- Debian sid loong64 Packages：https://deb.debian.org/debian/dists/sid/main/binary-loong64/Packages.xz
- Debian ports README：https://deb.debian.org/debian-ports/README
- Debian ports sid Release：https://deb.debian.org/debian-ports/dists/sid/Release
- Debian wiki LoongArch：https://wiki.debian.org/LoongArch
- Debian wiki Ports/loong64：https://wiki.debian.org/Ports/loong64
- Debian buildd stats：https://buildd.debian.org/stats/
- Debian loong64 buildd：https://buildd.debian.org/status/architecture.php?a=loong64&suite=sid
- Debian package tracker（示例）：https://tracker.debian.org/pkg/systemd 、https://tracker.debian.org/pkg/libseccomp
- Debian snapshot（systemd 257.2-2 / libseccomp 2.5.5-2 / 同版本源码）：https://snapshot.debian.org/package/systemd/257.2-2/ 、https://snapshot.debian.org/package/libseccomp/2.5.5-2/
- Debian 软件包页（示例）：https://packages.debian.org/sid/grub-efi-loong64 、https://packages.debian.org/sid/linux-image-loong64 、https://packages.debian.org/sid/systemd-boot

### LoongArch / 硬件

- Loongson 3C6000 发布：https://www.loongson.cn/index.php/news/show?id=757
- 中科院计算所 3C6000 页面：http://english.ict.cas.cn/events/annu/202504/t20250411_1041052.html
- Loongson 固件：https://github.com/loongson/Firmware
- Loongson Linux 内核：https://github.com/loongson/linux
- LoongArch QEMU：https://github.com/loongson/qemu
- Linux 6.8 cpu-probe.c：https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/arch/loongarch/kernel/cpu-probe.c?h=v6.8
- Linux 6.8 Kconfig：https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/arch/loongarch/Kconfig?h=v6.8
- Phoronix EDAC 报道：https://www.phoronix.com/news/LoongArch-ECC-EDAC-Driver

---

## 9. 注意事项与坑

1. **Architecture 字段的 `all`**：组合字段 `all amd64 arm64 ...` 中的 `all` 不代表可构建于任意架构；只有 `Architecture: all` 单独出现才是架构无关源码包。这个问题已修正，但新写分析脚本时要保持。
2. **`Architecture: any` 不等于可构建**：还要检查 Build-Depends 架构限制和代码。
3. **Debian 版本普遍高于 Ubuntu Noble**：映射只说明“可移植性证据”，不能直接拿 Debian 二进制或补丁版本套用。
4. **Debian 二进制包禁止混入最终仓库**；架构无关包也要记录来源并最终重建/重发布。
5. **Debian sid glibc 较新**：不要在 Debian sid 宿主上直接链接最终 Ubuntu Noble 二进制；优先用 Ubuntu Noble 官方交叉工具链（glibc 2.39）交叉构建。
6. **不要以 QEMU 结果代替真机兼容性**。
7. **M0 不制作 ISO，不安装/替换/升级宿主**。
8. **生成 `.xz` CSV 必须用 `lzma.open`**：第一次用普通 `open(..., "wt")` 写 `.xz` 导致文件不是 xz 格式；已修复。新脚本注意。
9. **Sources 索引的 Component 字段**：Sources 索引没有 `Component` 字段，需按文件路径记录（已修复）。
10. **`linux` 的 `Architecture` 字段为 `all amd64 ...`**：修正后判为不满足 loong64；不要把 `all` 当通配。
11. **PyYAML 可用**；graphviz 不可用，图用 DOT/Mermaid。
12. **Git 还没有 commit**；`data/raw` 已被忽略，`data/processed` 还需加入忽略。

---

## 10. 待用户确认的问题

- 目标龙芯 CPU 型号/步进、核心数、内存、主板、固件/UEFI 版本
- 磁盘/RAID/HBA/NVMe、网卡、BMC、GPU/加速卡
- 当前系统及版本、是否有第二台 LoongArch 测试机、是否有 x86_64 构建管理机
- 计划部署的实际业务软件
- 是否接受“M1 先做 amd64 交叉 bootstrap + QEMU 验证，再到真机验证”的路线
- 是否需要优先支持 3C6000（LA664）还是先 3C5000/3A5000（LA464）
- 安全启动/Secure Boot 是否有硬性要求（当前无 shim loong64）

---

## 11. 当前 M0 结论（一句话）

Ubuntu Noble 没有官方 loong64 发行版/软件包，但 Ubuntu Noble 源码、官方交叉工具链、Debian loong64 的成熟构建经验和补丁使 M0 可行性成立；主要阻塞在 **Linux 6.8 内核 loong64 配置与打包、GRUB/系统启动链、libseccomp 回移植、systemd UEFI/seccomp、安装器/Subiquity**，建议 M1 采用 **Ubuntu Noble amd64 交叉工具链 + qemu-user-static 先建立最小 rootfs，再切换到真机/原生构建** 的路线。
