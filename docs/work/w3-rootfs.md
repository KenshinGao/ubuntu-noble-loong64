# W3：最小 Noble Loong64 rootfs 与 QEMU 冒烟

> 更新时间：2026-12-27（Asia/Shanghai）
> 负责人：`lead`
> 状态：**W3 最小 rootfs 已组装；qemu-user chroot 中已用原生 gcc-13 编译并运行 hello 成功；QEMU 9.1 已启动 Linux 6.8 loong64 内核并运行 initramfs，串口出现 `W3_INIT_START`、`W3_SHELL_OK`、`W3_INIT_DONE`。**
> 相关入口：[README.md](../../README.md)、[docs/handoff.md](../handoff.md)、[docs/m1-status.md](../m1-status.md)、[docs/team/backlog.md](../team/backlog.md)。

---

## 1. 目标与边界

W3 的目标是：

1. 用 Ubuntu Noble 对应源码包，通过交叉构建产出最小 `loong64` 运行环境所需的基础包；
2. 用这些 `.deb` 组装一个可启动、可执行目标架构程序的最小 rootfs；
3. 在该 rootfs 中用**交叉构建出的原生 loong64 gcc-13**重新编译并运行 hello，
   证明不是“测试 sysroot 特例”；
4. 为后续 dpkg/apt 安装测试、systemd/chrony/apt 构建和真机验收提供可复现基线。

边界：

- 这不是安装器镜像，不是 M4 的 ISO，也不是正式仓库。
- 当前 rootfs 用 `dpkg-deb -x` 解包，**没有运行 maintainer scripts，也没有填充 dpkg 数据库**；
  dpkg/apt 安装测试是后续任务。
- 运行时 `libgcc_s`、`libstdc++`、`libatomic`、`libgomp`、`libitm` 目前来自 Ubuntu Noble 的
  `loong64-cross` 运行时包（bootstrap 输入），不是最终的原生重建包。清单写入 rootfs 的
  `/etc/w3-bootstrap-inputs.txt`。

---

## 2. 构建环境

宿主：

- Ubuntu 24.04.3 amd64；
- 交叉工具链：`gcc-13-loongarch64-linux-gnu` 13.3.0-6ubuntu2~24.04cross1、
  `binutils-loongarch64-linux-gnu` 2.42-4ubuntu2.12、`qemu-user-static` 1:8.2.2+ds-0ubuntu1.20；
- 构建脚本：`scripts/bootstrap/build-w3-simple.sh`；
- 目标 sysroot：`data/processed/w3-build/target-sysroot/`。

W3 通用环境（脚本已内置）：

```bash
cd /data/dsh/ubuntu-loongarch64
S=$PWD/data/processed/w3-build/target-sysroot
export PATH="$PWD/reports/work/toolchain-cross-bin:$PATH"
export TARGET_SYSROOT="$S"
export DEB_BUILD_PROFILES="nocheck nodoc"
export DEB_BUILD_OPTIONS="nocheck nodoc"
export DEB_CPPFLAGS_APPEND="-I$S/usr/include -I$S/usr/include/loongarch64-linux-gnu"
export DEB_LDFLAGS_APPEND="-L$S/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$S/usr/lib/loongarch64-linux-gnu"
export QEMU_LD_PREFIX="/usr/loongarch64-linux-gnu"
```

`QEMU_LD_PREFIX` 的作用：diffutils 等包在构建时会通过 `help2man` 直接执行目标架构二进制；
宿主 binfmt_misc 已注册 `qemu-loongarch64`，但需要 `QEMU_LD_PREFIX` 指向宿主交叉运行时库目录，
否则动态加载器路径 `/lib64/ld-linux-loongarch-lp64d.so.1` 找不到。

构建命令示例：

```bash
W3_LOG=$PWD/reports/work/w3-coreutils.log \
  scripts/bootstrap/build-w3-simple.sh coreutils:9.4-3ubuntu6.3
```

---

## 3. 已构建的 W3 源码包（2026-12-27）

产物目录：`data/processed/w3-build/<source-package>/`（gitignored）。
以下均为 `loong64` 二进制包（`all` 包单独标注），版本来自 Ubuntu Noble updates/security 快照。

