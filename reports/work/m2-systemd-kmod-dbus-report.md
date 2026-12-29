# M2 T46：systemd 255.4 kmod/dbus 恢复与 clean 重建报告

> 日期：2026-12-27（Asia/Shanghai）
> 负责人：`systemd-eng`
> 范围：T46（M2 systemd kmod/dbus 恢复）；仅本地 x86 宿主，未用 SSH/Loongson 主机，未做 BMC/kexec，未安装宿主包，未改 rootfs/ISO，未改共享 `toolchain-cross-bin/*`，未做 git commit。
> 结论：**kmod、dbus 均交叉构建 rc=0；target-sysroot/shlibs 已补齐；systemd 255.4 clean 重建 rc=0，`HAVE_SECCOMP=1`、`HAVE_KMOD=1`、`HAVE_DBUS=1`，恢复 kmod 生成物、udev `80-drivers.rules`、`systemd-dev` 的 37 个 D-Bus 接口 XML。UEFI/非 stage1 全量构建仍被缺失目标 dev 包和宿主工具阻塞（见 §5）。**

## 0. 结果摘要

| 项目 | 结果 |
|---|---|
| `kmod` 目标构建 | rc=0；产出 `kmod`、`libkmod2`、`libkmod-dev`（`31+20240202-2ubuntu7.2`，loong64） |
| `dbus` 目标构建 | rc=0；产出 9 个 `.deb`（`dbus`、`dbus-bin`、`dbus-daemon`、`dbus-session-bus-common`、`dbus-system-bus-common`、`dbus-user-session`、`dbus-x11`、`libdbus-1-3`、`libdbus-1-dev`；`1.14.10-4ubuntu4.2`） |
| sysroot 新增 | 4 个包 / 44 个文件 / 0 冲突：`libkmod2`、`libkmod-dev`、`libdbus-1-3`、`libdbus-1-dev`（`add-w3-sysroot-debs.sh` 记录） |
| shlibs 新增 | `target-shlibs.local` 追加实际 `DEBIAN/shlibs`：`libkmod 2 libkmod2 (>= 30~)`、`libdbus-1 3 libdbus-1-3 (>= 1.14.10)` |
| systemd clean 重建 | rc=0；19 个 `.deb`、15 个 `.ddeb`、`.changes`、`.buildinfo` |
| `config.h` | `HAVE_SECCOMP 1`（:422）、`HAVE_KMOD 1`（:346）、`HAVE_DBUS 1`（:302） |
| kmod 恢复 | systemd 包含 `systemd-modules-load`、`kmod-static-nodes.service` 等；udev 含 `80-drivers.rules`；`kmod.service` symlink 目标存在 |
| dbus 恢复 | `systemd-dev` 含 37 个 `usr/share/dbus-1/interfaces/*.xml`；`libdbus-1-dev` 已在 target-sysroot |
| 补丁 | 删除 T20 的 0004/旧0005/0006/0007；保留 0001；新增 `0005-enable-cross-dbus-interfaces.patch`、`patches/kmod/0001-*`、`patches/dbus/0001-*` |
| UEFI/full | **未构建（blocked）**；缺失目标 dev 包/宿主工具清单见 §5 |

## 1. 源码版本与获取

通过 `scripts/bootstrap/fetch-w3-sources.py` 拉取（SHA256 由 `.dsc` 校验，记录 `reports/work/m2-systemd-fetch.log`）：

```text
kmod    31+20240202-2ubuntu7.2
dbus    1.14.10-4ubuntu4.2
apparmor 4.0.1really4.0.1-0ubuntu0.24.04.9   （仅下载评估，未构建）
```

- `kmod` 构建树：`data/processed/w3-build/kmod/src`
- `dbus` 构建树：`data/processed/w3-build/dbus/src`
- `apparmor` 源码已解包于 `data/processed/w3-build/apparmor/src`（未构建；见 §5 恢复项）
- 旧 T20 的 `data/processed/w3-build/systemd/aux/{kmod,dbus}` 仅作历史参考；本 T46 使用 `data/raw/w3/{kmod,dbus}` 正式 W3 流程。

