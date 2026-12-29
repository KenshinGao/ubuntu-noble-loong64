# T22 W3/M1-vm dpkg 安装测试方案与冒烟记录

> 更新时间：2026-12-27
> 负责人：`qa-dpkg`
> 状态：**本地 x86 QEMU 9.1 TCG 冒烟通过；龙芯主机专用 VM（`ACCEL=tcg`）正式通过**
> （38/38 包，5 层 rc=0，逐层及最终 `dpkg --audit` clean，`M1_VM_TCG_DPKG_OK`）。
> 龙芯主机 KVM 因宿主 5.10 KVM 缺 QEMU 9.1 所需 CPUCFG2 device-attribute 接口不可用，
> M1-vm 按 ADR 0005 使用 TCG；KVM 作为后续优化项。
> 本测试不是 M1-baremetal 验收；龙芯主机专用 VM 的正式结果见第 7 节。

## 1. 目标与范围

目标：为 M1-vm 提供一个专用、可启动的 **dpkg 安装测试 initramfs**，在目标
`loong64` 用户态中把 W3/W2 基础包按依赖层次安装到空的 dpkg 数据库，验证：

- `dpkg -i` 的分层顺序能够完成 `unpack/configure`；
- maintainer scripts 能在 W3 runtime rootfs 中运行；
- 每层和最终的 `dpkg --audit` 为空；
- 安装后关键基础命令可执行；
- 失败/偏差被明确记录，而不是用 `--force-depends`/`--force-architecture` 掩盖。

本次范围：

- 包：38 个最小运行时基础包（37 个 `loong64` + 1 个 `all`），分层见第 3 节；
- 环境：W3 runtime rootfs（`data/processed/rootfs-w3-boot`）+ 目标 `loong64` 用户态；
- 本地产物：QEMU 9.1.0 / TCG 下的一次完整冒烟；
- 正式运行：龙芯 openEuler 主机专用 VM（`ACCEL=tcg`，2026-12-27）已通过；
  宿主 KVM 不可用，按 ADR 0005 使用 TCG（见第 7 节）。

本次**不在**范围：

- `apt`/`apt-get` 安装测试（`apt` 尚未构建，见 T16）；后续另做 apt 阶段；
- systemd 作为 init、真正的系统启动/登录；
- 安装器、ISO、M1-baremetal、真机验收；
- 在 x86 宿主上用 `dpkg --root` 代替目标执行（本机只构建与本地 QEMU 冒烟）；
- 在宿主系统安装任何目标 `.deb`；
- `e2fsprogs`、`util-linux` 等已构建但不在本次最小基础集合中的包；
- `-dev`、`-doc`、`-dbg`、静态库包。

### 1.1 最小包集合的定义

以 `reports/work/w3-dpkg-root-prelim.log` 中的 W3 runtime 基础库为起点，补齐
dpkg 及基础命令闭环：`libc6`、W3 runtime libs、`mawk`/`tar`/`debianutils`/
`dpkg`/`base-passwd`/`base-files`/`dash`/`bash`/`coreutils`，以及常用基础命令
`grep`/`gzip`/`sed`/`diffutils`/`findutils`/`hostname`/`ncurses`/`xz-utils`/
`bzip2`/`libcap2-bin`/`acl`/`attr`。精确版本、`.deb` 路径、Depends/Pre-Depends
和依赖理由在 `manifests/w3-dpkg-install-manifest.csv`。

未纳入的已存在运行时库/工具（并非删除失败包，而是边界说明）：

- `e2fsprogs`、`util-linux` 等：W3 已构建，但不属于本次最小 dpkg 安装闭环；
- `zlib1g`、`libgmp10`、`libssl3t64`、`libisl23`/`libmpfr6`/`libmpc3` 等：
  仍在 rootfs 中作为 `dpkg-deb -x` 预置文件存在，但**未纳入本次 dpkg 管理
  的包集合**。对 manifest 所选包的 ELF 做 NEEDED 扫描，未发现这些包依赖它们
  （见 `reports/work/w3-dpkg-needed-scan.log`）。apt/systemd 阶段需要重新评估；
- `-dev`、`-doc`、`-dbg`、静态库包：按任务要求不选。

## 2. 输入事实与已知偏差

以下是本次测试必须携带到结论里的偏差，不能把结果解释成“完整可安装系统”。

1. **rootfs 是 `dpkg-deb -x` 组装的，不是安装器产物**。
   `data/processed/rootfs-w3-boot` 约 71 MiB、2008 个路径，`/var/lib/dpkg/status`
   为 0 字节；maintainer scripts 在本次测试之前从未运行。
   因此已有文件/配置与包内 conffile 可能不一致（见第 5 节），且安装是覆盖
   预置文件而不是在干净系统上首次安装。
2. **`libc6` 的 W2 产物依赖字段为空**。`dpkg-deb -f` 查到该 `libc6_2.39`
   产物的 `Depends` 和 `Pre-Depends` 都为空；上游期望的 shlibs/libgcc 依赖
   在 bootstrap 构建中缺失。本次不能声称验证了 `libc6` 的依赖声明。
