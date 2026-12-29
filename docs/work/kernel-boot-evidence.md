# T2 证据清单：Linux 6.8 loong64 内核与启动链

> 访问/核查日期：2026-12-26（Asia/Shanghai）
> 环境：Ubuntu 24.04.3 LTS amd64 宿主；本任务未执行 `apt install/remove/upgrade`，
> 未修改宿主系统。以下下载/解包均在 `data/raw/work/kernel/` 内完成。
> 工作区：`/data/dsh/ubuntu-loongarch64`
>
> 状态标记：
> - **[已核实]**：直接读取下载/解包的官方源码包、官方索引或本机命令输出；
> - **[静态验证]**：在本机对源码/补丁执行生成、导入或 `patch` 检查，未编译/未运行目标程序；
> - **[未验证]**：未在 QEMU/真机运行/构建。

## 1. 环境与工具版本

```text
$ uname -a        # 宿主（M0 记录）
Linux ... 6.8.0-124-generic ... x86_64
$ loongarch64-linux-gnu-gcc-13 --version
loongarch64-linux-gnu-gcc-13 (Ubuntu 13.3.0-6ubuntu2~24.04cross1) 13.3.0
$ python3 --version
Python 3.12.x（宿主 Noble）
```

本任务只使用宿主已有的交叉工具链和 read-only 工具；没有安装/升级/删除任何宿主包。
`dpkg-deb -x` 仅把 Debian 的 `linux-config-7.3` 包解包到 `data/raw/work/kernel/debian/config-deb/`，
用于读取 loong64 配置；没有安装该包。

## 2. 下载来源与本地文件哈希

所有文件均为 2026-12-26 通过以下官方 URL 下载；哈希为本任务用 `sha256sum` 计算。
`data/raw/` 和 `data/raw/work/` 被 `.gitignore` 忽略，不能提交。

| 用途 | URL（官方） | 下载文件/版本 | 本地路径 | SHA-256 |
|---|---|---|---|---|
| Ubuntu Noble linux 6.8 原始源码 | http://archive.ubuntu.com/ubuntu/pool/main/l/linux/linux_6.8.0.orig.tar.gz | 6.8.0 (orig) | `data/raw/work/kernel/linux_6.8.0.orig.tar.gz` | `26512115972bdf017a4ac826cc7d3e9b0ba397d4f85cd330e4e4ff54c78061c8` |
| Ubuntu Noble linux release 补丁 | http://archive.ubuntu.com/ubuntu/pool/main/l/linux/linux_6.8.0-31.31.diff.gz | 6.8.0-31.31 | `data/raw/sources/ubuntu/linux_6.8.0-31.31.diff.gz` | `21ba797c2f212456ded0de09e5d016a857a070d43513522df5d1b414ca94de04` |
| Ubuntu Noble linux updates 补丁 | http://archive.ubuntu.com/ubuntu/pool/main/l/linux/linux_6.8.0-163.163.diff.gz | 6.8.0-163.163 | `data/raw/sources/ubuntu/linux_6.8.0-163.163.diff.gz` | `9013667603729826981bc7c30794a6eee0670936a4bad7e153da22b948db2ae8` |
| Ubuntu Noble linux-riscv（独立内核源参考） | http://archive.ubuntu.com/ubuntu/pool/main/l/linux-riscv/linux-riscv_6.8.0-60.63.1.diff.gz | 6.8.0-60.63.1 | `data/raw/work/kernel/ubuntu/linux-riscv_6.8.0-60.63.1.diff.gz` | `88c42b466e9aca1aa0734893a8613fea75f8ef33cb4758a14e56de78d1285156` |
| Ubuntu Noble linux-meta-riscv | http://archive.ubuntu.com/ubuntu/pool/main/l/linux-meta-riscv/linux-meta-riscv_6.8.0-60.63.1.tar.xz | 6.8.0-60.63.1 | `data/raw/work/kernel/ubuntu/linux-meta-riscv_6.8.0-60.63.1.tar.xz` | `20ca41e14212c76d0abe66ccde586396d0654e825fcd3046f09a15704c601353` |
| Ubuntu Noble linux-meta | http://archive.ubuntu.com/ubuntu/pool/main/l/linux-meta/linux-meta_6.8.0-163.163.tar.xz | 6.8.0-163.163 | `data/raw/work/kernel/ubuntu/linux-meta_6.8.0-163.163.tar.xz` | `8acc3d749278e5cd6a19f5a042a84a36da44913f678213b36afdd4a1254557aa` |
| Debian sid linux 打包参考 | https://deb.debian.org/debian/pool/main/l/linux/linux_7.3.11-1.debian.tar.xz | 7.3.11-1 | `data/raw/work/kernel/debian/linux_7.3.11-1.debian.tar.xz` | `ebd9d5db6c20d748173ac96efe46af26bb3323bd20ee3c7f2041affeb30aebea` |
| Debian loong64 生成配置包 | https://deb.debian.org/debian/pool/main/l/linux/linux-config-7.3_7.3.11-1_loong64.deb | 7.3.11-1 | `data/raw/work/kernel/debian/linux-config-7.3_7.3.11-1_loong64.deb` | `4096e45aa87f5ee113540946c537a35f17d3894b65d17abbb5cfbcfa1dc3023d` |
| Ubuntu Noble grub2 原始源码 | http://archive.ubuntu.com/ubuntu/pool/main/g/grub2/grub2_2.12.orig.tar.xz | GRUB 2.12 | `data/raw/sources/ubuntu/grub2_2.12.orig.tar.xz` | `f3c97391f7c4eaa677a78e090c7e97e6dc47b16f655f04683ebd37bef7fe0faa` |
| Ubuntu Noble grub2 打包（updates） | http://archive.ubuntu.com/ubuntu/pool/main/g/grub2/grub2_2.12-1ubuntu7.3.debian.tar.xz | 2.12-1ubuntu7.3 | `data/raw/sources/ubuntu/grub2_2.12-1ubuntu7.3.debian.tar.xz` | `1e78cbb97d86461e8cb4789658cdeffeef32a784a006253dcc3b1b97d7056338` |
| Debian trixie grub2 打包（GRUB 2.12 参照） | https://deb.debian.org/debian/pool/main/g/grub2/grub2_2.12-9+deb13u4.debian.tar.xz | 2.12-9+deb13u4 | `data/raw/work/kernel/debian/grub2_2.12-9+deb13u4.debian.tar.xz` | `14c4765993f73966dad8dddff258824fe9336395fd852934d03a062e71248869` |
| Debian sid grub2 打包（2.14 参照） | https://deb.debian.org/debian/pool/main/g/grub2/grub2_2.14-5.debian.tar.xz | 2.14-5 | `data/raw/work/kernel/debian/grub2_2.14-5.debian.tar.xz` | `cd7f0765dcc9339732a66307eedd010a3f427218a0ba53b5d37690b1af76752a` |
| Ubuntu Noble systemd 原始源码 | http://archive.ubuntu.com/ubuntu/pool/main/s/systemd/systemd_255.4.orig.tar.gz | systemd 255.4 | `data/raw/work/kernel/systemd_255.4.orig.tar.gz` | `96e75bd08c57ad401677456fb88ef54a9f05bb1695693013bc6ecce839640fd5` |
| Ubuntu Noble systemd 打包（updates） | http://archive.ubuntu.com/ubuntu/pool/main/s/systemd/systemd_255.4-1ubuntu8.19.debian.tar.xz | 255.4-1ubuntu8.19 | `data/raw/sources/ubuntu/systemd_255.4-1ubuntu8.19.debian.tar.xz` | `4bfea4f297fa948369cba99a371fc104062be1f9145c822a9bc7bcc36b997e96` |
| Ubuntu Noble shim 原始源码 | http://archive.ubuntu.com/ubuntu/pool/main/s/shim/shim_15.8.orig.tar.bz2 | 15.8 | `data/raw/work/kernel/shim_15.8.orig.tar.bz2` | `a79f0a9b89f3681ab384865b1a46ab3f79d88b11b4ca59aa040ab03fffae80a9` |
| Debian sid loong64 二进制索引 | https://deb.debian.org/debian/dists/sid/main/binary-loong64/Packages.xz | sid（2026-12-26） | `data/raw/debian/sid_main_loong64_Packages.xz` | 由 M0 保存；未在本表重复 |
| Debian sid Sources 索引 | https://deb.debian.org/debian/dists/sid/main/source/Sources.xz | sid（2026-12-26） | `data/raw/debian/sid_main_Sources.xz` | 由 M0 保存 |

