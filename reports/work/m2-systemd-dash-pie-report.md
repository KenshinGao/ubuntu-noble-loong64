# M2 T57：PIE/no-TEXTREL dash 修复与 stock chrony.service 验证报告

- 日期：2026-12-27（Asia/Shanghai）
- Owner：`qa-dpkg`（subagent of `lead`）
- 工作区：`/data/dsh/ubuntu-loongarch64`
- 目标：消除 T55 中 **stock chrony.service** 在 `MemoryDenyWriteExecute=yes` 下因 `/bin/sh`（dash）非 PIE/TEXTREL 失败的 blocker；不保留 T55 的 chrony direct-ExecStart drop-in。
- **结果：T57 本地 QEMU 9.1.0 TCG PASS。** 在 T57 最终 rootfs 中，`chrony.service` 使用 stock wrapper `/usr/lib/systemd/scripts/chronyd-starter.sh`、**没有任何 chrony drop-in**、`MemoryDenyWriteExecute=yes` 保持，仍为 `active`；systemd `running`，failed units=0。
- **Host 最终验收留给 lead**；推荐镜像见 §7。
- T55 最终 rootfs/initramfs、stock-fail 证据、T48/T52 原件均未改。

## 0. 结论摘要

| 项目 | 结果 | 证据 |
|---|---|---|
| dash 源码/版本 | **Ubuntu Noble 0.5.12-6ubuntu5** | `data/raw/w3/dash/dash_0.5.12-6ubuntu5.dsc` |
| PIE dash 构建 | **PASS** | `data/processed/m2-t57/dash/dash_0.5.12-6ubuntu5_loong64.deb`；`-fPIE` 35 条编译命令、`-pie` 1 条链接命令 |
| 新 `/usr/bin/dash` ELF | **DYN (PIE)**，**TEXTREL=0** | `readelf -h`/`readelf -d`；`M2_SYSTEMD_DASH_ELF_TYPE=DYN`、`M2_SYSTEMD_DASH_TEXTREL=0` |
| 旧 dash 对比 | 旧二进制 ET_EXEC + TEXTREL；新主版本/版本不变 | 旧 `/usr/bin/dash` `23c408c8…` → 新 `2c58d3db…`；旧 W3 dash `.deb` 未改 |
| T57 rootfs 真实 dpkg | **PASS** | 从 T55 最终 rootfs 复制；`dpkg -i` 新 dash rc=0；125/125 installed；`dpkg --audit`/`-C` clean |
| 包集合 | **125 包不变** | 包名/版本/状态查询与 T55 完全一致；`m2-systemd-dash-package-diff.txt` 为空 |
| ELF/文件审计 | **PASS** | 125 包、846 ELF、3,428 sonames、0 unresolved；同 T55 的 10 个已知文档/配置缺口 |
| T55 drop-in 移除 | **PASS** | T57 rootfs 无 `/etc/systemd/system/chrony.service.d`、无 `10-t55-direct-chronyd.conf` |
| Stock chrony.service（本地 QEMU） | **PASS** | 无任何 chrony drop-in；`M2_SYSTEMD_DPKG_CHRONY_MDWX=yes`；`CHRONY_BOOT_STATE=active`、`SERVICE_STATE=active`、`START_RC=0` |
| systemd/D-Bus/journald/udev/modules-load/kmod | **PASS** | PID1 systemd、`running`、failed units=0；D-Bus active/ping；kmod 31 |
| apt | **PASS** | `apt-cache policy` rc=0；`apt-get --simulate install chrony` rc=0；`--simulate check` rc=0 |
| T55/T48/T52 原件 | **未改** | T55 status `a5d96af3…`；T55 initramfs `7decf7c8…`；T48 status `bebe3fbd…`；T52 initramfs `6fef54ad…` |
| Host 最终 QEMU | **待 lead** | 推荐 T57 镜像 SHA `1c434d27…` |

**最终 T57 镜像（推荐 Host 验收）**

