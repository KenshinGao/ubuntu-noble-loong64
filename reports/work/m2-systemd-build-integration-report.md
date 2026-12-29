# M2 T56：W3 systemd 共享构建路径补丁集成与 clean-build TEXTREL 回归报告

> 日期：2026-12-27（Asia/Shanghai）
> 执行：`systemd-eng`
> 范围：在 canonical shared W3 构建路径自动应用 `patches/systemd/0001`、`0005`、`0006`，加入隔离构建保护、构建后 19-deb/TEXTREL/PIE 回归检查，并执行独立隔离 clean rebuild 验证。**未修改** accepted systemd debs、T52 candidates、T49/T52 rootfs/initramfs、原始 rootfs/ISO、T55 脚本/文件、`patches/systemd/README.md`、`patches/systemd/series.append`、README/docs/handoff。

## 0. 摘要

- 已实现并验证共享构建链：
  - `scripts/bootstrap/build-w3-simple.sh`：支持隔离 `W3_BUILDROOT`、保持 canonical `TARGET_SYSROOT`、拒绝把 systemd 构建输出到 canonical `data/processed/w3-build`、在 fresh/existing 源树构建前自动调用补丁准备 helper、为 systemd 设置 dh-nss/QEMU/profile 环境，并在 `dpkg-buildpackage` 成功后自动执行 verifier；systemd 构建或验证失败立即 `exit 1`。
  - `scripts/bootstrap/prepare-w3-systemd-source.sh`（新）：按序 0001→0005→0006 幂等应用；检测 already-applied；最后强制 `debian/rules` 含 `-Db_pie=true`；不应用 UEFI 0002/0003。
  - `scripts/bootstrap/check-w3-systemd-debs.py`（新）：复用 T52 verifier 逻辑，要求 19 个预期 systemd debs、全部 ELF 0 `TEXTREL`、6 个关键二进制 `DYN (Position-Independent Executable file)`；失败非零退出。
  - `scripts/bootstrap/build-w3-systemd.sh`（新）：默认隔离 OUTROOT 的 systemd clean-build wrapper，保护 canonical 输出路径。
- **隔离 clean rebuild 实际已运行并成功**（JOBS=2，约数分钟）：
  - `T56_BUILD_RC=0`；verifier：`deb_count=19`、`elf_files_checked=112`、`textrel_count=0`、`elf_types={'DYN': 112}`、全部 6 个 key binaries `DYN (Position-Independent Executable file)`、`M2_SYSTEMD_BUILD_REGRESSION=OK`、`===== SYSTEMD REGRESSION CHECK OK =====`。
  - 隔离产物 `data/processed/m2-t56/systemd-buildroot/systemd/` 的 19 个 `.deb` SHA256 与 accepted T52 debs **全部逐个相同**（`clean_rebuild_deb_hashes_equal_accepted=yes`）。
  - accepted debs、T52 candidate、T46 backup 均通过原 SHA256 校验；T55 未触碰。
- 发现并修正的健壮性细节：GNU `patch --batch --reverse --dry-run` 在补丁**未应用**时也会返回 0（输出 `Unreversed patch detected! Ignoring -R.`），不能用于“是否已应用”的检测；helper 的反向检测**不使用 `--batch`**，已在 fresh-tree 双次运行测试中验证（日志 `reports/work/m2-systemd-build-integration-patch-test.log`）。

## 1. 变更文件

| 路径 | 变更 | 作用 |
|---|---|---|
| `scripts/bootstrap/build-w3-simple.sh` | 修改 | 隔离 `W3_BUILDROOT`、canonical `TARGET_SYSROOT`、canonical systemd 输出保护、systemd 补丁准备/构建环境/verifier 调用 |
| `scripts/bootstrap/prepare-w3-systemd-source.sh` | 新增（755） | 幂等应用 0001/0005/0006 并检查 `-Db_pie=true` |
| `scripts/bootstrap/check-w3-systemd-debs.py` | 新增（755） | 构建后 19 deb / 0 TEXTREL / key binary PIE 回归检查 |
| `scripts/bootstrap/build-w3-systemd.sh` | 新增（755） | 可复现的隔离 systemd clean-build wrapper |