补充说明：

- Ubuntu Noble `linux` 的 `Sources`、`Release` 与 M0 的 `data/raw/ubuntu/` 数据一致：
  `Architectures: amd64 arm64 armhf i386 ppc64el riscv64 s390x`（无 loong64）。
- Debian sid 索引中 loong64 主仓库包含 `grub-efi-loong64 2.14-5`、
  `systemd-boot 263-1`、`linux-image-loong64`（对应源码 `linux 7.3.11-1`）；
  不存在 `shim-signed` 的 loong64 二进制包；存在架构无关的
  `shim-signed-common 1.51+16.1-2`。
- Ubuntu Noble `shim` 源码（`noble_main_Sources.gz`）：
  `Version: 15.8-0ubuntu1`, `Architecture: amd64 arm64`。
- Debian `shim` 源码（sid `Sources`）：`Version: 16.1-2`, `Architecture: amd64 arm64`。
- 以上索引文件本身存放于 M0 的 `data/raw/`；本任务只做读取。

## 3. 已执行的核查命令与结果（关键摘录）

### 3.1 Linux 打包缺口

```text
$ python3 - <<'PY'   # 统计 debian.master/config/annotations 中 policy 的架构键
policy entries: 14991
loong64: 0  riscv64: 9879
PY
$ head -4 data/raw/work/kernel/linux-6.8.0-163/debian.master/config/annotations
# Menu: HEADER
# FORMAT: 4
# ARCH: amd64 arm64 armhf ppc64el riscv64 s390x
# FLAVOUR: amd64-generic arm64-generic arm64-generic-64k armhf-generic ppc64el-generic riscv64-generic s390x-generic
$ ls data/raw/work/kernel/linux-6.8.0-163/debian.master/rules.d
amd64.mk arm64.mk armhf.mk i386.mk ppc64el.mk riscv64.mk s390x.mk x32.mk
$ grep -n '^Package: linux-libc-dev' -A2 data/raw/work/kernel/linux-6.8.0-163/debian/control
Package: linux-libc-dev
Architecture: amd64 armhf arm64 i386 ppc64el riscv64 s390x
```

- `debian/scripts/misc/kconfig/run.py` 的 `do_check()` 对未在 annotations 中出现的
  arch/flavour 使用 `expected="-"`；因此 loong64 必须有全量 policy 或 skip checks。
