# T63：最终发布命名/品牌审计与正式打包 profile

- 日期：2026-12-27（Asia/Shanghai）
- 执行：`m4-live`（T63）
- 范围：审计当前 T60/T61/B2/M4 路径中的**用户可见内部字符串**，建立并实现正式发布 profile（ISO/rootfs/installer 模板与校验脚本）；按用户指示，**最终用户可见工件不得出现 M1–M4 / Txx 任务号**，内部报告、脚本、构建日志与提交信息可保留任务号。**不改** T60/T61/B2/M4a/T57/T59/T62 原工件，不覆盖既有 ISO/ESP/rootfs，不 SSH/主机操作，不安装宿主包，不写共享 sysroot/shlibs，不 git commit/改 README/docs/handoff。lead 负责文档与最终主机 QEMU。
- 状态：**审计完成；release profile 已实现并验证**（`scripts/release/`，新目录 `data/processed/release/ubuntu-24.04-live-server-loong64/`），sanitized release rootfs 准备通过，initramfs/ISO/ESP **仅完成 dry-run/字符串校验，未重建最终 ISO**；T61/B2/T60/T62 原件保持不变。**仍是内部 release-profile/candidate，不是正式 Ubuntu 发布**；剩余安装器/APT 源/UEFI 复测见 §5。

## 0. 摘要

| 项目 | 结果 |
|---|---|
| 用户可见内部字符串审计 | 完成；T60/T61/B2 的 hostname、hosts、GRUB 菜单、ISO/FAT label、smoke service、marker、构建 env、target init/菜单等均已列入 §1 映射表 |
| 正式 release 命名 | `ubuntu-24.04-live-server-loong64.iso`（point release 通过 `UBUNTU_VERSION=24.04.1` 得到 `ubuntu-24.04.1-live-server-loong64.iso`） |
| ISO volume label | `Ubuntu 24.04 LTS loong64`（24 字符，≤32；xorriso 已验证可写入并读回；point release 为 `Ubuntu 24.04.1 LTS loong64`） |
| ESP/FAT labels | `UBUNTU` / `UBUNTU_EFI`（≤11 大写字母/数字/下划线） |
| GRUB live 菜单 | `Try or Install Ubuntu Server`（无 T61/milestone/marker） |
| GRUB installed target 菜单 | `Ubuntu Server`（`root=PARTUUID=... ro`，systemd `/sbin/init`；无 `m4-target-init`/M4 marker） |
| default hostname | `ubuntu-server`（`/etc/hosts` `127.0.1.1 ubuntu-server`） |
| `/etc/os-release` | 标准 Ubuntu 24.04 LTS（Noble Numbat）字段，与 T60 stock 文件字节一致；模板支持 point release |
| `/etc/issue` / `issue.net` | 标准 `Ubuntu 24.04 LTS`；与 T60 stock 文件一致（含 issue 尾部空行） |
| 内部校验服务/清单 | release rootfs 中**移除**：T60 smoke service/script/wants、expected/manifest TSV/CSV、`/m2-apt-verify.sh`、`w3-bootstrap-inputs`、`m2-systemd-dpkg.conf`；B2 `/m4`、`/sbin/m4-*`、`/etc/m4-*` 也移除（如存在） |
| machine-id | release rootfs 中清空（不固定为 T60 的 `b7a4f2d1...`） |
| APT metadata（T62） | `data/processed/ubuntu-noble-loong64-apt-repo/repo/dists/noble/{Release,InRelease}` 校验通过：`Origin: Ubuntu`、`Suite: noble`、`Codename: noble`、`Architectures: loong64`、`Label: Ubuntu 24.04 LTS loong64`、无内部 token；旧 `m3-signed-repo`（M3 Local）被校验器正确拒绝，仅历史，不作 release 输入 |
| release rootfs 校验 | `RELEASE_ROOTFS_PREPARE_OK`；branding/token/filename/hostname/os-release/machine-id 全 clean；140 dpkg 包保持；新 staging rootfs 与 T60 相比仅 hostname/hosts/machine-id 及上述移除项 |
| ISO/ESP/initrd | **未构建**（dry-run 通过；`RELEASE_DRY_RUN_OK`、`RELEASE_INITRAMFS_DRY_RUN_OK`）；`build-release-iso.sh --build` 与 `build-release-initramfs.sh` 为最终命令 |
| 原件保护 | T60 initramfs `ad452161…`、T60 rootfs status `dfe105fa…`、T61 `grub-iso.iso a27904fd…`/`grub-esp.img 79ce0cac…`、B2 `m4-live.iso 43419b50…`/`BOOTLOONGARCH64.EFI e25f1caf…`、T62 Release `f7ad8f80…` 均未变 |

## 1. 用户可见内部字符串审计（必须移除/重命名 vs 仅内部保留）

