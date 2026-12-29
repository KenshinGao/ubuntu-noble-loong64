# M1 执行状态

> 更新时间：2026-12-27（Asia/Shanghai）
> 负责人：`lead`
> 说明：本文件记录 M1 当前真实进度；未执行/未验证的内容明确标注。

## 1. 已完成

### W1 交叉工具链

- 宿主：Ubuntu 24.04.3 amd64，内核 6.8.0-124-generic。
- 已安装固定版本：
  - `binutils-loongarch64-linux-gnu` 2.42-4ubuntu2.12
  - `gcc-13-loongarch64-linux-gnu` / `g++-13-loongarch64-linux-gnu` 13.3.0-6ubuntu2~24.04cross1
  - `gcc-14-loongarch64-linux-gnu` 14.2.0-4ubuntu2~24.04cross1
  - `libc6-dev-loong64-cross` 2.39-0ubuntu8.2cross1
  - `qemu-user-static` 1:8.2.2+ds-0ubuntu1.20
- 已验证 static/dynamic hello 在 `qemu-loongarch64-static` 下运行。
- 交叉编译器命令名为带版本号的 `loongarch64-linux-gnu-gcc-13`；无版本号 wrapper 在
  `reports/work/toolchain-cross-bin/`（不写入 `/usr/bin`）。

### W2 binutils（loong64 原生包，交叉构建）

- 源码：Ubuntu Noble `binutils 2.42-4ubuntu2.12`。
- 构建命令：`dpkg-buildpackage -a loong64 -d -b -uc -us -j4`（启用 `nocheck nodoc`）。
- 结果：退出码 0；生成 20 个 .deb（含 `binutils_2.42-4ubuntu2.12_loong64.deb`、
  `binutils-loongarch64-linux-gnu_..._loong64.deb`、`libbinutils` 等）。
- 产物位置（gitignored）：`data/processed/w2-build/binutils/`。
- 校验值：`reports/work/toolchain-w2-binutils-artifacts.sha256`。
- 冒烟：从 `.deb` 解包后，用 `qemu-loongarch64-static` 运行
  `/usr/bin/loongarch64-linux-gnu-as --version` 成功输出 `GNU assembler ... 2.42`。
- 首轮构建偏差（已记录在 `patches/binutils/`）：
  - 关闭 `--enable-jansson`（缺 loong64 libjansson）；
  - 使用 bundled zlib、关闭 zstd（缺 loong64 zlib/zstd dev）；
  - `dh_shlibdeps` 包装器补充 `-l/usr/loongarch64-linux-gnu/lib`。
  - 上述均属 M1 bootstrap 临时裁剪，M2/M3 需恢复并重建。

### W2 glibc stage1（成功）

- 源码：Ubuntu Noble `glibc 2.39-0ubuntu8.14`，应用 `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch`。
- 命令：`scripts/bootstrap/build-w2.sh --execute --only glibc-stage1 --jobs 4`。
- 结果：退出码 0；生成 `libc6-dev_2.39-0ubuntu8.14_loong64.deb`（SHA256
  `126c6727b1387790c1da1e8e9e2923ae749d91cbd02bb257711167585945b2e9`）。
- 产物位置（gitignored）：`data/processed/w2-build/glibc-stage1/`。
- 仅 stage1（libc6-dev）；完整 libc6/libc-bin 待 glibc stage2。

### W2 gcc-13 与 glibc stage2（成功）

- 已从 Ubuntu Noble 源码交叉构建 loong64 目标库：gmp、mpfr4、mpclib3、isl、zlib，
  产物在 `data/processed/w2-build/target-libs/`，解包到 `target-sysroot/`。
- gcc-13 构建成功（`toolchain-w2-gcc13-retry3.log`，EXIT=0）：24 个 .deb，含
  `gcc-13`、`g++-13`、`cpp-13`、`gcc-13-base`、`libgcc-13-dev`、
  `libstdc++-13-dev` 等；使用目标 sysroot 的 gmp/mpfr/mpc，`--without-isl`、
  `--without-system-zlib` 作为 bootstrap 裁剪。
- glibc stage2 构建成功（`toolchain-w2-glibc-stage2.log`，EXIT=0）：9 个 .deb，
  含 `libc6`、`libc-bin`、`libc-dev-bin`、`libc6-dev`、`libc6-dbg`、`nscd`、
  `locales` 等；`libc6_2.39-0ubuntu8.14_loong64.deb` 已产出。
