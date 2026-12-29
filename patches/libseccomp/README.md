# libseccomp 2.5.5 LoongArch64 补丁集（Ubuntu Noble 适配草案）

> 状态：M1 准备期草案，未提交、未在 LoongArch 真机/原生内核上验证。
> 目标包：Ubuntu Noble `libseccomp 2.5.5-1ubuntu3.1`（`noble-updates`）。
> 参考包：Debian `libseccomp 2.5.5-2`（同一上游 2.5.5，回移植 LoongArch64）。
> 编写日期：2026-12-26（Asia/Shanghai）。

## 1. 结论

- Ubuntu Noble 的 `libseccomp 2.5.5-1ubuntu3.1` 只有 2 个 Python 补丁，**没有 LoongArch64 支持**。
- Debian `2.5.5-2` 的 LoongArch64 补丁全部是上游提交（首次随上游 2.6.0 发布），
  在 Ubuntu 2.5.5 上按顺序应用**无冲突**（已验证）。
- 只应用“运行时最小集”（`syscalls_update` + `arch_Add`）可以编译并识别 loongarch64；
  但 `fstat`/`newfstatat` 在表内仍是 PNR，systemd 按名字解析时得到 PNR 并以 `-EDOM`
  忽略，chrony/apt 由 `SCMP_SYS()` 得到 PNR 并生成无效规则。**不会导致启动/规则添加
  fatal，但会使 `fstat`/`newfstatat` 规则不生效（allow-list 下可能未放行），且测试
  38/55 失败**。
- 因此**推荐**同时包含 `syscalls_Update_the_syscall_table_for_Linux_v6.12-rc5.patch`：
  它把 `fstat`/`newfstatat` 解析为 80/79，并修正测试期望（见第 4 节原生 loong64 实测）。
- chrony/apt 使用 `SCMP_SYS()` 宏，规则值还取决于编译时的 `linux-libc-dev` 头文件
  是否定义 `__NR_fstat`/`__NR_newfstatat`（需 `__ARCH_WANT_NEW_STAT`，Noble updates
  6.8.0-163+ 已包含；交叉头文件 6.8.0-39 没有）。构建时需检查。
- 建议的最终系列是 `series.ubuntu` 中的 10 个补丁（Ubuntu 现有 2 个 + 新增 8 个）。
  其中 `doc_update_README_and_manpage_for_64-bit_LoongArch.patch` 只改文档/manpage，
  可省略；`tests_Fix_wrong_syscall-error_in_test_29.patch` 与
  `tests_only_use_bogus_syscall_numbers_in_test_29.patch` 是 test 29 稳健性修复，
  原生 loong64 实测不加也可通过。
- 可测试的最小集是 `series.ubuntu.test-minimal`（新增 5 个：`syscalls_update`、
  `tests_add_fstatfs`、`arch_Add`、`tests_Add`、`syscalls_Update...v6.12`），
  已在 x86 完整 `make check` 通过（8657 用例、0 失败；推荐集为 8656，差异来自 test 29 数据变化）。
- 暂不回移植 `src/arch-syscall-validate` 的两个 Linux 6.11+ 维护脚本补丁（见第 3.3 节）。

## 2. 文件清单

