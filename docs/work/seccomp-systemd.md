# libseccomp / systemd / apt / chrony LoongArch64 补丁审计（M1 准备期）

> 任务：T3（M1 准备期）
> 负责人：`seccomp-systemd-eng`
> 日期：2026-12-26（Asia/Shanghai）
> 工作目录：`/data/dsh/ubuntu-loongarch64`
> 状态：**静态审计 + libseccomp 补丁已在 x86_64 宿主验证；T9 已完成 libseccomp loong64 交叉构建（exit 0，产出 .deb，见第 10 节与 `seccomp-systemd-build.md`）；systemd/apt/chrony 未在 loong64 构建或运行，UEFI 也未构建。**

本文只覆盖本任务范围：`libseccomp` 的 LoongArch64 补丁、`systemd`/`apt`/`chrony`
Build-Depends 中的 `libseccomp-dev` 架构列表、`systemd-boot`/UEFI 打包范围。
没有修改宿主系统、没有 `apt install/remove/upgrade`、没有 `git commit/checkout/reset`。

---

## 0. 结论摘要

1. **libseccomp**：Ubuntu Noble `2.5.5-1ubuntu3.1` 无 LoongArch64 支持；Debian
   `2.5.5-2` 的 LoongArch64 补丁均为上游提交（首次随 2.6.0 发布），在 Noble 2.5.5 上
   按顺序应用**无冲突**。建议追加 **8 个**补丁（与 Debian 去掉维护脚本后的范围对齐；见 `patches/libseccomp/series.ubuntu`）；严格“可测试最小集”为 **5 个**新增补丁（`series.ubuntu.test-minimal`），运行时最小为 **2 个**（`series.ubuntu.runtime-minimal`）。
   其中 `syscalls_Update_the_syscall_table_for_Linux_v6.12-rc5.patch` 让
   `fstat`/`newfstatat` 解析为真实的 80/79 号，并使测试 38/55 的期望输出通过；
   没有它，LoongArch 的 `fstat`/`newfstatat` 在 libseccomp 表内仍为 PNR，systemd 的
   相应过滤规则会被当作“架构不支持”忽略（`seccomp_rule_add_exact()` 返回 `-EDOM`），
   同时测试 38/55 失败。**只包含 `syscalls_update` + `arch_Add` 的 runtime-minimal
   集已验证可编译、可识别 loongarch64；它不会因规则添加而使 systemd/chrony 失败，但会使
   fstat/newfstatat 规则不生效（在默认拒绝的 allow-list 过滤下可能未放行这些 syscall）。**
2. **systemd**：Noble `systemd 255.4` 上游代码**已包含** LoongArch seccomp 与 EFI 支持；
   问题在打包架构列表。`libseccomp-dev`、`python3-pyelftools`、`systemd-boot`、
   `systemd-boot-efi` 的列表均缺 `loong64`。**seccomp 启用只需给 `libseccomp-dev` 加
   `loong64`**；**UEFI 启用**还需 `python3-pyelftools`、两个 boot 包的 Architecture，
   以及 `systemd.install`/`systemd.manpages` 中 53 行架构列表（否则 `dh_missing` 失败）。
3. **systemd UEFI 的关键补丁**：`systemd 255.4` 早于上游 PR #31608（EFI 构建禁用
   LoongArch SIMD）。但 Noble 的 GCC 13.3 **不支持** `-mno-lsx`/`-mno-lasx`（实测报错），
   原样回移植会 FTBFS。已提供条件化版本 `0003`（GCC 13 下为空、GCC 14 下生效）。
4. **apt**：`2.7.14build2` 和 `2.8.4ubuntu0.1` 的 `libseccomp-dev` 架构列表都排除
   `loong64`；Debian `apt 3.3.9` 仍未包含 `loong64`。apt 的 seccomp sandbox 自 1.6 起
   **默认关闭**（`APT::Sandbox::Seccomp` 默认 false），因此**不启用 libseccomp 不影响
   默认功能**。建议 M1 暂不改，M2 单独验证后再决定。
5. **chrony**：`4.5-1ubuntu4.2` 的 `libseccomp-dev` 列表排除 `loong64`。但 Ubuntu
   `/etc/default/chrony` 默认 `DAEMON_OPTS="-F 1"`，未编译 seccomp 时
   `SYS_EnableSystemCallFilter()` 会 `LOG_FATAL("system call filter not supported")`，
   **chronyd 默认配置将无法启动**。因此 chrony 必须与已回移植的 libseccomp 一起处理，
   否则需临时在 `debian/rules` 中把 `loong64` 加入去除 `-F 1` 的列表。
6. **构建顺序**：libseccomp（带补丁）→ systemd → chrony；apt 可选。若先给 systemd/
   chrony 加 loong64 而 libseccomp 未打补丁，systemd 可能在编译期缺少
   `SCMP_ARCH_LOONGARCH64`，chrony 会在运行期 `seccomp_init()` 失败。

---

## 1. 审计基线与环境

| 项目 | 值 |
|---|---|
| 宿主 | Ubuntu 24.04.3 LTS amd64；内核 6.8.0-124-generic |
| 工作目录 | `/data/dsh/ubuntu-loongarch64` |
| libseccomp（Ubuntu） | `2.5.5-1ubuntu3.1`（`noble-updates`） |
| libseccomp（Debian） | `2.5.5-2`（同一上游 2.5.5；另有上游 `2.6.2` 用于核对上游状态） |
| systemd（Ubuntu） | `255.4-1ubuntu8.19`（`noble-updates`；`255.4-1ubuntu8` 归档版本亦检查） |
| apt（Ubuntu） | `2.7.14build2`（`noble`）、`2.8.4ubuntu0.1`（`noble-updates`/`noble-security`） |
| chrony（Ubuntu） | `4.5-1ubuntu4.2`（`noble-updates`） |
| 已存在交叉工具链（本次使用，只读） | `gcc-13-loongarch64-linux-gnu 13.3.0-6ubuntu2~24.04cross1`、`gcc-14-loongarch64-linux-gnu 14.2.0-4ubuntu2~24.04cross1`、`libc6-dev-loong64-cross 2.39-0ubuntu8.2cross1`、`binutils-loongarch64-linux-gnu 2.42-4ubuntu2.12`、`qemu-loongarch64-static` |
| 交叉工具链说明 | 工具链是宿主上已安装的包（未由本任务安装）；本任务未执行 `apt` 写操作 |

> 注意：虽然交叉编译器已存在，但本任务没有在 LoongArch **原生内核**上运行测试；
> 交叉运行只用于验证工具/符号解析，不能替代真机。

---

## 2. T3.1 libseccomp：补丁整理与最小集评估

### 2.1 Ubuntu 与 Debian 的差异

Ubuntu `libseccomp 2.5.5-1ubuntu3.1` 的 `debian/patches/series` 只有：

```text
python_Fix_distutils_DeprecationWarning.patch
python_single_version_externally_managed.patch
```

Debian `2.5.5-2` 的 `series` 在上述 2 个之后追加了 10 个补丁（见
`patches/libseccomp/README.md` 第 3 节）；其中 8 个与 LoongArch64 直接相关，2 个是
`src/arch-syscall-validate` 维护脚本的 Linux 6.11+ 适配。

Debian changelog（2024-11-24）明确写明回移植 LoongArch64（Closes: #1051323）。
上游 `libseccomp 2.6.2` 的 `CHANGELOG` 写明 LoongArch 是 2.6.0（2025-01-23）新增架构；
Debian 2.6.2-2 已不再包含这些 LoongArch 补丁。

### 2.2 补丁清单与建议补丁集

**最终建议**：`patches/libseccomp/series.ubuntu`（Ubuntu 现有 2 个 + 新增 8 个）：

```text
python_Fix_distutils_DeprecationWarning.patch
python_single_version_externally_managed.patch
syscalls_update_to_Linux_v6.0.patch
tests_add_fstatfs_syscall_in_the_06-sim-actions.patch
arch_Add_64-bit_LoongArch_support.patch
tests_Add_64-bit_LoongArch_support.patch
doc_update_README_and_manpage_for_64-bit_LoongArch.patch
tests_Fix_wrong_syscall-error_in_test_29.patch
tests_only_use_bogus_syscall_numbers_in_test_29.patch
syscalls_Update_the_syscall_table_for_Linux_v6.12-rc5.patch
```

| 类别 | 补丁 | 必要性（本任务验证） |
|---|---|---|
| 运行时 | `syscalls_update_to_Linux_v6.0.patch`、`arch_Add_64-bit_LoongArch_support.patch` | 必需 |
| 测试 06 | `tests_add_fstatfs_syscall_in_the_06-sim-actions.patch` | 与 `tests_Add` 配合；测试集保留 |
| 测试 38/55 | `tests_Add_64-bit_LoongArch_support.patch` | 必需（loongarch 期望段） |
| 测试 29 稳健性 | `tests_Fix_wrong_syscall-error_in_test_29.patch`、`tests_only_use_bogus_syscall_numbers_in_test_29.patch` | 原生 loong64 实测可省略；推荐集保留以对齐 Debian |
| ABI 表 + 测试 | `syscalls_Update_the_syscall_table_for_Linux_v6.12-rc5.patch` | 推荐（fstat/newfstatat=80/79，测试 38/55 必需） |
| 文档 | `doc_update_README_and_manpage_for_64-bit_LoongArch.patch` | 可省略 |

