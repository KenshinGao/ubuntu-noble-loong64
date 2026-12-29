# M1-baremetal 真机启动试验记录（2026-12-27，kexec 未通过；主机已恢复；BMC 禁用，后续仅 QEMU）

> 负责人：`lead`（用户已授予试验机完全试验授权并提供备份盘）
> 状态：**本地 QEMU 验证通过；按用户指示在龙芯试验机 QEMU 9.1 TCG 复测通过
> （`M1_BAREMETAL_QEMU_HOST_OK`）。真机 kexec（16:03）未通过——用户 16:22 现场重启恢复
> openEuler，但 `/boot/m1-baremetal-result.txt` 不存在。用户 16:31 指示不使用 BMC
> （无多余网线），只在试验机跑 QEMU 测试；M1-baremetal 暂停、不重跑 kexec。**
> 关联：[README](../../README.md)、[m1-vm.md](m1-vm.md)、[installer.md](installer.md)、
> [风险 R22](../team/risks.md)

## 1. 授权与备份

- 2026-12-27 用户进一步授予龙芯试验机**完全试验授权**（明确“搞坏了没关系”），并提供
  3.5T NTFS 备份盘（`/dev/sdb2`，挂载 `/home/bak-usbT`，可写目录
  `/home/bak-usbT/ubuntu-test-bak/`）。此前“宿主只读/裸机另行批准”的限制对试验机解除；
  x86 构建机约束不变。
- 备份盘原以内核 `ntfs` 只读挂载并被一个 14:26 的空闲 pts/0 会话占用；已关闭该空闲会话、
  卸载旧挂载，改用解包的 `ntfs-3g`（`/home/m1-vm/ntfs3g`，未安装宿主包）以读写方式挂载
  并验证写入。
- **整机备份（2026-12-27）**：`/home/bak-usbT/ubuntu-test-bak/host-backup-20261227-155606`
  （2.8 GiB）：`etc.tar.gz`、`boot.tar.gz`（含 ESP）、`root.tar.gz`、`home.tar.gz`
  （排除备份盘自身）、`meta/`（分区表、LVM、blkid、lsblk、findmnt、df、网络、efibootmgr、
  rpm 清单等）与 `SHA256SUMS`。本地摘要见
  [reports/work/loongson-host-backup-20261227.log](../../reports/work/loongson-host-backup-20261227.log)。
  备份时 tar 忽略套接字（正常）。
- 备份盘/主机记录：备份时主机仍为 openEuler，SSH 正常；M1-baremetal 试验在备份完成后执行。

## 2. 构建与本地 QEMU 验证

- 新增：
  - `scripts/test/m1-baremetal-init.c`：静态 init。读取 cmdline `m1.result_dev=`（默认
    `/dev/sda2`），挂载 ext4 结果设备，写 `/mnt/m1-baremetal-result.txt`；运行 `uname`、
    `/etc/os-release`、`/proc/cpuinfo`、`/proc/meminfo`、rootfs shell 与
    `gcc-13` 原生 hello 编译/运行；完成后 `sync()` 并调用
    `reboot(RB_AUTOBOOT)` 重启回 openEuler。不修改引导配置、不安装软件。
  - `scripts/test/build-m1-baremetal-initramfs.sh`：用 cross `loongarch64-linux-gnu-gcc-13`
    构建静态 init，并以完整 `data/processed/rootfs-w3`（含 gcc-13）为根组装 initramfs。
  - `scripts/test/qemu-m1-baremetal.sh`：附加一个 ext4 结果盘（`if=virtio` → `/dev/vda`），
    在本地 QEMU 9.1 TCG 下验证 init、结果文件、原生编译与重启路径。
- 产物：
  - `data/processed/m1-baremetal-init`：691,184 bytes，静态 LoongArch ELF。
  - `data/processed/m1-baremetal-initramfs.cpio.gz`：84 MiB，SHA256
    `91bd526cdaa1b2e0c4551f180411d26464699bd673c8066ac1710cddda9635a4`（构建日志
    [reports/work/m1-baremetal-initramfs.log](../../reports/work/m1-baremetal-initramfs.log)）。
