# 项目交接与续作说明（M1 进行中）

> **如果本会话中断，新会话请先读本文件，再读 `README.md`、`docs/m1-status.md`、`docs/team/backlog.md`、`docs/work/w3-rootfs.md`。**
> 更新时间：2026-12-27（Asia/Shanghai）
> 工作目录：`/data/dsh/ubuntu-loongarch64`
> 当前阶段：**M1（Bootstrap 与基础工具链）进行中；M0 已完成并提交；W3 最小 rootfs 已可运行；本地 QEMU 9.1 已成功启动 Linux 6.8 loong64 内核和 initramfs；龙芯 openEuler 主机已通过 SSH 接入并完成只读硬件采集，QEMU 9.1 已在 `/home/m1-vm/` 隔离构建完成，M1-vm 内核/initramfs 经 TCG 启动成功且 dpkg 38 包安装验证通过（KVM 因宿主 5.10 KVM 缺 CPUCFG2 接口失败，后续优化）；2026-12-27 用户进一步授予试验机完全试验授权并提供备份盘，已完成整机备份与 M1-baremetal 本地 QEMU 验证；真机 kexec（16:03）后主机不可达，用户 16:22 现场重启恢复 openEuler，但 `/boot/m1-baremetal-result.txt` 不存在（kexec 未通过）；用户 16:31 指示不使用 BMC（无多余网线）、只在试验机跑 QEMU 测试，M1-baremetal 暂停；按用户指示在试验机 QEMU 9.1 TCG 复测 `M1_BAREMETAL_QEMU_HOST_OK`（仅 QEMU）；M2 14 源包/43 .deb、apt 2.8.4ubuntu0.1、gpgv 2.4.4 已构建；gcc-14 原生 libgcc-s1/libstdc++6/gcc-14-base 已构建并暂存（sysroot 61 包/1048 文件）；chrony runtime 本地+试验机 QEMU 通过（M2_CHRONY_QEMU_OK）；T41 完成（closure helpers + closure rootfs/initramfs 本地+试验机 QEMU `M2_CLOSURE_QEMU_OK`）；T42 完成（apt/gpgv 闭环 PASS 66 包/11 层；合并 chrony 91/92 被 PAM 阻塞，报告已出）；T43 完成（`patches/gcc-14/` + `build-w2.sh` + 隔离 clean rebuild，ALL CHECKS PASSED）；T47 完成（libpam-runtime 59301e1b…，overlay/adduser 验证）；T48 完成（100 包/15 层 PASS；本地+试验机 QEMU 通过 `M2_APT_QEMU_TCG_OK`）；T46 完成（kmod/dbus + systemd 255.4 HAVE_KMOD/HAVE_DBUS clean rebuild；sysroot 61/1048、shlibs 80 条；UEFI blocked）；T49 本地+试验机 QEMU 通过（systemd PID1 running/D-Bus active/kmod 31；37 包/739 ELF；host caveat PID1_EXE_MISSING/serial-getty failed；DT_TEXTREL/MDWE drop-in caveat）；T52 完成（PIE 重建 19 debs/0 TEXTREL；T52 rootfs 39 包/818 ELF 无 drop-in，本地+试验机 QEMU 通过，failed units 空、serial-getty/PID1_EXE 正常；T54 完成（PIE 19 debs 晋升 accepted w3-build/systemd，旧 T46 备份，112 ELF 0 TEXTREL/112 DYN）；T53/T58 target dev 10/10（sysroot 146/2334、shlibs 128）；T59 full/UEFI systemd 完成（27 debs/154 ELF DYN/0 TEXTREL，UEFI PE 无 LSX，verify OK），T60 140 包 full/UEFI rootfs/QEMU 完成（本地+试验机 `M2_SYSTEMD_UEFI_ROOTFS_QEMU_OK`；stock chrony 无 drop-in；shared shlibdeps/full helper 修复；ukify python3/pefile 缺）；T61 UEFI GRUB ESP/ISO 本地+试验机 QEMU PASS（full systemd 140 包；systemd-boot FAIL initrd overlap；Debian edk2 源固件测试夹具 provenance 待定），T62 完成（签名仓库首里程碑；本地+试验机 M3_APT_QEMU_OK，非完整 M3），T64 attempt-4 本地 QEMU verify-mode install+target PASS（含 running）及两条无 flag installer 路径 PASS；T70 用 clean base-files 修复 T69 的 x86-64 locale-check 缺陷（attempt3 保留证据、不作 host 候选）；默认标签 `Try Ubuntu Server`；host attempt-4 待试验机开机验收（T64 in_progress）；T55 完成（125 包真 dpkg DB + T52 PIE systemd，本地+试验机 QEMU；仅 chrony direct ExecStart drop-in；stock 失败因 dash 非 PIE，T57 完成（PIE dash + stock chrony 无 drop-in，本地+试验机 QEMU））；T56 完成（共享构建隔离/自动补丁/verifier，隔离 clean rebuild 19 debs SHA 与 accepted 一致；accepted src/rules 旧但 wrapper 强制补丁）；**M4a GRUB 2.12 loong64-efi 首次通过；EDK2 源码固件 + 目标 grub-install QEMU 验证通过（`M4_GRUB_QEMU_OK`；完整 target 包/NVRAM/固件 provenance 待决）**；**M4b/M4c B2 本地 QEMU 7 模式通过（`M4_FINAL_SUITE_ALL_OK`），试验机 QEMU uefi-iso/uefi-iso-install 通过（`M4_LIVE_QEMU_HOST_OK`，其余 5 模式仅本地）**；x86 构建机未改。**
>
> **架构/发布命名（2026-12-27 23:37 用户指示）**：内核 `uname -m`/systemd 检测 = `loongarch64`；Debian/Ubuntu dpkg/apt/`.deb` 架构 = `loong64`（GNU triplet `loongarch64-linux-gnu`），两者不可混改；日志中的 `loong64` 是包/内部路径名，不是 `uname -a`。最终发布产物不得含 M1–M4/Txx/`m2-systemd`/`m4-live` 等内部标签，按 Ubuntu 24.04 LTS loong64 正式风格；详见 `docs/naming.md`。T63 完成（`scripts/release/` release profile；正式命名/rootfs staging/dry-run，未建最终 ISO；剩余 T64）；T62 完成（签名仓库本地+试验机 QEMU；非完整 M3）；T64 attempt-4 本地 QEMU verify-mode install+target 及无 flag 路径 PASS；T70 修复 base-files x86-64 缺陷（attempt3 保留证据）；host attempt-4 待试验机开机验收（T64 in_progress）。

---

## 0. 30 秒速览

- **项目目标**：以 Ubuntu Noble（24.04）源码包为基线，建立可复现的 `loong64` 交叉 bootstrap、
  原生工具链、最小 rootfs、构建农场和真机验收流程，为 M2/M3/M4 打基础。
- **当前阶段**：M1。W1（交叉工具链）、W2（工具链源码构建）、内核/linux-libc-dev/linux-loong
  打包、libseccomp 补丁构建、构建农场本地仓库、QA/安装器审计、W3 基础包构建均已完成。
- **W3 已达成**：27 个基础源码包已构建；含 gcc-13 的最小 rootfs 和仅运行时 rootfs 已组装；
  **qemu-user chroot 中用 rootfs 自带 gcc-13 编译并运行 hello 成功**；
  **本地 QEMU 9.1.0 已成功启动内核和 initramfs，串口出现 `W3_INIT_START`、`W3_SHELL_OK`、
  `W3_INIT_DONE`**。
