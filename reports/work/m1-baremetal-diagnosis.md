# M1-baremetal 真机 kexec “无结果文件” 诊断（2026-12-27，只读分析）

> 状态：**M1-baremetal 未通过（NOT PASSED）**。本报告只做本地只读分析；未 SSH/访问测试机、未执行
> `kexec`/重启/电源操作、未改宿主配置、未改文档/代码、未删除数据。唯一写入文件是本报告。
> 最新用户约束优先：**不得使用 BMC/SOL/LAN，不提出任何 BMC 远程电源/串口建议；测试机健康，
> 后续只做 QEMU 验证，或等物理串口/显示器可用后再考虑真机重试。**
> 报告路径：`reports/work/m1-baremetal-diagnosis.md`

---

## 0. 结论摘要

1. **没有证据表明 6.8 目标内核在真机上运行到了本项目的 init**：真机恢复后
   `/boot/m1-baremetal-result.txt` 不存在（`reports/work/m1-baremetal-after-reset-probe.log:7-12`），
   且 16:03–约 16:20 之间没有自动重启回 openEuler。结果文件缺失 + 无自动回退是首要事实。
2. **最可能的具体机制（按本地源码/配置可验证程度排序）：kexec 启动 6.8 内核时 KASLR 仍然开启，
   内核自解压/重定位窗口从“内核镜像末尾”开始，而 kexec-tools 通常把 initrd 就放在内核镜像末尾；
   重定位后的内核会覆盖 initrd，导致 initramfs 损坏、`/m1-baremetal-init` 无法执行。**
   - 目标 6.8 构建：`CONFIG_RELOCATABLE=y`、`CONFIG_RANDOMIZE_BASE=y`、
     `RANDOMIZE_BASE_MAX_OFFSET=0x01000000`（16 MiB）。
   - `arch/loongarch/kernel/relocate.c:114-163`：只有命令行为 `nokaslr` 或包含 **`kexec_file`**
     时才禁用 KASLR；`kexec -l`（`kexec_load` syscall）的 LoongArch cmdline 前缀是 `"kexec "`，
     不是 `"kexec_file"`，因此 KASLR **不会被禁用**。
   - KASLR 重定位目标物理地址：`0x200000 + random_offset`，其中
     `random_offset ∈ [0x1c30000, 0x2c20000]`（当随机值小于 `kernel_length` 时会加上
     `ALIGN(kernel_length,0xffff)=0x1c30000`），即重定位内核从 **0x1e30000** 起写到最多约
     **0x4a41d98**（依据本地 vmlinux：`_text=0x9000000000200000`、`_end=0x9000000001e30000`、
     `kernel_length=0x1c30000`）。
   - 上游 kexec-tools LoongArch（v2.0.26 源码）在 `loongarch_load_other_segments()` 中把
     `initrd_min` 设为 `kernel_segment + image_size = 0x1e30000`，并且旧实现是自下而上（bottom-up）
     的 `add_buffer`；这与 KASLR 重定位起始地址完全重合。上游 2025/2026 年已有明确修复：
     “Change initrd allocation to top-down”“Avoid initrd overlap during kernel relocation”
     等（见 §7 外部参考）。6.8.12 本地源码没有这些修复。
   - **QEMU 测试为何没有暴露**：QEMU 9.1 direct boot 在 `hw/loongarch/boot.c:192-207` 把 initrd
     放在 `ROUND_UP(kernel_high + 4*kernel_size, 64KiB)`（约 138–142 MiB 处），远高于被重定位
     内核的最大结束地址（约 74 MiB），所以 QEMU 即使 KASLR 开启也安全；而 kexec-tools 的
     initrd 紧贴内核末尾（低地址），正好落在重定位破坏窗口里。这是 QEMU 通过、真机 kexec 失败的
     关键差异。
   - **必须保留的限定条件**：上游 kexec-tools 对 initrd 调用 `slurp_decompress_file()`。本地 84 MiB
     的 `m1-baremetal-initramfs.cpio.gz` 解压后是 **260,947,968 bytes（约 249 MiB）**；主机第一段
     System RAM（0x200000–0xee00000，约 236 MiB）在内核之后只剩约 204 MiB，放不下 249 MiB。
     若测试机上的 kexec-tools 确实解压了 gzip 并把 249 MiB initrd 放到下一段 RAM（≥0x90400000），
     则这个具体重叠不会发生。**测试机 kexec-tools 是 openEuler 2.0.23-12.oe2203 的回移版本，
     其是否解压/是否 bottom-up 没有在本地日志中记录**（见 §2 未知项）。所以该机制“高概率但带条件”，
     需要在 QEMU/后续串口证据中最终确认；`nokaslr` 是最小且无副作用的规避手段。
3. **第二类可能：目标内核没有执行到本项目 init 的其他早期启动失败**（kexec cmdline/initrd
   交接未被 6.8 正确接收；或 6.8 在 3C5000/LS7A2000/ACPI/16 核/64 GiB 的真实硬件上早期挂起）。
   - 主机（openEuler 5.10.0-60.116.0.143）`CONFIG_KEXEC=y`、`CONFIG_KEXEC_CORE=y`，无
     `CONFIG_KEXEC_FILE`；目标 6.8 也是 `CONFIG_KEXEC=y`/`KEXEC_CORE=y`、无 `KEXEC_FILE`，
     所以本次确实是 `kexec_load` 路径。
   - 6.8 目标 `CONFIG_PANIC_TIMEOUT=0`；`panic=10` 只在 cmdline 解析后生效。早期启动挂起/早期
     panic（还没解析 cmdline）、cmdline 未交付、或 kexec 目标上的重启路径失败，都会表现为
     “真机永不回网、必须手动复位”。
   - QEMU 只验证了 `-machine virt -cpu la464 -accel tcg -m 2G -smp 1`、ACPI disabled（日志
     `reports/work/m1-baremetal-qemu.log:14`）、virtio 结果盘 `/dev/vda`；真机是 3C5000、
     16 核、64 GiB、UEFI/ACPI、LS2C50C2、SATA 控制器 0014:7a18、结果盘 `/dev/sda2`。
     这套 ACPI/SMP/SATA 真实路径未被任何本地运行覆盖。
   - 上游/外部资料显示 LoongArch kexec 的旧/新启动接口存在兼容性差异（openEuler 曾有
     “LoongArch: kexec: Add compatibility with old interfaces” 提交）；测试机 5.10 内核与
     回移 kexec-tools 2.0.23-12 对 6.8 目标的 fw_arg0/1/2、cmdline、initrd= 实际交付内容
     未在日志中验证。
4. **结果设备/挂载类问题（`/dev/sda2`、SATA、devtmpfs）排第三，而不是首选**：
   - 真机 `/dev/sda2` 确实是 1 GiB ext4、UUID `76bc6db5-8383-4978-99c3-48649fc36674`、挂载
     `/boot`（`reports/work/hardware-loongson-20261227/raw/lsblk.txt`、`blkid.txt`）；init 的默认
     `/dev/sda2` 与手动传参一致。
   - 目标 6.8 配置内有 `SATA_AHCI=y`、`SCSI=y`、`BLK_DEV_SD=y`、`EXT4_FS=y`、`DEVTMPFS=y`、
     `DEVTMPFS_MOUNT=y`；AHCI 通用 class 表匹配 0x010601，真机 0014:7a18 的 BAR5 已被主机
     分配到 `0xe0036200000`（`.../raw/dmesg.txt:262-263,346`），所以理论上应能探测为 `sda`。
   - 但 QEMU 测试只用了 virtio `/dev/vda`（`qemu-m1-baremetal.sh:55,58`），**从未测试**
     `/dev/sda2`、SATA/AHCI、真实 ACPI 中断路由或结果分区的可写挂载。若 init 真的运行但挂载失败，
     结果文件自然不会写入；不过该 init 之后仍会调用 `reboot(RB_AUTOBOOT)`，因此单靠挂载失败
     不能解释“主机 17 分钟不回来”，需要叠加“重启路径也失败”或“更早阶段已挂”。
