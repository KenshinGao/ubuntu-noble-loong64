# M2 apt/gpgv dpkg 安装闭包验证报告（T42）

- 日期：2026-12-27（Asia/Shanghai）
- Owner：`qa-dpkg`（subagent of `lead`）
- 工作区：`/data/dsh/ubuntu-loongarch64`
- 范围：在隔离的 staging rootfs 中以真实 `dpkg` 数据库安装 apt 2.8.4 / gpgv 2.4.4 / ubuntu-keyring / gcc-14 运行时及其最小闭包；本地 qemu-user 与 QEMU 9.1 TCG 验证；并在 T41 helper 闭包可用后尝试合并 chrony/helper。
- **最终状态：apt/gpgv 闭包 PASS；merged chrony/helper dpkg 闭包 BLOCKED，不能计为通过（T47/T48 后续）。**

## 0. 结论摘要

| 项目 | 结果 | 关键证据 |
|---|---|---|
| apt/gpgv 安装闭包（66 包 / 11 层） | **PASS** | 11 层 `dpkg -i` 全部 rc=0；66/66 installed；最终 `dpkg --audit` / `dpkg -C` 干净；`M2_APT_VERIFY_OK` |
| 真实 dpkg 数据库（隔离 rootfs） | **PASS** | `data/processed/m2-apt-rootfs/var/lib/dpkg/status` 61,064 B，66 个包全部 `install ok installed` |
| qemu-user 内分层安装 | **PASS** | `reports/work/m2-apt-qemu-user-install.log`：`M2_APT_INSTALL_FAILURES=0`，`M2_APT_INSTALL_OK` |
| QEMU 9.1.0 TCG 已安装 rootfs 验证 | **PASS** | `reports/work/m2-apt-qemu-tcg.log`：`M2_APT_VERIFY_OK`，`M2_APT_QEMU_TCG_OK` |
| QEMU 9.1.0 TCG fresh-install 启动安装 | **PASS** | `reports/work/m2-apt-qemu-tcg-fresh.log`：`M2_APT_FRESH_INSTALL_OK`，`M2_APT_QEMU_TCG_OK`，38 s |
| ELF NEEDED 闭包检查 | **PASS** | 66 包 573 个 ELF、1103 个 soname，**0 unresolved NEEDED** |
| merged chrony/helper（92 包 / 13 层）dpkg 安装尝试 | **BLOCKED（不是 PASS）** | layer 13 `chrony.postinst` 的 `adduser ... _chrony` 调用 `/bin/chfn`，因缺 `libpam-runtime` 的 common PAM 配置而失败；91/92 installed，chrony half-configured |
| chrony merged initramfs | **未产生** | 未构建 `m2-apt-chrony-*.cpio.gz`；失败 rootfs 保留供诊断 |
| M1/M2 原始 rootfs/initramfs | **未改动** | 哈希见 §5 |

**关于 chrony 的最新 T47/T48 状态**：lead 已通知由 `m2-chrony-runtime` 执行 T47，构建 `libpam-runtime`（pam 1.5.3-5ubuntu5.7，all）并核对 `login`/`bsdutils`/`logger` artifacts。本报告初稿核对时（2026-12-27 19:06 +08:00）`libpam-runtime` 尚未出现；定稿核对时（19:11）已在 `data/processed/w3-build/pam/libpam-runtime_1.5.3-5ubuntu5.7_all.deb`（146,728 B，SHA256 `59301e1b90bf4ec62d2530a47518b1fe7c575004bc1f14b52b7ae7e266a35bbd`）出现。**T48 尚未执行，merged chrony 闭包仍未通过（BLOCKED）**。**不要将本报告中的 merged 尝试标记为 PASS，也不存在可交付的 chrony initramfs。**

---

## 1. apt/gpgv PASS 交付物与精确哈希

以下路径均相对于工作区 `/data/dsh/ubuntu-loongarch64`。

### 1.1 rootfs / initramfs / 静态 init

| 路径 | 大小 | SHA256 | 说明 |
|---|---:|---|---|
| `data/processed/m2-apt-rootfs` | 97 MiB | 目录 | 已安装 66 包的真实 dpkg DB staging rootfs；无 `m2-debs`、无 `qemu-loongarch64-static`；含 `/etc/m2-apt-install-manifest.csv`、`/etc/m2-apt-expected.tsv`、`/m2-apt-verify.sh`、静态 `/init` |
| `data/processed/m2-apt-rootfs/var/lib/dpkg/status` | 61,064 B | `0aceed4a1132b45b42e82089a7b570818e8b5163e1c625f103949a8cf6aff8be` | 66 个包，全部 `install ok installed` |
| `data/processed/m2-apt-initramfs.cpio.gz` | 36,325,738 B | `42cd3599657aa799840aea53f106f7a46996ca74f406091ee149ffcd3b037c0a` | 已安装 rootfs 的 QEMU 验证 initramfs |
| `data/processed/m2-apt-fresh-initramfs.cpio.gz` | 50,446,740 B | `5e6e0159d42006b0ab1fb7ca86e05b23c1a62601966212575a30f439fd548ee3` | 从空 dpkg DB 的 base rootfs + 66 个 deb 启动，安装后验证的 fresh-initramfs |
| `data/processed/m2-apt-init` | 606,040 B | `215e91f199c6ff301fbd44520f08c60fbdbfaf23631d0827b8166698360360f8` | 静态 LoongArch `/init`（两个 initramfs 共用） |

rootfs 内部元数据校验（来自安装日志）：
- `/etc/m2-apt-install-manifest.csv` SHA256 = `e8762d7ee71c455678e1669517dedefecacbdb3ef12d5ee537be5fcbc609ab35`
- `/etc/m2-apt-expected.tsv` SHA256 = `6af102d5ca4bc4aaad04345c0878e71c64bc94f1c54a878544ef4f6747b525cf`