3. **目标 `libgcc-s1`、`libstdc++6` 未作为 dpkg 管理的目标包构建**。
   rootfs 中的 `libgcc_s.so.1`、`libstdc++.so.6` 来自
   `data/raw/w3/runtime-cross/*.deb`，在 `/etc/w3-bootstrap-inputs.txt` 中登记；
   它们不是本次 dpkg 安装的包。
4. **`/usr/bin/which` 初始缺失**。rootfs 只有 `/usr/bin/which.debianutils`；
   `debianutils` 的 postinst 才会通过 alternatives 建立 `/usr/bin/which`。
   因此 L1 的 `libc6.postinst` 打印一次非致命
   `which: not found`。L2 安装 `debianutils` 后 `which` 正常，最终检查通过。
5. **`/usr/share/debconf` 不存在**。`libc6`/`base-passwd` 的 debconf 分支不会
   加载；`DEBIAN_FRONTEND=noninteractive` 仍然设置。
6. **W3 rootfs 使用符号链接式 merged-/usr**（`/bin -> usr/bin` 等）。
   `dpkg.postinst` 打印：
   `This system uses merged-usr-via-aliased-dirs, going behind dpkg's back...`。
   本次非致命，但对真实安装系统是需要注意的 dpkg 假设风险。
7. **systemd 相关辅助命令缺失**。`dpkg.postinst`/`base-files.postinst` 中的
   `deb-systemd-helper` 打印 `not found`；脚本均用 `|| true`/条件保护，
   本次不影响安装结果。
8. **包完整性偏差**：`update-alternatives` 报
   `/usr/share/man/man7/bash-builtins.7.gz` 不存在（`bash-builtins` 未构建），
   以及 tar 的 `rmt` manpage 关联警告；均非致命（bash postinst 对 alternatives
   使用 `|| true`）。
9. **`rootfs` 中仍有不少未由本次 dpkg 管理的预置文件**（GCC runtime 库、
   cross runtime、zlib/openssl 等）。`dpkg -l` 只反映第 3 节的 38 个包。
   对所选包 ELF 的 NEEDED 扫描结果为 0 个未覆盖 soname，但这不是“整机依赖
   完整”的证明。

## 3. 包分层清单

共 **5 层、38 个包**（37 个 `loong64` + 1 个 `all`）。每层用一次
`dpkg -i` 调用；层的划分依据 `dpkg-deb -f` 的 `Depends`/`Pre-Depends` 审计：
任何包的 `Pre-Depends` provider 必须已经在前一层 `configure` 完成，不能与
provider 放在同一批。精确到包的理由、字段和 `.deb` 路径见
`manifests/w3-dpkg-install-manifest.csv`；自动审计见
`reports/work/w3-dpkg-dependency-audit.log`。

| 层 | 包数 | 包 | 层的前置条件 |
|---|---|---|---|
| L1 | 1 | `libc6` | 该产物 `Depends`/`Pre-Depends` 为空；单独先 configure，避免任何同批 pre-depends 问题 |
| L2 | 18 | `libc-bin` `libcrypt1` `libzstd1` `liblzma5` `libbz2-1.0` `libmd0` `libpcre2-8-0` `libselinux1` `libsepol2` `libcap2` `libacl1` `libattr1` `libtinfo6` `libncursesw6` `libncurses6` `mawk` `tar` `debianutils` | `libc6` 已配置；本层包的 `Pre-Depends` 只有 `libc6`（`tar`/`debianutils`）或为空；`mawk` 提供 `awk`，`debianutils` 提供 `which`/`update-shells` |
| L3 | 5 | `dpkg` `base-passwd` `base-files` `ncurses-base` `ncurses-bin` | `dpkg` 的 `Pre-Depends` 库（`libbz2-1.0`/`liblzma5`/`libmd0`/`libselinux1`/`libzstd1`/`libc6`）均已在 L1/L2 配置；`base-files` 的 `Pre-Depends: awk` 由 L2 `mawk` 满足、`Depends: libcrypt1` 由 L2 满足；`ncurses-bin` 的 `Pre-Depends` 为 `libc6`、`libtinfo6` |
| L4 | 3 | `dash` `bash` `coreutils` | 它们的 `Pre-Depends`（`libc6`、`libtinfo6`、`libacl1`、`libattr1`、`libcap2`、`libselinux1`）在 L1/L2 已配置；`Depends`（`debianutils`/`dpkg`/`base-files`）在 L2/L3 已配置 |
| L5 | 11 | `grep` `gzip` `sed` `diffutils` `findutils` `hostname` `xz-utils` `bzip2` `libcap2-bin` `acl` `attr` | `Pre-Depends` 为 `libc6`（L1）；`Depends` 的运行时库在 L2、`dpkg` 在 L3 或为同层已存在的库；无需要等待同层 configure 的 pre-depends |