`build-w3-simple.sh` 的追踪 diff（`git diff -- scripts/bootstrap/build-w3-simple.sh`）：

```diff
diff --git a/scripts/bootstrap/build-w3-simple.sh b/scripts/bootstrap/build-w3-simple.sh
index ca1f797..8ecff41 100755
--- a/scripts/bootstrap/build-w3-simple.sh
+++ b/scripts/bootstrap/build-w3-simple.sh
@@ -3,10 +3,16 @@
 set -uo pipefail
 REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
 SRCROOT="$REPO/data/raw/w3"
-BUILDROOT="$REPO/data/processed/w3-build"
-TARGET_SYSROOT="${TARGET_SYSROOT:-$BUILDROOT/target-sysroot}"
+CANONICAL_BUILDROOT="$(realpath -m "$REPO/data/processed/w3-build")"
+BUILDROOT="${W3_BUILDROOT:-$CANONICAL_BUILDROOT}"
+BUILDROOT="$(realpath -m "$BUILDROOT")"
+TARGET_SYSROOT="${TARGET_SYSROOT:-$CANONICAL_BUILDROOT/target-sysroot}"
 LOG="${W3_LOG:-$REPO/reports/work/w3-simple-build.log}"
 JOBS="${W3_JOBS:-4}"
+SYSTEMD_PREPARE="$REPO/scripts/bootstrap/prepare-w3-systemd-source.sh"
+SYSTEMD_CHECK="$REPO/scripts/bootstrap/check-w3-systemd-debs.py"
+ORIG_DEB_BUILD_PROFILES_SET="${DEB_BUILD_PROFILES+x}"
+ORIG_DEB_BUILD_OPTIONS_SET="${DEB_BUILD_OPTIONS+x}"
 if [ "${W3_ARCH_ONLY:-0}" = 1 ]; then
   BUILD_FLAG="-B"
 else
@@ -28,14 +34,71 @@ for spec in "$@"; do
   pkg="${spec%%:*}"; ver="${spec#*:}"
   dsc="$SRCROOT/$pkg/${pkg}_${ver}.dsc"
   [ -f "$dsc" ] || { echo "MISSING DSC $dsc" | tee -a "$LOG"; continue; }
+  if [ "$pkg" = systemd ]; then systemd_pkg=1; else systemd_pkg=0; fi
   dest="$BUILDROOT/$pkg/src"
+  if [ "$systemd_pkg" = 1 ]; then
+    if [ "$BUILDROOT" = "$CANONICAL_BUILDROOT" ]; then
+      echo "ERROR: refusing to build systemd in canonical $CANONICAL_BUILDROOT; set W3_BUILDROOT to an isolated directory (or use scripts/bootstrap/build-w3-systemd.sh)" | tee -a "$LOG"
+      exit 1
+    fi
+    [ -x "$SYSTEMD_PREPARE" ] || { echo "ERROR: missing $SYSTEMD_PREPARE" | tee -a "$LOG"; exit 1; }
+    [ -f "$SYSTEMD_CHECK" ] || { echo "ERROR: missing $SYSTEMD_CHECK" | tee -a "$LOG"; exit 1; }
+  fi
   if [ ! -d "$dest" ]; then
     mkdir -p "$BUILDROOT/$pkg"
-    dpkg-source -x "$dsc" "$dest" >>"$LOG" 2>&1 || { echo "UNPACK FAIL $pkg" | tee -a "$LOG"; continue; }
+    if ! dpkg-source -x "$dsc" "$dest" >>"$LOG" 2>&1; then
+      echo "UNPACK FAIL $pkg" | tee -a "$LOG"
+      if [ "$systemd_pkg" = 1 ]; then exit 1; fi
+      continue
+    fi
+  fi
+  if [ "$systemd_pkg" = 1 ]; then
+    if ! "$SYSTEMD_PREPARE" "$dest" 2>&1 | tee -a "$LOG"; then
+      echo "===== SYSTEMD PATCH PREP FAILED =====" | tee -a "$LOG"
+      exit 1
+    fi
+    # T46/T52 systemd cross-build requirements: workspace dh-nss helper,
+    # target sysroot library path for build-time target binaries, and the
+    # stage1/noinsttest profile defaults unless the caller set them.
+    SD_DH_NSS="${W3_SYSTEMD_DH_NSS:-$REPO/data/processed/w3-build/systemd/tools/dh-nss}"
+    if [ ! -x "$SD_DH_NSS/usr/bin/dh_installnss" ]; then
+      echo "ERROR: missing workspace dh-nss helper: $SD_DH_NSS/usr/bin/dh_installnss" | tee -a "$LOG"
+      exit 1
+    fi
+    export PATH="$PATH:$SD_DH_NSS/usr/bin"
+    export PERL5LIB="$SD_DH_NSS/usr/share/perl5${PERL5LIB:+:$PERL5LIB}"
+    export DH_AUTOSCRIPTDIR="$SD_DH_NSS/usr/share/debhelper/autoscripts"
+    if [ -z "${QEMU_SET_ENV:-}" ]; then
+      export QEMU_SET_ENV="LD_LIBRARY_PATH=$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu"
+    fi
+    if [ -z "$ORIG_DEB_BUILD_PROFILES_SET" ]; then
+      export DEB_BUILD_PROFILES='nocheck nodoc stage1 noinsttest'
+    fi
+    if [ -z "$ORIG_DEB_BUILD_OPTIONS_SET" ]; then
+      export DEB_BUILD_OPTIONS='nocheck nodoc'
+    fi
+    if [ -z "${DEB_CFLAGS_APPEND:-}" ]; then
+      export DEB_CFLAGS_APPEND='-Wno-error=shift-overflow'
+    fi
+    if [ -z "${DEB_CXXFLAGS_APPEND:-}" ]; then
+      export DEB_CXXFLAGS_APPEND='-Wno-error=shift-overflow'
+    fi
   fi
   echo "===== BUILD $pkg $ver =====" | tee -a "$LOG"
   ( cd "$dest" && dpkg-buildpackage -a loong64 -d "$BUILD_FLAG" -uc -us -j"$JOBS" \
       ${W3_NC:+-nc} >>"$LOG" 2>&1 )
   rc=$?
   echo "===== EXIT $pkg rc=$rc =====" | tee -a "$LOG"
+  if [ "$systemd_pkg" = 1 ]; then
+    if [ "$rc" -ne 0 ]; then
+      echo "ERROR: systemd build failed (rc=$rc); regression check not run" | tee -a "$LOG"
+      exit 1
+    fi
+    if python3 "$SYSTEMD_CHECK" "$BUILDROOT/$pkg" 2>&1 | tee -a "$LOG"; then
+      echo "===== SYSTEMD REGRESSION CHECK OK =====" | tee -a "$LOG"
+    else
+      echo "===== SYSTEMD REGRESSION CHECK FAILED =====" | tee -a "$LOG"
+      exit 1
+    fi
+  fi
 done
```

