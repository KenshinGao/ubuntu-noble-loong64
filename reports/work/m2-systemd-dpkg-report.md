# M2 T55：T48 真实 dpkg 闭包 + T52 PIE systemd 集成与本地 QEMU 验证报告

- 日期：2026-12-27（Asia/Shanghai）
- Owner：`qa-dpkg`（subagent of `lead`）
- 工作区：`/data/dsh/ubuntu-loongarch64`
- 范围：以 T48 的 100 包真实 dpkg rootfs 为起点，加入 T52 PIE systemd / T46 kmod/dbus / T48 运行时依赖，使用真实 `dpkg` 和 maintainer scripts 建立新的 staging rootfs 与 initramfs，在本地 QEMU 9.1.0 TCG 中验证 systemd PID1、D-Bus、journald/udev/modules-load、kmod、dpkg DB、chrony 和 apt。
- **本地 QEMU 最终结果：PASS（最终 rootfs 含 1 个 chrony direct-ExecStart drop-in；`MemoryDenyWriteExecute=yes` 保持不变）。**
- **Stock chrony.service 结果：FAIL（真实 blocker，见 §6）；若要求完全 stock unit、不允许任何 drop-in，则 T55 不能按本报告最终配置计为无条件 PASS，需要重建 PIE/no-TEXTREL 的 dash 或上游修复 chrony unit。**
- **Loongson host 最终 QEMU 验收尚未执行**；推荐镜像见 §8。
- 本任务不是 ISO 构建，不是 host 包安装，不是网络/apt 下载测试。

## 0. 结论摘要

| 项目 | 结果 | 关键证据 |
|---|---|---|
| T55 rootfs 真实 dpkg DB | **PASS** | `data/processed/rootfs-m2-systemd-t48`；125/125 installed；`dpkg --audit`/`dpkg -C` clean |
| 最终包集合 | **125 包** | T48 100 + 25 个 T52 新包（新增 `libsystemd0`/`libudev1` 用 T52 PIE 同版本重装，T52 有效集 36 包） |
| 真实 dpkg 安装动作 | **PASS** | 27 个动作、7 个新增层（L16–L22）；每层 rc=0、layer audit clean |
| 依赖闭包 | **PASS** | 计划依赖检查 0 missing；实际 dpkg configure 成功；最终 DB 精确匹配 125 包 |
| T48 ELF/文件审计 | **PASS** | 125 包、846 ELF、3,428 sonames、0 unresolved；10 个缺失文件均为文档/配置缺口 |
| systemd 启动（本地 QEMU） | **PASS（带 chrony drop-in）** | PID1=systemd；`is-system-running=running`；failed units=0；systemd 255.4 PIE / TEXTREL=0 |
| D-Bus | **PASS** | `dbus.service`/`dbus.socket` active；`dbus-send` ping 成功；`/run/dbus/system_bus_socket` 存在 |
| journald / udev / modules-load | **PASS** | 三者均 active；kmod 31；`systemd-modules-load` 二进制/unit 存在 |
| chrony 包/账号/配置/服务 | **PASS（使用 drop-in）** | 包 installed；`_chrony` UID/GID、`/etc/chrony/{chrony.conf,chrony.keys}`；`chrony.service` enabled + active；`MemoryDenyWriteExecute=yes` 保持 |
| apt-cache policy / apt-get --simulate | **PASS** | `apt-cache policy apt` rc=0；`apt-get --simulate install chrony` rc=0（already newest）；`--simulate check` rc=0 |
| Stock chrony.service（不带 drop-in） | **FAIL** | `/bin/sh: error while loading shared libraries: cannot make segment writable for relocation: Permission denied`；systemd degraded、failed unit=1 |
| T52 39 包原始集合 | **不可直接真实 dpkg** | 3 个包与 systemd/chrony 冲突，已排除；T52 rootfs/initramfs 原件未改 |
| T48/T52/T49/T46 原始产物 | **未改动** | T48 status `bebe3fbd…`；T52 initramfs `6fef54ad…`；T52 rootfs status 0 B |
| Host 最终验收 | **待 lead** | 推荐使用最终 initramfs，SHA `7decf7c8…` |

**最终交付镜像（推荐）**：

- `data/processed/m2-systemd-dpkg-initramfs.cpio.gz`
- 大小：**66,278,843 B**
- SHA256：**`7decf7c8286f43b02d0439c3629c6ab25fbfe38b80bfc8aaa64ebd6df900da12`**
- 内含 T55 最终 rootfs（125 包）、systemd PIE 255.4、T55 smoke service 与 chrony direct-ExecStart drop-in。

**最终 rootfs**：

- `data/processed/rootfs-m2-systemd-t48`，201 MiB
- `/var/lib/dpkg/status`：124,893 B，SHA256 `a5d96af34280e1b53039640f695e835fff2d00649025bbb223cfc9e245790d4e`
- 125 个 Package 条目，全部 `install ok installed`；无 staging deb、无 qemu-user static。

