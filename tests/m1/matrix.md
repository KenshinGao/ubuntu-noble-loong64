# M1 真机测试矩阵（启动 / 网络 / 存储 / 重启 / 压力 / 故障恢复 / 升级回滚）

> 维护者：`qa-hw-eng`
> 状态：**矩阵已设计，尚未在真机执行。所有真机结论均标记为“未在真机验证”。**
> 更新时间：2026-12-26
> 适用：目标龙芯服务器 + M1 最小 Noble Loong64 rootfs（真实硬件，不是 QEMU user-mode）。

## 0. 使用说明

- 每项包含：步骤、**通过标准**、必须收集的日志、破坏性/前置条件。
- 通过标准中的阈值是 M1 建议值；如硬件规格不同，应在报告中记录并说明调整原因。
- `M1` 表示 M1 阶段应执行；`M4` 表示生产/长期验证阶段执行；两者都要做的项标 `M1/M4`。
- 任何一项没有日志证据，不能记为 PASS。
- 破坏性测试（写测试盘、RAID 移除、断电、固件升级）必须：
  1. 使用专门的测试盘/测试分区/一次性 rootfs；
  2. 事先备份或快照；
  3. 得到 `lead` 和用户的明确同意；
  4. 记录恢复步骤。
- 真机未执行时报告填写 `未在真机验证` 或 `BLOCKED`，不得写 PASS。

## 1. 通用前置条件

- 已用 `scripts/test/collect-hardware.sh` 完成硬件信息采集，并填写
  `docs/work/qa-hardware.md`（CPU/步进、内存/ECC、主板、固件、磁盘、RAID、网卡、BMC、当前系统）。
- 已记录目标机的串口/USB 控制台和 BMC 访问方式；串口日志可保存到文件。
- 已记录本次测试的 rootfs/kernel 版本、构建 ID（`/etc/os-release`、`uname -r`、
  内核包版本、rootfs 镜像/目录的 SHA256）。
- 有可回退的旧系统/旧 rootfs 或镜像；有本地控制台，避免网络配置错误导致失联。
- 测试前保存 `dmesg`、`ip addr`、`lsblk`、`df -h`、`dpkg -l` 等基线。
- 测试盘数据可丢弃；生产盘不参与破坏性测试。

## 2. 启动（B）

| ID | 测试 | 步骤 | 通过标准 | 日志/证据 | 级别 |
|---|---|---|---|---|---|
| B1 | 固件/UEFI 启动入口 | 开机进入固件设置，记录版本；`efibootmgr -v`；挂载 ESP 检查 `/boot/efi/EFI` | 固件识别 ESP 和启动项；`efibootmgr` 可见目标条目；Secure Boot 状态明确；固件版本/日期已记录 | `firmware-*.txt`、`efibootmgr-v.txt`、ESP 文件列表、固件界面照片/串口日志 | M1 |
| B2 | 内核启动到用户空间 | 用 6.8 loong64 内核 + 目标 rootfs 冷启动；记录串口全量日志；启动后 `dmesg`、`journalctl -k -b` | 到达 init/userspace；无 kernel panic/oops；根文件系统挂载成功；存储和网卡驱动有 probe 记录；`uname -r` 与构建一致 | `boot-serial.txt`、`dmesg.txt`、`journalctl-k.txt`、`uname.txt` | M1 |
| B3 | init 完成 | `cat /proc/1/comm`；`systemctl is-system-running`；`systemctl --failed`（若 systemd）；记录非 systemd init 的状态 | `running` 或仅 `degraded` 且有已记录的非关键单元；关键单元无 failed | `init.txt`、`systemctl-failed.txt`、`journal-errors.txt` | M1 |
| B4 | 串口/本地控制台 | 串口登录、本地键盘/显示器登录各一次；确认 boot log 可采集 | 至少一种控制台可登录并执行命令；串口日志可保存；记录设备名（如 `ttyS0`） | `console-login.txt`、`boot-serial.txt`、`tty.txt` | M1 |
| B5 | 最小 rootfs 身份 | 登录后运行 `cat /etc/os-release`、`uname -m`、`dpkg --print-architecture`、`sh -c 'echo ok'` | `PRETTY_NAME` 为 Ubuntu Noble；`uname -m=loongarch64`；`dpkg --print-architecture=loong64`；shell 可用 | `b5-identity.txt` | M1 |
| B6 | 关键驱动/固件 | `lsmod`；`dmesg \| grep -i firmware`；检查存储/NIC/BMC 驱动；`modinfo` | 根存储、至少一块网卡、BMC（如存在）驱动加载；无阻断启动的 missing firmware；非关键缺失已记录 | `lsmod.txt`、`dmesg-firmware.txt`、`lspci-nnk.txt` | M1 |
| B7 | 启动时间 | 记录上电到登录提示的时间；冷启动 3 次、热重启 2 次 | 所有运行均能在 180 秒内到达登录提示（目标值；记录实测）；无超时/卡死 | `boot-times.tsv`、串口时间戳 | M1 |
| B8 | 启动参数/根设备 | 检查 `/proc/cmdline`、`root=`、`initrd`；确认 root 设备与 `blkid`/`lsblk` 一致 | 命令行、根设备、initramfs 记录完整；重启后一致 | `cmdline.txt`、`blkid.txt`、`lsblk.txt` | M1 |
| B9 | QEMU system 启动（可选） | 用 QEMU system 模式启动同一内核/rootfs | 仅作内核/启动链预演；**不能替代真机**；报告注明 | `qemu-system-*.log` | M1 可选 |

