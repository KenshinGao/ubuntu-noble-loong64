# 目标龙芯硬件需求与兼容性清单（M0）

> 快照：2026-12-26。**当前尚未获得用户的目标硬件信息**；本文列出需要提供的信息、
> 候选硬件家族和必须真机验证的兼容性清单。任何“支持”结论都必须以目标机器实测为准，
> 不能仅凭 QEMU 或芯片文档判定。

## 1. 必须由用户提供的信息

- 龙芯 CPU 型号与步进（如 3C5000/3C5000L、3D5000、3C6000/S/D/Q、3D6000、3A5000、3A6000 等）
- 核心数/线程数、主频、内存容量与 ECC 情况
- 主板型号、芯片组（如 7A2000/7A1000）、固件/UEFI 版本
- 磁盘型号/容量、SATA/SAS/NVMe、RAID/HBA 控制器型号
- 网卡型号（板载/PCIe）、BMC/管理口（如有）
- GPU/加速卡（如有）
- 当前安装的系统及版本（Debian loong64 / Loongnix / 其他）
- 是否有第二台 LoongArch 测试机
- 是否有 x86_64 构建管理机
- 计划部署的实际业务软件（数据库、容器、Java 等）
- 是否要求 Secure Boot
- 目标启动方式（UEFI/ESP、GRUB 或 systemd-boot 等）

> 在硬件信息明确前，不应确定内核配置、启动方式或最终 ISO 方案。

## 2. 候选 CPU 家族（待真机核实）

| 家族/型号 | 微架构 | 已知信息 | 当前状态 |
|---|---|---|---|
| 3A5000 / 3C5000 / 3D5000 | LA464 | Linux 6.8 `cpu-probe.c` 识别 LA464；Debian wiki 有 LS3A5000-7A2000 硬件探测记录 | 基础 CPU 识别存在；服务器板级/固件/外设**待验证** |
| 3A6000 / 3C6000 系列 | LA664 | Linux 6.8 `cpu-probe.c` 识别 LA664；3C6000 系列 2025-06-26 发布：3C6000/S 16C32T、3C6000/D（3D6000）32C64T、3C6000/Q（3E6000）60/64C 120/128T | CPU 识别存在；Ubuntu Noble 内核未启用 loong64；板级/固件/外设**待验证** |
| 2K2000 / 2K3000 | — | Linux 6.8 Kconfig 文本提及 Loongson-2K2000/2K3000；非服务器主目标 | **待验证**；不作为第一阶段服务器目标 |

参考：

- Loongson 3C6000 发布：<https://www.loongson.cn/index.php/news/show?id=757>
- 中科院计算所 3C6000：<http://english.ict.cas.cn/events/annu/202504/t20250411_1041052.html>
- Linux 6.8 `arch/loongarch/kernel/cpu-probe.c`：
  <https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/arch/loongarch/kernel/cpu-probe.c?h=v6.8>
- Debian wiki Ports/loong64：<https://wiki.debian.org/Ports/loong64>
- Loongson 固件：<https://github.com/loongson/Firmware>

## 3. 内核与启动链要求

### 3.1 内核

- Ubuntu Noble `linux` 6.8 源码的 `Architecture` 字段不含 loong64；
  `debian.master/config/annotations` 也没有 loongarch64 配置。
- 因此需要新增 loong64 内核配置/打包，不能直接使用 Ubuntu 官方内核二进制。
- Linux 6.8 上游已有 LoongArch 基础支持（LA464/LA664 识别）；
  但以下服务器特性需要评估回移植或升级基线：
  - ECC EDAC `loongson_edac`（Linux 6.14 合并队列，支持 3A5000/3C5000/3D5000/3A6000/3C6000）
  - RAS/错误处理、KVM 新特性、3C6000 新特性
- 参考：<https://www.phoronix.com/news/LoongArch-ECC-EDAC-Driver>

### 3.2 固件/UEFI

- 目标机器必须支持 UEFI 启动；需要 ESP（EFI System Partition）。
- Debian wiki 提醒安装前将主板 EFI 更新到最新版本（<https://github.com/loongson/Firmware>）。
- 需确认固件是否支持从 ESP 加载 GRUB/systemd-boot，以及是否需要签名/安全启动。