## 2. 工具/workaround 与精确构建命令

### 2.1 `kmod`（禁用 gtk-doc/manpages）

宿主缺 `gtk-doc-tools`、`xsltproc`（`dpkg-checkbuilddeps` 只报这两项，见
`reports/work/w3-extra-systemd-kmod-checkbuilddeps.log`），且不安装宿主包。采用
`patches/kmod/0001-bootstrap-disable-docs.patch`：

- `debian/rules`：去掉 `--enable-gtk-doc`，增加 `--disable-manpages`；删除
  `libkmod/docs/gtk-doc.make` 的 `gtkdocize` 规则，在 `override_dh_autoreconf` 中
  `touch libkmod/docs/gtk-doc.make`（上游 `autogen.sh` 的 fallback）后再 `dh_autoreconf`。
- `debian/libkmod-dev.files`：移除 `/usr/share/gtk-doc/`（避免缺少 HTML 文档时移动失败）。
- 首次构建在 `gtkdocize` 失败（`reports/work/w3-extra-kmod-attempt1.log`）；应用上述 fallback 后成功。

```bash
cd /data/dsh/ubuntu-loongarch64
# source tree: data/processed/w3-build/kmod/src 已应用 patches/kmod/0001-...
DEB_BUILD_PROFILES='nocheck nodoc noudeb' DEB_BUILD_OPTIONS='nocheck nodoc' \
W3_LOG=$PWD/reports/work/w3-extra-kmod.log W3_JOBS=2 \
scripts/bootstrap/build-w3-simple.sh kmod:31+20240202-2ubuntu7.2
```

结果：`reports/work/w3-extra-kmod.log:5556 ===== EXIT kmod rc=0 =====`。
产物：`data/processed/w3-build/kmod/{kmod,libkmod2,libkmod-dev}_31+20240202-2ubuntu7.2_loong64.deb`。
实际 `DEBIAN/shlibs`（`libkmod2`）：`libkmod 2 libkmod2 (>= 30~)`（另有 udeb 行，未写入通用
target-shlibs）。

**bootstrap 偏差（M2/M3 恢复项）**：`kmod` 包无 man pages；`libkmod-dev` 无
`/usr/share/gtk-doc/html/libkmod`。头文件、`libkmod.so`/`.so.2`、`libkmod.pc`、`kmod`
可执行工具均正常。恢复：宿主提供/workspace 解包 `gtk-doc-tools`+`xsltproc`（及
docbook-xsl/xml），撤销 `patches/kmod/0001-*` 后重建。

### 2.2 `dbus`（bootstrap 禁用 AppArmor；X11 auto off）

- `libapparmor-dev` 缺失；未构建 `apparmor` 源码：其 `dpkg-checkbuilddeps` 报宿主缺
  `apache2-dev`、`autoconf-archive`、`dh-apache2`、`libpython3-all-dev`、`python3-all`、
  `python3-all-dev`；且 apparmor `debian/rules` 还构建 Python SWIG 绑定/parser/apache
  module，当前 target-sysroot 也没有完整 Python dev 工具链。为不停止在非核心项，采用
  `patches/dbus/0001-bootstrap-disable-apparmor.patch`，仅做 verifiable 的普通最小构建。
- `libx11-dev` 不在 target-sysroot；dbus configure 的 X11 为 auto，结果为 `no`（不 fatal，
  `dbus-x11` 包仍生成）。`libaudit-dev`/`libcap-ng-dev`/`libselinux1-dev`/`libsystemd-dev`/
  `libexpat1-dev` 已在 sysroot。
- 宿主的 `autoconf-archive` 缺失：仅从 Ubuntu pool 下载 amd64/all `.deb` 解包到 workspace
  `data/processed/w3-build/systemd/tools/m2-host/autoconf-archive`（**未安装宿主包**），
  通过 `ACLOCAL_PATH` 使用；记录 `reports/work/m2-systemd-host-tools.log`。