各补丁来源/上游 commit/适用版本/预期冲突/验证方法逐项表见
`patches/libseccomp/README.md` 第 2、3、6 节。要点：

- 全部 8 个新增补丁都是上游提交；Debian 2.5.5-2 先于上游 2.6.0 回移植。
- 顺序有依赖：`syscalls_update` → `arch_Add`；`arch_Add` → `tests_Add`；
  `tests_Add` → `syscalls_Update...v6.12`；`tests_Fix...` → `tests_only_use_bogus...`。
- `tests_add_fstatfs...` 与 `tests_Add...` 都改 `tests/06-sim-actions.tests`，必须按
  Debian 顺序。
- 暂不回移植 `arch_unify_handling_of_syscall.tbl...`、`arch_adapt...Linux_6.11`：
  它们只改 `src/arch-syscall-validate`，不影响运行时/回归测试；Noble 基线内核 6.8 不需要。
- Ubuntu 的两个 Python 补丁与 Debian 同名补丁**内容完全相同**，不要重复添加。
- 其中 `doc_update_README_and_manpage_for_64-bit_LoongArch.patch` 仅改 README/manpage，
  可省略；`tests_Fix_wrong_syscall-error_in_test_29.patch` 与
  `tests_only_use_bogus_syscall_numbers_in_test_29.patch` 是 test 29 的稳健性修复，
  在本目标上也可省略（实测：原生 loong64 上不加这两个补丁时 test 29 仍通过）。
- 因此另提供 `series.ubuntu.test-minimal`（新增 5 个：`syscalls_update`、
  `tests_add_fstatfs`、`arch_Add`、`tests_Add`、`syscalls_Update...v6.12`），
  已在 x86 完整 `make check` 通过（8657 用例、0 失败；推荐集为 8656，差异来自 test 29 数据变化）；这是“可测试的最小集”。
  推荐集 `series.ubuntu` 仍与 Debian 2.5.5-2 去掉维护脚本后的范围对齐。

### 2.3 运行时最小集与推荐集的差异

`patches/libseccomp/series.ubuntu.runtime-minimal` 只包含
`syscalls_update` + `arch_Add`，可以编译，`scmp_arch_detect` 也能识别 `loongarch64`。
但 `src/syscalls.csv` 中 LoongArch 的 `fstat`/`newfstatat` 仍是 `PNR`。

**原生 loongarch64 实测**（用交叉编译的 libseccomp + qemu-user；不是 x86 宿主上的
跨架构模拟）：

| 输入值 | 来源 | runtime-minimal `rule_add` / `exact` | 推荐集（含 6.12 表）`rule_add` / `exact` |
|---|---|---:|---:|
| `-10246` | `__PNR_fstat`（Noble 交叉头文件 6.8.0-39 未定义 `__NR_fstat`） | `0` / `-33` (`-EDOM`) | `0` / `-33` (`-EDOM`) |
| `-10031` | `__PNR_newfstatat` | `0` / `-33` (`-EDOM`) | `0` / `-33` (`-EDOM`) |
| `80` | 表内 `fstat`（推荐集）/原始号 | `0` / `0` | `0` / `0` |
| `79` | 表内 `newfstatat`（推荐集）/原始号 | `0` / `0` | `0` / `0` |
| `291` | `statx` | `0` / `0` | `0` / `0` |

- **不会 fatal**：systemd 的 `seccomp_add_syscall_filter_item()` 用
  `seccomp_rule_add_exact()`，只对 `-EDOM` 忽略；chrony/apt 用
  `seccomp_rule_add()`（非 exact），PNR 返回 0；因此“最小集导致 systemd/chrony 启动/
  规则添加失败”的说法不成立。
- **但规则不生效**：非 exact 的 PNR 规则会以“极大 syscall 号”（如
  `4294957050`/`4294957265`，即无符号的 `-10246`/`-10031`）写入 PFC，内核永远不会命中；
  exact 的 PNR 规则直接以 `-EDOM` 被 systemd 忽略。也就是 runtime-minimal 下
  `fstat`/`newfstatat` 的规则**不生效**。在默认拒绝（allow-list）的过滤配置中，这些
  syscall 可能不会被放行（若程序实际调用则可能被 kernel 以 SIGSYS/KILL 拒绝）；在默认
  允许（deny-list）配置中则不会被阻止。Noble updates 6.8.0-163 已实现这两个 syscall，
  因此推荐集更安全。
- **systemd**：其过滤集合使用 `seccomp_syscall_resolve_name()` 按名字解析；包含 6.12
  表补丁后，`fstat`/`newfstatat` 解析为 80/79，规则才会真正生效。没有 6.12 表补丁时
  按名字解析到 PNR，被 exact 逻辑忽略。
- **chrony/apt**：它们使用 `SCMP_SYS()` 宏，其值来自编译时的内核头文件：
  - 用 Noble updates `linux-libc-dev`（6.8.0-163+，定义了 `__NR_fstat`/`__NR_newfstatat`）
    构建时，`SCMP_SYS(fstat)`=80，配合推荐集可写入真实规则；
  - 用 Noble 交叉头文件 `linux-libc-dev-loong64-cross 6.8.0-39.39cross1` 或 GA 内核头文件
    构建时，`SCMP_SYS(fstat)`=`__PNR_fstat`（-10246），即使 libseccomp 是推荐集，规则
    仍是无效的 PNR 号。**这是构建环境对内核头文件版本的隐藏依赖**（见 2.4、3.2）。
- **测试**：没有 6.12 表补丁时，测试 38/55 因 `tests_Add...patch` 的期望 PFC 中
  `fstat` 仍为 `-10245`（4294957051），而 `syscalls_update` 定义的
  `__PNR_fstat` 为 `-10246`（4294957050）而失败；6.12 表补丁同时修正这些期望。

> 注意：如果在 x86_64 宿主上构造“native arch=x86_64、另加 loongarch64”的 seccomp 上下文，
> 再把 PNR 值传给 `seccomp_rule_add()`，会因 `arch_syscall_translate()` 以 native
> x86_64 解释输入而得到 `-14`/`-EFAULT`。这是跨架构模拟的假象，**不代表原生 loong64**；
> 本文的原生结论来自交叉编译 + qemu 运行。

**结论**：runtime-minimal 只适合“先 bootstrap、`nocheck`”的快速验证；生产/CI 应使用
`series.ubuntu` 的推荐集（含 6.12 表补丁），并确保 chrony/apt 使用带
`__ARCH_WANT_NEW_STAT` 的 `linux-libc-dev`（如 6.8.0-163+）。

### 2.4 Noble 6.8 内核与 6.11+ ABI 的差异

- 上游 Linux 6.8 的 LoongArch `arch/loongarch/include/uapi/asm/unistd.h` 只有
  `__ARCH_WANT_SYS_CLONE`/`__ARCH_WANT_SYS_CLONE3`，没有 `__ARCH_WANT_NEW_STAT`；
  `asm-generic/unistd.h` 中 `newfstatat=79`/`fstat=80` 被该条件保护，所以**上游 6.8
  基线没有实现这两个号**。Linux 6.11 通过 commit `7697a0fe0154`
  （`LoongArch: Define __ARCH_WANT_NEW_STAT in unistd.h`）加入，并回移植到 6.10.6 stable。
- **但 Ubuntu Noble 的更新内核 `linux 6.8.0-163.163` 的 diff 已包含**
  `+#define __ARCH_WANT_NEW_STAT`（`data/raw/sources/ubuntu/linux_6.8.0-163.163.diff.gz`，
  changelog 中也有 “LoongArch: Define __ARCH_WANT_NEW_STAT in unistd.h”）；GA 版
  `linux 6.8.0-31.31` 未包含。所以**目标 `noble-updates` 内核实际提供
  `fstat=80`/`newfstatat=79`**，与 libseccomp 6.12 表一致。
- 在未回移植的 GA 6.8.0-31 上，这两个规则对应 `ENOSYS` 号，不会拦截正常调用。
- 反过来，保留 PNR 会使 systemd 按名字解析的 `fstat`/`newfstatat` 规则被忽略，并使
  依赖 `SCMP_SYS()` 的 chrony/apt 在旧头文件下生成无效 PNR 规则；同时测试 38/55 失败。
  因此推荐采用 6.12 表更新；仍需在目标内核上做一次 `strace`/seccomp 回归确认。
- Debian 2.5.5-2 正是同时包含该 6.12 表补丁，并在 Debian loong64 上使用。

### 2.5 已完成的验证