### 1.2 计划/审计文件

| 路径 | SHA256 | 内容 |
|---|---|---|
| `reports/work/m2-apt-install-manifest.csv` | `e8762d7ee71c455678e1669517dedefecacbdb3ef12d5ee537be5fcbc609ab35` | 66 行；layer、version、arch、deb_path、Pre-Depends、Depends、依赖理由、origin |
| `reports/work/m2-apt-install-layers.tsv` | `4db4410f98636f1a5d09419fe8e3c37613ef83180bd83f218730296740bc3dab` | 11 层，layer/package/deb 路径，安装脚本输入 |
| `reports/work/m2-apt-closure-audit.log` | `8516019e06489894977ca19c790ca40f658b15d759a8c25ca0c2baab64509d0c` | 闭包求解审计：66 包、0 missing、0 version failure、0 conflict |
| `reports/work/m2-apt-installed-audit.log` | `eb900ce9acd50b581a119df27b8c93a5ab86313cd64d4805c39a5f9864b80ec8` | 真实 status 对照 + ELF NEEDED 扫描 |

### 1.3 日志

| 路径 | SHA256 | 说明 |
|---|---|---|
| `reports/work/m2-apt-qemu-user-install.log` | `701f500d297c5c676993ae017a355e894db16ce2d454e2c4cf9519b4c2cc05b1` | 11 层 qemu-user dpkg 安装；各层 rc/audit/installed count；verifier 输出 |
| `reports/work/m2-apt-initramfs.log` | `de8f6824b57846e08758ed3208ab8bd2b708aa720218f08211de42aac7344cbf` | 已安装 rootfs 验证 initramfs 构建日志 |
| `reports/work/m2-apt-fresh-initramfs.log` | `333eb5410bd1cce9428199f09300415ee22afa3d2fcd6e89737795f693a96f9f` | fresh-install initramfs 构建日志 |
| `reports/work/m2-apt-qemu-tcg.log` | `999675f9c118e538733611177df11833a3c1601180083914cc641f419420115e` | QEMU 9.1.0 TCG 验证已安装 rootfs（13 s） |
| `reports/work/m2-apt-qemu-tcg-fresh.log` | `82e42dc28e79e9b65a59d1add9b2ffce0a2755982c59d3b9ae5ab55f4aa6dbaa` | QEMU 9.1.0 TCG fresh 安装 + 验证（38 s） |

### 1.4 脚本（`scripts/test/`）

| 脚本 | SHA256 | 用途 |
|---|---|---|
| `m2-apt-plan.py` | `f4c7d99c93b28e4f8539e8d615e7c2f88882d4644412f424e0344ca7cea36b0f` | 求解闭包/分层；默认 apt/gpgv；`--extended` 追加 T41 chrony/helper 包集 |
| `m2-apt-install-rootfs.sh` | `4ffd565f6c65fce59829ac738d6f08f6f55f71ac01e50ee987dc85e323c8aaca` | qemu-user chroot 内分层 `dpkg -i`；成功后可移除临时 debs/static qemu |
| `m2-apt-verify.sh` | `aca05e7b9b37cfa9b7f806cf444aefa1e656ad54f40ecf28e4c92e860641b82b` | apt/gpgv 目标侧 verifier（包清单、版本、audit、版本命令、keyring、用户、dpkg audit/C、apt-cache policy） |
| `m2-apt-init.c` | `74db3aa9f4d84e69ba22f0ab2a201d1a8fe02315b23340128a477d99e3a4a907` | 静态 `/init`；挂载伪文件系统、运行 `/m2-apt-verify.sh`、打 marker |
| `build-m2-apt-initramfs.sh` | `c0621ed14af58755ade366f021038d740aff5b18a6c68e15b1fd2e78d55a6e2a` | 从已安装 staging rootfs 构建验证 initramfs |
| `build-m2-apt-fresh-initramfs.sh` | `b3f6e574e0e140a5b712d04e8ac03c442258f3de8abf1f0b4b860facce6082fd` | 从 base rootfs + 全部 deb 构建 fresh-install initramfs |
| `m2-apt-guest-install.sh` | `9b767bf3b7bc6d6e04180b718ef414eef86bcd18b6f52852360386a7168752e1` | fresh-initramfs 内的 POSIX guest 安装器；按层安装 |
| `m2-apt-fresh-wrapper.sh` | `bf18401cbfbf19aee407d7c9bfdad5cc25d7c31fa982dcebb74cb95de4d1f5ba` | fresh-initramfs 的 `/m2-apt-verify.sh` 包装器（先安装，再调用真实 verifier） |
| `m2-apt-qemu-tcg.sh` | `0dce590a2390072b850357856bc546c96594435e98db5a0df5b519c9dc061d33` | 本地 QEMU 9.1 TCG 运行与 marker 检测（支持 `INITRAMFS`/`LOG` 覆盖） |
| `m2-apt-installed-audit.py` | `2dd80f6979684437fa217ab77469931b1cec3438fd7e1245e5e737e0607f589d` | status/version/package-file/ELF NEEDED 审计（路径可用 `M2_APT_*` 环境变量覆盖） |
| `m2-apt-chrony-verify.sh` | `07e3aaac0cbeb9613e15852ea7d13ec53fa42b7077e58008a780a6a728c7506c` | 扩展 verifier：extra 检查 chronyd/chronyc/perl/ip、adduser/passwd/ucf/debconf/init-system-helpers、`_chrony` 用户/组、Perl 模块、chrony 配置、`chronyd -p` |