- W2 流程完成：binutils → glibc stage1 → 目标库 → gcc-13 → glibc stage2。
- **已做 qemu-user 冒烟**：用交叉构建出的原生 loong64 gcc-13 在 qemu-user 下编译并
  运行 hello 成功（`scripts/bootstrap/verify-native-gcc.sh`，日志
  `reports/work/toolchain-native-gcc-qemu.log`）；测试根由 W2 产物组装，不是完整
  rootfs。**尚未验证**：完整 loong64 rootfs 内的 dpkg/apt 安装、gcc 原生重建；
  gcc-14 未构建；`-d` 偏差仍需后续消除。

### 内核与 linux-libc-dev（T8）

- 已按 ADR 0002 更新 `loong64-minimal.fragment`（关闭 MODULE_SIG/LOCKDOWN），
  重新生成 `.config`（7,250 行）和 annotations（5,754 条 loong64 policy），
  `--check` 通过。
- M1 内核交叉编译成功：`build_rc=0`，972 个 `.ko`，`vmlinuz.efi` 12 MiB，
  SHA256 `2ab028fad929ecfd89018212e57efb6eb599c218aae8f86e7b911c0db0c732da`；
  日志 `data/processed/kernel-build/logs/kbuild-m1-j4.log`。
- `linux-libc-dev_6.8.0-163.163_loong64.deb` 已构建（2.3 MiB，
  SHA256 `86dfc2040566f5b23099f091c6cca5da64beda3f0a5d9cde43e8ccd41b4695e1`），
  但使用了 `-d` 跳过 Build-Depends 检查，不是干净 buildd 结果。
- `linux-loong` / `linux-meta-loong` 打包骨架（补丁 0001–0003 与脚本）已产出并
  通过文件级静态检查；尚未构建 `.deb`。
- 未 QEMU/真机启动。

### 构建农场 T10（成功）

- 本地临时 APT 仓库（未签名，trusted=yes）：`data/raw/work/buildfarm/repo-t10/`，
  索引 23 个包（binutils 20 + libseccomp 3）；`local_repo.py verify` 通过。
- provenance：`data/raw/work/buildfarm/provenance/t10-*.json`，校验通过。
- 队列：2 个 L1（binutils、libseccomp），1 个 blocked（linux），61 个 pending。

### T9 补丁版 libseccomp（loong64）

- 基于 Ubuntu Noble `libseccomp 2.5.5-1ubuntu3.1` + `patches/libseccomp/series.ubuntu`
  （8 个 LoongArch/系统调用表补丁）。
- 交叉构建退出码 0；生成：
  - `libseccomp2_2.5.5-1ubuntu3.1_loong64.deb`
  - `libseccomp-dev_2.5.5-1ubuntu3.1_loong64.deb`
  - `seccomp_2.5.5-1ubuntu3.1_loong64.deb`
- 产物位置（gitignored）：`data/processed/libseccomp-build/`。
- 校验值：`reports/work/seccomp-libseccomp-artifacts.sha256`。
- qemu-user 冒烟：`scmp_sys_resolver -a loongarch64` 输出 `fstat=80`、
  `newfstatat=79`；最小程序 `rule_add` 返回 0。
- 未在原生 loong64 rootfs/真机安装或跑 `make check`；未构建 `python3-seccomp`。

### e2fsprogs 与 `dpkg-shlibdeps` 包装器修复（2026-12-27，已完成）

- 根因：Ubuntu dpkg-dev 1.22.6 的 `dpkg-shlibdeps` 只保留最后一个 `-L<file>`；e2fsprogs
  的 `dh_shlibdeps ... -- -Ldebian/e2fsprogs.shlibs.local` 覆盖了包装器的
  `target-shlibs.local`，导致 `libc.so.6` 找不到依赖信息（rc=25）。
- 修复：`reports/work/toolchain-cross-bin/dpkg-shlibdeps` 现在解析所有附着式 `-L<file>`，
  校验文件后可读、将调用方文件（按顺序）与 `target-shlibs.local`（兜底）合并为一个临时文件，
  只向真实工具传一个 `-L<merged>`；临时文件退出清理；其他参数顺序和退出码保持不变。
- 验证：合成二进制与真实 `e2fsck` 的 shlibs 查询均通过（`reports/work/w3-extra-e2fsprogs-shlibdeps-verify.log`）；
  `W3_LOG=.../w3-extra-e2fsprogs-retry3.log DEB_BUILD_PROFILES="pkg.e2fsprogs.no-fuse2fs nocheck nodoc"
  W3_NC=1 W3_JOBS=4 scripts/bootstrap/build-w3-simple.sh e2fsprogs:1.47.0-2.4~exp1ubuntu4.1`
  结果 `rc=0`。
