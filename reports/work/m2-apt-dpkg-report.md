# M2 apt/gpgv 与 merged chrony/helper dpkg 安装闭包验证报告（T42 + T48）

- 日期：2026-12-27（Asia/Shanghai）
- Owner：`qa-dpkg`（subagent of `lead`）
- 工作区：`/data/dsh/ubuntu-loongarch64`
- 范围：在隔离的 staging rootfs 中以真实 `dpkg` 数据库安装 apt/gpgv 最小闭包（T42），以及在 T41 helper 与 T47 修复产物齐备后安装 merged chrony/helper 闭包（T48）；本地 qemu-user 与 QEMU 9.1 TCG 验证。
- **最终状态：T42 apt/gpgv 闭包 PASS；T48 merged chrony/helper 闭包 PASS（本地 qemu-user + QEMU 9.1.0 TCG）。**
- **HOST 最终 QEMU 验收仍由 lead 执行**；T48 可交付镜像与标记见 §3。

## 0. 结论摘要

| 项目 | 结果 | 关键证据 |
|---|---|---|
| T42 apt/gpgv 安装闭包（66 包 / 11 层） | **PASS** | 11 层 `dpkg -i` 全部 rc=0；66/66 installed；`dpkg --audit`/`dpkg -C` 干净；`M2_APT_VERIFY_OK` |
| T48 merged chrony/helper（100 包 / 15 层） | **PASS** | 15 层 rc=0 且每层 audit clean；100/100 installed；`M2_APT_INSTALL_OK`；与 T42 的 28 个新包相比新增 34 包 |
| T48 `chrony.postinst` | **PASS** | `chrony` 4.5-1ubuntu4.2 configure 成功（L15 rc=0）；`/etc/chrony/chrony.conf`、`/etc/chrony/chrony.keys` 生成；`_chrony` 用户/组创建 |
| T48 PAM/helper 集成 | **PASS** | `libpam-runtime` L11 生成 `/etc/pam.d/common-*`；`login` L12 提供 `/usr/sbin/nologin`；`bsdutils` L13 提供 `/usr/bin/logger`；`util-linux` L9 提供 `/usr/bin/getopt` |
| T48 update-rc.d / systemd 状态 | **PASS** | rc0/1/6 K01chrony、rc2–5 S01chrony；`multi-user.target.wants/chrony.service`；`/var/lib/systemd/deb-systemd-helper-enabled/` state 文件 |
| T48 ELF NEEDED 闭包 | **PASS** | 100 包、719 个 ELF、2,770 个 soname，**0 unresolved**；9 个缺失项均为文档文件 |
| T48 qemu-user 安装 | **PASS** | 100/100 installed；15 层全部 audit clean；verifier 0 失败 |
| T48 QEMU 9.1.0 TCG installed-verify | **PASS** | 17 s；`M2_APT_VERIFY_OK`、`M2_APT_QEMU_TCG_OK` |
| T48 QEMU 9.1.0 TCG fresh-install | **PASS** | 66 s；15 层全部 rc=0；100/100 installed；`M2_APT_FRESH_INSTALL_OK`、`M2_APT_VERIFY_OK`、`M2_APT_QEMU_TCG_OK` |
| T42 初始 merged 尝试（92 包） | BLOCKED（历史，已修复） | `chrony.postinst` 的 `chfn` 因缺 `libpam-runtime` 的 common PAM 配置失败；失败 rootfs/日志保留 |
| T48 attempt 1（95 包） | BLOCKED（历史，已修复） | `chrony.postinst` 调用 `ucf` 时报 `/usr/bin/ucf: 352: getopt: not found`；失败 rootfs/日志保留 |
| M1/M2 原始 rootfs/initramfs | **未改动** | 哈希见 §4.2 |
| Host Loongson QEMU 最终验收 | **待 lead 执行** | 推荐 T48 fresh-initramfs；期望标记见 §3 |

**T48 最终交付物（推荐 host 验收）**：

- `data/processed/m2-apt-chrony-t48-fresh-initramfs.cpio.gz`，59,728,523 B，SHA256 `ae185cf8b5eef92d6f1f0d70cd9961e216ca87c3db7b9197b261945812a27fa4`
- `data/processed/m2-apt-chrony-t48-initramfs.cpio.gz`，49,975,151 B，SHA256 `88d1840d672f76382581bdb66d282287fa63b78ebdb4c10722e02ff916fc000b`

失败尝试均保留，不作为 PASS 交付：
- T42-blocked：`data/processed/m2-apt-chrony-rootfs`（92 包装入、91 installed、chrony half-configured）
- T48 attempt1：`data/processed/m2-apt-chrony-t48-rootfs-attempt1`（95 包装入、94 installed、chrony half-configured）

原始 T42 报告快照：`reports/work/m2-apt-dpkg-report-t42-snapshot.md`，SHA256 `df0f10ed37588d0711cc798b5d2784b5f94307ee889c906c39b2151ea79317d3`（33,507 B）。

---

## 1. T42 apt/gpgv 闭包（PASS）

### 1.1 交付物与精确哈希

以下路径均相对于工作区 `/data/dsh/ubuntu-loongarch64`。

| 路径 | 大小 | SHA256 | 说明 |
|---|---:|---|---|
| `data/processed/m2-apt-rootfs` | 97 MiB | 目录 | 已安装 66 包的真实 dpkg DB staging rootfs；无 `m2-debs`、无 `qemu-loongarch64-static` |
| `data/processed/m2-apt-rootfs/var/lib/dpkg/status` | 61,064 B | `0aceed4a1132b45b42e82089a7b570818e8b5163e1c625f103949a8cf6aff8be` | 66 个包，全部 installed |
| `data/processed/m2-apt-initramfs.cpio.gz` | 36,325,738 B | `42cd3599657aa799840aea53f106f7a46996ca74f406091ee149ffcd3b037c0a` | 已安装 rootfs 的 QEMU 验证 initramfs |
| `data/processed/m2-apt-fresh-initramfs.cpio.gz` | 50,446,740 B | `5e6e0159d42006b0ab1fb7ca86e05b23c1a62601966212575a30f439fd548ee3` | base + 66 个 deb 的 fresh-install initramfs |
| `data/processed/m2-apt-init` | 606,040 B | `215e91f199c6ff301fbd44520f08c60fbdbfaf23631d0827b8166698360360f8` | 静态 LoongArch `/init`（T42/T48 共用） |