5. **当前 init 的证据设计有缺陷**（这会放大“无结果”的不可判定性，下一版必须修）：
   - `M1_BAREMETAL_START`、`RESULT_DEV`、`UID` 在 `result_fd` 打开之前写出
     （`scripts/test/m1-baremetal-init.c:171-187`），只进 `/dev/console`(=ttyS0)，**不进入结果文件**；
     已确认 QEMU 结果文件从 `M1_BAREMETAL_RESULT_FILE` 开始，不含 START。
   - 只有结束时才 `fsync(result_fd)` + `close()`（`:216-221`）；若中途挂起或手动断电，已写内容可能
     丢失/文件不存在。
   - `M1_BAREMETAL_REBOOT=RB_AUTOBOOT` 在 `result_fd` 关闭之后才写（`:222-223`），所以**结果文件
     不可能包含 REBOOT 标记**；`docs/work/m1-baremetal.md` 要求核对结果文件里的 REBOOT 标记按当前
     代码不可满足（该文档修复不在本任务范围，提交给 lead）。
   - `devpts` 挂载先 `mkdir("/dev/pts")` 再 `mount("devtmpfs","/dev")`，devtmpfs 覆盖后 `/dev/pts`
     消失，日志出现 `M1_BAREMETAL_MOUNT_WARN target=/dev/pts ... errno=2`
     （`m1-baremetal-qemu.log:241`）；不致命但是明确的顺序 bug。
   - 结果设备没有等待/重试/回退；`m1.result_dev` 解析失败才用默认 `/dev/sda2`；默认路径未被 QEMU 覆盖。
   - QEMU 脚本在 `M1_BAREMETAL_DONE` 后 2 秒就 `kill` QEMU（`qemu-m1-baremetal.sh:61-76`），成功
     条件不检查 `reboot: Restarting system` 或真实重启（`:85-91`）；因此“QEMU 通过”并没有验证
     重启回宿主，更不是真机验收。

**M1-baremetal 现状：未通过。** 本地 QEMU `M1_BAREMETAL_QEMU_OK` 仅证明“QEMU direct boot 下
initramfs 含 init、init 能写结果、能跑 gcc”这条软件路径；不证明 kexec 路径、不证明真实
3C5000/LS7A2000 硬件、不证明自动回退。M1-vm（即使跑在测试机上的 TCG VM）通过也不能替代
M1-baremetal 最终验收（`docs/decisions/0005-openeuler-server-and-m1-acceptance.md:91-101`）。

---

## 1. 范围与方法

- 本地只读检查：
  - `docs/work/m1-baremetal.md`、`docs/decisions/0004-*.md`、`0005-*.md`、`docs/handoff.md`、
    `docs/m1-status.md`、`README.md`（仅提取与本试验相关事实）。
  - `scripts/test/m1-baremetal-init.c`、`scripts/test/build-m1-baremetal-initramfs.sh`、
    `scripts/test/qemu-m1-baremetal.sh`。
  - `reports/work/m1-baremetal-*.log`、`m1-baremetal-qemu-result.txt`、
    `reports/work/hardware-loongson-20261227/`（硬件/内核配置/磁盘/BMC 只读采集）。
  - 目标内核 6.8 源码树与构建产物：
    `data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/`
    （`arch/loongarch/kernel/{env.c,setup.c,machine_kexec.c,relocate.c,relocate_kernel.S,head.S}`、
    `init/{do_mounts_initrd.c,initramfs.c}`、`kernel/panic.c`、
    `arch/loongarch/Kconfig`、`build-loong64-draft/.config`、`build-loong64-draft/vmlinux`）。
  - QEMU 9.1 源码：`data/processed/qemu-9.1-src/hw/loongarch/boot.c`。
- 外部只读资料仅用于交叉核对已知 LoongArch kexec/KASLR/initrd 机制，均列在 §7；它们不是
  测试机的本地证据，明确标注为外部资料。
- **未做**：未访问测试机、未 SSH、未执行任何远程命令、未执行 `kexec -l/-u/-e`、未重启/断电、
  未挂载或修改宿主/测试机磁盘、未改任何代码/脚本/文档/配置、未删除数据、未用 BMC/SOL/LAN。
- 最新用户指示：测试机健康；后续只用 QEMU 验证，或在物理串口/显示器可用后再做真机重试；
  **禁止 BMC/SOL/LAN**。本报告不包含任何 BMC/SOL/LAN 操作或建议。

---

## 2. 时间线与精确证据（已知 / 未知）

### 2.1 本地构建与 QEMU（已知）

| 时间（+08:00） | 事件 | 证据 |
|---|---|---|
| 2026-12-27 16:02 | 交叉构建静态 init 与 W3 全量 initramfs | `reports/work/m1-baremetal-initramfs.log` |
| — | init 691,184 bytes；SHA256 `07565ec386c83a0b0cae2759a07549b221a48beb4d01ab72de93b63b1ecd30d3` | `data/processed/m1-baremetal-init`；本地实测 |
| — | initramfs 88,077,437 bytes（84 MiB）；SHA256 `91bd526cdaa1b2e0c4551f180411d26464699bd673c8066ac1710cddda9635a4`；解压后 cpio 260,947,968 bytes（249 MiB） | 本地实测；文档/构建日志 |
| 16:02:45 起 | QEMU 9.1 TCG 通过：`-machine virt -cpu la464 -accel tcg -m 2G -smp 1`，`-kernel vmlinux`，`-initrd <84MiB>`，`-append "console=ttyS0 rdinit=/m1-baremetal-init panic=10 m1.result_dev=/dev/vda"`，结果盘 virtio → `/dev/vda` | `reports/work/m1-baremetal-qemu.log:1-7,38,47-58,240-246,340-346`；`scripts/test/qemu-m1-baremetal.sh:47-58` |
| — | 内核 6.8.12；`Run /m1-baremetal-init as init process`；EXT4 挂载 `vda`；gcc-13/hello/DONE 出现；`reboot: Restarting system` 出现；QEMU 在 DONE 后 2 秒被脚本 `kill`（`qemu_rc=0`） | `m1-baremetal-qemu.log:240,245,332-342,343-346`；`qemu-m1-baremetal.sh:61-98` |
| — | **QEMU 未验证**：kexec、ACPI、16 核、64 GiB、真实 SATA/AHCI、`/dev/sda2`、默认结果设备、以及真正重启回 openEuler | 上述脚本与日志；`kernel-config.txt` |

目标 6.8 vmlinux（QEMU 使用）：`build-loong64-draft/vmlinux`，34,205,176 bytes，SHA256
`60232e5fea9c0bfc770d0cdbe78a5ea4f82592a9bf467dc5649e1c6d5a2290ee`（本地实测）。
QEMU 结果文件 `reports/work/m1-baremetal-qemu-result.txt` 存在，首行是
`M1_BAREMETAL_RESULT_FILE=...`，不含 START/REBOOT 标记。

### 2.2 真机 kexec 尝试（已知）

| 时间 | 事件 | 证据 / 已知性 |
|---|---|---|
| 16:03:26 | 上传 initramfs 到 `/home/m1-vm/artifacts/m1-baremetal-initramfs.cpio.gz`，远端 SHA256 与本地 `91bd526c…35a4` 一致（据记录） | `docs/work/m1-baremetal.md:52-53`；本地 SHA 一致 |
| — | 命令：`kexec -l /home/m1-vm/artifacts/vmlinux --initrd=... --append="console=ttyS0 rdinit=/m1-baremetal-init panic=10 m1.result_dev=/dev/sda2"`；文档记录 `kexec -l` rc=0、`kexec -u` rc=0 | `docs/work/m1-baremetal.md:54-55`；**触发日志只含 `kexec_load_rc=0`，不含 argv/stderr，也不含 `kexec -u`** |
| 16:03:26 | 触发 `kexec -e`；日志仅：`KEXEC_BAREMETAL_START`、`kexec_load_rc=0`、`KEXEC_EXEC_NOW`、`trigger_rc=124` | `reports/work/m1-baremetal-kexec-trigger.log:1-7`；**`kexec -e` 的完整 stdout/stderr、实际 cmdline、是否加载了 initrd 没有留存** |
| 16:03 后 | SSH 断开；主机不再响应 | 触发日志 `trigger_rc=124`；随后探测 |
| 16:12:13 | ping 2/2 丢包；`ip neigh` 为 `192.0.2.133 dev enp6s0 INCOMPLETE`；SSH `No route to host` | `reports/work/m1-baremetal-post-probe.log:1-14` |
| 16:03–16:12 | 轮询 60 次（sleep 3 + ssh timeout 6），`host_up=0` | `reports/work/m1-baremetal-kexec-wait.log:1-5` |
| — | 对 3 个 MAC 发 WoL，无恢复 | `reports/work/m1-baremetal-wol.log` |
| 约 16:20 | 用户手动现场 Reset/电源重启（据 lead 记录） | `docs/work/m1-baremetal.md` |
| 16:20:02 起 | 当前 openEuler boot 日志起点；16:22:52 探测主机已恢复，`Linux 5.10.0-60.116.0.143.oe2203.loongarch64 ... up 1 min` | `reports/work/m1-baremetal-after-reset-probe.log:3-6` |
| 恢复后 | **`/boot/m1-baremetal-result.txt` 不存在**；`grep` 标记也不存在；主机 cmdline 恢复为 openEuler 正常 cmdline（含 `root=/dev/mapper/openeuler-root ... console=tty0 ... rd_start=... rd_size=... initrd=0xec430000,0x173fb86`） | `m1-baremetal-after-reset-probe.log:7-14` |

### 2.3 主机与目标内核已知配置

