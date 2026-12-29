# Noble Loong64 Bootstrap 设计

> 快照：2026-12-26。本文是 M0 阶段的设计输出，不是已执行过的构建记录。
> M0 没有编译、安装或启动任何 loong64 二进制。

## 1. 目标与非目标

### 目标

1. 使用 Ubuntu Noble 源码包建立可复现的 loong64 bootstrap。
2. 在真实 LoongArch 硬件上得到可运行的最小 rootfs。
3. 在该 rootfs 中能原生构建、安装、卸载 Ubuntu Noble 源码包。
4. 保持 Noble 的版本基线（glibc 2.39、GCC 13、binutils 2.42 等）。
5. 所有二进制可追溯到 Ubuntu Noble 源码包、补丁和构建环境。

### 非目标（M0/M1）

- 不制作 ISO；ISO 属于 M4。
- 不承诺一次性构建全部 Universe。
- 不把 Debian 二进制包作为最终用户空间。
- 不修改宿主系统（M0）；M1 的宿主准备由用户确认后执行。

## 2. 路线选择

### 2.1 主路线：amd64 交叉 bootstrap（推荐）

**宿主**：Ubuntu 24.04 amd64，使用 Ubuntu 官方 loong64 交叉工具链：

- `binutils-loongarch64-linux-gnu` 2.42-4ubuntu2.12
- `gcc-13-loongarch64-linux-gnu` 13.3.0-6ubuntu2~24.04cross1
- `g++-13-loongarch64-linux-gnu`
- `gcc-14-loongarch64-linux-gnu` 14.2.0-4ubuntu2~24.04cross1
- `libc6-dev-loong64-cross` 2.39-0ubuntu8.2cross1
- `linux-libc-dev-loong64-cross` 6.8.0-39.39cross1
- `qemu-user-static` 1:8.2.2+ds-0ubuntu1.20

优点：

- 目标 ABI 与 Noble 对齐（glibc 2.39、linux headers 6.8）；
- 不需要先有可运行的 LoongArch 系统；
- 可用 `qemu-loongarch64-static` 运行目标二进制做冒烟测试；
- 交叉工具链来自 Ubuntu 仓库，版本和来源可锁定。

风险：

- 不是所有包都能直接交叉构建（需要 `DEB_BUILD_PROFILES=cross` 或手工传
  `--host=loongarch64-linux-gnu`）；
- `dpkg-buildpackage -a loong64` 的依赖检查需要目标架构的 build-deps；
- 部分包在 configure 阶段做运行时检查，需用 QEMU 或 patch。

### 2.2 辅助路线：Debian loong64 宿主

使用 Debian sid loong64 机器或 porterbox 做原生验证/补丁验证。注意：

- Debian sid 的 glibc 比 Noble 新；**不要在 Debian sid 宿主上直接链接最终 Ubuntu 二进制**。
- 只能在 Debian 宿主上验证补丁/构建行为，或在其中先建立 Noble 目标 chroot（需要先有
  Noble loong64 最小 rootfs）。
- Debian 二进制包不得进入最终仓库。

### 2.3 QEMU system

`qemu-system-loongarch64`（来自 `qemu-system-misc`）可用于启动最小 rootfs 做冒烟测试；
不能替代真机硬件验证。

## 3. Bootstrap 阶段

### 阶段 A：宿主准备（不属于最终仓库）

- A1（推荐）：Ubuntu Noble amd64 + 上述交叉工具链 + `qemu-user-static` +
  `build-essential`、`debhelper`、`dpkg-dev`、`sbuild` 等宿主工具（版本锁定）。
- A2（辅助）：Debian sid loong64 宿主，仅用于验证。
- A3（验证）：`qemu-system-loongarch64`。

验收：

```bash
loongarch64-linux-gnu-gcc --version
loongarch64-linux-gnu-gcc -static -o /tmp/hello hello.c
qemu-loongarch64-static /tmp/hello
```

> 以上命令尚未在本审计中执行（M0 不安装宿主包）；M1 执行并记录日志。

### 阶段 B：交叉构建最小运行时（S1）

目标源码集合：

- 工具链/头文件：`binutils`、`gcc-14`（提供 `gcc-14-base`）、`glibc`、`gcc-13`；
- 最小运行时：见 `manifests/minimal-rootfs-packages.csv` 的 50 个源码包；
- 包管理：`dpkg`。