审计结论（`reports/work/w3-dpkg-dependency-audit.log`）：

- `missing_dependency_alternatives: 0`；
- `version_constraint_failures: 0`；
- `layer_order_violations: 0`（按 Pre-Depends 必须早于当前层、Depends 必须
  同层或更早层的规则检查）；
- `conflicts_or_breaks_hit: 0`（对所选集合）；
- `awk` 虚拟依赖由 `mawk` 提供。

另外，对 manifest 全部的 `dpkg-deb -c` 文件列表与 494 个 ELF 做 NEEDED
覆盖扫描，所选包文件所需的全部 soname 都由所选包文件提供
（`reports/work/w3-dpkg-needed-scan.log`，0 个未覆盖）。

## 4. guest 测试脚本

文件：`scripts/test/m1-vm-dpkg-test.sh`（由 initramfs 的 `/init` 以
`/bin/sh /m1-vm-dpkg-test.sh` 执行）。

环境固定：

```text
PATH=/usr/sbin:/usr/bin:/sbin:/bin
DEBIAN_FRONTEND=noninteractive
HOME=/root
LC_ALL=C
PAGER=cat
```

行为：

1. 脚本开头 `exec </dev/null`；`layers.tsv` 通过独立 fd 3 读取；
   `dpkg -i`、`dpkg --audit`、等所有子进程的 stdin 都是 `/dev/null`。
   **`/m1-debs/layers.tsv` 不会被 dpkg 或 maintainer script 消费。**
2. 打印 `M1_DPKG_START`、`dpkg --print-architecture`（得到 `loong64`）、
   初始 `dpkg -l` 计数（0）和状态文件字节数（0）。
3. 按 `/m1-debs/layers.tsv` 逐层执行：
   `/usr/bin/dpkg --force-confdef --force-confold -i <本层全部 .deb> </dev/null`
   - 这是 conffile 策略，**不是** `--force-depends` 或 `--force-architecture`；
   - 原因：rootfs 由 `dpkg-deb -x` 预置，`/etc/ld.so.conf` 已被 W3 组装脚本
     追加内容，与 `libc-bin` 包内 conffile 不同，dpkg 会提示
     `Configuration file '/etc/ld.so.conf' ...`。为保持非交互并保留预置配置
     使用 `--force-confdef --force-confold`；日志记录
     `M1_DPKG_CONFFILE_POLICY=...`。
4. 每层记录：`M1_DPKG_LAYER_START`（含 count）、包路径、dpkg 输出边界
   `M1_DPKG_LAYER_DPKG_OUTPUT_BEGIN/END`、`M1_DPKG_LAYER_RC`、install 后已安装
   计数、以及该层之后 `dpkg --audit` 的输出/是否 clean。
5. L1–L5 后做 20 项关键命令检查（`sh`、`ls`、`dpkg --version`、
   `dpkg --print-architecture`、`awk_exists`、`awk`/`mawk` 提供的 awk、`dash`、
   `bash`、`tar`、`grep`、`gzip`、`sed`、`diff`、`find`、`hostname`、
   `which_exists`、`which`、`ldconfig`、`id`、`xz`），再执行最终 `dpkg --audit`
   并比较预期包数（38）与实际已安装数。
6. 打印 `M1_DPKG_DONE`、`M1_DPKG_FAILURES=<n>`；`n=0` 时打印 `M1_DPKG_OK`
   并以 0 退出，否则打印 `M1_DPKG_NOT_OK` 并以 1 退出。

失败计数定义：`dpkg -i` 任一层 rc 非 0、关键命令检查失败、最终 `dpkg --audit`
输出非空或 rc 非 0、已安装计数与 manifest 行数不一致。中间层 audit 的输出也会
记录，但仅最终 audit 的输出/rc 计入失败数。

## 5. initramfs 构建

脚本：`scripts/test/build-m1-vm-dpkg-initramfs.sh`。

安全措施：

- 源 rootfs 只读使用；构建前强制要求源 rootfs 的
  `/var/lib/dpkg/status` 为空，且 `/usr/bin/dpkg`、`/bin/sh` 存在；
- 复制到 `data/processed/m1-vm-dpkg-rootfs.XXXXXX` 临时目录；
- 删除构建目录前校验路径前缀必须是 `$REPO/data/processed/m1-vm-dpkg-rootfs.*`；
- 构建日志与自建内容清单写入 `reports/work/`；不修改源 rootfs；
- 构建后校验归档中存在 `init`、`m1-vm-dpkg-test.sh`、
  `m1-debs/layers.tsv`、全部 38 个 `.deb`，并核对归档内 `/init` 与编译产物
  的 SHA256 一致。

放入 initramfs 根的自建内容：

- `/init`：静态 ELF（LoongArch），由 `scripts/test/m1-vm-dpkg-init.c` 交叉编译；
- `/m1-vm-dpkg-test.sh`：guest 测试脚本；
- `/m1-debs/*.deb`：manifest 选中的 38 个 `.deb`；
- `/m1-debs/layers.tsv`：由 manifest 生成的 `layer<TAB>package<TAB>路径` 三列文件。