- 本地测试结果（`[静态验证]`）：

```text
$ python3 debian/scripts/misc/annotations -f debian.loong/config/annotations \
    --arch loong64 --flavour generic --import build-loong64-draft/.config
...
$ python3 debian/scripts/misc/annotations -f debian.loong/config/annotations \
    --arch loong64 --flavour generic --check build-loong64-draft/.config
check-config: loading annotations from ...
check-config: all good
```

### 3.2 配置生成与交叉编译（`[已核实]` 为编译结果，`[未验证]` 为启动）

**M1（ADR 0002）配置**：2026-12-26 更新 fragment（关闭 MODULE_SIG/LOCKDOWN）后，
用 `gen-loong64-config.sh` 重新生成，关键值：

```text
CONFIG_CPU_HAS_LBT=y
CONFIG_DEVTMPFS_SAFE=y
# CONFIG_MODULE_SIG is not set
# CONFIG_SECURITY_LOCKDOWN_LSM is not set
CONFIG_SYSTEM_TRUSTED_KEYS=""
```

日志：`data/processed/kernel-build/logs/gen-config-20261226-143040-m1.log`
（`gen_rc=0`）；随后 `import-loong64-annotations.sh` 重新导入并 `--check`
返回 `check-config: all good`。生成物：
`patches/linux/config/loong64-draft.config`（7,250 行，sha256
`2f559f1a...`）与 `patches/linux/config/loong64-annotations.draft`（5,900 行，
5,754 条 loong64 policy，sha256 `fb69a71b...`）。

**headers_install（linux-libc-dev 核心步骤）**：

```text
$ make ARCH=loongarch CROSS_COMPILE=loongarch64-linux-gnu- \
    CC=loongarch64-linux-gnu-gcc-13 HOSTCC=gcc-13 \
    O=data/processed/kernel-build/loong64-config-check \
    INSTALL_HDR_PATH=data/processed/kernel-build/headers-loong64 headers_install
rc=0
$ head -5 data/processed/kernel-build/headers-loong64/include/linux/version.h
#define LINUX_VERSION_CODE 395276
#define LINUX_VERSION_MAJOR 6
#define LINUX_VERSION_PATCHLEVEL 8
#define LINUX_VERSION_SUBLEVEL 12
$ ls .../include/asm | wc -l
38
```

日志：`data/processed/kernel-build/logs/headers-install-20261226-144504.log`。
这验证了 loong64 头文件生成路径，但**没有构建 `linux-libc-dev` `.deb`**。

**历史交叉编译（旧配置：MODULE_SIG/LOCKDOWN 开启，已不作为 M1 产物）**：

```text
$ ./patches/linux/scripts/gen-loong64-config.sh \
    --source data/raw/work/kernel/linux-6.8.0-163 \
    --out data/raw/work/kernel/linux-6.8.0-163/build-loong64-draft2
generated: .../build-loong64-draft2/.config
$ sha256sum .../build-loong64-draft2/.config .../build-loong64-draft/.config
3fbfa4c2fe54c8a40b37458e8df37c9951a341ad2c15fda6cd01ffaf097ea605  (both identical)

$ make -j12 ARCH=loongarch CROSS_COMPILE=loongarch64-linux-gnu- \
    CC=loongarch64-linux-gnu-gcc-13 HOSTCC=gcc-13 \
    O=build-loong64-draft vmlinuz.efi modules
...
build_rc=0
$ find build-loong64-draft -name '*.ko' | wc -l
971
$ file build-loong64-draft/arch/loongarch/boot/vmlinuz.efi
PE32+ executable (EFI application) LoongArch 64-bit ...
$ sha256sum build-loong64-draft/arch/loongarch/boot/vmlinuz.efi
b94d6cf0ad9a90c375026b26693b364adfc9426adcbd72f5ea1e7941a84187d8
```

- 该次构建使用旧 `.config`（sha256 `3fbfa4c2...`，已由 M1 配置替代）。
- 因为 `.config` 启用了 `CONFIG_MODULE_SIG=y` / `CONFIG_MODULE_SIG_ALL=y`，构建过程
  生成了 `build-loong64-draft/certs/signing_key.pem`（自动生成密钥，不可复现；
  不是项目密钥）。
- 没有在 QEMU 或真实龙芯硬件启动；没有用该内核构造 initramfs/rootfs。

**M1 配置重建（-j4）**：日志
`data/processed/kernel-build/logs/kbuild-m1-j4.log`（执行
`make -j4 ARCH=loongarch ... olddefconfig vmlinuz.efi modules`）。
结果：`build_rc=0`；972 个 `*.ko`；`vmlinuz.efi` sha256
`2ab028fad929ecfd89018212e57efb6eb599c218aae8f86e7b911c0db0c732da`。
构建后 `.config` 与 M1 快照一致（sha256 `2f559f1a...`）。M1 配置未生成
`certs/signing_key.pem`；旧配置遗留的该文件已从构建目录删除。

### 3.3 GRUB 补丁静态验证