rootfs 内部元数据：
- `/etc/m2-apt-install-manifest.csv` SHA256 = `e8762d7ee71c455678e1669517dedefecacbdb3ef12d5ee537be5fcbc609ab35`
- `/etc/m2-apt-expected.tsv` SHA256 = `6af102d5ca4bc4aaad04345c0878e71c64bc94f1c54a878544ef4f6747b525cf`

计划/审计日志：

| 路径 | SHA256 | 内容 |
|---|---|---|
| `reports/work/m2-apt-install-manifest.csv` | `e8762d7ee71c455678e1669517dedefecacbdb3ef12d5ee537be5fcbc609ab35` | 66 包；layer/version/arch/deb_path/Pre-Depends/Depends/依赖理由/origin |
| `reports/work/m2-apt-install-layers.tsv` | `4db4410f98636f1a5d09419fe8e3c37613ef83180bd83f218730296740bc3dab` | 11 层安装顺序 |
| `reports/work/m2-apt-closure-audit.log` | `8516019e06489894977ca19c790ca40f658b15d759a8c25ca0c2baab64509d0c` | 66 包；0 missing / 0 version failure / 0 conflict |
| `reports/work/m2-apt-installed-audit.log` | `eb900ce9acd50b581a119df27b8c93a5ab86313cd64d4805c39a5f9864b80ec8` | status 对照 + ELF NEEDED |

运行日志：

| 路径 | SHA256 | 说明 |
|---|---|---|
| `reports/work/m2-apt-qemu-user-install.log` | `701f500d297c5c676993ae017a355e894db16ce2d454e2c4cf9519b4c2cc05b1` | 11 层 qemu-user dpkg 安装与 verifier |
| `reports/work/m2-apt-initramfs.log` | `de8f6824b57846e08758ed3208ab8bd2b708aa720218f08211de42aac7344cbf` | installed verification initramfs 构建 |
| `reports/work/m2-apt-fresh-initramfs.log` | `333eb5410bd1cce9428199f09300415ee22afa3d2fcd6e89737795f693a96f9f` | fresh-install initramfs 构建 |
| `reports/work/m2-apt-qemu-tcg.log` | `999675f9c118e538733611177df11833a3c1601180083914cc641f419420115e` | QEMU 9.1.0 TCG installed verify（13 s） |
| `reports/work/m2-apt-qemu-tcg-fresh.log` | `82e42dc28e79e9b65a59d1add9b2ffce0a2755982c59d3b9ae5ab55f4aa6dbaa` | QEMU 9.1.0 TCG fresh install + verify（38 s） |

> 注意：T42 的初始日志/镜像仍保持不变；T48 另有独立路径。T42 原始报告已保存为 `reports/work/m2-apt-dpkg-report-t42-snapshot.md`（快照包含 T42 历史脚本哈希）。

### 1.2 方法与分层

- 复用 M1 的 38 包基础层（M1 38 + 28 新包 = 66），11 层：L1=1，L2=18，L3=5，L4=3，L5=11，L6=14，L7=6，L8=4，L9=1，L10=2，L11=1。
- 目标包：`apt`, `libapt-pkg6.0t64`, `apt-utils`, `libapt-pkg-dev`, `gpgv`, `ubuntu-keyring`, `gcc-14-base`, `libgcc-s1`, `libstdc++6`。
- T42 新增 28 包：`gcc-14-base`, `ubuntu-keyring`, `libffi8`, `libgmp10`, `libgpg-error0`, `libnettle8t64`, `libtasn1-6`, `libunistring5`, `zlib1g`, `liblz4-1`, `libxxhash0`, `libdb5.3t64`, `libudev1`, `libnpth0t64`, `libgcc-s1`, `libgcrypt20`, `libhogweed6t64`, `libidn2-0`, `libp11-kit0`, `libassuan0`, `libstdc++6`, `libgnutls30t64`, `libsystemd0`, `gpgv`, `libapt-pkg6.0t64`, `apt`, `libapt-pkg-dev`, `apt-utils`。
- 安装命令：qemu-user chroot 内 `/usr/bin/dpkg --force-confdef --force-confold -i <layer debs>`；没有使用 `--force-depends` 或 `--force-architecture`；`DEBIAN_FRONTEND=noninteractive`，`LC_ALL=C`，`PAGER=cat`。
- 真实 dpkg DB 由安装创建；源为 `data/processed/rootfs-w3-boot`（只读复制）。安装完成后 rootfs 内 `/m2-debs` 与临时 qemu static 已移除。

### 1.3 T42 安装结果与审计

- 11 层全部 `M2_APT_LAYER_RC ... rc=0`、layer audit clean；累计计数：1→19→24→27→38→52→58→62→63→65→66。
- 最终：`M2_APT_EXPECTED_PACKAGES=66`、`M2_APT_INSTALLED_PACKAGES=66`、`M2_APT_VERIFY_FAILURES=0`、`M2_APT_VERIFY_OK`、`M2_APT_INSTALL_FAILURES=0`、`M2_APT_INSTALL_OK`。
- 目标侧版本：`dpkg 1.22.6 (loong64)`、`apt 2.8.4 (loong64)`、`apt-cache/apt-get 2.8.4`、`gpgv (GnuPG) 2.4.4`；`apt-cache policy apt` 从 `/var/lib/dpkg/status` 读取 installed 2.8.4ubuntu0.1。
- keyring：`/usr/share/keyrings/ubuntu-archive-keyring.gpg`、`/etc/apt/trusted.gpg.d/ubuntu-keyring-2018-archive.gpg` 存在；`_apt` 用户在 base rootfs 已存在。
- `dpkg --audit`、`dpkg -C` 均无输出且 rc=0。
- `m2-apt-installed-audit.log`：66 包；包文件 2,433 条、实际存在 2,429 条；缺失 4 项均为 dangling documentation symlink（base-files FAQ；bzip2 `bunzip2.1.gz`/`bzcat.1.gz`/`bzip2recover.1.gz`）；573 个 ELF、1,103 个 soname，**unresolved NEEDED = 0**。
- 未包含 `libksba8`（gpgv 的 control/NEEDED 不需要）；`libseccomp2` 不在 apt/gpgv 闭包。
- 非致命告警：L1 `libc6.postinst: which: not found`；L2/L3 base-files/dpkg 的 `deb-systemd-helper: not found`；update-alternatives 文档级告警；apt Recommends `ca-certificates` 未安装。均不影响 T42 PASS。