## 3. 网络（N）

| ID | 测试 | 步骤 | 通过标准 | 日志/证据 | 级别 |
|---|---|---|---|---|---|
| N1 | 网卡识别与链路 | `ip -br link`；`ethtool <if>`；`ethtool -i <if>`；`lspci -nnk`；`lsmod` | 预期网卡全部出现；驱动加载；链路 UP，速率/双工符合硬件规格（或记录协商值） | `ip-link.txt`、`ethtool-*.txt`、`lspci-net.txt` | M1 |
| N2 | DHCP | 在测试网卡启用 DHCP（NetworkManager/networkd/dhclient 按系统）；`ip addr`、`ip route`；ping 网关 100 包 | 获得 IPv4 地址和默认路由；网关 100 包 0% 丢包 | `dhcp.txt`、`ip-addr.txt`、`ping-gw.txt` | M1 |
| N3 | 静态地址 | 配置静态 IP/掩码/网关（测试网段或备用接口）；重启后验证持久化 | 重启后地址/路由仍在；能到达网关；配置文件可回退 | `static-ip.txt`、`ip-addr-after-reboot.txt` | M1 |
| N4 | DNS | 配置内网/公共测试域名解析；`getent hosts <name>` 10 次；检查 `/etc/resolv.conf` | 10/10 解析成功（或记录失败原因）；resolv.conf 内容符合预期 | `dns.txt`、`resolv.conf`、`nsswitch.conf` | M1 |
| N5 | SSH | 从构建管理机用密钥登录：`ssh -o BatchMode=yes root@<ip> 'uname -m'`；保持会话 10 分钟 | 登录成功；输出 `loongarch64`；会话稳定；无主机密钥/权限错误 | `ssh.txt`、`sshd-journal.txt` | M1 |
| N6 | 时间同步 | 启动后等待 ≥10 分钟；`chronyc tracking` 或 `timedatectl show -p NTPSynchronized` | 达到同步状态；offset 在 100 ms 内（或记录实测）；时间可持久化 | `chrony.txt`、`timedatectl.txt` | M1 |
| N7 | 吞吐与错误计数 | `iperf3` 双向各 5 分钟（如可用）；前后 `ip -s link`；`ethtool -S`；dmesg | 无新增 RX/TX errors/drops；吞吐达到链路能力的 80% 以上（记录实测和工具缺失） | `iperf3.txt`、`ip-s-link-before/after.txt`、`ethtool-S.txt` | M4 |
| N8 | BMC/管理口 | `ipmitool mc info`、`lan print`、`fru print`；从跳板机 ping BMC IP；记录管理口链路 | BMC 响应；FRU 序列号与整机一致；管理口可达；访问方式记录 | `ipmitool-*.txt`、`bmc-ping.txt` | M1（如有 BMC） |
| N9 | Bond/VLAN/MTU | 按业务需求配置；重启验证；iperf3 | 配置生效且重启持久；无错误；记录配置 | `network-config.txt`、`iperf3.txt` | M4 |

## 4. 存储（S）