```bash
cd /data/dsh/ubuntu-loongarch64
# source tree: data/processed/w3-build/dbus/src 已应用 patches/dbus/0001-...
ACLOCAL_PATH=$PWD/data/processed/w3-build/systemd/tools/m2-host/autoconf-archive/usr/share/aclocal \
DEB_BUILD_PROFILES='nocheck nodoc noinsttest noudeb' DEB_BUILD_OPTIONS='nocheck nodoc' \
W3_LOG=$PWD/reports/work/w3-extra-dbus.log W3_JOBS=2 \
scripts/bootstrap/build-w3-simple.sh dbus:1.14.10-4ubuntu4.2
```

结果：`reports/work/w3-extra-dbus.log:13330 ===== EXIT dbus rc=0 =====`；
配置摘要（`:583-589`）：`Building SELinux support: yes`、`Building AppArmor support: no`、
`Building systemd support: yes`、`Building X11 code: no`。
产物 9 个 `.deb`，实际 `DEBIAN/shlibs`（`libdbus-1-3`）：`libdbus-1 3 libdbus-1-3 (>= 1.14.10)`
（另有 udeb 行）。

**bootstrap 偏差（M2/M3 恢复项）**：dbus 无 AppArmor mediation、X11 autolaunch 关闭；
恢复需构建 `apparmor` 的 `libapparmor-dev`/`libapparmor1`（并处理其宿主 apache2/python 工具链）、
构建 `libx11-dev`（如需 X11 autolaunch），再撤销 `patches/dbus/0001-*` 重建 dbus。

### 2.3 target-sysroot 与 target-shlibs 追加（本任务负责）

使用 `scripts/bootstrap/add-w3-sysroot-debs.sh`，additive、无冲突，完整逐文件列表在
`reports/work/m2-systemd-sysroot-additions.log`：

```bash
cd /data/dsh/ubuntu-loongarch64
scripts/bootstrap/add-w3-sysroot-debs.sh reports/work/m2-systemd-sysroot-additions.log \
  data/processed/w3-build/kmod/libkmod2_31+20240202-2ubuntu7.2_loong64.deb \
  data/processed/w3-build/kmod/libkmod-dev_31+20240202-2ubuntu7.2_loong64.deb
scripts/bootstrap/add-w3-sysroot-debs.sh reports/work/m2-systemd-sysroot-additions.log \
  data/processed/w3-build/dbus/libdbus-1-3_1.14.10-4ubuntu4.2_loong64.deb \
  data/processed/w3-build/dbus/libdbus-1-dev_1.14.10-4ubuntu4.2_loong64.deb
```

结果：`libkmod2`+`libkmod-dev`：2 包/11 文件/0 冲突；`libdbus-1-3`+`libdbus-1-dev`：
2 包/33 文件/0 冲突。验证 `target-sysroot` 存在 `libkmod.h`、`libkmod.pc`、`libkmod.so/.so.2`、
`dbus.h`、`dbus-1.pc`、`libdbus-1.so/.so.3`、`dbus-arch-deps.h`。

`reports/work/toolchain-cross-bin/target-shlibs.local` 追加（实际 `DEBIAN/shlibs`，非手编版本号）：

```text
# M2 T46 kmod (2026-12-27; actual DEBIAN/shlibs of libkmod2_31+20240202-2ubuntu7.2_loong64)
libkmod 2 libkmod2 (>= 30~)
# M2 T46 dbus (2026-12-27; actual DEBIAN/shlibs of libdbus-1-3_1.14.10-4ubuntu4.2_loong64)
libdbus-1 3 libdbus-1-3 (>= 1.14.10)
```

该共享文件本轮只被追加上述映射；未改 `dpkg-shlibdeps` wrapper 或其他共享工具。

### 2.4 systemd 恢复与 clean 重建