- `data/processed/m2-systemd-dashpie-initramfs.cpio.gz`
- 大小：**66,283,790 B**
- SHA256：**`1c434d2729036ba06360d3cde41efa7bbfb4da750b508d9c028c291226d33a4c`**
- 内含 T57 最终 rootfs：125 包、PIE dash、T57 stock-chrony smoke service；**无 chrony drop-in**。

**T57 rootfs**

- `data/processed/rootfs-m2-systemd-t48-dashpie`，201 MiB
- `/var/lib/dpkg/status`：**124,885 B**，SHA256 **`4ba296a12e83763a00fc204323ae82444de384fbf857e5aa91f332ffe1ead3f6`**
- 125 个 Package；无 staging deb、无 qemu-user static。

## 1. T55 真实 blocker 回顾

T55 最终 rootfs（`data/processed/rootfs-m2-systemd-t48`）在 stock `chrony.service` 下失败：

```text
/bin/sh: error while loading shared libraries: cannot make segment writable for relocation: Permission denied
chrony.service: Control process exited, code=exited, status=127/n/a
```

- 根因：stock `chrony.service` 的 `ExecStart=!/usr/lib/systemd/scripts/chronyd-starter.sh $DAEMON_OPTS` 通过 shebang 启动 `/bin/sh`；`/bin/sh -> dash`，旧 `/bin/dash` 为 **ET_EXEC + DT_TEXTREL**，在 unit 的 `MemoryDenyWriteExecute=yes` 下无法完成 text relocation。
- T55 临时方案：`chrony.service.d/10-t55-direct-chronyd.conf`，直接 `ExecStart=!/usr/sbin/chronyd $DAEMON_OPTS`；保留 MDWX=yes，但绕过了 stock wrapper。T55 报告已将该限制列为待解决项。
- T57 目标：用 PIE/no-TEXTREL dash 替换旧 dash，删除该 drop-in，验证 **stock chrony.service** 可以正常启动，不再修改 chrony unit。

## 2. T57 dash 构建

### 2.1 输入与源码

- 源包：`data/raw/w3/dash/dash_0.5.12-6ubuntu5.dsc`（Ubuntu Noble）。
- 原始 W3 构建：`data/processed/w3-build/dash/`；其 dash `.deb` 保持只读。
- 隔离输出：`OUTROOT=data/processed/m2-t57/dash`（新建）。
- 源文件完整解包，未打任何 source/patch diff；`debian/rules` SHA 与原始构建目录一致：
  - `17292e41c4e8ba3a2b68b2c6893149517304f21138b7f2f62e6e49c8b419fbd9`
- 原始 W3 dash .deb 未改：
  - SHA256 `8c46a11db2d863e449ea5ad0c43f75ee958fa2186ed1353a181596368ab6abc2`

### 2.2 为什么需要显式 PIE（不含 git/source patch）

`debian/rules` 已设置 `DEB_BUILD_MAINT_OPTIONS=hardening=+all`，但：
- 在 loong64 cross 下 `dpkg-buildflags` 将 PIE 视为 builtin，实际 CFLAGS/LDFLAGS 未包含 `-fPIE/-pie`；
- 旧 W3 dash 构建日志中的 CFLAGS/LDFLAGS 没有 PIE；
- 结果 `/bin/dash` 为 ET_EXEC 并带 TEXTREL。

T57 构建脚本在隔离构建环境显式追加：

```text
DEB_CFLAGS_APPEND=-fPIE
DEB_LDFLAGS_APPEND=-L.../target-sysroot/usr/lib/loongarch64-linux-gnu \
  -Wl,-rpath-link,.../target-sysroot/usr/lib/loongarch64-linux-gnu -pie
DEB_BUILD_PROFILES='nocheck nodoc'
DEB_BUILD_OPTIONS='nocheck nodoc'
```

构建命令：

```bash
dpkg-buildpackage -a loong64 -d -b -uc -us -j2
```