- **当前主要工作**：systemd 255.4 seccomp/kmod/dbus clean 重建完成（19 `.deb`，`HAVE_SECCOMP=1`/
  `HAVE_KMOD=1`/`HAVE_DBUS=1`；UEFI/非 stage1 仍被缺 target dev 阻塞；kmod 31/dbus 1.14.10 已建）；
  M1-vm 启动与 dpkg 已通过。**M2 进行中**：14 源包/43 `.deb`、apt 2.8.4ubuntu0.1、gpgv 2.4.4 已构建；
  **gcc-14 原生 libgcc-s1/libstdc++6/gcc-14-base 已构建并暂存 sysroot（61 包/1048 文件）**；
  chrony runtime 本地+试验机 QEMU 通过（`M2_CHRONY_QEMU_OK`）；**T41 helper 闭环完成**
  （closure rootfs 本地+试验机 QEMU `M2_CLOSURE_QEMU_OK`，20/20 标记；`m2-closure-qemu-host.log`）；
  **T42 完成**：apt/gpgv dpkg 闭环 PASS（66 包/11 层，真 dpkg DB，audit clean，qemu-user + 本地
  QEMU 两次；`m2-apt-dpkg-report.md`）；合并 chrony 91/92 在 layer 13 `chrony.postinst`→`adduser`→
  `chfn` PAM critical exit 82 失败；**T47 完成**：libpam-runtime 1.5.3-5ubuntu5.7 构建并验证
  overlay/`pam-auth-update`/adduser rc=0；**T48 完成**：合并 chrony/helper **100 包/15 层 PASS**
  （本地 qemu-user + QEMU 9.1 TCG；fresh initramfs 57MiB SHA `ae185cf8…`；`chrony.postinst` rc=0、
  `_chrony`/PAM/update-rc.d/systemd wants 正确；chrony daemon 未启动）；**试验机 QEMU 复测通过
  （19:44，`M2_APT_QEMU_TCG_OK`，qemu_rc=0，15/15 层、100/100；`m2-apt-chrony-t48-qemu-host.log`）**；
  **T43 gcc-14 完成**（patch/build-w2/clean rebuild ALL CHECKS PASSED）；**T46 完成**
  （kmod `31+20240202-2ubuntu7.2`/dbus `1.14.10-4ubuntu4.2`；systemd 255.4 clean rebuild；
  sysroot 61/1048、shlibs 80 条）；**T49 本地通过**（systemd 255.4 PID1 running、D-Bus active/ping、
  udev/modules-load/journald active、kmod 31、37 包/739 ELF；initramfs SHA `0078029d…`）；
  **试验机 QEMU 复测通过（19:59，`M2_SYSTEMD_QEMU_OK`，qemu_rc=0；host caveat：`PID1_EXE_MISSING=yes`
  （完整日志含 PID1_EXE=/usr/lib/systemd/systemd）、`serial-getty@ttyS0.service` failed；
  `m2-systemd-qemu-host.log`）**；caveat：T46 systemd 二进制 `DT_TEXTREL`，staging 以 drop-in 关闭
  journald/udevd/logind `MemoryDenyWriteExecute` 才通过（待重构建修复）；extraction-only 无 dpkg DB；
  基线误带 x86-64 `/usr/bin/locale-check` 已在副本移除；UEFI/全量仍 blocked。
  **T52 完成**：`patches/systemd/0006-enable-pie-for-loong64-cross.patch` 加 `-Db_pie=true`；
  19 debs/112 ELF 0 TEXTREL；T52 rootfs 39 包/818 ELF，无 MDWE/console drop-in；本地+试验机
  QEMU `M2_SYSTEMD_QEMU_OK`（qemu_rc=0；host failed units 空、serial-getty 正常、PID1_EXE 正确）；
  报告 `m2-systemd-textrel-report.md`。**T54 完成**：T52 PIE 19 debs 晋升 accepted `w3-build/systemd`
  （旧 T46 备份 `systemd-t46-textrel-backup`），全量 112 ELF 0 TEXTREL/112 DYN；报告
  `m2-systemd-t52-promotion-report.md`；**T56 完成**（共享构建隔离/自动补丁/verifier，隔离 clean rebuild 19 debs SHA 与 accepted T52 全同；`m2-systemd-build-integration-report.md`）；**T55 完成**（125 包真 dpkg DB + T52 PIE systemd，本地+试验机 QEMU `M2_SYSTEMD_DPKG_QEMU_OK`；仅 chrony direct ExecStart drop-in；stock 因 dash 非 PIE 失败，证据保留）；**T57 完成**（PIE dash + stock chrony 无 drop-in，本地+试验机 QEMU `M2_SYSTEMD_DASH_QEMU_OK`；T57 Pre-Depends delta 记录）；T53/T58 target dev 10/10（sysroot 146/2334、shlibs 128）；T59 full/UEFI systemd 完成（27 debs/154 ELF DYN/0 TEXTREL，UEFI PE 无 LSX，verify OK），T60 140 包 full/UEFI rootfs/QEMU 完成（本地+试验机 `M2_SYSTEMD_UEFI_ROOTFS_QEMU_OK`；stock chrony 无 drop-in；shared shlibdeps/full helper 修复；ukify python3/pefile 缺）；T61 UEFI GRUB ESP/ISO 本地+试验机 QEMU PASS（full systemd 140 包；systemd-boot FAIL initrd overlap；Debian edk2 源固件测试夹具 provenance 待定），T62 完成（签名仓库首里程碑；本地+试验机 M3_APT_QEMU_OK，非完整 M3），T64 attempt-4 本地 QEMU verify-mode install+target PASS（含 running）及两条无 flag installer 路径 PASS；T70 用 clean base-files 修复 T69 的 x86-64 locale-check 缺陷（attempt3 保留证据、不作 host 候选）；默认标签 `Try Ubuntu Server`；host attempt-4 待试验机开机验收（T64 in_progress）。
  **M4a 首次 QEMU/UEFI 通过**：GRUB 2.12 loong64-efi + EDK2 源码固件 + 目标 `grub-install --removable`
  磁盘在试验机 QEMU 复测通过（`M4_GRUB_QEMU_OK`）；尚缺完整 target grub 包/NVRAM/固件 provenance 决策。
  **M4b/M4c B2**：m4-live 本地 x86 QEMU 7 模式全过（`M4_FINAL_SUITE_ALL_OK`）；试验机 QEMU
  `uefi-iso`/`uefi-iso-install` 通过（`M4_LIVE_QEMU_HOST_OK`，18:28；其余 5 模式仅本地）；
  非正式 M4c（未签名内嵌 debs、无 systemd/apt/kmod、预构建 ESP、Debian EDK2 fixture）。
  **M1-baremetal 未通过**：本地 QEMU 通过；真机 kexec（16:03）后
  主机不可达，用户 16:22 现场重启恢复 openEuler，但无 `/boot/m1-baremetal-result.txt`；
  用户 16:31 指示不使用 BMC（无多余网线）、只在试验机跑 QEMU 测试，M1-baremetal 暂停；
  详见 `docs/work/m1-baremetal.md`。
- **并行 AI 员工（2026-12-27）**：`m2-deps-build`（unbound/gnutls28/chrony 完成；T53+T58 target dev 10/10，sysroot 146/2334、shlibs 128；GIR/introspection 缩减）；
  `m2-apt-analysis`（apt 2.8.4ubuntu0.1 与 gpgv 2.4.4 已构建）；`m2-chrony-runtime`（chrony runtime
  本地+试验机 QEMU 通过；T41 closure helpers 完成；T47 libpam-runtime 完成）；`m2-gcc14`（T34/T43
  完成：runtime 已暂存；patch/build-w2/clean rebuild ALL CHECKS PASSED）；`qa-dpkg`（T42 apt/gpgv
  dpkg 闭环 PASS；T48 完成 100 包/15 层 PASS；T55 完成 125 包真 dpkg DB + systemd 本地+试验机 QEMU（chrony direct ExecStart drop-in；stock 失败因 dash 非 PIE，T57 完成（PIE dash + stock chrony 无 drop-in，本地+试验机 QEMU））；`systemd-eng`（T46 完成 kmod/dbus + systemd 255.4
  HAVE_KMOD/HAVE_DBUS clean rebuild；T49 本地+试验机 QEMU 通过（历史 caveat）；**T52 完成**（PIE
  19 debs 0 TEXTREL；T52 rootfs 无 drop-in，本地+试验机 QEMU 通过，failed units 空）；`m4-grub`
  （M4a 首次+EDK2/grub-install 通过；剩余 target 包/NVRAM）；`m4-live`（B2 本地 7 模式通过；
  试验机 QEMU `uefi-iso`/`uefi-iso-install` 通过；其余 5 模式仅本地）。
- **硬件**：龙芯 openEuler 22.03 LTS 主机（Loongson-3C5000 16 核 / 64 GiB / 894 GiB SATA /
  UEFI，`/dev/kvm` 可用）已只读采集，证据 `reports/work/hardware-loongson-20261227/`；
  SSH 连接信息见 README（用户授权记录密码）；主机未安装 QEMU/libvirt/edk2，dnf 源在 `bak/`。
- **试验机授权/备份（2026-12-27）**：用户授予完全试验授权并提供 3.5T NTFS 备份盘
  （`/dev/sdb2`，`/home/bak-usbT`，读写挂载已用解包 `ntfs-3g`）；整机备份 2.8 GiB 至
  `/home/bak-usbT/ubuntu-test-bak/host-backup-20261227-155606`（`SHA256SUMS`；本地摘要
  `reports/work/loongson-host-backup-20261227.log`）。主机已于 16:22 重启恢复；M1-baremetal
  kexec 未通过（无结果文件）；用户 16:31 指示不使用 BMC、只在试验机跑 QEMU 测试，
  M1-baremetal 暂停。
- **代理**：国外下载使用 `http://192.0.2.11:7890`（当前环境已验证可用；如网络变化需重新确认）。
- **不要做**：不要把 Debian 二进制包混入最终仓库；不要把目标 loong64 包安装到宿主 `/usr`；
  不要在没有确认的情况下删除 `data/processed/` 或 `/var/lib/dpkg/status`；
  **不要再修改 DSH x86 机器的宿主系统（apt/dnf、/etc、内核、引导、磁盘、网络）**。

### 0.1 用户约束（2026-12-27，必须遵守）