```text
# 1) 原始 2.12 源码 + Ubuntu debian/ 打包目录
cd data/raw/work/kernel/grub2-verify
patch -p1 -s --no-backup-if-mismatch \
  < /data/dsh/ubuntu-loongarch64/patches/grub2/0001-ubuntu-noble-add-grub-efi-loong64-platform.patch
# rc=0

# 2) 按 Ubuntu debian/patches/series 逐个应用（含新增 loongarch64-efi-support.patch）
...
series_fail=0

$ grep -n 'efi_suffix = "loongarch64"' util/grub-install.c
1323:	  efi_suffix = "loongarch64";
$ grep -n 'enable = loongarch64_efi' grub-core/Makefile.core.def | tail -3
858 / 1887 / 1980（新增的 peimage 条目为 1887）
$ grep -n 'GRUB_PE32_MACHINE_LOONGARCH64' grub-core/loader/efi/peimage.c
66:  GRUB_PE32_MACHINE_LOONGARCH64,
```

- 这是 `[静态验证]`：patch 应用成功；未编译 GRUB、未运行 `grub-install`、未真机启动。
- 验证用的源码树为 `data/raw/work/kernel/grub2-verify/`（ignored）。

### 3.4 systemd-boot / shim

```text
# Ubuntu Noble systemd 255.4-1ubuntu8.19
$ grep -n '^Package: systemd-boot' -A4 debian/control
Package: systemd-boot
Build-Profiles: <!stage1>
Architecture: amd64 i386 arm64 armhf riscv64
...
Package: systemd-boot-efi
Build-Profiles: <!stage1>
Architecture: amd64 i386 arm64 armhf riscv64
$ grep -n 'python3-pyelftools' debian/control
... python3-pyelftools [amd64 i386 arm64 armhf riscv64] <!stage1>,
# systemd 255.4 上游 src/boot/efi/meson.build / meson.build
efi_arch = {
        ...
        'loongarch64' : 'loongarch64',
        ...
}.get(host_machine.cpu_family(), '')
# bootloader auto 条件：pyelftools.found() and get_option('efi') and efi_arch != ''
```

- `[已核实]`：Ubuntu 255.4 上游源码具备 loongarch64 EFI 条件；Noble 的 systemd 打包
  没有 loong64 架构和 pyelftools 构建依赖；Debian 257.2-2 的打包/Changelog 有
  loong64 UEFI 改动（见其 `debian/changelog` 与 `debian/rules`/`control`）。
- `[已核实]`：Ubuntu Noble `shim` 15.8-0ubuntu1 的 `Architecture: amd64 arm64`；
  上游 `shim_15.8.orig.tar.bz2` 解包后没有 loongarch 架构代码；Debian sid loong64
  二进制索引没有 `shim-signed`，只有 `shim-signed-common`。
- `[未验证]`：systemd-boot 在 Loongson 固件上的启动。

### 3.5 T8 打包骨架静态验证（`[静态验证]`；T8 时 linux-loong/meta 未构建 `.deb`，T11 见 3.7）

在 `data/raw/work/kernel/packaging-work/` 的 Ubuntu Noble linux 6.8.0-163.163
打包目录副本上执行 `apply-linux-loong-packaging.sh` 的三种模式：

```text
$ patches/linux/scripts/apply-linux-loong-packaging.sh --mode main --source test-main
main-mode static checks: OK
$ patches/linux/scripts/apply-linux-loong-packaging.sh --mode loong --source test-loong
...
loong-mode static checks: OK
$ patches/linux/scripts/apply-linux-loong-packaging.sh --mode meta --target test-meta
...
meta-mode static checks: OK
```

结果摘录（日志：
`data/processed/kernel-build/logs/linux-loong-packaging-static-20261226-144444.log`）：

```text
# main
Package: linux-libc-dev
Architecture: amd64 armhf arm64 i386 loong64 ppc64el riscv64 s390x
Build-Depends: ... gcc-13-loongarch64-linux-gnu [loong64] <cross>, ...

# loong
$ dpkg-parsechangelog -l test-loong/debian.loong/changelog | head -4
Source: linux-loong
Version: 6.8.0-163.163.1
Distribution: noble
Urgency: medium
$ grep -n '^Package:' test-loong/debian/control
linux-loong-headers-6.8.0-163
linux-image-6.8.0-163-generic
linux-modules-6.8.0-163-generic
linux-headers-6.8.0-163-generic
linux-image-6.8.0-163-generic-dbgsym
linux-buildinfo-6.8.0-163-generic

# annotations --export (key options)
CONFIG_LOONGARCH=y
CONFIG_EFI_ZBOOT=y
CONFIG_PAGE_SIZE_16KB=y
CONFIG_CPU_HAS_LBT=y
# CONFIG_MODULE_SIG is not set
# CONFIG_SECURITY_LOCKDOWN_LSM is not set

# annotations autodetect (uses debian/debian.env -> debian.loong/config/annotations)
$ python3 debian/scripts/misc/annotations --arch loong64 --flavour generic --export
rc=0

# meta
Source: linux-meta-loong
linux-headers-loong64      Architecture: loong64
linux-modules-loong64      Architecture: loong64
linux-image-loong64        Architecture: loong64
linux-loong64              Architecture: loong64
```

构建依赖检查（信息性，不是打包错误）：

```text
$ cd test-loong && dpkg-checkbuilddeps -a loong64
dpkg-checkbuilddeps: error: Unmet build dependencies: gcc-13 python3 libssl-dev
$ cd test-main && dpkg-checkbuilddeps -a loong64 -P stage1
dpkg-checkbuilddeps: error: Unmet build dependencies: gcc-13 libnl-3-dev libnl-genl-3-dev
$ cd test-meta && dpkg-checkbuilddeps -a loong64
dpkg-checkbuilddeps: error: Unmet build dependencies: linux-loong-headers-6.8.0-163 linux-headers-6.8.0-163-generic
```

