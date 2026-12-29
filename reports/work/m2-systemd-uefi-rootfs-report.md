# M2 T60：full/UEFI systemd real-dpkg rootfs 集成与 QEMU 验证报告

> 日期：2026-12-27（Asia/Shanghai）
> 执行：`systemd-eng`；任务：T60 full/UEFI systemd real-dpkg rootfs 集成、共享构建缺口修复与本地 QEMU 验证。
> 结论：**T60 rootfs/initramfs 构建成功且本地 QEMU 9.1 TCG PASS**，最终 `M2_SYSTEMD_UEFI_ROOTFS_QEMU_OK`、`checks_failed=0`。新 rootfs 为 **140 个真实 dpkg 包**、`dpkg --audit`/`dpkg -C` clean、包清单与计划逐行一致；systemd PID1 running、failed units 0、stock chrony active 且无 drop-in、apt policy/simulate 正常。共享 `dpkg-shlibdeps`/`dh_shlibdeps` 的 `/lib` 搜索路径差已修复并测试；共享 full/UEFI systemd build helper/wrapper 已集成并验证。**唯一已知未安装的 full 包是 `systemd-ukify`**：T59 已构建该 deb，但 T57 rootfs 无 `python3`/`python3-pefile`，按清理原则不破坏 dpkg 依赖完整性（QEMU 明确记录 `UKIFY_PRESENT=no` 与 blocker）；UEFI 固件真实启动/ISO 不在本任务，仍为后续任务。

## 0. 摘要

| 项目 | 结果 |
|---|---|
| T60 rootfs | `data/processed/rootfs-m2-systemd-full-t60`（210 MiB，140 packages） |
| T60 initramfs | `data/processed/m2-systemd-full-t60-initramfs.cpio.gz`（69,852,457 bytes） |
| Rootfs dpkg status SHA256 | `dfe105fac63feb41fac537d74fc96f45fe7bf287aa7cbaee8dcff4afe12ab87c` |
| Initramfs SHA256 | `ad452161b7df5b9be4d5540a4377db8711c2e2712c864bc35183c4cb628c0b81` |
| QEMU 结果 | `M2_SYSTEMD_UEFI_ROOTFS_QEMU_OK`，`checks_failed=0`，`qemu_rc=0`，`kernel_panic=no` |
| systemd / failed units | PID1 `systemd`，`is-system-running=running`，`failed_units=0` |
| 包集合 | T57 125 + 新增 15 = **140**；`dpkg-query` total/installed/expected = 140/140/140，list `exact` |
| T59 27 deb 的 rootfs 使用 | **23 安装**（15 个既有 systemd 包换为 T59 full 版本 + 8 个新 full 包）；**4 排除**（standalone-sysusers、standalone-tmpfiles、timesyncd、ukify） |
| 新增 runtime 依赖 | 7 个（来自 T53/T58 workspace 构建产物）：libapparmor1、libargon2-1、libcryptsetup12、libcurl4t64、libdevmapper1.02.1、libjson-c5、libmicrohttpd12t64 |
| UEFI files | `/usr/lib/systemd/boot/efi/systemd-bootloongarch64.efi`、`linuxloongarch64.efi.stub` 在 rootfs；PE32+ LoongArch 64-bit；QEMU markers yes |
| systemd-ukify | **rootfs 未安装**；T59 `systemd-ukify_255.4-1ubuntu8.19_all.deb` 存在；因缺 `python3`/`python3-pefile` 阻塞；QEMU `UKIFY_PRESENT=no` + blocker |
| 共享 shlibdeps 修复 | `dpkg-shlibdeps`/`dh_shlibdeps` 加 `$TARGET_SYSROOT/lib/loongarch64-linux-gnu`；测试 `M2_SYSTEMD_SHLIBDEPS_PATH_TEST=OK`（old rc2 / new rc0 / wrapper rc0） |
| 共享 full/UEFI build | `prepare` 支持 `--full-uefi`；`build-w3-simple.sh` 支持 `W3_SYSTEMD_FULL_UEFI=1`；新增 full verifier 与 `build-w3-systemd-full.sh`；stage1 T56 行为保持 |
| 原件保护 | T57 rootfs/initramfs SHA 未变；T59 27 deb 等 artifacts SHA 校验 rc0；accepted T52 debs 校验通过；T53/T58 artifacts 未改 |
| 未完成 | 真实 UEFI 固件启动/QEMU UEFI 引导、ISO/ESP 集成、systemd-ukify 运行时；这些列为后续任务 |