### 1.4 T42 QEMU 9.1.0 TCG 本地验证

- QEMU：`data/processed/qemu-9.1-install/bin/qemu-system-loongarch64`，9.1.0。
- Kernel SHA256：`60232e5fea9c0bfc770d0cdbe78a5ea4f82592a9bf467dc5649e1c6d5a2290ee`（启动日志 Linux 6.8.12）。
- 参数：`-machine virt -accel tcg -cpu la464 -m 1024 -smp 1 -append "console=ttyS0 rdinit=/init panic=-1" -nographic -no-reboot`，timeout 300 s。
- installed verify：13 s，`M2_APT_VERIFY_OK`、`M2_APT_VM_INIT_TEST_EXIT=0`、`M2_APT_QEMU_TCG_OK`。
- fresh-install：38 s，空 DB 启动、11 层 rc=0、`M2_APT_FRESH_INSTALL_OK`、`M2_APT_VERIFY_OK`、`M2_APT_QEMU_TCG_OK`。

---

## 2. T48 merged chrony/helper 闭包（PASS）

### 2.1 历史/失败尝试与修复链条

T41 的 45 包 chrony runtime/closure overlay 与 T42 66 包 apt/gpgv 交集合并后为 92 包（38 基础 + 54 新包），13 层；T42 初次 merged 尝试在 L13 失败：

- 92 包，L1–L12 全部 rc=0，91/92 installed；L13 `chrony` 的 postinst 因 `adduser --comment` → `/bin/chfn` PAM critical abort 失败（exit 82），chrony half-configured。
- 根因：T41/T42 闭包缺少 `libpam-runtime` 生成的 `/etc/pam.d/common-auth/account/session`；另缺 `/usr/sbin/nologin`（`login`）和 `/usr/bin/logger`（`bsdutils`）。
- 失败证据保留：
  - rootfs `data/processed/m2-apt-chrony-rootfs`，162 MiB；status SHA256 `679740d108805d88e4ee13a58514fa0aa1b1ed186e6760ee2617e2eb40e4b91b`（90,621 B；92 个 Package 条目，91 installed；保留 `/m2-debs` 和 qemu static）。
  - `reports/work/m2-apt-chrony-install-manifest.csv` SHA256 `32dcb3212f1118b7fbada36855cb03798e0145e9d7447c5a690e2e9dc990a225`（92 包，原始 CRLF）
  - `reports/work/m2-apt-chrony-install-layers.tsv` SHA256 `79fd691a7fb4bf853668da4061556e73a7ec2512745a35b76ed29ca1f1a464de`
  - `reports/work/m2-apt-chrony-closure-audit.log` SHA256 `9715ccb96a4409d813278895d709a628a804b61b9d2c772f6bf9886dc199ba52`
  - `reports/work/m2-apt-chrony-qemu-user-install.log` SHA256 `49d018fc36208fe8ee9ad9b8a54668d86028ace892f3e1a5882aaf4106c1d958`
  - `reports/work/m2-apt-chrony-failed-verify.log` SHA256 `fa2f2013b12843e006421f74d08b94121f39fd5ed5fa819d6ab03ca6ea56420c`

T47 修复产物已用于 T48：
- `data/processed/w3-build/pam/libpam-runtime_1.5.3-5ubuntu5.7_all.deb`（146,728 B，SHA `59301e1b90bf4ec62d2530a47518b1fe7c575004bc1f14b52b7ae7e266a35bbd`）：其 postinst 用 debconf/pam-auth-update 生成 `/etc/pam.d/common-*`。
- `data/processed/w3-build/shadow/login_4.13+dfsg1-4ubuntu3.4_loong64.deb`（提供 `/usr/sbin/nologin`；Pre-Depends 含 `libpam-runtime`）。
- `data/processed/w3-build/util-linux/bsdutils_2.39.3-9ubuntu6.7_loong64.deb`（实际版本 `1:2.39.3-9ubuntu6.7`，提供 `/usr/bin/logger`）。

T48 attempt 1（95 包 = 92 + libpam-runtime/login/bsdutils）：
- L1–L14 全部 rc=0 且 audit clean；L14 `adduser` 成功、PAM common 已在 L11 生成；L15 `chrony` 在 `ucf` 调用阶段失败。
- 关键日志：`/usr/bin/ucf: 352: getopt: not found`；`chrony.postinst` 退出 127；94/95 installed。
- 说明：`/usr/bin/getopt` 由 `util-linux` 提供，但 T41/T47 的 helper 清单没有包含 `util-linux`，`ucf` 的 control 也未声明该运行时依赖。
- 失败证据保留：
  - rootfs `data/processed/m2-apt-chrony-t48-rootfs-attempt1`，166 MiB；status SHA256 `c37f02f6f7b10f1bf8b34a784bcb64011cae7ea93934c2840e6797c7c1fe19dc`（95 个 Package 条目，94 installed；保留 `/m2-debs`/qemu static）
  - `reports/work/m2-apt-chrony-t48-attempt1-install-manifest.csv` SHA256 `5ab4d670964daf7adec7b6fcb191cb3a11ac35cb22b1813624569755685c1040`（95 包，CRLF）
  - `reports/work/m2-apt-chrony-t48-attempt1-install-layers.tsv` SHA256 `7f5d989ad2facedefcb741dff7f0028720a55f5f6b1828e707b58d696ef8204e`
  - `reports/work/m2-apt-chrony-t48-attempt1-closure-audit.log` SHA256 `91195a33b1771c0998d684f350fc99e788db8f2fae7dcc9453079c73dad6d987`
  - `reports/work/m2-apt-chrony-t48-attempt1-qemu-user-install.log` SHA256 `0a53d1d73feb3e79fe0a89eb09b9adea1424cbd7f321d219d2e4b3675b3a3577`

