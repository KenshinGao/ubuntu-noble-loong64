# M2 T49：systemd 专用 staging rootfs 与本地 QEMU 9.1 TCG 冒烟报告

> 日期：2026-12-27（Asia/Shanghai）
> 负责人：`systemd-eng`
> 范围：T49（systemd rootfs + QEMU TCG smoke）
> 约束：仅本地 x86 宿主；未用 SSH/Loongson 主机、未做 BMC/kexec；无宿主包安装；无 git commit；未改 README/docs/handoff、共享 target-sysroot/target-shlibs/`dpkg-shlibdeps`、原始 rootfs/ISO 或 T46 构建产物。
> 结论：**本地 QEMU 9.1.0 TCG 启动成功，最终标记 `M2_SYSTEMD_QEMU_OK`**：systemd 255.4 为 PID1，`systemctl is-system-running=running`，无 failed units，无 kernel panic，D-Bus system bus active/ping 通，udev/journald/logind active，systemd-modules-load active，kmod 31 可用，smoke marker 全部出现。
> **重要保留项**：T46 产出的 systemd 可执行文件带 `DT_TEXTREL`，导致带 `MemoryDenyWriteExecute=yes` 的 journald/udevd/logind 在本次 staging rootfs 中失败；本 QEMU staging rootfs 用 drop-in 关闭这三个 unit 的 `MemoryDenyWriteExecute` 后通过。详见 §4；这是需要 T46/systemd 后续重构建修复的真实目标制品问题，不是 QEMU 专属现象。

## 1. 结论与产物

| 项目 | 值 |
|---|---|
| 专用 staging rootfs | `data/processed/rootfs-w3-m2-systemd`（163 MiB） |
| 基线 | `data/processed/rootfs-w3-m2-closure` 的独立副本（原基线未改） |
| 叠加方式 | extraction-only（`dpkg-deb -x`，无 dpkg DB、无 maintainer scripts） |
| 叠加包 | **37 个 `.deb`**（systemd 18 + kmod 2 + dbus 7 + runtime helpers 10；精确列表/哈希见 `reports/work/m2-systemd-qemu-packages.tsv`） |
| 静态闭合审计 | 37 包；**739 ELF**；`missing_elf_libs=0`；`missing_interpreter=0`；`package_dependency_gaps: none` |
| initramfs | `data/processed/m2-systemd-initramfs.cpio.gz`，**57,013,748 bytes** |
| initramfs SHA256 | `0078029d2e8452f4dc5ff6d1eb8585cc730fdd2e7b5f0a8848836ff28122b6f1` |
| QEMU | `data/processed/qemu-9.1-install/bin/qemu-system-loongarch64`，**9.1.0** |
| QEMU SHA256 | `b4ee81cd182946fe73f1ee022078046513d7ccc838c09edb0833525bc8178ec3` |
| Kernel | `data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux`，Linux **6.8.12** loongarch64 |
| Kernel SHA256 | `60232e5fea9c0bfc770d0cdbe78a5ea4f82592a9bf467dc5649e1c6d5a2290ee` |
| 最终 QEMU 日志 | `reports/work/m2-systemd-qemu.log`（421 行；`qemu_rc=0`，`kernel_panic=no`，`:421 M2_SYSTEMD_QEMU_OK`） |
| 成功标记 | `M2_SYSTEMD_PID1_COMM=systemd`、`M2_SYSTEMD_VERSION=systemd 255 (255.4-1ubuntu8.19)`、`M2_SYSTEMD_IS_SYSTEM_RUNNING=running`、`M2_SYSTEMD_DBUS_SOCKET=yes`、`M2_SYSTEMD_DBUS_PING_OK=yes`、`M2_SYSTEMD_MODULES_LOAD_STATE=active`、`M2_SYSTEMD_KMOD_VERSION=kmod version 31`、failed-unit 段为空 |

产物哈希、脚本/日志哈希和最终 markers 另见 `reports/work/m2-systemd-qemu-artifacts.log`。

## 2. 专用 rootfs 组装

### 2.1 基线与副本

