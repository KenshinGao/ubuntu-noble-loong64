# T9：libseccomp loong64 交叉构建记录（2026-12-26）

> 任务：T9（第二轮；等 toolchain-eng 安装 W2 宿主工具后开始实际构建）
> 负责人：`seccomp-systemd-eng`
> 写入范围：`docs/work/seccomp-systemd*.md`、`patches/libseccomp/`、`patches/systemd/`、
> `reports/work/seccomp-*`、`data/processed/libseccomp-build/`、`data/raw/work/libseccomp/`
> 状态：**交叉构建成功（exit 0）并产出 loong64 .deb；未在 loong64 原生内核/rootfs 中安装运行。**
>
> **T20 增补（2026-12-27）**：systemd 255.4 seccomp 阶段交叉构建记录见文末第 9 节；
> 第 1–8 节 T9 内容保持不变。本次只做 seccomp 阶段（保留 0001，不应用 0002/0003、不做 UEFI）。
>
> **T20 最终结果**：在 4 个显式 bootstrap 补丁（0004–0007）后 clean 重跑
> `dpkg-buildpackage` **rc=0**，产出 19 个 `.deb`（+15 个 `.ddeb`、`.changes`、`.buildinfo`）；
> `HAVE_SECCOMP=1`。kmod/dbus 与共享 wrapper 的恢复/后续项见 9.8。

---

## 1. 任务与结论

- 使用 ADR 0003 采纳的推荐 8 补丁系列 `patches/libseccomp/series.ubuntu`，在 Ubuntu Noble
  `libseccomp 2.5.5-1ubuntu3.1` 上对 `loong64` 做 Debian 交叉构建。
- 结果：**`dpkg-buildpackage -b -a loong64 -d -uc -us -j4` 退出码 0**，产出
  `libseccomp2`、`libseccomp-dev`、`seccomp` 三个 `Architecture: loong64` 的 .deb 以及
  对应 dbgsym `.ddeb`、`.changes`、`.buildinfo`。
- 构建环境需要两个**只影响构建、不改宿主、不改包源码**的 workaround：
  1. PATH 前置符号链接，提供无版本号 `loongarch64-linux-gnu-gcc/g++/cpp`；
  2. `dh_shlibdeps` 包装器，追加 `-l/usr/loongarch64-linux-gnu/lib`。
- 未构建 `python3-seccomp`（`DEB_BUILD_PROFILES=nopython`；宿主无目标 Python dev/cython），
  未在交叉构建中运行测试（`DEB_BUILD_OPTIONS=nocheck`）。测试证据来自 T3 在 x86_64 宿主
  对同一补丁系列的完整 `make check`（8656 通过 / 0 失败 / 83 跳过），以及本次对产物 .deb
  的 qemu-user 冒烟。

---

## 2. 宿主工具就绪检查（2026-12-26 14:29–14:31 UTC）

toolchain-eng 的 T7 安装完成前（14:30:05）检查：`debhelper`、`quilt`、`gperf` 缺失；
`dpkg-dev 1.22.6ubuntu6.7` 与交叉工具链已安装。14:31 后检查：

| 工具 | 状态 |
|---|---|
| `dh` / `debhelper` | 已安装 `13.14.1ubuntu5` |
| `quilt` | 已安装 `0.67+really0.67-4` |
| `gperf` | 已安装 `3.1-1build1` |
| `dpkg-buildpackage` / `dpkg-dev` | `1.22.6ubuntu6.7` |
| `loongarch64-linux-gnu-gcc-13` | `13.3.0-6ubuntu2~24.04cross1` |
| `loongarch64-linux-gnu-gcc-14` | `14.2.0-4ubuntu2~24.04cross1` |
| `libc6-dev-loong64-cross` | `2.39-0ubuntu8.2cross1` |
| `linux-libc-dev-loong64-cross` | `6.8.0-39.39cross1` |
| `binutils-loongarch64-linux-gnu` | `2.42-4ubuntu2.12` |
| `qemu-loongarch64-static` | 已安装（宿主原有） |

- 无版本号 `loongarch64-linux-gnu-gcc` / `g++` / `cpp` **不存在**，只有 `-13`/`-14` 后缀
  二进制。构建时通过 `data/raw/work/libseccomp/t9-bin/` 中的符号链接解决。
- 安装日志：`reports/work/toolchain-t7-install.log`（toolchain-eng 所有）。
- 本任务未执行任何 `apt install/remove/upgrade`、未修改宿主 `/etc` 或系统目录。

---

## 3. 静态验证（构建前）

日志：`reports/work/seccomp-libseccomp-static-apply.log`、
`reports/work/seccomp-libseccomp-static-verify.log`。

- 在 `data/raw/work/libseccomp/t9-static/libseccomp-2.5.5`（orig + Ubuntu
  `2.5.5-1ubuntu3.1` 的 `debian/` + 本仓库 8 个补丁 + `series.ubuntu`）上执行
  `dpkg-source --before-build .`：**退出码 0**，10 个补丁按顺序应用成功。
- 应用后 `src/arch-loongarch64.c/.h` 存在；`src/syscalls.csv` 首行为
  `#syscall (v6.12.0-rc5 2024-10-31),...,loongarch64,...`。
- 8 个补丁的 SHA256 与 `patches/libseccomp/README.md` 记录一致；补丁头中的上游 commit
  与 README 3.2 节一致。
- 原 Ubuntu 源码 `debian/patches/series` 只有 2 个 Python 补丁；`series.ubuntu` 在其后追加
  8 个，顺序与 T3 文档一致。

---

## 4. 构建命令与环境

工作目录：`data/processed/libseccomp-build/libseccomp-2.5.5`（gitignored）。