环境：x86_64 宿主，本地构建的 `gperf 3.1`（只放在工作目录，未安装到宿主），
`./configure --disable-python`（宿主无 cython3；Python 绑定未验证）。

| 验证项 | 结果 |
|---|---|
| Ubuntu `2.5.5-1ubuntu3.1` + 追加 8 个补丁，`dpkg-source --before-build` | 全部应用成功 |
| 配置/编译 | 成功 |
| `06-sim-actions` | 398/398 通过 |
| `29-sim-pseudo_syscall` | 12/12 通过 |
| `38-basic-pfc_coverage` | 1/1 通过 |
| `55-basic-pfc_binary_tree` | 1/1 通过 |
| `15/16/23/36/53/56` 相关批次 | 全部通过 |
| 完整 `make check` | 8656 通过，0 失败，83 跳过（valgrind 未安装） |
| 交叉构建（gcc 13.3 loongarch64） | 成功；`scmp_arch_detect` 返回 `loongarch64`；`scmp_sys_resolver -a loongarch64 fstat` = `80`、`newfstatat` = `79`、`openat` = `56`、`read` = `63`、`write` = `64`、`clone3` = `435` |
| 原生 arch 的名字解析（qemu 运行交叉构建的 `scmp_sys_resolver`） | 推荐集：`fstat`=80、`newfstatat`=79；runtime-minimal：`fstat`=-10246、`newfstatat`=-10031 |
| runtime-minimal 的原生 loong64 `fstat`/`newfstatat` 规则添加 | PNR 下 `rule_add=0`、`exact=-EDOM`（不是 fatal）；但 PNR 规则不生效，且测试 38/55 失败；推荐集用 6.12 表解析为 80/79 |

未完成/不能在此环境验证：

- LoongArch 原生内核上的 `seccomp_load()`、systemd/chrony/apt 的真实过滤行为；
- Python 绑定（无 cython3）；
- valgrind 测试；
- qemu-user 下直接跑 `tests/38-basic-pfc_coverage` 退出 14（与 qemu-user 的
  libseccomp API 探测/导出限制有关），**不作为补丁失败**；跨架构输出以 x86 宿主回归
  与交叉编译的 `scmp_*` 工具为准。

### 2.6 应用方式

```bash
# 在 libseccomp 2.5.5-1ubuntu3.1 源码根目录
cp /data/dsh/ubuntu-loongarch64/patches/libseccomp/*.patch debian/patches/
# 将 series.ubuntu 中“--- 以下为本次建议追加...”之后的 8 行追加到 debian/patches/series
# 然后在 changelog 中记录；不要重复添加 Ubuntu 已有的两个 Python 补丁
```

更完整的说明、每个补丁的来源/冲突/测试方法、SHA256 见
`patches/libseccomp/README.md`。

> 构建注意：补丁改的是 `src/Makefile.am`，`Makefile.in` 由 automake 在 `make` 时
> 重新生成（本次实测日志出现 `automake-1.16`）。Debian 构建环境通过 `debhelper` →
> `dh-autoreconf` 提供 automake；如果脱离 Debian 工具链手工构建，需先 `autoreconf -fi`。

---

## 3. T3.2 Build-Depends 审计

### 3.1 发现的 `libseccomp-dev` 架构列表

数据来自 Ubuntu Noble Sources 索引/源码（2026-12-26）与已下载的 `debian/control`。

| 源码包 | 审计版本 | `libseccomp-dev` 行（节选） | 含 `loong64`？ | 建议 |
|---|---|---|---|---|
| `libseccomp` | `2.5.5-1ubuntu3.1` | 无架构限制（包本身为 `linux-any`） | 构建目标 | 先回移植 8 个 LoongArch64 补丁；不需要改 control |
| `systemd` | `255.4-1ubuntu8.19`（`.8` 相同） | `libseccomp-dev (>= 2.3.1) [amd64 arm64 armel armhf i386 mips mipsel mips64 mips64el x32 powerpc ppc64 ppc64el riscv64 s390x]` | 否 | 加 `loong64`（`patches/systemd/0001`）；先装带补丁的 libseccomp-dev |
| `apt` | `2.7.14build2` | `libseccomp-dev (>= 2.4.2) [amd64 arm64 armel armhf i386 mips mips64el mipsel ppc64el s390x hppa powerpc powerpcspe ppc64 x32]` | 否 | M1 暂不改；M2 单独验证后决定 |
| `apt` | `2.8.4ubuntu0.1`（`noble-updates`/`-security`） | 同上（逐字相同） | 否 | 同 2.7.14；Debian apt 3.3.9 仍未含 loong64 |
| `chrony` | `4.5-1ubuntu4.2`（`noble-updates`） | `libseccomp-dev (>= 2.4.3-1~) [amd64 arm64 armel armhf hppa i386 mips mipsel mips64el powerpc powerpcspe ppc64 ppc64el riscv64 s390x x32]` | 否 | 加 `loong64`；若暂不改，必须在 `debian/rules` 中把 `loong64` 加入去除 `-F 1` 的列表，否则服务启动失败 |

建议修改文本（仅 Build-Depends 行，实际应用请以补丁/包维护者复核为准）：

```text
# systemd 255.4（0001）
libseccomp-dev (>= 2.3.1) [amd64 arm64 armel armhf i386 loong64 mips mipsel mips64 mips64el x32 powerpc ppc64 ppc64el riscv64 s390x],

# systemd 255.4 UEFI（0002）
python3-pyelftools [amd64 i386 arm64 armhf loong64 riscv64] <!stage1>,

# chrony 4.5（推荐，在 libseccomp 补丁就绪后）
libseccomp-dev (>= 2.4.3-1~) [amd64 arm64 armel armhf hppa i386 loong64 mips mipsel mips64el powerpc powerpcspe ppc64 ppc64el riscv64 s390x x32],

# apt 2.7.14/2.8.4（M1 不建议；M2 验证后再用）
libseccomp-dev (>= 2.4.2) [amd64 arm64 armel armhf i386 loong64 mips mips64el mipsel ppc64el s390x hppa powerpc powerpcspe ppc64 x32],
```

补充：Debian `chrony 4.9-3` 的 Build-Depends 已为
`libseccomp-dev (>= 2.5.5-2~) [.. loong64 ..]`；Debian `systemd 257.2-2` 与 `263-1`
的 `libseccomp-dev`、`python3-pyelftools` 列表均包含 `loong64`。
Ubuntu Noble 版本号 `2.5.5-1ubuntu3.1` 按 Debian 版本比较**小于** `2.5.5-2~`，
所以不要把 Debian chrony 的 `>= 2.5.5-2~` 原样抄到 Noble；使用项目自身的 libseccomp
版本号，或维持现有 `>= 2.4.3-1~` 并在构建顺序上保证先装补丁版。

### 3.2 功能影响

#### systemd 255.4

- `meson.build` 用 `libseccomp.found()` 决定 `HAVE_SECCOMP`；无 `libseccomp-dev` 时
  为 0。`src/core/load-fragment-gperf.gperf.in` 中以下指令变成
  `config_parse_warn_compat(... DISABLED_CONFIGURATION)`，仅 debug 日志并忽略：
  `SystemCallFilter=`、`SystemCallArchitectures=`、`SystemCallErrorNumber=`、
  `SystemCallLog=`、`MemoryDenyWriteExecute=`、`RestrictNamespaces=`、
  `RestrictRealtime=`、`RestrictSUIDSGID=`、`RestrictAddressFamilies=`、
  `LockPersonality=`。
- 这不是单纯“少一层硬化”：这些单元指令在 loong64 上全部无效，`systemd-analyze
  security` 的对应检查也会失效；依赖这些指令的服务（包括基础系统服务和容器运行时）
  的安全边界下降。
- 加上 `loong64` 后，`HAVE_SECCOMP=1`，上述指令恢复。建议使用包含 6.12 表补丁的
  libseccomp：否则 systemd 按名字解析的 `fstat`/`newfstatat` 规则会以 PNR 形式被忽略
  （是规则不生效/allow-list 下可能未放行，不是启动失败，见 2.3）。
- `systemd 255.4` 上游 `NEWS` 已写 “seccomp now supports the LoongArch64 architecture”；
  `seccomp-util.c` 的 `__loongarch_lp64` 分支已在 255.4 中存在，**不需要额外回移植
  seccomp 实现**。

#### apt

- apt 的 `methods/aptmethod.h` 在 `#ifdef HAVE_SECCOMP` 下使用 libseccomp；
  `LoadSeccomp()` 先检查 `APT::Sandbox::Seccomp`，该选项**默认 false**
  （`debian/NEWS`：apt 1.6 起 “Seccomp sandboxing has been turned off by default”）。
