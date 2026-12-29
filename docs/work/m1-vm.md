# M1-vm：龙芯 openEuler 主机专用 VM 验收记录

> 更新时间：2026-12-27（Asia/Shanghai）
> 负责人：`lead`；QEMU 构建：`vm-eng`；dpkg 测试镜像：`qa-dpkg`
> 状态：**QEMU 9.1 已在龙芯主机 `/home/m1-vm/` 隔离构建完成；M1-vm 内核/initramfs 启动与
> dpkg 分层安装（38/38 包、5 层 rc=0、`dpkg --audit` clean）均已在专用 VM 中通过
> （TCG；KVM 因宿主 5.10 KVM 缺 CPUCFG2 device-attribute 接口失败）；M1-baremetal 未进行**
> 相关：[ADR 0005](../decisions/0005-openeuler-server-and-m1-acceptance.md)、
> [handoff](../handoff.md)、[qa-hardware.md](qa-hardware.md)、[w3-rootfs.md](w3-rootfs.md)

## 1. 目标与边界

在龙芯 openEuler 主机上，用**专用 VM**（独立 QEMU 进程/内存/虚拟磁盘或 initramfs）
验证本项目产出的 loong64 内核与 rootfs：

1. M1-vm 启动：Linux 6.8 loong64 内核 + W3 initramfs（或 rootfs 磁盘镜像）在龙芯 CPU 上
   通过 KVM 启动，串口出现 `W3_INIT_START`、`W3_SHELL_OK`、`W3_INIT_DONE`；
2. M1-vm dpkg：在专用 VM 的独立 rootfs 中用目标 `dpkg` 安装 W3/W2 `.deb`，记录依赖/
   maintainer script 结果；
3. 不影响 openEuler 宿主根系统：不 dnf/rpm 安装到宿主、不改 `/etc`/`/usr`/`/boot`、
   不修改网络/磁盘/LVM；所有构建与 VM 产物放在宿主 `/home/m1-vm/`。

这仍然是 **VM 验证**，不等于 M1-baremetal 真机验收。

## 2. 主机信息（只读采集，2026-12-27）

证据目录：`reports/work/hardware-loongson-20261227/`（`hardware-report.md`、`summary.txt`、
`raw/`，162 个原始快照）。

- 主机：`localhost.localdomain`，openEuler 22.03 LTS，内核
  `5.10.0-60.116.0.143.oe2203.loongarch64`，架构 `loongarch64`。
- CPU：Loongson-3C5000（Loongson-64bit），16 核，1 插槽 × 16 核 × 1 线程，2200 MHz，
  特性 `cpucfg lam ual fpu lsx lasx lvz`。
- 内存/磁盘：约 63.5 GiB 内存、31 GiB swap；`sda` 894.3 GiB SATA + LVM，
  `/` 70G、`/home` 790.8G、swap 31.8G。
- 固件/启动：UEFI（`Loongson UEFI V4.1.0-stable202405`，2024-06-03），主板
  `Loongson-LS2C50C2`，整机 `LOONGSON / Dabieshan 0001`；`systemd-detect-virt=none`（物理机）。
- 虚拟化：`/dev/kvm` 存在（root 可读写），`kvm` 模块已加载；**未安装** QEMU/libvirt/edk2，
  `virt-host-validate` 不存在；`/etc/yum.repos.d/` 只有 `bak/`（dnf 源被停用）。
- SSH：`192.0.2.133:9999`，用户 `root`；密码按用户明确指示记录在 README；
  辅助脚本 `scripts/test/loongson-ssh.sh` / `scripts/test/loongson-scp.sh`。

## 3. QEMU 9.1 隔离准备（已完成）

原因：openEuler 22.03 仓库只有 QEMU 6.2，24.03 为 QEMU 8.2；本项目在 x86 上已验证
QEMU 8.2 direct boot 不可用、QEMU 9.1 可用（ADR 0004）。因此用源码构建 QEMU 9.1：

- 源码：`data/raw/qemu/qemu-9.1.0.tar.xz`
  SHA256 `816b7022a8ba7c2ac30e2e0cf973e826f6bcc8505339603212c5ede8e94d7834`；
  已传到龙芯主机 `/home/m1-vm/qemu-9.1.0.tar.xz`。
- 依赖：从 openEuler 22.03 仓库下载 `glib2-devel`/`pixman-devel` RPM，用
  `rpm2cpio|cpio` 解包到 `/home/m1-vm/qemu-deps`（不 dnf install 到宿主）；ninja 源码构建
  到 `/home/m1-vm/ninja`；meson 放在 `/home/m1-vm/venv`。
- 计划安装前缀：`/home/m1-vm/qemu-9.1-install/`；构建目录 `/home/m1-vm/qemu-9.1-build/`；
  日志在宿主 `/home/m1-vm/logs/`，关键日志回传本仓库
  `reports/work/loongson-qemu-9.1-*.log`。