## 1. 输入与约束

只读输入：

- T48 真实 dpkg rootfs：`data/processed/m2-apt-chrony-t48-rootfs`（100 包，status SHA `bebe3fbd1f3cc5eee1cf50ec6385eba101f417390c18e0cc2241fbb5333c72ef`，未改）。
- T48 原镜像：`m2-apt-chrony-t48-initramfs.cpio.gz`（SHA `88d1840d672f76382581bdb66d282287fa63b78ebdb4c10722e02ff916fc000b`）和 `m2-apt-chrony-t48-fresh-initramfs.cpio.gz`（SHA `ae185cf8b5eef92d6f1f0d70cd9961e216ca87c3db7b9197b261945812a27fa4`），未改。
- T52 PIE systemd 候选 debs：`data/processed/m2-t52/systemd/`（19 个 .deb；T52 报告记录 112 ELF、0 TEXTREL；本任务只读使用，不依赖 T54 promotion）。
- T52 extraction-only rootfs：`data/processed/rootfs-w3-m2-systemd-t52`（status 0 B）和 `m2-systemd-t52-initramfs.cpio.gz`（SHA `6fef54ad2e7f1532888c8521d4f824e02a1698e8c38f8f39853de6aaa06955cc`），未改。
- T46 kmod/libkmod2 与 dbus runtime debs：`data/processed/w3-build/kmod/`、`data/processed/w3-build/dbus/`，未改。
- T48 运行时 helpers（util-linux/login/libpam-runtime 等）与 T52/T46 候选均在 `data/processed/` 下只读使用。

约束遵循：

- 未安装 host 包；未使用 SSH、Loongson host、BMC 或 kexec；仅本地 QEMU 9.1.0 TCG + host qemu-user。
- 未修改共享 `target-sysroot`、`target-shlibs.local`、`patches`、T46/T53 区域。
- 未修改/覆盖 T48、T52、T49 原始 rootfs/initramfs/ISO 或 T46 产物；未做 git commit；未修改 README/docs。
- T55 根文件系统/initramfs 只写入新的 `data/processed/rootfs-m2-systemd-t48*`、`data/processed/m2-systemd-dpkg-*` 与 `reports/work/m2-systemd-dpkg-*`。

## 2. 集成设计：T48 100 包 + T52 PIE systemd 有效集

### 2.1 T52 原始集合与真实 dpkg 冲突

T52 的 extraction-only rootfs 使用 T52 packages TSV 中的 39 个 overlay 包（systemd 18（不含 `libnss-mymachines`）、kmod 2、dbus 7、helpers 12）。真实 dpkg 检查发现其中 3 个不能与 T48 的目标共存，必须排除：

| 排除包 | 冲突证据 | 处理 |
|---|---|---|
| `systemd-standalone-sysusers` | 该包 `Provides: systemd-sysusers` 且 `Conflicts: systemd-sysusers`；`systemd` 提供 `systemd-sysusers`。真实 dpkg 在 L18 直接报 `conflicting packages - not installing systemd` | 排除；使用 `systemd` 自带的 sysusers 二进制/unit |
| `systemd-standalone-tmpfiles` | 该包 `Conflicts: systemd-tmpfiles`；`systemd` 提供 `systemd-tmpfiles` | 排除；使用 `systemd` 自带的 tmpfiles |
| `systemd-timesyncd` | 该包 `Conflicts: time-daemon`；T48 已安装的 `chrony` `Provides: time-daemon` | 排除；T48 的 chrony 负责时间同步 |

所以 T52 有效集合为 **36 包** = 39 − 3；T48 与这 36 包有 11 个重叠包名（其中 `libsystemd0`、`libudev1` 使用 T52 PIE 候选同版本重装，其余 9 个与 T48 相同版本保留）。最终：

- **T48 100 包保留**；
- 新增 **25 个** T52 有效包（T52 有效 36 − 已存在 11）；
- 最终 **125 包**；
- 安装动作 **27 个** = 25 个新增 + 2 个同版本 PIE 重装；
- 新增层 **7 个**（L16–L22），总计 22 层。

T55 首次真实 dpkg 尝试（128 包计划、L18 失败）的现场保留在：

- `data/processed/rootfs-m2-systemd-t48-attempt1`（失败时 117 个 Package 条目；含 staging/qemu；**不可作 PASS 使用**）
- `reports/work/m2-systemd-dpkg-rootfs-attempt1.log`（含 `systemd-standalone-sysusers conflicts with systemd-sysusers` 与 L18 失败）
- `reports/work/m2-systemd-dpkg-attempt1-install-manifest.csv` 等 attempt1 计划文件。

`libnss-mymachines` 在 T52 原始 TSV 中已不包含（需要未构建的 `systemd-container`）；最终也没有安装。`systemd-timesyncd` 与 `systemd-standalone-*` 的排除是本任务真实 dpkg 集成的额外发现，T52 的 extraction-only rootfs 没有经过 dpkg 冲突校验。

