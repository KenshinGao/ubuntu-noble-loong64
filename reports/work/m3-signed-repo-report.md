# M3 T62：本地签名 APT 仓库与 apt-from-repo 验证报告（First Milestone）

- 日期：2026-12-27（Asia/Shanghai）
- Owner：`qa-dpkg`（subagent of `lead`）
- 工作区：`/data/dsh/ubuntu-loongarch64`
- 任务：从 T60 140 包 loong64 closure 组装一个用户可见 metadata 正式化的本地签名 APT 仓库，并在 T60 rootfs 副本的本地 QEMU 9.1 TCG 中做 `apt-get update` / reinstall / 负向 wrong-key 验证。
- **结论：T62 first milestone 本地 QEMU PASS；但这不是完整 M3 或 formal M4c。** 签名仓库、签名强制与 apt-from-repo 已通过；clean-build、Sources、生产 key/trust、可复现仓库仍是 blocker（§7）。
- **Host 最终 QEMU 验收留给 lead**。
- T60 rootfs/initramfs、T57/T48/T52/T59/T61、T42/T48/T55/T57/T60 产物、T53/T58 sysroot/shlibs 均未修改；T61 UEFI host 测试和 T63 release naming 文件未触碰。

## 0. 结果摘要

| 项目 | 结果 | 证据 |
|---|---|---|
| 本地签名 APT 仓库 | **PASS（本地测试仓库）** | `data/processed/ubuntu-noble-loong64-apt-repo`；140 deb、`Packages`/`Packages.gz`、`Release`/`InRelease`/`Release.gpg` |
| 仓库 metadata | **formal Ubuntu-style** | `Origin: Ubuntu`、`Label: Ubuntu 24.04 LTS loong64`、`Suite: noble`、`Codename: noble`、`Architectures: loong64`、`Components: main`；无任务编号 |
| 签名 | **PASS** | RSA4096 key `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`；`gpgv` 对 `InRelease` 和 `Release.gpg` 均 Good signature |
| 签名私钥保护 | **PASS（本地）** | `.secrets/ubuntu-noble-loong64-archive-gnupg/` 700，passphrase 文件 600，`.secrets/` gitignored；未打印 secret |
| 包来源 | **140 个工作区构建 deb** | 109 T57 非 systemd + 1 T57 PIE dash + 23 T59 full/UEFI systemd + 7 T53/T58 runtime；全部 path 在 `data/processed`；与 T60 expected 140 一致 |
| Debian/Loongnix 混入检查 | **未见*** | 所有源 deb path 都在本 workspace；10 个包保留 Debian/upstream maintainer 字段（见 §3；不是 Debian/Loongnix archive 来源） |
| `bootstrap/Ubuntu runtime binaries` | **仍存在，且未在 M3 重建** | 见 §3.3 / §7（38 m1-base、60 T48 closure、7 T53/T58 runtime、T59 systemd 等） |
| T62 rootfs | **PASS（copy）** | `data/processed/m3-apt-repo-rootfs`；140 包；status hash 等同 T60；含 `/var/lib/apt/local-ubuntu-repo` 与 formal apt source |
| QEMU `apt-get update` | **PASS** | rc=0；从 `file:/var/lib/apt/local-ubuntu-repo` 读取 InRelease 与 Packages |
| QEMU `apt-get install --reinstall -y chrony` | **PASS** | rc=0；`Get:1 file:/var/lib/apt/local-ubuntu-repo ... chrony`；apt history 记录 Reinstall |
| 负向 wrong-key check | **PASS（拒绝）** | rc=100；`NO_PUBKEY 6F7C350D82B3D60B`；`The repository ... is not signed` |
| dpkg / systemd / chrony 保持 | **PASS** | 140/140 installed；`dpkg --audit`/`-C` clean；stock chrony active、无 drop-in、MDWX=yes；systemd running、failed units=0 |
| Host 最终 QEMU | **待 lead** | 推荐镜像和命令见 §5 |
| Full M3 / formal M4c | **未声明** | clean rebuild without `-d`、Sources、key trust distribution、reproducibility 未完成 |

**最终 T62 镜像（本地/宿主最终验证）**

- `data/processed/m3-apt-repo-initramfs.cpio.gz`
- 大小：**116,476,545 B**
- SHA256：**`48096c44dd6a5de336ddb460968c8b70322db6aa94c6e074ff55f48d3b64ab93`**
- 内含 140 包 T60 full rootfs 的 T62 副本、140 deb 本地仓库、formal 公钥/来源、T62 apt smoke service。

**最终测试 rootfs**