1. DSH 的 x86 电脑只用于编译/项目构建，**不是试验机**；
2. 不再安装/升级/删除宿主系统包，不再修改宿主 `/etc`、内核、引导、磁盘或网络配置；
3. 目标系统测试、VM 验收、真机验收放到龙芯 openEuler 服务器或专用虚拟机；
4. x86 上的 QEMU 结果只作构建冒烟，不作为最终验收；
5. 龙芯服务器接入和验收方案见 ADR 0005；**SSH 已接入（2026-12-27）**，已只读采集；
   **2026-12-27 用户进一步授予龙芯试验机完全试验授权并提供备份盘**，可在备份后做
   M1-baremetal/磁盘/引导试验；M1-vm 仍优先专用 VM；x86 构建机约束不变；
   M1-baremetal 真机 kexec 未通过，主机已恢复但无结果文件；用户 16:31 指示不使用 BMC
   （无多余网线）、只在试验机跑 QEMU 测试，M1-baremetal 暂停；详见 3.4；
6. 当前没有可安装 ISO；M1 先用内核 + initramfs/rootfs，正式 ISO 属于 M4。

---

## 1. 项目总体目标与边界

### 1.1 目标

1. **M0（已完成）**：审计 Ubuntu Noble 源码基线、架构声明、依赖闭包和移植可行性。
2. **M1（进行中）**：完成可复现的交叉 bootstrap、基础工具链、最小 rootfs、离线 QEMU 验证；
   通过 openEuler 服务器/专用 VM 完成进一步验证，并在用户确认后做真机验收。
3. **M2/M3（后续）**：扩大原生构建覆盖、消除 bootstrap 裁剪、建立本地/正式仓库与签名、
   构建 systemd/chrony/apt 等核心包。
4. **M4（后续）**：安装器、ISO 和启动链正式化。

### 1.2 边界

- 最终仓库中的二进制包应由 Ubuntu Noble 对应源码包构建；Debian 仅作参考/验证，
  **Debian 二进制包不进入最终仓库**。
- 当前 W3 rootfs 是 bootstrap 测试 rootfs，不是安装器镜像，不是 M4 的 ISO。
- W3 rootfs 用 `dpkg-deb -x` 解包，尚未运行 maintainer scripts，dpkg 数据库为空；
  dpkg/apt 安装测试是后续任务。
- 真机验收是最终标准；QEMU 成功不等于真机成功。

### 1.3 关键决策

- ADR 0001：AMD64 交叉 bootstrap 为主，Debian loong64 仅作验证/补丁参考。
- ADR 0002：`linux-loong` + `linux-meta-loong`；`linux-libc-dev` 由主 `linux` 产出；
  M1 关闭 `MODULE_SIG`/`LOCKDOWN`，不启用 Secure Boot，不阻塞在 GRUB/systemd-boot 打包。
- ADR 0003：libseccomp 8 补丁系列；systemd 两阶段（先 seccomp 后 UEFI）；chrony 与补丁版
  libseccomp 一起；apt seccomp 暂缓；W2 首轮允许 `-d` 偏差。
- ADR 0004：QEMU 9.1 作为 W3 内核启动冒烟测试模拟器，本地构建，不覆盖宿主 QEMU 8.2。

---

## 2. 当前状态（按工作流）

### 2.1 M0（已完成并提交）

- 报告/清单：`docs/feasibility-report.md`、`docs/bootstrap-design.md`、
  `docs/package-compatibility.md`、`docs/hardware-requirements.md`、`docs/m1-plan.md`、
  `docs/architecture.md`、`docs/sources.md`、`docs/decisions/0001-bootstrap-strategy.md`。
- 数据：`manifests/ubuntu-noble-sources.csv.xz`、`manifests/architecture-stats.csv`、
  `manifests/debian-loong64-to-ubuntu-noble.csv.xz`、`reports/`。
- 关键数字：Noble release 37,306 源码包；585 个源码包架构字段显式排除 loong64；
  Debian loong64 同名映射 33,283（89.2%）；核心 50 包闭包 3,267 源码包、5 个 SCC。

### 2.2 W1 交叉工具链（完成）

宿主 Ubuntu 24.04.3 amd64 已安装固定版本：

- `binutils-loongarch64-linux-gnu 2.42-4ubuntu2.12`
- `gcc-13-loongarch64-linux-gnu` / `g++-13-loongarch64-linux-gnu` `13.3.0-6ubuntu2~24.04cross1`
- `gcc-14-loongarch64-linux-gnu 14.2.0-4ubuntu2~24.04cross1`
- `libc6-dev-loong64-cross 2.39-0ubuntu8.2cross1`
- `qemu-user-static 1:8.2.2+ds-0ubuntu1.20`

命令名是带版本号的 `loongarch64-linux-gnu-gcc-13`；wrapper 在
`reports/work/toolchain-cross-bin/`。static/dynamic hello 已通过 qemu。

### 2.3 W2 工具链源码构建（完成）

产物目录（gitignored）：`data/processed/w2-build/`。日志在 `reports/work/toolchain-w2-*.log`
（大日志被 `.gitignore` 忽略，`*-artifacts.log` 保留）。

| 步骤 | 结果 | 产物 |
|---|---|---|
| binutils 2.42-4ubuntu2.12 | EXIT=0 | 20 个 .deb（17 loong64 + 3 all）；`binutils`、`binutils-loongarch64-linux-gnu`、`libbinutils` 等；as/ld/readelf qemu 运行成功 |
| glibc stage1 2.39-0ubuntu8.14 | EXIT=0 | `libc6-dev_..._loong64.deb` |
| 目标库 gmp/mpfr4/mpclib3/isl/zlib | 全部 EXIT=0 | `data/processed/w2-build/target-libs/`，解包到 `target-sysroot/` |
| gcc-13 13.3.0-6ubuntu2~24.04.2 | EXIT=0 | 24 个 .deb：`gcc-13`、`g++-13`、`cpp-13`、`gcc-13-base`、`libgcc-13-dev`、`libstdc++-13-dev` 等 |
| glibc stage2 | EXIT=0 | 9 个 .deb：`libc6`、`libc-bin`、`libc-dev-bin`、`libc6-dev`、`libc6-dbg`、`nscd`、`locales` 等 |

W2 关键补丁/偏差（详见 `docs/work/toolchain.md`、`patches/`）：

- `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch`（已采纳）。
- `patches/binutils/0001-bootstrap-disable-jansson.patch`、
  `0002-bootstrap-use-bundled-zlib-disable-zstd.patch`（M1 bootstrap 裁剪）。
- `patches/gcc-13/0001-bootstrap-target-libs.patch`：目标 sysroot 的 gmp/mpfr/mpc；
  `--without-isl`、`--without-system-zlib`。
- `scripts/bootstrap/build-w2.sh` 已支持 `TARGET_SYSROOT`、`nolang=fortran,objc,obj-c++`。
- 交叉 `dh_shlibdeps`/`dpkg-shlibdeps`/`loongarch64-linux-gnu-pkg-config` wrapper 在
  `reports/work/toolchain-cross-bin/`。
- `target-shlibs.local` 持续补充目标库 shlibs 覆盖（2026-12-27 又加入 libcap/psx、libcrypt、
  glibc 各 soname、ld-linux 等；修正 `libbz2` key）。
- `-d` 偏差仍存在；gcc-14 未构建。

### 2.4 原生 gcc-13 qemu-user 冒烟（完成）

- 脚本：`scripts/bootstrap/verify-native-gcc.sh`；日志：
  `reports/work/toolchain-native-gcc-qemu.log`。
- 结果：用交叉构建出的 loong64 `gcc-13` 在 qemu-user 下编译并运行 hello 成功；
  输出 `hello from built loong64 gcc`，退出码 0。
- **限制**：不是完整 rootfs、不是 dpkg/apt 安装测试、不是真机启动。

### 2.5 Linux 6.8 内核与启动链（完成离线部分）

- 配置：`patches/linux/loong64-minimal.fragment`（ADR 0002：关闭 MODULE_SIG/LOCKDOWN）；
  `.config` 7,250 行；annotations 5,754 条 loong64 policy，`--check` 通过。
- M1 内核交叉编译成功：`build_rc=0`，972 个 `.ko`，`vmlinuz.efi` 12 MiB，
  SHA256 `2ab028fad929ecfd89018212e57efb6eb599c218aae8f86e7b911c0db0c732da`；
  日志 `data/processed/kernel-build/logs/kbuild-m1-j4.log`。
- `linux-libc-dev_6.8.0-163.163_loong64.deb`（SHA256
  `86dfc2040566f5b23099f091c6cca5da64beda3f0a5d9cde43e8ccd41b4695e1`），使用 `-d`。
- `linux-loong`/`linux-meta-loong` 的 `-d` 交叉构建成功：`linux-image-6.8.0-163-generic`、
  `linux-modules`、`linux-headers`、`linux-buildinfo`、`linux-image-loong64` 等 meta 包。
- 产物：`data/processed/kernel-build/`；日志 `data/processed/kernel-build/logs/`。
- 未做：真机启动、干净 buildd、dbgsym、GRUB/systemd-boot 编译；QEMU 9.1 内核启动已通过（见 2.9）。

### 2.6 libseccomp（完成交叉构建 + qemu 冒烟）