```bash
# 构建树准备（干净树）
tar -xzf data/raw/work/libseccomp/libseccomp_2.5.5.orig.tar.gz \
  -C data/processed/libseccomp-build
cp -a data/processed/sources/ubuntu/libseccomp_2.5.5-1ubuntu3.1/debian \
  data/processed/libseccomp-build/libseccomp-2.5.5/debian
cp patches/libseccomp/*.patch \
  data/processed/libseccomp-build/libseccomp-2.5.5/debian/patches/
cp patches/libseccomp/series.ubuntu \
  data/processed/libseccomp-build/libseccomp-2.5.5/debian/patches/series

# 构建环境
export PATH="/data/dsh/ubuntu-loongarch64/data/raw/work/libseccomp/t9-bin:$PATH"
export DEB_BUILD_PROFILES=nopython
export DEB_BUILD_OPTIONS=nocheck
export CC=loongarch64-linux-gnu-gcc-13
export CXX=loongarch64-linux-gnu-g++-13

# 实际构建命令
cd data/processed/libseccomp-build/libseccomp-2.5.5
dpkg-buildpackage -b -a loong64 -d -uc -us -j4
```

- `-b`：仅二进制包；`-a loong64`：目标架构；`-d`：跳过 Build-Depends 检查（宿主的
  `loong64` 目标 build-deps 不在 dpkg 数据库，且使用 `nopython`/`nocheck` 裁剪）；
  `-uc -us`：不签名；`-j4`：并行度限制为 4（宿主内存约 7 GiB）。
- `DEB_BUILD_PROFILES=nopython`：跳过 `python3-seccomp`/cython3/目标 Python 构建依赖
  （`debian/rules` 用 `nopython` 分支）。
- `DEB_BUILD_OPTIONS=nocheck`：交叉构建时跳过测试；测试另见第 7 节。
- 构建日志：`reports/work/seccomp-libseccomp-build.log`（完整命令输出 + `EXIT_CODE=0`）。
- 失败尝试日志：`reports/work/seccomp-libseccomp-build-attempt1.log`（见 5.2）。

### 4.1 构建环境 workaround（不改宿主、不改包源码）

1. `data/raw/work/libseccomp/t9-bin/` 下三个符号链接：
   - `loongarch64-linux-gnu-gcc -> /usr/bin/loongarch64-linux-gnu-gcc-13`
   - `loongarch64-linux-gnu-g++ -> /usr/bin/loongarch64-linux-gnu-g++-13`
   - `loongarch64-linux-gnu-cpp -> /usr/bin/loongarch64-linux-gnu-cpp-13`
   `dh_auto_configure`/autoconf 按 `--host=loongarch64-linux-gnu` 查找无版本号交叉工具，
   宿主未提供；符号链接放在本任务工作目录，不改 `/usr/bin`。
2. `data/raw/work/libseccomp/t9-bin/dh_shlibdeps`：
   ```sh
   #!/bin/sh
   exec /usr/bin/dh_shlibdeps -l/usr/loongarch64-linux-gnu/lib "$@"
   ```
   原因：交叉 `libc.so.6` / `ld-linux-loongarch-lp64d.so.1` 在
   `/usr/loongarch64-linux-gnu/lib`，而 `dpkg-shlibdeps` 默认按多架构路径
   `/usr/lib/loongarch64-linux-gnu`、`/lib/loongarch64-linux-gnu` 查找，导致
   `dh_shlibdeps` 失败（见 5.2）。追加 `-l` 后 `dpkg-shlibdeps` 正确解析出
   `libc6:loong64 (>= 2.39)`。

> 这两个 workaround 只用于本次交叉构建验证。后续正式构建（buildfarm/W3）应把等价逻辑
> 固化到构建脚本或构建 chroot 中，而不是依赖临时 PATH 包装器；本任务未修改
> `debian/rules`，也未把它们加入 `series.ubuntu`。

---

## 5. 结果

### 5.1 最终构建（attempt 2）

- **退出码：0**（`reports/work/seccomp-libseccomp-build.log` 末尾 `EXIT_CODE=0`）。
- 构建过程中仅见两类非致命信息：
  - `configure: WARNING: using cross tools not prefixed with host triplet`：libtool 检查
    宿主 `file` 工具时的提示（无 `loongarch64-linux-gnu-file`），不影响产物；
  - `gen_bpf.c:2077: warning: storing the address of local variable 'pseudo_arch' ...`
    上游 2.5.5 在 GCC 13 下的编译警告，未导致失败；需在原生构建/后续版本中继续观察。
- `dh_missing` 未报告缺失文件；`dpkg-source --after-build` 正常逆序撤销 10 个补丁。

### 5.2 首次失败（attempt 1）

- 失败阶段：`dh_shlibdeps`。
- 错误：
  ```text
  dpkg-shlibdeps: error: cannot find library libc.so.6 needed by
    debian/libseccomp2/usr/lib/loongarch64-linux-gnu/libseccomp.so.2.5.5
  dpkg-shlibdeps: error: cannot find library ld-linux-loongarch-lp64d.so.1 ...
  dh_shlibdeps: error: dpkg-shlibdeps ... returned exit code 2
  ```
- 原因：交叉 libc 位于 `/usr/loongarch64-linux-gnu/lib`，不在 `dpkg-shlibdeps` 的默认
  多架构搜索路径；不是补丁或编译问题。
- 解决：按 4.1 的 `dh_shlibdeps` 包装器追加 `-l/usr/loongarch64-linux-gnu/lib` 后重跑，
  成功。手动验证：
  ```text
  $ dpkg-shlibdeps -O -l/usr/loongarch64-linux-gnu/lib \
      debian/libseccomp2/usr/lib/loongarch64-linux-gnu/libseccomp.so.2.5.5
  shlibs:Depends=libc6:loong64 (>= 2.39)
  ```

### 5.3 产物清单与 SHA256

产物目录：`data/processed/libseccomp-build/`（gitignored）。