| ID | 测试 | 步骤 | 通过标准 | 日志/证据 | 级别 |
|---|---|---|---|---|---|
| S1 | 磁盘/NVMe 识别 | `lsblk -a -o ...`；`nvme list`；`lspci -nnk`；`dmesg` | 预期全部磁盘/NVMe 出现；型号/序列号正确；无 probe 失败；缺失项已解释 | `lsblk.txt`、`nvme-list.txt`、`lspci-storage.txt`、`dmesg-storage.txt` | M1 |
| S2 | 文件系统创建/挂载 | **仅测试盘/测试分区**：`mkfs.ext4`、挂载、`df -hT`、`findmnt` | 创建和挂载成功；无 I/O error；卸载/重新挂载正常 | `mkfs.txt`、`mount.txt`、`df.txt` | M1（破坏性：测试盘） |
| S3 | 读写与校验 | 测试盘 `dd if=/dev/zero of=... bs=1M count=1024 conv=fsync`；`sha256sum` 比对；`fio` 可选；记录前后 SMART | 校验和一致；无 I/O error；SMART 无新增 Reallocated/Media errors | `dd.txt`、`sha256.txt`、`smart-before/after.txt` | M1（30–60 分钟） |
| S4 | fstab 持久化 | 用 UUID 写 `/etc/fstab`；重启；检查挂载和测试文件 | 重启后自动挂载；文件校验和不变；启动无失败单元 | `fstab.txt`、`mount-after-reboot.txt`、`boot-serial.txt` | M1 |
| S5 | RAID/HBA | `cat /proc/mdstat`；`mdadm --detail`；硬件 RAID 只读厂商查询；在测试卷上读写校验 | 阵列/卷非 degraded；读写校验通过；控制器/固件/RAID 级别已记录；无新增错误 | `mdstat.txt`、`mdadm.txt`、`raid-vendor.txt`、`smart.txt` | M1（如存在）；重建测试 M4 |
| S6 | SMART/NVMe 健康 | `smartctl -a`（每块盘）；`nvme smart-log`；记录关键字段 | 健康状态 PASSED/healthy；无介质错误；磨损/温度在阈值内（记录值） | `smartctl-<dev>.txt`、`nvme-smart.txt` | M1 |
| S7 | initramfs 驱动 | 使用目标存储启动；检查 initramfs 是否含必要模块（`lsinitramfs`）；`dmesg` | 目标 root 盘可在 initramfs 下挂载；所需驱动存在；无关键 missing firmware | `lsinitramfs.txt`、`boot-serial.txt`、`dmesg.txt` | M1 |
| S8 | 热插拔/错误注入 | M4：测试盘热插拔/注入 I/O 错误（仅在一次性环境） | 系统可恢复；无数据静默损坏；恢复/降级行为有记录 | `dmesg.txt`、`smart.txt`、`recovery.md` | M4 |
| S9 | Multipath/多路径 | 如使用 SAN/多路径，`multipath -ll`；故障路径测试 | 路径正常；单路径故障后仍可读写（或记录不支持） | `multipath.txt` | M4 |
| S10 | 分区表/ESP | `parted -l`/`sfdisk -l`；确认 ESP 大小和文件系统；`efibootmgr` | ESP 存在且可访问；分区表符合设计；B1 启动项有效 | `parted.txt`、`lsblk.txt`、`efibootmgr.txt` | M1 |

## 5. 重启（R）

| ID | 测试 | 步骤 | 通过标准 | 日志/证据 | 级别 |
|---|---|---|---|---|---|
| R1 | 热重启 5 次 | `reboot` 5 次；每次等待登录并记录时间；检查 dmesg/journal/挂载 | 5/5 到达登录；无 panic/oops；无 fs error；根文件系统可写；网络恢复 | `reboot-log.txt`、每次 `dmesg.txt`、`boot-times.tsv` | M1 |
| R2 | 冷启动 5 次 | 断电 30 秒后上电 5 次；每次检查登录、存储、网络 | 5/5 启动成功；磁盘/网卡识别一致；无 fs error | 同上 | M1 |
| R3 | 连续重启 20 次 | 脚本循环 20 次冷/热重启；记录每次时间与失败 | 20/20 成功；无累计错误；时间稳定（M4 可做 50 次） | `reboot-loop.tsv`、`dmesg-*.txt` | M4（M1 可做 5 次） |
| R4 | 断电恢复 | 空闲时硬断电 5 次；M4 在测试盘写入时断电 | 每次可启动；文件系统恢复/fsck 无不可恢复错误；数据按预期（测试数据允许丢失，但需记录） | `power-loss-*.txt`、`fsck.txt`、`dmesg.txt` | M1（空闲）；M4（写入中） |
| R5 | BMC 电源循环 | `ipmitool power cycle`（BMC 可用时）2 次；串口记录 | 电源循环成功；系统启动到登录；无残留错误 | `ipmi-power.txt`、`boot-serial.txt` | M1（如有 BMC） |