- `data/processed/m3-apt-repo-rootfs`，255 MiB
- `/var/lib/dpkg/status`：SHA256 **`dfe105fac63feb41fac537d74fc96f45fe7bf287aa7cbaee8dcff4afe12ab87c`**（与 T60 相同，未增删包）
- 仓库在 rootfs 内的路径：`/var/lib/apt/local-ubuntu-repo`
- apt source：`/etc/apt/sources.list`（`signed-by` 指向 `/etc/apt/keyrings/ubuntu-noble-loong64-archive.gpg`）

## 1. 最终仓库

### 1.1 路径与布局

- 工作区最终仓库：**`data/processed/ubuntu-noble-loong64-apt-repo`**（用户可见 repo 路径不含 M3/T62 等任务编号）
- Repo 目录：`data/processed/ubuntu-noble-loong64-apt-repo/repo`
  - `pool/main/<prefix>/<package>/<deb>`：140 个 `.deb`
  - `dists/noble/InRelease`（clearsign）
  - `dists/noble/Release`（unsigned index，已由 `Release.gpg`/`InRelease` 签名）
  - `dists/noble/Release.gpg`
  - `dists/noble/main/binary-loong64/Packages`
  - `dists/noble/main/binary-loong64/Packages.gz`
- `Sources` 索引：**未生成**（binary-only；§7）
- 公钥（不是 apt source path 的一部分）：
  - `data/processed/ubuntu-noble-loong64-apt-repo/ubuntu-noble-loong64-archive-keyring.gpg`
  - `.../ubuntu-noble-loong64-archive-keyring.asc`
  - `.../ubuntu-noble-loong64-archive-key-fingerprint.txt`
- 负向测试公钥：
  - `.../ubuntu-noble-loong64-unrelated-keyring.gpg` / `.asc` / `...-fingerprint.txt`
- 构造/验证日志：
  - `.../keygen.log`（无 private material）
  - `.../wrong-keygen.log`（无 private material）
  - `.../signature-verify.log`
  - `.../SHA256SUMS`
- rootfs 内路径（正式、无任务编号）：**`/var/lib/apt/local-ubuntu-repo`**

### 1.2 Release / InRelease metadata

`repo/dists/noble/Release` 字段：

```text
Origin: Ubuntu
Label: Ubuntu 24.04 LTS loong64
Suite: noble
Codename: noble
Architectures: loong64
Components: main
Description: Ubuntu 24.04 LTS loong64 local APT archive
Date: Sun, 27 Dec 2026 15:41:17 +0000
```

- `Release` 含 MD5Sum/SHA1/SHA256/SHA512 索引（`Packages`、`Packages.gz`）；`InRelease` 是 clearsign；`Release.gpg` 是 detached armor signature。
- **不是** Canonical 官方 Ubuntu archive；这是按 lead 指令采用 formal Ubuntu-style 命名的本地测试 archive。
- 用户可见的 Release/InRelease metadata、仓库路径、apt source label、key UID 中无 M1–M4/Txx/m2-systemd/m4-live/t60/t62 字符串。内部脚本/日志/报告保留 `m3-*` 名称（例如 `scripts/test/m3-*`、`reports/work/m3-*`），这是 lead 允许的内部证据命名。
- 包名/版本未改名；`Architecture` 保持 `loong64`（126）与 `all`（14）。
- Linux kernel `uname -m` 为 `loongarch64`，而 dpkg/apt 的 Debian architecture 为 `loong64`；Repo `Architectures: loong64`、package control `Architecture: loong64`/`all`，本任务不重命名两者。实际 apt 在 guest 中按 `loong64` 成功解析。

### 1.3 签名 key 管理

- 密钥类型：RSA 4096，sign-only，创建 `2026-12-27`，expiry 1y。
- 公钥 UID：`Ubuntu 24.04 LTS loong64 Local Archive Signing Key <local-archive@loong64.invalid>`。
- **主签名 key fingerprint**：`03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`。
- **不相关负向测试 key fingerprint**：`F937B797C58A41B4E53F821F9DDB20431872B382`（仅用于负向测试，公钥在 repo/test rootfs，私钥只在临时 GNUPGHOME 生成后删除）。
- 私钥 home：**`.secrets/ubuntu-noble-loong64-archive-gnupg/`**（目录 700，gitignored）；口令随机生成在 `passphrase`（600），未打印、未写入 repo/rootfs。
- 公钥只导出到 repo/rootfs；`gpg --list-packets` 检查 public export 无 secret packets；T62 rootfs 无 `private-keys-v1.d`；无 private key 被带入 rootfs。
- 初始 M3-labelled 草稿 repo 和旧 key 已被正式版替换并删除（保留 `reports/work/m3-signed-repo-build-attempt1-m3labels.log`）；正式 repo 使用新 key。
- 签名验证：`gpgv` 对 `InRelease` 和 `Release.gpg` 均 `Good signature`（见 `signature-verify.log`）。