T48 最终修复：
- 追加 `util-linux`（2.39.3-9ubuntu6.7）及其 Pre-Depends 新增库 `libblkid1`、`libmount1`、`libsmartcols1`、`libuuid1`。
- 加入运行顺序约束 `util-linux` 先于 `ucf`（ucf 运行时调用 getopt）。
- 最终计划 100 包；95 + 5 = 100。

### 2.2 最终 T48 计划与分层

- 100 包 = 38 base + 62 new；15 层。
- 相对 T42 的 66 包，T48 新增 34 包：
  - T41 26 包：`adduser, chrony, debconf, init-system-helpers, iproute2, libaudit-common, libaudit1, libbsd0, libcap-ng0, libedit2, libevent-2.1-7t64, libgnutls-dane0t64, libmnl0, libpam-modules, libpam-modules-bin, libpam0g, libseccomp2, libssl3t64, libunbound8, passwd, perl-base, sensible-utils, sysvinit-utils, tzdata, tzdata-legacy, ucf`
  - T47 3 包：`libpam-runtime, login, bsdutils`
  - T48 util-linux 5 包：`util-linux, libblkid1, libmount1, libsmartcols1, libuuid1`
- 分层计数：L1=1, L2=18, L3=5, L4=3, L5=11, L6=27, L7=12, L8=7, L9=5, L10=4, L11=3, L12=1, L13=1, L14=1, L15=1。
- 关键分层：
  - L9：`util-linux`
  - L10：`apt, libapt-pkg-dev, libpam-modules, ucf`
  - L11：`apt-utils, libpam-runtime, passwd`
  - L12：`login`
  - L13：`bsdutils`
  - L14：`adduser`
  - L15：`chrony`
- 约束结果：0 missing dependency alternatives、0 version failures、0 conflicts/breaks。
- 合成运行顺序（仅影响层顺序）：`perl-base` 先于 `debconf/adduser/ucf/init-system-helpers`；`init-system-helpers` 先于 `apt`；`login` 先于 `bsdutils`；`bsdutils` 先于 `adduser`；`util-linux` 先于 `ucf`。
- 计划命令（最终版使用 `--out-prefix`，避免覆盖 T42-blocked 证据）：
  ```bash
  python3 scripts/test/m2-apt-plan.py --extended --out-prefix reports/work/m2-apt-chrony-t48
  ```

### 2.3 T48 安装结果、chrony/PAM/状态

**qemu-user 安装**（`reports/work/m2-apt-chrony-t48-qemu-user-install.log`，SHA256 `ead5ed1a5797bc880a8e3198d65f80f83229c0bbb8957942a4c00521d5f8a7e5`）：

- 15 层全部 `M2_APT_LAYER_RC ... rc=0`、layer audit clean；累计计数：1→19→24→27→38→65→77→84→89→93→96→97→98→99→100。
- 最终：`M2_APT_EXPECTED_PACKAGES=100`、`M2_APT_INSTALLED_PACKAGES=100`、`M2_APT_INSTALL_FAILURES=0`、`M2_APT_INSTALL_OK`、`M2_APT_VERIFY_FAILURES=0`、`M2_APT_VERIFY_OK`。
- rootfs：`data/processed/m2-apt-chrony-t48-rootfs`，140 MiB；status 97,365 B，SHA256 `bebe3fbd1f3cc5eee1cf50ec6385eba101f417390c18e0cc2241fbb5333c72ef`；100 个 Package 条目；无 `m2-debs`/qemu static；`/init` SHA256 `215e91f199c6ff301fbd44520f08c60fbdbfaf23631d0827b8166698360360f8`。
- rootfs 内部：`/etc/m2-apt-install-manifest.csv` SHA256 `a8a5bc3f1f904ef6706bc2eded98f129a34921b67b5f7e8ed342ab6e902c3a76`；`/etc/m2-apt-expected.tsv` SHA256 `85c2dccc11f09354d7d4827e76d2fa5f5682273a8ba0e7502b0bc2f8ddb34532`；`/m2-apt-verify.sh` SHA256 `4893563791da1fe042a43c2309575c4a3dfae5dd70392b0a5cc4f8d82c1d37c6`。

**PAM / helper / 顺序验证**：

- L11 出现 `M2_APT_PAM_COMMON_PRESENT layer=11`；L12 之后仍持续，说明 `/etc/pam.d/common-*` 在 `login`/`bsdutils`/`adduser`/`chrony` 之前生成。
- L12 出现 `M2_APT_NOLOGIN_PRESENT layer=12`；L13 出现 `M2_APT_LOGGER_PRESENT layer=13`；L14 `adduser` 与 L15 `chrony` 成功。
- verifier 通过：`common-auth/account/session/password`、`chfn` 及 chfn 的 common include、`nologin`、`logger`、`getopt`、`pam-auth-update`、`chronyd -p`、`chronyc/chronyd` 4.5、Perl 5.38.2、`ip` iproute2-6.1.0、`perl -V:version`、`Debian::AdduserCommon`。
- L15 chrony postinst 输出（成功）：
  - `Creating config file /etc/chrony/chrony.conf with new version`
  - `Creating config file /etc/chrony/chrony.keys with new version`
  - 警告：`dpkg-statoverride: warning: --update given but /var/log/chrony does not exist`
  - 警告：`invoke-rc.d: could not determine current runlevel` / `No init system and policy-rc.d missing! Defaulting to block.`
  - 随后 `M2_APT_LAYER_RC layer=15 rc=0`。