- 因此：
  - 不编译 libseccomp、且用户不显式开启 `APT::Sandbox::Seccomp=true`：**默认功能不变**。
  - 编译 libseccomp 但不开启：同样不变；只是 `APT::Sandbox::Seccomp=true` 时可用的
    sandbox 能力被编译掉。
  - 若把 `loong64` 加入 Build-Depends 并开启 sandbox：需要带 LoongArch 支持的
    libseccomp；`ALLOW(fstat)` 等宏使用 `SCMP_SYS()`，其值取决于构建时的内核头文件。
    旧头文件（如 6.8.0-39）下 `fstat`/`newfstatat` 为 PNR，规则会变成无效号（非 fatal，
    但 sandbox 的允许/拒绝集合可能不完整）。应使用 6.8.0-163+ 的 `linux-libc-dev` 并做
    集成测试。
- Debian `apt 3.3.9`（2026-12-26 的 sid Sources）仍排除 `loong64`，说明“能否启用”
  不是 Ubuntu 独有的延迟；**建议 M1 保持现状，作为低优先级、需要单独测试的项**。

#### chrony

- Ubuntu `debian/rules` 始终传 `--enable-scfilter`；configure 在找不到 libseccomp 时
  静默不定义 `FEAT_SCFILTER`，包仍能构建。
- 但 `debian/chrony.default` 默认 `DAEMON_OPTS="-F 1"`；`main.c` 在 `scfilter_level != 0`
  时调用 `SYS_EnableSystemCallFilter()`；`sys.c` 在未定义 `FEAT_SCFILTER` 时
  `LOG_FATAL("system call filter not supported")`。**所以当前排除 loong64 的构建产物
  按默认配置启动 chronyd 会失败。** 这是本审计中最直接的功能性阻塞之一。
- 解决方向：
  1. 推荐：先回移植 libseccomp（含 6.12 表补丁），再把 `loong64` 加入 chrony
     Build-Depends；这样 `FEAT_SCFILTER` 启用，`-F 1` 正常；
  2. 临时 workaround：若暂时不启用 seccomp，把 `loong64` 加入 `debian/rules` 中
     `ifneq (,$(filter $(DEB_HOST_ARCH), alpha ia64 m68k sh4 sparc64))` 的列表，
     使 `/etc/default/chrony` 的 `-F 1` 被移除。该方案只是避免启动失败，不提供
     seccomp 硬化，需在文档/包变更中明确记录。
- **构建头文件同样重要**：chrony 的允许列表用 `SCMP_SYS(fstat)`/`SCMP_SYS(newfstatat)`
  等宏。若用交叉头文件 `linux-libc-dev-loong64-cross 6.8.0-39` 或 GA 6.8.0-31 头文件
  构建，这些宏为 PNR，即使 libseccomp 已含 LoongArch 支持，规则也会变成无效号；
  chrony level 1 是默认拒绝策略，若内核/glibc 实际调用这些号而未被放行，可能出现
  `SIGSYS`。**建议用 6.8.0-163+ 的 `linux-libc-dev` 构建 chrony**，或在目标内核上用
  `strace` 确认实际 syscall。如需在包层面强制，可考虑加
  `linux-libc-dev (>= 6.8.0-163~) [loong64]`（或项目等效版本）到 Build-Depends；
  这属于可选加固，不是本任务的最小改动。
- Debian `chrony 4.9-3` 已包含 `loong64`，且要求 libseccomp `>= 2.5.5-2~`；
  与 2.3 的结论一致：**上游/发行版都要求先有带 LoongArch 支持的 libseccomp**。

### 3.2.1 测试影响

- **systemd**：`src/test/meson.build` 中 `test-seccomp` 的 `conditions` 为
  `HAVE_SECCOMP`；无 `libseccomp-dev` 时该测试不构建，seccomp 相关回归完全缺失。
  启用后应恢复 `test-seccomp`，并结合 `systemd-analyze security` 检查过滤集合。
- **chrony**：上游系统测试 `test/system/099-scfilter`、`199-scfilter` 开头检查
  `SCFILTER` 特性，未编译 seccomp 时直接 `test_skip`。也就是说，当前 loong64 构建
  不仅 `chronyd -F 1` 默认配置启动失败，seccomp 回归测试也会被跳过。
- **apt**：源码/测试中没有针对 `APT::Sandbox::Seccomp` 的专门单测；即使启用
  libseccomp，也需要通过 `apt -o APT::Sandbox::Seccomp=true update` 做集成冒烟。
  由于该开关默认关闭，M1 不启用 apt seccomp 不会降低默认行为覆盖。

### 3.3 构建依赖顺序与失败模式

1. **libseccomp**：按 2.2/2.6 应用 8 个补丁，构建并安装 `libseccomp-dev`。
2. **systemd**：加 `loong64`；configure 时 `HAVE_SECCOMP=1`。若 libseccomp 未打补丁，
   `seccomp-util.c` 中 `SCMP_ARCH_LOONGARCH64` 可能未定义 -> 编译失败。
3. **chrony**：加 `loong64`；configure 的 `test_code seccomp` 通过；运行期
   `seccomp_init()`/规则添加依赖补丁版 libseccomp。
4. **apt**：暂不加；若要加，最后验证。

> 如果只改 systemd/chrony 的 Build-Depends 而不先构建 libseccomp，sbuild 会解析到
> 现有未打补丁的 `libseccomp-dev`，得到“能编译但行为错误”或 FTBFS 的产物。
> 这正是需要把 libseccomp 作为前置包/前置仓库版本处理的原因。

### 3.4 同模式的其他包（不在本任务范围，供 lead 排期）

2026-12-26 扫描 Noble Sources 还发现：

- `qemu`：`libseccomp-dev [amd64 arm64 armel armhf i386 mips64el mipsel ppc64 ppc64el powerpc riscv64 s390x x32]`（无 loong64）——QEMU 的 seccomp sandbox 在 loong64 上默认关闭。
- `man-db`：`libseccomp-dev [amd64 arm64 armel armhf hppa i386 mips mips64el mipsel powerpc powerpcspe ppc64 ppc64el s390x x32]`（无 loong64）。
- `tor`：`libseccomp-dev [amd64 i386]`（无 loong64）。
- 反之，`runc-app`、`containerd-app`、`docker.io-app`、`snapd` 等已无条件使用
  `libseccomp-dev`；它们在 loong64 上需要补丁版 libseccomp 才能正常创建 seccomp 过滤。

这些包不影响本任务的 T3 结论，但说明 libseccomp 回移植的收益范围大于
systemd/apt/chrony。建议在 M2 建立基础包清单后统一复查。

---

## 4. T3.3 systemd-boot / UEFI 回移植评估

### 4.1 现状

- Ubuntu Noble `systemd 255.4-1ubuntu8.19`（及 `.8`）：
  - `debian/control`：`systemd-boot`、`systemd-boot-efi` 的
    `Architecture: amd64 i386 arm64 armhf riscv64`；
  - `Build-Depends`：`python3-pyelftools [amd64 i386 arm64 armhf riscv64] <!stage1>`；
  - `debian/rules`：`-Dbootloader=$(if $(filter x32,$(DEB_HOST_ARCH)),disabled,auto)`。
  - 即 loong64 上 `python3-pyelftools` 不在 Build-Depends，`auto` 关闭 bootloader；
    `systemd-boot*` 包也不声明 loong64。
- Debian `systemd 257.2-2` changelog：
  - `Enable libseccomp on loong64 and hppa`
  - `Enable UEFI on loong64`
  - 其 `debian/control` 的 `systemd-boot`/`systemd-boot-efi` 为
    `amd64 i386 arm64 armhf loong64 riscv64`；`python3-pyelftools` 含 `loong64`；
    `systemd.install` / `systemd.manpages` 的相关列表也含 `loong64`。

### 4.2 上游代码是否已经支持？

**是，且不需要回移植 LoongArch EFI 实现。** 证据（`systemd-stable-255.4` 源码）：

- `meson.build`：
  ```meson
  efi_arch = {
          ...
          'loongarch64' : 'loongarch64',
          ...
  }
  ```
- `src/boot/efi/pe.c`：
  ```c
  #elif defined(__loongarch__) && __loongarch_grlen == 64
  #  define TARGET_MACHINE_TYPE 0x6264U
  ```
- `tools/elf2efi.py`：`"EM_LOONGARCH": 0x6232 if elf.elfclass == 32 else 0x6264`。
- `NEWS`：早期版本已写 “Initial support for the LoongArch architecture has been
  added (system call lists, GPT partition table UUIDs, etc)”。
- `src/shared/seccomp-util.c`：`SCMP_ARCH_LOONGARCH64` 分支已存在。

因此，Noble 255.4 的 UEFI 缺口主要是**打包开关**和**旧编译器的 SIMD 选项**。

### 4.3 最小回移植范围

建议拆成两个阶段，便于回滚：

#### 阶段一：只启用 seccomp（M1/M2，推荐先做）

- 改动：`debian/control` 的 `libseccomp-dev` 加 `loong64`（`0001`）。
- 不改 `python3-pyelftools`/`systemd-boot*`，因此 `auto` 会关闭 UEFI，`systemd-boot`
  仍不构建；`systemd-measure`/`systemd-pcrlock` 二进制会因 TPM2/OpenSSL 启用而构建，
  但它们由 `[!i386]` install 行覆盖，无 manpage（manpage 需 `ENABLE_BOOTLOADER`），
  不会触发 `dh_missing` 缺文件。