## 2. 包选择与 provenance 审计

### 2.1 140 包的组成

`scripts/test/m3-select-repo-packages.py` 从 T55/T60 既有 manifest 组装并校验：

| 类别 | 数量 | 来源 |
|---|---:|---|
| T57 非 systemd 包 | 109 | T55 manifest（排除 T59 systemd 名称） |
| T57 PIE dash | 1 | `data/processed/m2-t57/dash/dash_0.5.12-6ubuntu5_loong64.deb` |
| T59 full/UEFI systemd | 23 | `m2-t59/systemd`（15 个替换 T57 systemd + 8 个新增） |
| T53/T58 runtime | 7 | `libapparmor1`、`libargon2-1`、`libcryptsetup12`、`libcurl4t64`、`libdevmapper1.02.1`、`libjson-c5`、`libmicrohttpd12t64` |

- 合计 **140**；与 T60 expected 140 逐包、逐版本一致；`Package`/`Version`/`Architecture` 由 `dpkg-deb -f` 再次校验。
- `origin` 分类（T55 manifest 原 tag）：`m1-base` 38、`m2-apt-chrony-closure` 60、`t46-dbus` 7、`t46-kmod` 2、`t52-systemd-helper` 3、`t60-t59` 23、`t60-runtime` 7。
- 每个选中的 deb 均存在，且路径位于本 workspace `data/processed/` 下；无 Debian/Loongnix archive path。
- Provenance 全表：`reports/work/m3-repo-provenance.tsv`（140 行 + header；含 deb path、repo path、SHA256、maintainer、source、category）。

### 2.2 Ubuntu Noble/loong64 与 Debian/Loongnix

- 源列表和包版本由既有 T57/T59/T60 reports/manifests 追溯；repo 组装只使用 workspace 构建产物，T62 没有下载任何 Debian/Loongnix 包。
- **10 个包的 Maintainer 字段保留上游 Debian/Canonical 人员**，不是 Debian binary 证据：
  - `apt` 2.8.4ubuntu0.1、`apt-utils` 2.8.4ubuntu0.1、`libapt-pkg-dev` 2.8.4ubuntu0.1、`libapt-pkg6.0t64` 2.8.4ubuntu0.1（APT Development Team）
  - `libdb5.3t64` 5.3.28+dfsg2-7（Debian QA Group）
  - `libhogweed6t64` 3.9.1-2.2build1.1、`libnettle8t64` 3.9.1-2.2build1.1（Magnus Holmgren）
  - `sensible-utils` 0.0.22（Anibal Monsalve Salazar）
  - `ubuntu-keyring` 2023.11.28.1（Dimitri John Ledkov, Canonical）
  - `ucf` 3.0043+nmu1（Manoj Srivastava）
- 其余 130 个 Maintainer 字段为 `Ubuntu Developers` / `Ubuntu Core developers`。上述 10 个均来自已选 workspace `.deb` 路径并在 T60 expected/plan 中，不是从 Debian/Loongnix archive 引入；若正式 Ubuntu-style repo 要求 maintainer 字段完全统一，需要重新打包/重写 control，属于后续包装工作。
- 未发现任何所选的 deb path 来自 Debian/Loongnix archive 或外部/postinst 临时路径。

### 2.3 bootstrap / Ubuntu runtime binaries 的遗留

T62 是 **repo 组装 + apt 验证**，没有重新编译任何包；以下既有 workspace 构建产物仍作为 runtime 依赖留在 closure 中：

- **38 个 `m1-base`**：早期 bootstrap base（glibc-stage2/W3 等；T55 manifest 中已记录部分 bootstrap dependency-metadata 偏差）。
- **60 个 `m2-apt-chrony-closure`**：T42/T48 apt closure 的既有构建产物。
- **T46 dbus/kmod**（7+2）、**T52 systemd helper**（3）。
- **T57 PIE dash** 和 **23 个 T59 full/UEFI systemd**（T59 已构建，T62 未重建）。
- **7 个 T53/T58 runtime 库**（T60 也仅是复用，未在 T60/M3 重建）。
- 没有 T62 新增的直接 Ubuntu binary archive；但 **closure 仍不是 clean-build**（§7）。

### 2.4 Repo 自校验与 metadata-only 失败

- 选择脚本验证：140/140、0 missing/extra、0 version mismatch；构建输出：
  - `M3_REPO_CATEGORY_{t57_base=109,t57_dash_pie=1,t59=23,runtime=7}`
  - `M3_REPO_ARCH_{loong64=126,all=14}`
  - `M3_REPO_PACKAGES_ENTRIES=140`
  - `M3_REPO_SOURCE_INDEX=absent`