- 构建结果（2026-12-27）：`/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64`，
  `--version` = `QEMU emulator version 9.1.0`；configure/build/install 均 exit 0；
  `-accel help` 含 `kvm`、`tcg`；`-machine help` 含 `virt`；`configure.log` 显示
  `KVM support: YES`、glib 2.68.1、pixman 0.40.0。二进制 SHA256
  `6a6217f8a370aa62033d5b3fe914f2d79a83788658f1e6171d6118e5fd0da7dc`。
- 首次构建在 `tests/bench/*` 链接阶段失败：当时 `qemu-deps` 中 glib 的 `.so.0` 符号链接悬空，
  链接器选用了静态 `libglib-2.0.a`（缺 sysprof 符号）；补齐匹配的运行库 RPM、重建 `.so.0`
  符号链接并重新 configure 后，`ninja -j8` 2329/2329 成功。失败日志保留为
  `/home/m1-vm/logs/build-attempt1-failed.log`（由 vm-eng 归档）。
- 构建/验证日志回传本仓库 `reports/work/loongson-qemu-9.1-*.log`（vm-eng 收尾中）。
  宿主根系统未被修改；未用 dnf/rpm 安装到宿主。

## 4. M1-vm 启动素材

已传输到龙芯主机 `/home/m1-vm/artifacts/` 并校验：

| 文件 | 本地源 | SHA256 |
|---|---|---|
| `vmlinux` | `data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux` | `60232e5fea9c0bfc770d0cdbe78a5ea4f82592a9bf467dc5649e1c6d5a2290ee` |
| `w3-initramfs.cpio.gz` | `data/processed/w3-initramfs.cpio.gz` | `54fee75d33846bb8b542ccade44a168137507b17b9a6d56b63fc6a31843774ed` |

本地校验记录：`reports/work/m1-vm-artifacts.sha256`。

## 5. 启动方式与证据

脚本：`scripts/test/m1-vm-kvm-w3.sh`（通过 SSH 在龙芯主机上启动 QEMU，不改宿主根系统）。

```bash
scripts/test/m1-vm-kvm-w3.sh
# 默认：-machine virt -accel kvm -cpu la464 -m 2G -smp 1
#       -kernel /home/m1-vm/artifacts/vmlinux
#       -initrd /home/m1-vm/artifacts/w3-initramfs.cpio.gz
#       -append "console=ttyS0 rdinit=/init panic=-1" -nographic -no-reboot
```

- 脚本在检测到 `W3_INIT_DONE` 后终止 QEMU（无固件 direct boot 无 ACPI poweroff）。
- **KVM 结果（失败，2026-12-27）**：使用 `-accel kvm` 与 `-cpu la464`/`la132`/`max` 均退出
  `rc=1`，stderr 为 `Failed to put registers after init: No such device or address`；
  `-cpu host` 报 `unable to find CPU model 'host'`（QEMU 9.1 LoongArch 未提供 host 模型）。
  vm-eng 用 QEMU trace 定位到：`kvm_check_cpucfg2()` 的
  `KVM_HAS_DEVICE_ATTR(KVM_LOONGARCH_VCPU_CPUCFG, attr=2)` 返回 `ENXIO`，即宿主
  `5.10.0-60.116.0.143.oe2203.loongarch64` 的 LoongArch KVM 不支持 QEMU 9.1 需要的
  CPUCFG2 device-attribute 接口。日志：`reports/work/m1-vm-kvm-w3.log`、
  `reports/work/m1-vm-kvm-w3-{la132,max,host}.log`。未修改宿主。
- **TCG 结果（成功，2026-12-27）**：`-accel tcg` 启动同一 `vmlinux` + W3 initramfs，串口出现
  `W3_INIT_START`、`W3_SHELL_OK`、`W3_INIT_DONE`，`qemu_terminated_after_marker=yes`；
  `W3_INIT_START_FOUND=yes`、`W3_SHELL_OK_FOUND=yes`、`W3_INIT_DONE_FOUND=yes`、
  `M1_VM_TCG_W3_OK`。宿主内核 `5.10.0-60.116.0.143.oe2203.loongarch64`，guest 内核
  `Linux version 6.8.12`，QEMU 9.1.0（sha256 同上）。日志：
  `reports/work/m1-vm-tcg-w3.log`；远端 `/home/m1-vm/logs/m1-vm-tcg-w3.log`。
- 运行命令（TCG）：
  ```bash
  ACCEL=tcg TIMEOUT=240 LOG=$PWD/reports/work/m1-vm-tcg-w3.log \
    scripts/test/m1-vm-kvm-w3.sh
  ```
- **结论**：按 ADR 0005，M1-vm 启动采用 KVM/TCG 二选一，TCG 路径已通过；KVM 加速作为后续
  优化项（需宿主 KVM 与 QEMU 版本匹配，或改用支持该 KVM ABI 的 QEMU/内核组合），不阻塞
  M1-vm。该结果仍是 VM 验证，不是 M1-baremetal。

## 6. M1-vm dpkg 验证（已通过，2026-12-27）

- 测试介质：`data/processed/m1-vm-dpkg-initramfs.cpio.gz`（约 41 MiB，
  SHA256 `0ca1b1204d4c3dfe711807c9b04bebbf606c4c5eb47a87f90315f1378a5dfc66`），
  由 `rootfs-w3-boot` 的副本 + `/m1-debs/`（38 个 .deb）+ 测试脚本 + 静态 `/init` 组成；
  未修改原 `rootfs-w3-boot` 目录。