**测试机（openEuler）**
- 内核 `5.10.0-60.116.0.143.oe2203.loongarch64`（2023-11-10 构建）；UEFI boot；CPU `Loongson-3C5000`，
  16 核，MemTotal 66,593,936 kB（约 63.5 GiB），board `LOONGSON Loongson-LS2C50C2`，BIOS
  `Loongson UEFI V4.1.0-stable202405 06/03/24`；boot mode UEFI，ACPI 启用（`summary.txt`、
  `raw/kernel-config.txt:299-317`、`dmesg.txt:1-120`）。
- 内核配置：`CONFIG_KEXEC=y`、`CONFIG_KEXEC_CORE=y`、`CONFIG_CRASH_DUMP=y`、
  `CONFIG_RELOCATABLE=y`、`# CONFIG_RANDOMIZE_BASE is not set`、`CONFIG_PANIC_TIMEOUT=0`、
  `CONFIG_PANIC_ON_OOPS=y`、`CONFIG_CMDLINE=""`/`CMDLINE_BOOTLOADER=y`、无 `CONFIG_KEXEC_FILE`
  （`raw/kernel-config.txt:299-317,484-485,7838-7840` 及全文检索；`KEXEC_FILE` 出现次数 0）。
- 已安装 `kexec-tools-2.0.23-12.oe2203.loongarch64`（`raw/rpm-qa.txt:489`）。上游 v2.0.23
  没有 `kexec/arch/loongarch/` 目录（外部核对）；说明测试机 kexec-tools 带有 openEuler/Loongson
  回移补丁，但其 LoongArch 实现细节（是否调用 `slurp_decompress_file`、initrd 分配方向、
  是否自动附加 `initrd=`）**未在本地留存**。
- 磁盘：`/dev/sda` 894.3G SATA，`sda1` 600M vfat ESP，`sda2` 1G ext4 挂载 `/boot`（UUID
  `76bc6db5-8383-4978-99c3-48649fc36674`），`sda3` 892.7G LVM2（`openeuler-root`/`swap`/`home`）；
  `raw/lsblk.txt`、`raw/blkid.txt`、`raw/fdisk-l.txt`。
- SATA 控制器：PCI `00:08.0` `[0014:7a18]` class `0x010601`，主机 5.10 使用 `ahci`，BAR5 分配
  `0xe0036200000`（`raw/dmesg.txt:262-263,346,605-608`）。主机 cmdline 携带 `console=tty0`；
  串口 `ttyS0` 位于 MMIO `0x1fe001e0`（`raw/dmesg.txt:580-585`）。

**目标 6.8 内核（`build-loong64-draft/.config`）**
- `CONFIG_KEXEC=y`、`CONFIG_KEXEC_CORE=y`（无 `KEXEC_FILE`）`:262-263`。
- `CONFIG_RELOCATABLE=y`、`CONFIG_RANDOMIZE_BASE=y`、
  `CONFIG_RANDOMIZE_BASE_MAX_OFFSET=0x01000000` `:332-334`。
- `CONFIG_PANIC_TIMEOUT=0` `:7094`。
- `CONFIG_CMDLINE=""`、`CONFIG_CMDLINE_BOOTLOADER=y`、`CMDLINE_EXTEND/FORCE` 未设 `:305-308`。
- 内核/initrd/控制台：`CONFIG_BLK_DEV_INITRD=y`、`CONFIG_RD_GZIP=y` `:197-199`；
  `CONFIG_EFI=y`、`CONFIG_EFI_STUB=y`、`CONFIG_ACPI=y`、`CONFIG_ACPI_SPCR_TABLE=y` `:311-314,368-373`；
  `CONFIG_SMP=y`、`CONFIG_NR_CPUS=256` `:314-316`；
  `CONFIG_SERIAL_8250=y`、`CONFIG_SERIAL_8250_CONSOLE=y`、`CONFIG_SERIAL_EARLYCON=y`、`CONFIG_EFI_EARLYCON=y` `:2850-2856,1658`；
  `CONFIG_DRM_AST=y`、`CONFIG_DRM_LOONGSON=y`、`CONFIG_FB_EFI=y`、`CONFIG_FRAMEBUFFER_CONSOLE=y` `:4384,4471,4502,4601`。
- 存储/根文件：`CONFIG_DEVTMPFS=y`、`CONFIG_DEVTMPFS_MOUNT=y` `:1572-1573`；
  `CONFIG_SCSI=y`、`CONFIG_BLK_DEV_SD=y` `:1933-1942`；`CONFIG_ATA=y`、`CONFIG_SATA_AHCI=y`、
  `CONFIG_SATA_AHCI_PLATFORM=y`、`CONFIG_AHCI_DWC=y` `:2037-2052`；`CONFIG_EXT4_FS=y` `:6166`。
- **`CONFIG_WATCHDOG` 未设** `:3440`；测试机恢复后也没有 `/dev/watchdog*`。
  因此硬件/内核看门狗都不可依赖。
- ELF：`e_entry=0x90000000012b1000`；PT_LOAD `p_paddr=0x9000000000200000`，`p_filesz=0x1ae5e00`，
  `p_memsz=0x1c21d98`；`_text=0x9000000000200000`、`_end=0x9000000001e30000`
  （本地 `readelf`/`nm`）。

### 2.4 明确未知（不能用现有证据判定）

- 真机 `kexec -e` 后的串口/显示器输出：**完全没有采集**（无 serial console，当前禁止 BMC/SOL）。
- 6.8 目标内核是否实际获得控制权、是否走到 `start_kernel`、是否解析 cmdline、是否看到 initrd、
  是否 panic、panic 是否触发 `emergency_restart`、重启在 3C5000 上是否失败：全部未知。
- 真机实际交付给 6.8 的 cmdline 全文（是否含 `rdinit=...`、`panic=10`、`initrd=<addr>,<size>`、
  `m1.result_dev`）；kexec-tools 2.0.23-12 是否在 `--append` 之外自动附加 `initrd=`、其 initrd
  地址/是否解压：未知；触发日志没有 `kexec -l`/`kexec -e` 的 stderr/argv。
- `kexec -u` 与最后一次 `kexec -l` 的先后顺序：文档写“加载 rc=0，kexec -u rc=0”，触发日志
  不含 `kexec -u`，无法从日志重建逐字命令序列；若 `kexec -u` 发生在最终 `kexec -l` 之后，则
  `kexec -e` 应无镜像可执行且主机不会断网；实际主机断网，说明“最后一次加载后执行了 kexec -e”
  是更合理解释，但**命令顺序仍需后续脚本日志固化**。
- 真机是否运行到 init、是否尝试挂载 `/dev/sda2`、挂载是否失败、是否读到 `/proc/cmdline`：
  未知（结果文件 `/boot` 缺失 + 无串口）。
- 结果文件是否曾经写出但在手动硬复位中丢失：init 仅在结尾 fsync，无法完全排除；不过从 16:03
  到约 16:20 有约 17 分钟，ext4 正常回写通常足以让已创建文件落盘，且结果文件最终完全不存在，
  因此“init 未成功到达/未成功打开结果文件”比“写出后丢失”更可能。
- 目标 vmlinux 在测试机上的 SHA256 未本地核对（文档只说 `vmlinux` 33 MiB）；QEMU 测试用的本地
  `build-loong64-draft/vmlinux` 与上传件是否逐字节一致、测试机 initramfs 是否本次 84 MiB 文件
  （文档声称远端 SHA 与本地一致，但本地没有远端校验日志/原始命令输出）。
- 测试机 `kexec-tools 2.0.23-12.oe2203` 是否带 zlib 支持、是否解压本 initramfs：未知。
- 真实 3C5000/LS2C50C2 的 ACPI 表/EFI 运行时在 6.8 kexec 目标下是否可用：未知（QEMU 测试
  ACPI disabled，无法覆盖）。
- 目标结果文件在第几次挂载/哪个设备写入、是否有其他分区副本：未知；恢复后只检查了
  `/boot/m1-baremetal-result.txt`，没有看到其他持久化证据设计。

---

## 3. 机制分析

### 3.1 kexec 下 cmdline / initrd 如何交付给 6.8

本地目标内核源码给出的路径（这是分析起点）：

- `arch/loongarch/kernel/relocate.c:173-190` 的 `relocate_kernel()` 从 **`fw_arg1`** 读取命令行；
  这说明在 `head.S` 入口处由 a1 传入 cmdline，并在早期阶段就能决定 KASLR。
- `arch/loongarch/kernel/relocate.c:114-131` 的 `kaslr_disabled()` 只识别命令行为 `nokaslr`
  或包含 `kexec_file`（要求 token 边界）时禁用 KASLR；**不识别 `kexec`**。
- `arch/loongarch/kernel/head.S:35-82` 将 `a0/a1/a2` 存入 `fw_arg0/1/2`。
- `arch/loongarch/kernel/env.c:23-38` 的 `init_environ()`：`fw_arg0` 作为 EFI boot 标志；
  `fw_arg1` 经 `early_memremap_ro` 作为 cmdline；`fw_arg2` 作为 EFI system table。