### 2.2 最终安装层级

计划脚本：`scripts/test/m2-systemd-dpkg-plan.py`。最终 action 层：

| 层 | 动作数 | 包 | 安装后累计 |
|---:|---:|---|---:|
| 16 | 8 | `libsystemd0`, `libudev1`（PIE 重装）, `libexpat1`, `libkmod2`, `libfdisk1`, `mount`, `systemd-dev`, `libnss-myhostname` | 106 |
| 17 | 7 | `kmod`, `libsystemd-shared`, `libsystemd-dev`, `libudev-dev`, `libdbus-1-3`, `dbus-system-bus-common`, `dbus-session-bus-common` | 113 |
| 18 | 2 | `systemd`, `dbus-bin` | 115 |
| 19 | 4 | `systemd-sysv`, `systemd-oomd`, `udev`, `dbus-daemon` | 119 |
| 20 | 2 | `dbus`, `libnss-systemd` | 121 |
| 21 | 2 | `systemd-resolved`, `libpam-systemd` | 123 |
| 22 | 2 | `libnss-resolve`, `dbus-user-session` | 125 |

计划验证：

- 27 个动作的 Depends/Pre-Depends 对最终 T48+T52 包名/版本/虚拟 Provides 做检查：**0 missing**。
- T48/T52 重叠包版本一致；T52 39 包的 SHA 与实际 deb 校验一致。
- 最终 manifest 125 行；expected package 文件 125 行。
- 2 个同版本重装项：`libsystemd0`、`libudev1` 来自 `data/processed/m2-t52/systemd`（T52 PIE），替换 T48 中同版本 T46 旧库。

### 2.3 真实 dpkg 安装和 DB 验证

构建脚本：`scripts/test/m2-systemd-dpkg-rootfs.sh`。以下全部为真实 dpkg 安装/maintainer scripts，不是 extraction-only：

- 源 rootfs：`m2-apt-chrony-t48-rootfs` 的完整副本；目标 `rootfs-m2-systemd-t48`。
- 6/7 层层安装实际 dpkg 动作（L16–L22），全部 `M2_SYSTEMD_DPKG_LAYER_RC ... rc=0`、`LAYER_AUDIT_CLEAN=yes`。
- 层累计：106 → 113 → 115 → 119 → 121 → 123 → **125**；与计划完全一致。
- 最终 `dpkg --audit` 和 `dpkg -C` 均 clean。
- 最终 `dpkg-query`：total=125、installed=125、`PACKAGE_COUNT=125`、`PACKAGE_LIST=exact`。
- 最终 expected/actual 对比：0 missing、0 extra、0 version mismatch、0 status bad。
- T48 目标侧 ELF/文件审计：`reports/work/m2-systemd-dpkg-installed-audit.log`，`result: PASS`：
  - manifest 125 / installed 125；missing/extra/version mismatch 均 0。
  - 包文件清单 6,591 条，实际存在 6,581 条；10 个缺失项：
    - `base-files usr/share/doc/base-files/FAQ`
    - `bzip2 usr/share/man/man1/{bunzip2.1.gz,bzcat.1.gz,bzip2recover.1.gz}`
    - `perl-base usr/share/man/man1/perl5.38.2.1`
    - `libpam-runtime usr/share/man/man7/pam.7.gz`
    - `adduser usr/share/man/man8/{addgroup.8.gz,delgroup.8.gz,deluser.local.8.gz}`
    - `systemd etc/sysctl.d/99-sysctl.conf`（基座未提供 `/etc/sysctl.conf`，属配置/文档缺口）
  - **846 个 ELF 文件、3,428 个 soname、unresolved NEEDED = 0**。
- 真实 dpkg build 备注（非失败）：
  - systemd package postinst 在 chroot 中提示 `/proc/ is not mounted` / `/sys/`，仍完成用户/组及 unit symlink 创建；最终 DB clean。
  - `kmod` postinst 出现 `sed: can't read /etc/modules`（基座无 `/etc/modules`，非致命）。
  - `systemd-resolved` postinst 将 `/etc/resolv.conf` 转为指向 `/run/systemd/resolve/stub-resolv.conf` 的符号链接。
  - systemd postinst 先以随机值初始化 machine-id；构建脚本随后设为确定性 `b7a4f2d1c3e59087654321abcdef1234`。
  - systemd package 的 unit enable links 均存在（dbus/udev/modules-load/sysusers/tmpfiles 等）；chrony 的 enable link 来自 T48。

### 2.4 T55 systemd 配置