| 文件 | 大小 | SHA256 |
|---|---:|---|
| `libseccomp2_2.5.5-1ubuntu3.1_loong64.deb` | 54,300 | `538f21fa8a77d141308fae62bcb1afa316068091cb617bfe6401a8d6b2b49a81` |
| `libseccomp-dev_2.5.5-1ubuntu3.1_loong64.deb` | 166,900 | `973699ecacc465ce8f0aebb9358f5b30d01dc2ec36ceb3a64a275cfbe5e6f02e` |
| `seccomp_2.5.5-1ubuntu3.1_loong64.deb` | 9,378 | `c8ae60c40656056e8acf954eab68bd67c96b277b3893ab1f0aaf9061fd96845e` |
| `libseccomp2-dbgsym_2.5.5-1ubuntu3.1_loong64.ddeb` | 93,968 | `243bc9a97ff9ad58c24b88aedc873b9bc2b44779de9d8544c704be6273ee4718` |
| `seccomp-dbgsym_2.5.5-1ubuntu3.1_loong64.ddeb` | 5,568 | `cbb4409f82f79d6f78b019c3ea5da4ebf4a03958a6f5c88282403c5a8fe3e6f5` |
| `libseccomp_2.5.5-1ubuntu3.1_loong64.changes` | 2,711 | `aa3ec6a4ed853984a9b30931657ba62cd2a79ec6ab4a852f835712fa2210901a` |
| `libseccomp_2.5.5-1ubuntu3.1_loong64.buildinfo` | 7,484 | `23dac17ee4c584c7791babdc20addb620d905059016b210eacc7f48f4781ad5b` |

### 5.4 .deb 元数据与文件列表

完整内容见 `reports/work/seccomp-libseccomp-deb-info.txt`；摘要：

- `libseccomp2`：`Architecture: loong64`；`Depends: libc6:loong64 (>= 2.39)`；
  文件 `usr/lib/loongarch64-linux-gnu/libseccomp.so.2.5.5`（ELF 64-bit LSB shared
  object, LoongArch, stripped）、符号链接 `libseccomp.so.2`、文档。
- `libseccomp-dev`：`Architecture: loong64`；`Depends: libseccomp2 (= 2.5.5-1ubuntu3.1)`；
  文件 `usr/include/seccomp.h`、`seccomp-syscalls.h`、
  `usr/lib/loongarch64-linux-gnu/libseccomp.a`、`libseccomp.so` 符号链接、
  `pkgconfig/libseccomp.pc`、man3 页面与文档。
- `seccomp`：`Architecture: loong64`；
  `Depends: libc6:loong64 (>= 2.39), libseccomp2 (>= 2.2.1)`；文件
  `usr/bin/scmp_sys_resolver`（ELF 64-bit LSB executable, LoongArch, stripped）与 man1。
- 没有 `python3-seccomp` 包（`nopython` profile）。
- `libseccomp-dev` 的 `libseccomp.so` 链接目标在 `libseccomp2` 包内，这是 Debian
  打包的原有拆分方式；`.deb` 内容符合预期。
- 注意：交叉 `dpkg-shlibdeps` 生成的依赖带架构限定符
  （`libc6:loong64 (>= 2.39)`）；原生 loong64 构建通常输出 `libc6 (>= 2.39)`。
  两者在 loong64 系统上均可解析，但正式仓库重建时应以原生构建产物为准并复核依赖文本。

### 5.5 qemu-user 冒烟

日志：`reports/work/seccomp-libseccomp-qemu-smoke.log`。

从 `.deb` 解包后，用 `QEMU_LD_PREFIX=/usr/loongarch64-linux-gnu` +
`LD_LIBRARY_PATH=<解包的 libseccomp2>/usr/lib/loongarch64-linux-gnu` 运行
`scmp_sys_resolver`：

```text
fstat        80
newfstatat   79
openat       56
read         63
write        64
clone3       435
statx        291
native (no -a) under qemu: fstat 80
```

再用 `libseccomp-dev` 的头文件与静态 `libseccomp.a` 编译一个最小程序，在 qemu 下运行：

```text
arch_remove=0 arch_add=0
resolve fstat=80 newfstatat=79
rule_add fstat=0
rule_add newfstatat=0
# PFC 中显示:
# filter for syscall "fstat" (80)
# filter for syscall "newfstatat" (79)
```

即：**实际产出的 loong64 .deb 中，fstat/newfstatat 规则为真实号 80/79，规则添加返回 0**；
这验证了 ADR 0003 选择 8 补丁（含 6.12 表补丁）的效果。

---

## 6. 未完成 / 未验证

- 未在 loong64 原生内核或 rootfs 中安装这些 .deb、未运行 `make check` 或真实
  `seccomp_load()`（qemu-user 对 libseccomp 的 seccomp API 探测/导出支持有限，T3 已验证
  直接跑 test 38 会退出 14；不能作为原生通过）。
- 未构建 `python3-seccomp`（需目标 Python dev/cython3；本次 `nopython`）。
- 未运行 valgrind 测试（宿主无 valgrind）。
- 未构建/测试 systemd、chrony、apt（T9 只做 libseccomp；ADR 0003 后续步骤）。
- 交叉构建用了 `-d` 跳过 Build-Depends 检查（ADR 0003 对 W2 允许的偏差思路；T9 需记录
  实际使用的宿主工具，见第 2 节）。正式仓库构建应补 `dpkg-checkbuilddeps` 审计。
  本次审计记录（`reports/work/seccomp-libseccomp-checkbuilddeps.log`）：
  `DEB_BUILD_PROFILES=nopython DEB_BUILD_OPTIONS=nocheck dpkg-checkbuilddeps -a loong64`
  只报告 `Unmet build dependencies: linux-libc-dev`（exit 1）；宿主提供的是
  `linux-libc-dev:amd64` 与 `linux-libc-dev-loong64-cross`，交叉编译器实际使用
  `-cross` 头文件。严格满足 loong64 Build-Depends 需要在构建 chroot 中安装目标架构
  `linux-libc-dev`（W3 本地仓库/rootfs 阶段处理）。