- `arch/loongarch/kernel/machine_kexec.c:62-102`：
  - 从 kimage segments 中找开头为 `"kexec"` 的 segment，把其前 `COMMAND_LINE_SIZE` 字节复制到
    固定地址 `KEXEC_CMDLINE_ADDR = TO_CACHE(0x108000)`；
  - `efi_boot = fw_arg0`、`systable_ptr = fw_arg2`；
  - 若找不到带 `"kexec"` 的 cmdline segment，返回 `-EINVAL` 并打印
    `Command line not included in the provided image`（`:85-88`）。
- `arch/loongarch/kernel/machine_kexec.c:25-26`：
  `KEXEC_CONTROL_CODE = TO_CACHE(0x100000)`、`KEXEC_CMDLINE_ADDR = TO_CACHE(0x108000)`（固定低地址）。
- `arch/loongarch/kernel/relocate_kernel.S:17-24`：`a0=EFI boot flag, a1=cmdline pointer,
  a2=system table pointer, a3=start address`，最终 `jr a3` 进入新内核。
- `arch/loongarch/kernel/machine_kexec.c:261-270`：`start_addr = phys_to_virt(image->start)`；
  kexec-tools 必须把 `image->start` 设为物理入口（上游 kexec-tools LoongArch
  `elf_loongarch_load()` 做 `info->entry = virt_to_phys(ehdr.e_entry)`，即 `0x12b1000`）。
- initrd：`init/do_mounts_initrd.c:51-66` 的 early_param `initrdmem`/`initrd` 用 `memparse`
  解析 `initrd=<物理地址>,<长度>`；`init/initramfs.c:602-645` 的 `reserve_initrd_mem()` 校验并
  reserve 该物理区；EFI config table 或 FDT 是其他可能来源（`drivers/firmware/efi/efi.c:792-800`、
  `drivers/of/fdt.c`）。**QEMU direct boot 走的是 QEMU 生成的 EFI initrd table/FDT；
  kexec 路径必须依赖 kexec-tools 往 cmdline 注入 `initrd=`（或目标从旧的 EFI/FDT 结构里
  偶然拿到 host 的旧 initrd），两者并不等价。**

上游 kexec-tools LoongArch（外部核对，见 §7）：
- `kexec/arch/loongarch/kexec-loongarch.c`（v2.0.26）定义 `#define CMDLINE_PREFIX "kexec "`；
  `arch_process_options()` 组装 `"kexec " + --append`；`loongarch_load_other_segments()` 对
  `--initrd` 调用 `slurp_decompress_file()`，再用 `cmdline_add_initrd()` 追加
  `initrd=<十进制地址>,<十进制长度>`，最后把 cmdline 作为 segment 加入。
- `kexec/arch/loongarch/kexec-elf-loongarch.c`（v2.0.26）对 ELF 段调用
  `loongarch_mem.text_offset = virt_to_phys(phdr->p_paddr)`（0x9000000000200000 → 0x200000），
  `image_size = ALIGN_UP(memsz, 64KiB)`；入口物理化为 `virt_to_phys(e_entry)=0x12b1000`。
- **本地球上没有测试机安装的 kexec-tools 源码/二进制**。上游 v2.0.23 没有 LoongArch 目录，
  所以测试机 `2.0.23-12.oe2203` 是带回移补丁的构建；上面的行为是该回移很可能包含、但未被
  本地日志证实的内容。**这是当前第一不确定点。**
- 如果回移版本没有自动注入 `initrd=`，或者没有把 cmdline/initrd 正确交给 6.8：
  - 6.8 目标可能拿不到 initrd（`phys_initrd_size=0`），也看不到 `rdinit=/m1-baremetal-init`；
  - 空 cmdline 下 `CONFIG_CMDLINE=""`，`panic=10` 也不存在（`CONFIG_PANIC_TIMEOUT=0`）；
  - 内核会走默认 `/init`（initramfs 中没有），再 `/sbin/init`、`/etc/init`、`/bin/init`、`/bin/sh`
    （W3 rootfs 只有 `/bin/sh -> dash`，没有 `/sbin/init`、`/usr/sbin/init`、`/usr/lib/systemd/systemd`；
    已本地核实）；若 initrd 都没加载，则无 rootfs，最终 panic；由于 `panic_timeout=0`（panic=10
    未交付），**不会自动重启**，与“主机 17 分钟不回来”一致。
  - 若 cmdline 交付但 initrd 没交付，仍可能 panic 后 `panic=10` → 重启，理论上应自动回 openEuler；
    实际没有回来，说明还可能叠加早期挂起/重启失败。

### 3.2 KASLR 重定位与 initrd 重叠（本地可计算，主嫌疑）

1. **KASLR 在 kexec 下是否启用**：
   - 目标 `.config:332-334`：`CONFIG_RELOCATABLE=y`、`CONFIG_RANDOMIZE_BASE=y`、
     `CONFIG_RANDOMIZE_BASE_MAX_OFFSET=0x01000000`。
   - `relocate.c:114-131`：仅 `nokaslr` 与 `kexec_file` 两个 token 会禁用 KASLR。
   - kexec-tools LoongArch 的 cmdline 前缀是 `"kexec "`（不是 `"kexec_file"`）；因此
     `kexec -l` 路径 KASLR **启用**。
   - 目标 vmlinux 的 `_text/_end` 与 `determine_relocation_address()` 计算（`relocate.c:135-163`）：
     `kernel_length = _end - _text = 0x1c30000`；
     `random_offset = (random16 << 16) & (0x01000000-1)`，范围 0..0x00ff0000；
     `random_offset < kernel_length` 时 `random_offset += ALIGN(kernel_length, 0xffff)` =
     `+0x1c30000`；因此重定位虚拟偏移在
     `[0x1c30000, 0x2c20000]`，对应物理起始 `0x200000 + ...` =
     **`[0x1e30000, 0x2e20000]`**；重定位内核长度约 `0x1c21d98`，结束物理地址最高约
     **`0x4a41d98`**。
   - `relocation_addr_valid()`（`:154-163`）只检查低 16 位对齐和 `< _end`，**没有检查 initrd**。
2. **kexec-tools 把 initrd 放哪里**：
   - 上游 v2.0.26 `loongarch_load_other_segments()`：
     `initrd_min = hole_min`，而 `hole_min` 由调用方传 `kernel_segment + image_size` =
     `0x200000 + 0x1c30000 = 0x1e30000`；`add_buffer(..., buf_min=_ALIGN_UP(initrd_min,pagesize),
     buf_max=hole_max, buf_end=1)`（旧版 bottom-up）。
   - 也就是说，若 initrd 能放入内核之后的第一段空闲 RAM，它就从 **0x1e30000** 开始，正好是
     KASLR 重定位后的内核起始地址；重定位拷贝（约 28 MiB 内核，最长到约 0x4a41d98）会覆盖
     initrd 的前 28–46 MiB。
   - **size 条件**：如果 kexec-tools 把 84 MiB `.gz` **保持压缩**，84 MiB 能放进
     0x1e30000–0xee00000 这段约 204 MiB 的空闲区 → 重叠确定发生；如果
     `slurp_decompress_file()` 确实把 gzip 解到 249 MiB，则第一段放不下，initrd 会被放到下一段
     RAM（至少 0x90400000），KASLR 重定位低地址窗口不会碰到它 → 这个机制不成立。
     测试机 kexec-tools 是 2.0.23 回移版，是否解压/是否用旧 bottom-up **本地没有证据**。
     （上游 v2.0.26 源码确有 `slurp_decompress_file`，且 v2.0.26 的 `buf_end=1`；当前 master
     的版本后来改为 `-1`，对应 2025 年 “top-down” 修复；见 §7。）
3. **为什么 QEMU direct boot 不会失败**：
   - QEMU `hw/loongarch/boot.c:192-207`：`initrd_offset = ROUND_UP(kernel_high + 4*kernel_size,
     64KiB)`。按目标 ELF（`kernel_high≈0x1e21d98`，`kernel_size` 为加载大小约 0x1ae5e00 或
     image_size 0x1c30000），initrd 被放到约 **0x89c0000–0x8e30000（约 138–142 MiB）**，
     远高于重定位内核结束地址（≤约 74 MiB），所以 KASLR 重定位不会覆盖 initrd；
     QEMU 日志还显示 `efi: INITRD=0x20200 FDTPTR=0x100000`（initrd 由 EFI config table/FDT
     提供，不走 kexec 的 `initrd=` cmdline 路径）。
   - 因此 **QEMU 通过完全不能排除本机制**，反而解释了同一 6.8 内核 + 同一 84 MiB initramfs
     在 QEMU 成功、在 kexec 真机失败的差异。