init 行为：挂载 `proc`、`sysfs`、`devtmpfs`、`devpts`，打印
`M1_DPKG_VM_INIT_START`，执行 `system("/bin/sh /m1-vm-dpkg-test.sh")`，打印
`M1_DPKG_VM_INIT_TEST_EXIT=<exit code>` 和 `M1_DPKG_VM_INIT_DONE`，`sync()`，
`reboot(RB_POWER_OFF)`，之后 `pause()` 等待（无 ACPI 关闭时内核会打印
`System halted instead`）。

最终产物：

| 项目 | 值 |
|---|---|
| initramfs | `data/processed/m1-vm-dpkg-initramfs.cpio.gz` |
| 字节数 / 大小 | 42,317,228 bytes（约 40.4 MiB；`ls -lh` 显示 41M） |
| SHA256 | `0ca1b1204d4c3dfe711807c9b04bebbf606c4c5eb47a87f90315f1378a5dfc66` |
| 内容条目数 | 2,049 |
| 静态 `/init` | `data/processed/w3-build/m1-vm-dpkg-init`，606,040 bytes，SHA256 `21856e8c73b83b0d9784ffe518c051477bb529d8aef4cf6dcd550484de4649be`（构建与归档内一致） |
| 自建文件 | 41 个（init + 测试脚本 + layers.tsv + 38 个 `.deb`），合计 15,333,934 bytes；清单见 `reports/work/m1-vm-dpkg-initramfs-files.txt` |
| `/m1-vm-dpkg-test.sh` | 5,908 bytes，SHA256 `cc6d8e4c98e13cea778eee113ea9d0e24eecdff54dd6dea2adc8b87b5d7f1c2c` |
| `/m1-debs/layers.tsv` | 2,196 bytes，SHA256 `4037d9f143962bda2760b93520ba1d5c7b087441e1b063ee76a88d58b8c2cc84` |

源 rootfs 未被修改：构建/冒烟后
`data/processed/rootfs-w3-boot/var/lib/dpkg/status` 仍为 0 字节，
其 `/init` 的 SHA256 仍为
`7ea5ad6390cc9cf6b85c736a00b32afb74608a7ec2d1305756fd067f89c4704a`，
条目数仍为 2008，且没有遗留 `m1-vm-dpkg-rootfs.*` 临时目录。

复现：

```bash
./scripts/test/build-m1-vm-dpkg-initramfs.sh
./scripts/test/m1-vm-dpkg-local-smoke.sh
```

构建日志：`reports/work/m1-vm-dpkg-initramfs.log`。

## 6. 本地 QEMU 9.1 TCG 冒烟（x86 构建机，非验收）

工具与输入：

- QEMU：`data/processed/qemu-9.1-install/bin/qemu-system-loongarch64`
  （`QEMU emulator version 9.1.0`，TCG）；
- 内核：`data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux`，
  SHA256 `60232e5fea9c0bfc770d0cdbe78a5ea4f82592a9bf467dc5649e1c6d5a2290ee`；
- initramfs：上表文件，SHA256 与冒烟日志头部一致；
- 参数：`-machine virt -accel tcg -cpu la464 -m 1024 -smp 1 -kernel ... -initrd ... -append "console=ttyS0 rdinit=/init panic=-1" -nographic -no-reboot`；
- 超时：300 s；内存 1024 MB（x86 构建机约 7 GB、可能有并行构建；未同时跑其他重负载）；
- 脚本：`scripts/test/m1-vm-dpkg-local-smoke.sh`；日志：
  `reports/work/m1-vm-dpkg-local-smoke.log`。

### 6.1 最终结果（2026-12-27）

- 运行：开始 `2026-12-27T15:24:19+08:00`，结束 `15:24:42+08:00`，墙钟 23 s；
  guest 内核时间戳在 reboot 时约为 21.27 s。检测到 `M1_DPKG_DONE` 及
  `/init` 的完成标记后由脚本终止 QEMU（无 ACPI poweroff）；
  `qemu_terminated_after_marker=yes`、`qemu_rc=0`。