## 1. Task 1：共享 shlibdeps 搜索路径修复

修改的两个共享 wrapper（task 明确允许）：

```diff
--- a/reports/work/toolchain-cross-bin/dpkg-shlibdeps
+++ b/reports/work/toolchain-cross-bin/dpkg-shlibdeps
@@ -125,6 +125,9 @@ append_shlibs "$fallback"
 real_args=()
 if [ -n "${TARGET_SYSROOT:-}" ]; then
   real_args+=("-l$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu")
+  if [ -d "$TARGET_SYSROOT/lib/loongarch64-linux-gnu" ]; then
+    real_args+=("-l$TARGET_SYSROOT/lib/loongarch64-linux-gnu")
+  fi
 fi
 real_args+=("-l/usr/loongarch64-linux-gnu/lib")
--- a/reports/work/toolchain-cross-bin/dh_shlibdeps
+++ b/reports/work/toolchain-cross-bin/dh_shlibdeps
@@ -4,8 +4,13 @@
 here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
 if [ -n "${TARGET_SYSROOT:-}" ]; then
+  libdir_extra=""
+  if [ -d "$TARGET_SYSROOT/lib/loongarch64-linux-gnu" ]; then
+    libdir_extra="-l$TARGET_SYSROOT/lib/loongarch64-linux-gnu"
+  fi
   exec /usr/bin/dh_shlibdeps \
     -l"$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu" \
+    $libdir_extra \
     -l/usr/loongarch64-linux-gnu/lib "$@"
 fi
```

- 保留原有 `/usr/lib/loongarch64-linux-gnu`、`/usr/loongarch64-linux-gnu/lib` 搜索路径与 `target-shlibs.local` 合并/fallback 行为；新增路径用 `-d` 守卫，保持对没有 `/lib` 目录的环境兼容。
- 可复现测试脚本：`scripts/test/m2-systemd-shlibdeps-path-test.sh`；日志 `reports/work/m2-systemd-shlibdeps-path-test.log`。
  - 测试在临时目录编译一个带 `NEEDED libcryptsetup.so.12` 的 LoongArch 可执行文件（链接 `$TARGET_SYSROOT/lib/loongarch64-linux-gnu/libcryptsetup.so`），并创建最小 `debian/control`。
  - 结果：`old_path_rc=2 (expected non-zero)`（只给旧 `/usr/lib` 路径时无法解析）、`new_path_rc=0`（加 `/lib` 后成功）、`shared_wrapper_rc=0`；共享 wrapper 输出：
    `shlibs:Depends=libc6 (>= 2.39), libcryptsetup12 (>= 2:2.7.0)`
  - 标记：`SHARED_WRAPPER_RESOLVED_LIBCRYPTSETUP=yes`、`M2_SYSTEMD_SHLIBDEPS_PATH_TEST=OK`。
- T59 的本地 `dpkg-shlibdeps` wrapper 已不再需要；T60 已从 `scripts/test/m2-systemd-uefi-build.sh` 移除该临时 wrapper（T59 的输出、日志和历史报告保留不改），未来 T59 clean build 直接使用共享 wrapper。
- 未修改共享 `target-sysroot`/`target-shlibs`；未修改 stage1/其他包的 passed-in `TARGET_SYSROOT` 约定。stage1/旧 systemd 行为验证：T56 stage1 verifier 对 accepted T52 19 debs 仍返回 `M2_SYSTEMD_BUILD_REGRESSION=OK`（`reports/work/m2-systemd-stage1-verifier-accepted.log`）。

## 2. Task 2：共享 full/UEFI build 集成

### 2.1 代码变更