4. **上游已确认的同类问题**（外部资料，仅作交叉核对；6.8.12 显然早于这些修复）：
   - “LoongArch: Change initrd allocation to top-down”（kexec-tools 2025）描述：KASLR 开启时，
     二次内核的随机重定位可能重叠 initrd，造成数据损坏/启动失败；因此将 initrd 从 bottom-up
     改为 top-down。
   - “LoongArch: Move KASLR to EFI stub to avoid initrd overlap”（2026-04）与
     “LoongArch: Avoid initrd overlap during kernel relocation”（2026-05）明确说明：
     bootloader 加载 vmlinux 与 initrd 时保证不重叠，但内核内 KASLR 会破坏该假设；initrd 靠近
     内核时，运行时随机移动可能进入 initrd 区域，导致早期内存损坏。6.8 本地源码中
     `relocation_addr_valid()` 无 initrd 检查，确实没有此修复。
   - 这一机制能同时解释：`kexec -l` rc=0（加载本身成功）、`kexec -e` 后主机失联、没有 init
     结果文件、QEMU direct boot 仍通过。
5. **最小规避**：在 kexec `--append` 中加 `nokaslr`（`kaslr_disabled()` 识别它，KASLR 不重定位），
   无需改内核；或重建内核 `CONFIG_RANDOMIZE_BASE=n`；或使用带 top-down initrd 修复的
   kexec-tools；或回移 2026 内核的 overlap 检查。**由于当前没有物理控制台，不应对真机执行这些
   操作；先在本地 QEMU direct boot 验证新版 initramfs，真机重试必须等物理 console。**

### 3.3 早期挂起 / panic 与自动回退

- 目标 `CONFIG_PANIC_TIMEOUT=0`（`.config:7094`），`kernel/panic.c:66` 的 `panic_timeout`
  编译期初始值为 0；`panic=10` 只有经过 cmdline 解析（`parse_args`）后才改变它。
  `kernel/panic.c:456-480`：`panic_timeout > 0` 才打印 “Rebooting in %d seconds..” 并在等待后
  `emergency_restart()`；若为 0，`if (panic_timeout != 0)` 不成立 → 不重启（进入 panic 循环/其他）。
  因此：
  - **任何在 cmdline 解析之前的早期 panic/挂起**都不会自动重启；
  - 若 cmdline 未交付（`panic=10` 缺失），即使之后 panic，也不会自动重启；
  - 只有 cmdline 已解析且 panic 走到 `panic()` 且重启路径成功，才会自动回 openEuler。
  主机 16:03–约 16:20 没有自动恢复，符合上述任一“早期/未解析/重启失败”情况，**不能单独证明
  是 init 未运行还是 panic 后重启失败**；但排除了“init 完整跑完且 reboot 成功”。
- `arch/loongarch/kernel/reset.c:60-75` 的 `machine_restart()`：先 `do_kernel_restart()`，随后
  `efi_reboot(REBOOT_COLD/WARM)`，再 `acpi_reboot()`，然后死循环。kexec 目标是否可用旧 EFI
  system table/runtime 完成 `efi_reboot`、或 ACPI reset 是否在 LS2C50C2 生效，**本地没有证据**；
  QEMU 测试没有验证真正复位（脚本在 DONE 后 2 秒 kill QEMU；日志只打印到
  `reboot: Restarting system`；`qemu_rc=0` 来自脚本 kill，不是复位返回）。
- 主机 5.10 也没有可用 watchdog（`/dev/watchdog*` 不存在），目标 6.8 `CONFIG_WATCHDOG` 未设；
  因此无法靠看门狗自动回退。恢复后主机没有 `/var/log` 之前启动的持久 journal，
  无法补取本次失败启动日志。

### 3.4 `/dev/sda2` 与结果挂载

- 主机正常启动的 `/boot` 就在 `/dev/sda2`（ext4，UUID 已核对）；`m1.result_dev=/dev/sda2`
  与默认一致。若 cmdline 的 `m1.result_dev` 丢失，fallback 也是 `/dev/sda2`，所以“参数值写错”
  不是原因。
- 目标 6.8 的 AHCI 通用 class 表（`drivers/ata/ahci.c` 中 `PCI_CLASS_STORAGE_SATA_AHCI=0x010601`
  的 generic 匹配）覆盖真机 0014:7a18；主机的 BAR5 已分配。目标还内置 SCSI/SD/ext4/devtmpfs；
  `CONFIG_SCSI_SCAN_ASYNC` 未设，理论上 init 运行时设备已同步探测完。但这些只在 QEMU 的 virtio
  `/dev/vda` 上验证过，**真实 ACPI/PCIe/AHCI 路径未验证**；若真机 6.8 的 ACPI/PCI 资源枚举失败，
  AHCI 可能不出现或挂载卡住，结果设备不存在。
- init 没有等待设备/重试/备用设备；挂载失败只写 ttyS0（无采集），之后继续跑 W3 检查并最终
  `reboot(RB_AUTOBOOT)`。所以：
  - “仅挂载失败”应导致主机尝试重启；实际没回网 → 还需重启路径失败或更早失败。
  - “init 根本没到”或“KASLR 破坏 initrd / cmdline 缺失”对“无结果 + 无回网”的解释更直接。
  - 结果文件在 init 关闭 fd 后才写 REBOOT 标记、且早期标记不在结果文件，因此即便将来只拿到
    结果文件，也无法用 REBOOT 标记证明重启阶段（当前文档验收项有误，见 §0.5）。

### 3.5 `kexec -u` 与触发日志的歧义

- `reports/work/m1-baremetal-kexec-trigger.log` 只有 7 行标记：`kexec_load_rc=0`、
  `KEXEC_EXEC_NOW`、`trigger_rc=124`；没有 `kexec -l`/`-u`/`-e` 的 argv、stderr、`--debug`、
  实际 cmdline、`/proc/iomem` 或 initrd 地址。文档中的 `kexec -u rc=0` 说明至少有一次 unload
  成功，但**无法从本地日志确认它发生在最终 load 之前还是之后**；若在最终 load 之后，`kexec -e`
  通常应失败而不是令主机断网。后续必须把完整命令/参数/输出（含 `kexec --debug`）落到持久日志
  （不是仅 ttyS0），否则仍无法复现证据链。

---

## 4. 失败原因排序

### (a) kexec 激活后未到达本项目 init（最相关，按可能性/可验证性排序）

1. **KASLR 重定位覆盖 kexec 加载的低地址 initrd（高嫌疑；有本地源码/配置计算支撑，条件见 §3.2）**
   - 条件：测试机 kexec-tools 将 initrd 放在内核末尾低地址（尤其是不解压或虽解压后仍选择低地址）；
     若其解压到 249 MiB 并放到 0x90400000，则该具体重叠不成立。
   - 证据链：目标 `RANDOMIZE_BASE=y` + `kaslr_disabled()` 不识别 `kexec `；重定位起始
     0x1e30000；kexec-tools `initrd_min=0x1e30000`、旧 bottom-up；QEMU 因 4×kernel gap 不受影响；
     上游 2025/2026 修复记录。
   - 结果一致：initrd 损坏 → initramfs 解包失败/无 `/m1-baremetal-init` → 无结果文件；
     无自动重启可由 panic timeout 默认 0/早期挂起/重启路径失败解释。
2. **cmdline/initrd 交接失败或 host→target kexec ABI 不兼容（中嫌疑）**
   - 6.8 的 `init_environ()`/`relocate_kernel()`/`machine_kexec_prepare()` 依赖 host 内核传
     a0/a1/a2 与包含 `"kexec"` 前缀的 cmdline segment；initrd 还要求 host kexec-tools 注入
     `initrd=`（或旧 EFI/FDT 恰好指向本次 initrd）。
   - 主机 5.10 无 `KEXEC_FILE`，使用 `kexec_load`；openEuler 5.10 有 LoongArch 旧/新启动接口兼容
     历史（外部资料）；测试机 kexec-tools 2.0.23-12 是 vendor 回移，行为未本地固化。
   - 若 `--append`/`initrd=`/`rdinit=`/`panic=10` 任一丢失：无 `/m1-baremetal-init`，且
     `panic_timeout=0` → 主机挂起不重启；与现象一致。若仅 initrd 丢失而 cmdline 完整，预期
     `panic=10` 会自动重启但实际没有 → 需要叠加重启路径失败。
3. **真实 3C5000/LS2C50C2 上 6.8 kexec 早期启动失败/挂起（中低嫌疑，缺 console 无法证实/排除）**
   - QEMU 仅：`virt`、ACPI disabled、1 CPU、2 GiB、无真实 ACPI/SATA/16 核/64 GiB；真实平台上的
     ACPI/EFI 表、NUMA/SRAT、PIC/MSI、16 核 SMP、PCIe/AHCI 路径完全未测。
   - 6.8 支持 LA464/3C5000 有主线上证据，但本项目此前只验证 QEMU TCG；不能据此排除早期挂起。
   - 若挂起发生在 cmdline 解析前，`panic=10` 不生效且无 watchdog → 与“不自动回网”一致。
4. **84 MiB/249 MiB initrd 传输/位置本身失败（低-中，需验证）**
   - `kexec -l rc=0` 说明用户态拷贝成功；但解压后 249 MiB 放在何处、目标 `reserve_initrd_mem()`
     是否接受（`memblock_is_region_memory`/`memblock_is_region_reserved` 检查）未记录；
     若 `phys_initrd_start/size` 因超出 memblock memory 或与保留区重叠被 disabling，会变成
     “无 initrd”。本地 QEMU 只加载过压缩的 84 MiB，未覆盖 kexec-tools 解压后的 249 MiB 路径。
