# QEMU user-mode 测试用例（Q1–Q14）

> 适用：`scripts/test/qemu-smoke.sh`
> 执行环境（本次）：x86_64 Ubuntu 24.04 宿主；`qemu-loongarch64-static 8.2.2`
> 状态：**Q1–Q7 已执行 PASS（仅 QEMU user-mode）；Q8–Q14 未执行（SKIP）。全部结论未在真机验证。**
> 更新时间：2026-12-26

## 0. 前置条件与准备

```bash
cd /data/dsh/ubuntu-loongarch64

# 只读解包 qemu-user-static.deb，不安装宿主包
mkdir -p data/processed/tools/qemu
dpkg-deb -x data/raw/debs/qemu-user-static.deb data/processed/tools/qemu/

# 确认二进制
file data/processed/tools/qemu/usr/bin/qemu-loongarch64-static
data/processed/tools/qemu/usr/bin/qemu-loongarch64-static --version
```

已知值：

- `data/raw/debs/qemu-user-static.deb`：`qemu-user-static 1:8.2.2+ds-0ubuntu1`（amd64），
  `sha256=83ad62bfe0e28a5645cb6a40d8b99e7a629fdac9e1a9cea9949d1c59a01322c7`
  （2026-12-26 本地文件校验）。
- 解包后 `usr/bin/qemu-loongarch64-static`：
  `ELF 64-bit LSB pie executable, x86-64, static-pie linked`，
  `sha256=2718c75baf2b991e0e952445d66d4b8fd960c9ae79071526f67ca0062ba8c941`。
- 版本输出：`qemu-loongarch64 version 8.2.2 (Debian 1:8.2.2+ds-0ubuntu1)`。
- 说明：T1 随后在宿主安装了 `qemu-user-static 1:8.2.2+ds-0ubuntu1.20` 并启用 binfmt；
  本任务的只读检查仍针对 `data/raw/debs` 中 `1:8.2.2+ds-0ubuntu1` 的解包副本，未使用或修改
  宿主安装的 binfmt。

运行：

```bash
sh scripts/test/qemu-smoke.sh \
  --log-dir tests/artifacts/qemu-smoke-$(date -u +%Y%m%dT%H%M%SZ)
```

可选环境变量：`CROSS_GCC`、`CROSS_PREFIX`、`CROSS_EXTRA_FLAGS`、
`CROSS_LD_LIBRARY_PATH`、`SYSROOT`、`ROOTFS`、`TEST_DEB`、`QEMU_LOONGARCH64`。
交叉工具链从 `.deb` 解包到非系统目录时，需设置带 `-B` 和 `--sysroot` 的
`CROSS_EXTRA_FLAGS`，并把宿主侧 `libopcodes/libbfd` 路径加入 `CROSS_LD_LIBRARY_PATH`；
具体示例见脚本头部注释。

## 1. 用例表

| ID | 用例 | 前置 | 步骤 | 期望 | 本次结果 |
|---|---|---|---|---|---|
| Q1 | QEMU 可执行文件存在且可执行 | 无 | 查找 `data/processed/tools/qemu/usr/bin/qemu-loongarch64-static` 或 PATH/参数 | 文件存在、可执行；`file` 显示静态（如可用） | PASS |
| Q2 | QEMU 版本可运行 | Q1 | `qemu --version` | 退出 0，输出含 `qemu-loongarch64` 和版本 | PASS |
| Q3 | 支持 `-L`/`QEMU_LD_PREFIX` | Q1 | `qemu --help` | 帮助中出现 `-L path` 或 `QEMU_LD_PREFIX` | PASS |
| Q4 | 无 libc 静态夹具 | Q1 + fixture | 直接运行 `hello-static.loong64` | 退出 0，stdout = `hello loong64` | PASS |
| Q5 | 退出码传播 | Q1 + fixture | 直接运行 `exit42-static.loong64` | QEMU 进程退出码 = 42 | PASS |
| Q6 | libc 静态 hello + argv/env | 交叉 gcc + libc6-dev-loong64-cross | 用 `-static` 编译 `tests/m1/fixtures/hello.c`，以 `qa-arg` 和 `QA_MARKER=qa-env` 运行 | 输出 `hello loong64`、`argc=2`、`argv[1]=qa-arg`、`env QA_MARKER=qa-env`；退出 0 | PASS |
| Q7 | libc 动态 hello + `-L` | 交叉 gcc + 目标 sysroot/rootfs | 编译动态 hello，`qemu -L <sysroot>` 运行 | 同 Q6，动态链接器可解析 | PASS（`-L /usr/loongarch64-linux-gnu`） |
| Q8 | rootfs 存在 | `--rootfs DIR` | 检查目录 | 目录存在 | SKIP（未提供 rootfs） |
| Q9 | rootfs 二进制架构 | rootfs 内有 dpkg + `file` | `file <rootfs>/usr/bin/dpkg` | 输出含 `LoongArch` | SKIP |
| Q10 | rootfs dpkg 状态架构 | `rootfs/var/lib/dpkg/status` | 统计 `Architecture:` | 至少 1 个包，且所有值为 `loong64` 或 `all` | SKIP |
| Q11 | rootfs dpkg 可执行 | rootfs 有 dpkg | `qemu -L <rootfs> <rootfs>/usr/bin/dpkg --print-architecture` | 输出 `loong64`（注意：非 chroot，状态以 Q10 为准） | SKIP |
| Q12 | chroot 基础命令 | root + 已注册 binfmt + `--chroot` + rootfs | `chroot <rootfs> /bin/sh -c 'echo qa-ok; uname -m'` | 输出 `qa-ok` 和 `loongarch64` | SKIP（未启用；无 rootfs） |
| Q13 | chroot dpkg 架构 | 同 Q12 | `chroot <rootfs> dpkg --print-architecture` | 输出 `loong64` | SKIP（未启用；无 rootfs） |
| Q14 | chroot 本地 `.deb` 安装/卸载 | 同 Q12 + `--test-deb` | `dpkg -i` 后 `dpkg -r <pkg>` | 安装/卸载 RC=0；包状态消失 | SKIP（无 rootfs/.deb；未启用） |