| 文件 | 变更 | 说明 |
|---|---|---|
| `scripts/bootstrap/prepare-w3-systemd-source.sh` | 修改（向后兼容） | 默认仍仅 0001/0005/0006（stage1）；可选参数 `--full-uefi` 按顺序应用 **0001→0002→0003→0005→0006**，并校验 `-Db_pie=true`、loong64 `python3-pyelftools` 行、`loongarch64` EFI SIMD guard |
| `scripts/bootstrap/build-w3-simple.sh` | 修改（向后兼容） | 支持 `W3_SYSTEMD_FULL_UEFI=1`：systemd 分支使用 full 补丁准备、非 stage1 profiles（无显式 profile 时 `nocheck nodoc noinsttest`）、full verifier；若显式 profile 含 `stage1` 则报错；stage1 默认仍 0001/0005/0006、`nocheck nodoc stage1 noinsttest`、旧 checker |
| `scripts/bootstrap/check-w3-systemd-full-debs.py` | 新增 | 27 包 full verifier：27 个预期包名、154 ELF 全部 DYN、0 TEXTREL、8 个 key binaries PIE、UEFI PE32+ LoongArch 文件、config.h full 特性、关键依赖关系、无 GIR 依赖；成功输出 `M2_SYSTEMD_FULL_BUILD_REGRESSION=OK` |
| `scripts/bootstrap/build-w3-systemd-full.sh` | 新增 | 隔离 full/UEFI wrapper；默认 OUTROOT `data/processed/m2-t60/systemd-full-buildroot`，设置 `W3_SYSTEMD_FULL_UEFI=1`、full profiles、JOBS=2；拒绝 canonical/T59/T52/T56 stage1 buildroot；调用 `build-w3-simple.sh systemd:255.4-1ubuntu8.19` |

- 保留 T56 stage1 wrapper `scripts/bootstrap/build-w3-systemd.sh` 不变；accepted T52 stage1 debs 未被覆盖。
- Full wrapper 使用示例（新隔离输出，需要 fresh 时删除 `$OUTROOT/systemd/src` 或换新 OUTROOT）：

```bash
cd /data/dsh/ubuntu-loongarch64
W3_SYSTEMD_FULL_OUTROOT="$PWD/data/processed/m2-t60/systemd-full-buildroot" \
W3_LOG="$PWD/reports/work/m2-systemd-full-build.log" \
W3_JOBS=2 \
scripts/bootstrap/build-w3-systemd-full.sh
# 成功后日志含 M2_SYSTEMD_FULL_BUILD_REGRESSION=OK
```

### 2.2 验证结果

- `bash -n`/Python compile：全部通过。
- fresh full 补丁序列（证据 `reports/work/m2-systemd-full-patch-test.log`，`T60_SHARED_PATCH_TEST=OK`）：
  - 第一次 `prepare --full-uefi`：应用 0001、0002、0003、0005、0006；`-Db_pie=true` 在 `debian/rules:44`；loong64 pyelftools 行在 `debian/control:70`；EFI SIMD guard 在 `src/boot/efi/meson.build:217`。
  - 第二次运行：5 个补丁全部 `already applied`。
  - 同一 fresh 源默认 stage1 模式：只应用 0001/0005/0006；`STAGE1_0002_APPLIED=no`、`STAGE1_0003_APPLIED=no`（T56 stage1 行为保持）。
- full verifier 对 T59 27-deb 输出：`reports/work/m2-systemd-full-verifier-t59.log`，`M2_SYSTEMD_FULL_BUILD_REGRESSION=OK`（154 ELF DYN、0 TEXTREL、UEFI PE32+、27 包、features）。
- stage1 verifier 对 accepted T52 19-deb 输出：`reports/work/m2-systemd-stage1-verifier-accepted.log`，`M2_SYSTEMD_BUILD_REGRESSION=OK`。
- `build-w3-systemd-full.sh` 对 `W3_SYSTEMD_FULL_OUTROOT=data/processed/m2-t59/systemd` 的受保护输出路径 guard 拒绝（未解包/构建/覆盖）。
- **T60 未重新完整编译一份 full systemd**：T59 的实际 full/UEFI 构建已验证 27 debs；T60 通过 shared fresh patch 测试 + shared full verifier on T59 output + wrapper/guard 测试验证 shared 机制。T56 stage1 wrapper/verifier 未破坏。
- Lead 待维护文档（T60 未编辑）：`patches/systemd/series.append` 仍仅列 0003；`patches/systemd/README.md` 建议补充 full wrapper/`--full-uefi` 用法、T60 结果、ukify blocker 与共享 shlibdeps 测试；是否将 0001/0005/0006 写入 series.append 由 lead 决定。

