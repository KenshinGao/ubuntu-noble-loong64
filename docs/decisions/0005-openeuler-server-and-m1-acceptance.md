# ADR 0005：龙芯 openEuler 服务器的接入方式与 M1 验收环境

- 状态：**用户已确认 SSH 接入并授权 M1-vm（2026-12-27）；方案执行中；后续已授予试验机完全试验授权，M1-baremetal kexec 未通过并按用户指示暂停（禁用 BMC，仅试验机 QEMU 测试）**
- 相关：`docs/handoff.md`、`docs/m1-status.md`、`docs/work/w3-rootfs.md`、
  `docs/decisions/0004-qemu-9.1-test-harness.md`
- 触发：用户明确告知：
  1. 当前 DSH 的 x86 电脑是**编译/项目工作机**，不要把它当试验机，不要修改它的系统；
  2. 龙芯服务器现在安装的是 **openEuler**；
  3. 计划在 openEuler 上安装虚拟化，然后把本项目生成的 ISO 放到虚拟化上安装；
     或者用户提供 openEuler 的 SSH 账号密码，让我直接 SSH 进去操作；
  4. 要求把考虑结果写入 Markdown，并对用户可见。

> **2026-12-27 更新**：用户已提供 SSH 连接（`192.0.2.133:9999`，`root`），并明确
> 要求“先在龙芯 openEuler 主机只读采集硬件与虚拟化信息，然后在专用 VM 中做 M1-vm
> 验证，不要直接改真机/宿主根系统”。密码按用户明确指示记录在 `README.md`
> （本文不重复）；**凭据不得进入日志、提交信息或其它文档**。只读采集已完成，证据在
> `reports/work/hardware-loongson-20261227/`。主机未安装 QEMU/libvirt/edk2 且 dnf 源在
> `bak/`；QEMU 9.1 在"/home/m1-vm/"隔离目录准备，未修改宿主根系统。
>
> **2026-12-27 执行结果**：QEMU 9.1.0 已在 `/home/m1-vm/` 隔离构建；M1-vm 以 TCG 通过
> 内核/initramfs 启动（`reports/work/m1-vm-tcg-w3.log`）与 dpkg 38 基础包分层安装
> （`reports/work/m1-vm-tcg-dpkg.log`，5 层 rc=0、每层 audit clean、`M1_VM_TCG_DPKG_OK`）。
> KVM 尝试失败：宿主 5.10.0-60.116.0.143.oe2203.loongarch64 的 LoongArch KVM 缺 QEMU 9.1
> 所需 CPUCFG2 device-attribute 接口（`KVM_HAS_DEVICE_ATTR` ENXIO），la464/la132/max 均
> `Failed to put registers after init`；按本文 1.4 的 KVM/TCG 路径用 TCG 完成 M1-vm，
> KVM 作为后续优化，不修改宿主内核。（后续：M1-baremetal 已获授权并试验，见下。）
>
> **2026-12-27 后续授权与 M1-baremetal 试验**：用户进一步授予龙芯试验机完全试验授权
> （明确可破坏）并提供 3.5T NTFS 备份盘 `/home/bak-usbT/ubuntu-test-bak`（读写挂载已改用
> 解包 `ntfs-3g`）；整机备份 2.8 GiB 已完成（`host-backup-20261227-155606`，含
> `SHA256SUMS`；本地摘要 `reports/work/loongson-host-backup-20261227.log`）。新建
> M1-baremetal initramfs 并在本地 QEMU TCG 通过；真机 kexec（16:03）后主机 SSH/ping 不可达；
> 用户 16:22 现场重启恢复 openEuler，但 `/boot/m1-baremetal-result.txt` 不存在，kexec 未通过。
> 用户 16:31 指示：没有多余网线给 BMC，**不要使用 BMC**，改在试验机跑 QEMU 测试；本地 BMC
> 凭据/工具/日志已删除，M1-baremetal 暂停、不重跑 kexec。这里的新授权解除先前“试验机宿主
> 只读/裸机另行批准”的限制；x86 构建机约束不变。详见 `docs/work/m1-baremetal.md`。

---

## 1. 结论（建议）

### 1.1 DSH x86 机器定位：只做构建，不做试验机

从现在起，`/data/dsh/ubuntu-loongarch64` 所在的 x86 机器只用于：

- 交叉编译、源码包构建、打包、生成 rootfs/initramfs/ISO 等**工作区内的构建工作**；
- 运行工作区内的构建脚本和必要的本地 QEMU **冒烟**（仅作为构建验证，不作为最终验收）；
- 读写本仓库目录。

**不再做**：