实施要点：

1. `linux-libc-dev-loong64-cross` 只作为 bootstrap 头文件输入；最终 `linux-libc-dev`
   必须由 Ubuntu `linux` 源码构建（需要先补 loong64 内核配置）。
2. 先构建 `binutils`（目标 loong64 原生），再构建 `glibc`、`gcc-14`/`gcc-13`。
3. `gcc-13` Build-Depends 含 `gcc-14-base`；`gcc-13` 与 `gcc-14` 存在环，先构建
   `gcc-14` 的 base 或使用宿主提供的 base。
4. 构建时启用 `DEB_BUILD_OPTIONS="nocheck nodoc"`，必要时 `DEB_BUILD_PROFILES="stage1 cross"`；
   使用 `dpkg-buildpackage -a loong64`（M1 验证具体参数）。
5. 使用 `:any`/`:native` 宿主工具满足 perl/python3 等构建工具依赖，避免过早构建目标 perl/python。
6. 记录每个包的源码版本、补丁、构建命令、日志和产物校验值。

### 阶段 C：组装最小 rootfs 并切换原生构建（S2）

1. 用交叉构建的 .deb 组装最小 rootfs（不使用 Debian 二进制）。
2. 用 `qemu-loongarch64-static` chroot 或在真机上启动 rootfs。
3. 在 rootfs 中验证：`dpkg --print-architecture` 返回 `loong64`；`dpkg -i` 安装/卸载；
   `bash`/`coreutils` 可运行。
4. 在 rootfs 中**原生重构建**种子包：`dpkg`、`apt`、`perl`、`python3.12`、
   `python3-defaults`、`debhelper`、`make-dfsg`、`pkgconf`、`systemd`、`util-linux`。
5. 启用本地临时 APT 仓库（reprepro/aptly 后续 M3 再正式化），验证 `apt update`/`apt install`。
6. 真机启动与网络/存储基础测试（M1 验收）。

### 阶段 D：基础服务器（S3）

`openssh`、`openssl`、`ca-certificates`、`curl`、`wget`、`chrony`、`rsyslog`、`sudo`、
`initramfs-tools`、`kmod`、`iproute2`、`net-tools`、`procps`。

### 阶段 E：代表性应用（S4）

`nginx`、`postgresql-16`、`mariadb`、`redis`、`openjdk-21`、
`docker.io-app`、`containerd-app`、`runc-app`、`qemu`。

### 阶段 F：内核与启动链（M4，M1/M2 仅做前置准备）

`linux`、`grub2`、`shim`、`casper`、`livecd-rootfs`。详见
[hardware-requirements.md](hardware-requirements.md) 和
[package-compatibility.md](package-compatibility.md)。

## 4. 最小包集合

### 4.1 最小运行时

由 Ubuntu Noble main 的 `Essential: yes` 与 `Priority: required` 二进制包得到：

- 73 个二进制包，映射到 50 个源码包；
- 完整列表：[manifests/minimal-rootfs-packages.csv](../manifests/minimal-rootfs-packages.csv)；
- 源码集合见 [manifests/bootstrap-package-set.yaml](../manifests/bootstrap-package-set.yaml) 的
  `runtime_minimum.sources`。

### 4.2 自举种子

在最小运行时基础上增加：

`binutils, gcc-13, apt, debhelper, make-dfsg, pkgconf, python3-defaults,
python3.12, libseccomp, debootstrap, sbuild`。

> `Architecture: all` 的 Ubuntu Noble 包（如 debhelper、debconf、ca-certificates）可以在
> 验证内容后作为 rootfs 种子；但仍需记录来源并最终重新发布到项目仓库。

## 5. 依赖图与自举环

### 5.1 数据

- 核心包：50 个源码包；核心包之间直接构建依赖：171 条。
- 完整 Build-Depends 递归闭包（stage1/nocheck/nodoc）：3,267 个源码包；
  5 个强连通分量；最大 SCC 3,087 个源码包。
- 未解析依赖组：`python3-distutils`、`node-jupyterlab`、
  `node-jupyterlab-rendermime-interfaces`。
- 图文件：
  - [reports/core-build-deps.dot](../reports/core-build-deps.dot)
  - [reports/core-build-deps.mmd](../reports/core-build-deps.mmd)
  - [reports/core-build-deps.csv](../reports/core-build-deps.csv)
  - [reports/dependency-analysis.md](../reports/dependency-analysis.md)