- 反向应用 T20 的旧 0004/0005/0006/0007 源码改动（`reports/work/m2-systemd-patch-restore.log`）：
  `debian/systemd.install` 5 个 kmod 条目、`debian/udev.install` `80-drivers.rules`、
  `debian/systemd-dev.install` `usr/share/dbus-1/interfaces/` 全部恢复；
  `debian/rules` 恢复原 `dh_shlibdeps` 调用；`debian/shlibs.local.in` 恢复原内容（无本地
  libseccomp 行；映射已在共享 `target-shlibs.local`）。
- 新 `patches/systemd/0005-enable-cross-dbus-interfaces.patch` 应用于 `meson.build`：
  - `dbus_interfaces_dir` 在 cross 构建不再被强制为 `no`；`dbusdatadir` 及
    `dbussessionservicedir`/`dbussystemservicedir`/`dbus_interfaces_dir` 改用
    Meson `datadir / 'dbus-1'`（`/usr/share/dbus-1/...`），避免
    `PKG_CONFIG_SYSROOT_DIR` 导致安装目录变成 `.../target-sysroot/usr/share/...`。
  - 自定义 `export-dbus-interfaces` target 条件由 `if not meson.is_cross_build()` 改为
    `if dbus_interfaces_dir != 'no'`。
  - 接口生成通过 binfmt_misc `qemu-loongarch64` 运行目标 `systemd --bus-introspect`；
    构建时用 `QEMU_SET_ENV="LD_LIBRARY_PATH=$S/usr/lib/loongarch64-linux-gnu"` 只给 guest
    注入 runtime 库路径（不改宿主 `LD_LIBRARY_PATH`）。首次尝试因 sysroot 前缀导致目录错误，
    修正后重新 clean 构建成功（第一次 aborted 日志归档
    `reports/work/w3-extra-systemd-kmod-dbus-attempt1-killed.log`）。

最终 clean 命令（**无 `W3_NC`**）：

```bash
cd /data/dsh/ubuntu-loongarch64
T=$PWD/data/processed/w3-build/systemd/tools/dh-nss
S=$PWD/data/processed/w3-build/target-sysroot
DEB_BUILD_PROFILES='nocheck nodoc stage1 noinsttest' \
DEB_BUILD_OPTIONS='nocheck nodoc' \
DEB_CFLAGS_APPEND='-Wno-error=shift-overflow' \
DEB_CXXFLAGS_APPEND='-Wno-error=shift-overflow' \
PERL5LIB="$T/usr/share/perl5${PERL5LIB:+:$PERL5LIB}" \
PATH="$T/usr/bin:$PATH" \
DH_AUTOSCRIPTDIR="$T/usr/share/debhelper/autoscripts" \
QEMU_SET_ENV="LD_LIBRARY_PATH=$S/usr/lib/loongarch64-linux-gnu" \
W3_LOG=$PWD/reports/work/w3-extra-systemd-kmod-dbus.log W3_JOBS=2 \
scripts/bootstrap/build-w3-simple.sh systemd:255.4-1ubuntu8.19
```

结果：`reports/work/w3-extra-systemd-kmod-dbus.log:255064 ===== EXIT systemd rc=0 =====`。
（`dh-nss` 仍是 T20 workspace 解包工具；未安装宿主包。`-Wno-error=shift-overflow` 仍为
target glibc 头经 `-I` 引入的既有 workaround，不影响 seccomp。）

## 3. 验证

### 3.1 configure/编译证据

`reports/work/w3-extra-systemd-kmod-dbus.log`：

- `:8` `host architecture loong64`
- `:222` `Run-time dependency libseccomp found: YES 2.5.5`
- `:230` `Run-time dependency libkmod found: YES 31`
- `:260` `Run-time dependency dbus-1 found: YES 1.14.10`
- `:409-412` `D-Bus policy/session/system/interfaces directory` 均为 `/usr/share/dbus-1/...`
  （接口目录 `/usr/share/dbus-1/interfaces`）
- `:253720` `[1447/1447] .../tools/dbus_exporter.py interfaces ...`（目标 `systemd`/`systemd-*`
  程序由 QEMU 运行生成接口 XML）
- `:255064` `===== EXIT systemd rc=0 =====`