- 日志摘要（`reports/work/m1-vm-dpkg-local-smoke.log`）：

  | 标记/检查 | 结果 |
  |---|---|
  | `M1_DPKG_VM_INIT_START` | 出现 |
  | `M1_DPKG_START` | 出现 |
  | `M1_DPKG_PRINT_ARCHITECTURE` | `loong64`（rc=0） |
  | `M1_DPKG_INITIAL_DPKG_L_COUNT` | 0 |
  | `M1_DPKG_INITIAL_STATUS_BYTES` | 0 |
  | 每层 rc（L1–L5） | 0, 0, 0, 0, 0 |
  | 每层后 `dpkg --audit` | 5 层全部 clean |
  | 已安装包数进展 | 1 → 19 → 24 → 27 → 38 |
  | 最终 `dpkg --audit` | clean（rc=0） |
  | 预期/最终已安装计数 | 38 / 38 |
  | 关键命令检查 | 20/20 OK（含 `sh`、`ls`、`dpkg`、`awk`、`which`、`ldconfig` 等） |
  | `M1_DPKG_FAILURES` | 0 |
  | `M1_DPKG_OK` | 出现 |
  | `M1_DPKG_DONE` | 出现 |
  | `M1_DPKG_VM_INIT_TEST_EXIT` | 0 |
  | `M1_DPKG_VM_INIT_DONE` | 出现 |
  | 本地脚本结果 | `M1_VM_DPKG_LOCAL_SMOKE_OK`（退出码 0） |

- 最终 `dpkg -l` 中 `ii` 行数为 38。
- 日志共 733 行、45,657 字节。

### 6.2 非致命告警（在日志中出现，未导致失败）

- `/var/lib/dpkg/info/libc6:loong64.postinst: 1: which: not found`（L1；L2
  `debianutils` 配置后 `which` 存在，最终 `which` 检查通过）。
- `dpkg` 的 merged-usr 警告（见第 2 节第 6 条）。
- `deb-systemd-helper: not found`（`dpkg`/`base-files` postinst；systemd 未构建；
  非致命）。
- `update-alternatives: error: alternative path
  /usr/share/man/man7/bash-builtins.7.gz doesn't exist`（`bash` postinst 使用
  `|| true`；`bash-builtins` 未构建）。
- `update-alternatives: warning: skip creation of /usr/share/man/man8/rmt.8.gz
  ...`（tar 包 manpage alternatives 的 slave 不完整）。
- 没有 pager 报错（使用 `PAGER=cat` 与 `dpkg --no-pager -l`）。
- 没有 `--force-depends`/`--force-architecture`；唯一 force 选项是上述有记录的
  conffile 策略。

### 6.3 第一次冒烟失败记录（已修复，证据保留）

在最终通过之前，15:09 左右的一次冒烟失败日志保存在
`reports/work/w3-dpkg-local-smoke-preflight.log`（不是最终结果）。其日志显示
`M1_DPKG_FAILURES=7`，只处理了 3 个包，随后 `awk`/`which` 检查失败。根因是
测试工具链自身问题，且与 rootfs 预置 conffile 有关：

1. `run_layer` 使用了全局变量 `layer`，覆盖了 while-read 的循环变量，导致
   分层状态错乱；
2. `dpkg -i` 的 maintainer scripts 继承了 `layers.tsv` 的 stdin，`libc-bin`
   的 `/etc/ld.so.conf` conffile 提示从 stdin 读取并消耗了剩余输入，导致
   `layers.tsv` 被消费，只处理了 3 个包；
3. `dpkg -l` 在串口 tty 上尝试调用不存在的 `pager`，产生
   `sh: 1: pager: not found`。

修复：使用独立 fd 3 读取 `layers.tsv`、全局 `/dev/null` stdin、dpkg
`</dev/null`、`--force-confdef --force-confold`（仅 conffile 策略）、
`PAGER=cat` 与 `--no-pager`；同时把本地/远端标记检测改为容忍串口 tty 的
CR（`\r`）行尾。修复后重新构建 initramfs 并完成上述最终冒烟。该预检失败日志
仅保存历史证据，不应被解释为最终包测试失败。

## 7. M1-vm 龙芯主机专用 VM 运行方式与正式结果（TCG 通过；KVM 不可用）

脚本：`scripts/test/m1-vm-kvm-dpkg.sh`（文件名沿用 `kvm`，`ACCEL` 可覆盖为
`tcg`）。脚本使用 `scripts/test/loongson-ssh.sh`，只写远端 `/home/m1-vm`，
不修改宿主根系统。

### 7.1 KVM 加速不可用与 TCG 选择

- 龙芯 openEuler 宿主内核为 `5.10.0-60.116.0.143.oe2203.loongarch64`。
  `/dev/kvm` 存在，但宿主 5.10 KVM 不支持 QEMU 9.1 所需的 CPUCFG2
  device-attribute 接口：`-accel kvm` 在 `la464`/`la132`/`max` 下均报
  `Failed to put registers after init: No such device or address`；QEMU trace
  定位到 `KVM_HAS_DEVICE_ATTR(KVM_LOONGARCH_VCPU_CPUCFG, attr=2)` 返回
  `ENXIO`。证据见 `reports/work/m1-vm-kvm-w3.log`、
  `reports/work/m1-vm-kvm-w3-{la132,max,host}.log`，现有总结见
  `docs/work/m1-vm.md` 第 5 节与 `docs/decisions/0005-openeuler-server-and-m1-acceptance.md`
  （ADR 0005）。未修改宿主内核或宿主根系统。