构建日志验证：
- `compile_pie_lines=35`（编译命令包含 `-fPIE`）
- `link_pie_lines=1`（dash 链接命令包含 `-pie`）
- `M2_SYSTEMD_DASH_ELF_TYPE=DYN`
- `M2_SYSTEMD_DASH_TEXTREL=0`
- `ORIGINAL_DASH_DEB_UNCHANGED=yes`
- `SOURCE_RULES_UNCHANGED=yes`
- `M2_SYSTEMD_DASH_BUILD_OK`

脚本：`scripts/test/m2-systemd-dash-build.sh`。

### 2.3 新 dash 产物

| 项目 | Old T55/W3 | New T57 |
|---|---|---|
| dash package | `0.5.12-6ubuntu5` | `0.5.12-6ubuntu5` |
| dash .deb SHA256 | `8c46a11db2d863e449ea5ad0c43f75ee958fa2186ed1353a181596368ab6abc2` | `4b7fc6c89a12048fcaca5fd63be1f16d33e8dd80064fed2fc1f125484ed40ca0` |
| `/usr/bin/dash` ELF | ET_EXEC, TEXTREL present, size 134,888 | **DYN (PIE), TEXTREL absent, size 134,984** |
| `/usr/bin/dash` SHA256 | `23c408c8662d8893e3b5a259e4ce54d1662e503bed3323fc5c00e510bcdd3818` | `2c58d3dba15652f4ac5a88ed04f25962444ba8565a7ce1ee0dd1a7f036543e27` |
| 安装路径 | `/usr/bin/dash`；`/bin -> usr/bin`；`/bin/sh -> dash` | 同布局，替换后仍为 `/bin/sh -> dash` |
| 旧 artifacts | 保留在原 W3 目录 | 未覆盖/未删除 |

新 `.deb` 输出还包括 `ash_0.5.12-6ubuntu5_all.deb`、`dash-dbgsym_0.5.12-6ubuntu5_loong64.ddeb`、buildinfo/changes。

### 2.4 包控制字段差异（透明记录）

新/旧 dash `.deb` 仅有 1 个 control 字段差异：

```diff
-Pre-Depends: libc6:loong64 (>= 2.39)
+Pre-Depends: libc6 (>= 2.39)
```

- 差异文件：`reports/work/m2-systemd-dash-deb-control.diff`。
- 原因：重建包的控制字段解析未带旧 W3 包的 arch-qualified 形式；依赖语义仍满足，`dpkg -i` 成功，包名/版本/已安装状态不变。
- 这是 T57 新 dash 包与旧 W3 包唯一的 control 元数据 delta；**没有源码/打包规则 diff**。如果严格要求 control 字节一致，可另行重建/规范化，但不是 PIE 修复的 blocker。
- 该字段差异也解释了 `var/lib/dpkg/status` 内容/hash 变化（仅 dash stanza 的 Pre-Depends；包集合/版本/状态无变化）。

## 3. T57 rootfs：真实 dpkg 替换与 drop-in 移除

脚本：`scripts/test/m2-systemd-dash-rootfs.sh`。

### 3.1 构建内容

- 起点：T55 最终 rootfs（125 包、真实 DB、PIE systemd）的完整副本 `rootfs-m2-systemd-t48-dashpie`；T55 原件只读。
- 真实 dpkg 动作：`dpkg --force-confdef --force-confold -i /m2-t57-debs/dash_0.5.12-6ubuntu5_loong64.deb`，rc=0。
- 删除 T55 的 `chrony.service.d/10-t55-direct-chronyd.conf`，并删除空目录。
- 删除 T55 的测试 fixture（`m2-systemd-dpkg-smoke.service`、enable symlink、`m2-systemd-dpkg-smoke.sh`）；安装 T57 fixture（`m2-systemd-dash-smoke.service`、enable symlink、`m2-systemd-dash-smoke.sh`）。
- **未修改 stock** `/usr/lib/systemd/system/chrony.service`；未加入任何 chrony drop-in、无 T49 console drop-in、无 `MemoryDenyWriteExecute=no`。
- 无包依赖变化；无其他包安装/删除；临时 qemu-user static 与 staging deb 在验证后移除。

