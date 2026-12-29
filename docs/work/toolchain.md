# T1 交叉工具链 W1 验证与 W2 构建计划

> 负责人：`toolchain-eng`
> 日期：2026-12-26（Asia/Shanghai）
> 工作目录：`/data/dsh/ubuntu-loongarch64`
> 状态（更新于 T7 W2 构建完成后）：
> - **W1 已完成**：固定版本交叉工具链已安装并记录；static/dynamic hello 已交叉编译并经 `qemu-loongarch64-static` 运行成功。
> - **T7 宿主工具已安装**：按 lead 授权安装最小宿主 amd64 构建工具集合（39 个新包，0 升级、0 删除），见 4.4。
> - **W2 binutils：成功**（lead 直接执行，退出码 0；20 个 `.deb`，含 `binutils`/`binutils-loongarch64-linux-gnu` 等 loong64 包；`as`/`ld`/`readelf` 已用 qemu 运行验证），见 4.4.1。
> - **W2 glibc stage1：成功**（退出码 0；产出 `libc6-dev_2.39-0ubuntu8.14_loong64.deb`），见 4.4.2。
> - **W2 目标库（gmp/mpfr4/mpclib3/isl/zlib）：全部成功**（退出码 0；产物在 `data/processed/w2-build/target-libs/`，解包到 `target-sysroot/`），见 4.4.5。
> - **W2 gcc-13：成功**（退出码 0；24 个 `.deb`，含 `gcc-13`、`g++-13`、`cpp-13`、`libgcc-13-dev`、`libstdc++-13-dev` 等 loong64 包；`cc1`/`cc1plus` 为 LoongArch ELF，NEEDED 含 `libgmp.so.10`、`libmpfr.so.6`、`libmpc.so.3`、`libz.so.1`），见 4.4.3。
> - **W2 glibc stage2：成功**（退出码 0；9 个 `.deb`，含 `libc6`、`libc-bin`、`libc6-dev`、`libc-dev-bin`、`libc6-dbg`、`nscd`、`locales` 等），见 4.4.4。
> - 尚未完成：W2 的“用新构建的原生 gcc-13 在 rootfs 中编译并运行 hello”需要 W3 rootfs 组装后验证；目前 hello 验证使用的是宿主官方交叉工具链。
> - glibc 正式补丁以 `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch` 为准（lead 已采纳；`scripts/bootstrap/patches/glibc-loong64-arch.patch` 为 T1 旧副本，仅保留作历史参考，不应再使用）。
>
> **2026-12-27 W3 更新**：W3 最小 rootfs 已组装；在 `qemu-user` chroot 中用 rootfs 自带的
> 原生 gcc-13 编译并运行 hello 成功（`reports/work/qemu-chroot-w3.log`）；
> 本地 QEMU 9.1 已启动 Linux 6.8 loong64 内核与 W3 initramfs
> （`reports/work/qemu-system-w3.log`）。因此下文 4.4.3/4.7 中“尚未执行”的 W3 验证项
> 已经完成，详细记录见 `docs/work/w3-rootfs.md`。

## 0. 结论摘要

1. 已在 Ubuntu 24.04.3 amd64 宿主安装 T1 指定的 6 个固定版本包，共新增 26 个二进制包（含依赖），**0 升级、0 删除**；安装前后 `dpkg-query -W` 快照、apt 日志、`.deb` SHA256 均已保存。
2. 交叉编译器可用：`loongarch64-linux-gnu-gcc-13` 生成 static/dynamic LoongArch ELF，`qemu-loongarch64-static` 运行输出正确；`gcc-14` static 与 `g++-13` C++ static 也通过。
3. **命令名发现**：Ubuntu 的交叉包只提供 `loongarch64-linux-gnu-gcc-13` / `-gcc-14` 等带版本号命令，**不提供** `loongarch64-linux-gnu-gcc`。`docs/bootstrap-design.md` 与 `docs/m1-plan.md` 中的示例命令需要修正，或使用本任务添加的 wrapper 目录。
4. **W2 前提发现（重要）**：
   - `binutils 2.42-4ubuntu2.12` 的打包已包含 loong64（`NATIVE_ARCHS`、`binutils-loongarch64-linux-gnu` 架构列表）。
   - `gcc-13 13.3.0-6ubuntu2~24.04.2` 的打包已包含 loong64（`any_archs`、`gcc-13-loongarch64-linux-gnu` 等）；`dpkg-buildpackage -a loong64` 时会走 `build_type=cross-build-native`。
   - **`glibc 2.39-0ubuntu8.14` 的打包缺少 loong64**：`debian/rules.d/control.mk` 的 `libc6_archs` 和 `debian/control` 中 `libc6`/`libc6-dev` 等的 `Architecture` 列表都没有 `loong64`。T7 使用 lead 已采纳的 `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch`，并已实际完成 glibc stage1 构建（见 4.4.2）；T1 旧副本 `scripts/bootstrap/patches/glibc-loong64-arch.patch` 已弃用。
   - W2 所需宿主构建工具（`debhelper`、`quilt`、`texinfo`、`libisl-dev`、`libmpc-dev` 等）在 T1 时未安装；**T7 已按 lead 授权安装**（见 4.4）。
5. W2 实际顺序（全部成功）：**binutils → glibc stage1 → 目标库 gmp/mpfr4/mpclib3/isl/zlib → gcc-13（C/C++，使用目标库和 `-d`）→ glibc stage2**。`gcc-14` 未构建（按 lead 要求暂缓）；`gcc-13` 声明依赖 `gcc-14-base` 的 `-d` 偏差仍保留，后续需严格路线或补建 `gcc-14-base` 消除。
6. W2 构建产物已完成（binutils、glibc stage1/stage2、gcc-13、目标库全部退出码 0）；剩余阻塞/待办：用新构建的 gcc-13 在 rootfs 中编译运行 hello（W3）、消除 `-d`/目标库/打包裁剪等 bootstrap 偏差、以及 W5 的 `linux-libc-dev` 正式构建。

---

## 1. 宿主环境

| 项目 | 值 |
|---|---|
| OS | Ubuntu 24.04.3 LTS (Noble Numbat) |
| 内核 | `6.8.0-124-generic` x86_64 |
| 架构 | `dpkg --print-architecture` = `amd64` |
| 用户 | `root`（仅按 T1 授权做工具链安装；未修改 `/etc`） |
| apt 源 | `/etc/apt/sources.list.d/ubuntu.sources`：`https://mirrors.aliyun.com/ubuntu`，suites `noble noble-updates noble-backports` + `noble-security`，components `main universe restricted multiverse`；无 `deb-src` |
| 安装前交叉工具链 | 未安装（`command -v loongarch64-linux-gnu-gcc qemu-loongarch64-static` 失败；`/usr/bin/*loong*` 不存在） |
| 安装前 dpkg 快照 | 1,455 行，见 `reports/work/toolchain-dpkg-before.tsv` |
| 安装后 dpkg 快照 | 1,481 行，见 `reports/work/toolchain-dpkg-after.tsv` |

宿主已有的相关构建工具（安装前后未改变）：

- `build-essential 12.10ubuntu1`、`dpkg-dev 1.22.6ubuntu6.7`、`fakeroot 1.33-1`、`make 4.3-4.1build2`
- 原生 `gcc-13`/`g++-13` `13.3.0-6ubuntu2~24.04.2`、`gcc-14-base 14.2.0-4ubuntu2~24.04.2`（无原生 `gcc-14`/`g++-14`）
- `libc6-dev 2.39-0ubuntu8.14`、`linux-libc-dev 6.8.0-155.155`
- `python3 3.12.3-0ubuntu2.1`、`python3-yaml`、`patch`、`xz-utils`、`zstd`、`file`、`binutils`、`pkgconf`
- T1 时未安装：`debhelper`、`quilt`、`devscripts`、`sbuild`、`pbuilder`、`texinfo`、`gperf`、`libisl-dev` 等；T7 已按授权安装构建工具（见 4.4），仍无 `devscripts`/`sbuild`/`pbuilder`。

完整环境记录：[toolchain-host-env.log](../../reports/work/toolchain-host-env.log)、[toolchain-check-host.log](../../reports/work/toolchain-check-host.log)。

---

## 2. W1 固定版本工具链安装记录

### 2.1 安装命令

先执行 `apt-get install --simulate`，确认解析结果为“0 upgraded, 26 newly installed, 0 to remove”，再执行真实安装：

```bash
dpkg-query -W -f='${Package}\t${Version}\t${Architecture}\t${Status}\n' | sort \
  > reports/work/toolchain-dpkg-before.tsv

apt-get install -y --no-install-recommends --simulate \
  binutils-loongarch64-linux-gnu=2.42-4ubuntu2.12 \
  gcc-13-loongarch64-linux-gnu=13.3.0-6ubuntu2~24.04cross1 \
  g++-13-loongarch64-linux-gnu=13.3.0-6ubuntu2~24.04cross1 \
  gcc-14-loongarch64-linux-gnu=14.2.0-4ubuntu2~24.04cross1 \
  libc6-dev-loong64-cross=2.39-0ubuntu8.2cross1 \
  qemu-user-static=1:8.2.2+ds-0ubuntu1.20

DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  binutils-loongarch64-linux-gnu=2.42-4ubuntu2.12 \
  gcc-13-loongarch64-linux-gnu=13.3.0-6ubuntu2~24.04cross1 \
  g++-13-loongarch64-linux-gnu=13.3.0-6ubuntu2~24.04cross1 \
  gcc-14-loongarch64-linux-gnu=14.2.0-4ubuntu2~24.04cross1 \
  libc6-dev-loong64-cross=2.39-0ubuntu8.2cross1 \
  qemu-user-static=1:8.2.2+ds-0ubuntu1.20
```

- 真实安装退出码：`0`。
- 解析结果：`0 upgraded, 26 newly installed, 0 to remove and 108 not upgraded`（“108 not upgraded”只是提示有可用更新，**未执行 upgrade**）。
- apt 同时提示一些既有自动安装包“no longer required”，但**未执行 `apt autoremove`**。
- `dpkg-query` 前后 diff：仅 26 行新增，无删除、无版本变更；见 [toolchain-dpkg-diff.txt](../../reports/work/toolchain-dpkg-diff.txt)。
- 安装日志、apt history/term 副本：[toolchain-install.log](../../reports/work/toolchain-install.log)、[toolchain-apt-simulate.log](../../reports/work/toolchain-apt-simulate.log)、[toolchain-apt-log-copy.log](../../reports/work/toolchain-apt-log-copy.log)。
- 安装触发了 `systemd`/`man-db`/`libc-bin` 的 dpkg trigger，但快照显示这些包版本未变化。

### 2.2 显式安装的包、版本与 `.deb` SHA256

`.deb` 来自 `/var/cache/apt/archives/`（安装后仍在缓存中）：

| 包 | 版本 | 架构 | `.deb` SHA256 |
|---|---|---|---|
| `binutils-loongarch64-linux-gnu` | `2.42-4ubuntu2.12` | amd64 | `a6f69d8b369d10dc43c58aba2903bc0442331b83f314e13a8e4203320a66b2a3` |
| `gcc-13-loongarch64-linux-gnu` | `13.3.0-6ubuntu2~24.04cross1` | amd64 | `24a13b41280eabc64eb687aac08ddae39d9cb5a7354d586476b144090f9c04f6` |
| `g++-13-loongarch64-linux-gnu` | `13.3.0-6ubuntu2~24.04cross1` | amd64 | `b577358cab10fa468724205a2ffffb0768016d219dc95a6b8c24763869385a5e` |
| `gcc-14-loongarch64-linux-gnu` | `14.2.0-4ubuntu2~24.04cross1` | amd64 | `01c9a1de40f4a198a9b0ceda7062868d6c851dc282e2bb7d336680a0c3208a13` |
| `libc6-dev-loong64-cross` | `2.39-0ubuntu8.2cross1` | all | `a28ff0dcabd857e8a297afee67cf074807e7028cc94207479639e134d998851b` |
| `qemu-user-static` | `1:8.2.2+ds-0ubuntu1.20` | amd64 | `e94a0792dcb65442162635e5c59edde797de30e883e3b6f41927cb9fcdd1dcb2` |
| `linux-libc-dev-loong64-cross`（依赖，非显式） | `6.8.0-39.39cross1` | all | `234cefb79960a62dde2972fd082a29da4073d07cda95291043ed5fe75b1e591f` |

全部 26 个新增包的版本、架构、`.deb` 路径与 SHA256：[toolchain-packages.tsv](../../reports/work/toolchain-packages.tsv)。
关键可执行文件 SHA256：[toolchain-key-binaries.sha256](../../reports/work/toolchain-key-binaries.sha256)。