- 初始草稿的 `Origin/Label/Description` 和 key UID 使用 M3 内部命名；按 lead 的 formal metadata directive 已废弃重签并删除草稿 repo/key，仅保留 build log `m3-signed-repo-build-attempt1-m3labels.log`。

## 3. T62 rootfs 与 apt-from-repo QEMU 测试

### 3.1 Rootfs 准备

- T60 originals：`data/processed/rootfs-m2-systemd-full-t60`（status `dfe105…`）和 `m2-systemd-full-t60-initramfs.cpio.gz`（`ad452161…`），未修改；T62 使用新副本：
  - `data/processed/m3-apt-repo-rootfs`
  - `data/processed/m3-apt-repo-initramfs.cpio.gz`
- T60 smoke service/script（`m2-systemd-uefi-t60-smoke.*`）在 copy 中移除；T62 安装 `m3-apt-smoke.service` / `/usr/local/sbin/m3-apt-smoke.sh`（内部测试 fixture）。
- 本地仓库复制到 rootfs 的 **`/var/lib/apt/local-ubuntu-repo`**（无任务编号路径）；`dists`、`pool` 完整保留。
- `/etc/apt/keyrings/ubuntu-noble-loong64-archive.gpg` 与 `ubuntu-noble-loong64-unrelated.gpg` 安装（644）。
- `/etc/apt/sources.list` 仅配置：
  ```text
  deb [signed-by=/etc/apt/keyrings/ubuntu-noble-loong64-archive.gpg] file:/var/lib/apt/local-ubuntu-repo noble main
  ```
  - 无 `[trusted=yes]`；只有本地 `file:` source；所有其他 source 列表清空。
- `/etc/apt/ubuntu-local-unrelated.list` 使用不相关公钥，仅用于负向测试。
- `/etc/apt/apt.conf.d/99local-ubuntu-archive`：
  ```text
  Acquire::AllowInsecureRepositories "false";
  Acquire::AllowDowngradeToInsecureRepositories "false";
  APT::Get::AllowUnauthenticated "false";
  ```
- apt lists 和 archive cache 在 copy 中清空，T62 rootfs 内无 `private-keys-v1.d` 或私钥材料。
- T62 smoke 在 apt 测试前把 guest system clock 设为 `2026-12-28 12:00:00 UTC`：本地 QEMU LoongArch 的 RTC 默认给出 `2026-10-15`，而 Release 是 `2026-12-27`；attempt1 因此被 apt 报 `Release file ... is not valid yet`。此设置只纠正 guest 时钟，**不关闭签名/日期校验**；命令为 `date -u -s '2026-12-28 12:00:00'`，并打印 `M3_APT_CLOCK_SET=yes`。这是本任务测试环境的时间修正，不是仓库签名绕过。
- QEMU：本地 `data/processed/qemu-9.1-install/bin/qemu-system-loongarch64` 9.1.0，TCG，`-m 2G -smp 1`，kernel 6.8.12，`rdinit=/sbin/init`，timeout 600 s。最终 QEMU 日志：`reports/work/m3-apt-repo-qemu.log`。

### 3.2 实际 apt 测试与结果

T62 smoke（`scripts/test/m3-apt-smoke.sh`）执行的精确命令：

1. `apt-get update`
2. `apt-cache policy chrony`
3. `apt-get install --reinstall -y chrony`
4. `apt-get` 负向 wrong-key：
   ```text
   apt-get -o Dir::Etc::sourcelist=/etc/apt/ubuntu-local-unrelated.list \
     -o Dir::Etc::sourceparts=/etc/apt/ubuntu-local-empty.d \
     -o Dir::State::lists=/var/lib/apt/lists-local-unrelated \
     -o APT::Get::List-Cleanup=0 update
   ```
5. `dpkg --audit`、`dpkg -C`、`dpkg-query`（140 包 / package list exact）
6. systemctl/chrony 检查（stock wrapper、MDWX、无 dropin、active/enabled）
7. apt history/term/package 日志。

最终 QEMU markers（`M3_APT_QEMU_OK`，`checks_failed=0`，`qemu_rc=0`，`kernel_panic=no`）：