- 复制 `data/processed/rootfs-w3-m2-closure` -> `data/processed/rootfs-w3-m2-systemd`；选 closure 基线是因为它额外带 T41 的 perl/libpam/passwd/adduser/debconf 等 helper 文件，利于 systemd/dbus 运行。
- 脚本对 `rootfs-w3`、`rootfs-w3-boot`、`rootfs-w3-m2`、`rootfs-w3-m2-closure`、`rootfs-w3-m2-apt` 显式拒绝写入；这些原目录未被修改。
- 基线 `rootfs-w3-m2-closure/var/lib/dpkg/status` 是 0 字节；沿用 extraction-only 方式，不执行 maintainer scripts、不建立 dpkg 数据库。`/etc/m2-systemd-staging-packages.txt` 与 `reports/work/m2-systemd-qemu-packages.tsv` 记录叠加包。
- **基线异常发现**：`rootfs-w3-m2-closure` 自带一个 x86-64 的 `/usr/bin/locale-check`（23 KB host ELF，非 LoongArch，不参与启动）。本脚本仅在新的 staging 副本中移除了该文件（日志 `removing stray x86-64 baseline ELF: /usr/bin/locale-check`）；原基线未改。建议后续清理基线 rootfs。

### 2.2 叠加包（37 个）

- **systemd（T46 19 个中的 18 个，去 `libnss-mymachines`）**：
  `systemd`、`libsystemd0`、`libudev1`、`libsystemd-shared`、`libsystemd-dev`、`libudev-dev`、
  `systemd-dev`、`systemd-oomd`、`systemd-resolved`、`systemd-sysv`、`systemd-timesyncd`、
  `systemd-standalone-sysusers`、`systemd-standalone-tmpfiles`、`libnss-myhostname`、
  `libnss-resolve`、`libnss-systemd`、`libpam-systemd`、`udev`。
  - 省略 `libnss-mymachines`：它精确 Depends `systemd-container (= 255.4-1ubuntu8.19)`，而当前 stage1 profile 不构建 `systemd-container`；按任务要求跳过。
  - `systemd-dev` 被保留：T46 的 `systemd`/`udev` 包依赖它；`libsystemd-dev`/`libudev-dev` 属于 T46 19 包集合，一并保留（最终最小 rootfs 可选去掉这两个 dev 包，但 `systemd-dev` 因 `systemd` Depends 需保留）。
- **kmod**：`kmod 31+20240202-2ubuntu7.2`、`libkmod2 31+20240202-2ubuntu7.2`。
- **dbus（1.14.10-4ubuntu4.2）**：`dbus`、`dbus-bin`、`dbus-daemon`、`dbus-system-bus-common`、
  `dbus-session-bus-common`、`dbus-user-session`、`libdbus-1-3`（不含 `dbus-x11`/`libdbus-1-dev`）。
- **补齐的运行时 helpers**（均为既有构建产物，未重构建，未写共享 sysroot）：
  - util-linux `2.39.3-9ubuntu6.7`：`mount`、`libfdisk1`、`libblkid1`、`libmount1`、`libsmartcols1`、`libuuid1`
  - expat `libexpat1 2.6.1-2ubuntu0.10`
  - libgcrypt20 `1.10.3-2ubuntu0.2` + libgpg-error0 `1.47-3build2.1`
  - pam `libpam-runtime 1.5.3-5ubuntu5.7`
  - 原因：`systemd` Depends/Pre-Depends `mount`/`libfdisk1`/`libblkid1`/`libmount1`/`libgcrypt20`；`libsystemd-shared`/`libsystemd0`/`dbus`/`dbus-daemon` 需要 `libgcrypt20`/`libexpat1`/`libblkid1`/`libmount1`；`libpam-systemd` 需要 `libpam-runtime`；`mount`/`libfdisk1` 还需要 `libsmartcols1`/`libuuid1`。
- 完整 37 包版本、源 deb 路径与 SHA256 见 `reports/work/m2-systemd-qemu-packages.tsv` 和 `reports/work/m2-systemd-qemu-closure.tsv`。

### 2.3 systemd/dbus 初始状态与 smoke unit