其他新增包（由 apt 自动拉入）：`cpp-13-loongarch64-linux-gnu`、`cpp-14-loongarch64-linux-gnu`、`gcc-13-loongarch64-linux-gnu-base`、`gcc-14-loongarch64-linux-gnu-base`、`gcc-13-cross-base-ports`、`gcc-14-cross-base-ports`、`libc6-loong64-cross`、`libgcc-s1-loong64-cross`、`libgomp1-loong64-cross`、`libitm1-loong64-cross`、`libatomic1-loong64-cross`、`libgcc-13-dev-loong64-cross`、`libgcc-14-dev-loong64-cross`、`libstdc++6-loong64-cross`、`libstdc++-13-dev-loong64-cross`、`libasan8-loong64-cross`、`liblsan0-loong64-cross`、`libtsan2-loong64-cross`、`libubsan1-loong64-cross`。

### 2.3 安装后验证（只读）

```bash
scripts/bootstrap/check-host.sh
```

结果：`RESULT: PASS`。验证了 6 个显式包版本、`linux-libc-dev-loong64-cross`、交叉编译器命令、qemu 命令和 binfmt 注册；脚本同时报告 W2 宿主工具缺口（见 4.4 节）。日志：[toolchain-check-host.log](../../reports/work/toolchain-check-host.log)。

---

## 3. 交叉编译与运行验证

### 3.1 命令名发现（需要修正文档）

Ubuntu Noble 的交叉工具链包提供的命令：

- `loongarch64-linux-gnu-gcc-13`、`loongarch64-linux-gnu-g++-13`、`loongarch64-linux-gnu-cpp-13`
- `loongarch64-linux-gnu-gcc-14`、`loongarch64-linux-gnu-cpp-14`
- `loongarch64-linux-gnu-ld`、`-as`、`-ar`、`-strip`、`-objdump` 等 binutils 命令**无版本号**

**不存在** `loongarch64-linux-gnu-gcc`。第一次按文档示例运行 `loongarch64-linux-gnu-gcc ...` 失败（`command not found`，退出码 127），记录在 [toolchain-hello-initial-failure.log](../../reports/work/toolchain-hello-initial-failure.log)，随后改用 `loongarch64-linux-gnu-gcc-13` 重做。

为了兼容调用 `$(DEB_HOST_GNU_TYPE)-gcc` 的 Debian 打包规则（`binutils` 的 `CC = $(CROSS)gcc`、`glibc` 的 `CC = $(DEB_HOST_GNU_TYPE)-gcc`），在**工作区目录**创建无版本号符号链接：

```bash
scripts/bootstrap/make-cross-wrappers.sh
# 等价于：
# reports/work/toolchain-cross-bin/loongarch64-linux-gnu-gcc   -> /usr/bin/loongarch64-linux-gnu-gcc-13
# reports/work/toolchain-cross-bin/loongarch64-linux-gnu-g++   -> /usr/bin/loongarch64-linux-gnu-g++-13
# reports/work/toolchain-cross-bin/loongarch64-linux-gnu-cpp   -> /usr/bin/loongarch64-linux-gnu-cpp-13
export PATH="$PWD/reports/work/toolchain-cross-bin:$PATH"
```

验证：`loongarch64-linux-gnu-gcc --version` 输出 `13.3.0`，用它编译的 static hello 输出正确；见 [toolchain-wrapper-test.log](../../reports/work/toolchain-wrapper-test.log)。没有修改 `/usr/bin` 或 `/etc`。

> 这只是当前工作区的构建辅助；vendor 进脚本/文档前需要考虑 PATH 传播。glibc 也支持直接设置 `DEB_GCC_VERSION=-13`，但 binutils 的 `debian/rules` 没有该变量。

### 3.2 hello world（static 与 dynamic）

测试源：[reports/work/toolchain-hello.c](../../reports/work/toolchain-hello.c)（调用 `uname()` 并打印）。日志：[toolchain-hello.log](../../reports/work/toolchain-hello.log)、[toolchain-readelf.log](../../reports/work/toolchain-readelf.log)。

已执行命令与结果（均退出码 0）：

```bash
# static（gcc-13）
loongarch64-linux-gnu-gcc-13 -O2 -static -o reports/work/toolchain-hello-static reports/work/toolchain-hello.c
qemu-loongarch64-static reports/work/toolchain-hello-static
# 输出：hello from LoongArch64: Linux 6.8.0-124-generic loongarch64

# dynamic（gcc-13，带目标 ld.so）
loongarch64-linux-gnu-gcc-13 -O2 -o reports/work/toolchain-hello-dynamic reports/work/toolchain-hello.c
qemu-loongarch64-static -L /usr/loongarch64-linux-gnu reports/work/toolchain-hello-dynamic
# 输出：hello from LoongArch64: Linux 6.8.0-124-generic loongarch64

# 额外：gcc-14 static、g++-13 C++ static
loongarch64-linux-gnu-gcc-14 -O2 -static -o reports/work/toolchain-hello-static-gcc14 reports/work/toolchain-hello.c
loongarch64-linux-gnu-g++-13 -O2 -static -o reports/work/toolchain-hello-cxx-static reports/work/toolchain-hello.cc
qemu-loongarch64-static reports/work/toolchain-hello-static-gcc14
qemu-loongarch64-static reports/work/toolchain-hello-cxx-static
```

`file` / `readelf -h` 关键结果：

| 产物 | `file` | `readelf -h` 关键字段 | 运行 |
|---|---|---|---|
| `toolchain-hello-static` | `ELF 64-bit LSB executable, LoongArch, version 1 (GNU/Linux), statically linked, ... for GNU/Linux 5.19.0` | `Class: ELF64`、`Data: 2's complement, little endian`、`Machine: LoongArch`、`Flags: 0x43, DOUBLE-FLOAT, OBJ-v1` | qemu 直接运行 rc=0；通过 binfmt 直接执行也 rc=0 |
| `toolchain-hello-dynamic` | `ELF 64-bit LSB executable, LoongArch, version 1 (SYSV), dynamically linked, interpreter /lib64/ld-linux-loongarch-lp64d.so.1` | 同上；`Type: EXEC`、`Machine: LoongArch`；`readelf -l` 显示 `[Requesting program interpreter: /lib64/ld-linux-loongarch-lp64d.so.1]`；`NEEDED` 为 `libc.so.6`、`ld-linux-loongarch-lp64d.so.1` | 宿主直接执行 rc=255；`qemu` 不带 `-L` rc=255；带 `-L /usr/loongarch64-linux-gnu` rc=0 |
| `toolchain-hello-static-gcc14` | `ELF 64-bit LSB executable, LoongArch, ..., statically linked` | `Machine: LoongArch`、`Flags: 0x43, DOUBLE-FLOAT, OBJ-v1` | qemu rc=0 |
| `toolchain-hello-cxx-static` | 静态 LoongArch ELF | 同上 | qemu 输出 `hello from LoongArch64 C++`，rc=0 |

产物 SHA256（写日志时）：

- static: `685ba985ebeffb1419dd7e6ee51241bc5881daea4fe01f578dfa7c58b6051c77`
- dynamic: `700af8de71e7268fcf279558184b5604a331260a7b2921aed91f9da3d444377b`
- gcc-14 static: `564df38dd94871e4123d3b54a8d87a59e5bae4805cef546e18177d5d8cc55eb3`
- g++-13 static: `b4c8e806fca6cc0fb1488e3e62551e31dd89496ece685522dd1788a54f31f2c0`

### 3.3 qemu-user、binfmt 与 sysroot 注意点

- `qemu-loongarch64-static --version`：`qemu-loongarch64 version 8.2.2 (Debian 1:8.2.2+ds-0ubuntu1.20)`。
- `qemu-user-static` 会在宿主注册 binfmt：`/proc/sys/fs/binfmt_misc/qemu-loongarch64` 为 `enabled`，配置在 `/usr/lib/binfmt.d/qemu-loongarch64.conf`，解释器为 `/usr/libexec/qemu-binfmt/loongarch64-binfmt-P`。因此 static 目标二进制可直接执行；host 没有 `/lib64/ld-linux-loongarch-lp64d.so.1`，所以 **dynamic 二进制直接执行会失败**，需要 `qemu-loongarch64-static -L <sysroot>` 或放入完整 rootfs/chroot。
- 交叉 gcc 的 `-print-sysroot` 输出 `/`，头文件搜索包含 `/usr/loongarch64-linux-gnu/include` 和 `/usr/include`，库搜索包含 target 路径后还有宿主 `/lib`、`/usr/lib`。这存在**宿主头文件/库混入目标编译**的理论风险，W2/W3 需显式检查或使用独立 sysroot（见风险节）。
- `uname -m` 在 qemu-user 下报告 `loongarch64`，内核 release 仍是宿主 `6.8.0-124-generic`；这只说明二进制可执行，**不代表任何真机/系统启动验证**。
- QEMU user-mode 只用于冒烟，不替代 `qemu-system-loongarch64` 或真机测试。

W1 验证脚本可重复运行：`scripts/bootstrap/verify-hello.sh`（使用 `/tmp`，不写仓库；已执行，结果 PASS，日志 [toolchain-verify-hello.log](../../reports/work/toolchain-verify-hello.log)）。

---

## 4. W2 源码构建前提与命令草案

> 本节所有源码版本来自 2026-12-26 的 `noble-updates`/`noble-security` Sources 索引与本机下载校验；T7 已实际执行 binutils、glibc stage1、目标库、gcc-13、glibc stage2，全部成功，详见 4.4.1–4.4.5。

### 4.1 W2 源码包与 pin

下载命令/可复用脚本：`scripts/bootstrap/fetch-w2-sources.sh`（把文件放到 `data/raw/w2/`，gitignored）。下载源使用 `https://mirrors.aliyun.com/ubuntu`。已实际下载并校验的文件：

| 源码包 | 版本 | 主要文件 |
|---|---|---|
| `binutils` | `2.42-4ubuntu2.12` | `binutils_2.42.orig.tar.xz`、`binutils_2.42-4ubuntu2.12.debian.tar.xz`、`binutils_2.42-4ubuntu2.12.dsc` |
| `gcc-13` | `13.3.0-6ubuntu2~24.04.2` | `gcc-13_13.3.0.orig.tar.gz`、`gcc-13_13.3.0-6ubuntu2~24.04.2.debian.tar.xz`、`gcc-13_13.3.0-6ubuntu2~24.04.2.dsc` |
| `gcc-14` | `14.2.0-4ubuntu2~24.04.2` | `gcc-14_14.2.0.orig.tar.gz`、`gcc-14_14.2.0-4ubuntu2~24.04.2.debian.tar.xz`、`gcc-14_14.2.0-4ubuntu2~24.04.2.dsc` |
| `glibc` | `2.39-0ubuntu8.14` | `glibc_2.39.orig.tar.xz`、`glibc_2.39-0ubuntu8.14.debian.tar.xz`、`glibc_2.39-0ubuntu8.14.dsc` |

（完整 64 位 SHA256 在 `data/raw/w2/download-list.txt` 与 `data/raw/w2/download-sha256-check.log`；脚本内也内嵌了完整值并重新校验通过。）

- 下载后 `sha256sum -c` 全部 `OK`；`fetch-w2-sources.sh --check-only` 重新校验通过，日志 [toolchain-fetch-check.log](../../reports/work/toolchain-fetch-check.log)。
- 解包打包用的 `debian/` 目录到 `data/processed/sources/w2/{binutils_2.42-4ubuntu2.12,gcc-13_13.3.0-6ubuntu2~24.04.2,gcc-14_14.2.0-4ubuntu2~24.04.2,glibc_2.39-0ubuntu8.14}/`（只解了 debian tar，未展开 orig，gitignored）。

### 4.2 逐包源码检查结论

上游源码层面也确认了 loongarch 代码存在：`gcc-13.3.0/gcc/config/loongarch/`（gcc-13 的 orig tarball 内含嵌套 `gcc-13.3.0.tar.xz`）、`glibc-2.39/sysdeps/loongarch/`、`binutils-2.42/.../loongarch64/`。因此当前主要难点是**打包架构列表与自举顺序**，不是上游完全没有移植。

#### binutils `2.42-4ubuntu2.12`

- `debian/control`：`binutils` `Architecture: any`；`binutils-loongarch64-linux-gnu` `Architecture: loong64 amd64 i386 x32 arm64 ppc64el`。
- `debian/rules`：`NATIVE_ARCHS += alpha arc hppa ia64 loong64 m68k powerpc ppc64 ...`，`HOST_ARCHS_loong64 = amd64 i386 x32 arm64 ppc64el`，说明原生 loong64 与交叉目标均支持。
- 配置/编译调用：`CONFARGS` 使用 `--build=$(DEB_BUILD_GNU_TYPE) --host=$(DEB_HOST_GNU_TYPE)`；`CROSS := $(DEB_HOST_GNU_TYPE)-`，`CC = $(CROSS)gcc`、`CXX = $(CROSS)g++`。因此构建 loong64 包时**必须有 `loongarch64-linux-gnu-gcc`/`g++`**（用 3.1 的 wrapper 目录；或命令行覆盖，但不建议）。
- 测试：规则中 `with_check := disabled for this upload`，因此生成阶段不会跑 testsuite；`dejagnu` 等在 `nocheck` 下可跳过。
- Build-Depends 里大量 `g++-<arch>-linux-gnu ... <!nocheck>` 在 `nocheck` 下不需要；但 `texinfo`、`quilt`、`chrpath`、`dwz`、`debugedit`、`help2man`、`libjansson-dev` 等仍缺（见 4.4）。
- 不需要 `debhelper`（`debian/rules` 直接手工构建/安装，未使用 `dh_*`）。