### 1.1 T60 full-systemd rootfs（历史原工件保留；release rootfs 从副本清理）

| 位置/引用 | 当前用户可见内容 | 最终 release 处理 | 证据 |
|---|---|---|---|
| `data/processed/rootfs-m2-systemd-full-t60/etc/hostname` | `loong64-m2-systemd-full-t60` | 重命名为 `ubuntu-server`（release 副本） | `release rootfs prepare` 日志；本报告 §3 |
| `.../rootfs-m2-systemd-full-t60/etc/hosts` | `127.0.1.1 loong64-bootstrap` | 重写 `127.0.1.1 ubuntu-server` | 同上 |
| `.../etc/systemd/system/m2-systemd-uefi-t60-smoke.service` + `multi-user.target.wants/...` | 里程碑 smoke 服务/名称 | 从 release rootfs/initrd 删除；仅在 CI/构建日志/历史 T60 工件中保留 | T60 rootfs 列表、本报告 §3 prepare 删除日志 |
| `.../usr/local/sbin/m2-systemd-uefi-t60-smoke.sh` | smoke 标记脚本（`M2_SYSTEMD_*`、`M2_SYSTEMD_UEFI_T60_QEMU_DONE`） | 从 release rootfs/initrd 删除；不再进 release 镜像 | 同上；T61 boot 日志只作历史证据 |
| `.../etc/m2-systemd-uefi-t60-expected.tsv`、`etc/m2-systemd-dpkg-install-manifest.csv` | 内部包清单/预期表（task/analysis 数据） | 从 release rootfs 删除 | prepare 删除日志 |
| `.../etc/m2-apt-expected.tsv`、`etc/m2-apt-install-manifest.csv`、`etc/w3-bootstrap-inputs.txt` | 内部 bootstrap/APT 清单 | 从 release rootfs 删除 | prepare 删除日志 |
| `.../m2-apt-verify.sh` | 根目录内部验证脚本 | 从 release rootfs 删除 | prepare 删除日志 |
| `.../usr/lib/tmpfiles.d/m2-systemd-dpkg.conf` | 内部 tmpfiles 配置 | 从 release rootfs 删除 | prepare 删除日志 |
| `.../etc/machine-id` | 固定 `b7a4f2d1c3e59087654321abcdef1234` | release 副本清空（`0` 字节，`0444`）；T60 原件保留 | prepare 日志；T60 未改 |
| `.../etc/os-release`（→ `../usr/lib/os-release`） | 已经是标准 Ubuntu 24.04 LTS 字段 | 保留/按模板渲染；release 与 T60 stock 字节一致 | diff 验证；stock 不变 |
| `.../etc/issue`、`etc/issue.net` | `Ubuntu 24.04 LTS \n \l` / `Ubuntu 24.04 LTS` | 保留/按模板渲染；release 与 T60 stock 一致（issue 尾部空行也保留） | diff 验证 |
| T60 140 个 dpkg 包/`var/lib/dpkg/status` | `dfe105fa…` | release 副本仍为 140 包；dpkg 数据库不动 | prepare 输出 `release_dpkg_packages=140` |

### 1.2 T61 UEFI artifacts（历史保留；不直接作最终工件）

| 位置/引用 | 当前内部/用户可见字符串 | 最终 release 处理 |
|---|---|---|
| `scripts/test/m2-systemd-uefi-t61-build.sh:75`；`data/processed/m2-systemd-uefi-t61/boot/grub/grub.cfg` | `menuentry 'Ubuntu Noble loong64 T61 full systemd (GRUB UEFI, kernel+initramfs)'` | release 模板 `templates/grub.cfg.in` → `Try or Install Ubuntu Server`；无 `T61`/`full systemd`/milestone |
| T61 grub.cfg `echo 'M2_SYSTEMD_UEFI_T61_GRUB_*'` 等 | `M2_SYSTEMD_UEFI_T61_*` boot 标记 | release 模板**不输出任何 marker**；T61 标记只在历史测试日志/CI |
| T61 ISO volume label（`xorriso -indev ...grub-iso.iso -pvd_info`） | `T61_SYSTEMD` | release `-V 'Ubuntu 24.04 LTS loong64'`（profile） |
| T61 FAT labels（`build...:97,119,151`） | `T61GRUB`、`T61EFI`、`T61SBOOT` | release `ESP_FAT_LABEL=UBUNTU`、`EFI_FAT_LABEL=UBUNTU_EFI`（systemd-boot 如未来使用同 ESP label） |
| `.../systemd-boot-esp.img` 的 `/loader/entries/t61.conf`（`build...:169`） | `title Ubuntu Noble loong64 T61 systemd-boot (kernel+initramfs)` | release 模板 `loader-entry.conf.in` → `title Ubuntu Server`；systemd-boot 仍受 T61 initrd-overlap blocker 限制，release 主路径是 GRUB |
| `data/processed/m2-systemd-uefi-t61/` 文件/路径 | `grub-esp.img`、`grub-iso.iso`、`systemd-boot-esp.img`、`m2-systemd-uefi-t61.env`、`m2-systemd-uefi-t61-artifacts.sha256` | release 输出 `data/processed/release/<RELEASE_NAME>/` 下 `ubuntu-24.04-live-server-loong64.iso`/`.esp.img`/`.initrd`；不把 build env/任务清单复制进 ISO |
| T61 kernel cmdline（`grub.cfg`） | `systemd.log_level=info`（诊断级别） | release 模板去掉 `systemd.log_level=info`；保留 `console`/`rdinit`/`panic`/`systemd.unit`/`systemd.show_status`（`rdinit` 为当前 full-rootfs initramfs 方式，终态 casper/squashfs 时再调整） |
| T61 `boot/initrd.img` | 内含 T60 的 smoke service、internal files、T60 hostname | release 必须用 **sanitized release rootfs 重新打包 initrd**；T61 initrd 原样保留（历史） |
| T61 报告/日志 | `reports/work/m2-systemd-uefi-boot-report.md`、`m2-systemd-uefi-t61-*.log`、结果文件 | 内部报告保留 T61 记号；不得作为 release 镜像内容/发布说明外的用户可见标签 |
| T61 systemd-boot | T59 systemd-boot 加载 kernel/initrd 但 kernel `INITRD ... overlaps in-use memory region` → panic（历史 blocker） | release 不采用 systemd-boot；模板保留但未启用；GRUB 路径保持有效（T61 已证） |

