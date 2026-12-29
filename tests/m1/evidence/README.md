# 本次测试证据（仅 x86_64 宿主，QEMU user-mode）

> 生成时间：2026-12-26（UTC）
> 状态：**不是真机结果；未在龙芯服务器上验证。**

| 文件 | 内容 |
|---|---|
| `qemu-smoke-x86_64-20261226.tsv` | 14 项结果：Q1–Q7 PASS，Q8–Q14 SKIP |
| `qemu-smoke-x86_64-20261226.log` | 脚本控制台摘要、宿主信息、逐项结果 |
| `collect-hardware-dryrun-x86_64-20261226-summary.txt` | 硬件采集脚本在 x86_64 宿主上的 dry-run 摘要 |

复现命令：

```bash
cd /data/dsh/ubuntu-loongarch64
mkdir -p data/processed/tools/qemu
dpkg-deb -x data/raw/debs/qemu-user-static.deb data/processed/tools/qemu/
sh scripts/test/qemu-smoke.sh --log-dir tests/artifacts/qemu-smoke-$(date -u +%Y%m%dT%H%M%SZ)
sh scripts/test/collect-hardware.sh --output tests/artifacts/hardware-$(date -u +%Y%m%dT%H%M%SZ)
```

说明：

- 证据文件中的 `log dir` 指向当时的 `/tmp/qa-final-qemu`，不是仓库路径；日志内容已复制到
  本目录，完整原始目录未提交。
- Q6/Q7 使用宿主上已安装的交叉工具链（由 T1 安装）；`qa-hw-eng` 未执行安装。
- 硬件采集 dry-run 显示 x86_64/amd64 主机信息；结论只说明脚本可运行、缺失命令会被记录，
  **不说明 LoongArch 硬件兼容性**。
- 真机测试证据必须按 `tests/m1/matrix.md` 的 run 目录结构另行生成。