- `linux-libc-dev-loong64-cross` 为 6.8.0-39.39cross1，不含 `__ARCH_WANT_NEW_STAT`；
  libseccomp 本身按名字解析已正确，但后续 chrony/apt 用 `SCMP_SYS()` 时仍需内核组
  提供 6.8.0-163+ 或等效 `linux-libc-dev`（T3 已记录）。

---

## 7. 与 T3 测试证据的关系

- T3（x86_64 宿主）对 `series.ubuntu` 的完整 `make check`：8656 通过 / 0 失败 / 83 跳过
  （valgrind 未安装）。
- 本次 T9 交叉构建成功产出 loong64 .deb；qemu 冒烟确认 `scmp_sys_resolver` 与规则添加的
  fstat/newfstatat 号。
- 两者结合：补丁系列在宿主上测试通过，且能交叉构建出可安装形态的 loong64 二进制；
  但 **“loong64 原生内核上运行/安装”仍未验证**（等 W3 rootfs/真机）。

---

## 8. 产出文件（本任务写入范围）

```text
docs/work/seccomp-systemd.md          （已更新：实际构建结果/待验证/风险/文件清单）
docs/work/seccomp-systemd-build.md     （本文件）

reports/work/seccomp-libseccomp-static-apply.log
reports/work/seccomp-libseccomp-static-verify.log
reports/work/seccomp-libseccomp-build.log
reports/work/seccomp-libseccomp-build-attempt1.log
reports/work/seccomp-libseccomp-deb-info.txt
reports/work/seccomp-libseccomp-qemu-smoke.log
reports/work/seccomp-libseccomp-checkbuilddeps.log

data/processed/libseccomp-build/        （gitignored：构建树 + .deb/.ddeb/.changes/.buildinfo）
data/raw/work/libseccomp/t9-static/     （gitignored：静态应用验证树）
data/raw/work/libseccomp/t9-bin/        （gitignored：构建环境符号链接 + dh_shlibdeps 包装器）
```

未修改宿主系统（`apt install/remove/upgrade` 均由 toolchain-eng 执行）；未执行
`git commit/checkout/reset`；未修改 `patches/libseccomp/series.ubuntu` 的内容。

---

## 9. T20：systemd 255.4 seccomp 阶段交叉构建（2026-12-27）

> 负责人：`systemd-eng`。写入范围：`patches/systemd/`、`data/processed/w3-build/systemd/`、
> `reports/work/w3-extra-systemd*.log`、本文件。
> 状态：**初始 clean 构建 configure/编译成功，`HAVE_SECCOMP=1`，但在 `dh_install` 因缺
> kmod 生成物与 cross 构建不生成 D-Bus 接口 XML 而 rc=2（见 9.5）；按 lead 指示加入
> 0004–0007 四个显式 bootstrap 补丁后，最终 clean 重跑 `dpkg-buildpackage` **rc=0**，
> 产出 19 个 `.deb` (+15 `.ddeb`、`.changes`、`.buildinfo`)（见 9.8）。** 未应用
> 0002/0003（UEFI），未构建 UEFI 阶段。`HAVE_KMOD=0`、`HAVE_DBUS=0` 仍为当前配置，
> 被移除的安装条目是 M2/M3 恢复项；未静默关闭 seccomp。

### 9.1 根因：`TARGET_SYSROOT` 未进入 meson cross file

`scripts/bootstrap/build-w3-simple.sh` 导出 `TARGET_SYSROOT`、`DEB_CPPFLAGS_APPEND`、
`DEB_LDFLAGS_APPEND`。正确调用时 cross file 的 include/link 应为 target-sysroot 路径。

- 上次 attempt3 生成的
  `.../systemd/src/debian/.debhelper/generated/_source/meson-cross-file.conf` 中：
  - `c_args` / `cpp_args` 含 `-I/usr/include`、`-I/usr/include/loongarch64-linux-gnu`；
  - `c_link_args` 含 `-L/usr/lib/loongarch64-linux-gnu`、`-Wl,-rpath-link,/usr/lib/loongarch64-linux-gnu`。
- 这与 `TARGET_SYSROOT` 为空时上述变量展开完全一致：
  `dpkg-buildflags --get CPPFLAGS/LDFLAGS` 双向复现见
  `reports/work/w3-extra-systemd-envcheck.log`。
  attempt3 的 meson 参数还显示 `-Daudit=disabled … -Dtests=false -Dinstall-tests=false`，
  说明它并非通过当前 `build-w3-simple.sh` 的环境运行；同时 stale 的
  `obj-loongarch64-linux-gnu` 与生成的 cross file 未清理。
- 结果：meson 找不到 target-sysroot 的 `sys/capability.h`，
  `meson.build:729: ERROR: Problem encountered: POSIX caps headers not found`。
  target-sysroot 实际已有该头（libcap-dev）；不是**缺包**。

修复动作：

1. 保留源码中的 0001（`debian/control` 的 `libseccomp-dev` 架构列表已含 `loong64`）；
   `patch -p1 --dry-run -R` rc=0，记录 `reports/work/w3-extra-systemd-patchcheck.log`。
2. 清理 stale `data/processed/w3-build/systemd/src/obj-loongarch64-linux-gnu` 与
   `.../debian/.debhelper/generated/_source/meson-cross-file.conf`。
3. 通过 `scripts/bootstrap/build-w3-simple.sh` 重跑（见 9.2 命令）；该脚本设置
   `TARGET_SYSROOT`/`DEB_CPPFLAGS_APPEND`/`DEB_LDFLAGS_APPEND`，重新生成正确 cross file。