- `_chrony` 账户：
  - `/etc/passwd`: `_chrony:x:100:101:Chrony daemon,,,:/var/lib/chrony:/usr/sbin/nologin`
  - `/etc/group`: `_chrony:x:101:`
  - `/etc/shadow`: `_chrony:!:...`（锁定）
- `/etc/chrony`、`/etc/chrony/chrony.conf`、`/etc/chrony/chrony.keys`、`/var/lib/chrony` 存在；T48 安装后 `/var/log/chrony`、`/run/chrony` 不存在（无 systemd/tmpfiles/服务启动）。
- 状态：
  - update-rc.d：`rc0.d/K01chrony`、`rc1.d/K01chrony`、`rc2.d/S01chrony`、`rc3.d/S01chrony`、`rc4.d/S01chrony`、`rc5.d/S01chrony`、`rc6.d/K01chrony`。
  - systemd：`/etc/systemd/system/multi-user.target.wants/chrony.service -> /lib/systemd/system/chrony.service`。
  - deb-systemd-helper state：`/var/lib/systemd/deb-systemd-helper-enabled/chrony.service.dsh-also`、`.../chronyd.service`、`.../chrony-wait.service.dsh-also`、`.../multi-user.target.wants/chrony.service`。
- T48 post-install verifier 重跑（包含新增的 state 检查）：`reports/work/m2-apt-chrony-t48-post-verify.log`，`POST_VERIFY_RC=0`、`M2_APT_VERIFY_FAILURES=0`、`M2_APT_VERIFY_OK`；`chrony_update_rc_d_links`、`chrony_systemd_wants`、`chrony_deb_systemd_helper_state` 均 `CHECK_OK`。
- T48 安装日志生成时（19:23）的 verifier 尚未加入上述 state 检查；加入后的 verifier 运行结果在 post-verify 与 QEMU 日志中。

### 2.4 T48 ELF/文件审计与审计工具修正

- `reports/work/m2-apt-chrony-t48-installed-audit.log`（最终）SHA256 `b6a6ed7ae5a7d30bd9c30c11f5e4da01694eaefc09045fbe6d1f38b0da8a5681`：
  - manifest 100、status 100；missing/extra/version mismatch 均为 0。
  - 包文件 5,579 条、实际存在 5,570 条；缺失 9 项均为文档文件：
    - base-files: `usr/share/doc/base-files/FAQ`
    - bzip2: `usr/share/man/man1/bunzip2.1.gz`, `bzcat.1.gz`, `bzip2recover.1.gz`
    - perl-base: `usr/share/man/man1/perl5.38.2.1`
    - libpam-runtime: `usr/share/man/man7/pam.7.gz`
    - adduser: `usr/share/man/man8/addgroup.8.gz`, `delgroup.8.gz`, `deluser.local.8.gz`
  - 719 个 ELF 文件、2,770 个 soname，**unresolved NEEDED = 0**；结果 PASS。
- 审计工具修正记录：第一次 T48 审计报告了 `libbpf.so.1`、`libelf.so.1`（来自 `sbin/ip`）2 个 unresolved。原因是 `sbin/ip -> /bin/ip` 是**绝对符号链接**，host 侧审计打开它时被 host kernel 解析到了 host x86 的 `/bin/ip`（该 x86 二进制 NEEDED 这些库），不是 target rootfs 内容。已修复 `m2-apt-installed-audit.py`：ELF 扫描跳过符号链接条目，真实 target ELF 仍按自身 package 路径扫描。目标 `/bin/ip` 的 NEEDED 只有 libmnl/libcap/libc/ld-linux。修复后为 0 unresolved。
  - 修正前日志保留：`reports/work/m2-apt-chrony-t48-installed-audit-before-symlink-fix.log`，SHA256 `3a903dad7c60e6be49d1e4d976de3319d476dd87180439ee0fcf76f5534dc9bc`。
  - 因此不需要补 `libbpf1`/`libelf1` 包；data/processed 中也没有这两个包的已构建 .deb。
- `dpkg --audit` / `dpkg -C`：QEMU verifier 中的 `dpkg_audit`、`dpkg_clean` 通过。
- T48 没有影响 T42 的 66 包闭包；T42 的 4 个 dangling doc 与 T48 的 9 个文档缺口分别记录。

### 2.5 T48 镜像与本地 QEMU

| 路径 | 大小 | SHA256 | 说明 |
|---|---:|---|---|
| `data/processed/m2-apt-chrony-t48-initramfs.cpio.gz` | 49,975,151 B | `88d1840d672f76382581bdb66d282287fa63b78ebdb4c10722e02ff916fc000b` | 已安装 100 包 rootfs 的验证镜像 |
| `data/processed/m2-apt-chrony-t48-fresh-initramfs.cpio.gz` | 59,728,523 B | `ae185cf8b5eef92d6f1f0d70cd9961e216ca87c3db7b9197b261945812a27fa4` | base + 100 个 deb 的 fresh-install 镜像（推荐 host 验收） |

构建/运行日志：

| 路径 | SHA256 | 说明 |
|---|---|---|
| `reports/work/m2-apt-chrony-t48-initramfs.log` | `967db49274e9f6245f8e9fbb2e92d71b9ffa3c4bdbae6fb856f6a74b1a690c69` | installed verification 镜像构建 |
| `reports/work/m2-apt-chrony-t48-fresh-initramfs.log` | `4deae79979f4f2e0dceff1638dddc31c23560b479d91741c8cd3e4276cf4e467` | fresh-install 镜像构建 |
| `reports/work/m2-apt-chrony-t48-qemu-tcg.log` | `b77a9f605e7708d6942c4da9a96e71a01c4da56d55aed82a750828cb1d19e6c8` | QEMU 9.1.0 TCG installed verify（17 s） |
| `reports/work/m2-apt-chrony-t48-qemu-tcg-fresh.log` | `82f8962084162f2ecde6d0be0c368430b5a2bad7084c6edade71c54f67d3e4b9` | QEMU 9.1.0 TCG fresh install + verify（66 s） |