#### gcc-13 `13.3.0-6ubuntu2~24.04.2`

- `debian/rules.conf`：`any_archs` 包含 `loong64`；`debian/control` 中 `gcc-13-loongarch64-linux-gnu` 等二进制为 `Architecture: loong64`；`gcc-13`、`gcc-13-base` 等为 `Architecture: any`。
- 交叉构建设定：当 `DEB_BUILD_GNU_TYPE != DEB_HOST_GNU_TYPE` 且 `DEB_HOST_GNU_TYPE == DEB_TARGET_GNU_TYPE` 时，`build_type = cross-build-native`（见 `debian/rules.defs` 约 208-229 行）。`dpkg-buildpackage -a loong64` 时 `DEB_BUILD_GNU_TYPE=x86_64-linux-gnu`、`DEB_HOST/TARGET_GNU_TYPE=loongarch64-linux-gnu`，正属于该分支。
- 编译器选择：`debian/rules2` 用 wildcard 依次查找 `/usr/bin/$(DEB_HOST_GNU_TYPE)-gcc-13`…`-gcc` 与 `-g++-13`…；本机有 `loongarch64-linux-gnu-gcc-13` 与 `g++-13`，因此不依赖无版本号 wrapper 也能找到（wrapper 仍有助其他包）。
- 目标工具：`SET_TARGET_TOOLS` 设置 `CC_FOR_TARGET=loongarch64-linux-gnu-gcc-13`、`CXX_FOR_TARGET=loongarch64-linux-gnu-g++-13` 等；本机这两个存在。**`loongarch64-linux-gnu-gfortran-13` 未安装**，W2 只构建 C/C++（M1 计划 W2 也只要求 C/C++）。T7 实测发现 `DEB_BUILD_OPTIONS=lang=c,c++` **不会**关闭默认语言（configure 仍启用 `c,c++,fortran,objc,obj-c++`）；应使用 `nolang=fortran,objc,obj-c++`（已修正 `build-w2.sh`，并在 gcc-13 retry3 成功执行）。
- Build-Depends 关键项：`debhelper (>= 9.20141010)`、`gcc-14-base`、`g++-13:native`、`binutils:native`、`libc6-dev`、`libc6-dbg`、`autoconf2.69`、`gperf`、`libisl-dev`、`libmpc-dev`、`libmpfr-dev`、`libgmp-dev`、`texinfo`、`locales-all`、`sharutils`、`dwz`、`patchutils`、`chrpath`、`quilt`、`libgc-dev`、`zlib1g-dev`、`libzstd-dev`、`systemtap-sdt-dev` 等。
- `g++-13:native` 在 amd64 上已装；`gcc-14-base` 的 amd64 版本已装，但 `dpkg-checkbuilddeps -a loong64` 会将其视为 loong64 目标包而报缺失（见 4.5 的环与 `-d` 说明）。
- 需要 `debhelper`（`>= 9.20141010` 即可满足）与 `quilt`；T7 已安装（见 4.4）。

#### gcc-14 `14.2.0-4ubuntu2~24.04.2`（可选，W2 不强制）

- `any_archs` 含 `loong64`，`gcc-14-loongarch64-linux-gnu` 等声明为 `loong64`；`gcc-14-base` 为 `Architecture: any`。
- 本机已装交叉 `loongarch64-linux-gnu-gcc-14`，但**未装 `g++-14-loongarch64-linux-gnu`**；`gcc-14` 的 rules 对 `CXX` 会回退到已有的 `g++-13`（待验证是否能顺利完成构建）。
- 宿主**未装原生 `g++-14`、`gnat-14`、`gdc-14`、`cargo`** 等 Build-Depends；完整 gcc-14 构建的宿主工具缺口比 gcc-13 更大。
- W2 里 gcc-14 的主要价值是提供 `gcc-14-base`（给 gcc-13 的声明依赖）或在严格顺序下先构建完整 gcc-14；建议列为可选项，不阻塞首轮 gcc-13 C/C++ 产物。

#### glibc `2.39-0ubuntu8.14`（**发现阻塞性打包缺口**）

- 本地解包检查：`debian/rules.d/control.mk` 的 `libc6_archs` 为
  `amd64 arc arm64 armel armhf hppa i386 m68k ...`，**不含 `loong64`**；`debian/control` 中 `libc6`、`libc6-dev` 等的 `Architecture` 列表同样不含 `loong64`。
- 因此，**不打补丁直接 `dpkg-buildpackage -a loong64` 无法产生 loong64 的 libc6/libc6-dev .deb**。
- 修复：使用 lead 已采纳的 `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch` 在 `libc6_archs` 中加入 `loong64`，然后重新生成 `debian/control`（T1 旧副本 `scripts/bootstrap/patches/glibc-loong64-arch.patch` 已弃用，不再使用）。T7 glibc stage1 已用正式补丁成功构建（见 4.4.2）。此前在临时副本上验证过：
  - 补丁可干净应用（无 fuzz）；
  - `DEB_HOST_ARCH=loong64 DEB_GCC_VERSION=-13 debian/rules debian/control` 成功；
  - 生成的 `debian/control` 有 4 处 `Architecture` 行含 `loong64`。
  - 证据：[toolchain-glibc-control-check.log](../../reports/work/toolchain-glibc-control-check.log)。
  - **没有执行完整 glibc 构建**，不能声称补丁足以完成 W2。
- 编译器选择：`debian/rules` 中 `CC = $(DEB_HOST_GNU_TYPE)-gcc$(DEB_GCC_VERSION)`、`CXX = ...-g++$(DEB_GCC_VERSION)`；本机没有无版本号 `loongarch64-linux-gnu-gcc`，但支持 `DEB_GCC_VERSION=-13`，因此 glibc 构建用 `DEB_GCC_VERSION=-13`（或 wrapper PATH）。
- 内核头文件：`debian/sysdeps/linux.mk` 在 `DEB_HOST_GNU_TYPE != DEB_BUILD_GNU_TYPE` 时设置 `LINUX_HEADERS := /usr/$(DEB_HOST_GNU_TYPE)/include`（本机即 `/usr/loongarch64-linux-gnu/include`，由 `linux-libc-dev-loong64-cross` 提供）。`mkincludedir` 对缺失头文件还有回退到 `/usr/include/$(DEB_HOST_MULTIARCH)` 或 `/usr/include` 的逻辑——存在宿主头文件混入风险，需在构建日志中检查配置与编译实际用了哪些头。
- stage1：`DEB_BUILD_PROFILES=stage1` 时只构建 `libc6-dev` 等少数包，并自动加 `nocheck`；stage2：构建 `libc6`、`libc-bin`、`libc6-dev`、`libc6-dbg`、`locales` 等完整集合（`libc-devtools` 在 stage2 被排除）。`libc6-dev` 的 `Depends: libc6 <!stage1>, libc-dev-bin (= ...)` 意味着 stage1 产物的依赖在 bootstrap 中仍需用 `--force-depends`/后续 stage2 修复。
- glibc 的 `libc6-dev` 在 stage1 的包列表里；`stage2` 需要重新在独立源码树构建，不能复用 stage1 的构建目录（脚本为两个 stage 分别解包到独立目录）。
- Build-Depends 里 `binutils-for-host (>= 2.38)`、`linux-libc-dev`（loong64）、`libc6-dbg` 等在 amd64 归档中无法按 loong64 目标满足；`dpkg-checkbuilddeps -a loong64` 会报缺失（见 4.3）。实际可用的是已安装的交叉 `binutils-loongarch64-linux-gnu` 和 `linux-libc-dev-loong64-cross`，因此草案在验证阶段用 `-d` 跳过 Build-Depends 检查——**必须记录这是偏差**。
- 非 stage 构建默认启用 `--with-selinux --enable-systemtap`，stage1/stage2 不启用；因此 W2 用 stage profiles 可避开部分目标架构开发头文件依赖。

#### linux（仅说明，不属于 W2 构建）

- W2 的 `linux-libc-dev` 最终必须由 Ubuntu `linux` 源码构建（`Architecture` 字段仍不含 loong64，M0 已记录），属于 W5；W2 暂用 `linux-libc-dev-loong64-cross 6.8.0-39.39cross1` 作为头文件输入，不放宽最终要求。

### 4.3 `dpkg-checkbuilddeps` 实测输出（未安装任何这些包）

命令：

```bash
cd data/processed/sources/w2/<source>
DEB_BUILD_PROFILES="cross nocheck nodoc" dpkg-checkbuilddeps -a loong64
# 以及宿主视角
dpkg-checkbuilddeps -a amd64 -P nocheck,nodoc
```

完整输出：[toolchain-checkbuilddeps.log](../../reports/work/toolchain-checkbuilddeps.log)。摘要：

| 源码包 | `-a loong64` 关键未满足项（`nocheck nodoc`） | 宿主侧 (`-a amd64`) 关键缺口 |
|---|---|---|
| binutils | `texinfo` `dejagnu` `quilt` `chrpath` `dwz` `debugedit` `zlib1g-dev` `help2man` `libjansson-dev` `libzstd-dev` | `texinfo` `dejagnu` `quilt` `chrpath` `dwz` `debugedit` `help2man` `libjansson-dev` |
| gcc-13 | `debhelper` `libc6-dev`（loong64 目标）`libc6-dbg` `autoconf2.69` `gcc-14-base`（loong64 目标）`dwz` `patchutils` `libzstd-dev` `zlib1g-dev` `systemtap-sdt-dev` `gperf` `texinfo` `locales-all` `sharutils` `libisl-dev` `libmpc-dev` `libmpfr-dev` `libgmp-dev` `chrpath` `quilt` `pkgconf` `libgc-dev` 以及 `<cross>` 的 `g++-13-for-host` 等 | `debhelper` `libc6-dbg` `autoconf2.69` `dwz` `patchutils` `systemtap-sdt-dev` `gperf` `texinfo` `locales-all` `sharutils` `gnat-13:native` `gdc-13:native` `libisl-dev` `libmpc-dev` `libmpfr-dev` `libgmp-dev` `chrpath` `quilt` `libgc-dev` 等（含 amd64 专属 multilib 项） |
| gcc-14 | `debhelper` `libc6-dev`（loong64）`libc6-dbg` `autoconf2.69` `dwz` `patchutils` `gperf` `texinfo` `locales-all` `sharutils` `gnat-14:native` `g++-14:native` `gdc-14:native` `cargo` `libisl-dev` `libmpc-dev` `libmpfr-dev` `libgmp-dev` `chrpath` `quilt` `pkgconf` `libgc-dev` 等 | `debhelper` `libc6-dbg` `autoconf2.69` `dwz` `patchutils` `systemtap-sdt-dev` `gperf` `texinfo` `locales-all` `sharutils` `gnat-14:native` `g++-14:native` `gdc-14:native` `cargo` 等 |
| glibc | `quilt` `debhelper-compat (= 13)` `rdfind` `symlinks` `gperf` `linux-libc-dev`（loong64 目标）`systemtap-sdt-dev` `libaudit-dev` `libcap-dev` `libselinux1-dev` `binutils-for-host`（loong64 目标）`libgd-dev` `perl` `po-debconf` | `quilt` `debhelper-compat (= 13)` `rdfind` `symlinks` `gperf` `systemtap-sdt-dev` `libaudit-dev` `libcap-dev` `binutils-for-host` `po-debconf` 等 |

说明：`-a loong64` 下大量未满足项是因为 amd64 归档没有 loong64 目标架构包（`libc6-dev`、`libc6-dbg`、`gcc-14-base`、`linux-libc-dev`、`binutils-for-host` 等），并非全部需要在宿主安装；`gcc-13` 的 `<cross>` 项只有在启用 `cross` profile 时才生效，而本宿主的 `dpkg-buildpackage`（dpkg 1.22.6ubuntu6.7）没有自动启用 `cross` profile 的证据；草案不启用该 profile，而是用 host 交叉工具 + `-d`。

### 4.4 T7 宿主构建工具安装结果（已完成）

依据 `docs/decisions/0003-m1-package-patch-decisions.md` 第 7 条授权，T7 在宿主 amd64 上安装 W2 所需的最小宿主构建工具集合。安装前执行 `apt-get install -y --no-install-recommends --simulate`，解析结果为 **`0 upgraded, 39 newly installed, 0 to remove and 108 not upgraded`**，没有升级/删除关键系统包；随后执行真实安装（退出码 0）。