- `/sbin` 在基线中为 `usr/sbin` 符号链接；脚本把 `/usr/sbin/init` 设为 `-> /usr/lib/systemd/systemd`，因此 `/sbin/init -> /usr/lib/systemd/systemd`。同时建 `/init -> /sbin/init` 作为内核默认 `/init` 的兜底；QEMU 实际用 `rdinit=/sbin/init`。
- 写入测试用确定性 `/etc/machine-id`（`b7a4f2d1c3e59087654321abcdef1234`；`MACHINE_ID` 可覆盖）、`/var/lib/dbus/machine-id -> /etc/machine-id`、`/etc/hostname=loong64-m2-systemd`。
- 创建 `/etc/dbus-1`（包内已有 `system.d`/`session.d`）、`/run/dbus`、`/var/lib/dbus`、`/etc/systemd/system`、`/usr/lib/tmpfiles.d`。
- `/etc/systemd/system/default.target -> /usr/lib/systemd/system/multi-user.target`；QEMU cmdline 也带 `systemd.unit=multi-user.target`。
- `/usr/lib/tmpfiles.d/m2-systemd-qemu.conf`：`d /run/dbus 0755 messagebus messagebus -`，保证 fresh boot 时 `/run/dbus` 存在。
- 包内自带的 enable 链接已满足：`multi-user.target.wants/dbus.service`、`sockets.target.wants/dbus.socket`、`sysinit.target.wants/systemd-udevd.service`、`systemd-modules-load.service`、`kmod-static-nodes.service`、`systemd-sysusers.service`、`systemd-tmpfiles-setup.service`（脚本已逐项检查日志）。
- smoke unit：`/etc/systemd/system/m2-systemd-smoke.service`（`Type=simple`，`WantedBy=multi-user.target`，输出 `append:/dev/console`；Wants/After `dbus.service dbus.socket systemd-udevd.service systemd-modules-load.service`），脚本 `/usr/local/sbin/m2-systemd-smoke.sh`（`exec >/dev/console 2>&1`，输出 markers 到串口）。
- dbus 的 `messagebus` 用户由开机 `systemd-sysusers.service` 读取 `/usr/lib/sysusers.d/dbus.conf` 创建；marker `M2_SYSTEMD_MESSAGEBUS_USER=yes`。
- 三个 staging drop-in：`/etc/systemd/system/{systemd-journald,systemd-udevd,systemd-logind}.service.d/t49-console.conf`，设置 `StandardOutput/Error=append:/dev/console` 与 `MemoryDenyWriteExecute=no`；原因见 §4。

## 3. 验证结果

### 3.1 静态依赖/ELF 闭合（`reports/work/m2-systemd-qemu-rootfs.log`）

- `:82-89`：`overlay_packages=37`、`elf_files_checked=739`、`missing_elf_libs=0 []`、
  `missing_interpreter=0 []`、`package_dependency_gaps: (none)`、`M2_SYSTEMD_ROOTFS_DEPS_CHECK=OK`。
- 审计覆盖所有 37 个叠加包的 `Depends`/`Pre-Depends`（against 基线 manifest + overlay/Provides）
  及整个 rootfs 中所有 ELF 的 `DT_NEEDED`/`PT_INTERP`。
- `:57` 移除继承的 x86-64 `/usr/bin/locale-check`；`:59` 确认 `/sbin/init -> /usr/lib/systemd/systemd`。
- `:94-96`：`initramfs_bytes=57013748`、`ROOTFS_SIZE=163M`、`M2_SYSTEMD_ROOTFS_BUILD_OK`。

### 3.2 QEMU 9.1 TCG 启动（`reports/work/m2-systemd-qemu.log`）

本地命令（脚本默认值）：

```bash
cd /data/dsh/ubuntu-loongarch64
scripts/test/m2-systemd-qemu-rootfs.sh   # 组 rootfs + 闭包审计 + initramfs
scripts/test/m2-systemd-qemu.sh          # QEMU 9.1.0 TCG 启动与标记判定
```

QEMU 实际参数：`-accel tcg -machine virt -cpu la464 -m 2G -smp 1 -kernel <6.8.12 vmlinux> -initrd <m2-systemd-initramfs.cpio.gz> -append "console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1 systemd.log_level=info" -nographic -no-reboot`。

最终日志 markers（`reports/work/m2-systemd-qemu.log`）：