| 源码包 | 源码版本 | 已产出的关键二进制包 | 备注 |
|---|---|---|---|
| `base-files` | 13ubuntu10 | `base-files` | 使用 `nostrip`；提供合并 `/usr` 的 `/bin`、`/lib`、`/lib64`、`/sbin` 符号链接 |
| `base-passwd` | 3.6.3build1 | `base-passwd` | bootstrap 补丁：禁用 SELinux、禁用 debconf |
| `dash` | 0.5.12-6ubuntu5 | `dash`、`ash`（all） | `/bin/sh` 来自 dash |
| `bash` | 5.2.21-2ubuntu4 | `bash`、`bash-builtins` | bootstrap 补丁：跳过 `bash-static`、跳过 `bash-doc`；未产出 `bash-static`/`bash-doc` |
| `coreutils` | 9.4-3ubuntu6.3 | `coreutils` | 需要 target sysroot 的 libcap/libselinux/libacl/libattr/libgmp 等；构建成功 |
| `dpkg` | 1.22.6ubuntu6.7 | `dpkg`、`dpkg-dev`、`dselect`、`libdpkg-dev`、`libdpkg-perl` | 需要 target sysroot 的 zlib/libbz2/lzma/zstd/selinux/ncurses；构建成功 |
| `diffutils` | 1:3.10-1ubuntu0.1 | `diffutils`、`diffutils-doc` | 构建时 `help2man` 需要 `QEMU_LD_PREFIX` |
| `findutils` | 4.9.0-5build1 | `findutils`、`locate` | 构建成功 |
| `debianutils` | 5.17build1 | `debianutils` | 需要宿主 `po4a`；已安装 |
| `hostname` | 3.23+nmu2ubuntu2 | `hostname` | 构建成功 |
| `mawk` | 1.3.4.20240123-1build1 | `mawk` | 构建成功 |
| `grep` | 3.11-4build1 | `grep` | 构建成功 |
| `gzip` | 1.12-1ubuntu3 | `gzip` | 首轮用 `-B` 只构建 arch 包；后续 rootfs 只需要 `gzip` |
| `sed` | 4.9-2build1 | `sed` | bootstrap 补丁：`rmdir` → `rm -rf` |
| `tar` | 1.35+dfsg-3build1 | `tar`、`tar-scripts`（all） | 构建成功 |
| `ncurses` | 6.4+20240113-1ubuntu2.2 | `libtinfo6`、`libncursesw6`、`libncurses6`、`ncurses-base`、`ncurses-bin`、`libncurses-dev`、`ncurses-term`、`ncurses-doc`、`ncurses-examples` | 构建成功；需要宿主 `autoconf-dickey` |
| `pcre2` | 10.42-4ubuntu2 | `libpcre2-8-0`、`libpcre2-16-0`、`libpcre2-32-0`、`libpcre2-posix3`、`libpcre2-dev`、`pcre2-utils` | 构建成功 |
| `libsepol` | 3.5-2build1 | `libsepol2`、`libsepol-dev`、`sepol-utils` | 构建成功 |
| `libselinux` | 3.5-2ubuntu2.1 | `libselinux1`、`libselinux1-dev`、`selinux-utils` | 需要目标 pkg-config 包装器、`nopython noruby` profile、target sysroot 的 pcre2/libsepol |
| `libzstd` | 1.5.5+dfsg2-2ubuntu0.1 | `libzstd1`、`libzstd-dev`、`zstd` | 构建成功；`zstd` 包依赖中仍带 `libgcc-s1-loong64-cross`，rootfs 不使用该可执行包 |
| `attr` | 1:2.5.2-1ubuntu0.1 | `libattr1`、`libattr1-dev`、`attr` | 构建成功 |
| `acl` | 2.3.2-1build1.1 | `libacl1`、`libacl1-dev`、`acl` | 构建成功 |
| `libmd` | 1.1.0-2build1.1 | `libmd0`、`libmd-dev` | 构建成功 |
| `bzip2` | 1.0.8-5.1ubuntu0.1 | `libbz2-1.0`、`libbz2-dev`、`bzip2`、`bzip2-doc`（all） | 构建成功 |
| `xz-utils` | 5.6.1+really5.4.5-1ubuntu0.4 | `liblzma5`、`liblzma-dev`、`xz-utils`、`xzdec` | 首轮 `override_dh_auto_build-indep` 失败，后用 `-B` 构建 arch 包成功 |
| `libcap2` | 1:2.66-5ubuntu2.4 | `libcap2`、`libcap2-bin`、`libcap-dev` | bootstrap 补丁：`PAM_CAP=no`、移除 `libpam-cap` 包及 `libcap2-bin` 的 Recommends、跳过上游 git clean 检查 |
| `libxcrypt` | 1:4.4.36-4build1 | `libcrypt1`、`libcrypt-dev`、`libxcrypt-source`（all） | 源码包不在初始 W3 清单中，2026-12-27 通过镜像补充下载；用于满足 `base-files` 的 `libcrypt1` 依赖 |