```bash
apt-get install -y --no-install-recommends \
  debhelper quilt texinfo autoconf2.69 gperf help2man dwz debugedit patchutils chrpath \
  libgc-dev libisl-dev libmpc-dev libmpfr-dev libgmp-dev libjansson-dev \
  sharutils locales-all po-debconf rdfind symlinks
```

- 显式安装（22 个，版本以 `dpkg-query` 为准）：
  `debhelper 13.14.1ubuntu5`、`quilt 0.67+really0.67-4`、`texinfo 7.1-3build2`、`autoconf2.69 2.69-3.1`、`gperf 3.1-1build1`、`help2man 1.49.3`、`dwz 0.15-1build6`、`debugedit 1:5.0-5build2`、`patchutils 0.4.2-1build3`、`chrpath 0.16-2build1`、`libgc-dev 1:8.2.6-1build1`、`libisl-dev 0.26-3build1.1`、`libmpc-dev 1.3.1-1build1.1`、`libmpfr-dev 4.2.1-1build1.1`、`libgmp-dev 2:6.3.0+dfsg-2ubuntu6.1`、`libjansson-dev 2.14-2build2`、`sharutils 1:4.15.2-9`、`locales-all 2.39-0ubuntu8.14`、`po-debconf 1.0.21+nmu1`、`rdfind 1.6.0-1build3`、`symlinks 1.4-4`。
- 其余 17 个为 apt 自动拉入的依赖（如 `autopoint`、`dh-autoreconf`、`dh-strip-nondeterminism`、`diffstat`、`intltool-debian`、`libarchive-zip-perl`、`libdebhelper-perl`、`libfile-stripnondeterminism-perl`、`libgc1`、`libgmpxx4ldbl`、`libsub-override-perl`、`libtext-unidecode-perl`、`libxml-libxml-perl`、`libxml-namespacesupport-perl`、`libxml-sax-base-perl`、`libxml-sax-perl`、`tex-common`、`texinfo-lib`）。
- **未安装**：`libc6-dbg`（可选，未装）、`g++-14`、`gnat-14`、`gdc-14`、`cargo`（按 lead 要求不安装；gcc-14 暂缓）。
- 安装前后 `dpkg-query -W` 快照：`reports/work/toolchain-t7-dpkg-before.tsv`（1,481 行）、`toolchain-t7-dpkg-after.tsv`（1,520 行）；diff：`toolchain-t7-dpkg-diff.txt`（仅 39 行新增，0 行删除）。核对关键包版本前后一致：`libc6`/`libc6-dev`/`libc-bin` 均为 `2.39-0ubuntu8.14`，`gcc-13`/`gcc-13-base` 均为 `13.3.0-6ubuntu2~24.04.2`，`dpkg`/`dpkg-dev` 均为 `1.22.6ubuntu6.7`，`apt` 为 `2.8.4ubuntu0.1`，`binutils` 为 `2.42-4ubuntu2.12`。
- 安装日志：`reports/work/toolchain-t7-install.log`；simulate 日志：`reports/work/toolchain-t7-apt-simulate.log`。
- 说明：这些是**宿主 amd64 构建工具**，不进入最终 loong64 仓库；安装过程触发了 `libc-bin`/`man-db`/`install-info` 的 dpkg trigger，但快照确认 `libc-bin` 版本未变化。

T1 阶段记录的原缺口（历史信息，供追溯）：`debhelper quilt texinfo autoconf2.69 gperf libisl-dev libmpc-dev libmpfr-dev libgmp-dev libjansson-dev chrpath dwz patchutils libgc-dev help2man locales-all sharutils systemtap-sdt-dev libaudit-dev libcap-dev rdfind symlinks po-debconf debugedit libc6-dbg g++-14 gnat-14 cargo`。其中 `systemtap-sdt-dev`、`libaudit-dev`、`libcap-dev` 在 glibc stage1/stage2 下按规则多数被禁用，`libc6-dbg`/`g++-14`/`gnat-14`/`gdc-14`/`cargo` 按 lead 决策暂不安装。

### 4.4.1 W2 binutils 实际构建（lead 直接执行；成功）

- 构建目录：`data/processed/w2-build/binutils/`（gitignored）。构建由 lead 直接执行；`toolchain-eng` 未重复启动同一构建，也未删除该目录。
- 结果：**退出码 0**（`reports/work/toolchain-w2-binutils-retry3.log` 末尾 `EXIT=0`；日志约 2.7MB）。该日志由 `scripts/bootstrap/build-w2.sh --execute --only binutils --jobs 4` 启动，`PATH` 包含 `reports/work/toolchain-cross-bin`，`DEB_BUILD_PROFILES="nocheck nodoc"`、`DEB_BUILD_OPTIONS="nocheck nodoc"`、`dpkg-buildpackage -a loong64 -d -b -uc -us -j4`。
- 产物：`data/processed/w2-build/binutils/` 下共 **20 个 `.deb`**，其中 `Architecture: loong64` 的有 `binutils`、`binutils-common`、`binutils-dev`、`binutils-for-host`、`binutils-loongarch64-linux-gnu`、`binutils-loongarch64-linux-gnu-dbg`、`binutils-multiarch`、`binutils-multiarch-dbg`、`binutils-multiarch-dev`、`libbinutils`、`libbinutils-dbg`、`libctf0`、`libctf0-dbg`、`libctf-nobfd0`、`libctf-nobfd0-dbg`、`libsframe1`、`libsframe1-dbg`；`Architecture: all` 的有 `binutils-doc`、`binutils-for-build`、`binutils-source`。产物 SHA256、`dpkg-deb -f` 元数据、`.changes` 见 `reports/work/toolchain-w2-binutils-artifacts.log`。
- qemu 运行验证：把 `binutils_2.42-4ubuntu2.12_loong64.deb`、`binutils-loongarch64-linux-gnu_..._loong64.deb`、`libbinutils`/`libctf0`/`libctf-nobfd0`/`libsframe1` 解包到 `/tmp/binutils-deb-test`，并把 `lib64/ld-linux-loongarch-lp64d.so.1`、`libc.so.6` 等从 `/usr/loongarch64-linux-gnu/lib` 软链接进该临时 sysroot，运行 `qemu-loongarch64-static -L /tmp/binutils-deb-test .../loongarch64-linux-gnu-as --version`、`ld --version`、`readelf --version` 均输出 `2.42` 且 rc=0。注意：这些目标二进制是动态链接的，直接用 `qemu-loongarch64-static`（不带 `-L`）会因找不到 `/lib64/ld-linux-loongarch-lp64d.so.1` 失败；需要 `-L` 指向含目标 ld.so/libc 的 sysroot。证据：`reports/work/toolchain-w2-binutils-qemu-check.log`。
- 此前失败尝试（保留日志，供追溯）：
  1. `reports/work/toolchain-w2-binutils.log`：`configure: error: Cannot find jansson library`（启用 jansson 时失败；退出码 2）。
  2. `reports/work/toolchain-w2-binutils-retry.log`：同样在 configure/ld 阶段失败（jansson 相关问题；退出码 2）。
  3. `reports/work/toolchain-w2-binutils-retry2.log`：编译通过，但在 `dpkg-shlibdeps` 阶段失败：`cannot find library libc.so.6 needed by ... libopcodes-2.42-system.so` / `ld-linux-loongarch-lp64d.so.1`（目标 loong64 库在宿主默认搜索路径中不可见；`debian/rules:1662: binary-native Error 123`，退出码 2）。
- lead 添加的 binutils bootstrap 偏差补丁（位于 `patches/binutils/`，由 lead 管理，不在 toolchain-eng 写入范围）：
  - `patches/binutils/0001-bootstrap-disable-jansson.patch`：从 `debian/rules.defs` 的 `BINUTILS_BASECONF` 去掉 `--enable-jansson`；原因：M1 首轮没有 loong64 目标 `libjansson-dev`，configure 报 `Cannot find jansson library`；影响：`ld` 不链接 libjansson，M2/M3 需在目标 libjansson 可用后恢复并重建。
  - `patches/binutils/0002-bootstrap-use-bundled-zlib-disable-zstd.patch`：`debian/rules` 的 `CONFARGS` 改为 `--without-system-zlib` 并加 `--without-zstd`；原因：M1 首轮没有 loong64 目标 `zlib1g-dev`/`libzstd-dev`（host 有 amd64 版本，但 loong64 链接失败于 `cannot find -lz`）；影响：使用 binutils 自带 zlib、关闭 zstd 压缩调试段支持，M2/M3 需恢复 `--with-system-zlib` 并重新启用 zstd 后重建。
  - `patches/binutils/README.md` 记录了目的、影响和适用版本。实际构建源码树中已确认 `--enable-jansson` 不存在、`--without-system-zlib`/`--without-zstd` 存在。
- `dpkg-shlibdeps` 目标库搜索路径的构建环境包装器（位于 `reports/work/toolchain-cross-bin/`）：
  - lead 添加：`reports/work/toolchain-cross-bin/dh_shlibdeps` → `exec /usr/bin/dh_shlibdeps -l/usr/loongarch64-linux-gnu/lib "$@"`。
  - toolchain-eng 另加了 `reports/work/toolchain-cross-bin/dpkg-shlibdeps` → `exec /usr/bin/dpkg-shlibdeps -l/usr/loongarch64-linux-gnu/lib "$@"`（与 lead 的包装器目的相同；构建脚本的 PATH 会同时包含该目录，二者叠加不会改变结果）。
  - 说明：这是**构建环境 workaround**，不修改宿主 `/usr` 或源码包；`dpkg-shlibdeps` 找到目标库后使用 `libc6-loong64-cross` 的 shlibs，生成依赖为 `libc6:loong64 (>= 2.39)`（而不是原生 loong64 构建时的 `libc6 (>= 2.39)`），属于 W2 交叉 bootstrap 的已知偏差，需在后续原生重建时消除或确认。
- 首轮 `-d` 偏差（ADR 0003 第 6 条）：binutils 构建跳过 Build-Depends 检查；还叠加了上述 jansson/zlib/zstd 裁剪；这些偏差需在 M2/M3 消除。

### 4.4.2 W2 glibc stage1 实际构建（成功）

- 命令：`scripts/bootstrap/build-w2.sh --execute --only glibc-stage1 --jobs 4`；日志：`reports/work/toolchain-w2-glibc-stage1.log`；**退出码 0**。
- 构建环境：`DEB_BUILD_PROFILES="stage1 nocheck nodoc"`、`DEB_BUILD_OPTIONS="nocheck nodoc"`、`DEB_GCC_VERSION=-13`、`PATH` 包含 `reports/work/toolchain-cross-bin`、`dpkg-buildpackage -a loong64 -d -b -uc -us -j4`。源码：`glibc 2.39-0ubuntu8.14`；构建前已应用正式补丁 `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch`（`debian/rules.d/control.mk` 的 `libc6_archs` 含 `loong64`），并重新生成 `debian/control`（4 处 `Architecture` 行含 `loong64`）。
- 产物：
  - `data/processed/w2-build/glibc-stage1/libc6-dev_2.39-0ubuntu8.14_loong64.deb`，SHA256 `126c6727b1387790c1da1e8e9e2923ae749d91cbd02bb257711167585945b2e9`；
  - `libc6-dev-dbgsym_2.39-0ubuntu8.14_loong64.ddeb`，SHA256 `2b46752b905d290af5c8f883cfc77cf0c6f434c83c05268f468226e0e35778ec`。
  - `dpkg-deb -f`：`Package: libc6-dev`、`Version: 2.39-0ubuntu8.14`、`Architecture: loong64`、`Depends: libc-dev-bin (= 2.39-0ubuntu8.14), linux-libc-dev`（stage1 下 `libc6` 依赖被 `<!stage1>` 排除；`libc-dev-bin` 未在 stage1 构建，是后续 stage2/rootfs 需补齐的依赖）。
  - `.changes`：`Built-For-Profiles: noudeb stage1 nocheck nodoc`，`Architecture: loong64`。
- 日志中的非致命告警：`dpkg-genchanges: warning: package libc-devtools in control file but not in files list`（stage1 不构建该包；记录，不视为失败）。日志中无其他 error/cannot 匹配。
- 证据：`reports/work/toolchain-w2-glibc-stage1-artifacts.log`（产物/元数据/告警摘要）、`reports/work/toolchain-w2-glibc-stage1.log`（完整日志）。
- 注意：stage1 的 `libc6-dev` 依赖 `libc-dev-bin` 和 `linux-libc-dev`，当前尚未安装到任何 rootfs；W3 组装时需与 stage2 产物及内核头文件一起处理，不能把 stage1 产物单独当完整用户空间。

### 4.4.3 W2 gcc-13 实际构建（最终成功；历经多次失败后）