### 3.3 引导器

- GRUB 2.12 上游含 loongarch64 EFI 代码，但 Ubuntu Noble 的 grub2 打包没有
  `grub-efi-loong64` 平台包；M4 前需要适配。
- Debian sid 已有 `grub-efi-loong64`（2.14-5）和 `systemd-boot`（263-1），可作参考。
- `shim` 在 Ubuntu Noble 仅 amd64/arm64；Debian loong64 也没有 `shim-signed`。
  Secure Boot 链需单独设计；若不要求 Secure Boot，可评估直接 UEFI 启动。

### 3.4 initramfs

- 需验证 `initramfs-tools` 能收集 LoongArch 内核模块、存储/网络固件；
- 目标机器存储控制器（SATA/NVMe/RAID/HBA）驱动必须进入 initramfs；
- 不能只验证 QEMU virt 机器。

## 4. 硬件兼容性矩阵（模板，待填写实测结果）

| 项目 | 目标机器 1 | 目标机器 2 | 备注 |
|---|---|---|---|
| CPU 型号/步进 | 待填写 | 待填写 | 需 `/proc/cpuinfo` |
| 核心数/线程数 | 待填写 | 待填写 | |
| 内存/ECC | 待填写 | 待填写 | |
| 主板型号 | 待填写 | 待填写 | |
| 固件/UEFI 版本 | 待填写 | 待填写 | 安装前更新 |
| 当前系统 | 待填写 | 待填写 | |
| UEFI 启动 | 待验证 | 待验证 | ESP 能否启动 |
| GRUB/systemd-boot | 待验证 | 待验证 | 需先完成打包 |
| 内核启动 | 待验证 | 待验证 | 6.8 + loong64 配置 |
| SATA/SAS/NVMe | 待验证 | 待验证 | 读写/热插拔/错误 |
| RAID/HBA | 待验证 | 待验证 | 驱动/固件 |
| 板载/PCIe 网卡 | 待验证 | 待验证 | 链路/吞吐/中断 |
| BMC/管理口 | 待验证 | 待验证 | 如有 |
| 重启/断电恢复 | 待验证 | 待验证 | |
| 压力/长时间运行 | 待验证 | 待验证 | |
| Secure Boot | 待验证 | 待验证 | 当前无 shim loong64 |
| 业务软件 | 待填写 | 待填写 | |

## 5. 真机验证场景（M1/M4）

1. 最小 rootfs 启动、登录、`dpkg --print-architecture` 为 `loong64`。
2. 安装/卸载本地构建的 .deb；APT 本地仓库可用。
3. 网络：DHCP/静态地址、SSH、DNS、时间同步。
4. 存储：SATA/NVMe/RAID 读写、挂载、重启后持久化。
5. 压力：CPU/内存/磁盘/网络并发；至少 24–72 小时稳定性观察（M4 生产验证）。
6. 故障恢复：断电重启、文件系统检查、回滚/重装。
7. 升级：从 M1 最小 rootfs 升级到 M2/M3 包集合，验证依赖和回滚。
8. 硬件兼容性报告：逐项记录型号、固件、内核、驱动、结果和日志。

> 结论：**QEMU 启动成功不能判定服务器兼容。** 必须在目标龙芯机器上测试安装、重启、
> 网络、磁盘 I/O、故障恢复和压力场景。

## 6. 参考实现与数据

- Debian loong64 已具备 `grub-efi-loong64`、`linux-image-loong64`、`systemd-boot`，
  可作为启动链打包参考（不能直接复用其二进制）。
- Debian wiki 硬件探测：LS3A5000-7A2000、LS3A6000-7A2000。
- 当前 Ubuntu Noble 官方镜像列表（2026-12-26 访问）没有 loong64：
  <https://cdimage.ubuntu.com/ubuntu/releases/24.04.5/release/>。
- Ubuntu Noble Release 架构列表：<http://archive.ubuntu.com/ubuntu/dists/noble/Release>。