## 3. Task 3：T60 real-dpkg full/UEFI rootfs

### 3.1 输入、规划与包选择

- 基线：T57 rootfs `data/processed/rootfs-m2-systemd-t48-dashpie`（125 packages，stock chrony，无 chrony drop-in；`/var/lib/dpkg/status` SHA `4ba296a1...`，initramfs SHA `1c434d27...`）。T57 原 rootfs/initramfs 只读，T60 结束时复核 SHA 未变。
- 规划脚本：`scripts/test/m2-systemd-uefi-t60-plan.py`；日志 `reports/work/m2-systemd-uefi-rootfs-t60-plan.log`；输出：
  - `m2-systemd-uefi-rootfs-t60-expected-packages.tsv`（140 行）
  - `m2-systemd-uefi-rootfs-t60-expected-versions.tsv`（140 行，供 rootfs smoke 使用）
  - `m2-systemd-uefi-rootfs-t60-debs.tsv`（23 T59 + 7 runtime 的实际 deb 路径/版本）
  - `m2-systemd-uefi-rootfs-t60-t59-debs.txt` / `...-runtime-debs.txt`
  - 摘要：`T60_PLAN_BASE_T57=125`、`T60_PLAN_T59_INPUT=27`、`T60_PLAN_T59_SELECTED=23`、`T60_PLAN_T59_NEW=8`、`T60_PLAN_RUNTIME_ADDED=7`、`T60_PLAN_EXPECTED_PACKAGES=140`、`T60_PLAN_UNRESOLVED=0`、`T60_PLAN_OK`。
- T59 27 包中 **4 个排除**（原因明确）：
  - `systemd-timesyncd`：Conflicts `time-daemon`；T57 已安装 stock chrony（提供 time-daemon），不能同时安装，否则破坏 stock chrony 目标。
  - `systemd-standalone-sysusers`、`systemd-standalone-tmpfiles`：Conflicts `systemd`/`systemd-sysusers`/`systemd-tmpfiles`；T57 的 systemd 已提供对应功能，不能安装。
  - `systemd-ukify`：Depends `python3:any`、`python3-pefile`；T57 rootfs 无 Python（`/usr/bin/python3` 不存在），本 workspace 无 target `python3`/`python3-pefile` 可用 deb；安装会留下 unmet dpkg 依赖，故排除并报告 blocker。
- 23 个安装的 T59 包 = 15 个既有 systemd 包（同版本 `255.4-1ubuntu8.19` 全量替换为 T59 full 版本）+ 8 个新包：`libnss-mymachines`、`systemd-boot`、`systemd-boot-efi`、`systemd-container`、`systemd-coredump`、`systemd-homed`、`systemd-journal-remote`、`systemd-userdbd`。
- 新 runtime 依赖闭包 7 个（全部来自既有 T53/T58 workspace 构建产物，未重新构建/未改 target-sysroot）：
  `libapparmor1`、`libargon2-1`、`libcryptsetup12`、`libcurl4t64`、`libdevmapper1.02.1`、`libjson-c5`、`libmicrohttpd12t64`。
- T57→T60 新增的 15 个包名（`reports/work/m2-systemd-uefi-rootfs-t60-added-packages.txt`）：
  `libapparmor1`、`libargon2-1`、`libcryptsetup12`、`libcurl4t64`、`libdevmapper1.02.1`、`libjson-c5`、`libmicrohttpd12t64`、`libnss-mymachines`、`systemd-boot`、`systemd-boot-efi`、`systemd-container`、`systemd-coredump`、`systemd-homed`、`systemd-journal-remote`、`systemd-userdbd`。
  另 15 个既有 systemd 包同版本替换（包名未变，故不在 name-delta 中）。

### 3.2 构建过程与真实 dpkg 结果

命令：

```bash
cd /data/dsh/ubuntu-loongarch64
scripts/test/m2-systemd-uefi-t60-rootfs.sh
```

