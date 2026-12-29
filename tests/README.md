# Noble Loong64 测试资产

> 维护者：`qa-hw-eng`
> 状态：**M1 准备期；QEMU user-mode 冒烟已在 x86_64 宿主执行，
> 真机测试尚未执行（未在真机验证）。**
> 最后更新：2026-12-26

本目录放置测试用例、验收矩阵、测试夹具（fixture）、证据记录和报告模板。
可执行脚本放在 `scripts/test/`，但真机 rootfs 内的只读冒烟脚本放在
`tests/m1/real-hw-smoke.sh`。

## 1. 目录结构

```
tests/
├── README.md                       # 本文件
├── templates/
│   └── m1-report.md                 # M1 测试报告模板
└── m1/
    ├── README.md                    # M1 测试范围、入口和当前状态
    ├── matrix.md                    # 真机测试矩阵（启动/网络/存储/重启/压力/恢复/升级）
    ├── real-hw-smoke.sh             # 在已启动的 loong64 rootfs 内运行的只读冒烟检查
    ├── cases/
    │   └── qemu-user-mode.md        # QEMU user-mode 测试用例 Q1–Q14
    ├── evidence/                    # 本次 x86_64 宿主执行结果（非真机）
    │   ├── qemu-smoke-x86_64-20261226.tsv
    │   ├── qemu-smoke-x86_64-20261226.log
    │   └── collect-hardware-dryrun-x86_64-20261226-summary.txt
    └── fixtures/
        ├── README.md
        ├── build-fixtures.sh
        ├── hello.c                  # 带 libc 的 hello（静态/动态测试）
        ├── hello-nostdlib.c         # 无 libc 静态 hello 源码
        ├── exit42-nostdlib.c        # 退出码 42 的无 libc 源码
        ├── hello-static.loong64     # 预编译的 ~1.4KB 静态夹具
        └── exit42-static.loong64    # 预编译的 ~1.2KB 静态夹具
```

相关脚本：

- `scripts/test/collect-hardware.sh`：龙芯服务器开机后 15 分钟内运行的只读硬件/固件/系统采集。
- `scripts/test/qemu-smoke.sh`：QEMU user-mode 冒烟；检查 `qemu-loongarch64-static`、静态/动态
  hello、参数/环境/退出码、可选 rootfs/dpkg/chroot 测试。

## 2. 结果语义（必须严格遵守）

| 状态 | 含义 |
|---|---|
| `PASS` | 已执行，且满足通过标准，有可复查的命令输出/日志作为证据。 |
| `FAIL` | 已执行，但不满足通过标准。 |
| `SKIP` | 未执行，或不满足运行前提（例如尚未构建 rootfs、未提供 `--test-deb`）。**SKIP 不能算通过。** |
| `BLOCKED` | 被外部条件阻塞（硬件未开机、权限不足、依赖未就绪）。 |
| `未在真机验证` | 只在 QEMU/宿主上验证过，真机结论尚未产生。 |

强制规则：

1. **QEMU user-mode 结果不能替代真机结果。** QEMU 只验证用户态指令/ABI/工具链，
   不验证内核、固件、UEFI、驱动、PCIe、存储、网络、ECC、压力与重启。
2. 没有日志证据的“通过”无效。
3. 真机未执行时，报告必须写 `未在真机验证`，不得写“通过”。
4. 破坏性测试（磁盘写入、RAID 重建、断电、固件升级）必须使用一次性测试盘/测试 rootfs，
   并在测试前确认已备份；本仓库当前不包含任何真机执行结果。

## 3. 快速开始

### 3.1 在 x86_64 宿主运行 QEMU user-mode 冒烟

```bash
cd /data/dsh/ubuntu-loongarch64

# 1) 从已下载的 .deb 只读解包（不安装宿主包）
mkdir -p data/processed/tools/qemu
dpkg-deb -x data/raw/debs/qemu-user-static.deb data/processed/tools/qemu/

# 2) 运行冒烟；默认会自动发现 data/processed/tools/qemu/usr/bin/qemu-loongarch64-static
sh scripts/test/qemu-smoke.sh \
  --log-dir tests/artifacts/qemu-smoke-$(date -u +%Y%m%dT%H%M%SZ)
```

- 若宿主已安装 `gcc-13-loongarch64-linux-gnu` 和 `libc6-dev-loong64-cross`，脚本会自动编译
  并测试静态/动态 libc hello。