### 3.1 扩展 W3 包（2026-12-27，面向 systemd/apt 依赖）

为了继续构建 systemd/chrony/apt 和补全 rootfs 依赖，2026-12-27 又交叉构建了以下
Ubuntu Noble 源码包（产物仍在 `data/processed/w3-build/`，gitignored）：

| 源码包 | 源码版本 | 已产出的关键二进制包 | 备注 |
|---|---|---|---|
| `libcap-ng` | 0.8.4-2build2 | `libcap-ng0`、`libcap-ng-dev`、`libcap-ng-utils` | `nopython` 构建；bootstrap 补丁跳过 Python 目录移动 |
| `lz4` | 1.9.4-1build1.1 | `liblz4-1`、`liblz4-dev`、`lz4`、`liblz4-tool` | 构建成功 |
| `libgpg-error` | 1.47-3build2.1 | `libgpg-error0`、`libgpg-error-dev`、`gpgrt-tools` | 使用 `-B` 跳过 mingw 的 arch-indep 构建；已加入 `gpgrt-config` 交叉包装器 |
| `libgcrypt20` | 1.10.3-2ubuntu0.2 | `libgcrypt20`、`libgcrypt20-dev` | 使用 `-B` 跳过需要 TeX 的文档构建 |
| `util-linux` | 2.39.3-9ubuntu6.7 | stage1：`libblkid1`/`libblkid-dev`、`libmount1`/`libmount-dev`、`libuuid1`/`uuid-dev`、`libsmartcols1`/`libsmartcols-dev`、`libfdisk1`/`libfdisk-dev` | 完整 `util-linux`/`bsdutils` 二进制构建见 3.2 |
| `readline` | 8.2-4build1 | `libreadline8t64`、`libreadline-dev` | 使用 `cross` profile 跳过 `rlfe` 示例 |
| `openssl` | 3.0.13-0ubuntu3.18 | `openssl`、`libssl3t64`、`libssl-dev` | 使用 `-B`；构建成功 |
| `audit` | 1:3.1.2-2.1ubuntu0.1 | `libaudit1`、`libaudit-dev`、`libauparse0t64`、`libauparse-dev`、`auditd` | `nopython` + `pkg.audit.noldap`；bootstrap 补丁关闭 GSSAPI/AppArmor/libwrap，并保护 noldap 下缺少的 audispd-plugins 目录 |
| `procps` | 2:4.0.4-4ubuntu3.3 | `procps`、`libproc2-0`、`libproc2-dev` | bootstrap 补丁将 `--with-systemd` 改为 `--without-systemd` |
| `pam` | 1.5.3-5ubuntu5.7 | `libpam0g`、`libpam0g-dev`、`libpam-modules`、`libpam-modules-bin` | `stage1` 构建；bootstrap 补丁关闭 logind/db/econf/prelude/doc，audit 由 stage1 关闭 |
| `e2fsprogs` | 1.47.0-2.4~exp1ubuntu4.1 | 已完成（2026-12-27）：`e2fsprogs`、`libext2fs2t64`、`libcom-err2`、`libss2`、`libext2fs-dev`、`comerr-dev`、`ss-dev`、`logsave`、`e2fsck-static`、`e2fsprogs-l10n` | 使用 `pkg.e2fsprogs.no-fuse2fs`；bootstrap 补丁固定 systemd/udev 目录；`dpkg-shlibdeps` 合并多个 `-L` 后 `dh_shlibdeps` 通过；日志 `reports/work/w3-extra-e2fsprogs-retry3.log`；e2scrub_fail/5 个 systemd unit/udev 规则已包含在 `e2fsprogs` 包内；udeb 未构建（`noudeb`） |

