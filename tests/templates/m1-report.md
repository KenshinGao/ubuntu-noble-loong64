# M1 测试报告（模板）

> 复制到 `tests/artifacts/<run-id>/report.md` 后填写。
> 未执行/未验证的项必须如实填写；**不得将 QEMU 结果写成真机结果**。

## 1. 基本信息

| 字段 | 值 |
|---|---|
| Run ID | `m1-<UTC>-<host>` |
| 日期（UTC） | |
| 操作者 | |
| 测试类型 | ☐ QEMU user-mode ☐ QEMU system ☐ chroot ☐ 真机 |
| 目标机主机名 | |
| 整机型号/序列号 | |
| CPU 型号/步进 | |
| 核心/线程 | |
| 内存/ECC | |
| 主板/固件版本 | |
| BMC/管理口 | |
| 当前系统 | |
| 测试 rootfs 版本/镜像 SHA256 | |
| 内核版本/包版本 | |
| 引导方式 | |
| Secure Boot 状态 | |
| 构建管理机 | |
| 关联任务 | T5 / W7 / M1 |

## 2. 环境基线

```text
# /etc/os-release
（粘贴）

# uname -a
（粘贴）

# dpkg --print-architecture
（粘贴）

# 已安装包快照
见 artifacts/<run-id>/baseline/dpkg-query-W.txt
```

- 网络基线：见 `network/ip-addr.txt`、`network/ip-route.txt`
- 存储基线：见 `storage/lsblk.txt`
- 硬件采集：见 `hardware-report.md`（由 `scripts/test/collect-hardware.sh` 生成）

## 3. 结果汇总

| ID | 测试 | 状态 | 证据 | 备注 |
|---|---|---|---|---|
| B1 | 固件/UEFI 启动入口 | 未在真机验证 | | |
| B2 | 内核启动到用户空间 | 未在真机验证 | | |
| B3 | init 完成 | 未在真机验证 | | |
| B4 | 串口/本地控制台 | 未在真机验证 | | |
| B5 | 根文件系统身份 | 未在真机验证 | | |
| B6 | 关键驱动/固件 | 未在真机验证 | | |
| B7 | 启动时间 | 未在真机验证 | | |
| B8 | 启动参数/根设备 | 未在真机验证 | | |
| N1–N9 | 网络 | 未在真机验证 | | |
| S1–S10 | 存储 | 未在真机验证 | | |
| R1–R5 | 重启 | 未在真机验证 | | |
| P1–P6 | 压力 | 未在真机验证 | | |
| F1–F7 | 故障恢复 | 未在真机验证 | | |
| U1–U7 | 升级/回滚 | 未在真机验证 | | |
| Q1–Q14 | QEMU user-mode | 见 qemu/results.tsv | | |

状态取值：`PASS` / `FAIL` / `SKIP` / `BLOCKED` / `未在真机验证`。

## 4. 失败与阻塞项

| 编号 | 关联用例 | 严重级别 | 现象 | 复现步骤 | 日志路径 | 是否阻塞 M1 |
|---|---|---|---|---|---|---|
| | | | | | | |

## 5. 未执行项与原因

- [ ] 未执行项：
  - 原因：
  - 解除条件：
  - 责任角色：

## 6. 硬件差异 / 缺失驱动或固件

- 与 `docs/hardware-requirements.md` 的差异：
- `dmesg` 中的 firmware/驱动缺失：
- 需要回移植或新增的驱动/特性（如 EDAC/RAS/网卡/存储）：

## 7. 结论

- M1 测试结论：☐ 通过 ☐ 部分通过 ☐ 未通过 ☐ 未完成（真机未执行）
- 仅 QEMU 验证的项（不得当作真机结论）：
- 阻塞 M1 退出的项：
- 建议的下一步：

## 8. 附件

- `manifest.sha256`
- `cases.tsv`
- 关键日志：`boot/boot-serial.txt`、`boot/dmesg.txt`、`storage/smart-*.txt`、
  `stress/`、`recovery/`、`upgrade/`
- 硬件采集：`hardware-report.md`、`hardware-raw/`