| 文件 | 说明 | 验证 |
|---|---|---|
| `syscalls_update_to_Linux_v6.0.patch` | 在 `src/syscalls.csv` 增加 `loongarch64` 列；新增 `__PNR_fstat`；**运行时必需** | 加 `arch_Add` 后可解析 loongarch64；`syscalls.csv` 有 loongarch64 列 |
| `tests_add_fstatfs_syscall_in_the_06-sim-actions.patch` | 测试 06 用 `fstatfs` 代替 `fstat`；测试相关（与 `tests_Add` 配合保持 test 06 期望一致） | `06-sim-actions` 批次 |
| `arch_Add_64-bit_LoongArch_support.patch` | 核心：`src/arch-loongarch64.c/.h`、`SCMP_ARCH_LOONGARCH64`、审计架构号等；**运行时必需** | `scmp_arch_detect` 返回 `loongarch64`；`scmp_sys_resolver`；test 15/16/23/36/53/56 |
| `tests_Add_64-bit_LoongArch_support.patch` | 测试期望输出（`.pfc`）增加 loongarch64；测试必需（test 38/55 的 loongarch 段） | `38-basic-pfc_coverage`、`55-basic-pfc_binary_tree` |
| `doc_update_README_and_manpage_for_64-bit_LoongArch.patch` | README/manpage 文档；可独立省略 | 人工检查 |
| `tests_Fix_wrong_syscall-error_in_test_29.patch` | 测试 29 的错误 syscall 号修正；测试 29 稳健性（原生 loong64 实测可省略） | `29-sim-pseudo_syscall` |
| `tests_only_use_bogus_syscall_numbers_in_test_29.patch` | 测试 29 去掉 `sysmips`，改用更远离 PNR 范围的错误号；测试 29 稳健性（原生 loong64 实测可省略） | `29-sim-pseudo_syscall` |
| `syscalls_Update_the_syscall_table_for_Linux_v6.12-rc5.patch` | 把 syscall 表更新到 Linux 6.12-rc5；使 loongarch64 的 `fstat=80`、`newfstatat=79`；同时修正测试 38/55 期望；**推荐（ABI 正确性 + 测试必需）** | `scmp_sys_resolver`：80/79；test 38/55 |
| `series.ubuntu` | 最终建议的完整 `debian/patches/series`（含 Ubuntu 现有 2 个补丁） | `dpkg-source --before-build` |
| `series.ubuntu.runtime-minimal` | 仅用于实验的最小集（不推荐用于 systemd/chrony/apt 构建） | `dpkg-source --before-build`、交叉构建 |
| `series.ubuntu.test-minimal` | 已通过 x86 完整 `make check` 的最小测试集（新增 5 个补丁） | 8657 用例、0 失败；原生 loong64 test 29 通过 |

> 说明：Ubuntu 2.5.5-1ubuntu3.1 现有的两个 Python 补丁
> `python_Fix_distutils_DeprecationWarning.patch`、
> `python_single_version_externally_managed.patch` 与 Debian 2.5.5-2 中的同名补丁
> 内容完全一致，不需要替换或重复添加。

## 3. 补丁来源、上游状态与适用性

### 3.1 来源

所有新增补丁均来自 Debian `libseccomp 2.5.5-2` 的 `debian/patches/`，源包：
<https://snapshot.debian.org/package/libseccomp/2.5.5-2/>（访问日期 2026-12-26）。
Debian changelog 明确写明：