### 1.5 闭包/安装方法摘要

- 复用 M1 的 38 包基础层（`manifests/w3-dpkg-install-manifest.csv`，layer 1..5），加入 apt/gpgv 目标与其依赖的 28 个新包（layer 6..11）。
- 目标包：`apt`, `libapt-pkg6.0t64`, `apt-utils`, `libapt-pkg-dev`, `gpgv`, `ubuntu-keyring`, `gcc-14-base`, `libgcc-s1`, `libstdc++6`。
- 新包 28 个：`gcc-14-base`, `ubuntu-keyring`, `libffi8`, `libgmp10`, `libgpg-error0`, `libnettle8t64`, `libtasn1-6`, `libunistring5`, `zlib1g`, `liblz4-1`, `libxxhash0`, `libdb5.3t64`, `libudev1`, `libnpth0t64`, `libgcc-s1`, `libgcrypt20`, `libhogweed6t64`, `libidn2-0`, `libp11-kit0`, `libassuan0`, `libstdc++6`, `libgnutls30t64`, `libsystemd0`, `gpgv`, `libapt-pkg6.0t64`, `apt`, `libapt-pkg-dev`, `apt-utils`。完整版本和 deb 路径见 manifest。
- 分层：
  - L1=1，L2=18，L3=5，L4=3，L5=11；L6=14，L7=6，L8=4，L9=1，L10=2，L11=1（总 66）。
  - L6：`gcc-14-base, ubuntu-keyring, libffi8, libgmp10, libgpg-error0, libnettle8t64, libtasn1-6, libunistring5, zlib1g, liblz4-1, libxxhash0, libdb5.3t64, libudev1, libnpth0t64`
  - L7：`libgcc-s1, libgcrypt20, libhogweed6t64, libidn2-0, libp11-kit0, libassuan0`
  - L8：`libstdc++6, libgnutls30t64, libsystemd0, gpgv`
  - L9：`libapt-pkg6.0t64`
  - L10：`apt, libapt-pkg-dev`
  - L11：`apt-utils`
- 约束校验：0 missing dependency alternatives、0 version failures、0 conflicts/breaks against selected set。未使用 `--force-depends` 或 `--force-architecture`。
- 安装命令：在 qemu-user chroot 内执行目标 `/usr/bin/dpkg --force-confdef --force-confold -i <layer debs>`；仅使用 conffile 策略（因基础 rootfs 预置 `/etc/ld.so.conf`），stdin 重定向 `/dev/null`，`DEBIAN_FRONTEND=noninteractive`、`LC_ALL=C`、`PAGER=cat`。
- 真实 dpkg 数据库由安装创建；根文件系统源为 `data/processed/rootfs-w3-boot`（只读复制），未修改源。
- 安装完成后移除了 rootfs 内 `/m2-debs` 与临时 `qemu-loongarch64-static`，保留 DB、manifest、expected 与 verifier。

### 1.6 QEMU 9.1 TCG 本地验证

- QEMU：`data/processed/qemu-9.1-install/bin/qemu-system-loongarch64`，`QEMU emulator version 9.1.0`。
- Kernel：`data/processed/kernel-build/main-linux-m1/linux-6.8.0-163/build-loong64-draft/vmlinux`，SHA256 `60232e5fea9c0bfc770d0cdbe78a5ea4f82592a9bf467dc5649e1c6d5a2290ee`；启动日志为 Linux 6.8.12。
- 命令参数：`-machine virt -accel tcg -cpu la464 -m 1024 -smp 1 -append "console=ttyS0 rdinit=/init panic=-1" -nographic -no-reboot`，timeout 300 s。
- **已安装 rootfs 验证**（`m2-apt-initramfs.cpio.gz`）：13 s，`M2_APT_VM_INIT_START`→`M2_APT_VERIFY_OK`→`M2_APT_VM_INIT_TEST_EXIT=0`→`M2_APT_VM_INIT_DONE`；harness 输出 `M2_APT_QEMU_TCG_OK`。
- **fresh-install**（`m2-apt-fresh-initramfs.cpio.gz`）：38 s，空 dpkg DB 启动后 11 层全部 rc=0，`M2_APT_FRESH_INSTALL_OK`，随后 `M2_APT_VERIFY_OK`、`M2_APT_VM_INIT_TEST_EXIT=0`、`M2_APT_VM_INIT_DONE`、`M2_APT_QEMU_TCG_OK`。
- QEMU fresh 的安装层计数：1→19→24→27→38→52→58→62→63→65→66（与 qemu-user 一致）。

---

## 2. apt/gpgv 验证结果（PASS）

### 2.1 分层安装结果

来自 `reports/work/m2-apt-qemu-user-install.log`：

| Layer | 数量 | 安装后累计 | dpkg rc | layer audit |
|---:|---:|---:|---:|---|
| 1 | 1 | 1 | 0 | clean |
| 2 | 18 | 19 | 0 | clean |
| 3 | 5 | 24 | 0 | clean |
| 4 | 3 | 27 | 0 | clean |
| 5 | 11 | 38 | 0 | clean |
| 6 | 14 | 52 | 0 | clean |
| 7 | 6 | 58 | 0 | clean |
| 8 | 4 | 62 | 0 | clean |
| 9 | 1 | 63 | 0 | clean |
| 10 | 2 | 65 | 0 | clean |
| 11 | 1 | 66 | 0 | clean |

最终：`M2_APT_EXPECTED_PACKAGES=66`、`M2_APT_INSTALLED_PACKAGES=66`、`M2_APT_VERIFY_FAILURES=0`、`M2_APT_VERIFY_OK`、`M2_APT_QEMU_USER_VERIFY_RC=0`、`M2_APT_INSTALL_FAILURES=0`、`M2_APT_INSTALL_OK`。状态文件 61,064 B。