- `/usr/sbin/init -> ../lib/systemd/systemd`（由 `systemd-sysv` 真实包提供；`/sbin/init` 解析到它）。
- `/init -> /sbin/init`；QEMU 使用 `rdinit=/sbin/init`。
- `/etc/systemd/system/default.target -> /usr/lib/systemd/system/multi-user.target`。
- 确定性 `/etc/machine-id` 0444、`/etc/hostname=loong64-m2-systemd-dpkg`、`/var/lib/dbus/machine-id -> /etc/machine-id`。
- `/usr/lib/tmpfiles.d/m2-systemd-dpkg.conf` 创建 `/run/dbus`。
- T55 smoke service `/etc/systemd/system/m2-systemd-dpkg-smoke.service` 写入 `/dev/console`；脚本 `/usr/local/sbin/m2-systemd-dpkg-smoke.sh` 为目标侧验证器。
- 源码脚本：`scripts/test/m2-systemd-dpkg-smoke.sh`、`scripts/test/m2-systemd-dpkg-qemu.sh`。
- **没有** `t49-console.conf`，**没有**任何 `MemoryDenyWriteExecute=no`；构建与 QEMU 双重检查均通过。
- 唯一 T55 服务 drop-in：`/etc/systemd/system/chrony.service.d/10-t55-direct-chronyd.conf`（见 §6）。

## 3. 本地 QEMU 最终验证

- QEMU：`data/processed/qemu-9.1-install/bin/qemu-system-loongarch64`，QEMU 9.1.0。
- Kernel：`data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux`，Linux 6.8.12；SHA `60232e5fea9c0bfc770d0cdbe78a5ea4f82592a9bf467dc5649e1c6d5a2290ee`。
- 参数：`-accel tcg -machine virt -cpu la464 -m 2G -smp 1 -kernel <vmlinux> -initrd <final initramfs> -append "console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1 systemd.log_level=info" -nographic -no-reboot`，timeout 480 s。
- 运行日志：`reports/work/m2-systemd-dpkg-qemu.log`，SHA `113afa2cf97b677ceead10712d60f4848cc977abf6168388e17d7047dd8f3485`。
- QEMU 退出：`qemu_rc=0`，`kernel_panic=no`，`checks_failed=0`，最终 **`M2_SYSTEMD_DPKG_QEMU_OK`**。

关键 markers（全部出现在最终 QEMU 日志）：

```text
M2_SYSTEMD_PID1_COMM=systemd
M2_SYSTEMD_PID1_EXE=/usr/lib/systemd/systemd
M2_SYSTEMD_VERSION=systemd 255 (255.4-1ubuntu8.19)
M2_SYSTEMD_IS_SYSTEM_RUNNING=running
M2_SYSTEMD_DBUS_SOCKET=yes
M2_SYSTEMD_DBUS_SERVICE_STATE=active
M2_SYSTEMD_DBUS_SOCKET_STATE=active
M2_SYSTEMD_DBUS_PING_OK=yes
M2_SYSTEMD_UDEV_STATE=active
M2_SYSTEMD_MODULES_LOAD_STATE=active
M2_SYSTEMD_JOURNALD_STATE=active
M2_SYSTEMD_KMOD_VERSION=kmod version 31
M2_SYSTEMD_DPKG_PACKAGE_COUNT=125
M2_SYSTEMD_DPKG_INSTALLED=125
M2_SYSTEMD_DPKG_EXPECTED=125
M2_SYSTEMD_DPKG_PACKAGE_LIST=exact
M2_SYSTEMD_DPKG_AUDIT=clean
M2_SYSTEMD_DPKG_CRC=clean
M2_SYSTEMD_DPKG_CHRONY_STATUS=install ok installed
M2_SYSTEMD_DPKG_CHRONY_VERSION=4.5-1ubuntu4.2
M2_SYSTEMD_DPKG_CHRONY_ACCOUNT=yes
M2_SYSTEMD_DPKG_CHRONY_GROUP=yes
M2_SYSTEMD_DPKG_CHRONY_CONFIG=yes
M2_SYSTEMD_DPKG_CHRONY_KEYS=yes
M2_SYSTEMD_DPKG_CHRONY_EXEC_DROPIN=yes
M2_SYSTEMD_DPKG_CHRONY_MDWX=yes
M2_SYSTEMD_DPKG_CHRONY_ENABLED=enabled
M2_SYSTEMD_DPKG_CHRONY_SERVICE_STATE=active
M2_SYSTEMD_DPKG_CHRONY_START_RC=0
M2_SYSTEMD_DPKG_CHRONYD_PRINT_RC=0
M2_SYSTEMD_DPKG_APT_POLICY_RC=0
M2_SYSTEMD_DPKG_APT_SIMULATE_RC=0
M2_SYSTEMD_DPKG_APT_SIMULATE_CHECK_RC=0
M2_SYSTEMD_DPKG_NO_MDWX_OFF=yes
M2_SYSTEMD_DPKG_NO_T49_CONSOLE_DROPINS=yes
M2_SYSTEMD_DPKG_FAILED_UNIT_COUNT=0
M2_SYSTEMD_DPKG_QEMU_OK
```

补充结果：