本地 QEMU 结果：
- installed verify：`M2_APT_VERIFY_OK`、`M2_APT_VM_INIT_TEST_EXIT=0`、`M2_APT_VM_INIT_DONE`、`M2_APT_QEMU_TCG_OK`；17 s。
- fresh-install：15 层全部 rc=0 且每层 audit clean；累计 1→19→24→27→38→65→77→84→89→93→96→97→98→99→100；`M2_APT_FRESH_INSTALL_FAILURES=0`、`M2_APT_FRESH_INSTALL_OK`、`M2_APT_VERIFY_FAILURES=0`、`M2_APT_VERIFY_OK`、`M2_APT_VM_INIT_TEST_EXIT=0`、`M2_APT_VM_INIT_DONE`、`M2_APT_QEMU_TCG_OK`；66 s。
- T48 镜像内 verifier 哈希：`4893563791da1fe042a43c2309575c4a3dfae5dd70392b0a5cc4f8d82c1d37c6`；与 `scripts/test/m2-apt-chrony-verify.sh` 当前哈希一致，包含 update-rc/systemd state 检查。

T48 计划/日志补充：

| 路径 | SHA256 | 内容 |
|---|---|---|
| `reports/work/m2-apt-chrony-t48-install-manifest.csv` | `a8a5bc3f1f904ef6706bc2eded98f129a34921b67b5f7e8ed342ab6e902c3a76` | 100 包，原始 CRLF |
| `reports/work/m2-apt-chrony-t48-install-layers.tsv` | `4340c3ae87d481f93b11c9b2254562d39786b5223bc9e8d759f315a1ea4185c9` | 15 层安装顺序 |
| `reports/work/m2-apt-chrony-t48-closure-audit.log` | `1f1e3c6839ba2488dcd778a5d93dffa9c3c36fa61e5c79409ab4ff71483f8155` | 100 包求解审计，result PASS |
| `reports/work/m2-apt-chrony-t48-qemu-user-install.log` | `ead5ed1a5797bc880a8e3198d65f80f83229c0bbb8957942a4c00521d5f8a7e5` | 100/100 qemu-user 安装 |
| `reports/work/m2-apt-chrony-t48-post-verify.log` | `2d4643590ece69ef0c8fbaf439b5aed84fd1eee0a06be4689626e420697f15e3` | 更新 verifier 的 qemu-user post-verify |
| `reports/work/m2-apt-chrony-t48-installed-audit.log` | `b6a6ed7ae5a7d30bd9c30c11f5e4da01694eaefc09045fbe6d1f38b0da8a5681` | 最终 status/ELF 审计 PASS |
| `reports/work/m2-apt-chrony-t48-installed-audit-before-symlink-fix.log` | `3a903dad7c60e6be49d1e4d976de3319d476dd87180439ee0fcf76f5534dc9bc` | 符号链接误报的修正前日志（保留） |

---

## 3. Host QEMU 最终验证建议

本地验证仅为 x86 host 上的 QEMU 9.1.0 TCG 和 host qemu-user；最终 Loongson-host 验收由 lead 执行。

### 3.1 推荐：T48 merged 验收

优先使用 **T48 fresh-initramfs**（在 guest 内实际从 100 个 deb 重新安装 100 个包、15 层并验证）：

- 镜像：`data/processed/m2-apt-chrony-t48-fresh-initramfs.cpio.gz`
- SHA256：`ae185cf8b5eef92d6f1f0d70cd9961e216ca87c3db7b9197b261945812a27fa4`
- 大小：59,728,523 B

可选 installed verification 镜像：
- `data/processed/m2-apt-chrony-t48-initramfs.cpio.gz`
- SHA256：`88d1840d672f76382581bdb66d282287fa63b78ebdb4c10722e02ff916fc000b`
- 大小：49,975,151 B

Host 运行示例（将占位路径替换为 host 的实际位置；QEMU 9.1 + TCG）：

```bash
HOST_DIR=/path/on/loongson-host/m2-apt
QEMU=/path/to/qemu-9.1-install/bin/qemu-system-loongarch64
VMLINUX=/path/to/vmlinux

"$QEMU" \
  -machine virt -accel tcg -cpu la464 -m 1024 -smp 1 \
  -kernel "$VMLINUX" \
  -initrd "$HOST_DIR/m2-apt-chrony-t48-fresh-initramfs.cpio.gz" \
  -append "console=ttyS0 rdinit=/init panic=-1" \
  -nographic -no-reboot
```

期望 T48 fresh 日志包含：

- `M2_APT_FRESH_INSTALL_OK`
- 每层 `M2_APT_LAYER_RC ... rc=0`、`M2_APT_LAYER_AUDIT_CLEAN`
- `M2_APT_FRESH_INSTALL_FAILURES=0`
- `M2_APT_EXPECTED_PACKAGES=100`、`M2_APT_INSTALLED_PACKAGES=100`
- `M2_APT_PAM_COMMON_PRESENT layer=11`
- `M2_APT_NOLOGIN_PRESENT layer=12`
- `M2_APT_LOGGER_PRESENT layer=13`
- `M2_APT_VERIFY_FAILURES=0`、`M2_APT_VERIFY_OK`
- `M2_APT_VM_INIT_TEST_EXIT=0`、`M2_APT_VM_INIT_DONE`
- 若使用仓库 runner `scripts/test/m2-apt-qemu-tcg.sh`，最终为 `M2_APT_QEMU_TCG_OK`。

已安装验证镜像期望 `M2_APT_VERIFY_OK`、`M2_APT_VM_INIT_TEST_EXIT=0`、`M2_APT_VM_INIT_DONE`。

### 3.2 T42 apt/gpgv 镜像保留

T42 apt/gpgv 的两个镜像仍可用于 apt/gpgv 专项验收，且未被 T48 覆盖：

- `data/processed/m2-apt-fresh-initramfs.cpio.gz`（`5e6e0159...`，50,446,740 B）
- `data/processed/m2-apt-initramfs.cpio.gz`（`42cd3599...`，36,325,738 B）