2026-12-27 补充：`systemd` 255.4-1ubuntu8.19 已完成 seccomp 阶段 clean 构建（19 个 `.deb`，
`HAVE_SECCOMP=1`，libsystemd-shared 链接 libseccomp.so.2；补丁 0001/0004–0007；
`HAVE_KMOD=0`/`HAVE_DBUS=0` 的 bootstrap 裁剪；UEFI 阶段未做；详见
`docs/work/seccomp-systemd-build.md` 第 9 节、`reports/work/w3-extra-systemd-clean.log`）。

尚未构建但已下载源码（下一步候选）：

- `shadow` 1:4.13+dfsg1-4ubuntu3.4
- `perl` 5.38.2-3.2ubuntu0.9
- `debconf` 1.5.86ubuntu1

这些包需要更多目标 dev 包或 bootstrap 裁剪；不要直接在 x86 宿主上安装它们。

关键产物路径：

- W3 包：`data/processed/w3-build/<pkg>/*.deb`
- 目标 sysroot：`data/processed/w3-build/target-sysroot/`
- 含 gcc 的 rootfs：`data/processed/rootfs-w3/`
- 仅运行时 rootfs：`data/processed/rootfs-w3-boot/`
- 测试 initramfs：`data/processed/w3-initramfs.cpio.gz`
- init 静态程序：`data/processed/w3-build/w3-init`

---

## 4. 目标 sysroot 与交叉构建修正

### 4.1 target sysroot 组成

`data/processed/w3-build/target-sysroot/` 目前包含：

- glibc：`libc6`、`libc6-dev`、`libc-dev-bin`（来自 W2 `glibc-stage2`）；
- 内核头文件：`linux-libc-dev`（来自 `data/processed/kernel-build/main-linux-m1/`）；
- W2 目标库 dev/runtime：gmp、mpfr、mpc、isl、zlib（从 `data/processed/w2-build/target-libs/` 解包）；
- W3 runtime/dev：acl、attr、bzip2、libcap2、libcrypt、libmd、libselinux、libsepol、libzstd、
  ncurses、pcre2、xz-utils 等。

### 4.2 关键修正

1. **目标 `pkg-config` 包装器**：
   `reports/work/toolchain-cross-bin/loongarch64-linux-gnu-pkg-config` 把
   `PKG_CONFIG_LIBDIR` 指向 `$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu/pkgconfig` 等目录，
   `PKG_CONFIG_SYSROOT_DIR` 指向 sysroot。
2. **`dpkg-shlibdeps`/`dh_shlibdeps` 包装器**：
   优先搜索 `$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu`，再搜索宿主
   `/usr/loongarch64-linux-gnu/lib`；并通过 `-L reports/work/toolchain-cross-bin/target-shlibs.local`
   提供目标库的 shlibs 信息。2026-12-27 修复：Ubuntu dpkg-dev 1.22.6 的
   `dpkg-shlibdeps` 只保留最后一个 `-L`，因此包装器现在把所有附着式 `-L<file>`
   按出现顺序与 `target-shlibs.local`（兜底）合并到临时文件，只向真实工具传一个
   `-L`；调用方 shlibs 优先，失败时明确报错并清理临时文件。验证证据：
   `reports/work/w3-extra-e2fsprogs-shlibdeps-verify.log`。无 `-L` 时包装器还会合并
   `./debian/shlibs.local`（模拟 dpkg-shlibdeps 默认行为，2026-12-27 补充；合成 `e2fsck`
   测试通过）；因此 systemd 的 0006/0007 workaround 可在 M2/M3 清理。
3. **`target-shlibs.local` 覆盖**：
   已加入 gmp/mpfr/mpc/isl/zlib、pcre2、sepol、selinux、attr、acl、zstd、lzma、bz2、md、
   ncurses/tinfo、libcap/psx、libcrypt、glibc 各 soname（`libc`/`libm`/`libpthread`/`libdl`/
   `librt`/`libresolv`/`libutil`/`libanl`/`libnsl`/`ld-linux-loongarch-lp64d`）等。
   其中 `libbz2` 的 shlibs key 修正为 `libbz2 1.0`（之前误写为 `libbz2-1.0 0`）。
   2026-12-27 新增 libseccomp/libsystemd/libudev 条目（对应已构建的 libseccomp2、systemd、
   libudev1）。