- 前提：libseccomp 已含 LoongArch 支持；建议含 6.12 表补丁，以覆盖
  `fstat`/`newfstatat` 语义。
- 风险：要确保构建环境没有预装 `python3-pyelftools`（Build-Depends 未包含），否则
  `-Dbootloader=auto` 会意外打开 UEFI，而 `0002` 未应用时 `systemd-boot*` 包仍不含
  loong64、install 列表也未覆盖新增文件，可能 `dh_missing` 失败。可在 chroot 中确认
  `python3-pyelftools` 不在 Build-Depends 依赖闭包内。

#### 阶段二：启用 UEFI（M2/M4 前置，需真机验证）

- 改动：
  - `debian/control`：`python3-pyelftools` 加 `loong64`；
    `systemd-boot`、`systemd-boot-efi` 的 `Architecture` 加 `loong64`（`0002`）。
  - `debian/systemd.install`：32 行架构列表加 `loong64`；
    `debian/systemd.manpages`：21 行加 `loong64`（`0002`）。
  - `debian/patches/`：加入 `0003` 条件化 EFI SIMD 标志。
  - `debian/rules`：本方案**不改**；`-Dbootloader=auto` 在
    `python3-pyelftools` 存在时会打开。若希望像 Debian 257.2 一样显式启用，可将
    `auto` 改为 `amd64 i386 arm64 armhf loong64 riscv64` 的 `enabled` 列表；属于可选的
    hardening/可诊断性改动，不是最小必需。
- 为什么必须改 53 行 install/manpages：
  - 启用 bootloader 后，`systemd-pcrextend`、`systemd-tpm2-setup`、`systemd-pcrphase*`
    等（`ENABLE_BOOTLOADER` 条件）以及 `systemd-measure`、`systemd-pcrlock`、
    `systemd-stub` 的 manpage（同样以 `ENABLE_BOOTLOADER` 为条件）会在 loong64 上构建；
    原架构列表 `[amd64 arm64 armhf riscv64]` / `[amd64 i386 arm64 armhf riscv64]`
    不包含 loong64，`dh_missing --fail-missing` 会失败。
  - 对照 Debian 257.2-2 的 `systemd.install`/`systemd.manpages`，这些行同样包含
    `loong64`。
- 阶段二测/ rollout 见第 5 节。

### 4.4 为什么 255.4 需要 0003，以及为什么不能原样用 PR #31608

- 上游 PR #31608 “loongarch64: disable simd when build efi”
  （commit `c538e480f83b3ace9c888a5b5e8dd8157342bda7`）于 **2024-03-07** 合并；
  systemd `v255.4` tag 日期为 **2024-02-27**，因此 255.4 不含该改动。
- 若不处理，使用支持 LSX/LASX 的编译器（如 GCC 14）构建 EFI 二进制时，编译器可能
  生成 SIMD 指令；Loongson 固件/UEFI 应用不支持这些指令，可出现 “sd-boot 无法执行”
  （参见 Loongson Firmware issue #93 与 systemd PR #31608 的讨论）。
- **但** Ubuntu Noble 默认 GCC 13.3 的目标不支持 `-mlsx`/`-mno-lsx`：
  本任务实测：
  ```text
  loongarch64-linux-gnu-gcc-13 -mno-lsx -mno-lasx ...
  error: unrecognized command-line option '-mno-lsx'
  error: unrecognized command-line option '-mno-lasx'
  loongarch64-linux-gnu-gcc-14 -mno-lsx -mno-lasx ... -> OK
  ```
  即原样应用上游 PR 会让 Noble 的 GCC 13 构建直接失败。
- `0003` 的写法：
  ```meson
  'loongarch64' : cc.get_supported_arguments(['-mno-lsx', '-mno-lasx']),
  ```
  - GCC 13：返回空数组，不传该选项（GCC 13 本身无 LSX，安全）；
  - GCC 14：返回两个选项，禁用 SIMD（需要）；
  - `systemd 255.4` 的同一 `meson.build` 已在用 `cc.get_supported_arguments()`，
    不引入新 API 风险。
  - 注：宿主未安装 meson，未做实际 Meson configure 验证；GCC 13/14 对选项的接受性已
    用交叉编译器直接验证。
- 边界：如果发行版 GCC 的 **libgcc** 在构建时默认启用了 LSX，仅编译选项可能无法消除
  libgcc 中的 SIMD；Ubuntu Noble 的 GCC 13 默认 `-march=loongarch64`、无 SIMD，但项目
  自建 GCC 时仍需复核 configure 参数（见“待验证项”）。

### 4.5 打包补丁的实际内容

- `patches/systemd/0001-debian-enable-loong64-seccomp.patch`：仅 `debian/control`
  的 `libseccomp-dev` 行加 `loong64`。
- `patches/systemd/0002-debian-enable-loong64-uefi.patch`：
  - `debian/control`：`python3-pyelftools` 行加 `loong64`；
    `systemd-boot`、`systemd-boot-efi` 的 `Architecture` 由
    `amd64 i386 arm64 armhf riscv64` 改为 `amd64 i386 arm64 armhf loong64 riscv64`；
  - `debian/systemd.install`：32 行 `[amd64 arm64 armhf riscv64]` /
    `[amd64 i386 arm64 armhf riscv64]` 加入 `loong64`；
  - `debian/systemd.manpages`：21 行同样加入 `loong64`。
- `patches/systemd/0003-loongarch64-efi-simd-flags-conditional.patch`：
  `src/boot/efi/meson.build` 的 `efi_arch_c_args` 增加条件化 `loong64` 项。

应用验证：

- 在 `systemd 255.4-1ubuntu8.19` 的 `debian/` 上，`0001`、`0002` 均 `patch --dry-run`
  通过；两者顺序应用成功。
- `0003` 在 pristine 255.4 源码上通过；在已应用 Ubuntu 97 个 `debian/patches` 的
  255.4 源码树上也通过（`dpkg-source --before-build` 后 `patch --dry-run` 成功）。
- **没有**执行 systemd/apt/chrony 的 loong64 构建；因此以上是“可应用性”验证，不是
  构建/启动验证。

### 4.6 UEFI 相关风险

- 上游 `src/boot/efi/linux.c` 的注释只列出 ARM/AArch64、x86、RISC-V；虽然
  `efi_arch`/`pe.c`/`elf2efi.py` 已支持 LoongArch，实际 EFI stub 启动协议与内核
  `LINUX_INITRD_MEDIA_GUID` 支持仍需在 6.8 内核 + 目标固件上验证。
- Noble 255.4 没有 `systemd-boot-efi` 签名包，也没有 loong64 `shim`；
  Secure Boot 链仍待硬件/固件确认。本方案只解决“可构建/unsigned UEFI 可执行”。
- 启用 UEFI 会改变安装文件集合；如果构建 profile/选项（`nodoc`、`stage1`、
  `tpm2=disabled` 等）变化，需按实际选项重新核对 `systemd.install`/`manpages` 的
  架构列表，避免缺文件或多文件。
- Noble 当前 amd64/universe/updates 的 Packages 索引中**未发现 `qemu-efi-loongarch64`**
  （2026-12-26 查询；只有 `qemu-system-misc`、`qemu-efi-aarch64/arm/riscv64` 等）。
  QEMU UEFI 冒烟需要外部/后续 LoongArch 固件，不能假定 Noble 仓库已提供；
  真机固件验证仍是主验收路径。
- `systemd 255.4` 与 Debian 257.2 的 `systemd-boot` 打包已有差异（例如 257.2 有
  `systemd-boot-efi-*-signed-template`、`systemd-bootctl.socket` 等）；不要把 257.2 的
  包定义整体照搬，按 255.4 现有包结构最小化。

---

## 5. 构建、测试与回滚方案

### 5.1 构建顺序（建议）

```text
1) libseccomp 2.5.5-1ubuntu3.1 + 8 个补丁
   -> 生成 libseccomp-dev/libseccomp2/seccomp/python3-seccomp（如启用 Python）
2) systemd 255.4-1ubuntu8.19
   -> 阶段一：0001；阶段二：0002，并把 0003 加入 debian/patches/series
3) chrony 4.5-1ubuntu4.2
   -> 加 loong64 到 libseccomp-dev Build-Depends
4) apt 2.7.14 / 2.8.4
   -> 暂不启用 seccomp（Build-Depends 保持排除）
```

> 先安装第 1 步的 `libseccomp-dev` 到构建 chroot，再构建后续包。若使用 `sbuild`
> 的独立 chroot，需要先让项目仓库提供补丁版 libseccomp 的 binary 包。

### 5.2 libseccomp 测试