- 产物（`data/processed/w3-build/e2fsprogs/`，10 个 `.deb`）：`e2fsprogs`、`libext2fs2t64`、
  `libcom-err2`、`libss2`、`libext2fs-dev`、`comerr-dev`、`ss-dev`、`logsave`、
  `e2fsck-static`、`e2fsprogs-l10n`；e2scrub_fail/5 个 systemd unit/udev 规则已包含在
  `e2fsprogs` 包内。
- 偏差：e2fsprogs-udeb 未构建（`noudeb` profile）；systemd/udev 目录仍由补丁 0001/0002
  固定；`-d` 与 `-nc` 复用构建树。M2/M3 恢复项见 `patches/e2fsprogs/README.md`。

### 内核配置草案（ADR 0002）

- `patches/linux/loong64-minimal.fragment` 已关闭 `CONFIG_MODULE_SIG`、
  `CONFIG_SECURITY_LOCKDOWN_LSM`（M1 决策）。
- 已用 Ubuntu `linux 6.8.0-163.163` 源码重新生成 `.config` 并通过 annotations
  `--check`（`check-config: all good`）。
- 快照：`patches/linux/config/loong64-draft.config`、
  `patches/linux/config/loong64-annotations.draft`。
- 旧版交叉编译产物（启用签名/lockdown）不作为 M1 产物；需用新配置重建。

### 其他准备

- 构建农场脚本 dry-run：29 测试/44 断言 PASS（`reports/work/buildfarm-dryrun.*`）。
- QA 硬件采集脚本、QEMU 冒烟脚本、M1 测试矩阵已交付；QEMU Q1–Q7 已在宿主通过。
- 安装器链审计完成（Subiquity/Curtin 无 loong64；M4 方案比较）。

## 1.1 W3 最小 rootfs（已组装并通过 qemu-user / QEMU 9.1 冒烟）

已构建 27 个基础源码包（`data/processed/w3-build/`，gitignored）：
base-files、base-passwd、dash、bash、coreutils、dpkg、diffutils、findutils、
debianutils、hostname、mawk、grep、gzip、sed、tar、ncurses、pcre2、libsepol、
libselinux、libzstd、attr、acl、libmd、bzip2、xz-utils、libcap2、libxcrypt。

已解决的 W3 关键问题：

- libselinux 链接：使用目标 pkg-config 包装器、target sysroot LDFLAGS、
  `nopython noruby` profile，构建成功；
- libcap2：bootstrap 补丁关闭 PAM、移除 `libpam-cap`、跳过上游 git clean 检查；
- bash：bootstrap 补丁跳过 `bash-static` 和 `bash-doc`，产出 `bash`/`bash-builtins`；
- coreutils/dpkg：补充 target sysroot 的 zlib/gmp 等 dev 包、glibc 相对 linker script、
  `target-shlibs.local` 覆盖（libcap/psx、libcrypt、glibc soname、ld-linux 等）；
- diffutils：构建期 `help2man` 需要 `QEMU_LD_PREFIX`；
- debianutils：需要宿主 `po4a`。

已组装：

- `data/processed/rootfs-w3/`（含 gcc-13，约 255 MiB）；
- `data/processed/rootfs-w3-boot/`（仅运行时，约 70 MiB）；
- `data/processed/w3-initramfs.cpio.gz`（约 27 MiB）。

已通过：

- **qemu-user chroot 原生编译**：`scripts/test/qemu-chroot-w3.sh`，
  输出 `hello from W3 chroot native gcc`、`W3_CHROOT_COMPILE_OK`，`chroot_rc=0`；
  日志 `reports/work/qemu-chroot-w3.log`。
- **QEMU 9.1 内核/initramfs 启动**：本地 QEMU 9.1.0（源码/构建/安装均在 `data/` 下），
  串口出现 `W3_INIT_START`、`W3_SHELL_OK`、`W3_INIT_DONE`；脚本输出
  `W3_INIT_DONE_FOUND=yes`、`W3_SHELL_OK_FOUND=yes`、`qemu_rc=0`；
  日志 `reports/work/qemu-system-w3.log`。无固件 direct boot 无 ACPI poweroff，
  内核在 `W3_INIT_DONE` 后打印 “System halted instead”，测试脚本检测到标记后终止 QEMU。