### 3.2 真实 DB / ELF 验证

- `dpkg --audit` clean、`dpkg -C` clean。
- 包计数：`M2_SYSTEMD_DASH_PACKAGE_COUNT=125`、`PACKAGE_INSTALLED=125`。
- 与 T55 最终包集合（包名/版本/状态）比较：`PACKAGE_SET_DIFF=none`；`reports/work/m2-systemd-dash-package-diff.txt` 为空。
- `/bin/sh` 仍为 `dash` symlink；qemu-user 执行 `/bin/sh -c` 输出 `M2_T57_DASH_SH_OK`。
- 新 `/usr/bin/dash`：**Type DYN**，**TEXTREL count 0**，与构建候选二进制字节一致。
- 安装后审计（T48/T55 同一审计脚本）：
  - 125/125 installed；0 missing packages；0 version mismatch；0 status bad。
  - 6,591 包文件条目，6,581 存在；仍为 T55 的 10 个已知文档/配置缺口（含 `systemd etc/sysctl.d/99-sysctl.conf`）。
  - **846 ELF、3,428 sonames、0 unresolved NEEDED**；`result: PASS`。
- 静态 policy：`M2_SYSTEMD_DASH_CHRONY_DROPIN_COUNT=0`、`M2_SYSTEMD_DPKG_NO_MDWX_OFF=yes`、`M2_SYSTEMD_DPKG_NO_T49_CONSOLE_DROPINS=yes`。
- stock chrony unit 静态检查：`MemoryDenyWriteExecute=yes`、`ExecStart=!/usr/lib/systemd/scripts/chronyd-starter.sh` 原样存在。

### 3.3 Rootfs diff（T57 vs T55）

- 差异工具：`scripts/test/m2-systemd-dash-rootfs-diff.py`，按文件类型、mode、symlink target、SHA256（普通文件）、device major/minor 比较，不跟随 symlink。原因：T55/T57 rootfs 有意包含 dangling symlinks 与 device nodes，普通 `diff -qr` 会因 dangling symlink 返回 rc=2。
- 结果文件：`reports/work/m2-systemd-dash-rootfs-diff.txt`，**27 行**，`added=3 removed=5 changed=5`：
  - removed：T55 `chrony.service.d` 目录及其 drop-in；T55 smoke service、enable symlink、smoke script（共 5 项）。
  - added：T57 smoke service、enable symlink、smoke script（共 3 项）。
  - changed：`usr/bin/dash`（旧二进制→PIE）、`var/lib/dpkg/info/dash.md5sums`、`var/lib/dpkg/status`（Pre-Depends 字段 delta）、`var/lib/dpkg/status-old`（备份变为前一个 status）、`var/log/dpkg.log`。
- 未发现其他文件变更；`/dev` 设备节点未变、dangling symlinks 未变、其余 T55 内容一致。
- T57 `status` 大小 124,885 B、SHA `4ba296…`；T55 status 124,893 B、SHA `a5d96af3…`。变化来自新 dash control 的 `Pre-Depends: libc6`（见 §2.4），非包集合变化。

## 4. 本地 QEMU 最终验证

- QEMU 9.1.0、`-accel tcg -machine virt -cpu la464 -m 2G -smp 1`、Linux 6.8.12、`rdinit=/sbin/init`、multi-user target。
- 命令：通过 `scripts/test/m2-systemd-dash-qemu.sh`，日志 `reports/work/m2-systemd-dash-qemu.log`（SHA `0a1fbad1…`）。
- `qemu_rc=0`、`kernel_panic=no`、`checks_failed=0`、最终 **`M2_SYSTEMD_DASH_QEMU_OK`**。