- 在 loong64 chroot 中：`dpkg-buildpackage -b`，执行上游 `make check`（或
  `debian/rules` 的测试）；核对：
  - `scmp_arch_detect` 输出 `loongarch64`；
  - `scmp_sys_resolver -a loongarch64 fstat` → 80、`newfstatat` → 79、
    `openat` → 56、`read` → 63、`write` → 64；
  - `scmp_sys_resolver -a loongarch64 fstat` → 80、`newfstatat` → 79；
    systemd 的过滤集合不再以 `-EDOM` 忽略这两个 syscall；
  - chrony/apt 的构建头文件（`linux-libc-dev`）确实定义了 `__NR_fstat`/`__NR_newfstatat`
    （可用交叉预处理器检查，或检查 `asm/unistd.h` 中的 `__ARCH_WANT_NEW_STAT`）；
  - Python 绑定（`python3-seccomp`）在 cython3/目标 Python 可用后单独测试。
- 失败/回滚：若 6.12 表补丁在目标内核上产生问题，可退回 runtime-minimal，但必须同时
  禁用 systemd/chrony 的 seccomp 或接受其过滤器失败；不推荐。

### 5.3 systemd 测试

阶段一（seccomp）：

```bash
# 构建后确认
grep -E 'HAVE_SECCOMP|ENABLE_BOOTLOADER' <builddir>/config.h
meson configure <builddir> | grep -E 'seccomp|bootloader'
nm -D <builddir>/src/core/systemd | grep -i seccomp | head
systemd-analyze security --offline=yes /path/to/test.service
```

- 期望：`seccomp` 为 enabled，bootloader 关闭；`test-seccomp` 可构建/运行；
  `SystemCallFilter=@system-service` 的测试服务能启动；`systemd-analyze security`
  不再显示 seccomp 相关项为 “disabled at compile time”。

阶段二（UEFI）：

```bash
# 构建后
find debian/tmp/usr/lib/systemd/boot -type f
# 期望存在 systemd-bootloongarch64.efi、linuxloongarch64.efi.stub、
# addonloongarch64.efi.stub 等
loongarch64-linux-gnu-objdump -d debian/tmp/usr/lib/systemd/boot/efi/systemd-bootloongarch64.efi | \
  grep -E 'vadd|vld|vst' | head   # 期望无输出（GCC 14 路径）
# QEMU（如果 Noble 有对应固件包）
qemu-system-loongarch64 -bios /usr/share/qemu-efi-loongarch64/QEMU_EFI.fd ...
# 真机：bootctl install / 固件菜单启动
```

- 期望：EFI 文件存在；GCC 14 构建无 LSX/LASX；GCC 13 构建本身不会生成 SIMD；
  QEMU 能进入 systemd-boot；真机固件能加载（需 hardware 验证，不以 QEMU 结果代替）。
- 失败/回滚：见 5.5。

### 5.4 chrony / apt 测试

chrony（加 `loong64` 后）：

```bash
# 确认 FEAT_SCFILTER 生效
strings /usr/sbin/chronyd | grep -i 'Loaded seccomp filter' || true
# 默认配置（/etc/default/chrony 的 DAEMON_OPTS="-F 1"）启动
systemctl start chrony && journalctl -u chrony --no-pager | tail -50
chronyc tracking
```

- 期望：chronyd 正常启动，日志出现 `Loaded seccomp filter (level 1)` 或等价信息；
  无 `Failed to add seccomp rules`/`system call filter not supported`。
- 若失败：检查是否用了补丁版 libseccomp、是否把 `loong64` 加进了 Build-Depends；
  临时回滚为“loong64 加入 rules 的 `-F 1` 去除列表”。

apt（仅当决定启用时）：

```bash
# 在 loong64 chroot/真机，使用本地仓库冒烟
apt -o APT::Sandbox::Seccomp=true update
apt -o APT::Sandbox::Seccomp=true install --download-only <pkg>
```

- 期望：无 `Cannot allow ...`/`Cannot init seccomp` fatal；默认（不设选项）行为不变。
- 若失败：保持 apt 的 Build-Depends 排除 loong64，不启用 sandbox；记录日志并回报。

### 5.5 回滚

本任务没有修改宿主或提交 Git，回滚只发生在源码/构建树：

**libseccomp**

1. 从 `debian/patches/series` 删除新增的 8 行（保留 Ubuntu 原有两个 Python 补丁）；
2. 删除复制进去的 8 个 `.patch` 文件；
3. 重新 `dpkg-source`/构建，恢复 2.5.5-1ubuntu3.1 原始二进制；
4. 下游（systemd/chrony）若已加 loong64，需同步回退 Build-Depends，否则会解析不到
   可用 libseccomp 或得到错误行为；chrony 还需按 3.2 的 workaround 处理 `-F 1`。

**systemd**

1. 删除 `debian/patches/loongarch64-efi-simd-flags-conditional.patch` 并从
   `debian/patches/series` 删除对应行；
2. 反向应用 `0001`/`0002`（`patch -R`），或在干净的 `debian/` 上重新打补丁；
3. 重新生成源码包/构建；确认 `libseccomp-dev` 列表恢复为不含 `loong64`。

**apt/chrony**

- apt：无需回滚（本任务不建议修改）；若已改，恢复 Build-Depends 行。
- chrony：若采用了 workaround 改 `debian/rules`，恢复原列表；若加过 Build-Depends，
  恢复原行。

回滚后建议重新跑一次 `dpkg-source --before-build` 和构建，确认没有任何残留
`debian/patches` 文件。

---

## 6. 待验证项（必须显式记录）

- [x] libseccomp 8 补丁的 loong64 交叉构建（T9，2026-12-26）：`dpkg-buildpackage -b -a loong64 -d -uc -us -j4` 退出码 0，产出 `libseccomp2`/`libseccomp-dev`/`seccomp` loong64 .deb；qemu-user 冒烟确认 `fstat=80`/`newfstatat=79` 与 `rule_add=0`。详见第 10 节。
- [ ] libseccomp 8 补丁在 LoongArch **原生内核/rootfs** 上的安装与 `make check`（T9 仅交叉构建 + qemu-user 冒烟；原生运行仍待 W3/真机）。
- [ ] libseccomp Python 绑定（需要 cython3/目标 Python；本次 `--disable-python`）。
- [ ] valgrind 测试（宿主无 valgrind）。
- [ ] `fstat=80`/`newfstatat=79` 在 Noble GA 6.8.0-31、updates 6.8.0-163（已含
      `__ARCH_WANT_NEW_STAT`）与未来 6.11+ 内核上的一致性需真机回归。
- [ ] 项目生成的 `linux-libc-dev` 必须定义 `__NR_fstat`/`__NR_newfstatat`（即
      `__ARCH_WANT_NEW_STAT`）；当前交叉头文件 6.8.0-39 没有，需用 6.8.0-163+ 或等效
      回移植，否则 chrony/apt 的 `SCMP_SYS(fstat)`/`newfstatat` 会变成无效 PNR 规则。
- [ ] systemd 255.4 + 0001 在 loong64 上构建成功，`HAVE_SECCOMP=1`，`SystemCallFilter=`
      实际生效。
- [ ] systemd 255.4 + 0002 + 0003 在 loong64 上构建成功，`systemd-bootloongarch64.efi`
      生成，且（GCC 14 路径）无 LSX/LASX；GCC 13 构建是否无 SIMD（GCC 13 本身不支持
      LSX，理论上安全）。
- [ ] 目标固件（3A5000/3A6000/3C6000 等）加载 `systemd-boot` 的真实行为；QEMU 成功
      不能代替真机。
- [ ] Secure Boot/shim 在 loong64 上是否必要；当前 Noble 无签名 boot 包。
- [ ] chrony `-F 1` 在补丁版 libseccomp 下正常启动；apt `APT::Sandbox::Seccomp=true`
      是否可用（若决定启用）。
- [ ] 项目自建 GCC 的 `--with-arch`/`--with-simd` 配置是否会在 libgcc 中引入 LSX；
      这会影响 systemd-boot 的可靠编译。
- [ ] `systemd 255.4` 的 `debian/tests/control`、autopkgtest 是否需要同步加 `loong64`
      的 `systemd-boot-efi`/`qemu-system-misc` 等依赖；尚未修改。
- [ ] `apt 2.8.4`/`chrony 4.5` 的后续 noble-updates 安全版本是否改变相关行；每次
      rebase 重新核对。
- [ ] `qemu`、`man-db`、`tor` 等同类 `libseccomp-dev` 架构排除（不在本任务范围）后续
      排期确认。

---

## 7. 产出文件清单

本任务写入（均在允许范围内）：