- 本地 QEMU 9.1 TCG 结果：**通过**（`M1_BAREMETAL_QEMU_OK`，日志
  [reports/work/m1-baremetal-qemu.log](../../reports/work/m1-baremetal-qemu.log)；结果
  [reports/work/m1-baremetal-qemu-result.txt](../../reports/work/m1-baremetal-qemu-result.txt)）：
  - 内核 `Linux 6.8.12 ... loongarch64`、`Ubuntu 24.04 LTS`、`gcc-13 13.3.0`；
  - 结果分区挂载、结果文件写出、shell 输出与原生 `hello from M1 baremetal native gcc` 均出现；
  - QEMU 中 CPU model 为 Loongson-3A5000（`la464`），内存约 2 GiB；真机 3C5000 未验证。

### 2.1 龙芯试验机 QEMU 9.1 TCG 复测（2026-12-27，用户指示）

- 脚本：`scripts/test/m1-baremetal-qemu-host.sh`（通过 SSH 在龙芯主机 `/home/m1-vm/` 运行
  QEMU，不碰 BMC、不执行 kexec、不改宿主根系统）。
- 环境：主机 openEuler 5.10.0-60.116.0.143.oe2203.loongarch64；QEMU 9.1.0 `-accel tcg`
  `-cpu la464 -m 2G -smp 1`；initrd SHA256
  `91bd526cdaa1b2e0c4551f180411d26464699bd673c8066ac1710cddda9635a4`；附加 64 MiB ext4
  结果盘 `/dev/vda`。
- 结果：`M1_BAREMETAL_QEMU_HOST_OK`；结果盘写出 `M1_BAREMETAL_DONE`、
  `M1_BAREMETAL_GCC_OK`、`hello from M1 baremetal native gcc`；结果文件 `/proc/cpuinfo`
  为 `Loongson-3A5000`（QEMU `la464` 模拟，**不是物理 3C5000**）。
- 证据：[reports/work/m1-baremetal-qemu-host.log](../../reports/work/m1-baremetal-qemu-host.log)、
  [reports/work/m1-baremetal-qemu-host-result.txt](../../reports/work/m1-baremetal-qemu-host-result.txt)。
- 这是试验机上的 QEMU 验证，不是 M1-baremetal 真机验收；真机 kexec 仍为未通过/暂停。

## 3. 真机 kexec 尝试（2026-12-27 16:03，Asia/Shanghai）

- 上传并校验：`/home/m1-vm/artifacts/m1-baremetal-initramfs.cpio.gz`，远端 SHA256 与本地
  `91bd526c…35a4` 一致；主机制品目录原有 `vmlinux`（33 MiB）。
- `kexec -l /home/m1-vm/artifacts/vmlinux --initrd=... --append="console=ttyS0
  rdinit=/m1-baremetal-init panic=10 m1.result_dev=/dev/sda2"` 加载 rc=0，`kexec -u` rc=0。
- 16:03:26 执行 `kexec -l` 后 `kexec -e`；命令日志显示 `KEXEC_BAREMETAL_START`、
  `kexec_load_rc=0`、`KEXEC_EXEC_NOW`，随后 SSH 断开（`trigger_rc=124`，预期）。
- 之后轮询约 9 分钟（60 次）主机未返回（`host_up=0`）；直接探测：
  - SSH `192.0.2.133:9999`：`No route to host`；
  - `ping` 2/2 丢包；`ip neigh` 显示 `192.0.2.133 dev enp6s0 INCOMPLETE`；
  - 从 x86 对 3 个主机 MAC 发送 WoL 魔术包，未恢复。
- 证据：
  - [reports/work/m1-baremetal-kexec-trigger.log](../../reports/work/m1-baremetal-kexec-trigger.log)
  - [reports/work/m1-baremetal-post-probe.log](../../reports/work/m1-baremetal-post-probe.log)
  - [reports/work/m1-baremetal-wol.log](../../reports/work/m1-baremetal-wol.log)
  - [reports/work/m1-baremetal-kexec-wait.log](../../reports/work/m1-baremetal-kexec-wait.log)
