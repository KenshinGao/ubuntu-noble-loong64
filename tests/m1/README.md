# M1 测试说明（RootFS / QEMU / 真机准备）

> 维护者：`qa-hw-eng`
> 状态：**准备期；QEMU user-mode 冒烟已在 x86_64 宿主执行，真机未执行（未在真机验证）。**
> 更新时间：2026-12-26

## 1. 目标与范围

对应 `docs/m1-plan.md` 的 W7（真机与 QEMU 测试）和 W3/W4 的部分验收：

- QEMU user-mode：确认交叉工具链产物可在 LoongArch 用户态执行，QEMU 本身可用。
- 最小 rootfs：确认 `dpkg --print-architecture` 为 `loong64`，基础命令和本地 `.deb`
  安装/卸载可用。
- 真机：确认固件/UEFI、内核、存储、网络、重启、压力、故障恢复、升级/回滚。
- 硬件信息：为内核/启动链/安装器决策提供真实硬件证据。

**不在 M1 范围**：ISO、Subiquity/Curtin 安装器、Secure Boot 完整链、Universe 全量构建、
长期生产验证（24–72 小时 soak 属于 M4，但 M1 可先做 30–60 分钟烟雾）。

## 2. 测试入口

| 入口 | 用途 | 当前状态 |
|---|---|---|
| `scripts/test/collect-hardware.sh` | 开机后 15 分钟内采集硬件/固件/系统信息 | 仅 x86_64 dry-run；**未在真机验证** |
| `scripts/test/qemu-smoke.sh` | QEMU user-mode 冒烟（Q1–Q14） | Q1–Q7 PASS（宿主）；Q8–Q14 SKIP |
| `tests/m1/real-hw-smoke.sh` | 启动后的 loong64 rootfs 内只读冒烟（H1–H14） | **未执行**（尚无 rootfs/真机） |
| `tests/m1/matrix.md` | 真机测试矩阵（B/N/S/R/P/F/U） | **未在真机验证** |
| `tests/templates/m1-report.md` | M1 报告模板 | 模板，未填写 |

## 3. 运行顺序

### 阶段 A：QEMU user-mode（无需真机）

```bash
cd /data/dsh/ubuntu-loongarch64
mkdir -p data/processed/tools/qemu
dpkg-deb -x data/raw/debs/qemu-user-static.deb data/processed/tools/qemu/
sh scripts/test/qemu-smoke.sh --log-dir tests/artifacts/qemu-smoke-$(date -u +%Y%m%dT%H%M%SZ)
```

通过标准：`FAIL=0`；Q1–Q7 中可执行的项必须 PASS；rootfs 未就绪时 Q8–Q14 允许 SKIP，
但必须在报告中标明“未验证”。

### 阶段 B：最小 rootfs 就绪后（Q8–Q14）

```bash
sh scripts/test/qemu-smoke.sh \
  --rootfs /path/to/loong64-rootfs \
  --sysroot /path/to/loong64-rootfs \
  --log-dir tests/artifacts/qemu-smoke-rootfs-$(date -u +%Y%m%dT%H%M%SZ)
```

- `--rootfs` 给定时会检查 ELF 架构、`/var/lib/dpkg/status` 的 Architecture 字段、
  `dpkg --print-architecture`（`qemu -L`，非 chroot）。
- chroot 测试（Q12–Q14）必须由人工先确认 `binfmt_misc` 已注册，并且**只在一次性 rootfs**
  上使用 `--chroot`；否则保持 SKIP，不得算通过。

### 阶段 C：真机启动后（H/B/N/S/R/P/F/U）

1. 用 `collect-hardware.sh` 采集硬件信息，填 `docs/work/qa-hardware.md` 表单。
2. 在 rootfs 内运行 `real-hw-smoke.sh`（只读，默认不改系统）。
3. 按 `matrix.md` 逐项执行；每项保存日志到统一 run 目录。
4. 使用 `tests/templates/m1-report.md` 汇总；没有真机执行的项标 `未在真机验证`/`BLOCKED`。

## 4. 当前执行结果（x86_64 宿主，QEMU user-mode）

来源：`tests/m1/evidence/qemu-smoke-x86_64-20261226.tsv`

| ID | 结果 | 说明 |
|---|---|---|
| Q1 `qemu-present` | PASS | `data/processed/tools/qemu/usr/bin/qemu-loongarch64-static`，静态链接 |
| Q2 `qemu-version` | PASS | `qemu-loongarch64 version 8.2.2 (Debian 1:8.2.2+ds-0ubuntu1)` |
| Q3 `qemu-help-L` | PASS | `--help` 列出 `-L` / `QEMU_LD_PREFIX` |
| Q4 `static-hello-fixture` | PASS | 预编译的无 libc 静态夹具输出 `hello loong64` |
| Q5 `exit-code` | PASS | 退出码 42 被正确传播 |
| Q6 `libc-static-hello` | PASS | 交叉编译的静态 libc hello，argc/argv/env 正确 |
| Q7 `libc-dynamic-hello` | PASS | 动态链接，`-L /usr/loongarch64-linux-gnu`，argc/argv/env 正确 |
| Q8–Q11 | SKIP | 尚无最小 loong64 rootfs |
| Q12–Q14 | SKIP | 未启用 `--chroot`；尚无 rootfs/`.deb` 测试包（宿主 binfmt 已由 T1 安装的 qemu-user-static 启用；本任务未主动注册/修改） |

> Q6/Q7 使用了宿主上由 T1 安装的交叉工具链（`gcc-13-loongarch64-linux-gnu` 等）；
> `qa-hw-eng` 没有执行安装。此前也用从 `.deb` 解包到 `/tmp` 的临时工具链验证过同等路径。
>
> **以上全部是 x86_64 宿主上的 QEMU user-mode 结果，未在真机验证。**

## 5. M1 退出条件（测试侧）

- Q1–Q7 PASS；Q8–Q14 在 rootfs 就绪后 PASS（chroot 测试需在一次性 rootfs 上人工确认）。
- 最小 rootfs 在真机启动成功（如硬件可用）；否则明确标记“未完成”，不得以 QEMU 结果替代。
- 真机矩阵中 B/N/S/R/P/F/U 的 M1 必做项全部有 PASS/FAIL 证据；压力项至少完成
  30–60 分钟烟雾（M4 再做 24–72 小时）。
- 所有失败项有缺陷记录、日志和回滚/恢复说明。
- 硬件表单已由用户/QA 确认，所有“待确认”项有结论或明确阻塞原因。

## 6. 产物与报告

每次运行使用独立目录：

```
tests/artifacts/<run-id>/
├── hardware-report.md
├── raw/...
├── qemu-smoke.log
├── results.tsv              # 本脚本/矩阵的逐项结果
├── cases.tsv                # 矩阵派生结果
├── report.md                # 按 tests/templates/m1-report.md 填写
└── manifest.sha256
```

`run-id` 示例：`m1-20261226T140000Z-3c6000-01`。详细目录约定见 `matrix.md` 第 9 节。

## 7. 关联文档

- `docs/work/qa-hardware.md`：硬件信息表单、15 分钟采集流程、QEMU 结果、真机矩阵摘要。
- `docs/hardware-requirements.md`：硬件需求与兼容性清单（M0）。
- `docs/m1-plan.md`：M1 工作包 W7。
- `tests/m1/matrix.md`：真机测试矩阵与通过标准。
- `tests/m1/cases/qemu-user-mode.md`：Q1–Q14 用例细节。
- `tests/templates/m1-report.md`：M1 报告模板。