### 1.3 M4/B2 原型（历史保留；最终 installer 不能再输出这些用户可见字符串）

| 位置/引用 | 当前内部/用户可见字符串 | 最终 release 处理 |
|---|---|---|
| `scripts/bootstrap/build-m4-grub-efi.sh:85`（`grub-live.cfg`） | `menuentry 'Ubuntu Noble loong64 live (M4 B2 QEMU milestone)'` | release 模板 `Try or Install Ubuntu Server`；no milestone/marker |
| B2 live GRUB 标记 | `M4_GRUB_LIVE_*` | 删除（release 模板无 echo） |
| B2 ISO volume label（`build-m4-iso.sh:76`；实测 `m4-live.iso`） | `M4_LIVE` | release volume label `Ubuntu 24.04 LTS loong64` |
| B2 FAT labels（`build-m4-iso.sh:92`；`build-m4-grub-efi.sh:130,143`） | `M4LIVE`、`M4EFI`、`M4ESP` | release `UBUNTU` / `UBUNTU_EFI`；最终 target ESP/grub-install 由 installer 集成处理 |
| B2 输出名（`build-m4-iso.sh`、`build-m4-live-rootfs.sh`） | `m4-live*.iso`、`m4-live-qemu-boot*.img`、`target-esp.img`、`m4-live.env`、`initrd.img-m4-live` | release 标准名（见 §2）；ISO 不放 `/live/m4-live.env`、不放 build env/内部文件 |
| B2 live rootfs `etc/hostname`、`etc/hosts`、`etc/m4-live-release`、`/m4`、`/sbin/m4-*`、`build-m4-live-rootfs.sh:234-244` | hostname `m4-live`、`M4_LIVE_RELEASE=m4-live-b2-prototype`、`/m4/debs`、`/sbin/m4-live-init`、`/sbin/m4-installer` 等 | release 不使用 B2 rootfs（使用 T60 full systemd 的 sanitized 副本）；若源含这些路径，prepare 删除 `m4`、`m4-*`、`etc/m4-*`、`/sbin/m4-*` |
| B2 `m4-live-init.sh` 输出 | `M4_LIVE_INIT_OK`、`M4_LIVE_BOOT_OK`、`M4_LIVE_HOSTNAME=…`、`M4_LIVE_AUTOINSTALL_*` 等 | 仅历史测试/CI 日志；release live 使用 full systemd，不运行 B2 init，无这些用户可见 marker |
| B2 `m4-installer.sh` 目标 hostname（约 173 行） | `noble-loong64` | release target `ubuntu-server`（通过 `finalize-installed-root.sh`/最终 installer） |
| B2 `m4-installer.sh` 写入 `/etc/fstab`（约 205 行） | 注释 `# /etc/fstab (M4 B2 QEMU milestone)`、`M4` | release target fstab 标准注释（finalizer 在传入 root/esp UUID 时重写）；B2 原型不动 |
| B2 `m4-installer.sh` 写入 `/etc/m4-installed-by`（约 211 行） | 文件内容含 M4/里程碑说明 | release target 删除 `/etc/m4-installed-by`，不得生成 |
| B2 target init/boot（`m4-installer.sh:260-274`；`m4-target-init.c`） | `/sbin/m4-target-init`、`/sbin/m4-powerctl`、`init=/sbin/m4-target-init m4.target.poweroff=1`、`menuentry 'Ubuntu Noble loong64 (installed via M4 B2)'`、`M4_TARGET_*`、`/m4-target-result.txt` | release target 必须 full systemd：boot entry 模板 `Ubuntu Server`，`root=PARTUUID=... ro` 默认 `/sbin/init`，无 m4 参数/无 M4 markers；`finalize-installed-root.sh` 删除 m4 路径并写标准 GRUB；B2 38 包+custom-init 目标会被 finalizer **拒绝**（见 §5） |
| B2 installer serial log（`M4_INSTALL_*`、`M4_TARGET_*`） | 控制台逐行 marker | 终态 installer 应把 debug 写入构建/CI 日志文件或调试模式，不在用户可见控制台输出；当前 version 仅作为内部原型保留 |
| B2 installer 产物/路径 | `target-esp.img`、`m4-live-qemu-boot*.img` | release 最终 target ESP 由最终的 `grub-install`/target-stage 或 release 构建步骤生成；release profile 不沿用内部 ESP 名称 |