Merged chrony/helper 验收应使用 §3.1 的 T48 镜像；T42-blocked 和 T48 attempt1 rootfs 均不得作为 PASS 镜像。

### 3.3 其他运行注意

- 串口输出包含 CR；marker 比较需去除 `\r`（本地 runner 已处理）。
- `M2_APT_VM_INIT_DONE` 后无固件 QEMU 可能打印 `Power off not available: System halted instead`；可像本地 runner 一样按 marker 终止。
- 如需检查已安装 rootfs：`data/processed/m2-apt-chrony-t48-rootfs` 为最终 100 包 rootfs；不含 `m2-debs` 和 qemu static，只含验证用静态 `/init` 与 `/m2-apt-verify.sh`。

---

## 4. 约束遵循、未改动与证据保全

### 4.1 约束

- 未安装任何 host 包；未使用 SSH、BMC、kexec；未修改 README/docs。
- 未做 git add/commit/checkout/reset/clean。
- 未修改共享 `target-sysroot`、`target-shlibs.local` 或 T46/systemd-eng 区域。
- T47 `libpam-runtime`/`login`/`bsdutils` 与 T46/T47 `util-linux` artifacts 只读使用；未修改其构建产物。
- T48 安装仅在 `data/processed/m2-apt-chrony-t48-*` 和 `reports/work` 下产生新文件；T42 证据与 M1/M2 原始产物保留。
- T41 的 `reports/work/m2-closure-deps-report.md`、`m2-closure-deps-manifest.tsv`、`rootfs-w3-m2` 只读使用。

### 4.2 未改动的原始根/源产物

| 路径 | SHA256 / 状态 |
|---|---|
| `data/processed/w3-initramfs.cpio.gz` | `54fee75d33846bb8b542ccade44a168137507b17b9a6d56b63fc6a31843774ed` |
| `data/processed/m1-vm-dpkg-initramfs.cpio.gz` | `0ca1b1204d4c3dfe711807c9b04bebbf606c4c5eb47a87f90315f1378a5dfc66` |
| `data/processed/m2-chrony-initramfs.cpio.gz` | `a0e3080ba313da1f89dc977d727dab020aca5abc7d3d726322a2b3894882f144` |
| `data/processed/rootfs-w3-boot/var/lib/dpkg/status` | 0 B |
| `data/processed/rootfs-w3-m2/var/lib/dpkg/status` | 0 B |
| `data/processed/rootfs-w3-boot/init` | `7ea5ad6390cc9cf6b85c736a00b32afb74608a7ec2d1305756fd067f89c4704a` |
| Linux kernel vmlinux | `60232e5fea9c0bfc770d0cdbe78a5ea4f82592a9bf467dc5649e1c6d5a2290ee` |

### 4.3 证据保全

- T42-blocked rootfs `data/processed/m2-apt-chrony-rootfs`（162 MiB，92 条、91 installed）保留；包含 `/m2-debs` 和 qemu static 供诊断。
- T48 attempt1 rootfs `data/processed/m2-apt-chrony-t48-rootfs-attempt1`（166 MiB，95 条、94 installed）保留。
- T48 final rootfs `data/processed/m2-apt-chrony-t48-rootfs`（140 MiB，100 条）保留。
- 上述失败尝试的 manifest、layers、closure audit、安装日志、修正 verifier 日志均在 `reports/work`。
- T42 原始报告快照 `reports/work/m2-apt-dpkg-report-t42-snapshot.md`（SHA256 `df0f10ed...`）；当前报告为本文件 `reports/work/m2-apt-dpkg-report.md`。
- 原始 manifest 的 CRLF 字节备份在 `reports/work/m2-apt-manifest-originals/`：
  - `m2-apt-install-manifest-t42-original.csv.gz`（gzip 解压后 SHA256 `e8762d7e...`）
  - `m2-apt-chrony-install-manifest-t42-blocked-original.csv.gz`（解压后 `32dcb321...`）
  - `m2-apt-chrony-t48-attempt1-install-manifest-original.csv.gz`（解压后 `5ab4d670...`）
  - `m2-apt-chrony-t48-install-manifest-original.csv.gz`（解压后 `a8a5bc3f...`）
- 会话期间曾检测到 CSV 行尾被外部工具规范化（T42 apt 和 T42-blocked 的 reports/work 副本由 CRLF 变为 LF，内容相同但 SHA 改变）；已分别从对应 rootfs 的 `/etc/m2-apt-install-manifest.csv` 恢复原始 CRLF，并建立上述 gzip 原始备份。本报告引用的 manifest SHA 均指原始 CRLF 字节。
- `/sbin/ip -> /bin/ip` 的绝对符号链接审计误报已修复；`...installed-audit-before-symlink-fix.log` 保留作为工具修正记录。

---

## 5. 限制与剩余风险