- systemd 状态：initial/final 均 `running`；`systemctl --failed` 为空；failed unit count=0。
- chrony：`chrony.service` boot state active（未使用 `systemctl start` 重试），enable 状态 `enabled`；`chronyc tracking` rc=0，输出 `Leap status: Not synchronised`（离线无 NTP 预期）；`chronyd -p` rc=0。
- chrony service 的 `MemoryDenyWriteExecute=yes` 在启动后的实际 unit 属性中为 `yes`（`M2_SYSTEMD_DPKG_CHRONY_MDWX=yes`）。
- apt：
  - `apt-cache policy apt` rc=0：Installed/Candidate `2.8.4ubuntu0.1`，版本表来自 `/var/lib/dpkg/status`。
  - `apt-get --simulate install chrony` rc=0：`chrony is already the newest version (4.5-1ubuntu4.2)`，0 upgraded/0 newly installed。
  - `apt-get --simulate check` rc=0。
  - 未执行 apt-get download/update；未使用网络。
- 其他 units（systemd-resolved、systemd-oomd、getty 等）未出现在 failed units；apt-daily timers 仍 enabled，但同样未产生 failed unit。

## 4. Chrony stock 配置的真实 blocker 与 T55 drop-in

### 4.1 Stock 配置失败证据

不带 chrony drop-in 的 T55 rootfs/initramfs 第一次 QEMU 启动结果：

- 主要启动 markers 均正常（PID1 systemd、D-Bus、journald/udev/modules-load、kmod 31、125 包 DB exact、apt rc=0）。
- **`chrony.service` 启动失败**；失败原因：
  ```text
  chronyd-starter.sh[228]: /bin/sh: error while loading shared libraries: cannot make segment writable for relocation: Permission denied
  chrony.service: Control process exited, code=exited, status=127/n/a
  ```
- 后果：`chrony.service` 状态 `failed`，`M2_SYSTEMD_DPKG_FAILED_UNIT_COUNT=1`，`M2_SYSTEMD_IS_SYSTEM_RUNNING=degraded`。
- 根因：T48 `/etc/systemd/system/chrony.service` 含 `MemoryDenyWriteExecute=yes`，stock `ExecStart=!/usr/lib/systemd/scripts/chronyd-starter.sh $DAEMON_OPTS` 通过 shebang 启动 `/bin/sh`；loong64 基座的 `/bin/dash` 是 `ET_EXEC` 且带 `DT_TEXTREL`，在该策略下无法加载。`/bin/bash` 与 `/usr/sbin/chronyd` 为 `ET_EXEC` 但无 `TEXTREL`。
- 这是真实目标制品/运行时 blocker，不是 QEMU 专属现象；T52 只重建了 systemd PIE，没有 PIE 的 dash。

Stock 失败证据保留（**不可用作 PASS 镜像**）：

- `data/processed/m2-systemd-dpkg-initramfs-stock-chrony-fail.cpio.gz`，66,278,010 B，SHA `b5d2ff35995a829a23c6b75c6c4202157e15b74c2c37ae37ac87d4c460bd6279`
- `reports/work/m2-systemd-dpkg-qemu-stock-chrony-fail.log`，SHA `8e5794c6a191a7bd2272de365d13b590cc135dc335159b33e520bb8e9085268d`
- `reports/work/m2-systemd-dpkg-rootfs-stock-chrony-fail.log`，SHA `7fe412df0e749a65f1a9c2d85c030310a1a2f67402eb06da849ca736fa3b2752`
- `reports/work/m2-systemd-dpkg-initramfs-stock-chrony-fail.sha256`

### 4.2 T55 最终采用的 drop-in

为在不关闭任何内存保护、不添加 T49 console drop-in 的前提下让 chrony 服务启动，T55 最终 rootfs 仅加入：

`/etc/systemd/system/chrony.service.d/10-t55-direct-chronyd.conf`：

```ini
# T55: avoid the non-PIE dash shell wrapper while keeping the stock memory
# write/execute restriction in chrony.service enabled.
[Service]
ExecStart=
ExecStart=!/usr/sbin/chronyd $DAEMON_OPTS
```

- drop-in SHA256：`f7539a0b0e54bf4b3e1d521e5d4e211d21b460a2593d9080f6e05c746a4b6004`
- **没有**设置 `MemoryDenyWriteExecute=no`；最终 unit 属性 marker 为 `CHRONY_MDWX=yes`。
- 没有 T49 console drop-in；`M2_SYSTEMD_DPKG_NO_T49_CONSOLE_DROPINS=yes`、`NO_MDWX_OFF=yes`。
- 该 drop-in 绕过了 stock shell wrapper（`chronyd-starter.sh`），直接调用无 TEXTREL 的 `/usr/sbin/chronyd` 并保留 `$DAEMON_OPTS`（`/etc/default/chrony` 为 `DAEMON_OPTS="-F 1"`）。
- 使用该 drop-in 的最终 rootfs 在 QEMU 中：`chrony.service` enabled + active、`is-system-running=running`、failed units=0。