### 1.4 APT 仓库元数据（T62）与版本/命名协调

当前 `data/processed/ubuntu-noble-loong64-apt-repo/repo/dists/noble/Release`（以及 `InRelease`）实际字段：

```text
Origin: Ubuntu
Label: Ubuntu 24.04 LTS loong64
Suite: noble
Codename: noble
Architectures: loong64
Components: main
Description: Ubuntu 24.04 LTS loong64 local APT archive
```

- `scripts/release/check-apt-release-metadata.sh` 已对 `Release` 和 `InRelease` 验证：**均 `RELEASE_APT_METADATA_OK`**；无 M1–M4/Txx/internal token。
- 与 lead 描述的“Label Ubuntu”相比，T62 当前实际 `Label` 是版本化 `Ubuntu 24.04 LTS loong64`；本 profile 的 `APT_LABEL` 采用相同的版本化形式，校验器**接受** `Label: Ubuntu` 或 `Ubuntu <version> LTS loong64`（两者都不含内部字符串）。请 lead/qa-dpkg 确认最终采用哪一个；若必须精确 `Label: Ubuntu`，调整 T62 Release/InRelease 即可（校验器已兼容）。
- 旧 `data/processed/m3-signed-repo/repo` 仍是 `Origin: M3 Local` / `Label: M3 Local APT`；它只是历史/M3 输入，不是 release 仓库；校验器对其正确报 `RELEASE_APT_METADATA_FAIL`（保留原样，不修改）。
- release rootfs 当前**没有** APT source list（`/etc/apt/sources.list.d` 为空）；`APT_URI` 留空，`/etc/apt/sources.list.d/ubuntu.sources` 未渲染。最终发布前需由 lead/qa-dpkg 决定正式仓库 URI、签名 keyring，并设置 `APT_URI`/`APT_SIGNED_BY` 后重新生成 rootfs/ISO（见 §5/§6 的 placeholder）。
- `Release` 的 `Description` 含 “local APT archive”；不是 M/T 内部 token，但若要完全正式可考虑改为 `Ubuntu 24.04 LTS loong64 APT archive`（由 qa-dpkg 决定）。

### 1.5 仅内部保留（不得进入 release 用户可见工件）

- 所有 `M2_*`/`M4_*` 测试 marker、`Txx`/M1–M4 任务号、`reports/work/m2-*`、`m2-systemd-*`/`m4-live*` 内部文件名/日志、build env/manifest、QEMU harness 脚本与日志、旧 `m3-signed-repo`、T60/T61/B2 历史工件——**保留在内部报告、脚本、日志、提交信息与历史目录**，不得复制进最终 ISO/rootfs/installer 输出。lead 负责文档/提交；本代理不改 docs/README/handoff。
- 注意：Ubuntu 原生包数据里存在合法巧合字符串（例：dpkg maintainer 脚本注释 `DEP17 M4`、Unicode `B2` 属性表、udev `ThinkPad T60/T61`/`M2/M4` 型号名）。这些**不是本项目的 milestone/task 标签**，不能为此修改 Ubuntu 包（会破坏包内容/签名）。release checker 因此对显式项目 token 全树扫描，对通用 M/T/B2 编号只扫描 release-authored 运行时/配置路径；详见 §3 的校验范围说明。

## 2. 正式 release profile（已实现，新目录 `scripts/release/`）

### 2.1 命名/品牌变量（`scripts/release/release-profile.env`）