```text
M3_APT_SOURCE_SIGNED_BY=yes
M3_APT_NO_TRUSTED_YES=yes
M3_APT_CLOCK_SET=yes
M3_APT_GUEST_DATE=2026-12-28T12:00:00Z
M3_APT_UPDATE_RC=0
M3_APT_UPDATE_LOCAL_INRELEASE=yes
M3_APT_POLICY_RC=0
M3_APT_POLICY_LOCAL=yes
M3_APT_REINSTALL_RC=0
M3_APT_REINSTALL_FETCH_LOCAL=yes
M3_APT_REINSTALL_DPKG_SETUP=yes
M3_APT_HISTORY_REINSTALL=yes
M3_APT_PACKAGE_COUNT_AFTER=140
M3_APT_INSTALLED_AFTER=140
M3_APT_COUNTS_AFTER_OK=yes
M3_APT_PACKAGE_LIST_AFTER=exact
M3_APT_DPKG_AUDIT=clean
M3_APT_DPKG_CRC=clean
M3_APT_CHRONY_SERVICE_STATE=active
M3_APT_CHRONY_ENABLED=enabled
M3_APT_CHRONY_MDWX=yes
M3_APT_CHRONY_STOCK_WRAPPER=yes
M3_APT_NO_CHRONY_DROPIN=yes
M3_APT_WRONG_KEY_RC=100
M3_APT_WRONG_KEY_REJECTED=yes
M3_APT_WRONG_KEY_NO_PUBKEY=yes
```

关键输出：

```text
Get:1 file:/var/lib/apt/local-ubuntu-repo noble InRelease [2418 B]
Get:2 file:/var/lib/apt/local-ubuntu-repo noble/main loong64 Packages [60.6 kB]
...
chrony:
  Installed: 4.5-1ubuntu4.2
  Candidate: 4.5-1ubuntu4.2
  Version table:
 *** 4.5-1ubuntu4.2 500
        500 file:/var/lib/apt/local-ubuntu-repo noble/main loong64 Packages
        100 /var/lib/dpkg/status
...
Get:1 file:/var/lib/apt/local-ubuntu-repo noble/main loong64 chrony loong64 4.5-1ubuntu4.2 [279 kB]
...
Setting up chrony (4.5-1ubuntu4.2) ...
...
Err:1 file:/var/lib/apt/local-ubuntu-repo noble InRelease
  The following signatures couldn't be verified because the public key is not available: NO_PUBKEY 6F7C350D82B3D60B
E: The repository 'file:/var/lib/apt/local-ubuntu-repo noble InRelease' is not signed.
```

Apt history（`/var/log/apt/history.log`）：

```text
Commandline: apt-get install --reinstall -y chrony
Reinstall: chrony:loong64 (4.5-1ubuntu4.2)
```

### 3.3 其他保持性检查

- systemd PID1 running，failed units 0；D-Bus/journald/udev/modules-load active；kmod 31（T60 markers 仍通过）。
- stock chrony.service active（boot state active、service state active、start rc=0、enabled、`MemoryDenyWriteExecute=yes`、wrapper `/usr/lib/systemd/scripts/chronyd-starter.sh`、无 T55/T57 drop-in）；apt 重装后仍 active/enabled。
- 140/140 installed；`dpkg --audit` clean、`dpkg -C` clean；T60 expected list 精确；无新增/删除包；T60 UEFI markers 仍通过（T60 fixture 的 expected file 保留在 T62 rootfs，供 T62 smoke 使用）。
- 负向 wrong-key 测试 rc=100，且明确 `NO_PUBKEY`/`not signed`；未执行单独的 unsigned-repo 测试（wrong-key 已覆盖签名强制路径）。

### 3.4 T62 QEMU 测试失败与修复记录

- `reports/work/m3-apt-repo-qemu-attempt1.log`：guest 时钟 `2026-10-15`，apt update rc=100，错误：
  `Release file for file:/var/lib/apt/local-ubuntu-repo/dists/noble/InRelease is not valid yet (invalid for another ...)`。
  QEMU `-rtc base=2026-12-28T12:00:00,clock=vm` 没有改变该 LoongArch guest 的 RTC/date，因此 removed；改为 smoke 在 apt 前显式 `date -u -s '2026-12-28 12:00:00'`。
- T62 rootfs attempt1 与 QEMU attempt1 都保留；final 重建后通过。
- 初始 M3-labelled repo/key 草稿已删除，仅保留 build log；正式 repo/key 为 neutral metadata，签名验证通过。

## 4. 任务约束遵守

- 未安装 host 包；未使用 SSH、Loongson host、BMC 或 kexec。
- 未 git commit；未修改 README/docs/handoff；T63 文件未触碰。
- T60 rootfs/initramfs、T57/T48/T52/T59/T61、T42/T48/T55/T57/T60 产物均保留；T53/T58 sysroot/shlibs 未写入。
- 仅创建/更新新目录：`data/processed/ubuntu-noble-loong64-apt-repo`、`m3-apt-repo-rootfs*`、`m3-apt-repo-initramfs*`、`reports/work/m3-*`、`scripts/test/m3-*`；`.secrets/ubuntu-noble-loong64-archive-gnupg` 为 gitignored。
- 私钥和 passphrase 从未打印；公钥仅导出；无 secret material 在 repo/rootfs/log 中。
- 另一 agent 的 T61 UEFI host 测试和 T63 naming 工作未重叠/未修改。