4. **target `libc.so` 链接脚本**：
   W2 `libc6-dev` 的 `/usr/lib/loongarch64-linux-gnu/libc.so` 使用绝对路径，直接放进
   target sysroot 后交叉链接会去宿主 `/lib/loongarch64-linux-gnu/libc.so.6` 找文件而失败。
   当前 sysroot 中改为相对名称的 linker script：
   ```ld
   OUTPUT_FORMAT(elf64-loongarch)
   GROUP ( libc.so.6 libc_nonshared.a AS_NEEDED ( ld-linux-loongarch-lp64d.so.1 ) )
   ```
   这样 `-L$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu` 可以正确链接目标 libc。
5. **`QEMU_LD_PREFIX`**：
   用于构建期执行目标二进制（help2man、测试程序）；不改变目标包内容。

---

## 5. 源码包补丁与偏差

正式补丁在 `patches/` 下按源码包分目录；当前 W3 相关补丁：

| 补丁 | 作用 | 后续处理 |
|---|---|---|
| `patches/base-passwd/0001-bootstrap-disable-selinux.patch` | 关闭 SELinux | M2/M3 恢复 |
| `patches/base-passwd/0002-bootstrap-disable-debconf.patch` | 关闭 debconf | M2/M3 评估恢复 |
| `patches/sed/0001-bootstrap-rm-rf-info.patch` | `rmdir` → `rm -rf` | 仅为 bootstrap 规避 |
| `patches/bash/0001-bootstrap-skip-static-bash.patch` | 跳过 `bash-static` | M2/M3 恢复 |
| `patches/bash/0002-bootstrap-skip-doc-package-under-nodoc.patch` | `nodoc` 下跳过 `bash-doc` 安装步骤，并让 `binary` 只构建 arch 包 | 仅 M1 bootstrap |
| `patches/libcap2/0001-bootstrap-disable-pam.patch` | `FORCELINKPAM=no`、`PAM_CAP=no` | 构建 target libpam 后恢复 |
| `patches/libcap2/0002-bootstrap-skip-libpam-cap.patch` | 移除 `libpam-cap` 二进制包和 Recommends | 同上 |
| `patches/libcap2/0003-bootstrap-skip-git-clean-check.patch` | 跳过上游 `make distclean` 的 `git status` 检查 | 仅工作区在 Git 仓库内时的 bootstrap 规避 |

W3 构建偏差：

- 全部使用 `dpkg-buildpackage -a loong64 -d -b -uc -us`，即 `-d` 跳过 Build-Depends；
- `DEB_BUILD_PROFILES="nocheck nodoc"`、`DEB_BUILD_OPTIONS="nocheck nodoc"`；
- 未做干净 buildd，未运行完整测试套件；
- 部分包使用 `-B`（arch-only）或 `-nc`（不 clean）重试，具体日志见下。

---

## 6. rootfs 组装

脚本：`scripts/bootstrap/assemble-w3-rootfs.sh`

```bash
# 含 gcc-13 的 rootfs（用于 qemu-user chroot 原生编译测试）
scripts/bootstrap/assemble-w3-rootfs.sh --with-gcc

# 仅运行时 rootfs（用于 qemu-system / initramfs）
ROOTFS=$PWD/data/processed/rootfs-w3-boot \
  scripts/bootstrap/assemble-w3-rootfs.sh --runtime-only
```

组装逻辑：

1. 先解包 `base-files`，由它创建 `/bin -> usr/bin`、`/lib -> usr/lib`、
   `/lib64 -> usr/lib64`、`/sbin -> usr/sbin`；
2. 解包 W3/W2 运行时包；
3. 若 `--with-gcc`，额外解包 `libc6-dev`、`libc-dev-bin`、`linux-libc-dev`、
   `gcc-13`/`cpp-13`/`gcc-13-loongarch64-linux-gnu`/`cpp-13-loongarch64-linux-gnu`、
   `libgcc-13-dev`、`libstdc++-13-dev`、binutils 系列；
4. 从 `data/raw/w3/runtime-cross/*.deb` 提取目标运行时库到
   `$ROOTFS/usr/lib/loongarch64-linux-gnu/`，并写入 `/etc/w3-bootstrap-inputs.txt`；
5. 创建 `/dev`、`/proc`、`/sys`、`/tmp`、`/run`、`/var` 等目录和设备节点；
6. 生成 `/etc/passwd`、`/etc/group`（来自 base-passwd 的 master 文件）、`/etc/shadow`、
   `/etc/hostname`、`/etc/hosts`、`/etc/fstab`、`/etc/nsswitch.conf`、`/etc/shells`、
   `/etc/resolv.conf`、`/etc/mtab`；