- Ubuntu `libseccomp 2.5.5-1ubuntu3.1` + `patches/libseccomp/series.ubuntu`（8 补丁）。
- 产物：`data/processed/libseccomp-build/{libseccomp2,libseccomp-dev,seccomp}_..._loong64.deb`；
  校验 `reports/work/seccomp-libseccomp-artifacts.sha256`。
- qemu 冒烟：`scmp_sys_resolver -a loongarch64` 输出 `fstat=80`、`newfstatat=79`；
  最小程序 `rule_add` 返回 0。
- 未在原生 rootfs/真机安装或跑 `make check`；未构建 python3-seccomp。

### 2.7 构建农场（完成本地仓库/provenance）

- 本地临时仓库：`data/raw/work/buildfarm/repo-t10/`（未签名，trusted=yes），23 个包
  （binutils 20 + libseccomp 3）；`local_repo.py verify` 通过。
- provenance：`data/raw/work/buildfarm/provenance/t10-*.json`；队列 2 个 L1、1 个 blocked、
  61 个 pending。
- 脚本在 `scripts/build/`；dry-run 29 tests/49 checks PASS。

### 2.8 QA / 安装器审计（完成离线部分）

- 硬件采集：`scripts/test/collect-hardware.sh`（只读，x86_64 dry-run 通过）。
- QEMU 冒烟：`scripts/test/qemu-smoke.sh`（Q1–Q7 PASS，Q8–Q14 SKIP）。
- 测试矩阵：`tests/m1/matrix.md`、`tests/README.md`、`tests/templates/m1-report.md`。
- 安装器审计：`docs/work/installer.md`（Subiquity/Curtin snap 无 loong64；
  `livecd-rootfs`/`live-cdimage` 无 loong64 白名单；M4 方案比较）。
- **真机未验证**；硬件信息待用户提供。

### 2.9 W3 最小 rootfs（进行中，已有重大进展）

详细记录见 **`docs/work/w3-rootfs.md`**。这里给出续作必需摘要。

#### 已构建的 27 个 W3 源码包

产物在 `data/processed/w3-build/<pkg>/`（gitignored）：

`base-files`、`base-passwd`、`dash`、`bash`、`coreutils`、`dpkg`、`diffutils`、`findutils`、
`debianutils`、`hostname`、`mawk`、`grep`、`gzip`、`sed`、`tar`、`ncurses`、`pcre2`、
`libsepol`、`libselinux`、`libzstd`、`attr`、`acl`、`libmd`、`bzip2`、`xz-utils`、`libcap2`、
`libxcrypt`。

关键版本与二进制包：

- `coreutils 9.4-3ubuntu6.3` → `coreutils`
- `dpkg 1.22.6ubuntu6.7` → `dpkg`、`dpkg-dev`、`dselect`、`libdpkg-dev`、`libdpkg-perl`
- `bash 5.2.21-2ubuntu4` → `bash`、`bash-builtins`（`bash-static`/`bash-doc` 临时跳过）
- `libcap2 1:2.66-5ubuntu2.4` → `libcap2`、`libcap2-bin`、`libcap-dev`（`libpam-cap` 临时移除）
- `libxcrypt 1:4.4.36-4build1` → `libcrypt1`、`libcrypt-dev`（2026-12-27 补充下载）
- 其余版本/产物见 `docs/work/w3-rootfs.md` 第 3 节。

#### 构建环境

```bash
cd /data/dsh/ubuntu-loongarch64
S=$PWD/data/processed/w3-build/target-sysroot
export PATH="$PWD/reports/work/toolchain-cross-bin:$PATH"
export TARGET_SYSROOT="$S"
export DEB_BUILD_PROFILES="nocheck nodoc"
export DEB_BUILD_OPTIONS="nocheck nodoc"
export DEB_CPPFLAGS_APPEND="-I$S/usr/include -I$S/usr/include/loongarch64-linux-gnu"
export DEB_LDFLAGS_APPEND="-L$S/usr/lib/loongarch64-linux-gnu -Wl,-rpath-link,$S/usr/lib/loongarch64-linux-gnu"
export QEMU_LD_PREFIX="/usr/loongarch64-linux-gnu"
```

`scripts/bootstrap/build-w3-simple.sh` 已内置以上变量、日志与 `W3_NC`/`W3_JOBS` 支持。
`W3_NC=1` 表示 `dpkg-buildpackage -nc`（不 clean，复用已有构建树）。

#### W3 关键修正/偏差

- 目标 `pkg-config` wrapper：`reports/work/toolchain-cross-bin/loongarch64-linux-gnu-pkg-config`。
- `dpkg-shlibdeps`/`dh_shlibdeps` 包装器优先搜索 target sysroot，再搜索宿主 cross runtime。
- target sysroot 中 glibc `libc.so` 改为相对名称 linker script（否则交叉链接会找宿主
  `/lib/loongarch64-linux-gnu/libc.so.6` 并失败）。
- `target-shlibs.local` 增加 libcap/psx、libcrypt、glibc 各 soname、ld-linux 等；
  `libbz2` key 修正为 `libbz2 1.0`。
- `diffutils` 构建需要 `QEMU_LD_PREFIX`（help2man 直接执行目标二进制）。
- `debianutils` 需要宿主 `po4a`。
- `bash` 补丁：`0001-bootstrap-skip-static-bash.patch`、
  `0002-bootstrap-skip-doc-package-under-nodoc.patch`（`binary` 只构建 arch 包）。
- `libcap2` 补丁：`0001-bootstrap-disable-pam.patch`、
  `0002-bootstrap-skip-libpam-cap.patch`、`0003-bootstrap-skip-git-clean-check.patch`。
- `base-passwd`：禁用 selinux/debconf；`sed`：`rmdir`→`rm -rf`。
- 全部仍为 `-d` 交叉构建，未做干净 buildd/完整测试。

#### rootfs 组装

- 脚本：`scripts/bootstrap/assemble-w3-rootfs.sh`
- 含 gcc：`data/processed/rootfs-w3/`（约 255 MiB）
- 仅运行时：`data/processed/rootfs-w3-boot/`（约 70 MiB）
- 运行时 `libgcc_s`/`libstdc++`/`libatomic`/`libgomp`/`libitm` 来自
  `data/raw/w3/runtime-cross/*.deb`，清单写入 rootfs 的 `/etc/w3-bootstrap-inputs.txt`。
- rootfs 使用合并 `/usr`；`/etc/passwd`/`/etc/group` 来自 base-passwd master 文件；
  已创建 `/etc/hostname`、`/etc/hosts`、`/etc/fstab`、`/etc/nsswitch.conf`、`/etc/shells`、
  `/etc/resolv.conf`、`/etc/mtab` 和 `/dev` 设备节点。
- `/var/lib/dpkg/status` 为空，尚未运行 maintainer scripts。

#### 已完成验证

1. **qemu-user chroot 原生编译**（成功）
   - 脚本：`scripts/test/qemu-chroot-w3.sh`
   - 日志：`reports/work/qemu-chroot-w3.log`
   - 结果：
     ```text
     W3_CHROOT_OK
     kernel: Linux 6.8.0-124-generic loongarch64
     arch: loongarch64
     os: Ubuntu 24.04 LTS
     shell: /usr/bin/dash
     gcc: gcc-13 (Ubuntu 13.3.0-6ubuntu2~24.04.2) 13.3.0
     ld: GNU ld (GNU Binutils for Ubuntu) 2.42
     hello from W3 chroot native gcc
     W3_CHROOT_COMPILE_OK
     chroot_rc=0
     ```
   - 这是 qemu-user，不是内核/真机启动。
2. **initramfs**（已生成）
   - 脚本：`scripts/bootstrap/make-w3-initramfs.sh`
   - 日志：`reports/work/w3-initramfs.log`
   - 产物：`data/processed/w3-initramfs.cpio.gz`，约 27 MiB，
     SHA256 `54fee75d33846bb8b542ccade44a168137507b17b9a6d56b63fc6a31843774ed`
     （2026-12-27 01:55 重建；如重建请以新日志为准）。
   - `/init` 是 `scripts/bootstrap/w3-init.c` 编译的静态 loong64 程序；挂载 `/proc`、`/sys`、
     `/dev`、`/dev/pts`，执行 shell/gcc 检查，最后 `reboot(RB_POWER_OFF)`。