5. **根本没加载/被 unload（很低）**：日志显示 `kexec_load_rc=0`、`KEXEC_EXEC_NOW` 且主机失联；
   若最终未加载，`kexec -e` 应失败且 SSH 不应断开。命令顺序证据不全，列为待固化风险，不作主因。

### (b) 到达 init 但没有写结果/没有重启（次一层；需要至少两个独立失败）

1. **结果设备 `/dev/sda2` 挂载失败/设备未枚举（中低）**
   - 若 init 到达但 6.8 在真机上未绑定 AHCI/SATA（ACPI/PCI 枚举问题），`/dev/sda2` 不存在，
     `mount` 失败 → 结果文件不写；但 init 会继续并调用 reboot。单独这一点不能解释不回网，
     除非 reboot 也失败或挂载/IO 挂起。QEMU 只测 `/dev/vda`，未测 `/dev/sda2`，确实存在缺口。
2. **init 写入了文件但硬复位丢失（低）**：17 分钟内 ext4 后台回写通常已落盘；且文件最终
   完全不存在；当前 init 直到结束才 fsync，风险存在但不是首选。可通过下一版早期 fdatasync 排除。
3. **init 在 gcc/sh 步骤挂起（很低）**：同一 initramfs/init 在 QEMU TCG 完成；真机原生 gcc
   失败更可能是编译错误（会写 `GCC_FAIL` 并继续）而非挂起。无串口无法完全排除硬件异常。
4. **结果设备写到了别处（很低）**：代码只在指定设备挂载成功后写 `/mnt/...`；主机更可能直接
   `/boot/m1-baremetal-result.txt`；未发现其他写盘/挂载点逻辑。

### (c) 挂载设备/枚举问题

- **设备名风险低但未验证**：主机 lsblk 只有 `sda`；6.8 内置 AHCI 通用 class、SCSI/SD 后应为
  `/dev/sda2`；但 QEMU 测试使用 virtio `/dev/vda`，没覆盖 sda 命名/SATA/AHCI/分区枚举。
- **等待/重试缺失**：init 无等待设备、无候选设备、无 mount 重试；若 AHCI 稍慢或至少
  devpts/devtmpfs 顺序问题（已确认 `/dev/pts` 挂载 warning）会丢诊断信息。真实 SATA 同步
  探测通常及时，但未在真机证明。
- **默认结果设备未测试**：QEMU 用 `m1.result_dev=/dev/vda`，默认 `/dev/sda2` 没跑；需要下一版
  QEMU 用带分区的 SATA/AHCI 盘（sda2 ext4）验证默认路径和分区挂载。
- **无备用路径**：挂载失败时没有把日志/结果写到其他持久介质（也不建议写任意分区）；下一版应
  先做早期诊断持久化设计（见 §5）。

---

## 5. 安全下一步与验证方案（仅 QEMU / 无 BMC / 不碰宿主 kexec）

### 5.1 立即行动（当前）

1. **不要在测试机上重跑 kexec/重启/电源；不要使用 BMC/SOL/LAN。** 测试机现在是健康 openEuler，
   保持其原样即可。
2. 只在本地/QEMU 做软件路径验证。**先修 init 的证据设计并做 QEMU direct boot 回归，再谈真机。**
   当前没有物理串口/显示器；BMC SOL 禁用，因此真机重试的硬性前提未满足：**暂停 baremetal，
   不安排任何真机 `kexec -e`。**

### 5.2 下一版 initramfs（建议代码修改，当前未改）

对 `scripts/test/m1-baremetal-init.c` 和 `scripts/test/build-m1-baremetal-initramfs.sh` 的建议：

1. **同时/改为安装 `/init`**：构建脚本把静态 init 安装到 staging 的 `/init`（建议保留
   `/m1-baremetal-init` 兼容旧 cmdline）；init 默认 `/init` 运行。这样即使 cmdline 丢失
   `rdinit=`，内核默认 `ramdisk_execute_command="/init"` 仍会执行本项目 init。
2. **把持久化结果尽早、保设立**：
   - 在 `choose_result_dev()` 后先挂载 proc/devtmpfs（修正 devpts：先 mount devtmpfs，
     再 `mkdir("/dev/pts")`、mount devpts；当前 warning 是顺序 bug）。
   - 解析 cmdline；候选结果设备顺序：请求的 `m1.result_dev`（若给）、`/dev/sda2`（默认）、
     QEMU 用 `/dev/vda2`（仅测试兼容）；对候选做**有界等待**（例如最多 30 s，1 s 轮询
     `access(dev, F_OK)`/`/proc/partitions`，必要时用 `mknod` 从 `/proc/partitions` 的 major/minor
     建立块节点）；首次成功即挂载 `/mnt` 并 `open()` 结果文件。
   - 打开结果文件后**立即**写并 `fdatasync()` 一行
     `M1_BAREMETAL_RESULT_OPENED dev=...`、cmdline、uname、`/proc/partitions`、`ls /dev/sd*`
     等早期信息；每个里程碑（SHELL_OK/GCC_OK/GCC_FAIL/DONE/REBOOT）后 `fdatasync()`；
     **不要只在结尾 fsync**。
   - 结果设备挂载/打开失败时，把完整错误同时写到 stdout（串口）并继续；若有候选设备继续尝试。
   - 结果文件保持打开到重启调用之后；**先写** `M1_BAREMETAL_REBOOT=RB_AUTOBOOT` 并
     `fdatasync()`，再 `reboot(RB_AUTOBOOT)`；若返回，写 `REBOOT_RETURNED errno=...` 并
     `fdatasync()`。当前“先 close 再写 REBOOT、REBOOT 不在结果文件”的 bug 必须修。
   - 在文件开始/结束时写 `M1_BAREMETAL_START`、`M1_BAREMETAL_DONE` 等验收 marker（早期 marker
     也要从结果文件可见；QEMU 当前结果文件缺 START）。
3. **可观测性**：结果文件里保存 `cat /proc/cmdline`、`/proc/partitions`、`/sys/class/block`
   列表、结果设备挂载 errno、reboot 返回值；在 QEMU 测试里也要求结果文件内含这些信息。
4. **最小诊断 initramfs 优先**：
   - 先构建一个仅含静态 `/init`（可复用同一 init 程序，不含 gcc/W3 rootfs）的**小诊断 initramfs**
     （几百 KiB 级，而不是 84 MiB/249 MiB），在 QEMU 验证“内核→init→结果设备→写结果→reboot”
     的最小链路；
   - 通过后再回归完整 W3 rootfs initramfs（保留 gcc 原生 hello 验收）；不要把“最小 diag 通过”
     当成 M1-baremetal 验收。
5. **QEMU 测试脚本改进**（`qemu-m1-baremetal.sh`）：
   - QEMU 参数增加 `-machine virt -cpu la464 -accel tcg -m 2G` 的基线测试；
   - 增加一个带分区表的 SATA/AHCI 结果盘测试：例如创建 raw 镜像 → GPT/MBR 分区 p2 为 ext4 →
     通过 `-device ahci`/`-device ide-hd` 或 `-drive if=none` 挂为 SATA，使 guest 看到 `/dev/sda`
     并在 p2 上写结果；用**不带 `m1.result_dev`** 的 cmdline 验证默认 `/dev/sda2`，用
     `m1.result_dev=/dev/vda` 保留现有 virtio 测试。若 QEMU 9.1 loongarch virt 的 PCI/AHCI 设备
     组合不可用，记录为测试限制并至少做分区块设备的替代测试，不要假称已覆盖 sda。
   - 验证 **无 `rdinit=` 的 cmdline** 仍由 `/init` 执行（测试 cmdline 丢失 `rdinit` 场景）；
     验证 m1.result_dev 缺失时走 `/dev/sda2`；验证错误设备时产生可诊断的 mount/fallback 日志。
   - 不要收到 DONE 后立即 kill QEMU：`-no-reboot` 下等待 QEMU 正常因 guest reset 退出，或至少
     把 `reboot: Restarting system` 纳入成功条件（当前脚本仅要求 DONE；`-no-reboot` 与 kill 会使
     重启路径永远未验证）。结果文件 marker 检查还应包含早期 START/REBOOT 标记。
   - 验收证据：QEMU 日志 + 结果文件（含早期 marker）+ 实际 reboot 行为；并记录 QEMU 版本/参数/
     kernel/initrd SHA256。

### 5.3 内核配置/构建侧（为真机重试准备，当前不重试）

按优先级：