- 最终命令：`scripts/bootstrap/build-w2.sh --execute --only gcc-13 --jobs 4`；最终日志：`reports/work/toolchain-w2-gcc13-retry3.log`；**退出码 0**；**24 个 `.deb`**。
- 最终结果：`gcc-13_13.3.0-6ubuntu2~24.04.2_loong64.deb`、`g++-13_..._loong64.deb`、`cpp-13_..._loong64.deb`、`gcc-13-base_..._loong64.deb`、`libgcc-13-dev_..._loong64.deb`、`libstdc++-13-dev_..._loong64.deb`、`libgccjit-13-dev_..._loong64.deb`、`libstdc++-13-pic_..._loong64.deb`、`libstdc++6-13-dbg_..._loong64.deb`、`gcc-13-plugin-dev_..._loong64.deb` 等；另有 `-for-host`/`-for-build`、`-doc`、`-source`、`-locales` 等 all/loong64 包。完整列表、SHA256、`dpkg-deb -f` 元数据见 `reports/work/toolchain-w2-gcc13-artifacts.log`。
- 关键验证：从 `cpp-13-loongarch64-linux-gnu`/`g++-13-loongarch64-linux-gnu` 解包出的 `cc1`/`cc1plus` 为 `ELF 64-bit LSB executable, LoongArch`，`readelf -d` 的 NEEDED 为 `libmpc.so.3`、`libmpfr.so.6`、`libgmp.so.10`、`libz.so.1`、`libm.so.6`、`libc.so.6`、`ld-linux-loongarch-lp64d.so.1`；**没有** `libisl.so` 依赖（`--without-isl` 生效）。
- 最终使用的 bootstrap 补丁：`patches/gcc-13/0001-bootstrap-target-libs.patch`（由 toolchain-eng 按 lead 决策创建，lead 管理 `patches/gcc-13/`）：
  - 仅在 `build_type=cross-build-native` 时追加：`--with-gmp-include=$(TARGET_SYSROOT)/usr/include/loongarch64-linux-gnu`、`--with-gmp-lib=$(TARGET_SYSROOT)/usr/lib/loongarch64-linux-gnu`、`--with-mpfr-include=$(TARGET_SYSROOT)/usr/include`、`--with-mpfr-lib=...`、`--with-mpc-include=...`、`--with-mpc-lib=...`、`--without-isl`、`--without-system-zlib`；
  - 并把 `CONFARGS += --with-system-zlib` 改为仅非 `cross-build-native` 时追加，确保最终 configure 命令行**只有** `--without-system-zlib`（之前 retry2 中 `--with-system-zlib` 后置覆盖了 `--without-system-zlib`，导致 `gcov` 链接 `-lz` 失败）。
- 实际 configure 关键参数：`--build=x86_64-linux-gnu --host=loongarch64-linux-gnu --target=loongarch64-linux-gnu`、`--enable-languages=c,c++`（通过 `nolang=fortran,objc,obj-c++` 去掉 Fortran/ObjC）、`--without-isl`、`--without-system-zlib`、`--enable-multiarch`、`--disable-multilib`；`DEB_BUILD_PROFILES="nocheck nodoc"`、`DEB_BUILD_OPTIONS="nocheck nodoc nolang=fortran,objc,obj-c++"`、`TARGET_SYSROOT=data/processed/w2-build/target-sysroot`。
- 失败/重试历史（保留日志，供追溯）：
  1. `toolchain-w2-gcc13.log`（退出码 2，configure）：缺少目标架构 GMP/MPFR/MPC 头文件/库（`gmp.h: No such file or directory`，`configure: error: Building GCC requires GMP 4.2+, MPFR 3.1.0+ and MPC 0.8.0+.`）。原因：宿主只有 amd64 的 libgmp-dev 等；交叉 sysroot 没有 loong64 gmp/mpfr/mpc。
  2. 临时错误方向（lead 先建议 `--with-gmp-include=/usr/include/x86_64-linux-gnu`，后确认方向错误）：该补丁与 rules2 修改已撤销，未用于最终构建；相关文件已删除/恢复。
  3. `toolchain-w2-gcc13-retry.log`：仍缺少目标库；`DEB_BUILD_OPTIONS=lang=c,c++` 没有关闭默认语言（configure 仍为 `c,c++,fortran,objc,obj-c++`），改为 `nolang=fortran,objc,obj-c++`。
  4. `toolchain-w2-gcc13-retry2.log`（退出码 2，build 阶段）：使用 target-sysroot 后 configure 已通过（`checking for the correct version of gmp.h... yes`、`mpfr.h... yes`、`mpc.h... yes`），编译到 `gcov` 链接时 `cannot find -lz`（因为 `--with-system-zlib` 后置覆盖 `--without-system-zlib`）；同时 lead 观察到 fixincludes/libiberty.a 的顺序问题（手动 `make -C build/libiberty` 可生成）。日志保留；未用该构建树继续 packaging。
  5. `toolchain-w2-gcc13-retry3.log`：修正 zlib 条件后成功，退出码 0。
- 仍存在的 bootstrap 偏差（需 M2/M3 消除或确认）：
  - `dpkg-buildpackage -d` 跳过 Build-Depends 检查（gcc-13 声明依赖 `gcc-14-base` 等）；`gcc-14` 未构建。
  - 使用 target-sysroot 中的 loong64 gmp/mpfr/mpc；`--without-isl`、`--without-system-zlib`（bundled zlib）属于首轮裁剪；后续若需完整 graphite/system-zlib，应恢复相应选项并重建。
  - 目标 gcc-13 的 `cc1`/`cc1plus` 仍动态依赖 `libz.so.1`（即使 `--without-system-zlib`，GCC 自带 zlib 仍以共享库形式链接）；rootfs 需提供 `libz`（已构建 target zlib1g）。
  - gcc-13 的 `g++-13`/`libstdc++-13-dev` 已构建；Fortran/ObjC/Ada/Go 等语言未构建（`nolang`）。
  - 构建日志中有 `Doxygen 1.7.0 not found`（libstdc++ 文档生成被忽略）、`bits/largefile-config.h` 的 ignored error 等非致命输出；需在后续审计中确认无影响。
- 验收：`gcc-13` 的 loong64 `.deb` 已产出；**尚未用该原生 gcc-13 在 rootfs 中编译运行 hello**（W3 验证项；当前 hello 用宿主官方交叉工具链验证）。

### 4.4.4 W2 glibc stage2 实际构建（成功）

- 命令：`scripts/bootstrap/build-w2.sh --execute --only glibc-stage2 --jobs 4`；日志：`reports/work/toolchain-w2-glibc-stage2.log`；**退出码 0**。
- 构建环境：`DEB_BUILD_PROFILES="stage2 nocheck nodoc"`、`DEB_BUILD_OPTIONS="nocheck nodoc"`、`DEB_GCC_VERSION=-13`、`PATH` 包含 `reports/work/toolchain-cross-bin`、`dpkg-buildpackage -a loong64 -d -b -uc -us -j4`；源码 `glibc 2.39-0ubuntu8.14`，使用正式补丁 `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch` 并重新生成 `debian/control`。
- 产物（9 个 `.deb`）：`libc6_2.39-0ubuntu8.14_loong64.deb`、`libc-bin_..._loong64.deb`、`libc-dev-bin_..._loong64.deb`、`libc6-dev_..._loong64.deb`、`libc6-dbg_..._loong64.deb`、`nscd_..._loong64.deb`、`locales_..._all.deb`、`glibc-doc_..._all.deb`、`glibc-source_..._all.deb`。产物 SHA256/元数据：`reports/work/toolchain-w2-glibc-stage2-artifacts.log`。
- `.changes`：`Built-For-Profiles: noudeb stage2 nocheck nodoc`，`Architecture: all loong64`。
- 日志中的非致命告警仅见 `dpkg-source` 签名无法验证（无公钥）以及 `dpkg-genchanges` 相关提示；未发现构建 error。stage2 的 `libc6-dev` 与 stage1 的 `libc6-dev` 版本相同（2.39-0ubuntu8.14），stage2 包含 `libc-dev-bin` 等 stage1 缺失的依赖包。
- 注意：`gcc-13` 是原生 loong64 编译器；glibc stage2 仍由宿主交叉 `loongarch64-linux-gnu-gcc-13` 编译（脚本使用 `DEB_GCC_VERSION=-13`），不是由新构建的原生 gcc-13 编译；后者应在 W3 rootfs 中用于原生重建验证。

### 4.4.5 W2 目标架构依赖库构建（gmp/mpfr4/mpclib3/isl/zlib；已完成）

为解决 gcc-13 缺少 loong64 目标 GMP/MPFR/MPC（及 ISL/zlib）的问题，按 lead 授权从 Ubuntu Noble 源码交叉构建以下 5 个目标库（不使用 Debian 二进制），全部产物放 `data/processed/w2-build/target-libs/<pkg>/`，并解包到 `data/processed/w2-build/target-sysroot/`（不安装到宿主 `/usr`）。构建命令统一为 `dpkg-buildpackage -a loong64 -d -b -uc -us -j4`，使用 `PATH=reports/work/toolchain-cross-bin:$PATH`；构建目标库时设置 `TARGET_SYSROOT`、`DEB_CPPFLAGS_APPEND`、`DEB_LDFLAGS_APPEND` 指向 target-sysroot。

| 源码包 | 版本 | 构建日志 | 结果 | 主要产物（loong64） |
|---|---|---|---|---|
| `gmp` | `2:6.3.0+dfsg-2ubuntu6.1` | `reports/work/toolchain-w2-target-gmp.log` | 退出码 0 | `libgmp10`、`libgmp-dev`、`libgmp3-dev`、`libgmpxx4ldbl`（另有 `libgmp10-doc` all） |
| `mpfr4` | `4.2.1-1build1.1` | `reports/work/toolchain-w2-target-mpfr4-retry3.log` | 退出码 0 | `libmpfr6`、`libmpfr-dev`（另有 `libmpfr-doc` all） |
| `mpclib3` | `1.3.1-1build1.1` | `reports/work/toolchain-w2-target-mpclib3.log` | 退出码 0 | `libmpc3`、`libmpc-dev` |
| `isl` | `0.26-3build1.1` | `reports/work/toolchain-w2-target-isl-retry.log` | 退出码 0 | `libisl23`、`libisl-dev` |
| `zlib` | `1:1.3.dfsg-3.1ubuntu2.3` | `reports/work/toolchain-w2-target-zlib-retry3.log` | 退出码 0 | `zlib1g`、`zlib1g-dev`、`libminizip1t64`、`libminizip-dev`、`minizip` |

- 源码下载/校验：`data/raw/w2/target-libs/`（15 个文件，`download-sha256-check.log` 全部 OK；来源版本取自 `noble-updates`/`noble-security` Sources 索引，记录在 `data/raw/ubuntu/target-libs-source-info.json`）。
- 产物 SHA256/元数据：`reports/work/toolchain-w2-target-libs-artifacts.log`（汇总）以及各包单独的 `toolchain-w2-target-*-artifacts.log`。
- target-sysroot 关键路径：`usr/include/loongarch64-linux-gnu/gmp.h`、`usr/include/mpfr.h`、`usr/include/mpc.h`、`usr/include/isl/`、`usr/include/zlib.h`；库在 `usr/lib/loongarch64-linux-gnu/`（`libgmp.so*`、`libmpfr.so*`、`libmpc.so*`、`libisl.so*`、`libz.so*`）。
- 构建过程中需要的 bootstrap 偏差补丁（toolchain-eng 添加，保存在 `scripts/bootstrap/patches/`，未修改 `patches/glibc`）：
  - `scripts/bootstrap/patches/zlib-bootstrap-cross-minizip.patch`：zlib 打包中的 `contrib/minizip` 原先用宿主 `gcc` 构建（会产出 x86_64 对象并导致 `dh_strip` 失败）；补丁改为 `CC=$(DEB_HOST_GNU_TYPE)-gcc`、加 `--host/--build` 并给 minizip LDFLAGS 加 `-Wl,-rpath-link,$(CURDIR)`，使 minizip 也用 loong64 目标库交叉构建。
  - `scripts/bootstrap/patches/mpfr4-bootstrap-nodoc.patch`：mpfr4 的 `binary-indep` 无条件依赖 `build-doc`，而宿主没有 texlive，`make pdf` 失败；补丁在 `DEB_BUILD_OPTIONS` 含 `nodoc` 时跳过 `build-doc`（仅构建二进制/开发包，文档包仍生成但不含 PDF/HTML；属于 M1 临时偏差）。