`test-main`/`test-loong`/`test-meta` 位于 ignored 的
`data/raw/work/kernel/packaging-work/`；未运行 `dpkg-buildpackage`，未生成 `.deb`。
另验证 `test-main` 执行 `make -f debian/rules debian/control` 后与补丁中的
`debian/control` 一致（diff 为空）。

### 3.6 `linux-libc-dev` `.deb` 草案构建（`[已核实]` 为构建结果，未安装）

在 `data/processed/kernel-build/main-linux-m1/linux-6.8.0-163`（Ubuntu Noble
`linux` 6.8.0-163.163 源码副本，已应用 `0001` 补丁）执行：

```text
$ DEB_BUILD_OPTIONS=parallel=4 dpkg-buildpackage -b -a loong64 \
    --build-profiles=stage1 -d -uc -us
...
dpkg-deb: building package 'linux-libc-dev' in '../linux-libc-dev_6.8.0-163.163_loong64.deb'.
...
deb_build_rc=0
```

结果（日志：`data/processed/kernel-build/logs/linux-libc-dev-deb-build.log`）：

```text
$ dpkg-deb -I linux-libc-dev_6.8.0-163.163_loong64.deb | head -12
 Package: linux-libc-dev
 Source: linux
 Version: 6.8.0-163.163
 Architecture: loong64
...
$ dpkg-deb -c ... | wc -l
1016
$ dpkg-deb -c ... | grep -E 'loongarch64-linux-gnu/asm/(unistd|ptrace|sigcontext)\.h'
.../usr/include/loongarch64-linux-gnu/asm/ptrace.h
.../usr/include/loongarch64-linux-gnu/asm/sigcontext.h
.../usr/include/loongarch64-linux-gnu/asm/unistd.h
$ sha256sum linux-libc-dev_6.8.0-163.163_loong64.deb
86dfc2040566f5b23099f091c6cca5da64beda3f0a5d9cde43e8ccd41b4695e1
```

限制：

- 使用 `-d` 跳过了 Build-Depends 检查；本机没有 loong64 的 `gcc-13`、
  `libnl-3-dev`、`libnl-genl-3-dev`。这不是干净的 buildd 构建。
- `.deb` 未安装、未运行 autopkgtest；`linux-loong`/`linux-meta-loong` 的
  `.deb` 在 T11 中另行用 `-d` 构建（见 3.7），同样未安装。
- `--build-profiles=stage1` 使镜像/模块/工具包不参与本次构建；只验证了
  `linux-libc-dev` 与源码包控制文件路径。

### 3.7 T11：`linux-loong` / `linux-meta-loong` `.deb` 草案构建（`[已核实]` 为构建结果，未安装）

**linux-loong**：源码树
`data/processed/kernel-build/linux-loong-m1/linux-6.8.0-163`（Ubuntu
6.8.0-163.163 副本 + 0001 + 0002；`debian.loong` annotations 已生成）。

```text
$ DEB_BUILD_OPTIONS=parallel=4 dpkg-buildpackage -b -a loong64 -d -uc -us
...
check-config: all good
...
dpkg-deb: building package 'linux-image-6.8.0-163-generic' ...
dpkg-deb: building package 'linux-modules-6.8.0-163-generic' ...
dpkg-deb: building package 'linux-buildinfo-6.8.0-163-generic' ...
dpkg-deb: building package 'linux-headers-6.8.0-163-generic' ...
dpkg-deb: building package 'linux-loong-headers-6.8.0-163' ...
dpkg-genchanges: warning: package linux-image-6.8.0-163-generic-dbgsym in control file but not in files list
deb_build_rc=0
```

日志：`data/processed/kernel-build/logs/linux-loong-deb-build.log`。
构建期间 `rustavailable` 因无 Rust 报错，但规则为 `|| true`，属预期。
产物位于 `data/processed/kernel-build/linux-loong-m1/`：

| 包 | 大小 | SHA-256 |
|---|---:|---|
| `linux-image-6.8.0-163-generic_6.8.0-163.163.1_loong64.deb` | 12M | `1d7d5e341443284988e5ea60e29d5dea5b7d727c71f50d6e9d82e3a739764ffe` |
| `linux-modules-6.8.0-163-generic_6.8.0-163.163.1_loong64.deb` | 22M | `fd03087d625ef8fe850824440101b7d02c80c45631e7d4b3caf674b7d956de3a` |
| `linux-headers-6.8.0-163-generic_6.8.0-163.163.1_loong64.deb` | 794K | `a256ac47cca42c4c377ba7332378a413a630e9f0f398ac4e947af30f6aca764b` |
| `linux-loong-headers-6.8.0-163_6.8.0-163.163.1_all.deb` | 13M | `d2316e39f3998d11c50de74263d0eb1e5d0d8e41c7100509ea04abc86ed29e40` |
| `linux-buildinfo-6.8.0-163-generic_6.8.0-163.163.1_loong64.deb` | 281K | `8c94deecb65b3a1bbbb97089a04ec4c152a945b768926c38e6c7ca98c4361e1d` |

内容检查：

- `linux-image` 中 `/boot/vmlinuz-6.8.0-163-generic` 为 12,378,624 字节的
  `PE32+ executable (EFI application) LoongArch 64-bit`，解包后 sha256
  `f0819a5b133701ff61edf03d22457c8a050f0213bb1fd430a616acd136965fcb`；