1. **无重建即可规避 KASLR 重叠**：真机重试 command line 增加 `nokaslr`（`kaslr_disabled()`
   会识别；与 `rdinit=/init panic=10` 一起）。这直接绕过 §3.2 的机制。若仍用旧 `--append`
   字符串，可写成：
   `--append="console=tty0 console=ttyS0,115200n8 earlycon rdinit=/init panic=10 m1.result_dev=/dev/sda2 nokaslr"`
   （`console=tty0` 仅当未来有物理显示器时用于本地控制台；没有物理 console 不应重试；BMC/SOL
   不使用）。注意 `nokaslr` 必须作为独立 token（前后空格/行首）。
2. **更彻底的内核配置**（建议重建 6.8 诊断/验收内核时）：
   - `CONFIG_RANDOMIZE_BASE=n`（或回移 2026 初始化阶段针对 initrd 重叠的修复；不要只依赖
     `nokaslr`，以免未来漏传）。
   - `CONFIG_PANIC_TIMEOUT=10`（或 30）：让**解析 cmdline 前**的 panic 也会等待后自动重启；
     仅改 `.config` 即可验证 `CONFIG_PANIC_TIMEOUT=10` 和不带 `panic=` 时强制 panic 的 QEMU 行为
     （受控测试，别在真机做）。
   - cmdline 保底：当前 `CONFIG_CMDLINE=""`、`CMDLINE_BOOTLOADER=y`；若希望 cmdline 丢失/部分
     丢失也能跑 `/init` 并自动重启，可将 choice 改为 `CONFIG_CMDLINE_EXTEND=y` 并设
     `CONFIG_CMDLINE="rdinit=/init panic=10"`（`CMDLINE_EXTEND` 会总是追加到 bootloader 命令行；
     **不要设 `CMDLINE_FORCE`**，会丢掉 `m1.result_dev` 等运行参数；也不要把 `m1.result_dev`
     写进内置 cmdline，以免覆盖 QEMU/真机测试的 tmp 参数）。确认 `.config` 与
     `bootcmdline_init()`（`setup.c:306-353`）语义一致。
   - `CONFIG_WATCHDOG` 当前未设、真机无可用 watchdog；不要把它当作本试验的自动恢复保障。
   - 可选更强诊断：制作一个 `CONFIG_INITRAMFS_SOURCE` 内嵌最小 `/init` 的**诊断内核**，
     不依赖 kexec `--initrd`/`initrd=` 交接，用于区分“内核/硬件路径”与“initrd 交接路径”；
     该内核只做结果写入/硬件信息/重启，不替代完整 W3 gcc 验收。
3. **真机重试的必需前置条件**：
   - 物理串口（ttyS0，目标内核有 `SERIAL_8250_CONSOLE`、`SERIAL_EARLYCON`、`ACPI_SPCR_TABLE`、
     `EFI_EARLYCON`；主机 UART 在 0x1fe001e0）或本地显示器+键盘已连接并确认可见；
   - **BMC/SOL/LAN 按最新指示不得使用**，不能作为控制台/电源方案；
   - 能物理 Reset/电源复位（用户现场）且整机备份/恢复点仍然可用（备份记录：
     `/home/bak-usbT/ubuntu-test-bak/host-backup-20261227-155606`，见
     `reports/work/loongson-host-backup-20261227.log`；本项目未改宿主引导配置）；
   - 已保留本次上传/命令/SHA 的完整输出；按 §5.2 的 initramfs 已通过 QEMU；建议先跑
     **最小诊断 initramfs** 再加完整 W3 rootfs。
   - 真机尝试前/中要记录（全部写入持久日志/取回本地）：`kexec -l --debug` 的 stderr/stdout、
     实际 append 字符串、`kexec -l` 前后 `/proc/cmdline`、`/proc/iomem` 相关区间、initrd 文件
     SHA256、vmlinux SHA256、`dmesg`（旧内核最后时刻）、kexec 返回码；执行 `kexec -e` 时用
     本地串口/显示器完整捕获从 `EFI boot flag`/`Command line at`/`We will call new kernel at`/
     `Bye ...` 到目标内核启动/panic/init/reboot 的全部输出。**不要**在无捕获情况下执行。

### 5.4 关于“QEMU 中跑 kexec”的特别提醒（可作为隔离验证，但不能当硬件证据）

- 为了验证 host 5.10 内核/kexec-tools 2.0.23 到 6.8 目标的实际 `kexec_load` cmdline/initrd
  交接，可以在隔离的 QEMU guest 中使用相同的 5.10 内核 + 2.0.23 kexec-tools 加载 6.8 vmlinux
  （不要用物理测试机/不要 ssh；这是另一套 QEMU guest 环境）。注意：
  - 6.8 目标 `machine_kexec.c:25-26` 把 control code/cmdline 固定在 0x100000/0x108000；QEMU
    9.1 `FDT_BASE=0x100000`（`data/processed/qemu-9.1-src/include/hw/loongarch/virt.h:37`，
    `boot.c:125,129-157`，日志亦显示 `FDTPTR=0x100000`），而 KASLR 重定位/固定地址会破坏
    QEMU 的 FDT。目标 6.8 的 `fdt_setup()` 在无 ACPI 的 QEMU 中会因 FDT 被覆盖而失败
    （`setup.c:281-297`；`patchev`/LKML 2026 的“LoongArch kexec: drop hardcoded addresses /
    load cmdline in own segment”正是修此问题）。因此**QEMU guest 内 kexec 可能因与物理机无关的
    FDT 冲突而失败，不能把该失败当成真机根因证明，也不能把其通过当硬件验收**。
  - QEMU 没有真实 ACPI、3C5000 16 核、LS2C50C2/LS7A2000、SATA/电源/串口环境；它只能验证
    cmdline/initrd 注入、结果写入和 reboot 软件逻辑。
  - 若执行该隔离 QEMU kexec 试验，应在 guest cmdline 加 `nokaslr`，或先用含 2026 FDT/initrd
    修复的 6.8 内核，否则结果不可解释；不建议在拿到物理 console 前把精力放在这里。

---

## 6. M1-baremetal 要怎样才算通过

**当前 M1-baremetal 明确未通过**，并且以下各项缺一不可（均为本项目验收条件；本地 QEMU TCG、
M1-vm TCG/KVM、BMC 只读采集均不能替代）：

1. 真实龙芯 3C5000 物理机上，本项目交叉构建的 Linux 6.8 loong64 内核 + W3 rootfs/initramfs
   实际启动并执行本项目 init（有物理串口/显示器日志或等价的可信持久证据；结果文件本身只能
   证明 init 到达，不能替代启动路径/硬件证据）。
2. init 在真实硬件上完成：挂载结果设备，写出 `/mnt/m1-baremetal-result.txt`（最终应从 `/boot`
   取回），内容至少含：`M1_BAREMETAL_START`、结果设备/挂载成功、cmdline（`cat /proc/cmdline`）、
   内核实测 `Linux 6.8.x loongarch64`、`/proc/cpuinfo` 显示真实 **Loongson-3C5000**（16 核等
   真实 CPU 数据，不能是 QEMU 的 Loongson-3A5000/1 核）、`/etc/os-release` 为 Ubuntu Noble、
   W3 `/bin/sh`、`gcc-13` 版本、`M1_BAREMETAL_SHELL_OK`、`M1_BAREMETAL_GCC_OK`、原生编译
   hello 输出 `hello from M1 baremetal native gcc`、`M1_BAREMETAL_DONE` 及（修复 init 后的）
   可验证重启标记；文件可取回并与本地校验/备份。
3. 自动重启回 openEuler 成功：主机在没有手动 Reset/断电、无 BMC 操作的情况下自行回到 SSH/
   正常 openEuler；不能再次出现“需现场复位”。（若仅手动复位才能回来，即本条失败，应按未通过
   记录并继续诊断。）
4. 宿主启动配置未被本项目修改（kexec 非持久），或已按批准流程恢复；备份 `/home/bak-usbT/...`
   仍完整，整机可回退；无数据丢失。
5. 可审计证据完整：完整 `kexec -l`/`kexec -e` 命令与输出（`--debug`、SHA256、实际 cmdline/
   initrd）、物理 console 日志（如有）、结果文件原文、`docs/work/qa-hardware.md` 要求的真实
   硬件采集、时间线；不能用“QEMU 通过”或“文档里写了通过”代替。
6. 下次真机重试前必须有物理串口或物理显示器+键盘控制台（不得依赖 BMC/SOL/LAN），并且至少：
   新 initramfs 已按 §5.2 在 QEMU 通过；`nokaslr`/KASLR 规避与 `panic` 默认值已处理；最小诊断
   initramfs 优先通过；完整 W3 gcc 路径随后验证；保留失败时可恢复/回退方案。

补充：当前 `docs/work/m1-baremetal.md:80-83` 要求结果文件出现
`M1_BAREMETAL_REBOOT=RB_AUTOBOOT`，但如 §0.5 所述，这个标记按当前 init 代码永远不会写进结果
文件（只在关闭 fd 后写 stdout）。这不是真机实验的独立证据，也不影响“未通过”结论；后续需同时
修复 init 和验收项/文档（本任务不改文档）。