- 脚本：`scripts/test/m2-systemd-uefi-t60-rootfs.sh`；日志 `reports/work/m2-systemd-uefi-rootfs-t60.log`。
- 第一次尝试：package install 全部成功，但在最终 dpkg 检查之前脚本删除了 qemu-user，导致最终 `dpkg --audit/-C` 无法运行；失败现场保留为：
  - rootfs `data/processed/rootfs-m2-systemd-full-t60-attempt1`
  - 日志 `reports/work/m2-systemd-uefi-rootfs-t60-attempt1.log`
  该失败不是包安装/依赖失败（没有留下脏 accepted 目录）。随后修正脚本顺序（先最终检查，后移除 staging）并从 T57 重新构建最终目录。
- 最终构建：
  - runtime layer（7）真实 dpkg：`M2_SYSTEMD_UEFI_T60_RUNTIME_DPKG_RC=0`，layer audit clean。
  - T59 layer（23）真实 dpkg：`M2_SYSTEMD_UEFI_T60_T59_DPKG_RC=0`。维护脚本真实执行，日志可见：创建 `systemd-coredump` UID/GID 991、`systemd-journal-remote` UID/GID 990、`machines.target`/`systemd-userdbd.socket`/`systemd-homed` 等 symlink；`/proc is not mounted` 警告是 qemu-user chroot 预期行为，未见失败。
  - 最终 `M2_SYSTEMD_UEFI_T60_DPKG_AUDIT=clean`、`..._CRC=clean`。
  - `M2_SYSTEMD_UEFI_T60_PACKAGE_COUNT=140`、`..._INSTALLED=140`、`..._EXPECTED=140`、`..._PACKAGE_COUNTS_OK=yes`。
  - `M2_SYSTEMD_UEFI_T60_PACKAGE_LIST=exact`（expected/final TSV 完全一致；两文件 SHA 均为 `6fa9cfa6...`）。
  - T57 原 rootfs/initramfs SHA 未变；`M2_SYSTEMD_UEFI_T60_T57_UNTOUCHED=yes`。
- 文件检查：
  - `usr/lib/systemd/systemd`、`usr/lib/systemd/boot/efi/systemd-bootloongarch64.efi`、`.../linuxloongarch64.efi.stub`、`usr/bin/machinectl`、`usr/bin/systemd-nspawn`、`usr/bin/bootctl`、`usr/lib/loongarch64-linux-gnu/libnss_mymachines.so.2` 均 present。
  - 两个 UEFI 文件 `file` 输出为 `PE32+ executable (EFI application) LoongArch 64-bit`。
  - `systemd-ukify` 不在 rootfs；T59 输出中的 `systemd-ukify_255.4-1ubuntu8.19_all.deb` 存在（`M2_SYSTEMD_UEFI_T60_T59_DEB_PRESENT=yes`）。
  - stock chrony unit 保持 `MemoryDenyWriteExecute=yes` + `ExecStart=!/usr/lib/systemd/scripts/chronyd-starter.sh...`；chrony drop-in 数 0；rootfs 无 `MemoryDenyWriteExecute=no`（`..._NO_MDWX_OFF=yes`）。
  - T57 smoke fixture 已从副本移除；T60 smoke service/script/expected 文件已安装。
- 产物：
  - rootfs：`data/processed/rootfs-m2-systemd-full-t60`（210 MiB；`/var/lib/dpkg/status` 140,283 B，SHA `dfe105...`）。
  - initramfs：`data/processed/m2-systemd-full-t60-initramfs.cpio.gz`（69,852,457 B，SHA `ad452161...`）。
  - `M2_SYSTEMD_UEFI_T60_ROOTFS_BUILD_OK`。

## 4. Task 4：本地 QEMU 9.1 TCG 验证

命令：

```bash
cd /data/dsh/ubuntu-loongarch64
scripts/test/m2-systemd-uefi-t60-qemu.sh
```