## 2. 本次执行证据

- `tests/m1/evidence/qemu-smoke-x86_64-20261226.tsv`
  （Q1–Q7 PASS，Q8–Q14 SKIP；`SUMMARY pass=7 fail=0 skip=7 total=14`）。
- `tests/m1/evidence/qemu-smoke-x86_64-20261226.log`
  （宿主 x86_64、日志目录、逐项输出）。
- 夹具：`tests/m1/fixtures/hello-static.loong64`（1408 字节）、
  `exit42-static.loong64`（1256 字节）；源码与重建脚本在同一目录。

> 本次 Q6/Q7 使用的是宿主已安装的 T1 交叉工具链；`qa-hw-eng` 未执行安装。
> 早先也用 `/tmp` 下从 `.deb` 解包的工具链验证过相同路径（静态/动态 hello 均可运行）。
> **所有结果仅证明 QEMU user-mode/用户态 ABI 可用，未在真机验证内核/固件/驱动。**

## 3. 边界与注意事项

1. **QEMU user-mode 不验证内核**：不测试 LoongArch 内核配置、启动链、UEFI、PCIe、NVMe/SATA、
   网卡、BMC、ECC、RAS、压力与重启。这些必须在真机测试。
2. **Q11 非 chroot**：`qemu -L` 只翻译可执行文件，程序看到的绝对路径仍是宿主路径；
   因此 rootfs 的 dpkg 数据库一致性以 Q10 的文件检查为准。真正的 dpkg 操作需要
   chroot + binfmt（Q12–Q14）。
3. **binfmt 不自动注册**：`qemu-smoke.sh` 检测到 `/proc/sys/fs/binfmt_misc/qemu-loongarch64`
   且 `enabled` 时才运行 chroot 测试；否则 SKIP。脚本本身不注册 binfmt。
   本次执行时宿主 binfmt 已由 T1 安装的 `qemu-user-static` 启用（宿主实际版本
   `1:8.2.2+ds-0ubuntu1.20`，见 `docs/work/toolchain.md`）；Q12–Q14 未运行的原因是
   `--chroot` 未启用且没有 rootfs/`.deb` 测试包，不是因为脚本注册了 binfmt。
4. **`.deb` 测试**：Q14 需 loong64 `.deb`（由 M1 构建产出），并只在一次性 rootfs 上运行；
   禁止在生产/共享 rootfs 上安装测试包。
5. **动态链接解释器路径**：loong64 动态二进制默认解释器为
   `/lib64/ld-linux-loongarch-lp64d.so.1`。若使用提取的 sysroot，`-L` 指向的目录必须满足
   `/lib64/ld-linux-loongarch-lp64d.so.1` 可解析（或使用真实 rootfs）。
6. **缺失命令**：脚本对 `file`、`timeout`、宿主交叉 gcc 等按 SKIP 处理；SKIP 不得写为 PASS。

## 4. 后续子用例（rootfs/真机就绪后）

- Q15：在 QEMU **system** 模式启动 loong64 内核 + rootfs（需要内核镜像和启动链）；
  属于 W5/真机准备，不与 user-mode 混为一谈。
- Q16：在真机启动后运行 `tests/m1/real-hw-smoke.sh`（H1–H14）。
- Q17：APT 本地仓库 `apt update` / `apt install`（W4，本地测试仓库）。