| 行 | 标记/值 |
|---|---|
| `:231` 附近 | `systemd 255.4-1ubuntu8.19 running in system mode (... +SECCOMP ... +KMOD ...)`；`:232 Detected architecture loongarch64` |
| `:277` | `kmod-static-nodes.service` skipped：`ConditionFileNotEmpty=/lib/modules/6.8.12/modules.devname`（initramfs 无内核模块树，预期；见 §5） |
| `:360` | `M2_SYSTEMD_QEMU_SMOKE_START` |
| `:361` | `M2_SYSTEMD_PID1_COMM=systemd` |
| `:362` | `M2_SYSTEMD_PID1_EXE=/usr/lib/systemd/systemd` |
| `:363` | `M2_SYSTEMD_VERSION=systemd 255 (255.4-1ubuntu8.19)` |
| `:372` | `M2_SYSTEMD_IS_SYSTEM_RUNNING=running` |
| `:373` | `M2_SYSTEMD_DBUS_SOCKET=yes` |
| `:374` | `M2_SYSTEMD_DBUS_SERVICE_STATE=active` |
| `:375` | `M2_SYSTEMD_DBUS_SOCKET_STATE=active` |
| `:376` | `M2_SYSTEMD_UDEV_STATE=active` |
| `:377` | `M2_SYSTEMD_MODULES_LOAD_STATE=active` |
| `:378` | `M2_SYSTEMD_KMOD_STATIC_NODES_STATE=inactive`（预期条件 skip） |
| `:379` | `M2_SYSTEMD_JOURNALD_STATE=active` |
| `:380` | `M2_SYSTEMD_SYSUSERS_STATE=active` |
| `:381` | `M2_SYSTEMD_TMPFILES_STATE=active` |
| `:382-385` | `MODULES_LOAD_BINARY=yes`、`KMOD_BINARY=yes`、`KMOD_SERVICE_UNIT=yes`、`KMOD_VERSION=kmod version 31` |
| `:386` | `M2_SYSTEMD_MESSAGEBUS_USER=yes` |
| `:387-388` | `M2_SYSTEMD_DBUS_PING_OK=yes`、`DBUS_ID=b6b0adf6e263f3d11be42e926ad0f81d` |
| `:389-390` | `FAILED_UNITS_BEGIN/END` 之间为空（无 failed units） |
| `:391` | `M2_SYSTEMD_QEMU_DONE` |
| `:393-394` | `qemu_rc=0`、`kernel_panic=no` |
| `:416-421` | `_FOUND=yes`、`core/dbus/kmod_markers_ok=1`、**`M2_SYSTEMD_QEMU_OK`** |

### 3.3 关键观察

- PID1 为 `/usr/lib/systemd/systemd`（`PID1_EXE` marker 与 `/proc/1/comm`）。
- systemd-sysusers 成功创建 `messagebus` 用户；systemd-tmpfiles 创建 `/run/dbus`；dbus.socket/service active 且 `dbus-send --system ... GetId` 通过，`/run/dbus/system_bus_socket` 存在。
- systemd-modules-load.service active；kmod 二进制 `kmod --version` 输出 `kmod version 31`，`kmod.service` unit 存在。`kmod-static-nodes.service` 因无 `/lib/modules/6.8.12/modules.devname` 被条件跳过（inactive 而非 failed）；这是 initramfs 无模块树的预期，不是缺失包。
- `systemd-journald`/`systemd-udevd`/`systemd-logind` 在最终 rootfs 中 active；`is-system-running=running`，failed units 为空。

## 4. 重要发现：T46 systemd 可执行文件 `TEXTREL` 与 `MemoryDenyWriteExecute`

### 4.1 现象与根因

前三次 QEMU 诊断迭代（已保留 `reports/work/m2-systemd-qemu-attempt{1,2,3}.log`）中：

- 第一次（无诊断 drop-in）systemd 能启动到 `multi-user.target`（约 95s，因 udevd 失败导致 `dev-ttyS0.device` timeout），但 `systemd-journald`、`systemd-udevd`、`systemd-logind` 全部 `status=127` 反复失败；由于 journald 不可用，smoke unit 输出被丢，未得到 markers。
- 修正诊断输出为合法 `StandardOutput/Error=append:/dev/console` 后（第三次），串口捕获到真实错误：

```text
/usr/lib/systemd/systemd-journald: error while loading shared libraries: cannot make segment writable for relocation: Permission denied
/usr/lib/systemd/systemd-udevd:    error while loading shared libraries: cannot make segment writable for relocation: Permission denied
/usr/lib/systemd/systemd-logind:   error while loading shared libraries: cannot make segment writable for relocation: Permission denied
```

- `readelf -d` 检查发现 T46 的 `systemd` 可执行文件带 `DT_TEXTREL`，例如：
  - `systemd`、`systemd-journald`、`systemd-logind`（均 `ET_EXEC`/非 PIE）；
  - `udevadm`、`systemd-resolved`、`systemd-analyze` 也有 `TEXTREL`；
  - `dbus-daemon`、`dbus-send`、`kmod` 无 `TEXTREL`。
  - `build.ninja` 中 `systemd-journald.c.o` 编译命令没有 `-fPIE`/`-fPIC`（`ET_EXEC` 非 PIE）。