- 若没有交叉工具链，仍会用 `tests/m1/fixtures/*.loong64` 测试 `qemu-loongarch64-static`
  的直接执行和退出码传播；libc hello 会标为 `SKIP`。
- 退出码：`0` 表示没有 `FAIL`；`1` 表示有 `FAIL`。`SKIP` 不影响退出码。
- 日志默认写到 `/tmp/qa-qemu-smoke-<UTC>`；测试产物不要提交 Git。

### 3.2 龙芯服务器开机后采集硬件信息

```bash
# 在目标龙芯机器上（先用 scp/U 盘把脚本复制过去）
sh scripts/test/collect-hardware.sh --output /tmp/hw-$(hostname)-$(date -u +%Y%m%dT%H%M%SZ)
# 如需完整 DMI/IPMI/smartctl 证据，用 root 运行：
sudo sh scripts/test/collect-hardware.sh --output /tmp/hw-$(hostname)-$(date -u +%Y%m%dT%H%M%SZ)
# 可选：额外读取磁盘 SMART（只读，较慢）
sudo sh scripts/test/collect-hardware.sh --smart --output /tmp/hw-...
```

把整个输出目录打包回传：

```bash
tar czf hw-$(hostname)-$(date -u +%Y%m%dT%H%M%SZ).tar.gz /tmp/hw-...
sha256sum hw-*.tar.gz
```

采集脚本只读、可重复、对缺失命令容错；不会安装包、改网络、改 `/etc`、启停服务或重启。
详见 `docs/work/qa-hardware.md`。

### 3.3 在启动后的 loong64 rootfs 内运行只读冒烟

```bash
sh tests/m1/real-hw-smoke.sh \
  --log-dir /tmp/qa-real-hw-smoke-$(date -u +%Y%m%dT%H%M%SZ)
```

该脚本检查架构、dpkg 架构、OS、essential 包、基础命令、伪文件系统、`/tmp` 写、init、
内存/CPU、网卡、dpkg 数据库和可选 NTP 状态；默认不修改系统。`--test-deb --allow-write`
会执行 `dpkg -i/-r`，只能用于一次性测试 rootfs。

## 4. 日志与报告约定

- 一次测试运行使用唯一 `run-id`：`m1-<UTC 时间>-<主机名>`，例如
  `m1-20261226T140000Z-3c6000-01`。
- 所有产物放在同一个目录，目录内再按测试类别分子目录。
- 目录结构、命名、校验和与报告字段见 `tests/m1/matrix.md` 第 9 节；
  报告模板见 `tests/templates/m1-report.md`。
- 日志可能包含主机名、序列号、MAC、IP、固件版本，按内部资料管理。
- 不要将大体积镜像、core dump、完整 `.deb` 仓库提交 Git；只提交小的结果摘要/证据。

## 5. 安全边界

- 当前阶段禁止在真机上做破坏性测试，除非 `lead` 和用户明确批准，并确认测试盘/备份。
- 不自动注册 `binfmt_misc`；`qemu-smoke.sh` 的 chroot 测试只在检测到已注册且显式
  `--chroot` 时运行。
- 不使用 Debian loong64 二进制包拼装最终 Ubuntu 仓库；测试夹具只用于验证测试工具本身。
- 不执行 `apt install/remove/upgrade` 修改宿主；交叉工具链由 T1 负责安装/锁定。
- 不刷写固件；固件更新测试只在 M4 按厂商流程、具备恢复手段时进行。

## 6. 当前结论（2026-12-26）

- 已在 x86_64 宿主用 `qemu-loongarch64-static 8.2.2` 验证：静态 hello、动态 hello（`-L`）、
  argc/argv/环境变量、退出码传播、libc 静态/动态 hello。见
  `tests/m1/evidence/qemu-smoke-x86_64-20261226.tsv`（Q1–Q7 PASS，Q8–Q14 SKIP）。
- 硬件信息采集脚本已在 x86_64 宿主 dry-run 通过（缺失命令/权限错误被记录，不中断）；
  **未在 LoongArch 主机/真实龙芯服务器上验证**。
- rootfs、dpkg 架构、基础命令、本地 `.deb` 安装/卸载、chroot 测试：**尚未执行**，
  等待 T1/T3 的最小 rootfs。
- 真机测试矩阵（启动、网络、存储、重启、压力、故障恢复、升级/回滚）：**未在真机验证**。