新增脚本摘要：

- `prepare-w3-systemd-source.sh`：
  - 顺序固定：`0001-debian-enable-loong64-seccomp.patch` → `0005-enable-cross-dbus-interfaces.patch` → `0006-enable-pie-for-loong64-cross.patch`。
  - 已应用检测：`patch -p1 --reverse --dry-run`（**不加 `--batch`**）；可应用检测/应用：`patch -p1 --batch --forward --dry-run` / `patch -p1 --batch --forward`；两者均不成立则报错退出。
  - 完成后 `grep -q -- '-Db_pie=true' "$SRC/debian/rules"`，否则退出 1。
  - 明确不应用 UEFI 0002/0003（留待未来 full/UEFI build）。
- `check-w3-systemd-debs.py`：
  - 期望 19 个 package 名称集合（systemd、libsystemd0、libudev1、libsystemd-shared、libsystemd-dev、libudev-dev、systemd-dev、systemd-oomd、systemd-resolved、systemd-sysv、systemd-timesyncd、systemd-standalone-sysusers、systemd-standalone-tmpfiles、libnss-myhostname、libnss-mymachines、libnss-resolve、libnss-systemd、libpam-systemd、udev）。
  - 提取所有 `.deb`，枚举 ELF，`readelf -d` 中不得出现 `TEXTREL`；关键二进制 `usr/lib/systemd/systemd`、`systemd-journald`、`systemd-logind`、`usr/bin/udevadm`、`usr/lib/systemd/systemd-resolved`、`usr/bin/systemd-analyze` 必须为 `DYN (Position-Independent Executable file)`。
  - 输出 `M2_SYSTEMD_BUILD_REGRESSION=OK|FAIL`；失败时列出具体错误。