| 变量 | 默认值/说明 |
|---|---|
| `UBUNTU_VERSION` | `24.04`；point release 设为 `24.04.1` 即得到 `ubuntu-24.04.1-live-server-loong64.iso` 与 `Ubuntu 24.04.1 LTS loong64` volume/APT label |
| `RELEASE_NAME` | `ubuntu-${UBUNTU_VERSION}-live-server-loong64` |
| `ISO_NAME` | `${RELEASE_NAME}.iso` → **`ubuntu-24.04-live-server-loong64.iso`** |
| `ISO_VOLID` | `Ubuntu 24.04 LTS loong64`（≤32；24 字符；xorriso 实测写入/读回通过） |
| `RELEASE_HOSTNAME` | `ubuntu-server` |
| `GRUB_MENU_TITLE` | `Try or Install Ubuntu Server` |
| `INSTALLED_GRUB_MENU_TITLE` | `Ubuntu Server` |
| `ESP_FAT_LABEL` / `EFI_FAT_LABEL` | `UBUNTU` / `UBUNTU_EFI`（≤11） |
| `KERNEL_CMDLINE` | `console=tty0 console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1`（不再含 `systemd.log_level=info`） |
| `INSTALLED_KERNEL_CMDLINE` | `console=tty0 console=ttyS0` |
| `APT_ORIGIN/LABEL/SUITE/CODENAME/ARCH` | `Ubuntu` / `Ubuntu 24.04 LTS loong64` / `noble` / `noble` / `loong64`（校验兼容 label 精确 `Ubuntu`） |
| `APT_URI` / `APT_SIGNED_BY` | 空（placeholder）/ `/usr/share/keyrings/ubuntu-archive-keyring.gpg` |
| `RELEASE_ROOTFS`/`RELEASE_ISO`/`RELEASE_ESP`/`RELEASE_INITRD` | 新目录 `data/processed/release/<RELEASE_NAME>/...`；不触碰历史路径 |

### 2.2 新增脚本/模板（均为新文件；不修改 M4/B2/T61 原脚本）

| 文件 | 作用 |
|---|---|
| `scripts/release/prepare-release-rootfs.sh` | 复制 T60 full systemd rootfs 到 release 新目录；删除内部校验/清单/原型文件；渲染 hostname/hosts/os-release/issue/issue.net；清空 machine-id；可选 APT source（需 `APT_URI`）；运行 branding 校验 |
| `scripts/release/build-release-initramfs.sh` | 从 release rootfs 打包 `*.initrd`（`find | cpio | gzip`，与 T60 方法一致）；支持 `--dry-run` |
| `scripts/release/build-release-iso.sh` | 渲染 live/installed GRUB 与 systemd-boot loader 模板；支持 `--dry-run`（默认，不建镜像）与 `--build`（生成 release ISO + ESP）；标准 volume/FAT label、标准文件名 |
| `scripts/release/finalize-installed-root.sh` | **终态 installer 后处理**：要求 full systemd target；移除 m4/m2 原型文件/服务；设置 `ubuntu-server`/os-release/issue/machine-id；写 target `/boot/grub/grub.cfg`（`Ubuntu Server`，`root=PARTUUID=... ro`，无 M4 markers/自定义 init）；可选重写标准 fstab；dry-run 可预览 |
| `scripts/release/check-release-profile.sh` | 校验 release 名称、volume label 长度、FAT label、hostname、菜单标题、APT 字段、禁止内部 token；验证 point release |
| `scripts/release/check-release-branding.sh` | 扫描 release rootfs/config：显式项目 token 全树、通用 M1–M4/B2/Txx 仅 release-authored 路径、内部文件名、hostname/hosts/os-release/machine-id、已知内部路径；输出 `RELEASE_BRANDING_CHECK_OK` |
| `scripts/release/check-apt-release-metadata.sh` | 校验 Release/InRelease 的 `Origin/Label/Suite/Codename/Architectures/Components` 和 metadata header 无内部 token；支持 `Release`/`InRelease` |
| `scripts/release/render-template.py` | 用环境变量渲染 `@VAR@` 模板；缺失变量报错 |
| `scripts/release/forbidden-patterns.sh` | 共享显式项目 token 与通用任务号正则（内部检查文件） |
| `scripts/release/templates/{grub.cfg,grub-installed.cfg,os-release,issue,issue.net,hosts,ubuntu.sources,loader.conf,loader-entry.conf}.in` | 用户可见配置/元数据模板（标准 Ubuntu 文本；无任务号/M marker） |

主要命令：

```bash
# 1) 准备 release rootfs staging（需要全新 release 目录；不覆盖已有）
scripts/release/prepare-release-rootfs.sh

# 2) 打包 release initramfs（当前用于 T61 已证的 full-systemd-initramfs 方式）
scripts/release/build-release-initramfs.sh

# 3) 构建 release-profile ISO + ESP（只有准备好后才执行；拒绝覆盖已有 ISO/ESP）
scripts/release/build-release-iso.sh --build

# 4) 终态 installed target（full systemd）后处理；B2 38 包原型 target 会被拒绝
scripts/release/finalize-installed-root.sh \
  --target-root /mnt/target \
  --root-partuuid <ROOT_PARTUUID> \
  --root-uuid <ROOT_UUID> \
  --esp-uuid <ESP_UUID>
```