3. **qemu-system 启动**（QEMU 8.2 失败；QEMU 9.1 成功）
   - 脚本：`scripts/test/qemu-system-w3.sh`
   - 日志：`reports/work/qemu-system-w3.log`
   - QEMU 8.2.2 直接启动无串口输出并超时；`in_asm` 跟踪显示内核在 `sparse_init()` 中
     panic，panic 字符串为 `%s: Failed to allocate %lu bytes align=0x%lx`（memblock 分配失败）。
   - 根因：QEMU 8.2 LoongArch direct boot 只加载 ELF 并设置入口，不设置 `a0/a1/a2`、
     不传 cmdline/initrd、不提供 FDT/EFI 引导信息；QEMU 9.1 才在
     `hw/loongarch/boot.c` 中加入 `init_boot_rom`/`init_cmdline`/`init_systab` 和 initrd 加载。
   - 决策见 ADR 0004；QEMU 9.1 本地构建完成。
   - **QEMU 9.1.0 成功结果（2026-12-27 01:55）**：串口日志出现
     `W3_INIT_START`、`W3_SHELL_OK`、`W3_INIT_DONE`；`W3_INIT_DONE_FOUND=yes`、
     `W3_SHELL_OK_FOUND=yes`、`qemu_rc=0`。内核在 `W3_INIT_DONE` 后打印
     “System halted instead”（无固件 direct boot 无 ACPI poweroff），测试脚本检测到
     标记后终止 QEMU。证据：`reports/work/qemu-system-w3.log`、`docs/work/w3-rootfs.md` 7.3。

---

## 3. 当前阻塞与风险

### 3.1 QEMU 9.1 构建与内核启动（已完成）

- 源码：`data/raw/qemu/qemu-9.1.0.tar.xz`，SHA256
  `816b7022a8ba7c2ac30e2e0cf973e826f6bcc8505339603212c5ede8e94d7834`。
- 源码树：`data/processed/qemu-9.1-src/`
- 构建树：`data/processed/qemu-9.1-build/`
- 本地安装前缀：`data/processed/qemu-9.1-install/`
- 配置日志：`reports/work/qemu-9.1-configure.log`
- 构建日志：`reports/work/qemu-9.1-build.log`
- 当前状态：`configure`、`ninja -j8`、`ninja install` 均成功；日志末尾 `BUILD_RC=0`，
  安装日志 `reports/work/qemu-9.1-install.log`；本地二进制版本 9.1.0。
- 如果未来构建未完成：在 `data/processed/qemu-9.1-build/` 重新执行 `ninja -j8` 即可，
  不需要重新 configure（除非源码/配置被改动）。
- 启动验证命令：
  ```bash
  QEMU=$PWD/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64 \
    scripts/test/qemu-system-w3.sh
  ```
  2026-12-27 已成功：`W3_INIT_DONE_FOUND=yes`、`W3_SHELL_OK_FOUND=yes`、`qemu_rc=0`。
  由于无固件 direct boot 没有 ACPI poweroff，内核在 `W3_INIT_DONE` 后打印
  “System halted instead”；脚本检测到标记后终止 QEMU。
- 证据：`reports/work/qemu-system-w3.log`、`docs/work/w3-rootfs.md` 7.3 节。

### 3.2 dpkg/apt 安装测试（dpkg 部分已通过；apt 未构建）

- rootfs 中 `/var/lib/dpkg/status` 为空，maintainer scripts 未运行。
- **M1-vm dpkg 验证已通过（2026-12-27，龙芯主机专用 VM，TCG）**：专用 initramfs
  （38 包、5 层，`data/processed/m1-vm-dpkg-initramfs.cpio.gz`，SHA256
  `0ca1b1204d4c3dfe711807c9b04bebbf606c4c5eb47a87f90315f1378a5dfc66`）5 层全部 rc=0、
  每层 `dpkg --audit` clean、38/38、`M1_DPKG_FAILURES=0`、`M1_VM_TCG_DPKG_OK`；日志
  `reports/work/m1-vm-tcg-dpkg.log`；方案/分层见 `docs/work/w3-dpkg-install-plan.md`、
  `manifests/w3-dpkg-install-manifest.csv`。非致命警告 `which: not found`、
  `deb-systemd-helper: not found` 已记录；apt 未构建/测试。
- **不要在 DSH x86 机器上做目标系统安装测试**（用户明确要求该机只做构建）。
  x86 上只做 `dpkg-deb` 静态检查与本地 QEMU TCG 冒烟
  （`reports/work/m1-vm-dpkg-local-smoke.log`）；目标安装测试在龙芯主机专用 VM 执行。
- 注意：W3 包之间存在依赖（如 `base-files` 依赖 `libcrypt1`，`dpkg` 依赖 zlib/bz2/lzma/zstd/
  selinux/ncurses，`coreutils` 依赖 libcap/libselinux/libacl/libattr/libgmp）。
- 可能需要补建 `libpam`、`libaudit`、`libcap-ng`、`libgcrypt`、`libssl`、`util-linux`、
  `e2fsprogs`、`perl-base`、`procps`、`shadow` 等包，才能满足完整 dpkg/apt 依赖。
- 2026-12-27 在 x86 工作区做过一次 `dpkg --root` 依赖顺序预检（**非验收，已停止**）：
  `base-files` 的 `Pre-Depends: awk` 需要先安装 `mawk`；`libc6` postinst 使用 `which`，
  需要 `debianutils` 的 alternatives；同一批 dpkg 调用会先 unpack 后 configure，
  因此必须分层安装（先 libc6，再基础库+mawk/tar/grep/gzip/sed，再 base-files/base-passwd/
  debianutils/dpkg/dash/bash/coreutils 等）。证据 `reports/work/w3-dpkg-root-prelim.log`。
  已在龙芯主机专用 VM（TCG）中按分层顺序重做并通过（见上）。

### 3.3 systemd/chrony/apt（systemd seccomp 阶段已通过；chrony/apt 待做）

- 按 ADR 0003：先 systemd seccomp 阶段，再 UEFI 阶段；chrony 与补丁版 libseccomp 一起；
  apt seccomp 暂缓。
- **systemd 255.4-1ubuntu8.19 seccomp 阶段 clean 构建 rc=0（2026-12-27）**：产出 19 个
  `.deb`、15 个 `.ddeb`（`data/processed/w3-build/systemd/`）；`HAVE_SECCOMP=1`，
  `libsystemd-shared-255.so` 链接 `libseccomp.so.2`，`systemd`/`libsystemd-shared` 的
  Depends 含 `libseccomp2 (>= 2.5.5-1ubuntu3.1)`；证据
  `reports/work/w3-extra-systemd-clean.log`、`w3-extra-systemd-artifacts.log`、
  `docs/work/seccomp-systemd-build.md` 第 9 节。
- bootstrap 补丁：0004（删除 systemd 5 个 kmod 生成物条目与 udev `80-drivers.rules`）、
  0005（删除 cross-build 不生成的 dbus interfaces 安装）、0006（rules 显式
  `-Ldebian/shlibs.local`）、0007（`shlibs.local.in` 加 libseccomp 条目）；0001 为
  libseccomp-dev loong64 补丁。`HAVE_KMOD=0`、`HAVE_DBUS=0`；0002/0003 UEFI 阶段未应用。
  0006/0007 与 `dpkg-shlibdeps` wrapper 修复重叠，M2/M3 清理。
- 恢复项：补宿主 `gtk-doc-tools`/`xsltproc` → 构建 kmod → 将 `libkmod2`/`libkmod-dev`
  加入 target sysroot → 撤销 0004；dbus 需补 `libapparmor-dev`、`libexpat-dev`、
  `libsystemd-dev`、`libx11-dev`（及宿主 `autoconf-archive`），并处理 cross 下 dbus
  interfaces 生成；详见 `docs/work/seccomp-systemd-build.md` 第 9.6 节。
- `dpkg-shlibdeps` 包装器已补上默认 `./debian/shlibs.local` 合并；`target-shlibs.local` 已加
  libseccomp/libsystemd/libudev 条目。
- 当前 rootfs 还没有 systemd，不能做真正的 init 启动测试；qemu-system 目前使用静态
  `/init` 做冒烟。

### 3.4 龙芯 openEuler 服务器 / M1-vm（SSH 已接入，硬件已采集）

- 2026-12-27 已通过 SSH（`192.0.2.133:9999`，root；密码按用户指示记录在 README；
  辅助脚本 `scripts/test/loongson-ssh.sh` / `loongson-scp.sh`）登录成功。
- 已只读运行 `scripts/test/collect-hardware.sh`，证据 `reports/work/hardware-loongson-20261227/`
  （162 个 raw 文件）：openEuler 22.03 LTS / 内核 5.10.0-60.116.0.143.oe2203.loongarch64 /
  Loongson-3C5000 16 核 / 64 GiB / 894 GiB SATA + LVM / UEFI；物理机
  （`systemd-detect-virt=none`）；`/dev/kvm` 存在、kvm 模块已加载、CPU 含 `lvz`。
- 主机未安装 QEMU/libvirt/edk2，`/etc/yum.repos.d/` 仅有 `bak/`（dnf 源被停用）；
  22.03 仓库 QEMU 为 6.2，24.03 为 8.2；QEMU 8.2 direct boot 在 x86 上已验证不可用。
  已在 `/home/m1-vm/` 下准备 QEMU 9.1.0（源码/解包依赖/安装前缀均在 `/home`，未改宿主
  根系统）；`--version` 9.1.0，`-accel help` 含 kvm/tcg，configure `KVM support: YES`；
  二进制 SHA256 `6a6217f8a370aa62033d5b3fe914f2d79a83788658f1e6171d6118e5fd0da7dc`，
  日志 `reports/work/loongson-qemu-9.1-*.log`。