- 其他说明：
  - `mpfr4`、`mpclib3`、`isl` 的 `dh_shlibdeps` 需要找到 target-sysroot 中的 `libgmp`/`libmpfr`/`libisl`，但宿主 dpkg 数据库没有这些目标包的 shlibs；在 `reports/work/toolchain-cross-bin/target-shlibs.local` 中提供了 shlibs 覆盖（`libgmp 10 libgmp10 (>= 2:6.3.0+dfsg)`、`libmpfr 6 libmpfr6 (>= 4.2.1)`、`libmpc 3 libmpc3 (>= 1.3.1)`、`libisl 23 libisl23 (>= 0.26)`、`libz 1 zlib1g (>= 1:1.2.3.3.dfsg-1)`）。
  - `reports/work/toolchain-cross-bin/dpkg-shlibdeps` 和 `dh_shlibdeps` 包装器已扩展：当 `TARGET_SYSROOT` 设置时追加 `-l$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu`；`dpkg-shlibdeps` 还通过 `-L .../target-shlibs.local` 提供上述 shlibs 覆盖。该修改在 lead 原有 `dh_shlibdeps` 包装器基础上追加，属于构建环境 workaround，不修改宿主 `/usr`。
  - `zlib` 第一次构建失败于 `contrib/minizip` 使用宿主 gcc + `dh_strip`；第二次失败于 minizip configure 不能运行交叉编译产物；第三次（加 `--host/--build`）失败于 minizip 链接时找不到 `libz.so.1`（`-rpath-link` 缺失）；第四次（加 `-Wl,-rpath-link,$(CURDIR)`）成功，退出码 0。前三次日志保留为 `toolchain-w2-target-zlib*.log`。
  - `mpfr4` 第一次失败于 `build-doc` 缺 texlive；第二次失败于 `dh_shlibdeps` 找不到 `libgmp.so.10`；第三次成功，退出码 0。
  - `isl` 第一次失败于 `dh_shlibdeps` 找不到 `libgmp.so.10`；第二次成功，退出码 0。
  - `gmp` 与 `mpclib3` 首次构建即成功。
  - 这些目标库是 M1 bootstrap 输入；最终仍需在原生 rootfs 中按 Ubuntu Noble 正式构建/重建，且 zlib/mpfr4 的 bootstrap 偏差需在 M2/M3 消除。

### 4.5 已知环与破解方式

| 环/顺序约束 | 事实（本次核对） | 破解/处理 |
|---|---|---|
| `gcc-13 -> gcc-14-base`（`gcc-14` 源码产出） | `gcc-13` 的 `debian/control` Build-Depends 含 `gcc-14-base`；`gcc-14` 的 control 本身不依赖 `gcc-13`，因此是“先 gcc-14 → 后 gcc-13”的顺序约束。 | W2 首轮按 ADR 0003 用 `dpkg-buildpackage -d` 跳过该声明依赖，gcc-13 已成功构建（见 4.4.3）；`gcc-14` 未构建。后续严格路线需补建 `gcc-14-base:loong64` 或完整 gcc-14，并消除该偏差。 |
| `glibc -> binutils + linux-libc-dev` | glibc `Build-Depends` 要求 `binutils-for-host` 和 loong64 的 `linux-libc-dev`；本机有 `binutils-loongarch64-linux-gnu` 和 `linux-libc-dev-loong64-cross`，但没有 loong64 的 `libc6-dev`/`linux-libc-dev` 包。 | 首轮用交叉 binutils（已装）与交叉内核头文件（`/usr/loongarch64-linux-gnu/include`）；按顺序先构建 binutils，glibc stage1 再 gcc-13，然后 stage2（均已成功，见 4.4.1/4.4.2/4.4.3/4.4.4）；最终 `linux-libc-dev` 由 W5 的 Ubuntu `linux` 源码构建替换。 |
| glibc 打包本身缺 loong64 | `libc6_archs` 与 `debian/control` 缺 `loong64`（本次核对） | 使用 lead 已采纳的 `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch`，重新生成 `debian/control`；W2 stage1 已用该补丁成功构建（见 4.4.2）。 |
| `dpkg <-> perl <-> debhelper` 及最小集合 15 个源码包 SCC | M0 已记录：`bzip2, debhelper, dpkg, libmd, libselinux, libsepol, libxcrypt, libzstd, lz4, ncurses, pcre2, perl, pkgconf, xz-utils, zlib`；完整 Build-Depends 闭包不能拓扑排序。 | W2 只构建工具链包，**`dpkg`/`perl`/`debhelper` 由宿主 amd64 提供**（T7 已安装 `debhelper`）。W3/W4 在 rootfs 中再用 `stage1`/`nocheck`/`nodoc`、宿主 `:any`/`:native` 工具、`Architecture: all` 种子包（验证内容、记录来源）破环；不解完整闭包图。 |
| `systemd <-> util-linux`、`apt -> systemd` | M0 结论；`apt`/`chrony` 的 `libseccomp-dev` 架构列表排除 loong64。 | 属于 W3/W4/W6；交叉阶段先 `-d` 跳过目标 build-deps，后续用 stage1 profile/裁剪 Build-Depends；libseccomp 补丁由 T3 准备。 |
| `gcc-13` 内部/宿主工具链 | `gcc-13:native`、`g++-13:native`、`binutils:native` 等 `:native` 依赖在 amd64 宿主上已装；`gcc-14-base` 的 amd64 版本已装，但 `-a loong64` 检查会按目标架构要求。 | 交叉构建时 `:native` 解析为 amd64，直接使用宿主包；目标架构的 `gcc-14-base` 用严格路线或 `-d` 处理。 |

### 4.6 W2 实际构建顺序与命令（全部成功；gcc-14 未执行）

以下命令按“从仓库根目录开始”编写，为 T7 最终成功路径的可复现版本；实际 T7 使用 `-j4`，binutils 由 lead 执行并应用 `patches/binutils/0001`、`0002`，gcc-13 使用 `patches/gcc-13/0001-bootstrap-target-libs.patch` 与 `TARGET_SYSROOT`，各步日志与产物见 4.4。`*.deb` 落在对应步的 `$W2ROOT/<step>/` 目录。

**步骤 0：前置条件**

```bash
cd /data/dsh/ubuntu-loongarch64
scripts/bootstrap/check-host.sh                  # 应为 PASS
scripts/bootstrap/make-cross-wrappers.sh         # 只写 reports/work/toolchain-cross-bin/
export PATH="$PWD/reports/work/toolchain-cross-bin:$PATH"
export W2ROOT="$PWD/data/processed/w2-build"
export TARGET_SYSROOT="$W2ROOT/target-sysroot"
mkdir -p "$W2ROOT"
```

前提：lead 已授权 4.4 的宿主工具安装；glibc 补丁已按 4.5 处理；所有源码已由 `fetch-w2-sources.sh` 下载并校验。

**步骤 1：binutils（原生 loong64）**

```bash
dpkg-source -x data/raw/w2/binutils_2.42-4ubuntu2.12.dsc "$W2ROOT/binutils/src"
(
  cd "$W2ROOT/binutils/src"
  env PATH="$PATH" DEB_BUILD_PROFILES="nocheck nodoc" DEB_BUILD_OPTIONS="nocheck nodoc" \
    dpkg-buildpackage -a loong64 -d -b -uc -us -j"$(nproc)" \
    2>&1 | tee "/data/dsh/ubuntu-loongarch64/reports/work/toolchain-w2-binutils.log"
)
```

- 实际产物（T7 已生成，见 4.4.1）：`binutils_2.42-4ubuntu2.12_loong64.deb`（元包）、`binutils-loongarch64-linux-gnu_2.42-4ubuntu2.12_loong64.deb`、`binutils-common_..._loong64.deb` 等 20 个 `.deb`；lead 构建时先应用了 `patches/binutils/0001-bootstrap-disable-jansson.patch` 与 `0002-bootstrap-use-bundled-zlib-disable-zstd.patch`，最终日志为 `toolchain-w2-binutils-retry3.log`。
- Gate：`dpkg-deb -I` 的 `Architecture` 为 `loong64`；`dpkg-deb -c` 含 `/usr/bin/loongarch64-linux-gnu-ld` 等；记录日志与 SHA256。

**步骤 2：glibc stage1（libc6-dev，loong64）**

```bash
dpkg-source -x data/raw/w2/glibc_2.39-0ubuntu8.14.dsc "$W2ROOT/glibc-stage1/src"
(
  cd "$W2ROOT/glibc-stage1/src"
  patch -p1 < /data/dsh/ubuntu-loongarch64/patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch
  env DEB_HOST_ARCH=loong64 DEB_GCC_VERSION=-13 debian/rules debian/control
  grep -q '^Architecture:.*loong64' debian/control
  env PATH="$PATH" DEB_BUILD_PROFILES="stage1 nocheck nodoc" DEB_BUILD_OPTIONS="nocheck nodoc" \
    DEB_GCC_VERSION=-13 \
    dpkg-buildpackage -a loong64 -d -b -uc -us -j"$(nproc)" \
    2>&1 | tee "/data/dsh/ubuntu-loongarch64/reports/work/toolchain-w2-glibc-stage1.log"
)
```

- 实际产物：`libc6-dev_2.39-0ubuntu8.14_loong64.deb`（stage1 只含 dev 子集；依赖关系可能仍引用 `libc6`/`libc-dev-bin`，在正式 rootfs 组装前由 stage2 补齐）；T7 退出码 0。
- Gate：日志中 configure 使用 `/usr/loongarch64-linux-gnu/include` 作为内核/库头文件来源；产物 `Architecture: loong64`；记录编译告警与 `dpkg-gensymbols` 相关输出。

**步骤 3（可选，但严格满足 gcc-13 声明依赖）：gcc-14 / gcc-14-base**

```bash
dpkg-source -x data/raw/w2/gcc-14_14.2.0-4ubuntu2~24.04.2.dsc "$W2ROOT/gcc-14/src"
(
  cd "$W2ROOT/gcc-14/src"
  env PATH="$PATH" DEB_BUILD_PROFILES="nocheck nodoc" \
    DEB_BUILD_OPTIONS="nocheck nodoc nolang=fortran,objc,obj-c++" \
    dpkg-buildpackage -a loong64 -d -b -uc -us -j"$(nproc)" \
    2>&1 | tee "/data/dsh/ubuntu-loongarch64/reports/work/toolchain-w2-gcc14.log"
)
```

- 预期产物：`gcc-14-base_14.2.0-4ubuntu2~24.04.2_loong64.deb`，以及 `gcc-14`/`cpp-14`/`libgcc-14-dev` 等（C/C++）。
- 额外宿主要求：`g++-14`、`gnat-14`、`gdc-14`、`cargo` 等（即使 `lang=c,c++`，`dpkg-checkbuilddeps` 声明里仍有 `gnat-14:native` 等；`-d` 可跳过检查，但实际工具是否需要必须用日志确认）。
- 如果只为 `gcc-14-base`，目前没有找到不构建完整 gcc-14 的官方开关：`with_base_only` 只在 `BACKPORT=true` 下被设置，而 `BACKPORT=true` 又会跳过 `binary-base.mk` 的包含；不建议把它当作可靠方案。首轮可先用 `-d` 跳过 gcc-13 的 `gcc-14-base` 声明依赖并记录风险。

**步骤 4：gcc-13（原生 loong64，C/C++）**

```bash
# 先完成 4.4.5 的目标库构建并解包到 $TARGET_SYSROOT
dpkg-source -x data/raw/w2/gcc-13_13.3.0-6ubuntu2~24.04.2.dsc "$W2ROOT/gcc-13/src"
(
  cd "$W2ROOT/gcc-13/src"
  patch -p1 < /data/dsh/ubuntu-loongarch64/patches/gcc-13/0001-bootstrap-target-libs.patch
  env PATH="$PATH" TARGET_SYSROOT="$TARGET_SYSROOT" \
    DEB_BUILD_PROFILES="nocheck nodoc" \
    DEB_BUILD_OPTIONS="nocheck nodoc nolang=fortran,objc,obj-c++" \
    dpkg-buildpackage -a loong64 -d -b -uc -us -j4 \
    2>&1 | tee "/data/dsh/ubuntu-loongarch64/reports/work/toolchain-w2-gcc13-retry3.log"
)
```

- 实际产物（T7 已生成，见 4.4.3）：`gcc-13_13.3.0-6ubuntu2~24.04.2_loong64.deb`、`gcc-13-base_..._loong64.deb`、`cpp-13_..._loong64.deb`、`g++-13_..._loong64.deb`、`libgcc-13-dev_..._loong64.deb`、`libstdc++-13-dev_..._loong64.deb` 等 24 个 `.deb`。
- 关键验证：configure 的 `--build=x86_64-linux-gnu --host=loongarch64-linux-gnu --target=loongarch64-linux-gnu`；`CC`/`CXX` 为 `loongarch64-linux-gnu-gcc-13`/`g++-13`；`CC_FOR_TARGET`/`CXX_FOR_TARGET` 正确；产物 `Architecture: loong64`。
- 可能的失败点：`gcc-14-base` 声明依赖被跳过、宿主缺工具、目标 gfortran 未安装（已用 `nolang=...` 规避）、构建期间 xgcc 的 sysroot 解析、`libc6-dev` 目标头文件来源（交叉包 vs 新构建的 libc6-dev）——均需以真实日志确认。**T7 实际结果：gcc-13 最终在目标库 + `patches/gcc-13/0001-bootstrap-target-libs.patch` + `--without-isl`/bundled zlib + `nolang=...` 下成功（见 4.4.3）；gcc-14 未执行。**