最终 `config.h`（`data/processed/w3-build/systemd/src/obj-loongarch64-linux-gnu/config.h`）：
`:422 HAVE_SECCOMP 1`、`:346 HAVE_KMOD 1`、`:302 HAVE_DBUS 1`、`:426 HAVE_SELINUX 1`、
`:398 HAVE_PAM 1`、`:356 HAVE_LIBFDISK 1`。

### 3.2 产物与文件恢复（详见 `reports/work/m2-systemd-systemd-artifacts.log`）

- `data/processed/w3-build/systemd/`：**19 `.deb` / 15 `.ddeb` / `changes` / `buildinfo`**；
  全部 `.deb` SHA256 在该日志中。
- `systemd` 包：`./usr/lib/systemd/systemd-modules-load`、
  `./usr/lib/systemd/system/kmod-static-nodes.service`、
  `./usr/lib/systemd/system/systemd-modules-load.service`、
  `sysinit.target.wants/{kmod-static-nodes,systemd-modules-load}.service` 均存在；
  `./usr/lib/systemd/system/kmod.service -> systemd-modules-load.service` 目标文件也在
  同包中（不再是 T20 的悬空 symlink）。
- `udev` 包：`./usr/lib/udev/rules.d/80-drivers.rules` 存在。
- `systemd-dev` 包：`./usr/share/dbus-1/interfaces/*.xml` **37** 个（与 build tree
  `debian/tmp/usr/share/dbus-1/interfaces` 37 个一致）。
- Depends 关键项：
  - `systemd`: `libkmod2 (>= 30~)`、`libseccomp2 (>= 2.5.5-1ubuntu3.1)`、
    `libsystemd-shared (= 255.4-1ubuntu8.19)`、`libsystemd0`、`systemd-dev` 等；
  - `udev`: `libkmod2 (>= 30~)`、`libudev1 (= ...)`、`systemd-dev` 等；
  - `libsystemd-shared`: `libkmod2 (>= 30~)`、`libseccomp2 (>= 2.5.5-1ubuntu3.1)` 等。
- 二进制链接证据 `reports/work/m2-systemd-seccomp-kmod-link-evidence.log`：
  - `libsystemd-shared-255.so` `DT_NEEDED` 含 `libkmod.so.2`、`libseccomp.so.2`；
  - `systemd-modules-load` `DT_NEEDED` 含 `libsystemd-shared-255.so`、`libkmod.so.2`；
  - `libsystemd-shared` 仍有 `UND seccomp_load`、`seccomp_init`、
    `seccomp_syscall_resolve_name`、`seccomp_rule_add_exact`（seccomp 未关闭）。

### 3.3 依赖闭合审计（详见 `reports/work/m2-systemd-dep-closure.log`）

- 以 W3/M2 已构建 `.deb` 池（260 个）为 provider 集合，审计 kmod/dbus/systemd 新 31 个包：
  **109 个依赖备选全部解析**。
- 未能从内置 `.deb` 池解析的依赖：
  - `libc6`：基础/交叉 runtime 输入（W3 rootfs/bootstrap 提供，非本池）；
  - `pkgconf`、`xml-core`：仅 `libdbus-1-dev` 的 dev 依赖（用于 target sysroot 构建元数据，
    不进最小 rootfs）；
  - **`systemd-container`：`libnss-mymachines` 的精确版本依赖**。因当前 `stage1` profile
    下 `systemd-container`（`Build-Profiles: <!stage1>`）不构建，`libnss-mymachines` 的
    依赖不闭合。rootfs 组装时**不要安装 `libnss-mymachines`**，或待非 stage1 全量重建
    产出 `systemd-container` 后再安装（见 §5）。

## 4. 修改/新增文件（供 lead review/commit）

- 删除（T20 bootstrap 裁剪不再需要）：
  - `patches/systemd/0004-bootstrap-drop-kmod-install-entries.patch`
  - `patches/systemd/0005-bootstrap-drop-cross-dbus-interfaces-install.patch`
  - `patches/systemd/0006-bootstrap-pass-debian-shlibs-local.patch`
  - `patches/systemd/0007-bootstrap-add-libseccomp-shlibs-entry.patch`