- `build-w3-systemd.sh`：
  - 默认 `W3_SYSTEMD_OUTROOT=$REPO/data/processed/m2-t56/systemd-buildroot`，拒绝输出路径位于 canonical `data/processed/w3-build` 之下。
  - 默认 `W3_LOG=$REPO/reports/work/m2-systemd-build-integration.log`、`W3_JOBS=2`、`TARGET_SYSROOT=$REPO/data/processed/w3-build/target-sysroot`，默认 `DEB_BUILD_PROFILES='nocheck nodoc stage1 noinsttest'`、`DEB_BUILD_OPTIONS='nocheck nodoc'`、`DEB_CFLAGS_APPEND`/`DEB_CXXFLAGS_APPEND='-Wno-error=shift-overflow'`。
  - `exec scripts/bootstrap/build-w3-simple.sh systemd:255.4-1ubuntu8.19`；需要全新源码树时删除 `$W3_SYSTEMD_OUTROOT/systemd/src` 再运行。

## 2. 共享路径行为与保护

- `build-w3-simple.sh` 新增 `W3_BUILDROOT` 环境变量（默认仍为 `$REPO/data/processed/w3-build`）；`TARGET_SYSROOT` 默认改为固定的 `$REPO/data/processed/w3-build/target-sysroot`，这样隔离 `W3_BUILDROOT` 时仍能使用既有 target sysroot，而默认构建行为保持兼容。
- 对 `pkg=systemd`：
  - 若 `BUILDROOT` 等于 canonical `data/processed/w3-build`，直接拒绝并退出 1（避免覆盖 accepted debs）；推荐通过 `build-w3-systemd.sh` 使用隔离输出。
  - 若 fresh 源树解包失败，systemd 直接退出 1；其他包保持原有 `continue` 行为。
  - 解包之后、`dpkg-buildpackage` 之前调用 `prepare-w3-systemd-source.sh`；准备失败立即退出 1。
  - 设置 T46/T52 systemd 构建环境：workspace `dh-nss`（`data/processed/w3-build/systemd/tools/dh-nss`，检查 `dh_installnss`）、`PERL5LIB`、`DH_AUTOSCRIPTDIR`、`QEMU_SET_ENV=LD_LIBRARY_PATH=$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu`；若调用者未显式设置 `DEB_BUILD_PROFILES`/`DEB_BUILD_OPTIONS`/`DEB_CFLAGS_APPEND`/`DEB_CXXFLAGS_APPEND`，默认 stage1/noinsttest 与 `-Wno-error=shift-overflow`。
  - 构建失败立即退出 1；构建成功后自动执行 `python3 scripts/bootstrap/check-w3-systemd-debs.py "$BUILDROOT/systemd"`；检查失败立即退出 1。