关键 markers：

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
M2_SYSTEMD_DPKG_PACKAGE_LIST=exact
M2_SYSTEMD_DPKG_AUDIT=clean
M2_SYSTEMD_DPKG_CRC=clean
M2_SYSTEMD_DASH_NO_T55_DROPIN=yes
M2_SYSTEMD_DASH_NO_CHRONY_DROPINS=yes
M2_SYSTEMD_DASH_CHRONY_STOCK_WRAPPER=yes
M2_SYSTEMD_DASH_SH_OK=yes
M2_SYSTEMD_DPKG_CHRONY_MDWX=yes
M2_SYSTEMD_DPKG_CHRONY_ENABLED=enabled
M2_SYSTEMD_DPKG_CHRONY_BOOT_STATE=active
M2_SYSTEMD_DPKG_CHRONY_SERVICE_STATE=active
M2_SYSTEMD_DPKG_CHRONY_START_RC=0
M2_SYSTEMD_DPKG_CHRONY_TRACKING_RC=0
M2_SYSTEMD_DPKG_APT_POLICY_RC=0
M2_SYSTEMD_DPKG_APT_SIMULATE_RC=0
M2_SYSTEMD_DPKG_APT_SIMULATE_CHECK_RC=0
M2_SYSTEMD_DPKG_NO_MDWX_OFF=yes
M2_SYSTEMD_DPKG_NO_T49_CONSOLE_DROPINS=yes
M2_SYSTEMD_DPKG_FAILED_UNIT_COUNT=0
M2_SYSTEMD_IS_SYSTEM_RUNNING_FINAL=running
M2_SYSTEMD_DASH_QEMU_OK
```

补充：

- stock chrony 的 `ExecStart` 在运行时显示为 `/usr/lib/systemd/scripts/chronyd-starter.sh $DAEMON_OPTS`（`M2_SYSTEMD_DASH_CHRONY_STOCK_WRAPPER=yes`；日志中有完整 `EXEC_START` 输出）。
- chrony service **boot state=active，无 retry**（start rc=0）；`chronyc tracking` rc=0，`Leap status: Not synchronised`（离线无 NTP 的预期结果）。
- failed units block 为空；`M2_SYSTEMD_DPKG_FAILED_UNIT_COUNT=0`。
- apt 在同一 rootfs 中：policy/installed/candidate `2.8.4ubuntu0.1`；`chrony` 已是 4.5-1ubuntu4.2；`--simulate check` rc=0。
- 无 `MemoryDenyWriteExecute=no`；无 T49 console drop-in；无 T55 direct-exec drop-in。

## 5. 失败/偏差历史（保留）

1. **T57 attempt1**：rootfs 已完整构建（PIE dash、125 包、stock chrony smoke 安装、无 drop-in），但构建脚本在 `diff -qr` 阶段返回 rc=2：
   - 原因是 T55/T57 rootfs 中的 dangling symlinks（如 `etc/sysctl.d/99-sysctl.conf`、systemd alias links）和 device nodes。
   - 该 attempt1 rootfs/log/diff 保留为：
     - `data/processed/rootfs-m2-systemd-t48-dashpie-attempt1`
     - `reports/work/m2-systemd-dash-rootfs-attempt1.log`（SHA `b8cb0b9e…`）
     - `reports/work/m2-systemd-dash-rootfs-attempt1-diff.txt`
   - 未作为最终验收镜像使用。
2. T57 最终使用 manifest/SHA 差异助手，rootfs diff 正常返回 rc=0，全部构建/验证继续通过。
3. T57 新 dash `.deb` 的 `Pre-Depends` arch qualifier 与旧 W3 包不同（§2.4），保留透明记录；不影响 dpkg 安装、库存包集合或 QEMU。

## 6. 交付物与哈希

### 6.1 最终 rootfs / initramfs

| 路径 | 大小 | SHA256 | 说明 |
|---|---:|---|---|
| `data/processed/rootfs-m2-systemd-t48-dashpie` | 201 MiB | 目录 | T57 最终 rootfs，125 包，PIE dash，无 chrony drop-in |
| `.../var/lib/dpkg/status` | 124,885 B | `4ba296a12e83763a00fc204323ae82444de384fbf857e5aa91f332ffe1ead3f6` | 125 Package；T55 包集合无变化，dash Pre-Depends 元数据变化 |
| `data/processed/m2-systemd-dashpie-initramfs.cpio.gz` | 66,283,790 B | `1c434d2729036ba06360d3cde41efa7bbfb4da750b508d9c028c291226d33a4c` | **最终 host 验收镜像** |
| `data/processed/rootfs-m2-systemd-t48-dashpie-attempt1` | 目录 | — | 构建 diff 工具失败时的候选 rootfs；不可作为最终交付 |
| `data/processed/m2-systemd-dashpie-initramfs.cpio.gz` 对应 T57 build log | — | — | `reports/work/m2-systemd-dash-rootfs.log` |

### 6.2 dash 构建产物/证据

| 路径 | SHA256 | 说明 |
|---|---|---|
| `data/processed/m2-t57/dash/dash_0.5.12-6ubuntu5_loong64.deb` | `4b7fc6c89a12048fcaca5fd63be1f16d33e8dd80064fed2fc1f125484ed40ca0` | 新 PIE dash `.deb` |
| `data/processed/m2-t57/dash/verify-root/usr/bin/dash` | `2c58d3dba15652f4ac5a88ed04f25962444ba8565a7ce1ee0dd1a7f036543e27` | 新 PIE dash 二进制 |
| `data/processed/w3-build/dash/dash_0.5.12-6ubuntu5_loong64.deb` | `8c46a11db2d863e449ea5ad0c43f75ee958fa2186ed1353a181596368ab6abc2` | 原 W3 旧 dash `.deb`（未改） |
| `reports/work/m2-systemd-dash-build.log` | `47a496a6a2f751121ad098a882821234d4aeceed77a9f332a28f2366b434bf0d` | PIE dash 构建日志 |
| `reports/work/m2-systemd-dash-deb-control.diff` | — | 旧/新 dash control 差异（仅 Pre-Depends） |

### 6.3 运行/审计/差异日志

| 路径 | SHA256 | 说明 |
|---|---|---|
| `reports/work/m2-systemd-dash-rootfs.log` | `dd3b8f4b6d5ae143f8a760bf0725ba7e1b947d105940a8629aa8d3389c627acc` | T57 最终 rootfs 构建日志 |
| `reports/work/m2-systemd-dash-qemu.log` | `0a1fbad1ef9b49bcaae8276380d8c944528fd2ef2150b53f1accbffdd21bb195` | 最终 QEMU PASS 日志 |
| `reports/work/m2-systemd-dash-installed-audit.log` | `9dccbfcdc95f5fdda333bdb8e33a05beb357b17acc5c2fd3c2ec02b0e1c5e266` | 125 包 ELF/文件审计 PASS |
| `reports/work/m2-systemd-dash-rootfs-diff.txt` | `281916432a90cf1a033d0b7bcc46ece6f328bb77e6728e312e86c8f4073ad70b` | T55→T57 manifest diff（27 行） |
| `reports/work/m2-systemd-dash-package-diff.txt` | `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855` | 空；包名/版本/状态无差异 |
| `reports/work/m2-systemd-dash-final-packages.tsv` | `551ed6ac4f61006d22f56c670bfeb274bee3b8576eced99de6def36a9f477ec5` | T57 实际 125 包（同 T55） |
| `reports/work/m2-systemd-dash-rootfs-attempt1.log` | `b8cb0b9e5780f21dc4fa5905e55ab204a057f7cc55de05270ce5c30b32e6b7e9` | attempt1（diff 工具 rc=2）日志 |
| `reports/work/m2-systemd-dash-rootfs-attempt1-diff.txt` | — | attempt1 `diff -qr` 输出（含 dangling-symlink 错误） |

### 6.4 脚本

| 脚本 | SHA256 | 说明 |
|---|---|---|
| `scripts/test/m2-systemd-dash-build.sh` | `2651ae495908ca3d193cdcfbae503cb9296410c3abfc924e04d8dbe1e43c4ec0` | 隔离 PIE dash 构建 |
| `scripts/test/m2-systemd-dash-rootfs.sh` | `13f3fec3f913f3746d8625f73f608289c9b41db3abc61d858b9cee5fd48c3465` | T57 rootfs/initramfs 构建 |
| `scripts/test/m2-systemd-dash-smoke.sh` | `53b2e964ce19e679bce288b97c8e4cc308e9dfce6934967f4668d311ee9d62ca` | T57 stock chrony / PIE dash markers |
| `scripts/test/m2-systemd-dash-qemu.sh` | `79a295f5e7860fc5e7b5e543045b6c205d2a122db004d66c4a84932e9949abc0` | T57 QEMU runner |
| `scripts/test/m2-systemd-dash-rootfs-diff.py` | `bee67c99dc7d9661aaea038c110a32f486b968306738eea11c58540659a6dd13` | rootfs manifest diff |

### 6.5 未改动输入

| 路径 | SHA / 状态 |
|---|---|
| `data/processed/rootfs-m2-systemd-t48` (T55 final) | status `a5d96af34280e1b53039640f695e835fff2d00649025bbb223cfc9e245790d4e` |
| `data/processed/m2-systemd-dpkg-initramfs.cpio.gz` (T55 final) | `7decf7c8286f43b02d0439c3629c6ab25fbfe38b80bfc8aaa64ebd6df900da12` |
| `data/processed/m2-apt-chrony-t48-rootfs/var/lib/dpkg/status` (T48) | `bebe3fbd1f3cc5eee1cf50ec6385eba101f417390c18e0cc2241fbb5333c72ef` |
| `data/processed/m2-systemd-t52-initramfs.cpio.gz` (T52) | `6fef54ad2e7f1532888c8521d4f824e02a1698e8c38f8f39853de6aaa06955cc` |
| T55 scripts (`smoke`/`qemu`) | `408b761f…` / `946ff4f1…`（未改） |
| T55 stock-fail 证据 | 保持 T55 报告所列路径/SHA；未修改 |
| shared target-sysroot | T57 构建期间无写入（`find -newermt` 无输出） |
| T49 console drop-in / `MemoryDenyWriteExecute=no` | T57 rootfs 无（构建 & QEMU 双重检查） |

## 7. Host QEMU 最终验收（待 lead）

推荐使用 **T57 最终镜像**：

- `data/processed/m2-systemd-dashpie-initramfs.cpio.gz`
- 66,283,790 B；SHA256 `1c434d2729036ba06360d3cde41efa7bbfb4da750b508d9c028c291226d33a4c`
- 不要使用 T57 attempt1 rootfs（无 initramfs，仅保留诊断）、T55 final（含 chrony dropin，stock chrony 会失败）或 T55 stock-fail 镜像。

Host 示例：

```bash
HOST_DIR=/path/on/loongson-host/m2-systemd-dashpie
QEMU=/path/to/qemu-9.1-install/bin/qemu-system-loongarch64
VMLINUX=/path/to/vmlinux