## 5. Host 最终验收（待 lead）

推荐使用 **T62 最终镜像**：

- `data/processed/m3-apt-repo-initramfs.cpio.gz`
- 116,476,545 B，SHA256 `48096c44dd6a5de336ddb460968c8b70322db6aa94c6e074ff55f48d3b64ab93`
- 不要使用 T62 attempt1 镜像/rootfs（guest clock 失败）或旧草稿 repo。

Host 命令（使用同一 T62 runner）：

```bash
INITRAMFS=/path/to/m3-apt-repo-initramfs.cpio.gz \
M3_APT_QEMU_LOG=/path/to/m3-apt-repo-qemu.log \
scripts/test/m3-apt-qemu.sh
```

或直接 QEMU：

```bash
QEMU=/path/to/qemu-system-loongarch64
KERNEL=/path/to/vmlinux
$QEMU -accel tcg -machine virt -cpu la464 -m 2G -smp 1 \
  -kernel "$KERNEL" \
  -initrd /path/to/m3-apt-repo-initramfs.cpio.gz \
  -append "console=ttyS0 rdinit=/sbin/init panic=-1 systemd.unit=multi-user.target systemd.show_status=1 systemd.log_level=info" \
  -nographic -no-reboot
```

- T62 smoke 会在 apt 测试前自行把 guest 时钟设为 2026-12-28 12:00 UTC；若不启动 T62 smoke 而手工执行 apt，须保证 guest 时间晚于 Release Date（2026-12-27 15:41 UTC）及 key 创建时间。
- Host 期望 markers：`M3_APT_UPDATE_RC=0`、`M3_APT_POLICY_LOCAL=yes`、`M3_APT_REINSTALL_RC=0`、`M3_APT_REINSTALL_FETCH_LOCAL=yes`、`M3_APT_WRONG_KEY_REJECTED=yes`、`M3_APT_PACKAGE_COUNT_AFTER=140`、`M3_APT_CHRONY_SERVICE_STATE=active`、`M3_APT_NO_CHRONY_DROPIN=yes`、`M3_APT_QEMU_OK`。
- Host 最终验证仍依赖 lead；本地 x86 QEMU 9.1 TCG 已完成。

## 6. Repo / 测试产物与 SHA256

### 6.1 Repo

| 路径 | SHA256 | 说明 |
|---|---|---|
| `data/processed/ubuntu-noble-loong64-apt-repo/repo/dists/noble/InRelease` | `133a71814a865ad9839f0de9327bfddc42c2d357df4f79288884e0aa104ff45b` | clearsigned Release |
| `.../dists/noble/Release.gpg` | `b5abc1a8f5b54674a575c9d6bcb0e77e2838a7f2c26277e84fda4d89bbff6fbe` | detached signature |
| `.../dists/noble/main/binary-loong64/Packages` | `d68cf7f1fa5a61099d5de3aad64f25b6eed4fbc203453d7285e62a56a5e7e205` | 140 entries |
| `.../dists/noble/main/binary-loong64/Packages.gz` | `ec8747e85b62ecc1b2aeccfc929f9b188a1e8388e4364172b59801bca60824a0` | gzip |
| `.../ubuntu-noble-loong64-archive-keyring.gpg` | `ec94361dabfca9cd5629944cc6ac89d0dd13b5d756820c9b75e920fc807421d7` | public signing key |
| `.../ubuntu-noble-loong64-unrelated-keyring.gpg` | `22ec5fc294055a8aa11e070b0934351fcfe578a120a1015a8512250e479c8f9b` | unrelated negative key |
| `.../repo` | 46 MiB / 145 files | 140 debs + five dists indexes/signatures |
| `reports/work/m3-repo-provenance.tsv` | `87e5c731b67813905b00298b710ecbc738692652c789ccb59f85ce9ff9f4702c` | 140 package provenance |
| `reports/work/m3-signed-repo-files.sha256` | `6ec5de54170444bfe74dfca24fbccdec6126f9493cd49f9b2887f97fb4bf6907` | file manifest |
| `reports/work/m3-signed-repo-build.log` | `a7637ea1d3c1be353ef17bbebdeaf1dbba9241277e03395337a9ff5194f0de72` | final repo build/sign verification |

签名/公钥：

- main fingerprint `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`（UID `Ubuntu 24.04 LTS loong64 Local Archive Signing Key <local-archive@loong64.invalid>`）
- unrelated fingerprint `F937B797C58A41B4E53F821F9DDB20431872B382`
- private key home `.secrets/ubuntu-noble-loong64-archive-gnupg` (700; passphrase 600; gitignored)
- signature verification log `data/processed/ubuntu-noble-loong64-apt-repo/signature-verify.log` (Good signature both InRelease and Release.gpg)