### 2.2 版本与关键运行检查

目标 rootfs 内实际版本（verifier 输出）：

| 命令/包 | 输出/版本 |
|---|---|
| `dpkg --version` | Debian 'dpkg' package management program version `1.22.6` (loong64)（安装包版本 `1.22.6ubuntu6.7`） |
| `apt --version` | `apt 2.8.4 (loong64)` |
| `apt-cache --version` | `apt 2.8.4 (loong64)` |
| `apt-get --version` | `apt 2.8.4 (loong64)` |
| `gpgv --version` | `gpgv (GnuPG) 2.4.4` |
| `apt-cache policy apt` | `Installed: 2.8.4ubuntu0.1`（来自 `/var/lib/dpkg/status`；无 apt lists） |
| `_apt` 用户 | `getent passwd _apt` 成功（在基础 rootfs 已存在，apt postinst 不会调用 adduser） |
| keyring | `/usr/share/keyrings/ubuntu-archive-keyring.gpg`、`/etc/apt/trusted.gpg.d/ubuntu-keyring-2018-archive.gpg` 存在 |
| 其他 | `dpkg --print-architecture`=`loong64`；`dpkg --audit`、`dpkg -C` 均无输出且 rc=0 |

与 apt/gpgv 直接相关的关键包版本：`libapt-pkg6.0t64=2.8.4ubuntu0.1`、`ubuntu-keyring=2023.11.28.1`、`gcc-14-base/libgcc-s1/libstdc++6=14.2.0-4ubuntu2~24.04.2`、`libgnutls30t64=3.8.3-1.1ubuntu3.6`、`libsystemd0=255.4-1ubuntu8.19`。完整版本以 manifest/status 为准。

### 2.3 dpkg/文件/ELF 审计

- `reports/work/m2-apt-installed-audit.log`：
  - manifest 66 包；status 66 包；缺失包 0、额外包 0、状态不满足 0、版本不一致 0。
  - 包文件清单 2,433 条，实际存在 2,429 条；缺失 4 条均为 **dangling documentation symlink**（不是运行库）：
    - `base-files`: `usr/share/doc/base-files/FAQ -> README`（README 目标缺失）
    - `bzip2`: `usr/share/man/man1/bunzip2.1.gz`、`bzcat.1.gz`、`bzip2recover.1.gz`（目标 `bzip2.1.gz` 缺失）
  - 扫描 573 个 ELF 文件、1,103 个 soname，**unresolved NEEDED = 0**。
  - `gpgv` 的 control 与 NEEDED 均不要求 `libksba8`；本闭包未包含 `libksba8`，ELF 扫描无缺口。
  - `libseccomp2` 不在 apt/gpgv 闭包中（未被 control/NEEDED 需要）。
- `dpkg --audit`/`dpkg -C` 均干净，说明没有 unpacked/half-configured/broken 包。

### 2.4 非致命告警（保留说明）

- L1 `libc6.postinst: which: not found`（debianutils 尚未安装，L2 后才提供 `which`；不影响 libc6 配置）。
- L2/L3/base apt 的 postinst 出现 `deb-systemd-helper: not found`（base-files/dpkg/apt 多次）：apt/gpgv 闭包未包含 `init-system-helpers`/perl-base，因此该 helper 缺失；相关脚本均非致命，安装与 verifier 通过。这是 helper 集成层面的已知缺口，不是 apt Depends 缺口。
- update-alternatives 告警：`/usr/share/man/man7/bash-builtins.7.gz` 不存在；`rmt.8.gz` 的关联文件缺失（文档级别）。
- apt Recommends 的 `ca-certificates` 未安装（不是 hard Depends）；未做 apt-get update/install 网络测试。
- 扩展尝试中（见 §3）helper 包已包含；T48 若成功则 apt postinst 可调用 `deb-systemd-helper`，但在 base 层安装顺序中 base-files/dpkg 仍会早于 init-system-helpers。

---

## 3. merged chrony/helper 闭包尝试（BLOCKED，不是 PASS）

### 3.1 T41 上下文与 92 包计划

- T41（`m2-chrony-runtime`）在 2026-12-27 18:50 完成 helper 构建，产物/report 为 `reports/work/m2-closure-deps-report.md`、`m2-closure-deps-manifest.tsv` 等；T41 的 chrony runtime rootfs 是 `dpkg-deb -x` 解包，不含真实 dpkg 数据库，也没有执行 chrony 的 `postinst`。
- 我们在 T42 中把 T41 已 staged 的 45 包集合（34 个 chrony runtime staging + 11 个 closure overlay，无重叠，共 45 个）与当前 apt/gpgv 闭包合并；相对 66 包闭包新增 26 个：
  `adduser, chrony, debconf, init-system-helpers, iproute2, libaudit-common, libaudit1, libbsd0, libcap-ng0, libedit2, libevent-2.1-7t64, libgnutls-dane0t64, libmnl0, libpam-modules, libpam-modules-bin, libpam0g, libseccomp2, libssl3t64, libunbound8, passwd, perl-base, sensible-utils, sysvinit-utils, tzdata, tzdata-legacy, ucf`。