- 分层清单：`manifests/w3-dpkg-install-manifest.csv`（38 行；层 1=1 包 libc6，层 2=18 包
  基础库+mawk/tar/debianutils，层 3=5 包 dpkg/base-passwd/base-files/ncurses，层 4=3 包
  dash/bash/coreutils，层 5=11 包 grep/gzip/sed/diffutils/findutils/hostname/xz-utils/
  bzip2/libcap2-bin/acl/attr）；不含 -dev/-doc/-dbg 包。
- 方案与验收标准：`docs/work/w3-dpkg-install-plan.md`（qa-dpkg 产出；含分层依赖审计、
  20/20 关键检查、告警/偏差和后续项）。
- 测试脚本：`scripts/test/m1-vm-dpkg-test.sh`（`dpkg --force-confdef --force-confold -i
  ... </dev/null`，保留预置 rootfs 配置；不使用 `--force-depends`/`--force-architecture`；
  layers.tsv 用独立 fd 读取；`PAGER=cat`、`dpkg --no-pager -l`；逐层记录 rc 与
  `dpkg --audit`）。构建脚本 `scripts/test/build-m1-vm-dpkg-initramfs.sh`，静态 init
  `scripts/test/m1-vm-dpkg-init.c`。
- 本地 x86 QEMU 9.1 TCG 冒烟（仅构建验证）：`reports/work/m1-vm-dpkg-local-smoke.log`，
  5 层全部 rc=0、38/38 安装、`M1_DPKG_FAILURES=0`、`M1_DPKG_OK`。
- 龙芯主机专用 VM（TCG）正式运行：
  ```bash
  ACCEL=tcg TIMEOUT=300 LOG=$PWD/reports/work/m1-vm-tcg-dpkg.log \
    scripts/test/m1-vm-kvm-dpkg.sh
  ```
  initramfs 已传到 `/home/m1-vm/artifacts/m1-vm-dpkg-initramfs.cpio.gz` 并校验 SHA256。
  结果：5 层全部 `M1_DPKG_LAYER_OK`（rc=0），每层 `M1_DPKG_AUDIT_CLEAN`；
  `M1_DPKG_EXPECTED_PACKAGES=38`、`M1_DPKG_FINAL_INSTALLED_COUNT=38`、
  `M1_DPKG_FINAL_AUDIT_CLEAN`、`M1_DPKG_FAILURES=0`、`M1_DPKG_OK`；
  init 脚本退出 0；`M1_VM_TCG_DPKG_OK`。日志：`reports/work/m1-vm-tcg-dpkg.log`。
- 非致命警告（已记录，不影响 rc=0/audit）：libc6 postinst 中 `which: not found`（当时
  debianutils alternatives 尚未建立）；dpkg/base-files postinst 中
  `deb-systemd-helper: not found`（rootfs 无 systemd/init-system-helpers）。说明 bootstrap
  rootfs 仍不完整，后续需要补齐或确认这些 postinst 分支。
- 已知偏差（影响 dpkg 依赖验证的解读）：
  - W3 包由 `dpkg-deb -x` 解包组装的 rootfs，dpkg 数据库初始为空；
  - W2 构建的 `libc6` 控制字段 `Depends: ${shlibs:Depends}, ${libgcc:Depends}` 中
    `libgcc:Depends` 为空（目标 `libgcc-s1` 未构建）；rootfs 中 `libgcc_s`/`libstdc++` 等来自
    cross runtime 输入，不是 dpkg 管理的目标包；
  - 目标 `libgcc-s1`/`libstdc++6` 尚未构建，属于 M2/M3 技术债；
  - 选择 `--force-confold` 保留预置 `/etc/ld.so.conf` 等配置，意味着未按包维护者版本覆盖
    conffile，需在 M2/M3 的干净安装流程中复核；
  - **apt 尚未构建/测试**；本测试只覆盖 dpkg 基础运行时包安装。

## 7. 验收记录（待填）

| 检查项 | 结果 | 证据 |
|---|---|---|
| QEMU 9.1 构建 | 完成 | `reports/work/loongson-qemu-9.1-*.log`（vm-eng 收尾） |
| KVM 初始化 | 失败：宿主 5.10 KVM 缺 QEMU 9.1 所需 CPUCFG2 device-attribute 接口 | `reports/work/m1-vm-kvm-w3*.log` |
| M1-vm 内核/initramfs 启动（TCG） | **通过（2026-12-27）** | `reports/work/m1-vm-tcg-w3.log` |
| M1-vm dpkg 分层安装（TCG，38 包） | **通过（2026-12-27）**：5 层 rc=0、38/38、audit clean | `reports/work/m1-vm-tcg-dpkg.log`、`reports/work/m1-vm-dpkg-local-smoke.log` |
| apt 安装测试 | 未测试（apt 尚未构建） | — |
| M1-baremetal 真机验收 | 未进行（需用户批准） | — |