- ADR 0005 允许 M1-vm 使用 KVM 或 TCG；本轮 M1-vm 按 TCG 完成，KVM 加速作为
  后续优化项（KVM 与宿主内核/QEMU 版本匹配问题，不改宿主内核）。
- W3 启动的 TCG 成功证据：`reports/work/m1-vm-tcg-w3.log`
  （`M1_VM_TCG_W3_OK`）；本 dpkg 测试是同一 TCG 路径下的正式运行。

### 7.2 本轮命令与实际结果

`lead` 在 x86 工作区使用已上传的 initramfs 执行（实际成功路径）：

```bash
ACCEL=tcg TIMEOUT=300 LOG=$PWD/reports/work/m1-vm-tcg-dpkg.log \
  scripts/test/m1-vm-kvm-dpkg.sh
```

上传（已经完成；供复现）与远端默认路径：

```bash
scripts/test/loongson-scp.sh \
  data/processed/m1-vm-dpkg-initramfs.cpio.gz \
  root@192.0.2.133:/home/m1-vm/artifacts/m1-vm-dpkg-initramfs.cpio.gz
```

- QEMU：`/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64`
- 内核：`/home/m1-vm/artifacts/vmlinux`
- initramfs：`/home/m1-vm/artifacts/m1-vm-dpkg-initramfs.cpio.gz`
- 远端日志默认路径：`/home/m1-vm/logs/m1-vm-kvm-dpkg.log`
- 本地回传日志（本轮）：`reports/work/m1-vm-tcg-dpkg.log`

远端 QEMU 参数等价于：

```text
-machine virt -accel tcg -cpu la464 -m 1G -smp 1
-kernel /home/m1-vm/artifacts/vmlinux
-initrd /home/m1-vm/artifacts/m1-vm-dpkg-initramfs.cpio.gz
-append "console=ttyS0 rdinit=/init panic=-1" -nographic -no-reboot
```

实际日志 `reports/work/m1-vm-tcg-dpkg.log`（728 行 / 45,669 字节）头部信息：

| 项 | 值 |
|---|---|
| `date_utc` | `2026-12-27T07:18:02Z`（北京时间 15:18） |
| `host_kernel` | `5.10.0-60.116.0.143.oe2203.loongarch64` |
| `host_arch` | `loongarch64` |
| QEMU | 9.1.0 |
| `qemu_sha256` | `6a6217f8a370aa62033d5b3fe914f2d79a83788658f1e6171d6118e5fd0da7dc` |
| `kernel_sha256` | `60232e5fea9c0bfc770d0cdbe78a5ea4f82592a9bf467dc5649e1c6d5a2290ee` |
| `initrd_sha256` | `0ca1b1204d4c3dfe711807c9b04bebbf606c4c5eb47a87f90315f1378a5dfc66` |
| `kvm_device` | `/dev/kvm` 存在；本轮未使用 KVM |
| `cpu` / `accel` / `mem` / `smp` / `timeout` | `la464` / `tcg` / `1G` / `1` / `300s` |

结果：

- 5 层全部 `M1_DPKG_LAYER_RC ... rc=0` 且 `M1_DPKG_LAYER_OK`；逐层
  `M1_DPKG_AUDIT_CLEAN`；已安装数 1 → 19 → 24 → 27 → 38；
- `M1_DPKG_EXPECTED_PACKAGES=38`、`M1_DPKG_FINAL_INSTALLED_COUNT=38`、
  `M1_DPKG_FINAL_AUDIT_RC=0`、`M1_DPKG_FINAL_AUDIT_CLEAN`；
- 20/20 关键命令检查 OK，0 个失败检查；非致命告警与本文件第 6.2 节相同
  （`which: not found`、`deb-systemd-helper: not found`、merged-usr 警告、
  `bash-builtins` manpage、tar `rmt` manpage）；
- `M1_DPKG_FAILURES=0`、`M1_DPKG_OK`、`M1_DPKG_VM_INIT_TEST_EXIT=0`、
  `M1_DPKG_VM_INIT_DONE`；
- 摘要标记 `M1_DPKG_START_FOUND=yes`、`M1_DPKG_DONE_FOUND=yes`、
  `M1_DPKG_OK_FOUND=yes`、`M1_DPKG_VM_INIT_START_FOUND=yes`、
  `M1_DPKG_VM_INIT_DONE_FOUND=yes`；`qemu_terminated_after_marker=yes`；
- 本地包装脚本记录 `ssh_rc=0`、`M1_VM_TCG_DPKG_OK`；
- 远端 `initrd_sha256` 与本地镜像一致
  （`0ca1b120...`）；guest 内核在 reboot 时约 46.91 s（本地 TCG 为 21.27 s，
  宿主为 1G/1 vCPU 的 TCG）。

**本轮结论：龙芯主机专用 VM（`ACCEL=tcg`）的 dpkg 安装测试正式通过：38/38 包，
5 层 rc=0，逐层及最终 `dpkg --audit` clean，失败数 0；`M1_VM_TCG_DPKG_OK`。
KVM 加速因宿主 5.10 KVM 缺 CPUCFG2 接口不可用，按 ADR 0005 以 TCG 验收；
KVM 为后续优化项，不影响本轮 M1-vm 的 TCG 结果。** 该结果仍是 VM 验证，不是
M1-baremetal 验收。