- 脚本：`scripts/test/m2-systemd-uefi-t60-qemu.sh`；日志 `reports/work/m2-systemd-uefi-rootfs-t60-qemu.log`（592 行）。
- 结果：`qemu_rc=0`、`kernel_panic=no`、`checks_failed=0`、**`M2_SYSTEMD_UEFI_ROOTFS_QEMU_OK`**（日志第 592 行）。
- 关键 markers（均与期望一致）：
  - systemd：`M2_SYSTEMD_PID1_COMM=systemd`、`M2_SYSTEMD_PID1_EXE=/usr/lib/systemd/systemd`、version `systemd 255 (255.4-1ubuntu8.19)`、`is-system-running=running`。
  - D-Bus：socket=yes、dbus.service/socket active、`DBUS_PING_OK=yes`。
  - udev/modules-load/journald：均 active；kmod `kmod version 31`；messagebus 用户存在。
  - dpkg：`PACKAGE_COUNT=140`、`INSTALLED=140`、`EXPECTED=140`、`COUNTS_OK=yes`、`PACKAGE_LIST=exact`、`AUDIT=clean`、`CRC=clean`。
  - chrony：`CHRONY_STATUS=install ok installed`、`DASH_NO_CHRONY_DROPINS=yes`、`DASH_CHRONY_STOCK_WRAPPER=yes`、`CHRONY_MDWX=yes`、`CHRONY_BOOT_STATE=active`、`CHRONY_SERVICE_STATE=active`、`CHRONY_START_RC=0`。
  - apt：`APT_POLICY_RC=0`、`APT_SIMULATE_RC=0`、`APT_SIMULATE_CHECK_RC=0`。
  - T60 full/UEFI：`SYSTEMD_CONTAINER_PACKAGE=yes`、`SYSTEMD_BOOT_PACKAGE=yes`、`SYSTEMD_BOOT_EFI_PACKAGE=yes`、`SYSTEMD_COREDUMP_PACKAGE=yes`、`SYSTEMD_HOMED_PACKAGE=yes`、`SYSTEMD_JOURNAL_REMOTE_PACKAGE=yes`、`SYSTEMD_USERDBD_PACKAGE=yes`、`LIBNSS_MYMACHINES_PACKAGE=yes`、`BOOT_EFI_FILES=yes`、`CONTAINER_BINS=yes`、`BOOTCTL_BIN=yes`。
  - ukify：`M2_SYSTEMD_UEFI_T60_UKIFY_PRESENT=no`、`M2_SYSTEMD_UEFI_T60_UKIFY_BLOCKER=python3-python3-pefile-missing`（QEMU 脚本显式检查 absent + blocker，未把 ukify 误报为存在）。
  - policy：`NO_MDWX_OFF=yes`、`NO_T49_CONSOLE_DROPINS=yes`、`FAILED_UNIT_COUNT=0`、`IS_SYSTEM_RUNNING_FINAL=running`。
- QEMU 是 kernel + initramfs 的 TCG 启动，**不是 UEFI 固件启动**；未设置 ESP/固件、未执行 `bootctl install`/UEFI Secure Boot。UEFI 只读文件与 PE 类型已在本任务验证；真实 UEFI 固件启动留给 M4/UEFI 后续任务。

## 5. 已知阻塞、排除项与特性精简

1. **systemd-ukify 运行时依赖阻塞（明确记录）**
   - T59 `systemd-ukify_255.4-1ubuntu8.19_all.deb` 已构建并保留（T59 artifacts 校验 rc=0），但 rootfs 未安装它。
   - 原因：它依赖 `python3:any` 与 `python3-pefile`；T57 rootfs 无 Python（无 `/usr/bin/python3`、无 python3 包），当前 workspace 无 target `python3`/`python3-pefile` 可安装 deb。真实 dpkg 安装该包会留下 unmet dependency，无法满足 `dpkg --audit`/CRC clean；因此按任务“handle/report”处理为已知 blocker，不伪造包/不破坏 dpkg 状态。
   - 影响：rootfs 是 **140 包**，不是 141 包；`systemd-ukify` 的运行尚未验证。若 lead 要安装 ukify，需后续先构建/提供 target Python 3.12（含最小模块）与 `python3-pefile`（以及其依赖），再用真实 dpkg 加入 rootfs 并更新 expected/QEMU markers；QEMU 已保留 `UKIFY_PRESENT=no` + blocker 记录。