- point release 示例：`UBUNTU_VERSION=24.04.1 scripts/release/prepare-release-rootfs.sh`（以及后续构建）→ `ubuntu-24.04.1-live-server-loong64.iso` / `Ubuntu 24.04.1 LTS loong64`。
- 当前 tree 已有 staging `data/processed/release/ubuntu-24.04-live-server-loong64/`；重跑 `prepare-release-rootfs.sh` 会因已存在而拒绝（防止覆盖）。正式最终打包前应清理该 staging 或使用 `RELEASE_OUT_BASE`/新的 point version 生成新目录。

### 2.3 当前 release staging（已生成，非最终 ISO）

- `data/processed/release/ubuntu-24.04-live-server-loong64/rootfs`：从 T60 rootfs 副本生成；**140 dpkg 包**；hostname `ubuntu-server`；hosts `127.0.1.1 ubuntu-server`；`/etc/os-release`/`/etc/issue`/`issue.net` 与 Ubuntu stock 一致；`/etc/machine-id` 空；内部 smoke/manifest/expected/bootstrap 文件已移除；`/etc/apt/sources.list.d` 空（APT source placeholder）。
- `.../config/`：渲染出的 `grub.cfg`、`loader.conf`、`loader-entry.conf`、`grub-installed.preview.cfg`（preview 用全 0 PARTUUID，仅 preview；final installer 使用真实 PARTUUID）。
- **未生成** `*.initrd`、`*.iso`、`*.esp.img`（仅 dry-run）；见 §3。

## 3. 验证结果（命令、日志、输出）

| 命令/检查 | 结果 | 证据 |
|---|---|---|
| `scripts/release/check-release-profile.sh` | `RELEASE_PROFILE_OK`；`UBUNTU_VERSION=24.04`，`RELEASE_NAME=ubuntu-24.04-live-server-loong64`，`ISO_NAME=ubuntu-24.04-live-server-loong64.iso`，`ISO_VOLID=Ubuntu 24.04 LTS loong64` | `reports/work/release-naming-iso-dryrun.log`、终端输出 |
| `UBUNTU_VERSION=24.04.1 scripts/release/check-release-profile.sh` | `RELEASE_PROFILE_OK`；`ubuntu-24.04.1-live-server-loong64.iso` / `Ubuntu 24.04.1 LTS loong64` | 终端输出（point-release 验证） |
| negative guard：`RELEASE_NAME=ubuntu-24.04-live-server-loong64-t61 ...` | 预期失败：`PROFILE_CHECK_FAIL: RELEASE_NAME ...`，rc=1 | 终端输出（证明内部 token 被拦截） |
| `scripts/release/prepare-release-rootfs.sh` | `RELEASE_ROOTFS_PREPARE_OK`；移除 10 个内部文件/服务；`release_dpkg_packages=140`；`RELEASE_BRANDING_CHECK_OK` | `reports/work/release-naming-prepare.log` |
| `scripts/release/check-release-branding.sh --rootfs ...` | `ROOTFS_INTERNAL_TOKEN_CHECK=clean`、`ROOTFS_TASK_ID_CHECK=clean`、`ROOTFS_FILENAME_CHECK=clean`、`ROOTFS_HOSTNAME=ubuntu-server`、`ROOTFS_HOSTS=ok`、`ROOTFS_OS_RELEASE=ok`、`ROOTFS_MACHINE_ID=empty`、`RELEASE_BRANDING_CHECK_OK` | prepare 日志 |
| `scripts/release/build-release-initramfs.sh --dry-run` | `RELEASE_INITRAMFS_DRY_RUN_OK`（未建 initrd；`initrd_exists=no`） | `reports/work/release-naming-initramfs-dryrun.log` |
| `scripts/release/build-release-iso.sh --dry-run` | profile/config/branding checks clean；`RELEASE_DRY_RUN_OK`；`dry_run=yes (no ISO/ESP created)`；无 initrd 时提示先 build initramfs | `reports/work/release-naming-iso-dryrun.log` |
| `scripts/release/finalize-installed-root.sh --target-root <release rootfs> --root-partuuid 0000... --dry-run` | `INSTALLED_ROOT_DRY_RUN_OK`；preview 菜单 `Ubuntu Server`、`root=PARTUUID=... ro ...`，无 M4/markers；config token clean | `reports/work/release-naming-installed-dryrun.log` |
| `scripts/release/check-apt-release-metadata.sh <T62 Release>` 和 `<T62 InRelease>` | 均 `RELEASE_APT_METADATA_OK`（Origin Ubuntu/Label Ubuntu 24.04 LTS loong64/Suite noble/Codename noble/Architectures loong64/Components main；无内部 token） | 终端输出 |
| 旧 `m3-signed-repo` Release | 预期 `RELEASE_APT_METADATA_FAIL`（Origin M3 Local、Label M3 Local APT；未修改，历史） | 终端输出 |
| `diff -qr` T60 rootfs vs release staging | 除 `/dev/*` 设备节点/软链接重复外，差异仅：`etc/hostname`、`etc/hosts`、`etc/machine-id` 以及被移除的内部文件；`os-release`/`issue`/`issue.net` 与 stock 一致 | 终端 diff 输出 |
| `xorriso -as mkisofs -V 'Ubuntu 24.04 LTS loong64'`（小测试树） | rc=0，读回 `Volume id: 'Ubuntu 24.04 LTS loong64'`；31 字符的 `Ubuntu-Server 24.04 LTS loong64` 也可写入 | 终端测试（验证 volume label 长度/空格） |