- QEMU 8.2.2 的失败已保留为历史记录：direct boot 不传 cmdline/initrd/FDT，
  内核在 `sparse_init()` 中 panic；决策见 ADR 0004。

尚未做：

- dpkg/apt 安装测试（rootfs 的 `/var/lib/dpkg/status` 仍为空，maintainer scripts 未运行）；
- systemd/chrony/apt 构建；
- 真机启动与验收；
- 恢复 `bash-static`、`bash-doc`、`libpam-cap`、libselinux/debconf 等 bootstrap 裁剪。

详细命令、补丁、日志与续作步骤见 [work/w3-rootfs.md](work/w3-rootfs.md) 和
[handoff.md](handoff.md)。

## 1.2 M1-vm（2026-12-27：QEMU 9.1 隔离准备完成，TCG 启动与 dpkg 验证通过；KVM 待后续）

- **QEMU 9.1.0** 在龙芯主机 `/home/m1-vm/` 隔离构建安装完成，未修改宿主根系统；configure
  `KVM support: YES`、glib 2.68.1、pixman 0.40.0；首次构建因 `qemu-deps` 中 glib 的
  `.so.0` 悬空而链接静态 `libglib-2.0.a` 失败，补齐匹配运行库与符号链接后
  `ninja -j8` 2329/2329、install rc=0；二进制
  `/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64`，SHA256
  `6a6217f8a370aa62033d5b3fe914f2d79a83788658f1e6171d6118e5fd0da7dc`。
- **素材**：`vmlinux`（SHA256 `60232e5fea9c0bfc770d0cdbe78a5ea4f82592a9bf467dc5649e1c6d5a2290ee`）
  与 `w3-initramfs.cpio.gz`（SHA256 `54fee75d...31843774ed`）已传
  `/home/m1-vm/artifacts/` 并校验（`reports/work/m1-vm-artifacts.sha256`）。
- **TCG 启动成功**：`scripts/test/m1-vm-kvm-w3.sh`（`ACCEL=tcg`）在龙芯主机专用 VM 中启动
  Linux 6.8.12 内核 + W3 initramfs；串口 `W3_INIT_START`、`W3_SHELL_OK`、`W3_INIT_DONE`
  全部出现，`W3_INIT_START_FOUND=yes`、`W3_SHELL_OK_FOUND=yes`、`W3_INIT_DONE_FOUND=yes`、
  `M1_VM_TCG_W3_OK`。日志 `reports/work/m1-vm-tcg-w3.log`。
- **KVM 失败**：`-accel kvm` 与 `-cpu la464`/`la132`/`max` 均报
  `Failed to put registers after init: No such device or address`；`-cpu host` 不受 QEMU 9.1
  LoongArch 支持。vm-eng 用 QEMU trace 定位 `kvm_check_cpucfg2()` 的
  `KVM_HAS_DEVICE_ATTR(KVM_LOONGARCH_VCPU_CPUCFG, attr=2)` 返回 `ENXIO`：宿主
  `5.10.0-60.116.0.143.oe2203.loongarch64` 的 LoongArch KVM 不支持 QEMU 9.1 所需
  CPUCFG2 device-attribute 接口。按 ADR 0005 采用 TCG 完成 M1-vm 启动；KVM 作为后续优化，
  未改宿主。日志 `reports/work/m1-vm-kvm-w3*.log`。
- **dpkg 验证通过（TCG）**：专用 initramfs
  （`data/processed/m1-vm-dpkg-initramfs.cpio.gz`，41 MiB，SHA256
  `0ca1b1204d4c3dfe711807c9b04bebbf606c4c5eb47a87f90315f1378a5dfc66`，38 个 .deb、
  5 层）在龙芯主机专用 VM 中执行：5 层全部 `M1_DPKG_LAYER_OK`（rc=0）、每层
  `M1_DPKG_AUDIT_CLEAN`、`EXPECTED_PACKAGES=38`、`FINAL_INSTALLED_COUNT=38`、
  `M1_DPKG_FAILURES=0`、`M1_DPKG_OK`、`M1_DPKG_VM_INIT_DONE`、`M1_VM_TCG_DPKG_OK`。
  日志 `reports/work/m1-vm-tcg-dpkg.log`；本地构建机 QEMU 9.1 TCG 冒烟
  `reports/work/m1-vm-dpkg-local-smoke.log` 亦为 38/38、failures=0。
- **非致命警告**：libc6 postinst 的 `which: not found`、dpkg/base-files postinst 的
  `deb-systemd-helper: not found`（rootfs 无 systemd/init-system-helpers）；不影响 rc=0 和
  audit，但说明 bootstrap rootfs 仍有缺口。`--force-confold` 保留预置 rootfs conffile。