- `linux-modules` 中 `*.ko` 数量为 972；
- `dpkg-genchanges` 的 dbgsym 警告：非 full build 下 `do_dbgsym_package=false`，
  未构建 `linux-image-...-dbgsym`，不是失败。

**linux-meta-loong**：源码树
`data/processed/kernel-build/linux-meta-loong-m1`（由 0003 创建；control 重新生成
通过）。同样执行 `DEB_BUILD_OPTIONS=parallel=4 dpkg-buildpackage -b -a loong64
-d -uc -us`，退出码 0；日志：
`data/processed/kernel-build/logs/linux-meta-loong-deb-build.log`。产物位于
`data/processed/kernel-build/`：

| 包 | SHA-256 |
|---|---|
| `linux-headers-loong64_6.8.0-163.163.1_loong64.deb` | `97f5762732a5dc13380b5cc8b4dba0f71ee0a9bd51c869a46010b6133ca06da6` |
| `linux-modules-loong64_6.8.0-163.163.1_loong64.deb` | `92f97022c42737ea184260250aa98168fc059984d55283e6104ed39a57b46721` |
| `linux-image-loong64_6.8.0-163.163.1_loong64.deb` | `5fc44cc1a4992e2210e31e7d3c05df3bce822842d6aa8c54b96bdb35b0b1c3ba` |
| `linux-loong64_6.8.0-163.163.1_loong64.deb` | `bd638ba1e6100fb1727513d30317dd94d55856b3daf49e82ec7850d3bdfd6af1` |

依赖元数据：`linux-headers-loong64` -> `linux-headers-6.8.0-163-generic`；
`linux-modules-loong64` -> `linux-modules-6.8.0-163-generic`；
`linux-image-loong64` -> `linux-image-6.8.0-163-generic,
linux-modules-6.8.0-163-generic`；`linux-loong64` -> 上述三个 meta 包。
与 `linux-loong` 产物匹配。**未安装、未做 apt 依赖解析测试。**

资源记录：构建期间 W2 `gcc-13` 构建也在运行（`-j4`）；load average 约 6–8，
可用内存约 2.7–5 GiB，未需要暂停。未安装/修改任何宿主包。

## 4. 本任务产出的可追溯文件与哈希

| 文件 | 行数/大小 | SHA-256 |
|---|---|---|
| `patches/linux/loong64-minimal.fragment` | 40 行 | `9f2d6c7e5863ad65120403bc5a0af1f42baf923586d82e45a3f7dd4ab882ace0` |
| `patches/linux/config/loong64-draft.config` | 7,250 行 | `2f559f1a14beb6069c6d27d87004af89691d264cc1162b5e958b86fad9974439` |
| `patches/linux/config/loong64-annotations.draft` | 5,900 行 / 5,754 loong64 policy | `fb69a71bdf52ab769eb7d5362ac63d7b5bf8f218d1d9c28dadd06d407a814ee1` |
| `patches/linux/scripts/gen-loong64-config.sh` | — | `e39df9c4c7ceb1c0889bded2459390edb51a64178c7f212000d4ac1fc90186d9` |
| `patches/linux/scripts/import-loong64-annotations.sh` | — | `3eb183f1c9596241427d5f10d9d86b7479cca04d271970240847d7313c206d88` |
| `patches/linux/scripts/apply-linux-loong-packaging.sh` | — | `d33e63a59d6622b8ab97c010549e7c53be29d547499682a1cbf28f94a81164e8` |
| `patches/linux/0001-main-linux-enable-libc-dev-loong64.patch` | 106 行 | `0ce6cd54d13458fc63227cc9c2424bb3dbd23776e3298d9cb6e8e772f2a7972b` |
| `patches/linux/0002-create-linux-loong-source.patch` | 7,402 行（含 5,900 行 annotations） | `b8edde0aad3727a0d125eec5f8ed7ae4fe75e8f5628ce6042d4dde15fe9ac08a` |
| `patches/linux/0003-create-linux-meta-loong.patch` | 558 行 | `eb18f2df8089438b3697962663f38481c91074e5cea5d55998585aca17fc6897` |
| `patches/grub2/0001-ubuntu-noble-add-grub-efi-loong64-platform.patch` | 281 行 | `97a911d47270655dc3719a0585bb621333cb95468a615b922c7402a59a908600` |
| `patches/grub2/loongarch64-efi-support.patch` | 53 行 | `b3a6bc8bf8c69394a9f5f3c836e5922fa024cd798675a9da5eb8aa57e8aaabe2` |

生成时间：2026-12-26。所有补丁草稿均为**未在龙芯真机验证**的草案；内核配置的
交叉编译结果见 3.2。

额外构建产物（位于 ignored 的 `data/processed/kernel-build/`，不提交 Git）：

- `main-linux-m1/linux-libc-dev_6.8.0-163.163_loong64.deb`
  （2.3 MiB，sha256 `86dfc2040566f5b23099f091c6cca5da64beda3f0a5d9cde43e8ccd41b4695e1`；
  stage1 + `-d` 草案构建，未安装）
- `linux-loong-m1/` 下 5 个 `.deb`（image/modules/headers/buildinfo/loong-headers）
  与 `.changes`/`.buildinfo`；sha256 见 3.7
- `linux-headers-loong64_...deb`、`linux-modules-loong64_...deb`、
  `linux-image-loong64_...deb`、`linux-loong64_...deb`（meta，sha256 见 3.7）