### 9.2 构建环境与重跑命令

- **target-sysroot**：本轮未新增/修改任何文件。此前已从 W3 libseccomp 构建产物 additively 解包
  `libseccomp2_2.5.5-1ubuntu3.1_loong64.deb` 与 `libseccomp-dev_2.5.5-1ubuntu3.1_loong64.deb`
  （`reports/work/systemd-sysroot-additions.log`）；本轮复核：
  `reports/work/w3-extra-systemd-sysroot-audit.log` 与
  `reports/work/w3-extra-systemd-sysroot-additions.log`。
  stage1 所需 dev 头文件/库：`libcap`、`libseccomp`、`libselinux`、`libacl`、`libmount`、
  `libblkid`、`libfdisk`、`libgcrypt`、`liblz4`、`libzstd`、`liblzma`、`zlib`、`bzip2`、`pam`
  均存在；`libkmod-dev` 缺失（见 9.5/9.6）。
- **宿主工具缺口**：宿主缺 `dh-sequence-installnss`（Ubuntu noble universe `dh-nss 1.7`
  提供），`dh clean` 报 `unable to load addon installnss: Can't locate
  Debian/Debhelper/Sequence/installnss.pm`。本轮不安装宿主包，只将
  `dh-nss_1.7_all.deb`（SHA256 `d227d8e6…feab40e`）解包到
  `data/processed/w3-build/systemd/tools/dh-nss`，以 `PERL5LIB`、`PATH`、
  `DH_AUTOSCRIPTDIR` 使用；证据 `reports/work/w3-extra-systemd-dhnss-provenance.log`。
  建议 lead 让 toolchain-eng 安装 `dh-nss`，或把此 workspace 工具纳入共享构建环境。
- **GCC 13 严格警告**：target-sysroot 头文件经 `-I$TARGET_SYSROOT/usr/include` 引入，
  GCC 不将其视为 system header；`sys/mount.h:124 MS_NOUSER = 1 << 31` 被 systemd 的
  `-Werror=shift-overflow=2` 当错误（宿主 `/usr/include` 同头文件无警告；复现见
  `reports/work/w3-extra-systemd-attempt4-configure-ok-build-fail.log`）。
  本轮通过 `DEB_CFLAGS_APPEND`/`DEB_CXXFLAGS_APPEND=-Wno-error=shift-overflow` 降级该警告，
  未关闭 seccomp。建议 lead 在共享 W3 构建脚本或 gcc wrapper 级别改用 `-isystem`
  （或等价 sysroot 头文件处理）；本任务未修改共享 wrapper。

重跑命令（仅使用本轮允许的 workspace 工具与环境变量，不改共享脚本）：

```bash
cd /data/dsh/ubuntu-loongarch64
T=$PWD/data/processed/w3-build/systemd/tools/dh-nss
DEB_BUILD_PROFILES='nocheck nodoc stage1 noinsttest' \
DEB_BUILD_OPTIONS='nocheck nodoc' \
DEB_CFLAGS_APPEND='-Wno-error=shift-overflow' \
DEB_CXXFLAGS_APPEND='-Wno-error=shift-overflow' \
PERL5LIB="$T/usr/share/perl5${PERL5LIB:+:$PERL5LIB}" \
PATH="$T/usr/bin:$PATH" \
DH_AUTOSCRIPTDIR="$T/usr/share/debhelper/autoscripts" \
W3_LOG=$PWD/reports/work/w3-extra-systemd.log W3_JOBS=2 \
scripts/bootstrap/build-w3-simple.sh systemd:255.4-1ubuntu8.19
```

### 9.3 cross file 修复证据

修复前（完整见 `reports/work/w3-extra-systemd-crossfile-before.log`）：

```text
c_args = ['-Wdate-time', '-D_FORTIFY_SOURCE=3', '-I/usr/include', '-I/usr/include/loongarch64-linux-gnu', ...]
c_link_args = [..., '-L/usr/lib/loongarch64-linux-gnu', '-Wl,-rpath-link,/usr/lib/loongarch64-linux-gnu']
```

修复后（完整见 `reports/work/w3-extra-systemd-config-evidence.log`，`S` 为绝对路径
`/data/dsh/ubuntu-loongarch64/data/processed/w3-build/target-sysroot`）：

```text
c_args = ['-Wdate-time', '-D_FORTIFY_SOURCE=3', '-I$S/usr/include', '-I$S/usr/include/loongarch64-linux-gnu', ...]
c_link_args = [..., '-L$S/usr/lib/loongarch64-linux-gnu', '-Wl,-rpath-link,$S/usr/lib/loongarch64-linux-gnu', ...]
```

### 9.4 HAVE_SECCOMP 与首轮构建结果（bootstrap 补丁前）

- meson configure 日志：`reports/work/w3-extra-systemd.log:222`
  `Run-time dependency libseccomp found: YES 2.5.5`；
  `obj-loongarch64-linux-gnu/config.h:422` `#define HAVE_SECCOMP 1`。
- `config.h` 其它关键值：`HAVE_SELINUX 1`、`HAVE_PAM 1`、`HAVE_LIBFDISK 1`、`HAVE_LZ4 1`、
  `HAVE_XZ 1`、`HAVE_ZLIB 1`、`HAVE_BZIP2 1`、`HAVE_ZSTD 1`；
  `HAVE_KMOD 0`（:346）、`HAVE_DBUS 0`（:302）、`HAVE_OPENSSL 0`、`HAVE_AUDIT 0`、
  `HAVE_APPARMOR 0`、`HAVE_ELFUTILS 0`、`HAVE_LIBCRYPTSETUP 0`、`HAVE_TPM2 0`、
  `HAVE_LIBFIDO2 0`、`HAVE_P11KIT 0`、`HAVE_QRENCODE 0`。