- 保留：`patches/systemd/0001-debian-enable-loong64-seccomp.patch`（seccomp；仍在源码 `debian/control:54`）
- 新增：
  - `patches/systemd/0005-enable-cross-dbus-interfaces.patch`（source patch；应用命令
    `cd /data/dsh/ubuntu-loongarch64/data/processed/w3-build/systemd/src && patch -p1 < /data/dsh/ubuntu-loongarch64/patches/systemd/0005-enable-cross-dbus-interfaces.patch`
    在 fresh extract/其他 patch 后执行；本轮已应用到 build tree）
  - `patches/kmod/0001-bootstrap-disable-docs.patch`
  - `patches/dbus/0001-bootstrap-disable-apparmor.patch`
- 修改：`reports/work/toolchain-cross-bin/target-shlibs.local`（追加 libkmod/libdbus-1 两行）
- 未修改：`README.md`、`docs/*`、`docs/handoff.md`、`docs/team/backlog.md`、
  `reports/work/toolchain-cross-bin/dpkg-shlibdeps` 或其他共享 wrapper；未 commit。
- 记录/日志（本任务）：
  - `reports/work/m2-systemd-fetch.log`、`m2-systemd-apparmor-extract.log`、
    `m2-systemd-kmod-extract.log`、`m2-systemd-dbus-extract.log`
  - `reports/work/w3-extra-kmod.log`（5556 rc=0）、`w3-extra-kmod-attempt1.log`（首失败）
  - `reports/work/w3-extra-dbus.log`（13330 rc=0）
  - `reports/work/w3-extra-systemd-kmod-dbus.log`（255064 rc=0）、
    `w3-extra-systemd-kmod-dbus-attempt1-killed.log`
  - `reports/work/m2-systemd-sysroot-additions.log`、`m2-systemd-host-tools.log`、
    `m2-systemd-patch-restore.log`、`m2-systemd-patch-changes.log`、
    `m2-systemd-kmod-dbus-artifacts.log`、`m2-systemd-systemd-artifacts.log`、
    `m2-systemd-seccomp-kmod-link-evidence.log`、`m2-systemd-dep-closure.log`、
    `m2-systemd-uefi-blockers.log`

## 5. 阻塞与下一步

### 5.1 UEFI 阶段 / 非 stage1 全量 systemd（未构建，blocked）

审计记录 `reports/work/m2-systemd-uefi-blockers.log`：

- 当前 `stage1` profile 排除 `systemd-boot`/`systemd-boot-efi`（`<!stage1>`）、关闭 bootloader；
  UEFI 需要改为非 stage1 并使用 `patches/systemd/0002-*`（loong64 arch 列表）与
  `0003-*`（EFI SIMD flags），本轮**未应用** 0002/0003。
- 非 stage1 systemd target dev 缺失（均不在当前 target-sysroot）：
  - `libapparmor-dev`、`libiptc-dev`、`libcryptsetup-dev`、`libcurl4-openssl-dev`、
    `libmicrohttpd-dev`、`libdw-dev`、`libpolkit-gobject-1-dev`、`libtss2-dev`、
    `libfido2-dev`、`libqrencode-dev`
  - （`libbz2-dev` 虽无 `bzip2.pc`，但 `bzlib.h`+`libbz2.so` 已有，systemd 使用
    `cc.find_library('bz2')` 回退，逻辑上可用；其他 `libcap/libcrypt/libpam/libidn2/
    libaudit/libdbus-1/libselinux/libacl/liblzma/liblz4/zlib/libpcre2/libgcrypt/libkmod/
    libblkid/libmount/libfdisk/libseccomp/libzstd/libp11-kit/libssl` 已在 sysroot。）