- **限制**：这是专用 VM 验证，不是 M1-baremetal；apt 尚未构建/测试；目标 libgcc-s1/
  libstdc++6 未构建，dpkg 依赖验证需按实际产物解读（详见 `docs/work/m1-vm.md` 第 6 节）。

## 1.3 systemd 255.4 seccomp 阶段（2026-12-27，clean 构建 rc=0）

- 根因与修复：此前 meson cross file 的 `-I` 缺少 target sysroot，是因为构建时
  `TARGET_SYSROOT` 为空；按正确环境（`scripts/bootstrap/build-w3-simple.sh` + profile
  `nocheck nodoc stage1 noinsttest`）重跑后 cross file 含
  `-I$TARGET_SYSROOT/usr/include` 等。
- 结果：最终 clean 重跑 `rc=0`（`reports/work/w3-extra-systemd-clean.log` 末行），产出
  19 个 `.deb`、15 个 `.ddeb`、buildinfo/changes（`data/processed/w3-build/systemd/`）；
  产物校验与依赖见 `reports/work/w3-extra-systemd-artifacts.log`。
- seccomp 证据：`config.h` 有 `#define HAVE_SECCOMP 1`；clean configure
  `Run-time dependency libseccomp found: YES 2.5.5`；`libsystemd-shared-255.so` 的
  `DT_NEEDED` 含 `libseccomp.so.2`，`systemd`/`libsystemd-shared` 的 `Depends` 含
  `libseccomp2 (>= 2.5.5-1ubuntu3.1)`；**未做运行时 seccomp 过滤行为测试**。
- bootstrap 偏差：`HAVE_KMOD=0`（缺 libkmod-dev，kmod 构建缺宿主 gtk-doc-tools/xsltproc），
  `HAVE_DBUS=0`（cross 构建不生成 dbus interfaces；dbus 构建缺若干 target dev 包）；
  补丁 0004 删除 systemd 5 个 kmod 生成物条目和 udev `80-drivers.rules`，0005 删除
  systemd-dev `usr/share/dbus-1/interfaces/`；0006 在 rules 中显式
  `-Ldebian/shlibs.local`，0007 在 `shlibs.local.in` 增加 libseccomp 条目（0006/0007 与
  wrapper 修复重叠，M2/M3 清理）；UEFI 阶段 0002/0003 未应用。
- 宿主工具 workaround：`dh-nss` 从 Ubuntu 解包到
  `data/processed/w3-build/systemd/tools/dh-nss` 使用，未安装到宿主（证据
  `reports/work/w3-extra-systemd-dhnss-provenance.log`）。
- `dpkg-shlibdeps` 包装器同时补上默认 `./debian/shlibs.local` 合并；`target-shlibs.local`
  加入 libseccomp/libsystemd/libudev 条目（合成 `e2fsck` 测试验证）。
- 文档：`docs/work/seccomp-systemd-build.md` 第 9 节；UEFI 阶段、chrony/apt 待后续。

## 2. 进行中

- **龙芯 openEuler 主机已接入**（2026-12-27，`192.0.2.133:9999`；密码按用户明确指示记录在
  README）：已只读采集硬件/虚拟化信息，证据 `reports/work/hardware-loongson-20261227/`；
  主机 openEuler 22.03 LTS、Loongson-3C5000 16 核 / 64 GiB / 894 GiB SATA / UEFI、
  `/dev/kvm` 可用、CPU 含 `lvz`；未安装 QEMU/libvirt/edk2，dnf 源在 `bak/`。
- **M1-baremetal（2026-12-27，kexec 未通过；主机已恢复；按用户指示暂停，后续仅 QEMU）**：
  用户已授予试验机完全试验授权并提供
  3.5T 备份盘；已用解包 `ntfs-3g` 读写挂载并整机备份（`host-backup-20261227-155606`，
  2.8 GiB，`SHA256SUMS`）；新增 `m1-baremetal-initramfs`（84 MiB，SHA256
  `91bd526cdaa1b2e0c4551f180411d26464699bd673c8066ac1710cddda9635a4`），本地 QEMU TCG
  `M1_BAREMETAL_QEMU_OK`。16:03:26 真机 kexec `-e` 后主机不可达；**用户 16:22 现场重启
  恢复 openEuler，但 `/boot/m1-baremetal-result.txt` 不存在**（kexec 未到达写出结果的 init），
  **不标记 M1-baremetal 通过**。用户 16:31 指示不使用 BMC（无多余网线）、只在试验机跑
  QEMU 测试；M1-baremetal 暂停，**不要重跑 kexec**。按用户指示在试验机 QEMU 9.1 TCG 复测
  M1-baremetal initramfs 通过（`M1_BAREMETAL_QEMU_HOST_OK`，仅 QEMU、非裸机验收；日志
  `reports/work/m1-baremetal-qemu-host.log`）。
  详见 `docs/work/m1-baremetal.md`。