- **M1-vm 启动**：`vmlinux` + W3 initramfs 已传到 `/home/m1-vm/artifacts/` 并校验；在龙芯
  主机专用 VM 中以 `-accel tcg` 启动成功（串口 `W3_INIT_START`、`W3_SHELL_OK`、
  `W3_INIT_DONE`，`M1_VM_TCG_W3_OK`，日志 `reports/work/m1-vm-tcg-w3.log`）。
  KVM 失败：`-accel kvm` 在 la464/la132/max 下均 `Failed to put registers after init:
  No such device or address`；vm-eng trace 定位到 `kvm_check_cpucfg2()` 的
  `KVM_HAS_DEVICE_ATTR` ENXIO，宿主 5.10 KVM 缺 QEMU 9.1 所需 CPUCFG2 device-attribute
  接口；`-cpu host` QEMU 9.1 LoongArch 不支持。按 ADR 0005 用 TCG 完成 M1-vm 启动，
  KVM 作为后续优化（日志 `reports/work/m1-vm-kvm-w3*.log`）。详见 `docs/work/m1-vm.md`。
- **M1-vm dpkg 验证（2026-12-27，TCG）**：专用 initramfs（38 个 .deb、5 层，SHA256
  `0ca1b1204d4c3dfe711807c9b04bebbf606c4c5eb47a87f90315f1378a5dfc66`）在龙芯主机专用
  VM 中执行：5 层全部 `M1_DPKG_LAYER_OK`（rc=0）、每层 `M1_DPKG_AUDIT_CLEAN`、38/38 包、
  `M1_DPKG_FAILURES=0`、`M1_DPKG_OK`、`M1_VM_TCG_DPKG_OK`；日志
  `reports/work/m1-vm-tcg-dpkg.log`。非致命警告 `which: not found`、
  `deb-systemd-helper: not found` 已记录；apt 尚未构建/测试。详见 `docs/work/m1-vm.md` 第 6 节。
- 当前没有可安装 ISO；M1-vm 先用内核 + initramfs/rootfs 在专用 VM 中启动（ADR 0005）。
- **2026-12-27 后续授权与 M1-baremetal（kexec 未通过；主机已恢复；按用户指示仅 QEMU 测试）**：
  用户授予试验机完全试验授权，
  提供 3.5T NTFS 备份盘（`/dev/sdb2`，`/home/bak-usbT`）；已用解包 `ntfs-3g` 读写挂载并整机
  备份到 `/home/bak-usbT/ubuntu-test-bak/host-backup-20261227-155606`（2.8 GiB，`SHA256SUMS`；
  本地摘要 `reports/work/loongson-host-backup-20261227.log`）。新建
  `scripts/test/m1-baremetal-init.c`、`build-m1-baremetal-initramfs.sh`、`qemu-m1-baremetal.sh`；
  上传 `m1-baremetal-initramfs.cpio.gz`（84 MiB，SHA256
  `91bd526cdaa1b2e0c4551f180411d26464699bd673c8066ac1710cddda9635a4`）；本地 QEMU TCG 结果
  `M1_BAREMETAL_QEMU_OK`（`reports/work/m1-baremetal-qemu*.log/txt`）。16:03:26 真机
  `kexec -e` 后主机不可达；用户 16:22 现场重启恢复 openEuler，但
  `/boot/m1-baremetal-result.txt` 不存在（kexec 未到达写出结果的 init），故**不标记通过**。
  用户 16:31 指示：没有多余网线给 BMC，**不要使用 BMC**，改在试验机跑 QEMU 测试；本地
  BMC 凭据、x86 ipmitool 工具与 BMC 日志已删除。**M1-baremetal 暂停、不重跑 kexec**；
  已按用户指示在试验机 QEMU 9.1 TCG 复测 M1-baremetal initramfs 通过
  （`M1_BAREMETAL_QEMU_HOST_OK`，仅 QEMU、非裸机验收；`reports/work/m1-baremetal-qemu-host.log`）。
  M2 与试验机 QEMU 验证继续。详见 `docs/work/m1-baremetal.md`。
- 只读诊断（`m1-boot-analysis`）：`reports/work/m1-baremetal-diagnosis.md`。高嫌疑原因是
  目标 6.8 KASLR 重定位与旧 kexec-tools 低地址 initrd 重叠（QEMU direct boot 不触发），
  其次 cmdline/initrd 交接或真实硬件早期挂起；`CONFIG_PANIC_TIMEOUT=0` 使 panic 不自启。
  真机重试需物理串口/控制台并改进 init（`/init`、结果早写、`nokaslr`/panic 超时）；当前
  暂停，不重跑 kexec，仅 QEMU 测试。

### 3.5 bootstrap 裁剪与技术债

- `bash-static`、`bash-doc` 未构建（bash 补丁）。
- `libpam-cap` 未构建（libcap2 补丁）。
- `base-passwd` 禁用 selinux/debconf。
- `gcc-13` 的 `libcc1-0` 未构建；完整 gcc 依赖链不完整。
- 目标运行时库来自 Ubuntu cross runtime 包（bootstrap 输入），M2/M3 需原生重建或明确记录。
- 所有 W3 构建使用 `-d`，未做干净 buildd 和完整测试。

### 3.6 宿主环境事故记录（2026-12-27）

- **事故**：`scripts/bootstrap/assemble-w3-rootfs.sh` 首次用 `cat > ... <<'EOF'` 写入时，
  外层 heredoc 被内层 `EOF` 提前截断；脚本剩余内容在宿主 shell 中执行，且 `$ROOTFS` 为空，
  误覆盖宿主 `/etc/hostname`、`/etc/hosts`、`/etc/fstab`、`/etc/nsswitch.conf`、
  `/etc/shells`、`/etc/ld.so.conf`、`/etc/ld.so.conf.d/loong64.conf`，并清空
  `/var/lib/dpkg/status` 和 `/var/lib/dpkg/available`；`/etc/mtab`、`/var/run` 也被改写。
- **恢复**：
  - `/var/lib/dpkg/status` 从 `/var/lib/dpkg/status-old` 恢复（1,525,723 字节）；
  - 运行 `dpkg --configure -a` 完成之前中断的 po4a 安装；`dpkg --audit` 和
    `apt-get check` 通过；
  - 重建 `/etc/hostname`（`homeserver`）、`/etc/hosts`、`/etc/fstab`（仅注释）、
    `/etc/nsswitch.conf`（从 `/usr/share/libc-bin/nsswitch.conf`）、`/etc/shells`、
    `/etc/ld.so.conf`（`include /etc/ld.so.conf.d/*.conf`）；
  - 删除 `/etc/ld.so.conf.d/loong64.conf` 并运行 `ldconfig`；
  - `/var/run -> /run`、`/etc/mtab -> /proc/self/mounts` 已恢复；
  - `/etc/resolv.conf` 由 systemd-resolved 自动恢复为 127.0.0.53 stub。
- **后续防护**：
  - `assemble-w3-rootfs.sh` 已改为 `write` 工具完整重写，外层使用独立 heredoc 分隔符；
    脚本开头检查 `ROOTFS` 必须以 `$REPO/` 开头且非空，删除前使用 `rm -rf -- "$ROOTFS"`；
  - 运行脚本前先 `bash -n` 和检查 `ROOTFS`；
  - 不要把未经验证的 heredoc 脚本直接粘到 shell。
- 影响：宿主 dpkg 数据库已恢复，当前 `dpkg -l` 约 1,566 个包，`dpkg --audit` 无异常；
  未把目标 loong64 包安装到宿主。

---

## 4. 宿主环境变更

- 宿主：Ubuntu 24.04.3 amd64；工作目录 `/data/dsh/ubuntu-loongarch64`。
- 交叉工具链见 W1。
- W2 宿主构建工具：`debhelper`、`quilt`、`texinfo`、`autoconf2.69`、`gperf`、`help2man`、
  `dwz`、`debugedit`、`patchutils`、`chrpath`、`libgc-dev`、`libisl-dev`、`libmpc-dev`、
  `libmpfr-dev`、`libgmp-dev`、`libjansson-dev`、`sharutils`、`locales-all`、`po-debconf`、
  `rdfind`、`symlinks` 等。
- W3 新增宿主工具：`dh-exec`、`dh-package-notes`、`autoconf-dickey`、`dh-python`、`gem2deb`、
  `po4a`。
- 2026-12-27 新增：`qemu-system-misc`（QEMU 8.2.2，用于尝试 direct boot）、
  `device-tree-compiler`、`libpixman-1-dev`、`libfdt-dev`、`ninja-build`、`meson`、
  `python3-venv`。
- 本地 QEMU 9.1：源码/构建/安装均在 `data/` 下，未覆盖宿主 `/usr/bin/qemu-system-loongarch64`。
- 未把目标 loong64 包安装到宿主 `/usr`；未制作 ISO。
- **自 2026-12-27 用户指示起，不再新增宿主系统级修改**（不 apt/dnf、不改 `/etc`、不改内核/
  引导/磁盘/网络）；现有宿主工具保留用于构建和本地 QEMU 冒烟；目标系统安装/验收测试移到
  龙芯 openEuler 服务器上的专用 VM。详见 ADR 0005。