校验器范围说明（重要）：初次对 release rootfs 做宽泛 M1–M4/Txx 扫描时，命中 Ubuntu 原生包数据（`var/lib/dpkg/info/base-files.preinst` 的 `DEP17 M4` 注释、perl Unicode `B2`、udev `ThinkPad T60/T61`/`M4` 型号等），属于上游/厂商内容，不是本项目 branding；改为：
1. **显式项目 token**（`M2_SYSTEMD`、`M4_`、`m2-systemd`、`m2-apt`、`m4-live`、`m4-target`、`m4-installer`、`m4-powerctl`、`loong64-m2`、`w3-bootstrap`、`milestone`、`QEMU-only`、`full/UEFI`）全 rootfs 扫描 → clean；
2. **通用任务号/里程碑号**（`M1–M4`、`B2`、`Txx`）仅在 release-authored 运行时/配置路径（`etc`、`boot`、`usr/local`、`usr/lib/systemd`、`usr/lib/tmpfiles.d`、`opt`）扫描 → clean；
3. 内部文件名扫描（`m2-*`、`m4-*`、`*t60*`、`*t61*`、`*t63*`、`*smoke*`、`w3-*`）→ clean。
因此 Ubuntu 原生包中的巧合 M4/B2/T60/T61 字符串保留（不破坏包），但不含本项目 milestone/task 标签；最终用户可见镜像不显示内部项目字符串。

原件保护（T63 结束时复核）：

- T60 initramfs `ad452161b7df5b9be4d5540a4377db8711c2e2712c864bc35183c4cb628c0b81`、T60 rootfs `var/lib/dpkg/status dfe105fac63feb41fac537d74fc96f45fe7bf287aa7cbaee8dcff4afe12ab87c` 未变。
- T61 `grub-iso.iso a27904fd…`、`grub-esp.img 79ce0cac…` 未变；T61 结果/日志未重跑/未修改。
- B2 `m4-live.iso 43419b50…`、`BOOTLOONGARCH64.EFI e25f1caf…` 未变；B2/T61/T60 原始脚本未修改。
- T62 Release `f7ad8f80…` 未变（只读校验）。
- 本次只新增 `scripts/release/`、`reports/work/release-naming-*`、`data/processed/release/...` staging；未改 README/docs/handoff、未改共享 target-sysroot/shlibs、未装宿主包、未 SSH/BMC/kexec、未 git commit。`git diff --name-only` 为空（无 tracked 文件修改）；新增脚本/报告为未跟踪文件。

## 4. 最终打包检查清单（release gate）

- [ ] 由 lead/qa-dpkg 确认 T62 APT 仓库最终 `Label`（`Ubuntu` vs `Ubuntu 24.04 LTS loong64`）和 `Description`（去掉 “local” 如需要）；运行 `check-apt-release-metadata.sh` 对最终 Release/InRelease 通过。
- [ ] 确定最终 APT source：设置 `APT_URI`/`APT_SIGNED_BY`，将签名 keyring 放入镜像或使用官方 keyring；重新 prepare rootfs 以生成 `/etc/apt/sources.list.d/ubuntu.sources`（当前该文件为空 placeholder）。
- [ ] 集成 full-systemd installer：安装 T60 full rootfs/140 包（非 B2 38 包/custom-init），安装/写入 target ESP + GRUB（target `grub-install`/m4-grub target-stage 或等价正式步骤），复制 `/boot/vmlinuz-*` 到 target，然后调用 `finalize-installed-root.sh` 并传入真实 `PARTUUID`/`ROOT_UUID`/`ESP_UUID`。
- [ ] 完成 installer UI/自动安装流（“Try or Install Ubuntu Server” 目前只是 live full-systemd 启动菜单；B2 `m4.autoinstall` 仍是内部原型，不是正式 installer/Subiquity）。
- [ ] 构建最终 release initramfs/ISO/ESP：`build-release-initramfs.sh` → `build-release-iso.sh --build`；确认输出名 `ubuntu-24.04-live-server-loong64.iso`、volume label `Ubuntu 24.04 LTS loong64`、FAT labels `UBUNTU`/`UBUNTU_EFI`、无内部 marker。
- [ ] 用最终 ISO 在龙芯主机 QEMU（及后续真机阶段）做 UEFI 启动/安装/重启验证；固件来源（Debian edk2 源构建夹具 vs Ubuntu 源）与 Secure Boot 决策仍未定；T61 的 systemd-boot initrd-overlap blocker 不影响 GRUB 主路径但如要支持 systemd-boot 需另修。
- [ ] live rootfs 形态：当前 release profile 沿用 full-systemd initramfs（`rdinit=/sbin/init`），不是 Ubuntu 官方 casper/squashfs live；如要求接近官方 live-server 安装介质，需另做 casper/squashfs + installer 集成。
- [ ] 官方发布/商标/仓库政策：本命名是接近 Ubuntu 的内部 release-profile 目标，**不是正式 Ubuntu 发布**；未经 lead/用户确认不得对外发布或声称官方 Ubuntu 镜像。