- 这三个 unit 均设置 `MemoryDenyWriteExecute=yes`；动态加载器做重定位时需要把只读段临时改为可写，seccomp W^X 限制返回 EPERM，于是 `ld.so` 报 `cannot make segment writable for relocation`，进程以 127 退出。systemd PID1 本身有 `TEXTREL` 但没有对该进程施加 `MemoryDenyWriteExecute`，所以 PID1 可运行；dbus/kmod/smoke service 也无该限制，故正常。

### 4.2 QEMU staging workaround（仅在专用副本）

在 `/etc/systemd/system/{systemd-journald,systemd-udevd,systemd-logind}.service.d/t49-console.conf` 设置：

```ini
[Service]
StandardOutput=append:/dev/console
StandardError=append:/dev/console
MemoryDenyWriteExecute=no
```

保留其余 unit 限制（`SystemCallFilter`、`ProtectSystem` 等）不变。修改后最终 QEMU 运行：三个服务全部 active，`is-system-running=running`，failed units 为空，`M2_SYSTEMD_QEMU_OK`。

### 4.3 必须跟进的真实目标问题

- `DT_TEXTREL` 是 T46 二进制自身的属性，不是 QEMU 产生的；任何在真实目标上对带 `TEXTREL` 的可执行文件启用 `MemoryDenyWriteExecute=yes` 的服务都会遇到同类重定位失败。因此这是 **T46 systemd 构建需要修复的问题**，当前 staging drop-in 只是为了完成 T49 QEMU 冒烟，不应作为最终 rootfs 的永久策略。
- 建议修复方向：以 PIE/无 TEXTREL 方式重建 systemd 可执行文件（例如确保为可执行文件启用 `-fPIE -pie` / Meson `b_pie=true`，或确认 LoongArch 链接器参数），并用 `readelf -d` 检查 T46 所有 systemd/udev 可执行文件无 `DT_TEXTREL`；随后删除上述 `MemoryDenyWriteExecute=no` drop-in 重跑 QEMU/Loongson 主机测试。
- 相关快照：最终 rootfs 的 systemd 包来自 `data/processed/w3-build/systemd/` T46 输出；T49 没有覆盖或重构建 T46 产物。

## 5. 限制、阻塞与后续

- **extraction-only 限制**：rootfs 由 `dpkg-deb -x` 叠加，没有真实 dpkg 数据库，未运行 maintainer scripts；本次验证的是启动与 systemd/dbus/kmod 运行，不替代 T48/qa-dpkg 的 dpkg 安装/升级测试。真实 rootfs 组装仍应按 T48/apt 流程安装这些包并保留 maintainer scripts，或用等价的 `/var/lib/dpkg/status`/脚本层实现。
- **libnss-mymachines/systemd-container**：仍排除；`libnss-mymachines` Depends 精确版本 `systemd-container`，需非 stage1 全量构建后才能放入 rootfs。本 rootfs 不含这两个包。
- **kmod-static-nodes**：当前 initramfs 无 `/lib/modules/6.8.12/modules.devname` 条件文件，unit 被条件跳过（inactive）；在带内核模块树的最终 rootfs 中应会启用。`systemd-modules-load` active、kmod 31 与 kmod.service unit 已验证。
- **rootfs 包集**：37 个叠加包中 `libsystemd-dev`/`libudev-dev` 是 T46 19 包集合的一部分；若最终最小 rootfs 不需要 dev headers 可去掉（`systemd-dev` 仍因 `systemd` Depends 保留）。`libpam-runtime` 取自既有 `data/processed/w3-build/pam/` 构建产物。
- **无额外 runtime 构建**：本次没有发现“已有构建池中完全不存在的 runtime 包”（除已知的 `systemd-container`/`libnss-mymachines` 跳过项）；未写共享 target-sysroot/target-shlibs。
- **基线异常**：`rootfs-w3-m2-closure` 中遗留 x86-64 `/usr/bin/locale-check`；本副本已移除，原基线保留待后续清理/重建基线。
- **约束遵守**：未使用 SSH/Loongson 主机、BMC、kexec；未安装宿主包；未改共享 `toolchain-cross-bin/`、`target-sysroot`、`target-shlibs.local`；未改 README/docs/handoff；未 git commit；未修改原 rootfs/ISO 或 T46 artifacts。