## 6. 压力（P）

| ID | 测试 | 步骤 | 通过标准 | 日志/证据 | 级别 |
|---|---|---|---|---|---|
| P1 | CPU 压力 | `stress-ng --cpu $(nproc) --timeout 3600`（M1 60 分钟；M4 24 小时）；监控温度/频率 | 无 kernel oops/MCE/ECC UE；无热关机；温度低于厂商阈值；降频有记录 | `stress-cpu.txt`、`sensors.txt`、`dmesg.txt`、`edac.txt` | M1（60 分钟）；M4（24h） |
| P2 | 内存压力 | `stress-ng --vm N --vm-bytes 80% --timeout 3600`；观察 OOM/ECC | 无 ECC UE；无 kernel oops；OOM 仅在预期范围内或未发生 | `stress-mem.txt`、`dmesg.txt`、`edac.txt` | M1（60 分钟）；M4（24h） |
| P3 | 磁盘压力 | 测试盘 `fio` 顺序/随机读写 60 分钟；前后 SMART；校验和 | 无 I/O error；数据校验一致；无新增介质错误；温度正常 | `fio.txt`、`smart-*.txt`、`dmesg.txt` | M1（60 分钟）；M4（24h） |
| P4 | 网络+存储并发 | iperf3 + fio + CPU 并发 2 小时 | 无错误/丢包；无 OOM；内核无告警；服务可用 | `stress-concurrent.txt` 各工具输出 | M4 |
| P5 | 温度/ECC/RAS | 压力期间每 60 秒采 `sensors`、EDAC counter、`ipmitool sdr`（如可用） | 无 ECC UE；CE 增长率有记录且低于阈值；无 thermal trip | `thermal-*.txt`、`edac-*.txt`、`ipmi-sdr.txt` | M1（60 分钟）；M4（72h） |
| P6 | 24–72 小时 soak | 服务器持续运行；周期检查服务/日志/内存泄漏/磁盘 | 无重启、无 kernel error、无 OOM、无 ECC UE；业务探针持续成功 | `soak-*.txt`、`dmesg.txt`、`free.txt`、`smart.txt` | M4 |

## 7. 故障恢复（F）

| ID | 测试 | 步骤 | 通过标准 | 日志/证据 | 级别 |
|---|---|---|---|---|---|
| F1 | 断电恢复 | 同 R4；另记录恢复后 `fsck`/journal 状态 | 系统可启动；恢复过程有记录；无不可恢复损坏 | `power-loss.txt`、`fsck.txt` | M1 |
| F2 | 文件系统损坏 | **仅测试镜像/测试盘**：用 `dd`/`debugfs` 制造可恢复损坏；运行 `fsck -y`；挂载检查 | 可修复并启动，或明确记录不可恢复点和恢复步骤（测试数据可丢） | `fsck.txt`、`dmesg.txt` | M1（测试盘）；M4 |
| F3 | 启动失败回退 | 临时重命名内核/启动项；从备用启动项或 ESP 救援启动；恢复原状 | 能通过固件启动菜单/备用条目恢复到可用系统；步骤可重复 | `boot-recovery.txt`、`efibootmgr.txt`、`boot-serial.txt` | M1 |
| F4 | RAID 盘故障 | M4：移除测试 RAID 成员盘；观察降级；重新加盘/重建；校验数据 | 系统保持可用；阵列状态/重建结果记录；测试数据校验通过 | `mdstat.txt`、`mdadm.txt`、`dmesg.txt` | M4 |
| F5 | 网络配置错误 | 故意配置错误 IP/网关（保留串口/本地控制台）；用控制台恢复 | 能通过本地/串口恢复网络；恢复后连通；步骤记录 | `network-recovery.txt`、`ip-addr.txt` | M1（测试接口） |
| F6 | 备份/恢复 | 对测试 rootfs/关键数据做 tar/镜像备份；清空；恢复；校验 | 恢复后系统可启动或数据校验一致；恢复时间记录 | `backup-restore.txt`、`sha256.txt` | M4（M1 可做数据级） |
| F7 | BMC 恢复 | 通过 BMC 重置/电源循环；检查串口和系统 | 可恢复访问和启动；步骤记录 | `bmc-recovery.txt` | M1（如有 BMC） |