- 代理：`http://192.0.2.11:7890`（当前可用；`curl -x ...` 或 `export http_proxy/https_proxy`）。
  历史记录中还有 `192.0.2.9:7890`、`203.0.113.10:7897`，2026-12-27 实测不可达；
  使用前先用 `curl -I -x` 验证。下载国外源码（QEMU 等）时使用该代理。

---

## 5. 关键文件与目录

- 进度/交接：`README.md`、`docs/m1-status.md`、`docs/handoff.md`、`docs/team/backlog.md`。
- W3 详细记录：`docs/work/w3-rootfs.md`。
- M1-vm 记录：`docs/work/m1-vm.md`、`scripts/test/m1-vm-kvm-w3.sh`、
  `scripts/test/loongson-ssh.sh`、`scripts/test/loongson-scp.sh`。
- 工具链：`docs/work/toolchain.md`、`scripts/bootstrap/`、`patches/binutils/`、
  `patches/gcc-13/`、`patches/glibc/`、`reports/work/toolchain-*`。
- 内核/启动：`docs/work/kernel-boot.md`、`docs/work/kernel-boot-evidence.md`、
  `patches/linux/`、`patches/grub2/`、`data/processed/kernel-build/`。
- seccomp/systemd：`docs/work/seccomp-systemd.md`、`docs/work/seccomp-systemd-build.md`、
  `patches/libseccomp/`、`patches/systemd/`。
- 构建农场：`docs/work/buildfarm.md`、`scripts/build/`、`manifests/buildfarm-*.yaml`、
  `data/raw/work/buildfarm/`。
- QA：`docs/work/qa-hardware.md`、`scripts/test/`、`tests/`。
- 安装器：`docs/work/installer.md`。
- W3：
  - `scripts/bootstrap/build-w3-simple.sh`
  - `scripts/bootstrap/assemble-w3-rootfs.sh`
  - `scripts/bootstrap/make-w3-initramfs.sh`
  - `scripts/bootstrap/w3-init.c`
  - `scripts/test/qemu-chroot-w3.sh`
  - `scripts/test/qemu-system-w3.sh`
  - `data/raw/w3/`（源码）、`data/processed/w3-build/`（构建产物）
  - `data/processed/rootfs-w3/`、`data/processed/rootfs-w3-boot/`
  - `data/processed/w3-initramfs.cpio.gz`
  - `reports/work/w3-*.log`
  - `patches/base-passwd/`、`patches/sed/`、`patches/bash/`、`patches/libcap2/`
- QEMU 9.1：
  - `data/raw/qemu/qemu-9.1.0.tar.xz`
  - `data/processed/qemu-9.1-src/`
  - `data/processed/qemu-9.1-build/`
  - `data/processed/qemu-9.1-install/`
  - `reports/work/qemu-9.1-configure.log`、`reports/work/qemu-9.1-build.log`
  - `docs/decisions/0004-qemu-9.1-test-harness.md`

---

## 6. 下一步执行清单（按顺序，含命令）

### Step 0：确认工作区状态

```bash
cd /data/dsh/ubuntu-loongarch64
git status --short
git log --oneline -10
tail -30 reports/work/qemu-9.1-build.log
```

### Step 1：确认 QEMU 9.1 构建并复验 W3 initramfs 启动

```bash
# 如果 ninja 仍在运行，等待；如果未运行/中断：
cd data/processed/qemu-9.1-build && ninja -j8
cd /data/dsh/ubuntu-loongarch64

# 检查本地 QEMU
data/processed/qemu-9.1-install/bin/qemu-system-loongarch64 --version

# 重新生成 initramfs（可选；若 rootfs 有改动）
scripts/bootstrap/make-w3-initramfs.sh

# 用 QEMU 9.1 启动
QEMU=$PWD/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64 \
  scripts/test/qemu-system-w3.sh
```

验收标准：

- `reports/work/qemu-system-w3.log` 出现 `W3_INIT_START`、`W3_SHELL_OK`、`W3_INIT_DONE`；
- `qemu_rc=0`（或至少 `W3_INIT_DONE` 出现并正常退出）；
- 如仍失败，保存串口日志、`in_asm` 跟踪和 QEMU 版本，更新 `docs/work/w3-rootfs.md`。

### Step 2：dpkg 安装测试（已在 M1-vm 专用 VM 通过；apt 待做）

2026-12-27 已用 `qa-dpkg` 的专用 initramfs 在龙芯主机专用 VM（TCG）通过：

- 镜像：`data/processed/m1-vm-dpkg-initramfs.cpio.gz`（38 包、5 层，SHA256
  `0ca1b1204d4c3dfe711807c9b04bebbf606c4c5eb47a87f90315f1378a5dfc66`）；
- 运行：`ACCEL=tcg TIMEOUT=300 LOG=$PWD/reports/work/m1-vm-tcg-dpkg.log \
  scripts/test/m1-vm-kvm-dpkg.sh`（需先把 initramfs 传到
  `/home/m1-vm/artifacts/m1-vm-dpkg-initramfs.cpio.gz`，kernel 已在 artifacts）；
- 结果：5 层全部 rc=0、每层 `dpkg --audit` clean、38/38、`M1_DPKG_FAILURES=0`、
  `M1_DPKG_OK`、`M1_VM_TCG_DPKG_OK`；日志 `reports/work/m1-vm-tcg-dpkg.log`；
- 方案/分层：`docs/work/w3-dpkg-install-plan.md`、`manifests/w3-dpkg-install-manifest.csv`；
- 后续：apt 构建后在专用 VM 中做 apt/完整安装流程；**不要在 x86 做目标安装测试**；
  重跑 dpkg 前用 `scripts/test/build-m1-vm-dpkg-initramfs.sh` 重建 initramfs 并上传龙芯主机；
- 原始 x86 `dpkg --root` 预检仅历史参考（`reports/work/w3-dpkg-root-prelim.log`，非验收）。

### Step 3：补齐 W3 运行依赖与 chrony/apt（systemd seccomp 已通过）

- systemd 255.4 seccomp 阶段已 clean 构建 rc=0（19 个 `.deb`，`HAVE_SECCOMP=1`）；
  bootstrap 补丁 0004/0005 暂删 kmod/dbus 安装条目，0006/0007 为 shlibs workaround；
  恢复项见 `docs/work/seccomp-systemd-build.md` 第 9 节。
- **M2 进展（2026-12-27）**：`m2-deps-build` 已从 Ubuntu Noble 源码构建并验证 11 个共享
  依赖源码包/35 个 loong64 `.deb`（libunistring/libidn2/libtasn1-6/libbsd/libedit/libffi/
  nettle/expat/libevent/xxhash/p11-kit），target-sysroot 增量 38 包/827 文件/0 冲突，
  `target-shlibs.local` 加 17 条，新增 `scripts/bootstrap/add-w3-sysroot-debs.sh`；详见
  `reports/work/m2-shared-deps-report.md`。`m2-apt-analysis` 完成 apt `2.8.4ubuntu0.1`
  依赖闭包/构建计划（`reports/work/m2-apt-dependency-report.md`）；unbound/gnutls28 已取
  源码待构建，chrony/apt 未构建。
- 下一步按 ADR 0003：先 unbound（`pkg.unbound.libonly`）→ gnutls28 → chrony；apt 还需
  gcc-14 目标 `libgcc-s1`/`libstdc++6`、gpgv/gnupg2、ubuntu-keyring、db5.3/db-defaults、
  triehash、libassuan/npth 及 apt CMake 交叉修正；补齐 systemd 恢复所需的 libkmod/libdbus
  等目标包（kmod 需宿主 gtk-doc-tools/xsltproc；dbus 需 libapparmor-dev/libexpat-dev/
  libsystemd-dev/libx11-dev 及宿主 autoconf-archive）。
- 保留 `dpkg-shlibdeps` wrapper 修复与合成测试；评估移除 systemd 0006/0007。
- 每完成一个包：更新 `docs/work/w3-rootfs.md`、`docs/m1-status.md`、`README.md` 并提交 Git。

### Step 4：恢复 bootstrap 裁剪

- 构建 target `libpam` 后恢复 `libpam-cap`（`patches/libcap2/` 的补丁需要回退/重做）。
- target ncurses 静态库完整后恢复 `bash-static`；按需要恢复 `bash-doc`。
- 评估 `base-passwd` 的 selinux/debconf、`sed` 的 `rmdir` 规避、`libcap2` 的 PAM 关闭。
- 构建 `libcc1-0` 或确认 gcc-13 完整依赖链。

### Step 5：龙芯 openEuler 服务器（M1-vm / M1-baremetal）

SSH 已接入；硬件只读采集已于 2026-12-27 完成，证据在
`reports/work/hardware-loongson-20261227/`。当前 M1-vm 计划：