"$QEMU" \
  -accel tcg -machine virt -cpu la464 -m 2G -smp 1 \
  -kernel "$VMLINUX" \
  -initrd "$HOST_DIR/m2-systemd-dashpie-initramfs.cpio.gz" \
  -append "console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1 systemd.log_level=info" \
  -nographic -no-reboot
```

host 期望关键 markers：

- `M2_SYSTEMD_PID1_COMM=systemd`
- `M2_SYSTEMD_IS_SYSTEM_RUNNING=running`
- `M2_SYSTEMD_DASH_NO_T55_DROPIN=yes`
- `M2_SYSTEMD_DASH_NO_CHRONY_DROPINS=yes`
- `M2_SYSTEMD_DASH_CHRONY_STOCK_WRAPPER=yes`
- `M2_SYSTEMD_DPKG_CHRONY_MDWX=yes`
- `M2_SYSTEMD_DPKG_CHRONY_BOOT_STATE=active`
- `M2_SYSTEMD_DPKG_CHRONY_SERVICE_STATE=active`
- `M2_SYSTEMD_DPKG_CHRONY_START_RC=0`
- `M2_SYSTEMD_DPKG_NO_MDWX_OFF=yes`
- `M2_SYSTEMD_DPKG_FAILED_UNIT_COUNT=0`
- 使用 `scripts/test/m2-systemd-dash-qemu.sh` 时最终为 `M2_SYSTEMD_DASH_QEMU_OK`。

## 8. 限制、剩余项与决定点

- **Host 最终 QEMU 未执行**：本地 QEMU 9.1.0 TCG PASS；Host 验收留给 lead。
- **T57 新 dash 包 control 元数据 delta**：仅 `Pre-Depends: libc6:loong64` → `libc6`；功能/包集合正常。若需要严格字节级替换控制字段，可在后续重新打包修正。
- **审计 10 个已知缺口**：与 T55 相同；T57 新 dash 未解决（也不影响 stock chrony/QEMU）。
- **离线 chrony**：tracking 为 `Not synchronised`，daemon active；无网络/NTP 测试。
- **T55 final 仍含 chrony direct-ExecStart drop-in**（作为 T55 交付证据保留）；T57 是独立的修复 rootfs/initramfs；不要用 T55 镜像验证 stock chrony。
- **T57 rootfs 仍有 marker smoke service**（T57 fixture，用于 QEMU 自我验证）；它不是 chrony drop-in，不影响 stock chrony。Host 若使用 T57 镜像会看到该 smoke service 输出 markers；若要生产镜像，lead 可移除 T57 fixture 后重新打包（不影响已证明的 PIE/chrony 结论）。
- **T57 attempt1**：rootfs 已完整安装但构建时普通 `diff -qr` 因 dangling symlinks rc=2；未作为最终交付。最终构建用 manifest diff，保留 attempt1 证据。
- **T55/T48/T52 原件、T55 scripts、T48/T52 rootfs/initramfs** 未改；未修改 shared target-sysroot/target-shlibs；未安装 host 包、未使用 SSH/BMC/kexec；未 git commit/README/docs/handoff 修改。
- **T57 复用现有 sysroot read-only**；不需要 target-sysroot 修改。

## 9. 快速路径

- 最终报告：`reports/work/m2-systemd-dash-pie-report.md`
- 最终 rootfs：`data/processed/rootfs-m2-systemd-t48-dashpie`
- 最终 initramfs：`data/processed/m2-systemd-dashpie-initramfs.cpio.gz`
- PIE dash deb：`data/processed/m2-t57/dash/dash_0.5.12-6ubuntu5_loong64.deb`
- 构建日志：`reports/work/m2-systemd-dash-build.log`
- Rootfs 构建日志：`reports/work/m2-systemd-dash-rootfs.log`
- QEMU 日志：`reports/work/m2-systemd-dash-qemu.log`
- Audit：`reports/work/m2-systemd-dash-installed-audit.log`
- Rootfs diff：`reports/work/m2-systemd-dash-rootfs-diff.txt`
- 脚本：`scripts/test/m2-systemd-dash-build.sh`、`m2-systemd-dash-rootfs.sh`、`m2-systemd-dash-smoke.sh`、`m2-systemd-dash-qemu.sh`、`m2-systemd-dash-rootfs-diff.py`
- 旧 T55 证据：`reports/work/m2-systemd-dpkg-qemu-stock-chrony-fail.log`、`data/processed/m2-systemd-dpkg-initramfs-stock-chrony-fail.cpio.gz`（只读）