- 其他包（非 systemd）：保持原有解包/构建/日志循环逻辑；`TARGET_SYSROOT` 默认在未指定 `W3_BUILDROOT` 时与原脚本完全一致。
- canonical 保护与 T55/候选隔离：
  - 本次验证的 OUTROOT 是 `data/processed/m2-t56/systemd-buildroot`，未写入 `data/processed/w3-build/systemd/`、`data/processed/m2-t52/systemd/`、T49/T52 rootfs/initramfs、T46 backup 或 T55 产物。
  - `build-w3-systemd.sh` 对任何位于 canonical `w3-build` 下的 OUTROOT 均拒绝（不仅限于 systemd 子目录）。

## 3. 验证记录

### 3.1 静态/语法与 fresh-tree 补丁幂等

- `bash -n scripts/bootstrap/build-w3-simple.sh scripts/bootstrap/prepare-w3-systemd-source.sh scripts/bootstrap/build-w3-systemd.sh` → PASS。
- Python `compile(open('scripts/bootstrap/check-w3-systemd-debs.py').read(), ...)` → PASS。
- fresh `dpkg-source -x data/raw/w3/systemd/systemd_255.4-1ubuntu8.19.dsc` 后连续运行两次 helper（证据：`reports/work/m2-systemd-build-integration-patch-test.log`）：
  - 第 1 次：`systemd patch applying` 0001（`debian/control`）、0005（`meson.build`）、0006（`debian/rules`）；`systemd patches ready: 0001/0005/0006 (UEFI 0002/0003 not applied)`；`debian/rules:44` 出现 `-Db_pie=true`。
  - 第 2 次：三个补丁均 `systemd patch already applied`；再次通过 `-Db_pie=true` 检查；`PATCH_IDEMPOTENCY_TEST=OK`。
- verifier 对当前 accepted T52 19 debs 的只读校验（`python3 scripts/bootstrap/check-w3-systemd-debs.py data/processed/w3-build/systemd`）：`deb_count=19`、`elf_files_checked=112`、`textrel_count=0`、`elf_types={'DYN': 112}`、6 key binaries 全部 `DYN (Position-Independent Executable file)`、`M2_SYSTEMD_BUILD_REGRESSION=OK`。
- wrapper canonical guard 测试：`W3_SYSTEMD_OUTROOT=$PWD/data/processed/w3-build scripts/bootstrap/build-w3-systemd.sh` 被拒绝（退出非零，未发生解包/构建/写入）。

### 3.2 隔离 clean rebuild（实际完成）

执行命令：

```bash
cd /data/dsh/ubuntu-loongarch64
W3_SYSTEMD_OUTROOT="$PWD/data/processed/m2-t56/systemd-buildroot" \
W3_LOG="$PWD/reports/work/m2-systemd-build-integration.log" \
W3_JOBS=2 \
scripts/bootstrap/build-w3-systemd.sh
```

结果：

- 进程最终输出 `T56_BUILD_RC=0`。
- 构建日志 `reports/work/m2-systemd-build-integration.log`（约 28 MB，255k 行）关键行：
  - `106:systemd patch applying: 0001-debian-enable-loong64-seccomp.patch`
  - `108:systemd patch applying: 0005-enable-cross-dbus-interfaces.patch`
  - `110:systemd patch applying: 0006-enable-pie-for-loong64-cross.patch`
  - `112:systemd patches ready: 0001/0005/0006 (UEFI 0002/0003 not applied)`
  - `113:===== BUILD systemd 255.4-1ubuntu8.19 =====`
  - `255177:===== EXIT systemd rc=0 =====`
  - `255179:deb_count=19`
  - `255180:elf_files_checked=112`
  - `255181:textrel_count=0`
  - `255182:elf_types={'DYN': 112}`
  - `255189:M2_SYSTEMD_BUILD_REGRESSION=OK`
  - `255190:===== SYSTEMD REGRESSION CHECK OK =====`