```bash
# 主机访问（密码从 .secrets/loongson-ssh.pass 或 LOONGSON_SSH_PASS 读取）
scripts/test/loongson-ssh.sh 'uname -a; ls -l /dev/kvm'
# 主机只读采集（已执行；如需重跑）
scripts/test/loongson-scp.sh scripts/test/collect-hardware.sh root@192.0.2.133:/tmp/
scripts/test/loongson-ssh.sh 'sh /tmp/collect-hardware.sh --output /tmp/w3-hw-report'
```

- QEMU 9.1.0 已在 `/home/m1-vm/` 隔离构建完成（未改宿主根系统；日志
  `reports/work/loongson-qemu-9.1-*.log`）；
- 素材 `vmlinux` 与 `w3-initramfs.cpio.gz` 已传到 `/home/m1-vm/artifacts/` 并校验；
  M1-vm 启动用专用 VM 的 TCG 路径已通过（`ACCEL=tcg TIMEOUT=240
  scripts/test/m1-vm-kvm-w3.sh`，日志 `reports/work/m1-vm-tcg-w3.log`）；KVM 因宿主
  5.10 KVM 缺 QEMU 9.1 所需 CPUCFG2 接口失败，后续优化，不阻塞；
- dpkg 验证已通过（TCG）：`data/processed/m1-vm-dpkg-initramfs.cpio.gz`（38 包、5 层）在
  龙芯主机专用 VM 中 `M1_VM_TCG_DPKG_OK`（`reports/work/m1-vm-tcg-dpkg.log`）；
  M1-baremetal：本地 QEMU 通过；16:03 真机 kexec 后主机不可达，用户 16:22 重启恢复但
  `/boot/m1-baremetal-result.txt` 不存在（未通过）；用户 16:31 指示不使用 BMC、只在试验机
  跑 QEMU 测试，M1-baremetal 暂停、不重跑 kexec；试验机 QEMU 9.1 TCG 复测
  `M1_BAREMETAL_QEMU_HOST_OK`（仅 QEMU）；详见 `docs/work/m1-baremetal.md`；
  M2 chrony/apt 依赖构建进行中；apt/完整安装流程验证仍在专用 VM；
- 填写 `docs/work/qa-hardware.md`；按 `tests/m1/matrix.md` 执行；
- 更新 `docs/m1-status.md`、`README.md`、`docs/handoff.md`，提交 Git；
- 只有真机验收通过且证据齐全后，才考虑把 M1 标为完成。
- **x86 构建机仍不改宿主系统**；龙芯试验机已获完全试验授权，但真机试验前仍先备份并保留
  可恢复路径；默认优先专用 VM/chroot/独立 rootfs，不在宿主 `/usr` 混装目标包。
- M1-baremetal 已暂停（kexec 未通过；用户指示不使用 BMC、只在试验机跑 QEMU 测试）；
  恢复前不要重跑 kexec；M2 与试验机 QEMU 验证继续。

---

## 7. 如果会话中断，从哪里开始

### 7.1 前 5 分钟

```bash
cd /data/dsh/ubuntu-loongarch64
git status --short
git log --oneline -10
sed -n '1,120p' docs/handoff.md
tail -20 reports/work/qemu-9.1-build.log
```

### 7.2 判断当前进度

| 检查项 | 命令/路径 | 说明 |
|---|---|---|
| QEMU 9.1 是否构建完 | `tail -30 reports/work/qemu-9.1-build.log`；`ls data/processed/qemu-9.1-install/bin/qemu-system-loongarch64` | 看到 `BUILD_RC=0` 或二进制存在即可 |
| W3 rootfs 是否在 | `ls data/processed/rootfs-w3/usr/bin/dash` | 不存在则重跑 `scripts/bootstrap/assemble-w3-rootfs.sh --with-gcc` |
| qemu-user 是否通过 | `tail -20 reports/work/qemu-chroot-w3.log` | 应看到 `W3_CHROOT_COMPILE_OK` |
| qemu-system 是否通过 | `tail -30 reports/work/qemu-system-w3.log` | 应看到 `W3_INIT_DONE` |
| 当前 Git 未提交内容 | `git status --short` | 先整理提交，再开始新改动 |
| 目标硬件 | 用户通知 / ADR 0005 / `reports/work/hardware-loongson-20261227/` | 龙芯 openEuler 主机已 SSH 接入并只读采集；M1-vm 在 `/home/m1-vm/` 隔离准备 QEMU 9.1 与专用 VM |

### 7.3 如果 QEMU 9.1 构建失败

1. 看 `reports/work/qemu-9.1-build.log` 最后 50 行；
2. 检查 `data/processed/qemu-9.1-src/` 和 `data/processed/qemu-9.1-build/` 是否完整；
3. 如只是编译中断，重跑 `cd data/processed/qemu-9.1-build && ninja -j8`；
4. 如 configure 依赖缺失，先 `apt-get -s install` 检查再安装；
5. 不要删除 `data/raw/qemu/qemu-9.1.0.tar.xz`（代理下载耗时）。

### 7.4 如果 QEMU 9.1 启动仍失败

1. 确认使用本地 9.1：`QEMU=$PWD/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64`；
2. 保存完整串口日志；尝试加 `earlycon=uart8250,mmio,0x1fe001e0`、`ignore_loglevel`；
3. 用 `-d in_asm -D /tmp/qemu-inasm.log` 查看执行位置；
4. 检查 initramfs 是否包含 `/init` 且 `/init` 为静态 loong64 可执行；
5. 如仍无输出，考虑 QEMU 9.1 参数/内核 cmdline 问题；不要把 QEMU 8.2 的失败误判为内核损坏。

### 7.5 事故防护

- 任何写 rootfs 的脚本都必须先检查 `ROOTFS` 路径；
- 不要在未验证 heredoc 的情况下把多行脚本粘到宿主 shell；
- 不要把目标 loong64 包安装到宿主 `/usr`；
- 修改 `/etc` 前先备份（虽然本项目原则上不改宿主 `/etc`）；
- 使用代理下载时先验证：`curl -I -x http://192.0.2.11:7890 https://...`。

---

## 8. 已知决策/限制

- M1 路线：Ubuntu Noble amd64 交叉 bootstrap 为主；Debian loong64 仅验证参考。
- ADR 0002：`linux-loong` + `linux-meta-loong`；`linux-libc-dev` 由主 `linux`；
  Debian 风格 meta 包名；M1 关闭 MODULE_SIG/LOCKDOWN；M1 不启用 Secure Boot；
  M1 不阻塞在 GRUB/systemd-boot 打包。
- ADR 0003：libseccomp 8 补丁系列；systemd 两阶段；chrony 与补丁版 libseccomp；
  apt seccomp 暂缓；W2 首轮允许 `-d` 偏差；glibc 补丁采纳。
- ADR 0004：QEMU 9.1 用于 W3 启动冒烟，本地构建，不覆盖宿主 8.2。
- gcc-13 交叉构建使用 `--without-isl`、`--without-system-zlib` 和目标 sysroot 的
  gmp/mpfr/mpc；`-d` 跳过 Build-Depends；gcc-14 未构建。
- binutils 使用 bootstrap 裁剪（无 jansson、bundled zlib、无 zstd）。
- W3 的 `libgcc_s`/`libstdc++` 等来自 cross runtime，属于 bootstrap 输入。
- 不可把 Debian 二进制混入最终 Ubuntu 仓库；所有偏差需在 M2/M3 消除并记录。

---

## 9. Git 状态与提交规范

- 目标状态：M1 活跃（active）；硬件未到位；**不要将 goal 标为 complete**。
- 每个阶段更新 `README.md`、`docs/m1-status.md`、`docs/handoff.md`、`docs/team/backlog.md`，
  并提交 Git；用户明确要求实时更新 README 和交接文档。
- 提交前检查 `git status --short`，不要把 `data/raw/`、`data/processed/` 下的大文件加入 Git。
- 当前工作树可能有未提交内容；先 `git status` 查看，再整理提交。
- 最近关键提交（以 `git log --oneline -10` 为准）：
  - `3ee45c5` Record W3 progress in M1 status
  - `f141c4a` Document M1 progress and handoff; record W3 bootstrap packages
  - `ea1e010` Record T11: linux-loong and linux-meta-loong deb builds
  - `91f913d` Verify built native loong64 gcc-13 under qemu-user
  - `1c68078` Complete W2: binutils, glibc stages, target libs, gcc-13; record T7/T9

---

## 10. 待用户事项

1. **龙芯 openEuler 服务器接入（已完成）**：2026-12-27 已提供 SSH 并在 README 记录密码
   （用户明确授权）；已只读采集硬件，QEMU 9.1 在 `/home/m1-vm/` 隔离准备，不改宿主根系统。
2. 是否允许后续裸机安装（会覆盖/影响 openEuler 时需要备份、备用盘和控制台方案）。
3. 如代理地址变化，请提供新的 HTTP 代理；当前使用 `http://192.0.2.11:7890`。
4. 是否需要在 M1 阶段启用 Secure Boot：当前按 ADR 0002 不做。
5. 后续安装器/ISO（M4）方案确认。