```text
patches/libseccomp/
  README.md
  series.ubuntu
  series.ubuntu.runtime-minimal
  series.ubuntu.test-minimal
  arch_Add_64-bit_LoongArch_support.patch
  doc_update_README_and_manpage_for_64-bit_LoongArch.patch
  syscalls_Update_the_syscall_table_for_Linux_v6.12-rc5.patch
  syscalls_update_to_Linux_v6.0.patch
  tests_Add_64-bit_LoongArch_support.patch
  tests_add_fstatfs_syscall_in_the_06-sim-actions.patch
  tests_Fix_wrong_syscall-error_in_test_29.patch
  tests_only_use_bogus_syscall_numbers_in_test_29.patch

patches/systemd/
  README.md
  0001-debian-enable-loong64-seccomp.patch
  0002-debian-enable-loong64-uefi.patch
  0003-loongarch64-efi-simd-flags-conditional.patch
  series.append

docs/work/seccomp-systemd.md        （本文件）
docs/work/seccomp-systemd-build.md  （T9 交叉构建记录）

reports/work/seccomp-libseccomp-static-apply.log
reports/work/seccomp-libseccomp-static-verify.log
reports/work/seccomp-libseccomp-build.log
reports/work/seccomp-libseccomp-build-attempt1.log
reports/work/seccomp-libseccomp-deb-info.txt
reports/work/seccomp-libseccomp-qemu-smoke.log
reports/work/seccomp-libseccomp-checkbuilddeps.log
```

额外下载/提取（不入 Git，按任务要求放在 `data/raw/work/libseccomp/`）：

- `libseccomp_2.5.5.orig.tar.gz`、`libseccomp_2.6.2.orig.tar.gz`、
  `libseccomp_2.6.2-2.debian.tar.xz`
- `apt_2.7.14build2.tar.xz`、`apt_2.8.4ubuntu0.1.tar.xz`
- `chrony_4.5.orig.tar.gz`、`chrony_4.5-1ubuntu4.2.debian.tar.xz`
- `systemd_255.4.orig.tar.gz`、`systemd_257.2.orig.tar.gz`
- `gperf-3.1.tar.gz`（仅本地构建 gperf，未安装到宿主）
- `systemd_PR31608.patch`（上游参考补丁；实际交付为条件化版本 `0003`）
- `linux-6.8-*.h/.c`（内核 syscall 表核对用）
- 解压目录：`extracted/`、`try-*`、`systemd-*`、`libseccomp-*`、`sysdpkg*/` 等
  （仅本任务验证用，不入 Git）
- T9 构建环境：`data/raw/work/libseccomp/t9-bin/`（无版本号交叉工具符号链接 +
  `dh_shlibdeps` 包装器）、`data/raw/work/libseccomp/t9-static/`（静态应用验证树）
- T9 构建产物（gitignored）：`data/processed/libseccomp-build/`（构建树 + loong64
  `.deb`/`.ddeb`/`.changes`/`.buildinfo`）

未修改：`docs/team/`、其他员工文档、宿主 `/etc`、Git 历史；未提交 commit。

---

## 8. 来源 URL 与访问日期

（访问日期均为 2026-12-26，Asia/Shanghai）

### Ubuntu

- Noble Sources 索引（libseccomp/apt/chrony/systemd 版本与架构列表）：
  `http://archive.ubuntu.com/ubuntu/dists/noble-updates/main/source/Sources.gz`、
  `http://archive.ubuntu.com/ubuntu/dists/noble/main/source/Sources.gz`
- libseccomp 源码包：
  `http://archive.ubuntu.com/ubuntu/pool/main/libs/libseccomp/`
  （`libseccomp_2.5.5.orig.tar.gz` SHA256
  `248a2c8a4d9b9858aa6baf52712c34afefcf9c9e94b76dce02c1c9aa25fb3375`）
- systemd 源码：
  `http://archive.ubuntu.com/ubuntu/pool/main/s/systemd/`
  （`systemd_255.4.orig.tar.gz` SHA256
  `96e75bd08c57ad401677456fb88ef54a9f05bb1695693013bc6ecce839640fd5`）
- apt 源码：
  `http://archive.ubuntu.com/ubuntu/pool/main/a/apt/`
  （`apt_2.8.4ubuntu0.1.tar.xz` SHA256
  `727dc3beaf35623cb49120843b2c0255bd23eeaa00d0481864b2e6e4f50c01e3`）
- chrony 源码：
  `http://archive.ubuntu.com/ubuntu/pool/main/c/chrony/`
  （`chrony_4.5.orig.tar.gz` SHA256
  `19fe1d9f4664d445a69a96c71e8fdb60bcd8df24c73d1386e02287f7366ad422`）

### Debian

- Debian libseccomp 2.5.5-2：
  `https://snapshot.debian.org/package/libseccomp/2.5.5-2/`
- Debian systemd 257.2-2：
  `https://snapshot.debian.org/package/systemd/257.2-2/`
- Debian sid Sources（apt 3.3.9、chrony 4.9-3、systemd 263-1、libseccomp 2.6.2-2）：
  `https://deb.debian.org/debian/dists/sid/main/source/Sources.xz`
- Debian bug #1051323（libseccomp loongarch64）：

  `https://bugs.debian.org/1051323`
- Debian chrony 4.9-3 / apt 3.3.9 / systemd 263-1 的 control 行：由 Debian sid
  `Sources.xz` 解析（2026-12-26）。

### 上游

- libseccomp：
  - 仓库：`https://github.com/seccomp/libseccomp`
  - 2.6.2 发布 tarball：`https://deb.debian.org/debian/pool/main/libs/libseccomp/libseccomp_2.6.2.orig.tar.gz`
  - 补丁 commit：见 `patches/libseccomp/README.md` 3.2 节
- systemd：
  - v255.4 源码：`https://github.com/systemd/systemd/tree/v255.4`
  - PR #31608：`https://github.com/systemd/systemd/pull/31608`
  - commit `c538e480f83b3ace9c888a5b5e8dd8157342bda7`
- Linux 6.8 LoongArch syscall 入口：
  `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/arch/loongarch/include/uapi/asm/unistd.h?h=v6.8`
- Linux 6.8 `asm-generic/unistd.h`（`__ARCH_WANT_NEW_STAT`）：
  `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/include/uapi/asm-generic/unistd.h?h=v6.8`
- Ubuntu Noble `linux 6.8.0-163.163` 的 `__ARCH_WANT_NEW_STAT` 回移植：
  `http://archive.ubuntu.com/ubuntu/pool/main/l/linux/linux_6.8.0-163.163.diff.gz`
  （本仓库 `data/raw/sources/ubuntu/linux_6.8.0-163.163.diff.gz`）

### 交叉工具链（宿主只读使用）

- Ubuntu Noble `gcc-13-loongarch64-linux-gnu` / `gcc-14-loongarch64-linux-gnu`：
  `https://packages.ubuntu.com/noble-updates/gcc-13-loongarch64-linux-gnu`
  （宿主实际安装版本见第 1 节）
- `qemu-user-static` / `qemu-loongarch64-static`：宿主已安装，用于工具冒烟。

---

## 9. 风险等级与后续建议

| 项 | 当前判断 | 建议 |
|---|---|---|
| libseccomp 回移植 | **中风险（已降低）**：补丁系列 x86 完整 `make check` 通过；T9 loong64 交叉构建 exit 0 并产出 .deb；未在 loong64 原生内核验证 | M1 先做，作为 systemd/chrony 的前置；原生安装/运行待 W3/真机 |
| systemd seccomp | **中风险**，代码支持已存在；依赖 libseccomp 表补丁 | 阶段一先启用，跑 systemd 自检/seccomp 回归 |
| systemd-boot/UEFI | **中高风险**，上游代码支持但缺打包 + 旧编译器条件化 + 固件验证 | 阶段二在 M2/M4 做；真机验证前不宣称可启动 |
| chrony | **高风险（若按当前 Build-Depends 排除 libseccomp-dev 构建，默认配置会启动失败）** | 尽快加 loong64 或临时移除 `-F 1`；不要把它当作“只是少硬化” |
| apt | **低风险**，sandbox 默认关闭 | M1 不改；M2 单独验证 |
| 同模式其他包（qemu/man-db/tor） | 未评估 | M2 基础包清单中复查 |

**下一步建议（给 lead）**：

1. 将 `patches/libseccomp/` 作为独立评审项，由 lead 决定是否先合入并安排 loong64 构建；
2. 在 M1 构建农场先用 libseccomp + systemd 阶段一（seccomp-only）验证，再决定 UEFI 阶段二；
3. 给 chrony 排一个明确决策：立即依赖补丁版 libseccomp（推荐），还是先加 `-F 1`
   workaround；
4. 把“同模式 libseccomp-dev 架构排除”（qemu/man-db/tor 等）加入 M2 基础包审计；
5. 确认项目 `linux-libc-dev` 是否基于含 `__ARCH_WANT_NEW_STAT` 的 kernel（Noble updates
   6.8.0-163+）；这决定 chrony/apt 用 `SCMP_SYS(fstat)`/`newfstatat` 能否生成真实规则。
   若内核组采用 6.8 源码，建议以 6.8.0-163.163 为基线或单独回移植该 hunk，并在内核
   配置/打包说明中记录。
6. 复核系统级 `gcc` 选择的 13/14 路线对 systemd-boot 的影响，并在目标硬件到位后
   安排 UEFI 真机验收。


---