## 8. 升级/回滚（U）

| ID | 测试 | 步骤 | 通过标准 | 日志/证据 | 级别 |
|---|---|---|---|---|---|
| U1 | 本地 `.deb` 安装/卸载 | 在一次性 rootfs 上 `dpkg -i <test.deb>`；检查文件/版本；`dpkg -r <pkg>`/`dpkg -P`；`dpkg -l` | 安装/卸载 RC=0；文件/状态正确；无残留依赖阻塞（或记录） | `dpkg-install.txt`、`dpkg-remove.txt`、`dpkg-l.txt` | M1 |
| U2 | 本地 APT 仓库 | 配置本地 `file://` 或内网 HTTP 仓库；`apt update`；`apt install <pkg>`；`apt remove --purge` | 仓库可更新；安装/卸载成功；依赖正确；签名/trusted 状态记录（M1 可 unsigned 仅测试） | `apt-update.txt`、`apt-install.txt`、`sources.list` | M1 |
| U3 | 升级到下一阶段集合 | 从 M1 rootfs 升级到 M2/M3 指定包集合；`apt upgrade`；重启 | 无 held broken packages；重启成功；服务可用；版本符合计划 | `apt-upgrade.txt`、`dpkg-l.txt`、`boot-serial.txt` | M2 |
| U4 | 内核升级与回滚 | 安装新内核包，更新启动项，重启；从旧内核启动项回退 | 新内核可启动；旧内核仍可启动；启动菜单/`efibootmgr` 正确 | `kernel-upgrade.txt`、`efibootmgr.txt`、`boot-serial.txt` | M2 |
| U5 | 引导器/固件升级 | M4：按厂商流程升级 GRUB/固件；准备恢复手段 | 升级后启动成功；版本正确；有回退方案并验证 | `firmware-upgrade.txt`、`boot-serial.txt` | M4（高风险） |
| U6 | 快照/回滚 | 升级前对 rootfs/镜像做快照或 tar；失败后恢复；校验 | 回滚后系统可启动，数据/版本回到基线；耗时记录 | `snapshot.txt`、`rollback.txt`、`sha256.txt` | M1（基本）/M4（完整） |
| U7 | 依赖失败恢复 | 模拟依赖缺失/半安装；`apt-get -f install`、`dpkg --configure -a` | 能恢复到一致状态或按预案回滚；过程记录 | `apt-fix.txt` | M2 |

## 9. 日志收集与报告格式

### 9.1 每次运行的目录结构

```
tests/artifacts/<run-id>/
├── run.env                         # 时间、操作者、主机、rootfs/kernel 版本、备注
├── hardware-report.md              # collect-hardware.sh 输出
├── hardware-raw/                   # collect-hardware.sh 的 raw/
├── qemu/
│   ├── qemu-smoke.log
│   └── results.tsv
├── boot/
│   ├── boot-serial.txt
│   ├── dmesg.txt
│   ├── journalctl-k.txt
│   ├── lsmod.txt
│   ├── lspci-nnk.txt
│   └── boot-times.tsv
├── network/
│   ├── ip-link.txt
│   ├── ip-addr.txt
│   ├── ip-route.txt
│   ├── ethtool-*.txt
│   ├── ping-gw.txt
│   ├── dns.txt
│   ├── ssh.txt
│   └── chrony.txt
├── storage/
│   ├── lsblk.txt
│   ├── nvme-list.txt
│   ├── smart-*.txt
│   ├── dd.txt
│   ├── sha256.txt
│   ├── mdstat.txt
│   └── fstab.txt
├── reboot/
│   ├── reboot-loop.tsv
│   └── power-loss-*.txt
├── stress/
│   ├── stress-cpu.txt
│   ├── stress-mem.txt
│   ├── fio.txt
│   └── thermal-*.txt
├── recovery/
│   ├── fsck.txt
│   ├── boot-recovery.txt
│   └── network-recovery.txt
├── upgrade/
│   ├── dpkg-install.txt
│   ├── dpkg-remove.txt
│   ├── apt-update.txt
│   ├── apt-upgrade.txt
│   └── rollback.txt
├── cases.tsv                       # ID、状态、摘要、证据文件、备注
├── report.md                       # 按 tests/templates/m1-report.md 填写
└── manifest.sha256                 # 所有产物的 SHA256
```