- 构建时链命令已观察到 `-pie`（例如 `machinectl`、`systemd-machine-id-setup`）；隔离源树 `data/processed/m2-t56/systemd-buildroot/systemd/src/debian/rules:44` 有 `-Db_pie=true`；`meson configure ...` 显示 `b_pie true`、`b_lto false`。
- 产物：`data/processed/m2-t56/systemd-buildroot/systemd/` 中 19 个 `.deb`，文件名集合与 accepted T52 完全一致；SHA256 清单保存在 `reports/work/m2-systemd-build-integration-debs.sha256`。
- **可复现性检查：隔离 clean rebuild 的 19 个 `.deb` SHA256 与 accepted T52 debs 全部相同**（`clean_rebuild_deb_hashes_equal_accepted=yes`）。
- 完整性检查：
  - accepted `data/processed/w3-build/systemd` 19 debs：`sha256sum -c .../SHA256SUMS.new` 通过（`accepted_debs_intact=yes`）。
  - T52 candidate `data/processed/m2-t52/systemd` 19 debs：同一 SHA 清单校验通过（`t52_candidate_intact=yes`）。
  - T46 backup `data/processed/w3-build/systemd-t46-textrel-backup`：`SHA256SUMS.old` 校验通过（`t46_backup_intact=yes`）。

## 4. 推荐调用/回归命令（给 lead）

1. 推荐的 systemd 隔离 clean build（含补丁准备与 verifier）：

```bash
cd /data/dsh/ubuntu-loongarch64
# 需要从 fresh source 重建时先移除旧 src（或换一个新 OUTROOT）
rm -rf "$PWD/data/processed/m2-t56/systemd-buildroot/systemd/src"
W3_SYSTEMD_OUTROOT="$PWD/data/processed/m2-t56/systemd-buildroot" \
W3_LOG="$PWD/reports/work/m2-systemd-build-integration.log" \
W3_JOBS=2 \
scripts/bootstrap/build-w3-systemd.sh
# 成功标准：退出 0，日志含 M2_SYSTEMD_BUILD_REGRESSION=OK 和
#           ===== SYSTEMD REGRESSION CHECK OK =====
```

2. 直接使用共享 `build-w3-simple.sh`（必须给隔离 `W3_BUILDROOT`；未显式设置 profile 时 systemd 分支自动默认 stage1/noinsttest）：

```bash
W3_BUILDROOT="$PWD/data/processed/m2-t56/systemd-buildroot" \
W3_LOG="$PWD/reports/work/m2-systemd-build-integration.log" \
W3_JOBS=2 \
scripts/bootstrap/build-w3-simple.sh systemd:255.4-1ubuntu8.19
```

3. 仅对已有 19 个 debs 目录做回归检查：

```bash
python3 scripts/bootstrap/check-w3-systemd-debs.py \
  "$PWD/data/processed/m2-t56/systemd-buildroot/systemd"
# 期望：deb_count=19, elf_files_checked=112, textrel_count=0, DYN:112,
#       M2_SYSTEMD_BUILD_REGRESSION=OK
```

4. fresh-tree 补丁幂等测试（不构建）：

```bash
tmp=$(mktemp -d /tmp/m2-systemd-src.XXXXXX)
dpkg-source -x "$PWD/data/raw/w3/systemd/systemd_255.4-1ubuntu8.19.dsc" "$tmp"
scripts/bootstrap/prepare-w3-systemd-source.sh "$tmp"
scripts/bootstrap/prepare-w3-systemd-source.sh "$tmp"  # 应全部 already applied
grep -n -- '-Db_pie=true' "$tmp/debian/rules"
rm -rf "$tmp"
```

## 5. 剩余事项与 lead 需要维护的文档/补丁清单