- 合计 92 包（38 M1 基础 + 54 新包），13 层：L1=1, L2=18, L3=5, L4=3, L5=11, L6=24, L7=11, L8=8, L9=4, L10=3, L11=2, L12=1, L13=1。
- 包级求解结果：**0 missing / 0 version failures / 0 conflicts/breaks**；与 T41 staging 的版本逐项一致（无 VERSION_DIFF）。9 个 apt/gpgv 根 + 26 个扩展根共 35 个 roots，实际解析为上述 92 包。
- 增加了 control 字段未声明的运行前置约束（仅影响层，不改变依赖闭包）：
  - `perl-base` 先于 `debconf`、`adduser`、`ucf`、`init-system-helpers`（这些包的 Perl 脚本需要 `/usr/bin/perl`）；
  - `init-system-helpers` 先于 `apt`（apt postinst 调用 `deb-systemd-helper`）。
- 计划/审计文件（均为失败尝试证据，未标记 PASS）：
  - `reports/work/m2-apt-chrony-install-manifest.csv` SHA256 `32dcb3212f1118b7fbada36855cb03798e0145e9d7447c5a690e2e9dc990a225`
  - `reports/work/m2-apt-chrony-install-layers.tsv` SHA256 `79fd691a7fb4bf853668da4061556e73a7ec2512745a35b76ed29ca1f1a464de`
  - `reports/work/m2-apt-chrony-closure-audit.log` SHA256 `9715ccb96a4409d813278895d709a628a804b61b9d2c772f6bf9886dc199ba52`

### 3.2 安装结果：91/92，layer 13 chrony postinst 失败