2. **冲突包排除**：
   - `systemd-timesyncd` 与 stock chrony 的 `time-daemon` 冲突；保持 chrony stock active/no dropin 优先，未安装 timesyncd。
   - `systemd-standalone-sysusers`/`systemd-standalone-tmpfiles` 与 systemd 自带的 sysusers/tmpfiles 冲突，未安装。
3. **GIR/特性精简保持不变**：
   - T53/T58 的 GIR 精简（不构建 gir1.2-*、libgirepository1.0-dev metapackage、gir1.2-polkit-1.0）仍是前提；T60 rootfs 不含 Python/GI 运行时，不假设 GIR；T59 full 构建验证了无 GIR 依赖的 C polkit（`ENABLE_POLKIT=1`）。
   - 继承的 T53/T58 功能精简：curl OpenSSL minimal 特性、libssh GSSAPI off、lvm2 无 lvmlockd/dlm/sanlock/dbusd、apparmor library-only；systemd 的相应 HAVE_* 已在 T59 配置验证，运行时行为未在本任务全面测试。
4. **服务运行时**：QEMU 验证了 systemd D-Bus/journald/udev/modules-load/kmod、chrony、apt、包/文件/preset 存在；未对 `systemd-homed`、`systemd-container`/machined、`systemd-journal-remote`、`systemd-coredump`、`systemd-userdbd` 做逐服务功能测试。`failed units=0` 表明当前启动未产生失败单元。
5. **未做**：UEFI 固件真实启动/QEMU UEFI 引导（需要 external qemu-efi-loongarch64/固件）、ESP/ISO 集成、Secure Boot/signing、T57/T49 原件修改、accepted T52 debs 修改。

## 6. Lead 需要处理/提交的事项

- 共享修改（需 lead 审阅/提交）：
  - `reports/work/toolchain-cross-bin/dpkg-shlibdeps`
  - `reports/work/toolchain-cross-bin/dh_shlibdeps`
  - `scripts/bootstrap/build-w3-simple.sh`
  - `scripts/bootstrap/prepare-w3-systemd-source.sh`
  - 新增 `scripts/bootstrap/build-w3-systemd-full.sh`、`scripts/bootstrap/check-w3-systemd-full-debs.py`
  - `scripts/test/m2-systemd-shlibdeps-path-test.sh`
  - `scripts/test/m2-systemd-uefi-build.sh`（T60 移除了 T59 本地 shlibdeps wrapper；T59 输出/日志保留）
  - T60 新脚本：`scripts/test/m2-systemd-uefi-t60-{plan.py,rootfs.sh,smoke.sh,qemu.sh}`
- 文档/patch 维护（T60 未改，按约束留给 lead）：
  - `patches/systemd/README.md`：记录 T60 shared full wrapper/helper、`/lib` shlibdeps 修复、T60 rootfs 140 包/QEMU PASS、ukify blocker、排除项。
  - `patches/systemd/series.append`：仍只有 0003；若使用 quilt patch pipeline，需补 0001/0002/0003/0005/0006 或引用 `prepare-w3-systemd-source.sh`；当前 shared helper 通过直接 `patch` 应用，不依赖 series。
  - `docs/`/handoff/状态文档由 lead 更新。
- 后续建议：
  1. 若要完成 `systemd-ukify`：新增 target `python3` + `python3-pefile`（及依赖）构建/传入，更新 T60 plan（140→141）、安装到新 rootfs、QEMU 验证 `/usr/bin/ukify`/dpkg 依赖。
  2. T60 rootfs 可进入下一阶段的 UEFI 固件/ESP/ISO 集成；应使用新任务（M4 UEFI boot 仍独立），并保持 T57/T60 原件不覆盖。
  3. 若 lead 要晋升 T60 rootfs 为 accepted，请按既有流程保留 T57/T60 attempt1、记录 SHA；T60 当前使用新目录，不覆盖 T57/T49/T55 原件。
  4. 共享 full wrapper 的实际 clean 编译可在 lead 审批后单独运行验证（T60 已验证 fresh 补丁序列 + T59 full verifier + wrapper guard，未再编译第三份 full systemd）。