---

## 7. 证据索引与外部参考

### 7.1 本地关键证据

- 触发/探测/恢复：
  `reports/work/m1-baremetal-kexec-trigger.log:1-7`；
  `reports/work/m1-baremetal-post-probe.log:1-14`；
  `reports/work/m1-baremetal-kexec-wait.log:1-5`；
  `reports/work/m1-baremetal-wol.log`；
  `reports/work/m1-baremetal-after-reset-probe.log:1-14`。
- QEMU：
  `reports/work/m1-baremetal-qemu.log:8-16,190-193,240-246,340-346`；
  `reports/work/m1-baremetal-qemu-result.txt`；
  `scripts/test/qemu-m1-baremetal.sh:47-58,61-98`。
- 构建：
  `reports/work/m1-baremetal-initramfs.log`；
  `scripts/test/build-m1-baremetal-initramfs.sh:25-42`；
  `scripts/test/m1-baremetal-init.c:146-230`。
- 硬件/宿主：
  `reports/work/hardware-loongson-20261227/summary.txt`；
  `.../raw/kernel-config.txt:299-317,484-485,7838-7840`；
  `.../raw/lsblk.txt`、`blkid.txt`、`fdisk-l.txt`、`cmdline.txt`、`dmesg.txt:1-120,262-263,346,580-608`；
  `.../raw/rpm-qa.txt:489`。
- 目标源码/配置：
  `data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/arch/loongarch/kernel/relocate.c:92-190`；
  `.../arch/loongarch/kernel/machine_kexec.c:25-102,261-270`；
  `.../arch/loongarch/kernel/env.c:23-38`；
  `.../arch/loongarch/kernel/setup.c:278-353,598-620`；
  `.../arch/loongarch/kernel/relocate_kernel.S:17-95`；
  `.../arch/loongarch/Kconfig:604-630`；
  `.../init/do_mounts_initrd.c:50-66`；
  `.../init/initramfs.c:602-645`；
  `.../kernel/panic.c:66,450-480`；
  `.../arch/loongarch/kernel/reset.c:60-78`；
  `.../build-loong64-draft/.config:197-199,262-263,305-308,311-334,1572-1573,1933-1942,2037-2052,2850-2856,3440,4384-4601,6166,7094`。
- QEMU 9.1 源码：
  `data/processed/qemu-9.1-src/hw/loongarch/boot.c:104-117,129-157,192-213`；
  `data/processed/qemu-9.1-src/include/hw/loongarch/virt.h:37`（`FDT_BASE=0x100000`）。
- 目标 ELF/符号（本地实测）：`_text=0x9000000000200000`、`_end=0x9000000001e30000`、
  `e_entry=0x90000000012b1000`、`p_paddr=0x9000000000200000`、`p_memsz=0x1c21d98`；
  vmlinux SHA256 `60232e5f...`；initramfs 解压大小 260,947,968 bytes。
- W3 rootfs：无 `/init`、`/sbin/init`、`/usr/sbin/init`、`/usr/lib/systemd/systemd`；有
  `/bin/sh -> dash`；initramfs 中仅 `/m1-baremetal-init`（本地 `ls`/`cpio -t` 结果）。
  另：当前 rootfs-w3 没有 `/m1-baremetal-init` 以外的 init 候选，若 rdinit/cmdline 丢失并退回到
  `/bin/sh`，将无诊断输出/无结果/无自动重启风险。

### 7.2 外部只读参考资料（不是本地测试机证据，按不可信外部数据处理）

- kexec-tools LoongArch 旧实现（`"kexec "` 前缀、`initrd=` 追加、`slurp_decompress_file`、
  bottom-up `buf_end=1`）：
  https://git.kernel.org/pub/scm/utils/kernel/kexec/kexec-tools.git/plain/kexec/arch/loongarch/kexec-loongarch.c?h=v2.0.26
  https://git.kernel.org/pub/scm/utils/kernel/kexec/kexec-tools.git/plain/kexec/arch/loongarch/kexec-elf-loongarch.c
  （上游 v2.0.23 无 LoongArch 目录；当前 master 该文件已把 initrd `buf_end` 改为 `-1`，对应
  2025 年 top-down 修复方向。）
- kexec-tools “Change initrd allocation to top-down”（2025-08，KASLR 重定位覆盖 initrd 的修复
  动机）：
  https://lore.kernel.org/kexec/20250829091040.35827-6-youling.tang@linux.dev/
- “LoongArch: Move KASLR to EFI stub to avoid initrd overlap”（2026-04）与
  “LoongArch: Avoid initrd overlap during kernel relocation”（2026-05）：
  https://lkml.iu.edu/hypermail/linux/kernel/2604.3/02724.html
  https://lkml.iu.edu/hypermail/linux/kernel/2605.1/04466.html
- “LoongArch: kexec: drop hardcoded addresses / load the command line in its own segment”
  （2026-06/07，QEMU 9.1 FDT 位于 0x100000 与 KEXEC_CONTROL_CODE/KEXEC_CMDLINE_ADDR 冲突）：
  https://patchew.org/linux/20260701155957.534779-1-dongtai.guo@linux.dev/20260701155957.534779-3-dongtai.guo@linux.dev/
  https://lists.openwall.net/linux-kernel/2026/06/01/159
- openEuler “LoongArch: kexec: Add compatibility with old interfaces”（说明旧/新 kexec 启动接口
  差异曾需兼容处理）：
  https://gitcode.net/openeuler/kernel/-/commit/28fc51d6a8178cbd21e0b59d9119edcdacdb8542
- kexec_file LoongArch 补丁集（佐证 LoongArch 通过 cmdline `initrd=start,size` 交 initrd，
  并自动禁用 kexec_file 的 KASLR；与本次 kexec_load 路径不同）：
  https://lwn.net/Articles/1036587/

---

## 8. 给 lead 的复述（最精简）

- **M1-baremetal 未通过**；结果文件缺失且主机 16:03 后需手动复位，现有证据没有证明 init 到达。
- **最可能的具体原因**：6.8 目标启用 KASLR（`CONFIG_RANDOMIZE_BASE=y`，`kaslr_disabled()` 不识
  `kexec `；`relocate.c`），重定位窗口从 `0x1e30000`（内核镜像末尾）开始；kexec-tools 旧
  LoongArch 实现正是把 initrd 放到内核末尾（bottom-up）；重定位内核可覆盖 initrd，导致 initramfs
  损坏/无 init。QEMU 因为把 initrd 放在 `kernel_high+4*kernel_size`（约 138–142 MiB）处而通过，
  不能排除该问题。**限定条件**：若测试机 2.0.23-12 kexec-tools 解压 84MiB 为 249MiB 并放到高于
  0x90400000 的下一段 RAM，则这个精确重叠不成立，需改看其他早期原因。
- **第二可能**：cmdline/initrd 交接（host 5.10 + kexec-tools 2.0.23 回移 → 6.8）未按假设生效，
  或 6.8 在真实 3C5000/ACPI/16 核/LS7A2000 上早期挂起；目标 `CONFIG_PANIC_TIMEOUT=0`、`panic=10`
  迟解析、重启路径未在真机验证、无 watchdog，导致“无自动回网”；QEMU 只跑 1 核/2G/ACPI-disabled/
  virtio，无法排除。`/dev/sda2`/SATA 挂载失败排第三（真机磁盘/分区/默认值正确，但 QEMU 未测
  sda/SATA；挂载失败本身仍会 reboot，需叠加重启失败）。
- **最小安全 retry recipe（当前不执行真机）**：
  1. 真机 kexec 暂停；不碰测试机、不用 BMC/SOL/LAN；先在 QEMU direct boot 做下一版 initramfs 回归。
  2. init 安装到 `/init`；早期打开结果文件并 `fdatasync` 每个里程碑；有界等待/候选 `/dev/sda2`
     （QEMU 用 `/dev/vda` / 分区 SATA 测试）；先写 REBOOT 标记再 reboot；保留结果 fd 到 reboot 后；
     修 devpts 顺序；先跑最小诊断 initramfs，再跑完整 W3。
  3. QEMU 脚本验证无 `rdinit` 的 `/init`、默认 `/dev/sda2`（SATA 分区盘）、结果文件含早期 marker
     和实际 reboot（不要 DONE 后立即 kill）。
  4. 下次真机（仅当物理串口或显示器可用）在 append 里加 `nokaslr`（低成本规避 KASLR 重叠）；
     建议重建内核时设 `CONFIG_PANIC_TIMEOUT=10`、`CONFIG_RANDOMIZE_BASE=n`，必要时
     `CONFIG_CMDLINE_EXTEND=y` + `CONFIG_CMDLINE="rdinit=/init panic=10"`（绝不用
     `CMDLINE_FORCE`，不要把 `m1.result_dev` 放内置 cmdline），并保留完整 `kexec --debug`/串口日志。
- 报告：`/data/dsh/ubuntu-loongarch64/reports/work/m1-baremetal-diagnosis.md`