- 首轮编译与安装：`reports/work/w3-extra-systemd.log:253005` `[1440/1440]`，随后 meson
  install 执行；`dh_install` 失败，`dpkg-buildpackage` rc=2，无 `.deb` 产物。
  clean 日志同样为 `:253005` `[1440/1440]`；补丁后最终 clean rc=0 见 9.8。

### 9.5 首轮构建阻塞（bootstrap 补丁前）与缺失目标包

1. **systemd 包缺 kmod 生成物**（日志 253911–253926）：
   `usr/lib/systemd/systemd-modules-load`、`usr/lib/systemd/system/kmod-static-nodes.service`、
   `usr/lib/systemd/system/sysinit.target.wants/kmod-static-nodes.service`、
   `usr/lib/systemd/system/sysinit.target.wants/systemd-modules-load.service`、
   `usr/lib/systemd/system/systemd-modules-load.service`；udev 缺
   `usr/lib/udev/rules.d/80-drivers.rules`。
   根因：`meson.build:1205` 找不到 `libkmod`（日志 :230 `libkmod found: NO`），
   `HAVE_KMOD=0`；`units/meson.build`、`rules.d/meson.build` 以 `HAVE_KMOD` 决定这些文件。
   target-sysroot 缺 `libkmod-dev`（`libkmod.h`/`libkmod.pc`/`libkmod.so`，运行时
   `libkmod.so.2` 也无）；当前没有 W3 `kmod` 构建/`.deb`。
2. **systemd-dev 包缺 D-Bus 接口目录**（日志 :253929 `usr/share/dbus-1/interfaces/`）：
   根因是 cross 构建限制：`meson.build:2664` 的 `export-dbus-interfaces` custom_target
   仅在 `not meson.is_cross_build()` 时定义；configure 警告（日志 :261）与摘要
   （:414 `D-Bus interfaces directory : no`）。因此仅加 `-Ddbus-interfaces-dir=yes`
   不会生效（target 未定义）。`dbus-1` 同时未找到（:260）；但即使补 `libdbus-1-dev`
   也不会改变上述 cross guard。
3. **后续 shlibdeps 风险**：`reports/work/toolchain-cross-bin/target-shlibs.local` 当前无
   `libseccomp`、`libkmod` 条目；本轮未修改该共享目录。已核对 target
   `libseccomp.so.2.5.5` 的 SONAME 为 `libseccomp.so.2`。需由该目录负责人加入
   `libseccomp 2 libseccomp2 (>= 2.5.5)`、`libkmod 2 libkmod2 (...)`
   之类的 shlibs 条目，再跑 `dh_shlibdeps`。

### 9.6 缺失依赖清单与下一步顺序（含恢复项）

1. **立即阻塞（stage1 也必需）**：构建 `kmod` 源码包并补齐 target-sysroot 的
   `libkmod2` + `libkmod-dev`（`libkmod.h`、`pkgconfig/libkmod.pc`、`libkmod.so`）。
   Ubuntu noble 版本：`31+20240202-2ubuntu7.2`（main/updates；`noble` 为 `.7`）。
   W3 源码交叉构建后，按本轮纪律记录新增包并重跑 systemd；预期 `HAVE_KMOD=1` 且上述 6 个
   文件生成。
2. **systemd-dev D-Bus 接口**（下一步二选一）：
   - 推荐（保留包内容）：给 systemd 交叉构建加补丁，使
     `export-dbus-interfaces` 在 cross 构建可运行并传 `-Ddbus-interfaces-dir=yes`；
     `tools/dbus_exporter.py` 需运行目标 `systemd --bus-introspect`，可利用已有
     binfmt + `QEMU_LD_PREFIX`，但须验证；
   - 或 bootstrap 最小偏差：在 cross 构建下从 `debian/systemd-dev.install` 去掉
     `usr/share/dbus-1/interfaces/` 并记录恢复项。
   `libdbus-1-dev`（源码 `dbus 1.14.10-4ubuntu4.2`）当前被
   `<!nocheck> <!noinsttest>` 排除，且 target-sysroot 缺；仅在需要 `HAVE_DBUS=1` 时补。
3. **shlibdeps**：完成 1/2 后，由 `toolchain-cross-bin` 负责人补 `libseccomp`/`libkmod`
   shlibs 条目，再重跑同一命令；之后才可能进入 `dh_builddeb` 产出 `.deb`。
4. **完整（非 stage1）systemd 还需要**的 target-sysroot dev 包（当前均无 W3 构建产物；
   需先构建相应源码包再解包 dev `.deb`）：
   `libkmod-dev`(kmod)、`libapparmor-dev`(apparmor)、`libidn2-dev`(libidn2)、
   `libiptc-dev`(iptables)、`libcryptsetup-dev`(cryptsetup)、`libcurl4-openssl-dev`(curl)、
   `libmicrohttpd-dev`(libmicrohttpd)、`libdw-dev`(elfutils)、
   `libpolkit-gobject-1-dev`(polkit)、`libtss2-dev`(tpm2-tss)、`libfido2-dev`(libfido2)、
   `libp11-kit-dev`(p11-kit)、`libqrencode-dev`(qrencode)、`libdbus-1-dev`(dbus)。
   完整逐项清单见 `reports/work/w3-extra-systemd-missing-deps.log`；
   `audit`/`pcre2`/`openssl`/`bz2`/`zlib` 等虽为宿主 `dpkg-checkbuilddeps` unmet，但
   target-sysroot 已有。
5. **宿主构建工具**：建议 toolchain-eng 安装 `dh-nss`（universe，1.7）；
   `python3-lxml:native` 虽是 Build-Depends 但当前构建不调用其唯一使用者
   （`tools/check-version-history.py`、`tools/xml_helper.py`、`tools/update-dbus-docs.py`），
   不为阻塞。