## 8. 验收标准

### 8.1 本地 TCG 冒烟（本次已完成）

- initramfs 可被 QEMU 9.1 TCG 启动并执行 `/init`；
- 打印 `M1_DPKG_START`、`arch=loong64`、初始已安装数 0；
- 5 层 `dpkg -i` 均 rc=0，每层后 `dpkg --audit` clean；
- 38/38 包最终为已安装状态（`dpkg -l` 的 `ii` 计数一致）；
- 关键命令检查全部通过；
- 出现 `M1_DPKG_DONE`、`M1_DPKG_FAILURES=0`、`M1_DPKG_OK`、`M1_DPKG_VM_INIT_DONE`；
- 日志明确记录 conffile 策略，不使用 `--force-depends`/`--force-architecture`。

以上均已满足（见第 6 节与 `reports/work/m1-vm-dpkg-local-smoke.log`）。

### 8.2 M1-vm 龙芯主机专用 VM 正式验证（2026-12-27，TCG 通过）

- 由于宿主 5.10 KVM 不可用（缺 CPUCFG2 接口，见第 7.1 节），本轮使用
  `-accel tcg`、`-cpu la464`、`-m 1G`；ADR 0005 允许 M1-vm 使用 KVM 或 TCG；
- 使用同一 SHA256 `0ca1b1204d4c3dfe711807c9b04bebbf606c4c5eb47a87f90315f1378a5dfc66`
  的 initramfs；远端 initrd SHA256 与本地一致（日志 `initrd_sha256=` 与
  `local_initramfs_sha256=`）；
- 日志 `reports/work/m1-vm-tcg-dpkg.log` 显示：5 层 rc=0、每层 audit clean、
  38/38 安装、`M1_DPKG_FAILURES=0`、`M1_DPKG_OK`、`M1_DPKG_VM_INIT_DONE`、
  `M1_VM_TCG_DPKG_OK`，20/20 关键命令检查通过；
- 结论：M1-vm 的 dpkg 安装测试（TCG 路径）正式通过，T22/T15 的关闭由 `lead`
  决定。KVM 加速未验证（宿主限制），作为后续优化项；KVM 可用时应用同一
  initramfs 以 `ACCEL=kvm` 重跑并留存日志。

这仍不是 M1-baremetal 验收；apt、systemd、安装器等仍未完成。

## 9. 遗留问题与下一步建议

1. **KVM 加速仍不可用**：宿主 5.10 KVM 缺 QEMU 9.1 所需 CPUCFG2
   device-attribute 接口；本轮 M1-vm 按 ADR 0005 用 TCG 正式通过。KVM 是后续
   优化项（需宿主内核/QEMU 版本匹配，不改宿主内核）；KVM 可用后再用同一
   initramfs 以 `ACCEL=kvm` 重跑并保留日志。
2. **`libc6` 依赖字段和 `libgcc-s1`**：W2 `libc6` 的 `Depends`/`Pre-Depends`
   为空，是 bootstrap 偏差；需在后续重建中用完整 shlibs/libgcc 依赖修正。
   同时需要原生构建 `libgcc-s1`/`libstdc++6`（或明确继续作为 bootstrap
   输入登记）。在修好之前，结果不能当作“完整依赖闭包已验证”。
3. **apt 阶段**：`apt` 尚未构建；后续应另做 apt 源/本地仓库与
   `apt-get install` 测试，所需目标库（包括 `libssl3t64`、`libgmp10`、
   `zlib1g`、systemd 依赖等）届时重新评估并纳入。当前测试没有验证 apt 的
   依赖解析/下载/签名路径。
4. **rootfs 组装方式**：当前 rootfs 是 `dpkg-deb -x` 预置，conffile 与
   dpkg 数据库不一致；本次用 conffile 策略绕过交互。真实镜像应通过
   `debootstrap`/安装器或受支持的 merged-/usr 方式生成，避免
   `merged-usr-via-aliased-dirs` 警告与潜在文件覆盖风险。
5. **systemd/脚本完整性**：`deb-systemd-helper` 缺失、`bash-builtins`
   manpage 缺失、tar `rmt` 警告等应在 systemd/完整包构建后消除或明确接受。
6. **未纳入的包**：`e2fsprogs`、`util-linux` 等已构建但未在本次集合；
   请勿把它们描述为“已通过 dpkg 安装测试”。`-dev/-doc/-dbg` 本就不在范围。
7. **持久化**：本次测试的 rootfs 在 initramfs/RAM 中，安装结果不持久；
   如果要验证重启后状态或 apt 安装持久化，需要后续的 VM 磁盘镜像方案。