### 6.2 T62 rootfs / QEMU / scripts

| 路径 | SHA256 / 大小 | 说明 |
|---|---:|---|
| `data/processed/m3-apt-repo-initramfs.cpio.gz` | `48096c44dd6a5de336ddb460968c8b70322db6aa94c6e074ff55f48d3b64ab93` / 116,476,545 B | final T62 test image |
| `data/processed/m3-apt-repo-rootfs/var/lib/dpkg/status` | `dfe105fac63feb41fac537d74fc96f45fe7bf287aa7cbaee8dcff4afe12ab87c` | 140 packages; same as T60 |
| `reports/work/m3-apt-repo-rootfs.log` | `bd5b76341916f9f7a4a9d8fbc7b8b7e38e7dfa176130052c372314e5025008fd` | final T62 rootfs build |
| `reports/work/m3-apt-repo-qemu.log` | `8bb7f520e767edba09a7efcd1c06cd84dc1a391ca029658d654e863cf73b9afc` | final QEMU PASS |
| `reports/work/m3-apt-repo-qemu-attempt1.log` | `7da110d3b935c8e271a01163ef8faf54d0ee0e8c19499bf8b52a25d1cda44a3f` | guest-clock failure evidence |
| `reports/work/m3-apt-repo-rootfs-attempt1.log` | `e896ec8ac2c7675de8aa54d2bcb34aec37a4635eb5f75fb855c9910ce6c794c7` | attempt1 rootfs log |
| `data/processed/m3-apt-repo-rootfs-attempt1` | directory | preserved failed attempt (guest clock) |
| `data/processed/m3-apt-repo-initramfs-attempt1.cpio.gz` | 116,475,516 B | preserved attempt1 image |
| `reports/work/m3-signed-repo-build-attempt1-m3labels.log` | — | initial M3-labelled draft log (old repo/key deleted) |

脚本：

| 脚本 | SHA256 | 用途 |
|---|---|---|
| `scripts/test/m3-build-signed-repo.sh` | `2e18bb38e297f1b99dd0be1f457adf94f59545624eb6521121819a4b6375491f` | repo build/copy/sign/verify |
| `scripts/test/m3-select-repo-packages.py` | `8842237ac61188ba301d8b275a6a1b54226a4d46954231e801b257463a790008` | 140-deb选包/provenance |
| `scripts/test/m3-apt-rootfs.sh` | `3d70169074f5ff0314a789d98744e6860c2240a9a3dcafc306cc29981d39b290` | T60 copy + repo/source/smoke |
| `scripts/test/m3-apt-smoke.sh` | `6e58bbeaae55362df74175df57632f5e926c164f10dee28a57a51e967db5b543` | apt/repo/stock chrony markers |
| `scripts/test/m3-apt-qemu.sh` | `e867b6a92fcd456829d402f17b9e030d8a74bad6a4eefc6139ac64f2e5ca036b` | QEMU runner + checks |

### 6.3 T60/T57/T48/T52 originals 校验

| 路径 | 当前 SHA256 |
|---|---|
| `data/processed/rootfs-m2-systemd-full-t60/var/lib/dpkg/status` | `dfe105fac63feb41fac537d74fc96f45fe7bf287aa7cbaee8dcff4afe12ab87c` |
| `data/processed/m2-systemd-full-t60-initramfs.cpio.gz` | `ad452161b7df5b9be4d5540a4377db8711c2e2712c864bc35183c4cb628c0b81` |
| `data/processed/rootfs-m2-systemd-t48-dashpie/var/lib/dpkg/status` | `4ba296a12e83763a00fc204323ae82444de384fbf857e5aa91f332ffe1ead3f6` |
| `data/processed/m2-systemd-dashpie-initramfs.cpio.gz` | `1c434d2729036ba06360d3cde41efa7bbfb4da750b508d9c028c291226d33a4c` |
| `data/processed/m2-systemd-t52-initramfs.cpio.gz` | `6fef54ad2e7f1532888c8521d4f824e02a1698e8c38f8f39853de6aaa06955cc` |
| `data/processed/m2-apt-chrony-t48-rootfs/var/lib/dpkg/status` | `bebe3fbd1f3cc5eee1cf50ec6385eba101f417390c18e0cc2241fbb5333c72ef` |

- T57 rootfs/initramfs、T59 debs、T61 artifacts、T53/T58 sysroot/shlibs、T42/T48/T55/T57/T60 均未修改；T59 与 T61 未在 T62 运行/写入。
- T61 UEFI host testing / T63 release naming 为其他 agent 范围；未重叠。

## 7. 剩余 blocker / 不声明完整 M3/formal M4c 的理由