### 9.2 命名与校验

- `run-id`：`m1-<UTC>-<主机名>`，例如 `m1-20261226T140000Z-3c6000-01`。
- 文件名只使用 `[A-Za-z0-9._-]`；命令输出以文本保存；二进制镜像单独存放并在 `run.env`
  中记录路径和 SHA256。
- 每次测试后生成校验和：

```bash
cd tests/artifacts/<run-id>
find . -type f ! -name manifest.sha256 -print0 | sort -z | xargs -0 sha256sum > manifest.sha256
```

- 大文件（完整磁盘镜像、core dump、完整 `.deb` 仓库）不提交 Git；在 `run.env` 记录指针和
  SHA256。

### 9.3 `cases.tsv` 字段

```text
id	status	detail	evidence	notes
B1	PASS	firmware 1.03, ESP present	boot/firmware.txt; boot/efibootmgr.txt	...
R1	未在真机验证	not executed	-	blocked: hardware not powered
```

状态取值：`PASS` / `FAIL` / `SKIP` / `BLOCKED` / `未在真机验证`。

### 9.4 报告格式（`report.md`）

报告必须包含：

1. 抬头：run-id、日期、操作者、目标机（主机名、序列号、CPU、主板、固件、当前系统）、
   测试根文件系统/内核版本、测试类型（QEMU user-mode / 真机 / chroot）。
2. 环境基线：`/etc/os-release`、`uname -a`、`dpkg --print-architecture`、
   已安装包快照（`dpkg-query -W`）、网络/存储基线。
3. 结果表：`ID | 状态 | 证据 | 备注`。
4. 缺陷列表：缺陷 ID、严重级别、复现步骤、日志路径、是否阻塞 M1。
5. 未通过/未执行项清单及原因（尤其 `未在真机验证`）。
6. 硬件差异与缺失驱动/固件（来自硬件采集和 `dmesg`）。
7. 结论：M1 是否满足退出条件；明确声明哪些项只是 QEMU 结果。
8. 附件：`manifest.sha256`、关键日志路径。

推荐直接复制 `tests/templates/m1-report.md`。

## 10. M1 建议必做集合

- 启动：B1–B8。
- 网络：N1–N6、N8（如有 BMC）。
- 存储：S1–S7、S10（S2/S3 仅测试盘）。
- 重启：R1、R2、R4（空闲断电）、R5（如有 BMC）。
- 压力：P1–P3 各 60 分钟烟雾、P5 持续监控。
- 故障恢复：F1、F3、F5、F7（如有 BMC）。
- 升级/回滚：U1、U2、U6（基本）。
- QEMU：Q1–Q7；rootfs 就绪后 Q8–Q14。

M4 再加入：24–72 小时 soak、RAID 重建、写入中断电、固件升级、性能/吞吐门槛和长期监控。

## 11. 当前状态

| 类别 | 状态 |
|---|---|
| 启动 B1–B9 | **未在真机验证**；无真机启动记录 |
| 网络 N1–N9 | **未在真机验证** |
| 存储 S1–S10 | **未在真机验证** |
| 重启 R1–R5 | **未在真机验证** |
| 压力 P1–P6 | **未在真机验证** |
| 故障恢复 F1–F7 | **未在真机验证** |
| 升级/回滚 U1–U7 | **未在真机验证** |
| QEMU user-mode Q1–Q7 | 已在 x86_64 宿主 PASS（见 `tests/m1/evidence/`） |
| QEMU/rootfs Q8–Q14 | SKIP（rootfs 未构建） |

**在所有真机测试完成前，M1 真机验收为“未完成”，不能因为 QEMU 通过而降级为通过。**