**决定点（请 lead 决定）**：如果最终 M2/M4 要求严格 stock `chrony.service`、不允许 T55 此类 drop-in，则必须重建 PIE/no-TEXTREL 的 `/bin/dash`（或调整 chrony 包 unit），之后去掉 drop-in 再验收；T55 当前 PASS 依赖该 drop-in。已有 stock 失败证据可直接作为该修复任务的输入。

## 5. 交付物与精确哈希

### 5.1 最终 rootfs / 镜像

| 路径 | 大小 | SHA256 | 说明 |
|---|---:|---|---|
| `data/processed/rootfs-m2-systemd-t48` | 201 MiB | 目录 | 最终 125 包真实 dpkg rootfs；无 staging deb/qemu static |
| `data/processed/rootfs-m2-systemd-t48/var/lib/dpkg/status` | 124,893 B | `a5d96af34280e1b53039640f695e835fff2d00649025bbb223cfc9e245790d4e` | 125 个 Package，全部 installed |
| `data/processed/m2-systemd-dpkg-initramfs.cpio.gz` | 66,278,843 B | `7decf7c8286f43b02d0439c3629c6ab25fbfe38b80bfc8aaa64ebd6df900da12` | **最终 host 验收镜像**（含 chrony drop-in） |
| `data/processed/m2-systemd-dpkg-initramfs-stock-chrony-fail.cpio.gz` | 66,278,010 B | `b5d2ff35995a829a23c6b75c6c4202157e15b74c2c37ae37ac87d4c460bd6279` | stock chrony 失败证据，不作为 PASS |
| `data/processed/rootfs-m2-systemd-t48-attempt1` | 目录 | — | T52 冲突的首次失败 rootfs（117 个 Package 条目；含 staging），不可用 |

### 5.2 计划/审计/日志

| 路径 | SHA256 | 说明 |
|---|---|---|
| `reports/work/m2-systemd-dpkg-install-manifest.csv` | `3a483523abbe808ba151a5023a0e600e4623fce329fe8c3b9eb2d1dc157fac67` | 最终 125 包 manifest |
| `reports/work/m2-systemd-dpkg-install-layers.tsv` | `cba27c7dc523f12ca3ea484617816d941082c2cd21ca9fe185cef448e5b4eef9` | 27 个真实 dpkg 动作/7 层 |
| `reports/work/m2-systemd-dpkg-layer-counts.tsv` | `cb9806db5fce76a5a6cf671dc442ad31b59077e742d59bd910b9dc81fa5ed3bb` | 层动作数/安装后累计 |
| `reports/work/m2-systemd-dpkg-expected-packages.tsv` | `39026aa16b47fa6738d551701f6fe999bd9cf4a06d5599c67d70e14e4d5dd221` | expected 125 包（package/version） |
| `reports/work/m2-systemd-dpkg-final-packages.tsv` | `551ed6ac4f61006d22f56c670bfeb274bee3b8576eced99de6def36a9f477ec5` | 实际 dpkg-query 125 包（含 status） |
| `reports/work/m2-systemd-dpkg-installed-audit.log` | `07d23f4f4aa4188bec0940ca16123c5cf0598eff8fc04db7a9c95bcf6d687a58` | 125 包 ELF/文件审计 PASS（846 ELF / 3,428 sonames / 0 unresolved） |
| `reports/work/m2-systemd-dpkg-rootfs.log` | `2fa9915f4ce72addcb59c5dbd978ee5b5c565d7110c18da530a5dc2bf94f1494` | 最终 rootfs 构建日志 |
| `reports/work/m2-systemd-dpkg-qemu.log` | `113afa2cf97b677ceead10712d60f4848cc977abf6168388e17d7047dd8f3485` | 最终 QEMU PASS 日志 |
| `reports/work/m2-systemd-dpkg-qemu-stock-chrony-fail.log` | `8e5794c6a191a7bd2272de365d13b590cc135dc335159b33e520bb8e9085268d` | stock chrony 失败 QEMU 日志 |
| `reports/work/m2-systemd-dpkg-rootfs-stock-chrony-fail.log` | `7fe412df0e749a65f1a9c2d85c030310a1a2f67402eb06da849ca736fa3b2752` | 不含 chrony drop-in 的构建日志 |
| `reports/work/m2-systemd-dpkg-rootfs-attempt1.log` | — | 首次 128 包计划在 L18 的 dpkg 冲突失败日志 |
| `reports/work/m2-systemd-dpkg-attempt1-install-manifest.csv` | — | attempt1 128 包计划（保留） |
| `reports/work/m2-systemd-dpkg-attempt1-install-layers.tsv` | — | attempt1 层计划（保留） |

### 5.3 脚本