## 7. 证据索引

- T60 rootfs/QEMU 产物：
  - `data/processed/rootfs-m2-systemd-full-t60/`（210 MiB，140 packages；status SHA `dfe105...`）
  - `data/processed/m2-systemd-full-t60-initramfs.cpio.gz`（69,852,457 B；SHA `ad452161...`）
  - `data/processed/rootfs-m2-systemd-full-t60-attempt1/`（失败现场保留）
- T60 脚本：
  - `scripts/test/m2-systemd-uefi-t60-plan.py`
  - `scripts/test/m2-systemd-uefi-t60-rootfs.sh`
  - `scripts/test/m2-systemd-uefi-t60-smoke.sh`
  - `scripts/test/m2-systemd-uefi-t60-qemu.sh`
- T60 日志/清单（`reports/work/`）：
  - `m2-systemd-uefi-rootfs-t60-plan.log`（SHA `8df206a5...`）
  - `m2-systemd-uefi-rootfs-t60.log`（SHA `895782a1...`）
  - `m2-systemd-uefi-rootfs-t60-attempt1.log`
  - `m2-systemd-uefi-rootfs-t60-qemu.log`（SHA `90f7979f...`，592 行）
  - `m2-systemd-uefi-rootfs-t60-expected-packages.tsv`（140 行）
  - `m2-systemd-uefi-rootfs-t60-expected-versions.tsv`（140 行）
  - `m2-systemd-uefi-rootfs-t60-final-packages.tsv`（140 行，SHA 与 expected 均为 `6fa9cfa6...`）
  - `m2-systemd-uefi-rootfs-t60-added-packages.txt`（15 个新增包名）
  - `m2-systemd-uefi-rootfs-t60-debs.tsv`（23 T59 +7 runtime 路径/版本）
  - `m2-systemd-uefi-rootfs-t60-t59-debs.txt`（23 行）
  - `m2-systemd-uefi-rootfs-t60-runtime-debs.txt`（7 行）
  - `m2-systemd-uefi-rootfs-t60-installed-audit.log`（audit/CRC rc/output）
  - `m2-systemd-uefi-rootfs-t60-status.sha256`、`m2-systemd-uefi-rootfs-t60-initramfs.sha256`
- 共享修复/验证：
  - `reports/work/m2-systemd-shlibdeps-path-test.log`（SHA `20a247c0...`）
  - `reports/work/m2-systemd-full-patch-test.log`（SHA `666719c2...`）
  - `reports/work/m2-systemd-full-verifier-t59.log`（SHA `4fd1385d...`）
  - `reports/work/m2-systemd-stage1-verifier-accepted.log`（SHA `ef4698ce...`）
- 保留的参考与原件：
  - T57 rootfs `data/processed/rootfs-m2-systemd-t48-dashpie`（status `4ba296...`）
  - T57 initramfs `data/processed/m2-systemd-dashpie-initramfs.cpio.gz`（`1c434d...`）
  - T59 27 debs/artifacts `data/processed/m2-t59/systemd/`（SHA 清单 `reports/work/m2-systemd-uefi-artifacts.sha256`，校验 rc=0）
  - accepted T52 debs `data/processed/w3-build/systemd/`（SHA 校验通过）
  - T59 报告 `reports/work/m2-systemd-uefi-build-report.md`（T60 未修改）

## 8. 约束与操作边界

- 未执行 host package installs、SSH、Loongson host、BMC、kexec；无 git commit；未编辑 README/docs/handoff、`patches/systemd/README.md`、`patches/systemd/series.append`。
- 未写共享 `target-sysroot`/`target-shlibs`；T53/T58 artifacts 只读使用；T59 输出 SHA 校验保持；T57/T49/T55/T52 原件保持；未覆盖既有 rootfs/ISO。
- 仅按 task 明确要求修改共享 shlibdeps wrapper 与 shared systemd build scripts；T60 新 rootfs/initramfs 写入新目录；T60 QEMU 使用新 rootfs/initramfs。
- 本地 QEMU 9.1 TCG 验证仅针对 T60 rootfs；不是 UEFI 固件启动、不是 Loongson 测试主机验收、不是真机验证。