- 不再用 `apt`/`dnf` 安装、升级、删除宿主系统包（除非用户明确要求并再次确认）；
- 不再修改宿主 `/etc`、内核、引导、systemd 配置、磁盘分区或网络配置；
- 不再把目标 loong64 包安装到宿主 `/usr`；
- 不再把宿主系统当作目标系统安装测试机或真机验收环境。

> 说明：此前已经安装过若干宿主构建工具、QEMU 8.2/QEMU 9.1 本地构建，以及发生过一次
> `/etc` 和 dpkg 数据库误写事故（已恢复）。这些历史变更记录在 `docs/handoff.md`。
> 后续不再新增宿主系统级修改；如用户要求回滚，需单独确认。

### 1.2 龙芯 openEuler 服务器：推荐“SSH + 专用 VM”，不直接改宿主

推荐路径：

1. 用户通过安全渠道提供 openEuler 的 SSH 访问（临时账号/密钥/密码，**不写入仓库文档**）；
2. 我先只读采集 openEuler 主机信息（CPU、内存、磁盘、内核、虚拟化能力、网络、openEuler 版本）；
3. 在用户授权下，在 openEuler 上安装/启用虚拟化栈（KVM/QEMU/libvirt/virt-install 等）；
4. 创建**专用虚拟机**（独立磁盘镜像/快照，不动 openEuler 根分区），在 VM 中运行本项目产物；
5. VM 冒烟通过后，再讨论是否做裸机安装验收；裸机安装必须单独批准，并准备备份/备用盘/控制台。

理由：

- openEuler 是用户现有系统，直接 SSH 改宿主风险高（误删、误改引导、网络中断、无法回退）；
- 专用 VM 可快照、可回滚，适合反复测试我们的内核/rootfs/ISO；
- VM 能验证 LoongArch 目标代码在真实龙芯 CPU 上的运行（KVM 或 TCG），
  比在 x86 上 QEMU 更接近真机；
- 但 **VM 结果不等于裸机验收**：M1 仍需要明确区分“VM 冒烟”和“物理机验收”。

### 1.3 当前没有“可安装 ISO”

必须明确：目前项目**还没有生成可安装的 Ubuntu Noble loong64 ISO**。

- 当前已有的是 W3 最小 rootfs、initramfs、交叉构建的内核和 QEMU 9.1 启动验证；
- 安装器链（Subiquity/Curtin 等）和 M4 ISO 尚未完成；
- 因此 M1 阶段不能承诺“给一个 ISO 就能安装”；M1 的 VM 验证应先用
  **内核 + initramfs** 或 **rootfs 磁盘镜像** 启动；
- 真正可安装的 ISO 属于 M4 交付物，需要先完成安装器、GRUB/systemd-boot、软件包仓库和镜像构建链。

> 如果用户现在就需要在 openEuler 虚拟化中“安装”，可以先提供一个**可启动的测试镜像**
> （内核 + initramfs/rootfs），但这不是安装器 ISO。等 M4 完成后再提供正式 ISO。

### 1.4 M1 验收分级

| 级别 | 环境 | 目的 | 当前状态 |
|---|---|---|---|
| M1-build | x86 构建机 | 交叉构建、打包、QEMU 9.1 启动冒烟 | 已通过 W3 rootfs + initramfs 启动 |
| M1-vm | 龙芯 openEuler 上的 KVM/TCG 虚拟机 | 真实龙芯 CPU 上启动内核/rootfs、原生编译、dpkg 测试 | **已完成（TCG，2026-12-27）**：启动 + dpkg 38 包通过；KVM 后续优化 |
| M1-baremetal | 龙芯物理机（用户已授予完全试验授权 + 备份盘） | 物理机启动与硬件采集、M1 真机验收 | 本地 QEMU 机制验证通过；真机 kexec 16:03 未通过（16:22 重启恢复但无结果文件）；用户指示禁用 BMC、仅在试验机 QEMU 测试，M1-baremetal 暂停（`docs/work/m1-baremetal.md`） |

**M1-vm 通过不能替代 M1-baremetal；M1-baremetal 是最终验收。**

---

## 2. 需要用户确认/提供的信息

请用户通过安全渠道提供（不要发到 Git 仓库或文档中）：

1. openEuler 服务器：
   - 发行版版本（`cat /etc/openEuler-release` 或 `/etc/os-release`）；
   - 架构（应为 loongarch64）；
   - 主机名、IP、SSH 端口、登录用户；
   - 登录方式：临时密码 / SSH 公钥 / 是否允许 `sudo` 或 root；
   - 是否可随时禁用该账号。