## 10. T9 实际构建结果（loong64 交叉构建，2026-12-26）

> 详细记录见 [seccomp-systemd-build.md](seccomp-systemd-build.md)。本节只列结论与证据索引。

### 10.1 宿主工具就绪

toolchain-eng 的 T7 安装完成后（2026-12-26 14:31 UTC 检查）宿主具备：
`debhelper 13.14.1ubuntu5`、`quilt 0.67+really0.67-4`、`gperf 3.1-1build1`、
`dpkg-dev 1.22.6ubuntu6.7`，以及原有交叉工具链
`gcc-13-loongarch64-linux-gnu 13.3.0-6ubuntu2~24.04cross1`、
`gcc-14-loongarch64-linux-gnu 14.2.0-4ubuntu2~24.04cross1`、
`libc6-dev-loong64-cross 2.39-0ubuntu8.2cross1`、
`linux-libc-dev-loong64-cross 6.8.0-39.39cross1`、
`binutils-loongarch64-linux-gnu 2.42-4ubuntu2.12`、`qemu-loongarch64-static`。
未执行任何 apt 写操作（安装由 toolchain-eng 完成）。

### 10.2 静态验证（构建前）

- 在 `data/raw/work/libseccomp/t9-static/` 上，用 `series.ubuntu`（Ubuntu 原有 2 个 Python
  补丁 + 新增 8 个）执行 `dpkg-source --before-build .`：**exit 0**，10 个补丁按序应用。
- 应用后存在 `src/arch-loongarch64.c/.h`；`src/syscalls.csv` 首行为
  `#syscall (v6.12.0-rc5 2024-10-31),...,loongarch64,...`。
- 日志：`reports/work/seccomp-libseccomp-static-apply.log`、
  `reports/work/seccomp-libseccomp-static-verify.log`。

### 10.3 交叉构建结果

```bash
cd data/processed/libseccomp-build/libseccomp-2.5.5
export PATH="/data/dsh/ubuntu-loongarch64/data/raw/work/libseccomp/t9-bin:$PATH"
export DEB_BUILD_PROFILES=nopython DEB_BUILD_OPTIONS=nocheck
export CC=loongarch64-linux-gnu-gcc-13 CXX=loongarch64-linux-gnu-g++-13
dpkg-buildpackage -b -a loong64 -d -uc -us -j4
```

- **退出码：0**。日志：`reports/work/seccomp-libseccomp-build.log`（末尾 `EXIT_CODE=0`）。
- 产物（`data/processed/libseccomp-build/`，gitignored）：

| 文件 | 大小 | SHA256 |
|---|---:|---|
| `libseccomp2_2.5.5-1ubuntu3.1_loong64.deb` | 54,300 | `538f21fa8a77d141308fae62bcb1afa316068091cb617bfe6401a8d6b2b49a81` |
| `libseccomp-dev_2.5.5-1ubuntu3.1_loong64.deb` | 166,900 | `973699ecacc465ce8f0aebb9358f5b30d01dc2ec36ceb3a64a275cfbe5e6f02e` |
| `seccomp_2.5.5-1ubuntu3.1_loong64.deb` | 9,378 | `c8ae60c40656056e8acf954eab68bd67c96b277b3893ab1f0aaf9061fd96845e` |
| `libseccomp2-dbgsym_2.5.5-1ubuntu3.1_loong64.ddeb` | 93,968 | `243bc9a97ff9ad58c24b88aedc873b9bc2b44779de9d8544c704be6273ee4718` |
| `seccomp-dbgsym_2.5.5-1ubuntu3.1_loong64.ddeb` | 5,568 | `cbb4409f82f79d6f78b019c3ea5da4ebf4a03958a6f5c88282403c5a8fe3e6f5` |
| `libseccomp_2.5.5-1ubuntu3.1_loong64.changes` | 2,711 | `aa3ec6a4ed853984a9b30931657ba62cd2a79ec6ab4a852f835712fa2210901a` |
| `libseccomp_2.5.5-1ubuntu3.1_loong64.buildinfo` | 7,484 | `23dac17ee4c584c7791babdc20addb620d905059016b210eacc7f48f4781ad5b` |

- `.deb` 元数据（完整见 `reports/work/seccomp-libseccomp-deb-info.txt`）：
  - `libseccomp2`：`Architecture: loong64`、`Depends: libc6:loong64 (>= 2.39)`；
    `usr/lib/loongarch64-linux-gnu/libseccomp.so.2.5.5`（ELF 64-bit LSB shared object,
    LoongArch, stripped）+ `libseccomp.so.2` 符号链接。
  - `libseccomp-dev`：`Architecture: loong64`、`Depends: libseccomp2 (= 2.5.5-1ubuntu3.1)`；
    `usr/include/seccomp.h`、`seccomp-syscalls.h`、
    `usr/lib/loongarch64-linux-gnu/libseccomp.a`、`libseccomp.so` 符号链接、
    `pkgconfig/libseccomp.pc`、man3 页面。
  - `seccomp`：`Architecture: loong64`、
    `Depends: libc6:loong64 (>= 2.39), libseccomp2 (>= 2.2.1)`；
    `usr/bin/scmp_sys_resolver`（ELF 64-bit LSB executable, LoongArch, stripped）。
  - `python3-seccomp` 未构建（`nopython` profile；需目标 Python dev/cython3）。
  - 注意：交叉 `dpkg-shlibdeps` 输出的依赖带架构限定符 `libc6:loong64 (>= 2.39)`；
    原生构建通常为 `libc6 (>= 2.39)`；正式仓库重建时以原生产物为准。
- 构建环境 workaround（不改宿主、不改包源码；详见 build 文档 4.1）：
  1. `data/raw/work/libseccomp/t9-bin/` 中 `loongarch64-linux-gnu-gcc/g++/cpp` 符号链接
     指向 `-13` 版本（宿主无无版本号交叉命令）；
  2. `dh_shlibdeps` 包装器追加 `-l/usr/loongarch64-linux-gnu/lib`。
- 首次失败（`reports/work/seccomp-libseccomp-build-attempt1.log`）：`dh_shlibdeps` 找不到
  `libc.so.6`/`ld-linux-loongarch-lp64d.so.1`；这是交叉 libc 搜索路径问题，不是补丁/编译
  问题。追加 `-l` 后 `dpkg-shlibdeps` 解析为 `libc6:loong64 (>= 2.39)`。
- 构建中仅见非致命信息：libtool 的
  `configure: WARNING: using cross tools not prefixed with host triplet`（宿主 `file`
  工具提示）与 `gen_bpf.c:2077` 的 GCC 13 dangling-pointer 警告；`dh_missing` 无缺失文件。
- `DEB_BUILD_OPTIONS=nocheck`：本次交叉构建未跑测试；测试证据见 T3 的 x86 完整
  `make check`（8656 通过/0 失败/83 跳过）与本次 qemu 冒烟。

### 10.4 qemu-user 冒烟（从实际 .deb 解包）

日志：`reports/work/seccomp-libseccomp-qemu-smoke.log`。

- `scmp_sys_resolver -a loongarch64`：`fstat=80`、`newfstatat=79`、`openat=56`、
  `read=63`、`write=64`、`clone3=435`、`statx=291`；无 `-a`（native under qemu）`fstat=80`。
- 用 `libseccomp-dev` 的头文件 + 静态 `libseccomp.a` 编译的最小程序在 qemu 下：
  `arch_remove=0 arch_add=0`、`resolve fstat=80 newfstatat=79`、
  `rule_add fstat=0 rule_add newfstatat=0`，PFC 显示 `fstat (80)`、`newfstatat (79)`。
- 这证明 T9 产出的 loong64 .deb 中 6.12 表补丁生效，fstat/newfstatat 为真实号 80/79。

### 10.5 T9 后仍待验证

- loong64 原生内核/rootfs 中安装这些 .deb、运行 `make check`、真实 `seccomp_load()`；
- `python3-seccomp`（需目标 Python dev/cython3）；valgrind 测试；
- systemd 阶段一/二、chrony、apt 的 loong64 构建（依赖补丁版 `libseccomp-dev` 进入本地
  仓库；ADR 0003 已定顺序）；
- 交叉构建使用 `-d` 跳过 Build-Depends 检查；正式仓库构建需补 `dpkg-checkbuilddeps`
  审计并记录宿主工具。本次审计（`reports/work/seccomp-libseccomp-checkbuilddeps.log`）在
  `nopython`/`nocheck` 下只报告 `Unmet build dependencies: linux-libc-dev`；宿主有
  `linux-libc-dev:amd64` 与 `linux-libc-dev-loong64-cross`，交叉编译器使用后者；
  严格满足目标架构依赖需在 W3 构建 chroot 中安装目标 `linux-libc-dev`。
- `linux-libc-dev` 需含 `__ARCH_WANT_NEW_STAT`（6.8.0-163+ 或等效回移植）供 chrony/apt
  的 `SCMP_SYS()` 使用（T3 已记录；交叉头文件 6.8.0-39 不含）。