## 6. Loongson 主机（lead 侧）复跑命令

前提：主机上 QEMU 9.1 路径按 `docs/work/m1-vm.md` 为
`/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64`，并同步本任务 initramfs
（SHA256 应匹配 `0078029d2e8452f4dc5ff6d1eb8585cc730fdd2e7b5f0a8848836ff28122b6f1`）与脚本/内核；
若使用主机已有 `vmlinux`，请先核对其 SHA256 是否为
`60232e5fea9c0bfc770d0cdbe78a5ea4f82592a9bf467dc5649e1c6d5a2290ee`（不同 kernel 不保证同样结果）。

```bash
# 在龙芯主机上（仅 QEMU，不需要 BMC/kexec）
QEMU=/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64 \
KERNEL=/home/m1-vm/artifacts/vmlinux \
INITRAMFS=/home/m1-vm/m2-systemd/m2-systemd-initramfs.cpio.gz \
M2_SYSTEMD_QEMU_LOG=/home/m1-vm/m2-systemd/m2-systemd-qemu-host.log \
TIMEOUT=420 \
bash scripts/test/m2-systemd-qemu.sh
```

等价原始 QEMU 命令（沿用上块的 `QEMU`/`KERNEL`/`INITRAMFS` 变量；串口日志重定向）：

```bash
M2_SYSTEMD_QEMU_LOG=/home/m1-vm/m2-systemd/m2-systemd-qemu-host-console.log
"$QEMU" -accel tcg -machine virt -cpu la464 -m 2G -smp 1 \
  -kernel "$KERNEL" -initrd "$INITRAMFS" \
  -append "console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1 systemd.log_level=info" \
  -nographic -no-reboot > "$M2_SYSTEMD_QEMU_LOG" 2>&1
```

本地 QEMU 实际命令和结果见 `reports/work/m2-systemd-qemu.log`；脚本在检测到 `M2_SYSTEMD_QEMU_DONE` 后主动终止 QEMU。

## 7. 交付脚本与证据索引

新增脚本：

- `scripts/test/m2-systemd-qemu-rootfs.sh`：复制专用 rootfs、叠加 37 包、配置 init/machine-id/smoke unit/drop-ins、调用闭合审计、打包 initramfs。
- `scripts/test/m2-systemd-qemu-check.py`：37 包 Depends/Pre-Depends 与 739 ELF NEEDED/interpreter 的静态闭合审计，写 `reports/work/m2-systemd-qemu-closure.tsv`。
- `scripts/test/m2-systemd-qemu.sh`：QEMU 9.1.0 TCG 启动、串口 markers 收集、`M2_SYSTEMD_QEMU_OK/PARTIAL/FAIL` 判定；支持 `QEMU`/`KERNEL`/`INITRAMFS`/`M2_SYSTEMD_QEMU_LOG` 覆盖，供 Loongson 主机复用。

关键日志/证据：

```text
reports/work/m2-systemd-qemu-rootfs.log        # rootfs 构建 + 静态闭合 OK
reports/work/m2-systemd-qemu.log               # 最终 QEMU 成功日志（M2_SYSTEMD_QEMU_OK）
reports/work/m2-systemd-qemu-attempt1.log      # 第一轮：markers 丢失/三服务失败
reports/work/m2-systemd-qemu-attempt2.log      # 第二轮：无效 console specifier
reports/work/m2-systemd-qemu-attempt3.log      # 第三轮：捕获 loader TEXTREL/mprotect 错误
reports/work/m2-systemd-qemu-packages.tsv      # 37 包版本/架构/sha256/source deb
reports/work/m2-systemd-qemu-closure.tsv       # 37 包 Depends/Pre-Depends/Provides 审计表
reports/work/m2-systemd-qemu-initramfs.sha256  # initramfs sha256
reports/work/m2-systemd-qemu-artifacts.log     # QEMU/kernel/initramfs/脚本/日志哈希与最终 markers
```

最终产物仍位于 `data/processed/rootfs-w3-m2-systemd`（163M）与 `data/processed/m2-systemd-initramfs.cpio.gz`（57,013,748 B，SHA256 `0078029d…`）；未覆盖 T46 artifacts。