**步骤 5：glibc stage2（libc6、libc-bin 等）**

```bash
dpkg-source -x data/raw/w2/glibc_2.39-0ubuntu8.14.dsc "$W2ROOT/glibc-stage2/src"
(
  cd "$W2ROOT/glibc-stage2/src"
  patch -p1 < /data/dsh/ubuntu-loongarch64/patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch
  env DEB_HOST_ARCH=loong64 DEB_GCC_VERSION=-13 debian/rules debian/control
  grep -q '^Architecture:.*loong64' debian/control
  env PATH="$PATH" DEB_BUILD_PROFILES="stage2 nocheck nodoc" DEB_BUILD_OPTIONS="nocheck nodoc" \
    DEB_GCC_VERSION=-13 \
    dpkg-buildpackage -a loong64 -d -b -uc -us -j"$(nproc)" \
    2>&1 | tee "/data/dsh/ubuntu-loongarch64/reports/work/toolchain-w2-glibc-stage2.log"
)
```

- 实际产物：`libc6_2.39-0ubuntu8.14_loong64.deb`、`libc-bin_..._loong64.deb`、`libc6-dev_..._loong64.deb`、`libc-dev-bin_..._loong64.deb`、`libc6-dbg_..._loong64.deb`、`nscd_..._loong64.deb`、`locales_..._all.deb`、`glibc-doc_..._all.deb`、`glibc-source_..._all.deb`；T7 退出码 0。
- Gate：`dpkg-deb -I` 与 `dpkg-deb -c` 检查；将 stage1/stage2 产物与 binutils/gcc 产物交给 W3 组装 rootfs，在 `qemu-loongarch64-static` chroot 中用**新构建的 gcc-13** 重新编译 hello（W2 的“hello world”最终验收应在该环境完成；当前仅用宿主官方交叉工具链完成了 hello 冒烟）。

**步骤 6：日志与追溯**

- 每个步骤保存完整构建日志到 `reports/work/toolchain-w2-*.log`，记录实际 dpkg-buildpackage 版本、host 工具版本、`DEB_BUILD_PROFILES`/`DEB_BUILD_OPTIONS`、源码 SHA256、产物的 `dpkg-deb -I` 与 SHA256。
- 不要把 `data/raw/`、`data/processed/`、构建产物 `.deb` 提交进 Git。

`scripts/bootstrap/build-w2.sh` 是上述步骤的可复用脚本（默认 `--dry-run`；`--execute` 需授权）；T7 已实际执行 `--only binutils`（lead）、`--only glibc-stage1`、`--only gcc-13`、`--only glibc-stage2`，均成功（gcc-13 的最终日志为 `toolchain-w2-gcc13-retry3.log`）；dry-run 日志保留在 [toolchain-w2-dryrun.log](../../reports/work/toolchain-w2-dryrun.log)。

### 4.7 W2 验收结果

| 验收项 | 证据 | 当前状态 |
|---|---|---|
| binutils loong64 `.deb` 生成，含 `binutils-loongarch64-linux-gnu` 原生包 | `dpkg-deb -f`/`-c` + 日志 | **已通过**（退出码 0；20 个 `.deb`；as/ld/readelf 在 qemu 下 rc=0） |
| glibc stage1 `libc6-dev` loong64 `.deb` 生成（补丁已应用） | `dpkg-deb -f` + control 含 loong64 | **已通过**（退出码 0；`libc6-dev_2.39-0ubuntu8.14_loong64.deb`） |
| gcc-13 C/C++ loong64 `.deb` 生成 | `dpkg-deb -f`/`-c` + 构建日志 | **已通过**（退出码 0；24 个 `.deb`；`cc1`/`cc1plus` 为 LoongArch ELF；见 4.4.3） |
| glibc stage2 `libc6`/`libc-bin` 生成 | `dpkg-deb -f`/`-c` | **已通过**（退出码 0；9 个 `.deb`，含 `libc6`/`libc-bin`/`libc6-dev`/`libc-dev-bin`/`libc6-dbg`/`nscd`；见 4.4.4） |
| 用新构建的 gcc-13 编译并运行 hello | W3 rootfs + qemu chroot | **已通过（2026-12-27）**：`scripts/test/qemu-chroot-w3.sh` 在 rootfs-w3 中编译并运行 hello，输出 `hello from W3 chroot native gcc`，`chroot_rc=0`；日志 `reports/work/qemu-chroot-w3.log`，详见 `docs/work/w3-rootfs.md` |
| W2 产物可追溯（源码/补丁/命令/日志/SHA256） | 日志与 manifest | **已完成**（各包日志/产物 SHA256/元数据/补丁均已记录；见 4.4.1–4.4.5 与第 7 节） |

---

## 4.8 原生 gcc-13 冒烟验证（qemu-user）

- 脚本：`scripts/bootstrap/verify-native-gcc.sh`
- 测试根：`data/processed/native-gcc-test/`（gitignored）
- 结果：使用交叉构建出的 `gcc-13`（LoongArch ELF）在 `qemu-loongarch64-static` 下
  编译并运行 hello，输出 `hello from built loong64 gcc`，退出码 0；`gcc --version`
  输出 `13.3.0-6ubuntu2~24.04.2`。
- 测试根由 W2 产物（gcc-13、binutils、glibc stage2、目标库）解包组装，并补入
  交叉工具链的 loong64 运行时库（libgcc_s/libstdc++/libatomic/libgomp/libitm）。
- 限制：这是 qemu-user 下的工具链冒烟，不是完整 rootfs，不是真机启动，也不是
  dpkg/apt 安装测试；gcc-14 未构建，`-d`/目标库/裁剪偏差仍待 M2/M3 消除。

## 5. 风险与待验证项

| 风险/待验证项 | 说明 | 缓解/下一步 |
|---|---|---|
| glibc loong64 打包补丁的充分性 | T7 已用 `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch` 成功构建 stage1 与 stage2（见 4.4.2/4.4.4）；但构建仍使用宿主交叉 gcc 与 `-d`，且最终需在原生 rootfs 中重建验证 | 保留补丁与日志；W3/W4 在 rootfs 中按严格依赖重建并复核 |
| `gcc-13` `cross-build-native` 真实可行性 | T7 已实测成功：构建了 loong64 目标 gmp/mpfr4/mpclib3/isl/zlib 并放入 target-sysroot，gcc-13 通过 `patches/gcc-13/0001-bootstrap-target-libs.patch` 找到目标 GMP/MPFR/MPC，最终退出码 0（24 个 `.deb`） | 已通过；但使用了 `--without-isl`、`--without-system-zlib`、`-d`、`nolang` 等 bootstrap 偏差；后续 M2/M3 需按完整依赖重建并验证 |
| 宿主头文件/库混入目标编译 | 交叉 gcc `-print-sysroot` 为 `/`，搜索路径含 `/usr/include`、`/usr/lib`；glibc `mkincludedir` 会回退 `/usr/include`；可能把 amd64 头/库带入 loong64 构建 | 检查 `gcc-13 -E -Wp,-v` 的 include 顺序；glibc 构建日志检查 `LINUX_HEADERS` 与实际头文件路径；必要时提取交叉 sysroot 到隔离目录或使用 `WITH_BUILD_SYSROOT`；最终以 rootfs 内原生构建验收 |
| `-d` 跳过 Build-Depends 的偏差 | W2 全程使用 `-d` 跳过目标架构 build-deps 检查（ADR 0003 允许首轮）；gcc-13 的 `gcc-14-base` 声明依赖、glibc 的 `binutils-for-host`/`linux-libc-dev` 等均未按声明满足；产物不是完全按 Debian 依赖图构建 | 已记录每次构建实际使用的宿主工具；LTS 前补做严格依赖审计；需要严格路线时补建 `gcc-14-base`/`linux-libc-dev` 等目标包 |
| `debhelper`/`quilt` 等宿主工具 | T7 已按 lead 授权安装（39 个新包，0 升级、0 删除）；`libc6-dbg`、`g++-14`/`gnat-14`/`gdc-14`/`cargo` 未安装 | 后续如需严格 gcc-14 构建或 `libc6-dbg`，再单独申请授权；不要擅自安装 |
| gcc-13/gcc-14 顺序 | `gcc-13` 声明依赖 `gcc-14-base`（gcc-14 源码产出）；W2 用 `-d` 跳过，gcc-13 已成功；gcc-14 未构建 | 严格路线先构建 gcc-14（host 需 `g++-14` 等）；首轮 `-d` 偏差已由 ADR 0003 接受并记录，后续消除 |
| 源码版本与已装交叉工具链版本不完全一致 | 交叉 `gcc-13`/`g++-13` 为 `13.3.0-6ubuntu2~24.04cross1`（编译器版本 13.3.0）；W2 源码为 `13.3.0-6ubuntu2~24.04.2`；交叉 glibc 为 `2.39-0ubuntu8.2cross1`，W2 glibc 为 `2.39-0ubuntu8.14` | 同一 upstream/major 版本；记录差异；后续用 W2 产物在 rootfs 中自举验证，避免 ABI 推断 |
| Fortran/ObjC/Ada/Go 未构建 | W2 只构建 C/C++（实际使用 `nolang=fortran,objc,obj-c++`；`lang=c,c++` 不会关闭默认语言）；目标交叉 gfortran 等未装 | 与 M1 W2 验收一致；如需要完整语言支持，后续授权安装交叉编译器或扩展 W4 |
| qemu-user 与硬件混淆 | qemu 仅验证用户态二进制；当前未启动任何 loong64 内核/系统 | 明确标注“仅 W1 冒烟通过”；真机/内核验证留待 W5/W7 |
| `linux-libc-dev` 最终来源 | W2 用 `linux-libc-dev-loong64-cross 6.8.0-39.39cross1`；Ubuntu `linux` 源码的 `Architecture` 仍不含 loong64 | W5 按 M0 计划补内核配置/打包；W2 不降低最终要求 |
| W2 构建耗时与磁盘 | T7 实测 gcc-13 约 40 分钟（-j4，含重试），glibc stage1/stage2 各数分钟，目标库数分钟；日志与构建树占用数 GB；宿主 7GiB 内存下 `-j4` 未 OOM | 保持 `-j4` 或按可用内存调整；构建目录与日志保留在 gitignored 的 `data/processed/w2-build/` 与 `reports/work/`；不要在共享宿主并发跑多个大型构建 |
| 无 `deb-src` 的 apt 配置 | 本机 apt 源没有源码索引；本次通过 mirrors 直接下载 `.dsc`/tar 并校验 | W2 脚本固定 URL+SHA256，避免依赖 apt source；后续可考虑在专用构建机配置 deb-src，但不改宿主 `/etc` |

---

## 6. 下一步建议（向 lead 请求决策）

1. **W2 宿主构建工具已安装**（T7，见 4.4）：39 个新包、0 升级、0 删除；`libc6-dbg`、`g++-14`/`gnat-14`/`gdc-14`/`cargo` 按 lead 决策未安装。
2. **glibc loong64 打包补丁已采纳**：以 `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch` 为准；后续 glibc 构建须使用该正式补丁，不再使用 `scripts/bootstrap/patches/` 旧副本。
3. **W2 已全部成功**（binutils、glibc stage1、目标库、gcc-13、glibc stage2；gcc-14 暂缓）。下一步是 W3：组装最小 rootfs（使用 W2 的 libc6/libc6-dev/libc-bin、gcc-13、binutils 等产物，配合内核头文件/`linux-libc-dev` 的 W5 构建），在 `qemu-loongarch64-static` chroot 中用新构建的原生 gcc-13 编译并运行 hello。
4. 记录并后续消除 bootstrap 偏差：`-d` 跳过 Build-Depends、`gcc-13` 的 `--without-isl`/`--without-system-zlib`、目标库（gmp/mpfr4/mpclib3/isl/zlib）与 zlib/mpfr4 打包补丁、`target-shlibs.local`/包装器；M2/M3 需按完整依赖重建并验证。
5. 同步修正 M1 计划/设计文档中的交叉命令示例：`loongarch64-linux-gnu-gcc` → `loongarch64-linux-gnu-gcc-13`（或经 wrapper 目录）；该修改涉及其他文档，需 lead 安排。
6. 仍待用户/lead 提供：龙芯 openEuler 服务器的 SSH/虚拟化接入和硬件信息（ADR 0005）；
   真机验证不等同于本次 QEMU 冒烟。

---

## 7. 文件清单（本次产出）