- qemu-user 安装日志：`reports/work/m2-apt-chrony-qemu-user-install.log` SHA256 `49d018fc36208fe8ee9ad9b8a54668d86028ace892f3e1a5882aaf4106c1d958`。
- L1–L12 全部 `M2_APT_LAYER_RC rc=0`、layer audit clean；累计到 91 包。
- L13 仅 chrony：`M2_APT_LAYER_RC layer=13 rc=1`，`dpkg` 报 chrony post-installation script 失败，exit status **82**；`dpkg --audit`/`dpkg -C` 报 chrony half-configured；`M2_APT_INSTALLED_PACKAGES=91`（expected 92）。
- 关键日志：
  ```
  useradd: Warning: missing or non-executable shell '/usr/sbin/nologin'
  chfn: PAM: Critical error - immediate abort
  fatal: `/bin/chfn -f Chrony daemon _chrony' returned error code 1. Exiting.
  Can't exec "logger": No such file or directory at /usr/share/perl5/Debian/AdduserLogging.pm line 123.
  dpkg: error processing package chrony (--install):
   installed chrony package post-installation script subprocess returned error exit status 82
  ```
- 后果：chrony 处于 `install ok half-configured`；`dpkg --audit`/`dpkg -C` 非空；`/etc/chrony/chrony.conf` 未生成；`chronyd -p` 失败；其余 91 包 installed。
- 失败 rootfs 保留：`data/processed/m2-apt-chrony-rootfs`（162 MiB，保留 `/m2-debs` 与 `qemu-loongarch64-static` 供诊断；**不可作为 PASS 交付/启动**）。
  - status：90,621 B，SHA256 `679740d108805d88e4ee13a58514fa0aa1b1ed186e6760ee2617e2eb40e4b91b`；status 有 92 个 Package 条目，但安装完成计数为 91。
- 修正后的独立 verifier 日志：`reports/work/m2-apt-chrony-failed-verify.log` SHA256 `fa2f2013b12843e006421f74d08b94121f39fd5ed5fa819d6ab03ca6ea56420c`（原安装日志中的 verifier 含一个 `perl -v` 首行为空的误报；修正为 `perl -V:version` 后重跑）。真实失败为 6 项：
  - `dpkg_audit`、`dpkg_clean`（chrony half-configured）
  - `package_count`（expected 92 / installed 91）
  - `package_versions`（chrony 状态非 `install ok installed`）
  - `file_chrony_config`（`/etc/chrony/chrony.conf` 缺失）
  - `chronyd_print_config`（`chronyd -p` 失败）
  - 通过项包括 chronyd/chronyc 版本、Perl、iproute2、`_chrony` 用户/组、`Debian::AdduserCommon`、helper 可执行文件、`_apt`、apt/gpgv 版本、apt-cache policy 等；92 预期包中 91 installed。
- 未构建 `m2-apt-chrony-*.cpio.gz`；没有 chrony initramfs 可交付。

### 3.3 根因与精确剩余 overlay 项

根因链条：
1. `chrony.postinst` 在 configure 阶段执行 `adduser --system --group --quiet --comment "Chrony daemon" --home /var/lib/chrony --no-create-home _chrony`。
2. `adduser` 在 `--comment` 场景调用 `/bin/chfn -f "Chrony daemon" _chrony`。
3. 目标 `/etc/pam.d/chfn`（来自 `passwd` 包）包含：
   ```
   @include common-auth
   @include common-account
   @include common-session
   ```
   这些 `common-*` 由 **`libpam-runtime`** 提供：该包自带 `/usr/share/pam/common-*` 模板，postinst 运行 `pam-auth-update` 生成 `/etc/pam.d/common-*`；T41 的 `reports/work/m2-closure-deps-report.md` 说明 T41 时 `libpam-runtime` 1.5.3-5ubuntu5.7 (all) 未构建（不是 `passwd` 的 declared Depends）。缺少这些 include 导致 `chfn` 立即 PAM critical abort，进而 `adduser` 退出、chrony postinst 失败。
4. `/usr/sbin/nologin` 由 `login` 包提供（`login_4.13+dfsg1-4ubuntu3.4_loong64.deb` 已构建，当前闭包未包含）；`useradd` 仅告警，不是致命原因，但应在完整 helper 闭包中包含 `login`。`login` 的 Pre-Depends 包含 `libpam-runtime`。
5. `logger` 由 `bsdutils` 包提供（`bsdutils_2.39.3-9ubuntu6.7_loong64.deb`，实际版本 `1:2.39.3-9ubuntu6.7`，已构建于 `data/processed/w3-build/util-linux/`）。`logger` 缺失只导致 adduser syslog 告警，不是致命原因；为干净运行建议包含 `bsdutils`。`util-linux` 包也已构建，但 `logger` 不在其中，T47 决定是否需要 `util-linux`（例如其他 runtime 用途）。

初稿/定稿核对时（2026-12-27 19:06 / 19:11 +08:00）的 artifact 状态：
- `libpam-runtime_1.5.3-5ubuntu5.7_all.deb`：19:06 初查尚未找到；19:11 定稿核对时已在 `data/processed/w3-build/pam/libpam-runtime_1.5.3-5ubuntu5.7_all.deb` 出现（146,728 B，SHA256 `59301e1b90bf4ec62d2530a47518b1fe7c575004bc1f14b52b7ae7e266a35bbd`，all，依赖 `debconf` + `libpam-modules`）。T48 尚未重跑。
- `data/processed/w3-build/shadow/login_4.13+dfsg1-4ubuntu3.4_loong64.deb`：已存在（provides `/usr/sbin/nologin`；Pre-Depends 包含 `libpam-runtime`）。
- `data/processed/w3-build/util-linux/bsdutils_2.39.3-9ubuntu6.7_loong64.deb`：已存在（provides `/usr/bin/logger`；实际版本 `1:2.39.3-9ubuntu6.7`）。
- `data/processed/w3-build/util-linux/util-linux_2.39.3-9ubuntu6.7_loong64.deb`：已存在（非 logger provider）。
- 这些文件均只读检查，本任务未修改。

**结论：merged chrony/helper dpkg 闭包目前是 BLOCKED，不是 PASS；在 T48 重跑成功前，不要使用 `data/processed/m2-apt-chrony-rootfs`，也没有 chrony initramfs 可供 host 启动。**

### 3.4 T47/T48 重跑计划（尚未执行）

T47（由 `m2-chrony-runtime` 执行）交付/核对状态（定稿时）：
- `libpam-runtime_1.5.3-5ubuntu5.7_all.deb`（必须，提供 `/usr/share/pam/common-*` 并由 postinst `pam-auth-update` 生成 `/etc/pam.d/common-*`）：**19:11 已出现**，见 §3.3。
- `login_4.13+dfsg1-4ubuntu3.4_loong64.deb`（提供 `/usr/sbin/nologin`；已有构建，Pre-Depends 需要 `libpam-runtime`）：已存在。
- `bsdutils_2.39.3-9ubuntu6.7_loong64.deb`（提供 `/usr/bin/logger`；已有构建，非致命但建议纳入）：已存在；`util-linux` 是否纳入由 T47/T48 判定。

T48 重跑前置动作（**先保留当前全部失败证据，不得覆盖**）：
1. 在追加 roots 前，复制当前扩展证据（建议放到 `reports/work/t42-blocked/`）：
   - `m2-apt-chrony-install-manifest.csv`
   - `m2-apt-chrony-install-layers.tsv`
   - `m2-apt-chrony-closure-audit.log`
   - `m2-apt-chrony-qemu-user-install.log`
   - `m2-apt-chrony-failed-verify.log`
2. 保留失败 rootfs：在当前路径被重新使用时，先把 `data/processed/m2-apt-chrony-rootfs` 移到 `data/processed/m2-apt-chrony-rootfs-t42-blocked`（或新任务使用新路径），不要 `rm`，不要直接以 `RESET_ROOTFS=1` 覆盖原失败 rootfs。
3. 在 `scripts/test/m2-apt-plan.py` 的 `EXTRA_ROOTS` 增加（以 T47 实际产物为准）：
   - `libpam-runtime`
   - `login`
   - `bsdutils`（若 T47 认定需要 `util-linux`，同时加入）
4. 重新求解（预期包数会从 92 增加，不再固定为 92；以新的 solver 输出为准）：
   ```bash
   python3 scripts/test/m2-apt-plan.py --extended
   ```
5. 新 rootfs 上重跑 qemu-user 安装（`m2-apt-chrony-rootfs` 为新的空/可复制目标；若已把失败 rootfs 移走，可直接运行）：
   ```bash
   ROOTFS=$PWD/data/processed/m2-apt-chrony-rootfs \
   MANIFEST=$PWD/reports/work/m2-apt-chrony-install-manifest.csv \
   VERIFY=$PWD/scripts/test/m2-apt-chrony-verify.sh \
   LOG=$PWD/reports/work/m2-apt-chrony-t48-qemu-user-install.log \
   ./scripts/test/m2-apt-install-rootfs.sh
   ```
6. 安装后审计：
   ```bash
   M2_APT_MANIFEST=$PWD/reports/work/m2-apt-chrony-install-manifest.csv \
   M2_APT_ROOTFS=$PWD/data/processed/m2-apt-chrony-rootfs \
   M2_APT_AUDIT_OUT=$PWD/reports/work/m2-apt-chrony-t48-installed-audit.log \
   python3 scripts/test/m2-apt-installed-audit.py
   ```
7. 仅当安装和扩展 verifier 全部通过后，再生成/验证 chrony 镜像（当前未生成）：
   ```bash
   ROOTFS=$PWD/data/processed/m2-apt-chrony-rootfs \
   VERIFY=$PWD/scripts/test/m2-apt-chrony-verify.sh \
   OUT=$PWD/data/processed/m2-apt-chrony-t48-initramfs.cpio.gz \
   LOG=$PWD/reports/work/m2-apt-chrony-t48-initramfs.log \
   ./scripts/test/build-m2-apt-initramfs.sh

   MANIFEST=$PWD/reports/work/m2-apt-chrony-install-manifest.csv \
   VERIFY_REAL=$PWD/scripts/test/m2-apt-chrony-verify.sh \
   OUT=$PWD/data/processed/m2-apt-chrony-t48-fresh-initramfs.cpio.gz \
   LOG=$PWD/reports/work/m2-apt-chrony-t48-fresh-initramfs.log \
   ./scripts/test/build-m2-apt-fresh-initramfs.sh

   INITRAMFS=$PWD/data/processed/m2-apt-chrony-t48-fresh-initramfs.cpio.gz \
   LOG=$PWD/reports/work/m2-apt-chrony-t48-qemu-tcg-fresh.log \
   ./scripts/test/m2-apt-qemu-tcg.sh
   ```
   需要同时满足 `M2_APT_FRESH_INSTALL_FAILURES=0`、`M2_APT_FRESH_INSTALL_OK`、`M2_APT_VERIFY_FAILURES=0`、`M2_APT_VERIFY_OK`、`M2_APT_VM_INIT_TEST_EXIT=0`、`M2_APT_VM_INIT_DONE`，才能将 merged chrony 闭包标为 PASS。
8. 如果 T48 重跑仍出现新的失败（例如新的 runtime helper 缺口），保留日志和失败 rootfs，继续按同样方式记录 blocker，不要覆盖本次证据。

---

## 4. Host QEMU 最终验证建议（apt/gpgv）

本地验证仅证明 x86 host 上 QEMU 9.1.0 TCG 的结果；最终 Loongson-host 验收仍由 lead 执行。推荐在 host 上优先启动 **fresh-initramfs**，因为它实际执行 66 包安装闭包；已安装镜像用于验证持久 rootfs 的内容。

上传/放置（路径由 lead 选择）：
- `data/processed/m2-apt-fresh-initramfs.cpio.gz`（SHA256 `5e6e0159d42006b0ab1fb7ca86e05b23c1a62601966212575a30f439fd548ee3`，50,446,740 B）
- 可选：`data/processed/m2-apt-initramfs.cpio.gz`（SHA256 `42cd3599657aa799840aea53f106f7a46996ca74f406091ee149ffcd3b037c0a`，36,325,738 B）——该镜像不执行安装，只验证已安装 66 包状态
- 不要把 `data/processed/m2-apt-chrony-rootfs` 当作 PASS 镜像；它不是 initramfs，也没有 chrony initramfs。

Host 运行示例（把占位路径和 kernel 替换为 host 上的位置；使用 QEMU 9.1 + TCG）：

```bash
HOST_DIR=/path/on/loongson-host/m2-apt
QEMU=/path/to/qemu-9.1-install/bin/qemu-system-loongarch64
VMLINUX=/path/to/vmlinux