| 脚本 | SHA256 | 用途 |
|---|---|---|
| `scripts/test/m2-systemd-dpkg-plan.py` | `1154f7f27a66a9d4ee4326138373ba7341c687defcb5b77aa3244762bbcfa1d0` | T52 有效集/冲突排除/125 包计划/依赖检查 |
| `scripts/test/m2-systemd-dpkg-rootfs.sh` | `7d6f6d122bf8a004c8dda47f557ff5cb82cca6b547fbd765ba1c1ec15f458042` | 复制 T48、真实 dpkg 安装、DB/ELF 验证、systemd 配置、initramfs |
| `scripts/test/m2-systemd-dpkg-smoke.sh` | `408b761f78a96a514e6c40060a6d8aa3f1051a5e6e5705e910724c1a9d07102f` | QEMU 内 T55 markers / dpkg / systemd / chrony / apt 验证 |
| `scripts/test/m2-systemd-dpkg-qemu.sh` | `946ff4f1ecbdb84ec965458eb19647d4ade1ecbecfc8b596bd3b76ba61372b6b` | 本地 QEMU 9.1 TCG runner + marker 判定 |

### 5.4 未改动输入校验

| 路径 | 当前 SHA / 状态 |
|---|---|
| `data/processed/m2-apt-chrony-t48-rootfs/var/lib/dpkg/status` | `bebe3fbd1f3cc5eee1cf50ec6385eba101f417390c18e0cc2241fbb5333c72ef` |
| `data/processed/m2-apt-chrony-t48-initramfs.cpio.gz` | `88d1840d672f76382581bdb66d282287fa63b78ebdb4c10722e02ff916fc000b` |
| `data/processed/m2-apt-chrony-t48-fresh-initramfs.cpio.gz` | `ae185cf8b5eef92d6f1f0d70cd9961e216ca87c3db7b9197b261945812a27fa4` |
| `data/processed/m2-systemd-t52-initramfs.cpio.gz` | `6fef54ad2e7f1532888c8521d4f824e02a1698e8c38f8f39853de6aaa06955cc` |
| `data/processed/rootfs-w3-m2-systemd-t52/var/lib/dpkg/status` | 0 B |
| 最终 rootfs 中 `M2_SYSTEMD_DPKG_SYSTEMD_PIE` / TEXTREL | `yes` / `0` |

## 6. 失败/偏差历史（均保留）

1. **T55 attempt1（128 包计划）**：L18 dpkg 失败，`systemd-standalone-sysusers conflicts with systemd-sysusers`；`rootfs-m2-systemd-t48-attempt1` 保留。由此排除 3 个冲突包，得到 T52 有效 36 包/最终 125 包。
2. **Stock chrony**：无 drop-in 时 `chrony.service` 在 `MemoryDenyWriteExecute=yes` 下因 `/bin/sh`（dash）TEXTREL 失败；stock initramfs/日志保留。
3. **T55 最终**：加入 §4.2 的 `ExecStart` drop-in（不改任何内存保护设置、不加 console drop-in），最终 PASS。
4. 中间 pre-rebuild 测试镜像 `data/processed/m2-systemd-dpkg-initramfs-chrony-test.cpio.gz`（SHA `ef2857b734e97dc3dec11c8ab40e1e004b1d7b01b8b1b6d0dcac177410ba4d89`）和 `reports/work/m2-systemd-dpkg-qemu-chrony-test.log` 保留作诊断，但不是最终验收镜像。

## 7. 限制与未覆盖项

- **Host 最终验收未执行**：本地 QEMU 9.1.0 TCG 通过；Loongson host 的最终 QEMU 验收留给 lead。
- **Chrony stock-unit blocker**：最终 PASS 依赖保留 MDWX=yes 的 direct-ExecStart drop-in；stock `chrony.service` 的 `/bin/sh` wrapper 失败见 §4。若不允许该 drop-in，需要 PIE/no-TEXTREL dash 或 chrony unit 修复。
- **T52 有效集不是完整 39 包**：排除 `systemd-standalone-sysusers`、`systemd-standalone-tmpfiles`、`systemd-timesyncd`；最终 125 包。T52 rootfs 是 extraction-only，其 39 包集合不能直接由真实 dpkg 安装。`libnss-mymachines` 本来就不在 T52 TSV（缺 `systemd-container`）。
- **离线验证**：未配置真实网络/NTP；chrony `tracking` 为 `Not synchronised`（daemon 正常运行）；apt 仅做 policy 和 `--simulate`，未下载/更新软件包。
- **systemd 服务范围**：验证了 PID1、D-Bus、journald、udev、modules-load、chrony、kmod、apt 相关状态与 failed units；未逐个验证所有可选 units（ resolutions/oomd getty 等由 QEMU 正常启动且无 failed unit）。
- **`systemd` postinst 在 qemu-user chroot 无 `/proc` 的警告**：构建阶段非致命；最终 QEMU 引导后 systemd 正常。`kmod` 的 `sed: can't read /etc/modules` 也是基座配置缺口。
- **文档/配置缺口**：T48 audit 10 个缺失项；`systemd etc/sysctl.d/99-sysctl.conf` 缺失，未影响启动或 failed units；其余为 T48 已知文档链接。
- **镜像为 initramfs 测试环境**：`/init` 指向 systemd；没有磁盘/分区/引导加载器；不是 ISO；不能替代 host 固件/镜像验收。
- **无 host package install / SSH / BMC / kexec / git / docs 变更**。
- **T54 promotion**：未依赖 `data/processed/w3-build/systemd` 的 T54 更新；只使用 T52 candidate 目录。共享 target-sysroot/target-shlibs 未触碰。