| 路径 | 说明 |
|---|---|
| [docs/work/toolchain.md](toolchain.md) | 本文档 |
| [scripts/bootstrap/README.md](../../scripts/bootstrap/README.md) | 脚本目录说明、状态与限制 |
| [scripts/bootstrap/check-host.sh](../../scripts/bootstrap/check-host.sh) | 宿主只读检查（已执行） |
| [scripts/bootstrap/make-cross-wrappers.sh](../../scripts/bootstrap/make-cross-wrappers.sh) | 创建无版本号交叉命令 wrapper（已执行等价操作） |
| [scripts/bootstrap/fetch-w2-sources.sh](../../scripts/bootstrap/fetch-w2-sources.sh) | 固定 URL/SHA256 下载 W2 源码（等价操作已执行） |
| [scripts/bootstrap/build-w2.sh](../../scripts/bootstrap/build-w2.sh) | W2 构建脚本（T7 已执行 binutils/glibc stage1/gcc-13/glibc stage2；gcc-14 未执行） |
| [scripts/bootstrap/verify-hello.sh](../../scripts/bootstrap/verify-hello.sh) | hello 交叉编译 + qemu 运行验证（已执行） |
| [scripts/bootstrap/patches/glibc-loong64-arch.patch](../../scripts/bootstrap/patches/glibc-loong64-arch.patch) | T1 旧副本，**已弃用**；正式补丁为 `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch`（lead 管理）；glibc stage1 已用正式补丁构建成功 |
| [scripts/bootstrap/patches/zlib-bootstrap-cross-minizip.patch](../../scripts/bootstrap/patches/zlib-bootstrap-cross-minizip.patch) | zlib minizip 交叉构建补丁（T7 使用） |
| [scripts/bootstrap/patches/mpfr4-bootstrap-nodoc.patch](../../scripts/bootstrap/patches/mpfr4-bootstrap-nodoc.patch) | mpfr4 `nodoc` 时跳过 build-doc（T7 使用） |
| `patches/gcc-13/0001-bootstrap-target-libs.patch`（lead 管理） | gcc-13 cross-build-native 使用 target-sysroot GMP/MPFR/MPC、`--without-isl`、`--without-system-zlib`（T7 使用） |
| [reports/work/toolchain-cross-bin/target-shlibs.local](../../reports/work/toolchain-cross-bin/target-shlibs.local) | 目标库 shlibs 覆盖（gmp/mpfr/mpc/isl/zlib） |
| [scripts/bootstrap/hello.c](../../scripts/bootstrap/hello.c) | hello 测试源码 |
| [reports/work/toolchain-install.log](../../reports/work/toolchain-install.log) | 安装日志（含命令、时间、退出码） |
| [reports/work/toolchain-dpkg-before.tsv](../../reports/work/toolchain-dpkg-before.tsv) | 安装前 `dpkg-query -W` 快照 |
| [reports/work/toolchain-dpkg-after.tsv](../../reports/work/toolchain-dpkg-after.tsv) | 安装后快照 |
| [reports/work/toolchain-dpkg-diff.txt](../../reports/work/toolchain-dpkg-diff.txt) | 前后 diff（仅新增 26 行） |
| [reports/work/toolchain-packages.tsv](../../reports/work/toolchain-packages.tsv) | 26 个包的版本/架构/`.deb` SHA256 |
| [reports/work/toolchain-hello.log](../../reports/work/toolchain-hello.log) | hello 编译/运行与 binfmt 日志 |
| [reports/work/toolchain-readelf.log](../../reports/work/toolchain-readelf.log) | `file`/`readelf -h`/`readelf -l` 结果 |
| [reports/work/toolchain-verify-hello.log](../../reports/work/toolchain-verify-hello.log) | `verify-hello.sh` 输出 |
| [reports/work/toolchain-host-env.log](../../reports/work/toolchain-host-env.log) | 宿主环境与已装工具 |
| [reports/work/toolchain-check-host.log](../../reports/work/toolchain-check-host.log) | `check-host.sh` 输出 |
| [reports/work/toolchain-checkbuilddeps.log](../../reports/work/toolchain-checkbuilddeps.log) | 源码 Build-Depends 检查输出 |
| [reports/work/toolchain-w2-dryrun.log](../../reports/work/toolchain-w2-dryrun.log) | W2 脚本 dry-run 输出 |
| [reports/work/toolchain-glibc-control-check.log](../../reports/work/toolchain-glibc-control-check.log) | glibc 补丁 + control 重新生成验证 |
| [reports/work/toolchain-fetch-check.log](../../reports/work/toolchain-fetch-check.log) | W2 源码 SHA256 复核 |
| [reports/work/toolchain-apt-simulate.log](../../reports/work/toolchain-apt-simulate.log) | 安装前 apt simulate |
| [reports/work/toolchain-apt-log-copy.log](../../reports/work/toolchain-apt-log-copy.log) | apt history/term 副本 |
| [reports/work/toolchain-key-binaries.sha256](../../reports/work/toolchain-key-binaries.sha256) | 关键可执行文件 SHA256 |
| [reports/work/toolchain-w2-target-libs-artifacts.log](../../reports/work/toolchain-w2-target-libs-artifacts.log) | 目标库（gmp/mpfr4/mpclib3/isl/zlib）产物汇总与 SHA256 |
| [reports/work/toolchain-w2-target-gmp.log](../../reports/work/toolchain-w2-target-gmp.log)、[toolchain-w2-target-mpfr4-retry3.log](../../reports/work/toolchain-w2-target-mpfr4-retry3.log)、[toolchain-w2-target-mpclib3.log](../../reports/work/toolchain-w2-target-mpclib3.log)、[toolchain-w2-target-isl-retry.log](../../reports/work/toolchain-w2-target-isl-retry.log)、[toolchain-w2-target-zlib-retry3.log](../../reports/work/toolchain-w2-target-zlib-retry3.log) | 目标库构建成功日志（另有各次失败日志保留） |
| [reports/work/toolchain-w2-gcc13-retry3.log](../../reports/work/toolchain-w2-gcc13-retry3.log)、[toolchain-w2-gcc13-artifacts.log](../../reports/work/toolchain-w2-gcc13-artifacts.log) | gcc-13 最终成功日志与 24 个 `.deb` 的 SHA256/元数据（失败日志 `toolchain-w2-gcc13*.log` 也保留） |
| [reports/work/toolchain-w2-glibc-stage2.log](../../reports/work/toolchain-w2-glibc-stage2.log)、[toolchain-w2-glibc-stage2-artifacts.log](../../reports/work/toolchain-w2-glibc-stage2-artifacts.log) | glibc stage2 成功日志与 9 个 `.deb` 的 SHA256/元数据 |
| [reports/work/toolchain-hello.c](../../reports/work/toolchain-hello.c)、[toolchain-hello.cc](../../reports/work/toolchain-hello.cc) | 测试源 |
| [reports/work/toolchain-t7-apt-simulate.log](../../reports/work/toolchain-t7-apt-simulate.log) | T7 宿主工具 apt simulate（0 升级/39 新增/0 删除） |
| [reports/work/toolchain-t7-install.log](../../reports/work/toolchain-t7-install.log) | T7 宿主工具安装日志（退出码 0） |
| [reports/work/toolchain-t7-dpkg-before.tsv](../../reports/work/toolchain-t7-dpkg-before.tsv)、[toolchain-t7-dpkg-after.tsv](../../reports/work/toolchain-t7-dpkg-after.tsv)、[toolchain-t7-dpkg-diff.txt](../../reports/work/toolchain-t7-dpkg-diff.txt) | T7 安装前后 dpkg 快照与 diff（39 行新增、0 删除） |
| [reports/work/toolchain-w2-binutils.log](../../reports/work/toolchain-w2-binutils.log)、[toolchain-w2-binutils-retry.log](../../reports/work/toolchain-w2-binutils-retry.log)、[toolchain-w2-binutils-retry2.log](../../reports/work/toolchain-w2-binutils-retry2.log)、[toolchain-w2-binutils-retry3.log](../../reports/work/toolchain-w2-binutils-retry3.log) | binutils 构建尝试日志（前三次失败；retry3 由 lead 执行，**退出码 0，成功**） |
| [reports/work/toolchain-w2-binutils-artifacts.log](../../reports/work/toolchain-w2-binutils-artifacts.log) | binutils 20 个 `.deb` 的 SHA256、Architecture/版本元数据、`.changes` 与补丁状态 |
| [reports/work/toolchain-w2-binutils-qemu-check.log](../../reports/work/toolchain-w2-binutils-qemu-check.log) | binutils 目标 `as`/`ld`/`readelf` 在 qemu-loongarch64-static 下运行（rc=0，版本 2.42） |
| [reports/work/toolchain-w2-glibc-stage1.log](../../reports/work/toolchain-w2-glibc-stage1.log) | glibc stage1 完整构建日志（退出码 0） |
| [reports/work/toolchain-w2-glibc-stage1-artifacts.log](../../reports/work/toolchain-w2-glibc-stage1-artifacts.log) | glibc stage1 产物 SHA256、`dpkg-deb -f` 元数据、补丁状态与告警 |
| [reports/work/toolchain-w2-gcc13.log](../../reports/work/toolchain-w2-gcc13.log) | gcc-13 首次构建日志（历史失败记录：退出码 2，configure 阶段因缺少目标 GMP/MPFR/MPC 失败；最终成功日志见 `toolchain-w2-gcc13-retry3.log`） |
| `patches/binutils/`（lead 管理） | binutils bootstrap 偏差补丁（关闭 jansson；使用 bundled zlib/关闭 zstd），不在 toolchain-eng 写入范围 |
| `reports/work/toolchain-cross-bin/dh_shlibdeps`、`dpkg-shlibdeps` | 目标库搜索路径包装器（lead 添加 dh_shlibdeps；toolchain-eng 添加 dpkg-shlibdeps） |
| `data/raw/w2/`（gitignored） | 已下载并校验的 W2 源码包 |
| `data/processed/sources/w2/`（gitignored） | 已解包的 W2 debian 打包目录（仅 debian/，未展开 orig） |
| `data/processed/w2-build/`（gitignored） | W2 实际构建目录（当前含 lead 执行的 binutils 构建，进行中） |

## 8. 参考来源（访问/执行日期：2026-12-26）

### 本地证据

- `reports/work/toolchain-*.log/tsv/sha256`（上表）
- `data/processed/sources/w2/*/debian/control`、`debian/rules`、`debian/rules.d/control.mk`、`debian/rules.defs`、`debian/rules.conf`、`debian/rules2`、`debian/sysdeps/linux.mk`、`debian/sysdeps/loong64.mk`
- `data/raw/ubuntu/w2-source-info.json`（从本地 noble-updates Sources 索引提取的版本/文件/哈希）

### 外部来源

- Ubuntu Noble Sources 索引（下载源为镜像）：`https://mirrors.aliyun.com/ubuntu/dists/noble-updates/main/source/Sources.gz`、`universe/source/Sources.gz`；访问日期 2026-12-26。
- Ubuntu 包页面（版本来源）：
  - `https://packages.ubuntu.com/noble-updates/gcc-13-cross-ports`
  - `https://packages.ubuntu.com/noble-updates/cross-toolchain-base-ports`
  - `https://packages.ubuntu.com/noble-updates/binutils`
  - `https://packages.ubuntu.com/noble-updates/qemu-user-static`
- Launchpad 源码包（版本/打包文件）：
  - `https://launchpad.net/ubuntu/+source/glibc/2.39-0ubuntu8.14`
  - `https://launchpad.net/ubuntu/+source/gcc-13/13.3.0-6ubuntu2~24.04.2`
  - `https://launchpad.net/ubuntu/+source/gcc-14/14.2.0-4ubuntu2~24.04.2`
  - `https://launchpad.net/ubuntu/+source/binutils/2.42-4ubuntu2.12`
- 交叉工具链/QEMU 说明（M0 已引用，此处沿用）：`https://packages.ubuntu.com/noble-updates/qemu-user-static`；Debian LoongArch wiki `https://wiki.debian.org/LoongArch`；Linux LoongArch 上游 `https://git.kernel.org/`。
- 注意：以上 URL 的版本/文件内容以 2026-12-26 快照为准；后续 Ubuntu 更新可能改变版本，W2 必须按本文件 pin 的版本和 SHA256 取源码，不要使用未固定的 `apt-get source`。

---

*本文件所有“已执行/已验证”的结论均来自本会话实际命令与 `reports/work/toolchain-*` 日志；T7 已实际执行 W2 的 binutils、glibc stage1、目标库、gcc-13、glibc stage2，日志/退出码/产物 SHA256 均已记录。2026-12-27 更新：W3 的“用原生 gcc-13 在 rootfs 中编译运行 hello”已在 `qemu-user` chroot 中完成；QEMU 9.1 内核启动也已完成，详见 `docs/work/w3-rootfs.md`。*