- **没有代码阻塞项**：本次共享路径修复与隔离 clean rebuild 回归已通过。
- UEFI `0002`/`0003` 未应用，仍是未来/full-build 事项；如未来启用 UEFI，需要在 `build-w3-systemd.sh`/`prepare-w3-systemd-source.sh` 或上层 profile 中显式选择并验证对应补丁与 profile，不要默认混入当前 stage1 构建。
- lead 维护的文档/清单（T56 按约束未改）：
  - `patches/systemd/series.append:1-3` 目前只描述 UEFI `0003` 的复制/追加，**未列 0001/0005/0006**。若它用作 fresh-build patch 管线/清单，需补充 0001、0005、0006（及它们的顺序）或改为引用新的 `prepare-w3-systemd-source.sh`。
  - `patches/systemd/README.md` 需补充 0001/0005/0006（尤其 0006 的 `-Db_pie=true` 原因）、新的 `scripts/bootstrap/build-w3-systemd.sh` / `prepare-w3-systemd-source.sh` / `check-w3-systemd-debs.py` 用法、隔离 OUTROOT 约束与 UEFI 0002/0003 的 future-only 说明。
  - `docs/`/handoff/相关 T49/T52/T54 报告可由 lead 引用本报告与新的回归命令；T56 未编辑这些文件。
- accepted `data/processed/w3-build/systemd/src/debian/rules` **仍是 T46 源树状态（有 0001/0005、无 0006）**；T56 按约束未改 accepted 源树/输出。共享构建器现在对 systemd 强制隔离 OUTROOT 并在构建前自动补丁，因此正常重建不会使用/覆盖 accepted 源树；若 lead 希望把 accepted 源树也同步到 0006，需显式运行 `prepare-w3-systemd-source.sh` 对 accepted 源树处理（属于数据变更，建议先备份/审查），或继续永久使用 fresh isolated build。
- `scripts/test/m2-systemd-textrel-build.sh`（T52 专用）仍保留其原有内联补丁/verifier 逻辑；新共享路径使用独立 helper/verifier。未来可选把 T52 脚本改为调用新 helper/verifier 以避免逻辑漂移，但 T56 未改它，避免影响 T52/T55 工件。
- T55 当前在 `reports/work/m2-systemd-dpkg-*` 与 `scripts/test/m2-systemd-dpkg-*` 有独立未跟踪/进行中产物；T56 未触碰任何 T55 脚本或文件。
- T49 历史 rootfs 脚本 `scripts/test/m2-systemd-qemu-rootfs.sh` 仍带 T49 的 `MemoryDenyWriteExecute=no` drop-in 逻辑；T52 使用 `scripts/test/m2-systemd-textrel-rootfs.sh`（不在 T56 修改范围）。

## 6. 约束与证据文件

- 未执行宿主包安装、SSH、Loongson host、BMC、kexec；无 shared `target-sysroot`/`target-shlibs` 修改（只读使用 canonical target sysroot）。
- 未执行 git commit；未修改 README/`docs/`/handoff/`patches/systemd/README.md`/`patches/systemd/series.append`/accepted systemd debs/T52 candidates/T49/T52 rootfs/initramfs/原始 rootfs/ISO/T55 files。
- 新增/修改的待 lead review 文件（`??` 可提交；证据日志被 `.gitignore:29 reports/work/m2-*-build*.log` 忽略，保留在工作树；如 lead 希望入库证据日志需显式 `git add -f`）：

```text
 M scripts/bootstrap/build-w3-simple.sh
?? scripts/bootstrap/build-w3-systemd.sh
?? scripts/bootstrap/prepare-w3-systemd-source.sh
?? scripts/bootstrap/check-w3-systemd-debs.py
?? reports/work/m2-systemd-build-integration-report.md
?? reports/work/m2-systemd-build-integration-debs.sha256
!! reports/work/m2-systemd-build-integration.log
!! reports/work/m2-systemd-build-integration-patch-test.log
```

- 隔离构建输出（保留用于审查/复现，不作为 accepted 晋升）：`data/processed/m2-t56/systemd-buildroot/systemd/`（19 debs，与 accepted T52 SHA 相同）。
- 其他证据路径：`reports/work/m2-systemd-t52-promotion-manifest.tsv`、`data/processed/w3-build/systemd-t46-textrel-backup/`、`reports/work/m2-systemd-textrel-report.md`。