- **用户重启后的结果（16:22，Asia/Shanghai）**：主机恢复（openEuler
  `5.10.0-60.116.0.143.oe2203.loongarch64`、SSH 正常、uptime 1 分钟）；
  **`/boot/m1-baremetal-result.txt` 不存在** → kexec 未到达写出结果的 init（或更早 hang）；
  **M1-baremetal 未通过**。证据
  [reports/work/m1-baremetal-after-reset-probe.log](../../reports/work/m1-baremetal-after-reset-probe.log)。
- **BMC 已按用户 16:31 指示停用**：用户没有多余网线给 BMC，明确要求不要使用 BMC、改在
  试验机跑 QEMU 测试；本地 BMC 凭据、x86 ipmitool 工具与本次 BMC 日志已删除。后续不再
  配置/使用 BMC。**M1-baremetal 暂停**，后续只在试验机 QEMU（TCG）测试（M1-vm/M2）。
- **只读诊断（`m1-boot-analysis`）**：[m1-baremetal-diagnosis.md](../../reports/work/m1-baremetal-diagnosis.md)。
  高嫌疑原因：目标 6.8 内核 `CONFIG_RANDOMIZE_BASE=y` 的 KASLR 重定位可能覆盖旧
  kexec-tools 放在低地址的 initrd（QEMU direct boot 不触发）；其次 cmdline/initrd 交接或
  真实硬件早期挂起。`CONFIG_PANIC_TIMEOUT=0`，panic 不会自启；真机重试需物理串口/控制台、
  `nokaslr`/改进 init。当前暂停、仅 QEMU，不重跑 kexec。
- **当前状态**：主机正常（openEuler），但 kexec 未通过、无结果文件；**不标记 M1-baremetal
  通过，不重跑 kexec**；boot 配置未被本项目修改；openEuler 仍在 sda 上，整机备份在备份盘。

## 4. 下一步（2026-12-27 16:31 用户指示后）

1. **M1-baremetal 暂停**：用户明确“不要使用 BMC（没有多余网线）”，只在试验机跑 QEMU
   测试；不再尝试 kexec/裸机启动。M1-baremetal 保持未通过。
2. **当前在试验机跑 QEMU（TCG）测试**：M1-vm 的 W3 启动/dpkg 已验证；
   `M1_BAREMETAL_QEMU_HOST_OK`（M1-baremetal initramfs 在主机 QEMU 复测）已记录；M2 新构建
   包/rootfs 先在 x86 交叉构建，再传到试验机在 QEMU 中验证。不再使用 BMC。
3. 未来若用户另行提供物理串口/显示器控制台并要求恢复 M1-baremetal，再改进 init
   （默认 `/init`、结果早写、panic 超时不依赖 cmdline）并在 QEMU 验证后谨慎重试；当前不做。
4. 若未来真机试验成功写出 `/boot/m1-baremetal-result.txt`：先复制到本地 `reports/work/` 和
   `/home/bak-usbT/ubuntu-test-bak/m1-baremetal-20261227/`，检查
   `M1_BAREMETAL_START`、`M1_BAREMETAL_SHELL_OK`、`M1_BAREMETAL_GCC_OK`、
   `M1_BAREMETAL_DONE`、`M1_BAREMETAL_REBOOT=RB_AUTOBOOT`、`/proc/cpuinfo`（应为
   Loongson-3C5000），再清理 `/boot` 临时结果文件并更新状态。

## 5. 已知限制

- 本地 QEMU 的 `M1_BAREMETAL_QEMU_OK` 只验证 initramfs/结果机制，不是真机验收。
- 试验机 QEMU 9.1 TCG 复测（`M1_BAREMETAL_QEMU_HOST_OK`）也只验证 QEMU 下的机制；
  QEMU `la464` 报告 CPU 型号为 Loongson-3A5000，不代表物理 3C5000 真机验收。
- 真机本次未到达写出结果的 init；**M1-baremetal 未通过、暂停**。无串口采集记录。
- BMC 按用户指示停用（无多余网线）；不再使用。
- 回退点为 kexec 非持久（不写盘启动配置）；整机备份在备份盘，主机已恢复。