- `loong64-config-check/.config`（M1 `.config`，sha256 `2f559f1a...`）
- `headers-loong64/include/`（`headers_install` 输出）
- `logs/`（配置生成、annotations 导入、headers_install、打包静态验证、
  `kbuild-m1-j4.log`、`linux-libc-dev-deb-build.log`、
  `linux-loong-deb-build.log`、`linux-meta-loong-deb-build.log`）

## 5. 官方 URL 与访问日期汇总

以下 URL 均于 **2026-12-26** 访问（本地下载成功的才作为证据）：

### Ubuntu

- Noble Release / 架构列表：http://archive.ubuntu.com/ubuntu/dists/noble/Release
- Noble main Sources（amd64 等索引）：http://archive.ubuntu.com/ubuntu/dists/noble/main/source/Sources.gz
- Noble updates main Sources：http://archive.ubuntu.com/ubuntu/dists/noble-updates/main/source/Sources.gz
- Noble security main Sources：http://archive.ubuntu.com/ubuntu/dists/noble-security/main/source/Sources.gz
- linux orig：http://archive.ubuntu.com/ubuntu/pool/main/l/linux/linux_6.8.0.orig.tar.gz
- linux 6.8.0-31.31 补丁：http://archive.ubuntu.com/ubuntu/pool/main/l/linux/linux_6.8.0-31.31.diff.gz
- linux 6.8.0-163.163 补丁：http://archive.ubuntu.com/ubuntu/pool/main/l/linux/linux_6.8.0-163.163.diff.gz
- linux-riscv 源码补丁：http://archive.ubuntu.com/ubuntu/pool/main/l/linux-riscv/linux-riscv_6.8.0-60.63.1.diff.gz
- linux-meta-riscv：http://archive.ubuntu.com/ubuntu/pool/main/l/linux-meta-riscv/linux-meta-riscv_6.8.0-60.63.1.tar.xz
- linux-meta：http://archive.ubuntu.com/ubuntu/pool/main/l/linux-meta/linux-meta_6.8.0-163.163.tar.xz
- grub2 2.12 orig：http://archive.ubuntu.com/ubuntu/pool/main/g/grub2/grub2_2.12.orig.tar.xz
- grub2 2.12-1ubuntu7.3：http://archive.ubuntu.com/ubuntu/pool/main/g/grub2/grub2_2.12-1ubuntu7.3.debian.tar.xz
- systemd 255.4 orig：http://archive.ubuntu.com/ubuntu/pool/main/s/systemd/systemd_255.4.orig.tar.gz
- systemd 255.4-1ubuntu8.19：http://archive.ubuntu.com/ubuntu/pool/main/s/systemd/systemd_255.4-1ubuntu8.19.debian.tar.xz
- shim 15.8 orig：http://archive.ubuntu.com/ubuntu/pool/main/s/shim/shim_15.8.orig.tar.bz2
- Ubuntu 包页面（启动链包示例）：https://packages.ubuntu.com/noble-updates/grub-efi-amd64
  / https://packages.ubuntu.com/noble-updates/shim-signed

### Linux 上游 / Loongson

- Linux v6.8 `arch/loongarch/configs/loongson3_defconfig`：
  https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/arch/loongarch/configs/loongson3_defconfig?h=v6.8
- Linux v6.8 `arch/loongarch/`：
  https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/arch/loongarch?h=v6.8
- Loongson 维护树 `chenhuacai/linux-loongson`（`loongarch-next`/`master`）：
  https://git.kernel.org/pub/scm/linux/kernel/git/chenhuacai/linux-loongson.git
  - `arch/loongarch/configs/loongson64_defconfig?h=loongarch-next`（当前配置名）
  - `arch/loongarch/configs/loongson3_defconfig?h=master`（当前 master 仍为 loongson3）
  - **注意**：M0 引用的 `https://github.com/loongson/linux` 在 2026-12-26 返回 404，
    不能继续作为有效证据 URL。
- 3C6000 发布（M0 记录，2025-06-26）：https://www.loongson.cn/index.php/news/show?id=757
- ECC EDAC 报道（M0 记录）：https://www.phoronix.com/news/LoongArch-ECC-EDAC-Driver

### Debian

- Debian sid Release：https://deb.debian.org/debian/dists/sid/Release
- Debian sid loong64 Packages：https://deb.debian.org/debian/dists/sid/main/binary-loong64/Packages.xz
- Debian sid Sources：https://deb.debian.org/debian/dists/sid/main/source/Sources.xz
- Debian linux 7.3.11-1 打包：
  https://deb.debian.org/debian/pool/main/l/linux/linux_7.3.11-1.debian.tar.xz
- Debian linux-config-7.3（loong64）：
  https://deb.debian.org/debian/pool/main/l/linux/linux-config-7.3_7.3.11-1_loong64.deb
- Debian linux 源码页面：https://sources.debian.org/src/linux/7.3.11-1/
- Debian grub2 2.12-9+deb13u4：
  https://deb.debian.org/debian/pool/main/g/grub2/grub2_2.12-9+deb13u4.debian.tar.xz
- Debian grub2 2.14-5：
  https://deb.debian.org/debian/pool/main/g/grub2/grub2_2.14-5.debian.tar.xz
- Debian `grub-efi-loong64` 包页：https://packages.debian.org/sid/grub-efi-loong64
- Debian systemd 257.2-2：https://snapshot.debian.org/package/systemd/257.2-2/
  / https://sources.debian.org/src/systemd/257.2-2/