## 5. 未解决/placeholder（不得误报完成）

1. **installer 集成**：B2 `m4-installer.sh` 仍是 38 个内嵌 W2/W3 deb + `/sbin/m4-target-init`/`m4-poweroff` 的原型；`finalize-installed-root.sh` 明确拒绝非 systemd target。最终的 full-systemd 安装器、target ESP/grub-install、kernel 复制、自动安装/UI 尚未实现；本 T63 只提供 finalizer/模板。
2. **APT source**：T62 repo metadata 已正式且校验通过；但 release rootfs 当前没有 `/etc/apt/sources.list`/`ubuntu.sources`，`APT_URI` 空；最终仓库 URI/keyring 需 lead/qa-dpkg 决定并重生成。
3. **最终 ISO/initrd/ESP 未构建**：本任务按用户“除非很快否则不要重建最终 ISO”的指示只做 dry-run；release rootfs staging 不含 ISO/ESP/initrd。T61 的 UEFI GRUB 启动链仍作为当前等价证明，release ISO 自身未做 QEMU 启动测试。
4. **systemd-boot**：T61 已证的直接 systemd-boot 失败（kernel EFI stub initrd overlap）未在 T63 解决；release 主路径使用 GRUB。loader 模板已标准命名但未启用。
5. **secure boot / 物理机 / 签名仓库**：未做；用户仍只要求 QEMU/暂不物理；内部 debs 未签名问题仍由 M3/T62 等后续处理。
6. **包数据内的巧合 M/T 字符串**：见 §3 校验器范围说明；不属于内部 branding，不能改 Ubuntu 包。
7. 老 `m3-signed-repo` 保留 M3 labels（内部/历史），不得作 release 仓库。

## 6. 最终打包命令（clean tree / 新 point release 时）

```bash
cd /data/dsh/ubuntu-loongarch64

# 可选：point release
# export UBUNTU_VERSION=24.04.1
# 可选：APT source（待 lead/qa-dpkg 决定）
# export APT_URI='<formal repo URI>'
# export APT_SIGNED_BY='/usr/share/keyrings/<keyring>.gpg'

scripts/release/check-release-profile.sh

# 全新 release 输出目录（当前 staging 已存在；不要覆盖，使用新 RELEASE_OUT_BASE 或先清理本任务新建的 staging）
scripts/release/prepare-release-rootfs.sh
scripts/release/build-release-initramfs.sh
scripts/release/build-release-iso.sh --build

# 最终 installer 挂载 full-systemd target 后：
scripts/release/finalize-installed-root.sh \
  --target-root /mnt/target \
  --root-partuuid '<PARTUUID>' \
  --root-uuid '<ROOT_UUID>' \
  --esp-uuid '<ESP_UUID>'

# 校验
scripts/release/check-release-profile.sh
scripts/release/check-apt-release-metadata.sh '<Release path>'
scripts/release/check-release-branding.sh --rootfs <target-rootfs> --file <target-grub.cfg>
```

当前 staging 的验证日志：`reports/work/release-naming-prepare.log`、`release-naming-initramfs-dryrun.log`、`release-naming-iso-dryrun.log`、`release-naming-installed-dryrun.log`。

**结论**：T63 完成了用户可见内部字符串审计、release 命名/品牌 profile、sanitized release rootfs 生成与全部 dry-run/字符串/APT metadata 验证；**最终 full-systemd 安装器、APT source、最终 ISO/ESP 构建及最终 UEFI 主机验证仍是 lead/后续任务的 release gate**。现有 T60/T61/B2/T62 历史工件与结果全部保留。