6. **UEFI 阶段未做**：未应用 `0002`/`0003`；后续需加 `loong64` 到
   `systemd-boot*`/`systemd.install`/`systemd.manpages` 并补 `python3-pyelftools`、
   `python3-pefile:native`、处理 GCC 13/14 SIMD；本 T20 不涉及。

### 9.7 本轮产出与未做事项

```text
reports/work/w3-extra-systemd.log
reports/work/w3-extra-systemd-attempt4-configure-ok-build-fail.log
reports/work/w3-extra-systemd-attempt4-config.h.log
reports/work/w3-extra-systemd-crossfile-before.log
reports/work/w3-extra-systemd-config-evidence.log
reports/work/w3-extra-systemd-envcheck.log
reports/work/w3-extra-systemd-patchcheck.log
reports/work/w3-extra-systemd-sysroot-audit.log
reports/work/w3-extra-systemd-sysroot-additions.log
reports/work/w3-extra-systemd-missing-deps.log
reports/work/w3-extra-systemd-dhnss-provenance.log
reports/work/w3-extra-systemd-dhnss-extract.log
data/processed/w3-build/systemd/tools/dh-nss/ (+ dh-nss_1.7_all.deb)
```

- 未新增/修改 target-sysroot 文件；未修改
  `reports/work/toolchain-cross-bin/`（含 `dpkg-shlibdeps`、`target-shlibs.local`）；
  未执行 `apt install/remove/upgrade`；未修改宿主系统；未执行
  `git add/commit/checkout/reset/clean`；未出 `.deb`，未安装任何包到宿主。
- 未修改 `README.md`、`docs/handoff.md`、`docs/m1-status.md`、`docs/team/backlog.md`。

### 9.8 最终结果：bootstrap 补丁后 clean 重跑 rc=0（2026-12-27 15:24）

最终 clean 重跑（不使用 `W3_NC`；相同脚本/环境，补丁已在上文源码树中；命令与 9.2 完全
相同，仅 `W3_LOG` 改为 `w3-extra-systemd-clean.log`）：

- 日志：`reports/work/w3-extra-systemd-clean.log`
  - `:8` `host architecture loong64`
  - `:222` `Run-time dependency libseccomp found: YES 2.5.5`
  - `:230` `Run-time dependency libkmod found: NO`
  - `:260` `Run-time dependency dbus-1 found: NO`
  - `:261` cross 构建 D-Bus interface XML disabled warning
  - `:414` `D-Bus interfaces directory : no`
  - `:253005` `[1440/1440]`；安装/打包继续完成
  - `:254301` `===== EXIT systemd rc=0 =====`
- `obj-loongarch64-linux-gnu/config.h:422` `#define HAVE_SECCOMP 1`；`:346 HAVE_KMOD 0`；
  `:302 HAVE_DBUS 0`；`HAVE_SELINUX 1`、`HAVE_PAM 1`、`HAVE_LIBFDISK 1`。
- 产物：`data/processed/w3-build/systemd/` 下 19 个 `.deb`、15 个 `.ddeb`、
  `systemd_255.4-1ubuntu8.19_loong64.changes`、`.buildinfo`；全部 `.deb` SHA256 与关键元数据见
  `reports/work/w3-extra-systemd-artifacts.log`。未安装任何 `.deb` 到宿主。
- 关键依赖：`systemd` 与 `libsystemd-shared` 的 `Depends` 含
  `libseccomp2 (>= 2.5.5-1ubuntu3.1)`（源码 `debian/shlibs.local.in` 补丁 0007 生效）；
  `udev` 的 `Depends` 仍含 `libkmod2`（control 未改，但 target-sysroot/W3 现无该运行时包）。
  `systemd-dev` 包不含 `usr/share/dbus-1/interfaces/`（0005）；systemd/udev 不含
  systemd-modules-load/kmod 生成文件（0004）。
- 二进制约 link 证据（只读解包 final clean `.deb`；
  `reports/work/w3-extra-systemd-seccomp-link-evidence.log`）：
  `libsystemd-shared-255.so` 与 `/usr/bin/systemd-analyze` 的 `DT_NEEDED` 都含
  `libseccomp.so.2`；`readelf -Ws libsystemd-shared-255.so` 含
  `UND seccomp_load`、`seccomp_init`、`seccomp_syscall_resolve_name`、
  `seccomp_rule_add_exact`、`seccomp_arch_add`、`seccomp_release`。
  即 seccomp 不是静默关闭，而是已编译并动态链接 libseccomp；**未做运行时
  QEMU/rootfs 上的 seccomp 过滤行为测试**（本轮只验证 configure/编译/打包）。

按 lead 指示采用的显式 bootstrap 补丁（均位于 `patches/systemd/`，均已实际应用到 build
树；恢复时反向 `patch -p1` 或 `patch -p1 -R`）：

> 这些针对 `debian/` 的打包补丁与 0001 一样，是构建前手工 `patch -p1` 应用的，
> **不写入** `debian/patches/series`；`patches/systemd/series.append` 仍只保留 0003 UEFI 的
> 一行，本轮未改；0002/0003 未应用（未做 UEFI 阶段）。