### 5.2 为什么不能用完整闭包排序

完整 Build-Depends 会把测试、文档、可选特性和构建工具全部拉进来，形成巨大的环
（例如 debhelper → po4a → ... → debhelper）。如果严格满足所有 Build-Depends，
启动构建会立刻卡在 debhelper/dpkg/perl 的循环里。

### 5.3 已知自举环与破解方式

| 环 | 破解方式 |
|---|---|
| `debhelper <-> dpkg <-> perl <-> libselinux/libsepol/libxcrypt/ncurses/pkgconf/xz-utils/zlib`（最小集合中的 15 源码包 SCC） | 阶段 A 宿主先提供 debhelper/perl；使用 `nocheck nodoc`；必要时裁剪 Build-Depends 或使用 `stage1` |
| `gcc-13 <-> gcc-14`（经 `gcc-14-base`） | 先构建 `gcc-14-base` 或用宿主提供 base；分阶段构建 C/C++ 工具链 |
| `glibc -> binutils + linux-libc-dev` | 先构建 binutils；内核头文件用交叉包临时提供，最终由 Ubuntu linux 源码替换 |
| `systemd <-> util-linux` | 使用上游 `stage1` build profile 或先构建 util-linux/systemd 的最小开发包 |
| `apt` 依赖 `systemd`（libsystemd-dev） | 先构建 systemd 开发包；bootstrap 阶段可评估裁剪 systemd 依赖 |

### 5.4 Build profiles 使用

- `stage1`：Debian/Ubuntu 打包中用于 bootstrap 的 profile（glibc/systemd/util-linux 等）；
- `nocheck`：跳过测试依赖；
- `nodoc`：跳过文档依赖；
- `cross`：交叉构建时启用（部分包使用 `<cross>` 条件依赖）。

M1 需对每个包实际验证 `dpkg-buildpackage` 参数和 profile 组合，不能假设所有包都支持。

## 6. RootFS 组装与可追溯性

1. 每个二进制包记录：源码包名/版本、`.dsc` 与 tarball 校验值、补丁列表、构建宿主、
   构建命令、日志路径、产物 SHA256。
2. 不把 Debian 二进制包安装进最终 rootfs；如使用 Debian 宿主工具，只作为构建环境。
3. 架构无关（`Architecture: all`）的 Ubuntu Noble 包可临时作为种子，但必须在项目仓库
   中重新发布/记录来源。
4. 仓库元数据（Packages/Sources/Release/InRelease）和签名密钥在 M3 正式建立；
   M1 可用本地临时仓库做安装测试。
5. 保留每个包的状态（L0–L4/BLOCKED），初始状态按
   [package-compatibility.md](package-compatibility.md) 的规则记录。

## 7. M1 验收（建议）

1. 可复现的构建宿主说明和脚本（固定版本、校验值）。
2. 目标 loong64 的 `binutils`、`gcc-13`、`glibc` 构建成功并记录日志。
3. 最小 rootfs 能在真机启动；`dpkg --print-architecture` 为 `loong64`。
4. 能安装/卸载本地构建的 .deb；`apt update` 能读取本地仓库。
5. 能原生构建至少一个 Ubuntu Noble 源码包（例如 `hello`/`base-files`/`bash`）。
6. 记录所有补丁、失败原因和阻塞项。
7. 不依赖 Debian/Loongnix 用户空间即可运行最小 rootfs。

## 8. 风险与缓解

| 风险 | 缓解 |
|---|---|
| 交叉构建不支持某些包 | 先用 QEMU 在最小 rootfs 中做原生构建；记录需 patch 的包 |
| 宿主 glibc 版本污染 | 坚持使用 Ubuntu Noble 交叉工具链或在 Noble 目标 chroot 中构建 |
| Build-Depends 架构排除 | 逐包审查；回移植 libseccomp 等；必要时用 `Build-Depends` patch 并记录 |
| 内核缺失 loong64 配置 | 把内核列为 M1/M2 独立工作包，先做 headers，再做内核镜像 |
| 真机不可用 | M1 只能做 QEMU 验证；真机验收必须等硬件到位，不能降级为“通过” |
| 自举环 | 阶段 A 宿主工具 + build profiles + 裁剪依赖；逐步替换为项目构建包 |