8. 建议 `lead` 根据本轮 TCG 正式结果更新 T22/T15 状态；本次只提交本任务
   范围内的脚本、manifest、文档与报告，不修改 backlog/handoff/README。

## 10. 产物与证据索引

脚本：

- `scripts/test/m1-vm-dpkg-test.sh`
- `scripts/test/m1-vm-dpkg-init.c`
- `scripts/test/build-m1-vm-dpkg-initramfs.sh`
- `scripts/test/m1-vm-dpkg-local-smoke.sh`
- `scripts/test/m1-vm-kvm-dpkg.sh`

清单与文档：

- `manifests/w3-dpkg-install-manifest.csv`（38 行包 + 表头；layer/package/
  version/architecture/deb_path/pre_depends/depends/dependency_rationale）
- `docs/work/w3-dpkg-install-plan.md`（本文件）

产物（gitignored）：

- `data/processed/m1-vm-dpkg-initramfs.cpio.gz`
  （42,317,228 bytes，SHA256 `0ca1b1204d4c3dfe711807c9b04bebbf606c4c5eb47a87f90315f1378a5dfc66`）
- `data/processed/w3-build/m1-vm-dpkg-init`

报告：

- `reports/work/m1-vm-dpkg-initramfs.log`（构建日志，含自建文件清单/大小、归档校验）
- `reports/work/m1-vm-dpkg-initramfs-files.txt`（自建内容逐文件大小与 SHA256）
- `reports/work/m1-vm-dpkg-local-smoke.log`（最终本地 QEMU TCG 冒烟日志）
- `reports/work/w3-dpkg-local-smoke-preflight.log`（第一次失败冒烟的历史证据）
- `reports/work/w3-dpkg-dependency-audit.log`（依赖/层序/冲突审计）
- `reports/work/w3-dpkg-needed-scan.log`（所选包 ELF NEEDED 覆盖扫描）
- `reports/work/w3-dpkg-audit.tsv`（候选包 Depends/Pre-Depends 原始审计，含少量未选候选）
- `reports/work/w3-dpkg-control-fields.tsv`（所选包的 Breaks/Conflicts/Replaces/Provides/Arch）
- `reports/work/w3-dpkg-root-prelim.log`（既有历史预检，见原文件）
- `reports/work/m1-vm-tcg-dpkg.log`（2026-12-27 龙芯主机专用 VM `ACCEL=tcg`
  的正式 dpkg 结果，728 行）
- `reports/work/m1-vm-tcg-w3.log`（W3 启动的 TCG 结果，`M1_VM_TCG_W3_OK`）
- `reports/work/m1-vm-kvm-w3.log`、`reports/work/m1-vm-kvm-w3-{la132,max,host}.log`
  （宿主 KVM 失败日志；本轮 dpkg 未使用 KVM）
- `docs/work/m1-vm.md`（现有 M1-vm 总结：KVM 失败与 TCG 选择；非本任务文件）
- 本轮未生成 `reports/work/m1-vm-kvm-dpkg.log`：宿主 KVM 不可用，按 ADR 0005
  使用 TCG（第 7.1 节）

## 11. 变更记录

- 2026-12-27：创建 T22 方案的 M1-vm dpkg 安装测试 initramfs、manifest、
  guest 测试脚本、构建/冒烟/KVM 脚本与文档；本地 TCG 冒烟通过。
- 2026-12-27：首次冒烟失败（3 个包、7 failures）的根因是测试 harness 的
  变量覆盖、stdin 被 conffile 提示消费和 pager 调用；修复后重建并重跑通过。
  失败日志保留为 `w3-dpkg-local-smoke-preflight.log`。
- 2026-12-27：`lead` 在龙芯 openEuler 主机专用 VM 中以 `ACCEL=tcg` 正式运行
  `scripts/test/m1-vm-kvm-dpkg.sh`：38/38、5 层 rc=0、逐层及最终 audit clean、
  `M1_DPKG_FAILURES=0`、`M1_DPKG_OK`、`M1_DPKG_VM_INIT_DONE`、
  `M1_VM_TCG_DPKG_OK`；日志 `reports/work/m1-vm-tcg-dpkg.log`。宿主 5.10 KVM 缺
  QEMU 9.1 所需 CPUCFG2 接口，按 ADR 0005 使用 TCG；W3 TCG 证据
  `reports/work/m1-vm-tcg-w3.log`。
- 2026-12-27：`scripts/test/m1-vm-dpkg-local-smoke.sh` 的最后一次运行（北京时间
  15:24，日志 `reports/work/m1-vm-dpkg-local-smoke.log`）仍为
  `M1_VM_DPKG_LOCAL_SMOKE_OK`（exit 0、`M1_DPKG_FAILURES=0`、`M1_DPKG_DONE`、
  `M1_DPKG_VM_INIT_DONE`）；此后未再修改 initramfs 或本地冒烟脚本，镜像 SHA256
  仍为 `0ca1b1204d4c3dfe711807c9b04bebbf606c4c5eb47a87f90315f1378a5dfc66`。