- Debian buildd loong64（M0 数据，供背景引用）：
  https://buildd.debian.org/status/architecture.php?a=loong64&suite=sid

## 6. 本地中间目录（均为 ignored raw work 数据）

- `data/raw/work/kernel/linux-6.8.0-orig/`：Linux 6.8.0 上游原树
- `data/raw/work/kernel/linux-6.8.0-31/`：应用 Ubuntu 6.8.0-31.31 补丁后的树
- `data/raw/work/kernel/linux-6.8.0-163/`：应用 Ubuntu 6.8.0-163.163 补丁后的树（含构建输出）
- `data/raw/work/kernel/linux-6.8.0-riscv/`：应用 Ubuntu linux-riscv 6.8.0-60.63.1 补丁后的树
- `data/raw/work/kernel/grub2-2.12-upstream/`：GRUB 2.12 上游原树
- `data/raw/work/kernel/grub2-ubuntu-patched/`：上游 + Ubuntu 打包 + 全部 quilt 补丁 + 本任务改动（生成补丁用）
- `data/raw/work/kernel/grub2-verify/`：重新构造的补丁应用验证树
- `data/raw/work/kernel/systemd-255.4/`：systemd 255.4 上游原树
- `data/raw/work/kernel/shim-ubuntu/`：shim 15.8 上游原树
- `data/raw/work/kernel/debian/`：Debian linux/grub2 打包目录、loong64 配置包解包结果
- `data/raw/work/kernel/linux-6.8.0-163/build-loong64-draft/`：本任务交叉编译输出
- `data/raw/work/kernel/linux-6.8.0-163/build-loong64-draft2/`：修复相对路径后配置生成复核输出
- `data/raw/work/kernel/packaging-work/`：main/loong/meta 打包骨架生成与静态验证工作树
  （`main-base`/`main-new`、`loong-new`、`meta-new`、`test-main`/`test-loong`/`test-meta`）
- `data/processed/kernel-build/logs/`：T8 日志（配置生成、annotations 导入、
  `headers_install`、打包静态验证、`kbuild-m1-j4.log`）
- `data/processed/kernel-build/headers-loong64/`：`headers_install` 输出（未打包成 `.deb`）
- `data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/`：主 linux 源码副本
  （应用 0001 补丁）；其上一级目录有
  `linux-libc-dev_6.8.0-163.163_loong64.deb` 与 `.changes`/`.buildinfo`
- `data/processed/kernel-build/linux-loong-m1/linux-6.8.0-163/`：linux-loong 源码
  树（0001+0002）；上一级目录有 5 个 `.deb`、`.changes`、`.buildinfo`，以及
  `extract-image/`（解包检查 vmlinuz）
- `data/processed/kernel-build/linux-meta-loong-m1/`：linux-meta-loong 源码树；
  上一级目录有 4 个 meta `.deb`、`.changes`、`.buildinfo`

## 7. 未验证/限制

- 所有内核、GRUB、systemd-boot 的运行时行为均**未**在本任务中验证；仅在 amd64 上
  做了静态检查或交叉编译。
- 目标 Loongson 硬件的信息未提供；硬件相关的 ACPI/DT、驱动、网卡/存储、固件版本、
  Secure Boot 能力不得从 QEMU 或本报告推断为“支持”。
- 本报告中引用的“已核实”只代表 2026-12-26 所访问官方数据的快照；后续 Ubuntu/Debian
  更新可能改变版本号和补丁内容。
- 本任务未安装/升级/修改宿主软件包；宿主上的交叉工具链是其他员工/已有环境提供的，
  本任务仅通过 `/usr/bin/loongarch64-linux-gnu-gcc-13` 调用。
- T8/T11 的 `linux-libc-dev`、`linux-loong`、`linux-meta-loong` `.deb` 均为
  `-d` 草案构建（未安装、未做 buildd 依赖检查）；未做 apt 安装/升级测试；
  M1 配置的 `-j4` 交叉重建成功（`build_rc=0`），**2026-12-27 已用 QEMU 9.1 启动
  Linux 6.8 loong64 内核和 W3 initramfs**（见第 8 节）；仍未在真机启动。

## 8. 2026-12-27 QEMU 9.1 启动补充证据

- 宿主 QEMU 8.2.2 的 LoongArch direct boot 不传 cmdline/initrd/FDT，内核在
  `sparse_init()` 中 panic；该失败保留为历史记录，根因与决策见
  `docs/decisions/0004-qemu-9.1-test-harness.md`。
- 本地构建 QEMU 9.1.0 后，使用
  `data/processed/qemu-9.1-install/bin/qemu-system-loongarch64` 启动
  `data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux`
  和 `data/processed/w3-initramfs.cpio.gz`，串口日志出现：
  - `Linux version 6.8.12 ...`
  - `Kernel command line: console=ttyS0 rdinit=/init panic=-1`
  - `Run /init as init process`
  - `W3_INIT_START`
  - `W3_SHELL_OK`
  - `W3_INIT_DONE`
- 证据日志：`reports/work/qemu-system-w3.log`；脚本：
  `scripts/test/qemu-system-w3.sh`；详细记录：`docs/work/w3-rootfs.md` 7.3 节。
- 限制：这是 QEMU 9.1 无固件 direct boot 的冒烟；无 ACPI poweroff，内核在
  `W3_INIT_DONE` 后打印 “System halted instead”，测试脚本检测到标记后终止 QEMU。
  这不是真机启动证据，也不代表所有 LoongArch 硬件/固件路径已验证。