7. 创建空 `/var/lib/dpkg/status` 和 `/var/lib/dpkg/available`，为后续 `dpkg --root` 测试留空库；
8. 写入 `/etc/ld.so.conf` 和 `/etc/ld.so.conf.d/loong64.conf`。

当前 rootfs 大小：

- 含 gcc：约 255 MiB；
- 仅运行时：约 70 MiB。

---

## 7. 验证结果

### 7.1 qemu-user chroot（成功）

脚本：`scripts/test/qemu-chroot-w3.sh`
日志：`reports/work/qemu-chroot-w3.log`

实际结果（2026-12-27）：

```text
W3_CHROOT_OK
kernel: Linux 6.8.0-124-generic loongarch64
arch: loongarch64
os: Ubuntu 24.04 LTS
shell: /usr/bin/dash
gcc: gcc-13 (Ubuntu 13.3.0-6ubuntu2~24.04.2) 13.3.0
ld: GNU ld (GNU Binutils for Ubuntu) 2.42
hello from W3 chroot native gcc
W3_CHROOT_COMPILE_OK
chroot_rc=0
```

含义：

- rootfs 中的 `/bin/sh`（dash）、coreutils、gcc-13、binutils、glibc、目标库可运行；
- 在 chroot 中用 rootfs 自带的 gcc-13 编译 hello 并运行成功；
- 这是 **qemu-user** 测试，不是内核/真机启动，也不是 dpkg/apt 安装测试。

### 7.2 initramfs（已生成）

脚本：`scripts/bootstrap/make-w3-initramfs.sh`
日志：`reports/work/w3-initramfs.log`

- init：`scripts/bootstrap/w3-init.c`，静态链接，挂载 `/proc`、`/sys`、`/dev`、`/dev/pts`，
  执行目标 shell、gcc 检查（若存在），最后调用 `reboot(RB_POWER_OFF)`；
- initramfs：`data/processed/w3-initramfs.cpio.gz`，约 27 MiB，
  SHA256 `54fee75d33846bb8b542ccade44a168137507b17b9a6d56b63fc6a31843774ed`
  （2026-12-27 01:55 重建，含静态 `/init`；如重建请以新日志为准）。

### 7.3 qemu-system（QEMU 8.2 失败；QEMU 9.1 成功）

脚本：`scripts/test/qemu-system-w3.sh`
日志：`reports/work/qemu-system-w3.log`

QEMU 8.2.2 的历史结果：

- 使用宿主 Ubuntu 24.04 的 `qemu-system-loongarch64` **8.2.2**；
- 传入 `-kernel vmlinux -initrd w3-initramfs.cpio.gz -append "console=ttyS0 rdinit=/init panic=-1"`；
- 没有串口输出，最终超时；`in_asm` 跟踪显示内核执行到 `sparse_init()` 后 panic，
  panic 字符串为 `%s: Failed to allocate %lu bytes align=0x%lx`（memblock 分配失败），
  即内核没有拿到可用的内存信息；
- 根因判断：QEMU 8.2 的 LoongArch **direct kernel boot** 只加载 ELF 并设置入口，
  不设置 `a0/a1/a2`、不传 cmdline/initrd、不提供 EFI system table/FDT 引导信息；
  QEMU 9.1 的 `hw/loongarch/boot.c` 才加入 `init_boot_rom`/`init_cmdline`/
  `init_systab`/initrd 加载逻辑。证据：QEMU v9.1.0 `hw/loongarch/boot.c` 与本机
  QEMU 8.2 源码行为对比；本次 QEMU 8.2 的 in_asm 跟踪和 panic 位置。
- 因此 W3 的 qemu-system 启动测试需要 QEMU 9.1 或更新版本；工作区本地 QEMU 9.1
  已构建完成，见下一节。

QEMU 9.1.0 的结果（2026-12-27 01:55，成功）：