- 宿主缺 `python3-pyelftools`（0002 后 UEFI 非 stage1 Build-Depends；`python3-pefile` 在
  `nocheck/noinsttest` 下可用于 ukify 的依赖未当作当前阻塞，但 UEFI 全量构建需评估）；
  `python3-lxml` 未安装但 `nodoc` 下文档工具不运行。
- 结论：需先为上述 target dev 包建立源码构建（许多源码尚未 fetch），再移除 `stage1`、
  应用 0002/0003 并重建 systemd；当前不做 UEFI，避免在已知缺少 Build-Depends 的情况下
  强制构建。

### 5.2 其他恢复项

- `kmod` man pages + `libkmod-dev` gtk-doc HTML：撤销 `patches/kmod/0001-*` 并在宿主/workspace
  提供 `gtk-doc-tools`、`xsltproc`（含 docbook-xsl/xml）后重建。
- `dbus` AppArmor mediation 与 X11 autolaunch：构建 apparmor（`libapparmor1`/`libapparmor-dev`）
  与 `libx11-dev`（如需 X11）后撤销 `patches/dbus/0001-*` 重建；apparmor 的宿主缺口见 §2.2。
- `libnss-mymachines` 需 `systemd-container`（当前 stage1 未产出）；rootfs 先跳过该包，
  或非 stage1 全量构建后加入。
- `libdbus-1-dev` 的 `pkgconf`/`xml-core` 仅 dev 依赖，不进最小 rootfs。
- 宿主 `dh-nss` 仍为 workspace 解包使用（`data/processed/w3-build/systemd/tools/dh-nss`）；
  `autoconf-archive` 也是 workspace 解包；无宿主安装。

### 5.3 下一步 rootfs/QEMU（本轮未改 rootfs/ISO）

- 把新构建的 runtime/工具包加入目标仓库/rootfs（至少）：
  - kmod：`kmod`、`libkmod2`（`libkmod-dev` 仅 build）；
  - dbus：`dbus`、`dbus-bin`、`dbus-daemon`、`dbus-system-bus-common`、
    `dbus-session-bus-common`、`dbus-user-session`（可选）、`dbus-x11`（可选）、
    `libdbus-1-3`；
  - systemd：本次 19 个 `.deb`（注意 rootfs 需 `systemd-dev`，因 `systemd`/`udev` 包
    Depends 包含它；`libseccomp2` 已有 W3 构建；`systemd-container` 暂不构建，见
    `libnss-mymachines` 阻塞）。
- 之后在专用本地 QEMU TCG（不使用 SSH/Loongson 主机、不做 BMC/kexec）中以 systemd 为 init
  做启动/基础服务冒烟；apt/chrony/helper 不在本任务范围，未修改。
- 在更新 rootfs 前，建议先确认 `dbus` 包与 `systemd` 的 D-Bus unit/服务依赖关系以及
  `libnss-mymachines` 是否包含在 rootfs 包清单中。

## 6. 关键日志索引

```text
reports/work/w3-extra-kmod.log                          kmod build (rc=0 :5556)
reports/work/w3-extra-dbus.log                          dbus build (rc=0 :13330; config summary :583-589)
reports/work/w3-extra-systemd-kmod-dbus.log             systemd clean build (rc=0 :255064)
reports/work/m2-systemd-sysroot-additions.log           sysroot additions (4 pkgs/44 files/0 conflicts)
reports/work/m2-systemd-kmod-dbus-artifacts.log         kmod/dbus sha256 + metadata + shlibs
reports/work/m2-systemd-systemd-artifacts.log           systemd sha256 + metadata + file restore checks
reports/work/m2-systemd-seccomp-kmod-link-evidence.log  DT_NEEDED/UND seccomp + kmod link evidence
reports/work/m2-systemd-dep-closure.log                 dependency closure audit
reports/work/m2-systemd-uefi-blockers.log               UEFI/full-profile blockers
reports/work/m2-systemd-patch-restore.log               reverse old T20 patches
reports/work/m2-systemd-patch-changes.log               patch deletions/additions summary
reports/work/m2-systemd-host-tools.log                  autoconf-archive workspace provenance
```