## 8. Host QEMU 最终验证

上传/放置（路径由 lead 选择）：

- **推荐最终镜像**：`data/processed/m2-systemd-dpkg-initramfs.cpio.gz`，66,278,843 B，SHA `7decf7c8286f43b02d0439c3629c6ab25fbfe38b80bfc8aaa64ebd6df900da12`。
- 不要使用 `m2-systemd-dpkg-initramfs-stock-chrony-fail.cpio.gz`（stock chrony 失败）或 `...-chrony-test.cpio.gz`（中间诊断）作为最终验收镜像。

Host 命令示例（QEMU 9.1，TCG）：

```bash
HOST_DIR=/path/on/loongson-host/m2-systemd-dpkg
QEMU=/path/to/qemu-9.1-install/bin/qemu-system-loongarch64
VMLINUX=/path/to/vmlinux

"$QEMU" \
  -accel tcg -machine virt -cpu la464 -m 2G -smp 1 \
  -kernel "$VMLINUX" \
  -initrd "$HOST_DIR/m2-systemd-dpkg-initramfs.cpio.gz" \
  -append "console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1 systemd.log_level=info" \
  -nographic -no-reboot
```

期望最终标记：

- `M2_SYSTEMD_PID1_COMM=systemd`、`M2_SYSTEMD_PID1_EXE=/usr/lib/systemd/systemd`
- `M2_SYSTEMD_IS_SYSTEM_RUNNING=running`
- `M2_SYSTEMD_DBUS_SOCKET=yes`、`M2_SYSTEMD_DBUS_PING_OK=yes`
- `M2_SYSTEMD_JOURNALD_STATE=active`、`M2_SYSTEMD_UDEV_STATE=active`、`M2_SYSTEMD_MODULES_LOAD_STATE=active`
- `M2_SYSTEMD_KMOD_VERSION=kmod version 31`
- `M2_SYSTEMD_DPKG_PACKAGE_COUNT=125`、`M2_SYSTEMD_DPKG_PACKAGE_LIST=exact`、`M2_SYSTEMD_DPKG_AUDIT=clean`、`M2_SYSTEMD_DPKG_CRC=clean`
- `M2_SYSTEMD_DPKG_CHRONY_SERVICE_STATE=active`、`M2_SYSTEMD_DPKG_CHRONY_MDWX=yes`、`M2_SYSTEMD_DPKG_CHRONY_ENABLED=enabled`
- `M2_SYSTEMD_DPKG_FAILED_UNIT_COUNT=0`
- 若使用仓库 runner `scripts/test/m2-systemd-dpkg-qemu.sh`，最终为 `M2_SYSTEMD_DPKG_QEMU_OK`。

注：host 的最终验收仍依赖 lead 完成；本报告只覆盖本地 x86 host 的 QEMU 9.1.0 TCG 和 qemu-user 验证。

## 9. 快速路径

- 最终报告：`reports/work/m2-systemd-dpkg-report.md`
- 最终 rootfs：`data/processed/rootfs-m2-systemd-t48`
- 最终 initramfs：`data/processed/m2-systemd-dpkg-initramfs.cpio.gz`
- 最终 QEMU 日志：`reports/work/m2-systemd-dpkg-qemu.log`
- 最终构建日志：`reports/work/m2-systemd-dpkg-rootfs.log`
- 最终 DB/ELF 审计：`reports/work/m2-systemd-dpkg-installed-audit.log`
- 最终计划：`reports/work/m2-systemd-dpkg-install-manifest.csv` / `...-install-layers.tsv` / `...-layer-counts.tsv`
- Stock chrony 失败：`data/processed/m2-systemd-dpkg-initramfs-stock-chrony-fail.cpio.gz`、`reports/work/m2-systemd-dpkg-qemu-stock-chrony-fail.log`
- T52 冲突失败 attempt1：`data/processed/rootfs-m2-systemd-t48-attempt1`、`reports/work/m2-systemd-dpkg-rootfs-attempt1.log`
- 脚本：`scripts/test/m2-systemd-dpkg-plan.py`、`m2-systemd-dpkg-rootfs.sh`、`m2-systemd-dpkg-smoke.sh`、`m2-systemd-dpkg-qemu.sh`