- 使用 `data/processed/qemu-9.1-install/bin/qemu-system-loongarch64`（版本 9.1.0）；
- 命令由 `scripts/test/qemu-system-w3.sh` 执行；
- 串口日志关键输出：
  ```text
  [    0.000000] Linux version 6.8.12 ...
  [    0.000000] Kernel command line: console=ttyS0 rdinit=/init panic=-1
  ...
  [    2.123581] Run /init as init process
  W3_INIT_START
  W3_INIT_UID=0
  w3-init: $ /bin/uname -a
  Linux (none) 6.8.12 ... loongarch64 loongarch64 loongarch64 GNU/Linux
  w3-init: $ cat /etc/os-release
  PRETTY_NAME="Ubuntu 24.04 LTS"
  ...
  W3_SHELL_OK
  hello from W3 rootfs
  ...
  W3_INIT_DONE
  [    2.456089] reboot: Power off not available: System halted instead
  ```
- QEMU 无固件 direct boot 没有 ACPI poweroff，内核在 `W3_INIT_DONE` 后报告
  “System halted instead”；测试脚本检测到标记后主动终止 QEMU，脚本返回 `qemu_rc=0`。
- 日志：`reports/work/qemu-system-w3.log`；脚本末尾输出
  `W3_INIT_DONE_FOUND=yes`、`W3_SHELL_OK_FOUND=yes`。
- 这证明：内核成功建立内存、挂载 initramfs、启动静态 `/init`、执行目标 rootfs 中的
  `/bin/uname`、`/bin/sh`（dash）和 `cat /etc/os-release`。**仍是 QEMU 证据，不是真机证据。**

### 7.4 dpkg --root 预检（x86 构建机，非验收）

> 用户已明确要求 DSH x86 机器只做构建、不做试验机。下面只记录一次历史性的依赖顺序预检，
> **不作为 M1 验收，也不再在 x86 上继续目标系统安装测试**；后续按 ADR 0005 在 openEuler
> 专用 VM/独立 rootfs 中重做。

- 方法：把 `rootfs-w3-boot` 复制为 `rootfs-w3-dpkgtest`，在宿主用
  `dpkg --root=... --admindir=.../var/lib/dpkg --force-architecture -i <debs>` 预检；
  `--force-architecture` 仅因为宿主 dpkg 是 amd64。
- 结果：基础库（libc6、libcrypt1、libbz2-1.0、liblzma5、libmd0、libzstd1、libpcre2-8-0、
  libselinux1、libsepol2、libcap2、libacl1、libattr1、libtinfo6、libncursesw6、libncurses6、
  ncurses-base、mawk、base-passwd、xz-utils、libcap2-bin）可以 unpack/configure；
  同一批中的 `base-files`、`debianutils`、`dpkg`、`dash`、`bash`、`coreutils`、`diffutils`、
  `findutils`、`hostname`、`ncurses-bin`、`tar`、`grep`、`gzip`、`sed` 因 pre-depends
  未配置而失败。
- 发现：
  1. `base-files` 的 `Pre-Depends: awk`，必须先安装并配置提供 `awk` 的 `mawk`；
  2. `libc6` 的 postinst 调用了 `which`，当前 rootfs 没有 `/usr/bin/which`（`debianutils`
     提供 `which.debianutils`，alternatives 尚未建立）；需要安装 `debianutils` 后复核；
  3. dpkg 在同一调用中先 unpack、最后 configure，因此同一批中依赖其他包的 pre-depends
     会失败；实际安装应分层：先 `libc6`，再基础库 + `mawk`/`tar`/`grep`/`gzip`/`sed`，
     再 `base-files`/`base-passwd`/`debianutils`/`dpkg`/`dash`/`bash`/`coreutils` 等。
- 证据：`reports/work/w3-dpkg-root-prelim.log`；临时目录 `rootfs-w3-dpkgtest` 已删除。
- **后续（2026-12-27，dpkg 部分已完成）**：在龙芯主机专用 VM（TCG，M1-vm）中按分层重做，
  38 个基础包分 5 层安装，全部 rc=0、每层 `dpkg --audit` clean、38/38、
  `M1_DPKG_FAILURES=0`、`M1_VM_TCG_DPKG_OK`；日志 `reports/work/m1-vm-tcg-dpkg.log`。
  详见 `docs/work/m1-vm.md` 第 6 节。apt 尚未构建/测试。

---

## 8. QEMU 9.1 测试模拟器（已构建并安装到工作区）

- 源码：`data/raw/qemu/qemu-9.1.0.tar.xz`
  SHA256 `816b7022a8ba7c2ac30e2e0cf973e826f6bcc8505339603212c5ede8e94d7834`；