1. **Clean rebuild without `-d` 未完成**：T62 只是从既有 deb 组装 repo 和做 apt 测试；T59 systemd full、T57 dash 等既有构建使用 `dpkg-buildpackage -d` 跳过 build-dep 检查（T59 日志见 T60 report），大量早期的 T42/T48/T52/T55/T57/T60 base 也是 bootstrap 构建；未做 clean-build farm / 无 `-d` 的全量重建。这是最重要的 blocker。
2. **Sources 索引缺失**：repo 是 binary-only，未生成 `Sources`/`Sources.gz`；没有 source pool 完整性。
3. **Key management/trust 未生产化**：本地 RSA key 的 passphrase 文件保存在 `.secrets`，无 HSM/secure element、无 key revocation/rotation 分发、无远程服务器/HTTPS、没有 Ubuntu archive 级别的信任作用域；当前 key 仅作为本地测试 archive key，`Origin: Ubuntu` metadata 不表示它是 Canonical 官方签名。
4. **Repo/release 可复现性未完成**：key 生成随机、签名时间、`Release` Date、Gzip/signature 时间等未做 reproducible pipeline/固定快照；无 Valid-Until、Acquire-By-Hash、snapshot 管理。
5. **T60 包集缺口**：T60 140 包不含 `systemd-ukify`（T60 报告：缺 python3/python3-pefile），T59 27 deb 中的 4 个（standalone-sysusers、standalone-tmpfiles、timesyncd、ukify）未进入 closure；repo 也相应不含。正式 repo 若要完整 full/UEFI 集合需先补齐该依赖/包。
6. **bootstrap/earlier runtime artifacts remain**：全部 140 是既有 workspace builds（T62 未重编译）：38 m1-base、60 T48 closure、T46/T52 helpers、23 T59 systemd、7 T53/T58 runtime、T57 dash；无直接外部 Debian/Loongnix archive 纳入，但 clean-build/独立 source provenance 尚不足。
7. **10 个 maintainer 字段来自 upstream Debian/Canonical**（见 §2.2）；若 formal Ubuntu-style repository 要求统一 Maintainer 字段，需要重写 control/repack。
8. **Guest 时钟/APT date**：本地 QEMU LoongArch RTC 默认 2026-10-15，而 Release Date 为 2026-12-27；T62 smoke 在 apt 前将 guest clock 设为 2026-12-28，未关闭 apt date check。Host 最终验证应使用 T62 image/smoke 或确保 guest 时间晚于 Release/key 创建时间。
9. **仅做了 wrong-key 负向测试**：未单独做 unsigned-repo 测试；wrong-key 已被强制拒绝（rc=100 + NO_PUBKEY + not signed）。
10. **Host 最终 QEMU 未执行**；本地 x86 QEMU 9.1 TCG 通过，lead 还需在 Loongson host 上做最终验收。
11. **T62 仅验证一个包（chrony）的 repo reinstall**；未逐个从 repo 重装全部 140 包；apt 解析/数据库验证覆盖了目标包与整体 dpkg DB/audit。
12. **T60/T69 之外**：T61 UEFI boot 与 T62 apt repo 相互独立；T61 是 host UEFI 测试路径，不在本报告中宣称已通过。

**结论边界**：T62 的第一里程碑目标——本地 signed apt repo + signature enforcement + apt-from-repo update/reinstall/negative test——在本地 QEMU 9.1 TCG 中通过；但 **clean-build、Sources、生产 key/trust、reproducibility 等完整 M3/formal M4c 条件未满足**，不应把本报告外推为 formal M4c 或完整 M3。

## 8. 快速路径

- 最终 repo：`data/processed/ubuntu-noble-loong64-apt-repo`
- T62 rootfs：`data/processed/m3-apt-repo-rootfs`
- T62 最终 image：`data/processed/m3-apt-repo-initramfs.cpio.gz`
- Repo/密钥验证：`data/processed/ubuntu-noble-loong64-apt-repo/signature-verify.log`、`.../SHA256SUMS`
- Provenance：`reports/work/m3-repo-provenance.tsv`
- Repo build/sign log：`reports/work/m3-signed-repo-build.log`
- Rootfs build log：`reports/work/m3-apt-repo-rootfs.log`
- QEMU 最终 log：`reports/work/m3-apt-repo-qemu.log`
- Attempt1 失败 log：`reports/work/m3-apt-repo-qemu-attempt1.log`、`...-rootfs-attempt1.log`
- 脚本：`scripts/test/m3-build-signed-repo.sh`、`m3-select-repo-packages.py`、`m3-apt-rootfs.sh`、`m3-apt-smoke.sh`、`m3-apt-qemu.sh`
- 私钥/口令：`.secrets/ubuntu-noble-loong64-archive-gnupg/`（gitignored；不要打印或分发）