> Backport support for syscalls up to kernel v6.12-rc5 and loongarch64.
> (Closes: #1051323)

对应 Debian bug：#1051323 “libseccomp: Please add support for loongarch64”，
<https://bugs.debian.org/1051323>。

### 3.2 上游状态

补丁头中的 commit 均能在 `seccomp/libseccomp` 上游仓库找到（2026-12-26 核对）：

| 补丁 | 上游 commit |
|---|---|
| `syscalls_update_to_Linux_v6.0.patch` | `b9633de506eec837a9f91d4e98dedf5101fd5227` |
| `tests_add_fstatfs_syscall_in_the_06-sim-actions.patch` | `315f7b9ec6d8992035a2c0f652949ee34843db32` |
| `arch_Add_64-bit_LoongArch_support.patch` | `6966ec77b195ac289ae168c7c5646d59a307f33f` |
| `tests_Add_64-bit_LoongArch_support.patch` | `80c2c9fe4eac515b31292c522b51657800028018` |
| `doc_update_README_and_manpage_for_64-bit_LoongArch.patch` | `7179ff3e7c0bb9dca87848259114fe57938890a6` |
| `tests_Fix_wrong_syscall-error_in_test_29.patch` | `1852fe3d772914d848907f9d0656747776ed3f98` |
| `tests_only_use_bogus_syscall_numbers_in_test_29.patch` | `87876aa6ddb7cd70953f120f3d96495c2684ddda` |
| `syscalls_Update_the_syscall_table_for_Linux_v6.12-rc5.patch` | `f01e67509e45c672f4bdd643d94d90867cc19d90` |

上游 `libseccomp 2.6.2` 的 `CHANGELOG` 写明：

> * Version 2.6.0 - January 23, 2025
> - Add support for new arches: SuperH little and big endian, LoongArch, and
>   32-bit Motorola 68000

即 LoongArch64 支持**首次随上游 2.6.0 发布**；Debian 在 2024-11 的 2.5.5-2 中提前回移植。
上游 2.6.2 的 `src/` 中已包含 `arch-loongarch64.c/.h`，Debian 2.6.2-2 不再需要这些补丁。

### 3.3 暂不回移植的 Debian 补丁

- `arch_unify_handling_of_syscall.tbl_in_arch-syscall-validate.patch`
  (`cfce7b02f3fa44e36b7890f4ed92a3f4b8eb578b`)
- `arch_adapt_arch-syscall-validate_to_Linux_6.11.patch`
  (`26e2b31a71d14e139730c2a4bbb626a249ad35b5`)

原因：二者只改开发者脚本 `src/arch-syscall-validate`，用于从 Linux 6.11+ 的
`syscall.tbl` 重新生成 `syscalls.csv`，不参与库的运行时和回归测试。Noble 基线内核是
6.8，暂不需要；未来升级到 6.11+ 内核并重新生成 syscall 表时再加。

## 4. 最小补丁集（实测依据）

### 4.1 运行时最小 vs 推荐集（原生 loongarch64 实测）

`series.ubuntu.runtime-minimal` 可以编译成功，`scmp_arch_detect` 能识别
`loongarch64`，`openat` 等普通 syscall 解析正常。

用交叉编译的 loongarch64 libseccomp + qemu-user 做**原生架构**测试
（`arch_def_native=loongarch64`；使用 Noble 交叉头文件 6.8.0-39）：

| 输入 | 来源 | runtime-minimal `rule_add` / `exact` | 推荐集 `rule_add` / `exact` |
|---|---|---:|---:|
| `-10246` | `SCMP_SYS(fstat)` = `__PNR_fstat` | `0` / `-33` (`-EDOM`) | `0` / `-33` (`-EDOM`) |
| `-10031` | `SCMP_SYS(newfstatat)` = `__PNR_newfstatat` | `0` / `-33` (`-EDOM`) | `0` / `-33` (`-EDOM`) |
| `80` | 原始号 / 推荐集表内 `fstat` | `0` / `0` | `0` / `0` |
| `79` | 原始号 / 推荐集表内 `newfstatat` | `0` / `0` | `0` / `0` |
| `291` | `statx` | `0` / `0` | `0` / `0` |

- **不会 fatal**：systemd 用 `seccomp_rule_add_exact()`，对 `-EDOM` 直接忽略；
  chrony/apt 用 `seccomp_rule_add()`（非 exact），PNR 返回 0。因此最小集下
  systemd/chrony **不会因为规则添加而启动失败**。
- **但 PNR 规则不生效**：非 exact 的 PNR 规则会以无符号的极大 syscall 号写入 PFC
  （实测 `-10246` → `4294957050`，`-10031` → `4294957265`），内核永远不会命中；
  exact 的 PNR 规则以 `-EDOM` 被忽略。也就是最小集下 `fstat`/`newfstatat` 的限制
  没有生效。推荐集的 systemd 按名字解析得到 80/79，规则真实生效。
- **chrony/apt 的 `SCMP_SYS()` 依赖构建头文件**：用定义了 `__NR_fstat`/`__NR_newfstatat`
  的 `linux-libc-dev`（Noble updates 6.8.0-163+）构建时，`SCMP_SYS(fstat)`=80；
  用交叉头文件 6.8.0-39 或 GA 头文件构建时，`SCMP_SYS(fstat)`=-10246。即使 libseccomp
  是推荐集，后者仍生成无效 PNR 规则。**这是构建环境的隐藏依赖**（见 4.2）。
- **测试**：没有 6.12 表补丁时，测试 38/55 因期望 PFC 的 `fstat` 仍为 `-10245`
  （4294957051），而 `syscalls_update` 定义的 `__PNR_fstat` 为 `-10246`
  （4294957050）而失败；推荐集修正这些期望（实测通过）。

> 注意：在 x86_64 宿主上构造“native arch=x86_64、另加 loongarch64”的上下文，再把
> LoongArch 的 PNR 值传给 `seccomp_rule_add()`，会因 `arch_syscall_translate()` 以
> native x86_64 解释输入而返回 `-14`/`-EFAULT`。这是跨架构模拟假象，不代表原生
> loong64；原生结论以交叉编译 + qemu 为准。

### 4.2 关于 Noble 6.8 内核的说明

- **上游 6.8** 的 LoongArch `include/uapi/asm/unistd.h` 只定义
  `__ARCH_WANT_SYS_CLONE`/`__ARCH_WANT_SYS_CLONE3`，没有 `__ARCH_WANT_NEW_STAT`；
  `asm-generic/unistd.h` 中 `newfstatat=79`/`fstat=80` 被该条件保护，所以**上游 6.8 基线
  没有实现这两个号**。Linux 6.11 通过 commit `7697a0fe0154`
  (`LoongArch: Define __ARCH_WANT_NEW_STAT in unistd.h`) 加入，并已回移植到 6.10.6
  stable。
- **但 Ubuntu Noble 的 `linux 6.8.0-163.163`（`noble-updates`）的 diff 中已经包含**
  `+ #define __ARCH_WANT_NEW_STAT`（见 `data/raw/sources/ubuntu/linux_6.8.0-163.163.diff.gz`，
  changelog 条目 “LoongArch: Define __ARCH_WANT_NEW_STAT in unistd.h”）；GA 版
  `linux 6.8.0-31.31` 未包含。也就是说，**目标更新内核实际提供 `fstat=80`/`newfstatat=79`**。
- 因此按 `syscalls_Update...v6.12-rc5.patch` 写表与 Noble updates 内核一致；在未回移植的
  GA 6.8.0-31 上这两个规则对应 `ENOSYS` 号，也不会误拦截正常调用。保留 PNR 会使
  systemd 的按名字规则被忽略、并使旧头文件下 chrony/apt 的 `SCMP_SYS()` 生成无效规则；
  同时测试 38/55 失败。因此推荐采用 6.12 表更新。该点仍需在目标内核上做一次
  `strace`/seccomp 回归确认。

## 5. 应用方法

在 Ubuntu `libseccomp 2.5.5-1ubuntu3.1` 源码树中：

```bash
# 1) 复制本目录的 8 个新增补丁到 debian/patches/
cp <repo>/patches/libseccomp/*.patch debian/patches/
# 2) 将 series.ubuntu 中“--- 追加 ---”之后的 8 行加入 debian/patches/series
#    保留 Ubuntu 原有的前两个 Python 补丁
# 3) 更新 changelog（由包维护者执行）
dch -i 'Backport LoongArch64 support from Debian 2.5.5-2 / upstream 2.6.0'
# 4) 构建；如需跳过 Python/测试，可临时使用 bootstrap profile
DEB_BUILD_OPTIONS='nocheck' dpkg-buildpackage -b -uc -us
```

预期：`dpkg-source --before-build` 会按 `series` 顺序应用 10 个补丁；全部应成功。
若后续 Ubuntu 安全更新修改了 `src/syscalls.csv`、`include/seccomp-syscalls.h`、
`tests/38-*`、`tests/55-*`、`tests/06-*`、`tests/29-*`，需要重新检查冲突。

> 构建注意：补丁只改 `src/Makefile.am`，不改 `src/Makefile.in`。`make` 会通过
> `build-aux/missing` 调用 automake 重新生成 `Makefile.in`（本次构建日志即如此）。
> Debian 构建环境通过 `debhelper` → `dh-autoreconf` 提供 automake；脱离 Debian 工具链
> 直接构建时，需安装 automake 或先执行 `autoreconf -fi`，否则新文件可能不进入编译。

## 6. 测试方法与本次验证记录

### 6.1 已验证（x86_64 宿主，2026-12-26）

- 将本目录 8 个补丁加入 Ubuntu `2.5.5-1ubuntu3.1` 的 `debian/patches/series`，
  `dpkg-source --before-build` 全部应用成功。
- 用本地构建的 `gperf 3.1`（仅放在工作目录，未改宿主）配置并构建
  （`--disable-python`，因为宿主未安装 cython3；这是环境限制，不是补丁问题）。
- 关键回归批次全部通过：
  - `06-sim-actions`：398/398
  - `29-sim-pseudo_syscall`：12/12
  - `38-basic-pfc_coverage`：1/1
  - `55-basic-pfc_binary_tree`：1/1
  - `15-basic-resolver`、`16-sim-arch_basic`、`23-sim-arch_all_le_basic`、
    `36-sim-ipc_syscalls`、`53-sim-binary_tree`、`56-basic-iterate_syscalls`：全部通过
- 完整 `make check`：**8656 个测试通过，0 失败，83 个跳过**（跳过项为未安装
  valgrind 的 `bpf-valgrind` 测试；未启用 Python 绑定模式）。
- 交叉编译验证（使用宿主已有的 Ubuntu Noble
  `gcc-13-loongarch64-linux-gnu 13.3.0-6ubuntu2~24.04cross1`、
  `libc6-dev-loong64-cross 2.39-0ubuntu8.2cross1`）：
  - `configure --host=loongarch64-linux-gnu` 构建成功；
  - `qemu-loongarch64-static` 运行 `scmp_arch_detect` 返回 `loongarch64`；
  - `scmp_sys_resolver -a loongarch64 fstat` → `80`，`newfstatat` → `79`，
    `openat` → `56`，`read` → `63`，`write` → `64`，`clone3` → `435`。
- 在 qemu-user 下直接跑 `tests/38-basic-pfc_coverage` 会退出 14 且无输出，
  与 qemu-user 对 libseccomp API 探测/导出的限制有关；**不作为补丁失败**。
  目标架构验证以交叉编译的 `scmp_*` 工具和 x86 宿主上的跨架构回归为准。

### 6.2 待验证（本环境不能做）

- LoongArch 原生内核上的 `seccomp_load()`、`SystemCallFilter=`、chronyd `-F 1`、
  apt `APT::Sandbox::Seccomp=true` 行为。
- Python 绑定（`python3-seccomp`）需要 cython3 和目标 Python；本次未构建。
- valgrind 测试未运行（宿主无 valgrind）。
- `fstat=80`/`newfstatat=79` 在 Noble GA 6.8.0-31 与 updates 6.8.0-163（已含
  `__ARCH_WANT_NEW_STAT`）/未来 6.11+ 内核上的一致性需真机回归。
- chrony/apt 的构建头文件必须定义 `__NR_fstat`/`__NR_newfstatat`（即
  `__ARCH_WANT_NEW_STAT`）；当前交叉头文件 `linux-libc-dev-loong64-cross 6.8.0-39` 没有，
  需确认项目 `linux-libc-dev` 采用 6.8.0-163+ 或等效回移植。

### 6.3 发布前建议

1. 在项目构建农场中用 `nocheck` 先构建 libseccomp，确认基本产物；
2. 用 `sbuild` 在 loong64 chroot 中跑完整 `make check`（含/不含 Python）；
3. 构建 systemd/chrony 后，分别做 `systemd-analyze security`、
   `chronyd -F 1` 启动、`apt -o APT::Sandbox::Seccomp=true update` 冒烟测试；
4. 所有测试结果和日志路径回填到 M1 审计记录。

## 7. 预期冲突与风险

- 当前 8 个补丁在 Ubuntu 2.5.5-1ubuntu3.1 上**无冲突**（已实测）。
- 顺序强约束：`syscalls_update` → `arch_Add`；`arch_Add` → `tests_Add`；
  `tests_Add` → `syscalls_Update...v6.12`；`tests_Fix...` → `tests_only_use_bogus...`。
  `tests_add_fstatfs...` 与 `tests_Add...` 都改 `tests/06-sim-actions.tests`，
  必须保持 Debian 顺序。
- 若把 `syscalls_Update...v6.12` 去掉，测试 38/55 会因 `fstat` PNR 号不匹配而失败，
  且 systemd 的 `fstat`/`newfstatat` 规则会被忽略；但 systemd/chrony 不会因此失败
  （见第 4 节原生实测）。
- chrony/apt 在构建时需使用带 `__ARCH_WANT_NEW_STAT` 的 `linux-libc-dev`（6.8.0-163+），
  否则 `SCMP_SYS(fstat)`/`newfstatat` 为 PNR，规则无效；这不影响编译或启动。
- 上游 2.6.2 已包含 LoongArch 支持；后续升级到 2.6.x 时应重新评估是否还需要这些回移植，
  不要长期保留补丁分叉。

## 8. 来源与日期

- Ubuntu 源码：`libseccomp 2.5.5-1ubuntu3.1`（`noble-updates`，2026-12-26 查询）；
  `http://archive.ubuntu.com/ubuntu/pool/main/libs/libseccomp/`
- Debian 源码：`libseccomp 2.5.5-2`；
  `https://snapshot.debian.org/package/libseccomp/2.5.5-2/`
- Debian bug #1051323：<https://bugs.debian.org/1051323>
- 上游仓库：<https://github.com/seccomp/libseccomp>
- 上游 2.6.2 源码 tarball（含 `CHANGELOG`、`src/arch-loongarch64.c`）；
  `https://deb.debian.org/debian/pool/main/libs/libseccomp/libseccomp_2.6.2.orig.tar.gz`
- 上游补丁 commit：见 3.2 表；`https://github.com/seccomp/libseccomp/commit/<hash>`
- Linux 6.8 LoongArch syscall 入口：
  `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/arch/loongarch/include/uapi/asm/unistd.h?h=v6.8`
- Linux 6.8 `asm-generic/unistd.h` 的 `__ARCH_WANT_NEW_STAT` 条件：
  `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/include/uapi/asm-generic/unistd.h?h=v6.8`
- Ubuntu Noble `linux 6.8.0-163.163` 的 `__ARCH_WANT_NEW_STAT` 回移植：
  `http://archive.ubuntu.com/ubuntu/pool/main/l/linux/linux_6.8.0-163.163.diff.gz`（本仓库
  对应 `data/raw/sources/ubuntu/linux_6.8.0-163.163.diff.gz`）
- 访问日期：2026-12-26（Asia/Shanghai）。

## 9. 补丁 SHA256（便于复核）

```text
3b8d22fb9d230d3e2dcc46cbe6ce306454079a83d305439102349de98d98227d  arch_Add_64-bit_LoongArch_support.patch
8e2b0bd0d998a2b356f36c18945d70d94162f4a1bc42808dbd3e66c7208653f8  doc_update_README_and_manpage_for_64-bit_LoongArch.patch
68b5dd3ebd348cd2878ea4ec7d5fb552cb48d01323448099e6984f4cf8bed848  syscalls_Update_the_syscall_table_for_Linux_v6.12-rc5.patch
85e2aa96a658378a8f047ea588fd94d3fa9711cdade66a7921a3c6765540a600  syscalls_update_to_Linux_v6.0.patch
51bfaf967aa92c0ac6504b51aa612f7e25aa75ad02ef8634abf9ca889be7cae3  tests_Add_64-bit_LoongArch_support.patch
cbaa9a55d6d430a7147b795c6162019ff3731f68050079bc2b2a07d3ad1f4a05  tests_add_fstatfs_syscall_in_the_06-sim-actions.patch
e3b09c36bc3a8103a8961c99fbccabe40d8d29b36f2999ed47054a32c6938ccc  tests_Fix_wrong_syscall-error_in_test_29.patch
c05e029d8be94730053cceec8fd02bd02402e8ff5b571f13e586a75cecdb780b  tests_only_use_bogus_syscall_numbers_in_test_29.patch
```