- 源码树：`data/processed/qemu-9.1-src/`；
- 构建树：`data/processed/qemu-9.1-build/`；
- 安装前缀（本地）：`data/processed/qemu-9.1-install/`；
- 版本：`QEMU emulator version 9.1.0`；可执行文件
  `data/processed/qemu-9.1-install/bin/qemu-system-loongarch64`；
- 配置日志：`reports/work/qemu-9.1-configure.log`；
- 构建日志：`reports/work/qemu-9.1-build.log`；
- 安装日志：`reports/work/qemu-9.1-install.log`；构建/安装退出码 0；
- 配置参数（仅 loongarch64-softmmu，关闭 GUI/文档/工具等）：
  ```text
  --prefix=.../data/processed/qemu-9.1-install
  --target-list=loongarch64-softmmu
  --disable-docs --disable-werror --disable-gtk --disable-sdl --disable-vnc
  --disable-spice --disable-opengl --disable-dbus-display --disable-tools
  --disable-guest-agent --disable-glusterfs --disable-libssh --disable-libiscsi
  --disable-libnfs --disable-rbd --disable-numa --disable-capstone --disable-slirp
  --disable-brlapi --disable-curses --disable-linux-aio --disable-linux-io-uring
  --disable-usb-redir --disable-vde --disable-tpm --disable-libpmem --disable-libdaxctl
  --disable-replication --disable-vhost-user --disable-vhost-vdpa --disable-vhost-kernel
  --disable-vhost-net --disable-vhost-crypto
  ```
- 使用方式：
  ```bash
  QEMU=$PWD/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64 \
    scripts/test/qemu-system-w3.sh
  ```
- 已用该二进制完成 7.3 的启动冒烟。

---

## 9. 已知限制与后续

1. dpkg 安装已在 M1-vm 专用 VM（TCG）中验证（5 层 38 包、rc=0、audit clean）；apt 尚未
   构建/测试；原始 `rootfs-w3-boot` 的 `/var/lib/dpkg/status` 仍为空（测试使用独立
   initramfs 副本）。非致命警告 `which: not found`/`deb-systemd-helper: not found` 见
   `docs/work/m1-vm.md` 第 6 节。
2. `gcc-13` 的 `libcc1-0` 未构建；当前编译 hello 不需要它，但完整 gcc 包装依赖不完整。
3. `gcc-13` 的交叉构建依赖 `libgcc-s1-loong64-cross` 等 cross 包，rootfs 中的运行时库
   也来自 cross runtime；M2/M3 需要原生重建或明确记录为 bootstrap 输入。
4. `bash-static`、`bash-doc`、`libpam-cap`、部分 selinux/debconf 能力被临时关闭；
   M2/M3 需要恢复并重建。
5. systemd 255.4 seccomp 阶段已 clean 构建（19 个 `.deb`，`HAVE_SECCOMP=1`；kmod/dbus 为
   bootstrap 裁剪，UEFI 阶段未做）；chrony/apt 未构建；QEMU 9.1 内核启动已成功；未做真机启动。
6. 龙芯 openEuler 主机已 SSH 接入并完成只读硬件采集；M1-vm 启动与 dpkg 基础包安装已在
   专用 VM（TCG）通过；KVM 因宿主 5.10 KVM ABI 不兼容失败（后续优化）；M1-baremetal
   真机验收未进行（需用户批准）。见 `docs/work/m1-vm.md`、ADR 0005。

下一步建议：

1. dpkg 基础包已在 M1-vm 专用 VM（TCG）通过（38 包、5 层、audit clean）；下一步在专用 VM
   中执行 apt/完整安装流程测试（apt 尚未构建）；**不要在 DSH x86 构建机上做目标系统安装测试**；
2. 继续按 ADR 0003 构建 chrony/apt；systemd seccomp 阶段已完成，kmod/dbus 裁剪与 UEFI
   阶段列入 M2/M3；
3. 补充 `libcc1-0`、`bash-static`、`libpam-cap` 等缺口；补建 libkmod/libdbus 等目标包；
4. 硬件只读采集已完成（`docs/work/qa-hardware.md` 4.9）；M1-baremetal 验收需用户另行批准，
   KVM 兼容性作为后续优化（见 `docs/work/m1-vm.md`）。