"$QEMU" \
  -machine virt -accel tcg -cpu la464 -m 1024 -smp 1 \
  -kernel "$VMLINUX" \
  -initrd "$HOST_DIR/m2-apt-fresh-initramfs.cpio.gz" \
  -append "console=ttyS0 rdinit=/init panic=-1" \
  -nographic -no-reboot
```

- 期望 fresh 日志包含：`M2_APT_FRESH_INSTALL_START`、每层 `M2_APT_LAYER_RC ... rc=0`、`M2_APT_FRESH_INSTALL_FAILURES=0`、`M2_APT_FRESH_INSTALL_OK`、`M2_APT_VERIFY_OK`、`M2_APT_VM_INIT_TEST_EXIT=0`、`M2_APT_VM_INIT_DONE`。若使用本地 runner，可设 `QEMU`/`KERNEL`/`INITRAMFS`/`LOG` 环境变量后运行 `scripts/test/m2-apt-qemu-tcg.sh`；其成功标志是 `M2_APT_QEMU_TCG_OK`。
- 若启动已安装验证镜像，使用 `m2-apt-initramfs.cpio.gz`；期望 `M2_APT_VERIFY_OK`、`M2_APT_VM_INIT_TEST_EXIT=0`、`M2_APT_VM_INIT_DONE`。
- 串口输出包含 CR；marker 比较需去除 `\r`（本仓库 runner 已处理）。
- `M2_APT_VM_INIT_DONE` 之后的 `reboot(RB_POWER_OFF)` 在无固件 QEMU 上会打印 `Power off not available: System halted instead`；可像本地 runner 一样按 marker 终止。
- 若 host 需要检查真实 DB，rootfs 目录为 `data/processed/m2-apt-rootfs`；其中不含 qemu-user 二进制。需要 native LoongArch 环境启动/检查，或临时放入 host 的 `qemu-loongarch64-static` 后使用 chroot（本任务为保持交付 rootfs 干净已将其移除）。

---

## 5. 约束遵循与未改动范围

- 本任务过程中未安装任何 host 包；仅使用 host qemu-user 执行目标 rootfs 的 dpkg，以及 host QEMU 9.1 运行 LoongArch guest。
- 未使用 SSH、BMC、kexec 或远程测试主机；全部为本地 x86 host 操作。
- 未做 git add/commit/checkout/reset/clean 等修改；未修改 README、docs、handoff 文档。
- 未修改共享 `target-sysroot` 或 `target-shlibs.local`；未触碰 T46/systemd-eng 所有区域。
- 未修改/覆盖 M1/M2 原始 rootfs 或 initramfs；M1/M2 验证路径仍可复用：
  - `data/processed/rootfs-w3-boot/var/lib/dpkg/status`：0 B（未改动）
  - `data/processed/rootfs-w3-boot/init` SHA256 `7ea5ad6390cc9cf6b85c736a00b32afb74608a7ec2d1305756fd067f89c4704a`
  - `data/processed/w3-initramfs.cpio.gz` SHA256 `54fee75d33846bb8b542ccade44a168137507b17b9a6d56b63fc6a31843774ed`
  - `data/processed/m1-vm-dpkg-initramfs.cpio.gz` SHA256 `0ca1b1204d4c3dfe711807c9b04bebbf606c4c5eb47a87f90315f1378a5dfc66`
  - `data/processed/m2-chrony-initramfs.cpio.gz` SHA256 `a0e3080ba313da1f89dc977d727dab020aca5abc7d3d726322a2b3894882f144`
  - `data/processed/rootfs-w3-m2/var/lib/dpkg/status`：0 B（T41 staging 提取，非 dpkg DB；未改动）
- 未删除失败证据：见下。
  - 失败 rootfs `data/processed/m2-apt-chrony-rootfs` 保留（含临时 debs/qemu static）；T47/T48 完成后如需清理应由 lead 决定。
  - 失败尝试的 manifest/layers/closure audit、安装日志、修正 verifier 日志均保留。
- 本任务没有生成/交付任何 chrony initramfs。
- T41 的 `reports/work/m2-closure-deps-report.md`、`m2-closure-deps-manifest.tsv`、`data/processed/rootfs-w3-m2`、`rootfs-w3-m2-closure` 只读使用，未修改。

---

## 6. 限制与未覆盖项

- **最终 host 验证未执行**：本地 QEMU 9.1.0 TCG 通过；Loongson-host 的最终 QEMU 运行留给 lead。
- **qemu-user 安装 vs host native**：staging DB 由 host qemu-user chroot 创建；QEMU 9.1 TCG 的 fresh-install 在 guest 内重新安装了同一 66 包集合，因此安装闭包有 QEMU 9.1 TCG 证据，但该 TCG guest 仍由 x86 host 模拟。
- **无网络/apt-get 测试**：未做 `apt-get update`、`apt-get install`、真实 InRelease/签名校验；rootfs 没有 apt lists，`apt-cache policy apt` 从 `/var/lib/dpkg/status` 读取 installed 信息。`gpgv` 版本/运行与 keyring 文件存在已验证，但未用真实 Release 文件签名做端到端校验。`ca-certificates` 未安装。
- **无 systemd/服务管理**：不包含 systemd；base-files/dpkg/apt 的 postinst 出现 `deb-systemd-helper` 非致命告警；未验证 apt-daily timer 或服务启动。
- **conffile 策略**：使用 `--force-confdef --force-confold`（保留基础 rootfs 的 `/etc/ld.so.conf`）；未使用 `--force-depends`/`--force-architecture`。这会在 conffile 升级场景保留 rootfs 原有文件。
- **文档缺口**：4 个 dangling doc symlink（base-files FAQ、bzip2 man pages）；不影响运行/ELF 闭包，但可记录为 W3 打包完整性缺口。
- **chrony/helper 未完成**：merged 92 包尝试被 `libpam-runtime` 缺失阻断；定稿时 T47 已产出 `libpam-runtime`，但 T48 尚未执行，merged 仍未通过。`login`/`bsdutils` 已构建但尚未纳入 T42 尝试。若 T48 成功，仍需检查 T41/T47 的 systemd 服务、PAM 完整性和 chrony 运行时行为；本报告不将 T41 的提取式 chrony runtime QEMU 结果等同于 dpkg 安装闭包。
- **跨任务产物**：T47 已产出 `libpam-runtime`（SHA256 `59301e1b...`）；T46（systemd-eng）可能并行构建 util-linux 等；本报告不修改这些区域。
- **rootfs 只用于闭合测试**：`m2-apt-rootfs` 内 `/init` 是静态验证 init，不是系统 init；`m2-apt-fresh-initramfs` 的 `/init` 执行 guest 安装再验证，不提供登录 shell。
- **rootfs 大小/磁盘**：`m2-apt-rootfs` 97 MiB；失败 chrony rootfs 162 MiB（含临时 debs/qemu static），保留供诊断；host 可决定最终清理。

---

## 7. 关键精确路径速查

- apt/gpgv 报告：`reports/work/m2-apt-dpkg-report.md`
- apt/gpgv 真实 rootfs：`data/processed/m2-apt-rootfs`
- apt/gpgv 验证 initramfs：`data/processed/m2-apt-initramfs.cpio.gz`
- apt/gpgv fresh-install initramfs：`data/processed/m2-apt-fresh-initramfs.cpio.gz`
- 静态 init：`data/processed/m2-apt-init`
- apt/gpgv 安装日志：`reports/work/m2-apt-qemu-user-install.log`
- apt/gpgv QEMU 9.1 验证日志：`reports/work/m2-apt-qemu-tcg.log`
- apt/gpgv QEMU 9.1 fresh 日志：`reports/work/m2-apt-qemu-tcg-fresh.log`
- apt/gpgv manifest/layers：`reports/work/m2-apt-install-manifest.csv` / `reports/work/m2-apt-install-layers.tsv`
- ELF 审计：`reports/work/m2-apt-installed-audit.log`
- merged chrony 失败 rootfs：`data/processed/m2-apt-chrony-rootfs`（BLOCKED，勿作 PASS 使用）
- merged chrony 失败日志：`reports/work/m2-apt-chrony-qemu-user-install.log`、`reports/work/m2-apt-chrony-failed-verify.log`
- merged chrony 失败 manifest/layers：`reports/work/m2-apt-chrony-install-manifest.csv` / `reports/work/m2-apt-chrony-install-layers.tsv`
- 无 `m2-apt-chrony-*.cpio.gz`（尚未生成）。