2. 虚拟化：
   - 是否已安装 KVM/QEMU/libvirt；`/dev/kvm` 是否存在；
   - CPU 是否支持虚拟化（`lscpu` 的 Virtualization 字段、`systemd-detect-virt`）；
   - 可用内存、可用磁盘空间、是否允许创建 VM 磁盘镜像；
   - 是否有图形/串口控制台，是否允许重启或快照；
   - 安装虚拟化软件是否允许使用 `dnf`，是否允许安装 `qemu-system-loongarch64`、
     `libvirt`、`virt-install` 等。
3. 验收方式：
   - 先做 M1-vm（推荐），还是直接 M1-baremetal？
   - 如果做裸机安装：是否允许覆盖 openEuler？是否需要保留 openEuler？是否有备用盘/分区？
   - 是否需要保留现有数据，是否有备份/快照方案；
   - 是否有 IPMI/串口/显示器键盘等带外/本地控制手段。
4. ISO：
   - 确认 M1 阶段先用 kernel + initramfs/rootfs 测试镜像，不等待正式 ISO；
   - 正式 ISO 按 M4 计划推进。

---

## 3. 获得 SSH 后，我在 openEuler 上的执行顺序

### 3.1 第一步：只读采集（不改系统）

```bash
cat /etc/os-release
uname -a
lscpu
free -h
lsblk -f
df -hT
ip -br addr
systemd-detect-virt || true
ls -l /dev/kvm 2>/dev/null || true
grep -E 'vmx|svm|virt' /proc/cpuinfo | head
rpm -qa | grep -Ei 'qemu|libvirt|edk2|ovmf|kernel' | head -50
```

输出保存到 openEuler 上的临时目录（例如 `/tmp/dsh-m1-hw/`），再复制到本仓库
`reports/work/hardware-*`。不修改宿主配置。

### 3.2 第二步：安装虚拟化（需用户授权）

具体包名以 openEuler 版本为准，候选包括：

- `qemu-system-loongarch64` / `qemu-system-loongarch`（按 openEuler 包名确认）；
- `libvirt`、`libvirt-daemon`、`virt-install`、`qemu-img`；
- 如需要 UEFI：确认 openEuler 的 LoongArch 固件包（EDK2/OVMF 等）。

要求：

- 安装前记录 `dnf list installed` 快照；
- 不使用会升级/替换内核或关键系统包的操作；
- 如安装会触发重启，必须先得到用户同意；
- 安装日志保存到 `reports/work/openeuler-*`。

### 3.3 第三步：创建专用 VM

- 磁盘镜像放在 openEuler 的数据盘/专用目录，不写根分区；
- 先做快照/备份；
- 网络使用用户态/NAT 或桥接（按用户要求），不修改宿主网络配置；
- 先用最小配置（例如 2 vCPU、2G 内存、20G 磁盘）；
- 用本项目内核 + initramfs/rootfs 做 M1-vm 冒烟；
- 验证：串口出现 `W3_INIT_START`、`W3_SHELL_OK`、`W3_INIT_DONE`，目标 gcc 编译 hello，
  dpkg 安装测试通过。

### 3.4 第四步：M1-vm 通过后再讨论裸机

- 只有 M1-vm 通过且用户明确批准后，才考虑裸机安装；
- 裸机安装前必须有备份/备用盘/恢复手段；
- 裸机验收按 `tests/m1/matrix.md` 执行，并填写 `docs/work/qa-hardware.md`。

---

## 4. 安全与凭据规则

- **不要**把 SSH 密码、私钥、token 写入 Git 仓库、`README.md`、`handoff.md` 或任何日志；
- 凭据只通过会话/安全渠道传递；建议使用临时账号，验收完成后禁用；
- SSH 登录后先执行只读命令，确认主机身份和 openEuler 版本；
- 任何 `dnf install`/`remove`、分区、网络、内核、引导、重启操作都要先获得用户确认；
- 不在 openEuler 上安装目标 loong64 包到宿主 `/usr`；目标测试放 VM/chroot/独立 rootfs。

---

## 5. 对当前文档/状态的更新要求

- `README.md` 和 `docs/handoff.md` 顶部增加“DSH x86 只做构建，不做试验机”的约束；
- 记录当前 openEuler 服务器信息为“待用户提供/待采集”；
- 将 M1 验收拆成 M1-build / M1-vm / M1-baremetal；
- 后续每完成一次 openEuler 操作，更新 `docs/work/openeuler-host.md`（或本 ADR 的续页）
  并提交 Git。

---

## 6. 当前建议给用户的一句话

**推荐先给临时 SSH 访问，并允许我在 openEuler 上安装 KVM/QEMU/libvirt；我在专用 VM 中
用当前的内核 + initramfs/rootfs 做 M1-vm 验证，不动 openEuler 宿主根系统；正式可安装 ISO
等 M4 安装器链完成后再提供。** 如果用户坚持直接裸机安装，需要先确认备份/备用盘/控制台方案。