- **M2 chrony/apt（2026-12-27 17:53 进展）**：14 源包/43 `.deb` 已构建；**apt
  `2.8.4ubuntu0.1` 与 gpgv `2.4.4-2ubuntu17.7` 已构建**（apt/libapt-pkg6.0t64/apt-utils/
  libapt-pkg-dev；gpgv-only 最小 rules/control 补丁；无 libksba 运行依赖，qemu-user 通过）。
  **chrony runtime 本地+试验机
  QEMU 9.1 TCG 通过** `M2_CHRONY_QEMU_OK`（chronyd/chronyc 4.5、tracking、sources、iproute2
  6.1；36MiB initramfs，52 ELF 0 missing）；helpers adduser/ucf/init-system-helpers/tzdata/
  iproute2+libmnl 已构建。target-sysroot 累计 54 包/990 文件/0 冲突，`target-shlibs.local`
  累计新增 28 条。gcc-14 目标 `libgcc-s1`/`libstdc++6`/`gcc-14-base`、chrony/apt 包级 dpkg
  闭环（passwd/shadow、perl-base、debconf、
  sensible-utils、sysvinit-utils、systemd 集成、`_chrony` 配置）待做；证据
  `reports/work/m2-chrony-runtime-report.md`、`m2-chrony-qemu-host.log`、
  `m2-apt-build-report.md`、`m2-apt-prereqs-report.md`。
- **systemd M2/M3 恢复**：kmod（libkmod-dev/libkmod2）与 dbus（libdbus-1-dev/cross dbus
  interfaces）缺目标包；UEFI 阶段 0002/0003 未应用；补丁 0006/0007 在 wrapper 修复后可
  移除；详见 `docs/work/seccomp-systemd-build.md` 第 9 节。

## 3. 待做

1. 继续 M2：gcc-14 目标 `libgcc-s1`/`libstdc++6`/`gcc-14-base`、chrony/apt
   包级 dpkg 闭环（passwd/shadow、perl-base、debconf、sensible-utils、sysvinit-utils、systemd
   集成、`_chrony` 配置），随后 apt 专用 VM 安装测试；m2-gcc14/m2-apt-analysis 等并行；
   详见 `reports/work/m2-apt-build-report.md`、`m2-chrony-runtime-report.md`、`patches/apt/`。
2. M1-baremetal：暂停（kexec 未通过；用户指示不使用 BMC、只在试验机跑 QEMU 测试）；
   恢复前不重跑 kexec；详见 `docs/work/m1-baremetal.md`。
3. 恢复 bootstrap 裁剪并记录 M2/M3 待办（含 systemd kmod/dbus、0006/0007 清理、UEFI
   阶段）；补齐目标 libgcc-s1/libstdc++6 等缺口。
4. 继续 KVM 兼容性评估（宿主 5.10 KVM 与 QEMU 9.1）；硬件采集已归档，实测数据已写入
   `docs/work/qa-hardware.md` 4.9 节。
5. 用户确认 Secure Boot 需求；当前 M1 按“不做 Secure Boot”推进。

## 4. 关键文件

- [M1 计划](m1-plan.md)
- [Bootstrap 设计](bootstrap-design.md)
- [工具链工作记录](work/toolchain.md)
- [内核与启动链](work/kernel-boot.md)
- [seccomp/systemd 审计与构建](work/seccomp-systemd.md)、[T9 构建记录](work/seccomp-systemd-build.md)
- [构建农场](work/buildfarm.md)
- [硬件/测试](work/qa-hardware.md)
- [M1-vm 记录](work/m1-vm.md)
- [M1-baremetal 试验记录](work/m1-baremetal.md)
- [安装器审计](work/installer.md)
- [M2 共享依赖报告](../reports/work/m2-shared-deps-report.md)、
  [apt 依赖闭包分析](../reports/work/m2-apt-dependency-report.md)
- [M1-baremetal 只读诊断](../reports/work/m1-baremetal-diagnosis.md)