- **Host 最终验证未执行**：本地 QEMU 9.1.0 TCG 和 qemu-user 通过；Loongson host 的最终 QEMU 验收留给 lead。
- **chrony 服务未在 T48 中启动**：T48 rootfs 没有 systemd/init，`invoke-rc.d` 因无 init system/policy-rc.d 按默认 block，chrony postinst 以 rc=0 完成但不启动 daemon。安装后 `/var/log/chrony`、`/run/chrony` 不存在；`/var/lib/chrony` 存在；`chronyd -p` 通过。`dpkg-statoverride` 对 `/var/log/chrony` 的 missing warning 属此环境限制。此前 chrony runtime 提取式 QEMU smoke（`reports/work/m2-chrony-runtime-report.md`）曾启动 `/usr/sbin/chronyd` 并运行 `chronyc tracking`/`sources`（`M2_CHRONYD_START_OK`、`M2_CHRONYC_TRACKING_OK` 等），但那不含 dpkg/postinst；T41 closure 报告（`reports/work/m2-closure-deps-report.md`）仍把真实安装/service 验证列为未完成。T48 补齐了真实 dpkg、chrony postinst、update-rc/systemd state，但服务启动本身仍未在 T48 的 no-init 环境执行。
- **update-rc.d / deb-systemd-helper**：已验证安装产生的 SysV links、systemd wants symlink 和 statefiles；本环境没有 systemd，因此未验证 systemd 实际 enable/start。直接执行 `deb-systemd-helper is-enabled/was-enabled` 在 dpkg 维护脚本外会返回 1 并提示 `was not called from dpkg`，不能作为当前 enabled 状态判据；本报告以 dpkg 产生的 state/symlink 与 verifier 检查为准。
- **`ucf` → `getopt` 的包元数据缺口**：`ucf` 脚本调用 `/usr/bin/getopt`，但其 control 未声明 `util-linux`；本次通过显式加入 `util-linux` 闭合。若将来只按 control 依赖重算 chrony/helper 闭包，需要保留此运行时约束，或修复打包元数据。
- **T48 文档缺口**：9 个缺失文档文件（§2.4），均不影响运行/ELF 闭包；T42 另有 4 个 dangling doc symlink。
- **无网络测试**：未执行 `apt-get update/install` 或真实 InRelease/签名端到端；T42/T48 的 apt/gpgv 验证限于二进制、keyring、数据库与最小闭包。`ca-certificates` 未安装。
- **无 systemd 服务管理**：T48 不包含 systemd；T46/systemd-eng 并行区域未触碰。
- **缓存/并发**：T48 的 qemu-user rootfs 与 QEMU TCG 是两套独立验证证据；T48 QEMU fresh 是 guest 内重新安装 100 包，不是对 host staging rootfs 的直接启动。
- **Conffile 策略**：沿用 `--force-confdef --force-confold`；未使用 `--force-depends`/`--force-architecture`。这会保留基础 rootfs 已有 conffile。
- **rootfs 只用于闭合测试**：`/init` 是静态验证 init，不是系统 init；不提供登录 shell。
- **T48 审计前日志**：`...before-symlink-fix.log` 的 2 个 unresolved 为 host 符号链接误报，人工核验和修复后的审计均为 0 unresolved；不要把该日志中的 2 个误报当成 T48 的最终缺口。
- **外部 CSV 行尾规范化**：如再次发生，使用 gzip 原始备份与 rootfs 内部副本；不要用当前工作 CSV 的文件哈希覆盖报告中的原始 manifest SHA。

---

## 6. 当前脚本哈希（T48 定稿状态）

```text
4c54abcebe375b40fbc8189c5900bb0bf0480211452d744ac5159869782a8258  scripts/test/m2-apt-plan.py
7b42064b26845e6bb7741e1bd4c17e95f0ec42c98d3d2594ad183216507f4348  scripts/test/m2-apt-install-rootfs.sh
aca05e7b9b37cfa9b7f806cf444aefa1e656ad54f40ecf28e4c92e860641b82b  scripts/test/m2-apt-verify.sh
74db3aa9f4d84e69ba22f0ab2a201d1a8fe02315b23340128a477d99e3a4a907  scripts/test/m2-apt-init.c
2d2aaf72c5fc2b961b4a289734361c0960d2859fbb1d92181cc6cad34d03d56a  scripts/test/build-m2-apt-initramfs.sh
b3f6e574e0e140a5b712d04e8ac03c442258f3de8abf1f0b4b860facce6082fd  scripts/test/build-m2-apt-fresh-initramfs.sh
ff243e2ae6428f4f2b56fac9ec4ea770dc80bc572aa1390446b1199d0ff7606b  scripts/test/m2-apt-guest-install.sh
bf18401cbfbf19aee407d7c9bfdad5cc25d7c31fa982dcebb74cb95de4d1f5ba  scripts/test/m2-apt-fresh-wrapper.sh
08cfc5e809b9208b090d3494cacfd07c3fce6bac4b494b88c7e5389e9c163083  scripts/test/m2-apt-qemu-tcg.sh
66086fd2a260832be125eae9d2700db3808d471657f60f1f4b0db5b48e040870  scripts/test/m2-apt-installed-audit.py
4893563791da1fe042a43c2309575c4a3dfae5dd70392b0a5cc4f8d82c1d37c6  scripts/test/m2-apt-chrony-verify.sh
```

说明：T42 的历史产物由早期版本的脚本生成，T42 快照保存当时哈希；以上为 T48 定稿当前文件哈希。T48 镜像内 verifier 为 `m2-apt-chrony-verify.sh` 当前哈希 `4893563791...`。

---

## 7. 快速路径

- 最终报告：`reports/work/m2-apt-dpkg-report.md`
- T42 报告快照：`reports/work/m2-apt-dpkg-report-t42-snapshot.md`
- T42 apt/gpgv rootfs：`data/processed/m2-apt-rootfs`
- T42 apt/gpgv 镜像：`data/processed/m2-apt-fresh-initramfs.cpio.gz`、`data/processed/m2-apt-initramfs.cpio.gz`
- T48 merged rootfs：`data/processed/m2-apt-chrony-t48-rootfs`
- T48 merged 镜像：`data/processed/m2-apt-chrony-t48-fresh-initramfs.cpio.gz`、`data/processed/m2-apt-chrony-t48-initramfs.cpio.gz`
- T48 merged manifest / layers / closure audit：`reports/work/m2-apt-chrony-t48-install-manifest.csv` / `...-install-layers.tsv` / `...-closure-audit.log`
- T48 qemu-user 日志 / post-verify / installed audit：`reports/work/m2-apt-chrony-t48-qemu-user-install.log` / `...-post-verify.log` / `...-installed-audit.log`
- T48 QEMU 日志：`reports/work/m2-apt-chrony-t48-qemu-tcg-fresh.log`（fresh，推荐）、`...-qemu-tcg.log`（installed）
- T48 attempt1（getopt 失败证据）：`data/processed/m2-apt-chrony-t48-rootfs-attempt1`、`reports/work/m2-apt-chrony-t48-attempt1-*`
- T42-blocked（chfn/PAM 失败证据）：`data/processed/m2-apt-chrony-rootfs`、`reports/work/m2-apt-chrony-*`
- 原始 manifest gzip：`reports/work/m2-apt-manifest-originals/`