| 补丁 | 作用 | SHA256 | M2/M3 恢复条件 |
|---|---|---|---|
| `0004-bootstrap-drop-kmod-install-entries.patch` | 从 `debian/systemd.install` 移除 5 个 kmod 生成物条目；从 `debian/udev.install` 移除 `80-drivers.rules` | `f806574070a9670431177a855c4b2d9160e5e8b1059afc4a1608e12f786ac611` | target-sysroot 有 `libkmod-dev` 后恢复条目并重建 |
| `0005-bootstrap-drop-cross-dbus-interfaces-install.patch` | 从 `debian/systemd-dev.install` 移除 `usr/share/dbus-1/interfaces/` | `f589436be58676747cbc93b2c52261ad7de8f7dc73efbea5cd158c0195634f8d` | 能生成接口 XML 或改由 cross 兼容方案后恢复 |
| `0006-bootstrap-pass-debian-shlibs-local.patch` | `debian/rules` 三处 `dh_shlibdeps` 显式追加 `-Ldebian/shlibs.local` | `766a24798885283f4872950bbeb8bb4039088d10c3b902ca7ba1abf8c1adc3fa` | 共享 `dpkg-shlibdeps` 包装器自动保留/合并 `debian/shlibs.local` 后移除 |
| `0007-bootstrap-add-libseccomp-shlibs-entry.patch` | `debian/shlibs.local.in` 增加 `libseccomp 2 libseccomp2 (>= 2.5.5-1ubuntu3.1)` | `bb8b238a4f0785973fceb11056258bbce1b33e98183fc0bf6c8146b30f8d8749` | 共享 `target-shlibs.local` 增加 libseccomp 条目后移除 |

> 注（0006/0007 依据）：共享 `reports/work/toolchain-cross-bin/dpkg-shlibdeps` 总会传入
> `-L<merged>`，会屏蔽 dpkg-shlibdeps 对 `debian/shlibs.local` 的自动发现；手工测试
> 不带 `-Ldebian/shlibs.local` 为 rc=25，带则为 rc=0（`shlibs:Depends=libc6 (>= 2.39),
> libsystemd-shared (= ${binary:Version})`）。该共享目录**本轮未修改**；建议由该目录负责人
> 让 wrapper 自动合并 `debian/shlibs.local`，并在 `target-shlibs.local` 加
> `libseccomp 2 libseccomp2 (>= 2.5.5-1ubuntu3.1)`，然后移除 0006/0007。

kmod / dbus 补充尝试与结论（本轮未产出 dev 包）：

- **kmod**：解包 `kmod_31+20240202-2ubuntu7.2` 源码于
  `data/processed/w3-build/systemd/aux/kmod/`。`dpkg-checkbuilddeps`
  （`nocheck nodoc noudeb`）仅报宿主缺 **`gtk-doc-tools xsltproc`**
  （`reports/work/w3-extra-systemd-kmod-checkbuilddeps.log`）；构建在
  `gtkdocize --docdir libkmod/docs` 处 rc=2（`reports/work/w3-extra-systemd-kmod-build.log`）。
  未解包/新增 target-sysroot 文件。因此：
  - `libkmod-dev (>=15)` 仍缺（`HAVE_KMOD=0`），0004 当前无法移除；
  - `udev` 包仍 `Depends: libkmod2`，而 `libkmod2` 当前也不在 target-sysroot/W3 仓库；
  - 下一步必须先提供宿主 `gtk-doc-tools`、`xsltproc`（或等价预生成文档的构建），构建
    `kmod` 后把 **`libkmod2` + `libkmod-dev`**（含 `libkmod.so.2`、`libkmod.h`、`libkmod.pc`）
    加入 target-sysroot/W3 仓库，恢复 0004 条目并重建（届时 `HAVE_KMOD=1`）。
  - 因本包移除了 `systemd-modules-load.service`，`systemd` 包中保留了 `debian/systemd.links`
    生成的 `usr/lib/systemd/system/kmod.service -> systemd-modules-load.service` **悬空
    symlink**；kmod 恢复并重建后自动有效。若在 kmod 恢复前需要无悬空链接，应另加补丁移除
    `debian/systemd.links` 第 5 行并重建（本轮未做，避免超出 lead 指定的 install 清单范围）。
- **dbus**：解包 `dbus_1.14.10-4ubuntu4.2` 于
  `data/processed/w3-build/systemd/aux/dbus/`，未构建（`reports/work/w3-extra-systemd-dbus-builddeps.log`）。
  当前 profile 的 Build-Depends 需要 target dev：`libapparmor-dev`、`libexpat-dev`、
  `libsystemd-dev`、`libx11-dev`（均缺；`libaudit-dev`/`libcap-ng-dev`/`libselinux1-dev` 已有）；
  宿主另缺 `autoconf-archive`。`libsystemd-dev` 只能在 systemd 构建后提供，故顺序为
  **systemd stage1 -> dbus -> 全量 systemd**。此外 `systemd-dev` 接口目录缺失的决定性原因
  是 `meson.build:2664` 的 `if not meson.is_cross_build()`（cross 构建根本不定义
  `export-dbus-interfaces`）；仅补 `libdbus-1-dev` 不能解决，0005 的恢复需 cross 兼容
  的接口生成（可 patch 守卫并用 QEMU/binfmt 运行 target `systemd --bus-introspect`，
  已有 `QEMU_LD_PREFIX` 环境）或接受 bootstrap 缺失。
- 另需在 target 仓库/rootfs 放入 W3 的 `libseccomp2_2.5.5-1ubuntu3.1_loong64.deb`
  （`systemd`/`libsystemd-shared` 的 Depends 要求）；本轮未安装/未改 rootfs。
- 既有 sysroot 缺陷提醒：`target-sysroot` 的 `libz.so` 为悬空符号链接（缺 `libz.so.1.3`），
  但交叉链接 `-lz` 已验证解析到目标静态 `libz.a`（rc=0）；建议在最终包验证前补目标
  zlib 运行时库（本轮未修改）。

最终证据文件：`docs/work/seccomp-systemd-build.md`（本节）、
`reports/work/w3-extra-systemd-clean.log`、`w3-extra-systemd-artifacts.log`、
`w3-extra-systemd-final-evidence.log`、`w3-extra-systemd-bootstrap-patches.log`、
`w3-extra-systemd-kmod-*.log`、`w3-extra-systemd-dbus-builddeps.log`、
`w3-extra-systemd-seccomp-link-evidence.log`、
`patches/systemd/0004..0007-*.patch`。
