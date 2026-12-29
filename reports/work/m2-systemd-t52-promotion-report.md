# M2 T54：T52 PIE systemd 候选晋升到 accepted 路径报告

> 日期：2026-12-27（Asia/Shanghai）
> 执行：`systemd-eng`；T54 范围：把已验证的 T52 PIE systemd 19 个 `.deb` 晋升到 accepted `data/processed/w3-build/systemd/`，保留旧 T46 19 个 non-PIE/TEXTREL `.deb` 的备份/哈希证据与回滚路径，并检查构建脚本的补丁集成风险；**不新构建 systemd**。
> 结论：**晋升完成**；accepted 路径 19 个 `.deb` 已全部替换为 T52 PIE 候选，SHA256 全部校验通过；全量提取后 **112 ELF、0 TEXTREL、112 DYN**（旧 T46 为 **112 ELF、49 unique TEXTREL 路径 [51 package occurrences]、102 EXEC + 10 DYN**）。旧 T46 19 个 `.deb`、旧 `.changes`/`.buildinfo`、旧报告证据全部保留在 `data/processed/w3-build/systemd-t46-textrel-backup/`。T52 候选目录、T49/T52 rootfs/initramfs 与 T46 报告文件均未改动。

## 0. 摘要

| 项目 | 值 |
|---|---|
| Accepted 路径 | `data/processed/w3-build/systemd/`（19 个 `.deb` 已替换；其余 `.ddeb`/`.changes`/`.buildinfo`/`src`/`tools`/`aux` 等未动） |
| 晋升来源 | `data/processed/m2-t52/systemd/`（T52 PIE 候选，19 `.deb`） |
| 备份路径 | `data/processed/w3-build/systemd-t46-textrel-backup/` |
| 旧 T46 19 deb 备份 | `.../systemd-t46-textrel-backup/debs/*.deb`（另存 old `.changes`/`.buildinfo`、`SHA256SUMS.old`、`MANIFEST.tsv`、`ELF-TRANSITIONS.txt`、`evidence/`） |
| 新 T52 19 deb SHA 清单 | `.../systemd-t46-textrel-backup/SHA256SUMS.new`（亦在 `MANIFEST.tsv`） |
| Debian 文件名集合 | T46 accepted 与 T52 候选 **19/19 完全一致**（`comm` 为空，无增删/改名） |
| 哈希变化包 | **7 个包**：`systemd`、`udev`、`systemd-oomd`、`systemd-resolved`、`systemd-standalone-sysusers`、`systemd-standalone-tmpfiles`、`systemd-timesyncd`；其余 12 个包 SHA256 不变 |
| ELF 统计（全量去重视图） | 旧：112 ELF，49 unique TEXTREL 路径，类型 `EXEC=102, DYN=10`；新：112 ELF，TEXTREL=0，类型 `DYN=112`；**102 个路径 EXEC→DYN** |
| 晋升原子性 | 先验证/暂存 19 个新 deb；同文件系统逐文件 `mv -f`（POSIX 原子 rename）替换；中途失败自动从 backup 恢复旧 19 deb |
| 晋升后验证 | 19 个 `.deb` 计数、文件名集合、`sha256sum -c SHA256SUMS.new`、T46 `.changes`/`.buildinfo` `cmp` 未变、backup 旧 SHA 校验、T52 候选 SHA 校验、accepted 全量 ELF 扫描全部 PASS |
| 构建集成风险 | 通用 `scripts/bootstrap/build-w3-simple.sh:27-38` **不应用任何 `patches/systemd/*`**；accepted 源树 `.../w3-build/systemd/src/debian/rules` **不含 `-Db_pie=true`**；只有 T52 专用 `scripts/test/m2-systemd-textrel-build.sh:42-48` 按序应用 `0001`/`0005`/`0006`。clean rebuild 必须修复此集成点，详见 §5。 |
| 约束 | 无宿主包安装、无 SSH/Loongson/BMC/kexec、无 git commit/README/docs/handoff 编辑、无共享 `target-sysroot`/`target-shlibs`/`dpkg-shlibdeps` 修改、未覆盖 T52 候选/原始 rootfs/ISO/T46 报告文件。 |

## 1. 输入与预检

- T52 候选：`data/processed/m2-t52/systemd/`，19 `.deb`；T52 报告 `reports/work/m2-systemd-textrel-report.md`；T52 构建日志 `reports/work/m2-systemd-textrel-build.log`；候选验证结果 `M2_SYSTEMD_T52_TEXTREL_CHECK=OK` / `M2_SYSTEMD_T52_BUILD_OK`（见 T52 报告）。
- 旧 accepted：`data/processed/w3-build/systemd/`，晋升前仍为 T46 19 个 non-PIE/TEXTREL `.deb`（19 个 `.deb`、15 个 `.ddeb`，以及 T46 的 `.changes`/`.buildinfo`、`src`、`tools`、`aux`）。
- 预检结果（`reports/work/m2-systemd-t52-promotion.log`）：
  - accepted 旧 deb 数 `19`；候选新 deb 数 `19`；文件名集合逐项相同（`comm -3` 为空）。
  - 备份前先校验旧/新哈希，备份后 `sha256sum -c SHA256SUMS.old` 与 `sha256sum -c SHA256SUMS.new` 全部 OK。
- T46 报告/历史证据文件未改：`reports/work/m2-systemd-kmod-dbus-report.md`、`reports/work/m2-systemd-systemd-artifacts.log` 等仍原位；其只读副本已放入 backup `evidence/`。

## 2. 备份内容与晋升 Manifest

备份目录：`data/processed/w3-build/systemd-t46-textrel-backup/`（约 12 MiB，28 个文件）：

```text
data/processed/w3-build/systemd-t46-textrel-backup/
├── debs/                                      # 旧 T46 accepted 的 19 个 .deb 原件
├── systemd_255.4-1ubuntu8.19_loong64.changes  # 旧 T46 build 元数据副本
├── systemd_255.4-1ubuntu8.19_loong64.buildinfo
├── SHA256SUMS.old                             # 旧 T46 19 deb（路径 debs/<name>）
├── SHA256SUMS.new                             # 新 T52 19 deb（路径 <name>，用于 accepted 校验）
├── MANIFEST.tsv                               # 19 行 old/new SHA + per-package ELF 统计
├── ELF-TRANSITIONS.txt                        # old/new ELF 类型/TEXTREL 统计与 transition 列表
└── evidence/
    ├── m2-systemd-kmod-dbus-report.md         # T46 报告副本
    ├── m2-systemd-systemd-artifacts.log       # T46 产物/Hash 日志副本
    └── m2-systemd-textrel-report.md           # T52 报告副本
```

Promotion manifest 同时写入 `reports/work/m2-systemd-t52-promotion-manifest.tsv`。完整 19 行如下（字段：deb_file, package, version, arch, old_sha256, new_sha256, old_elf, new_elf, old_textrel, new_textrel, old_exec, new_exec, old_dyn, new_dyn, old_exec_to_new_dyn）：

```tsv
deb_file	package	version	arch	old_sha256	new_sha256	old_elf	new_elf	old_textrel	new_textrel	old_exec	new_exec	old_dyn	new_dyn	old_exec_to_new_dyn
libnss-myhostname_255.4-1ubuntu8.19_loong64.deb	libnss-myhostname	255.4-1ubuntu8.19	loong64	215fde8f471b589368fd8f44b97ca9676e04d03817f47f797853be2b6ab14373	215fde8f471b589368fd8f44b97ca9676e04d03817f47f797853be2b6ab14373	1	1	0	0	0	0	1	1	0
libnss-mymachines_255.4-1ubuntu8.19_loong64.deb	libnss-mymachines	255.4-1ubuntu8.19	loong64	a0f4a76e91a763684de8adbe0e56f2486f2cf8b0ed8a83885527ec9a401968c6	a0f4a76e91a763684de8adbe0e56f2486f2cf8b0ed8a83885527ec9a401968c6	1	1	0	0	0	0	1	1	0
libnss-resolve_255.4-1ubuntu8.19_loong64.deb	libnss-resolve	255.4-1ubuntu8.19	loong64	a6782982518feb4f4b6892fc1b2e7e796fc3475a0d7ee44c625eb24b2031743c	a6782982518feb4f4b6892fc1b2e7e796fc3475a0d7ee44c625eb24b2031743c	1	1	0	0	0	0	1	1	0
libnss-systemd_255.4-1ubuntu8.19_loong64.deb	libnss-systemd	255.4-1ubuntu8.19	loong64	6de51fb8474f03d357ef454ab9e3b4a01172c24b04227d81c05a34f5ad23d88f	6de51fb8474f03d357ef454ab9e3b4a01172c24b04227d81c05a34f5ad23d88f	1	1	0	0	0	0	1	1	0
libpam-systemd_255.4-1ubuntu8.19_loong64.deb	libpam-systemd	255.4-1ubuntu8.19	loong64	56d40996b52ccf36e5b22e8a586b06b021cc565484219cc68bff37db3c8e9efd	56d40996b52ccf36e5b22e8a586b06b021cc565484219cc68bff37db3c8e9efd	2	2	0	0	0	0	2	2	0
libsystemd-dev_255.4-1ubuntu8.19_loong64.deb	libsystemd-dev	255.4-1ubuntu8.19	loong64	3903addfc27e593fe7e17d7aa64355227f6b7d32200017ad128346a2d7da5b81	3903addfc27e593fe7e17d7aa64355227f6b7d32200017ad128346a2d7da5b81	0	0	0	0	0	0	0	0	0
libsystemd-shared_255.4-1ubuntu8.19_loong64.deb	libsystemd-shared	255.4-1ubuntu8.19	loong64	f9fdc37b4cc6b40aef58f6405f4157074044a3a461d02858de8504ce464f3769	f9fdc37b4cc6b40aef58f6405f4157074044a3a461d02858de8504ce464f3769	2	2	0	0	0	0	2	2	0
libsystemd0_255.4-1ubuntu8.19_loong64.deb	libsystemd0	255.4-1ubuntu8.19	loong64	e811609d9b454d0cfe28505c67d4786fc5c3ad423c503910f5214950405914fc	e811609d9b454d0cfe28505c67d4786fc5c3ad423c503910f5214950405914fc	1	1	0	0	0	0	1	1	0
libudev-dev_255.4-1ubuntu8.19_loong64.deb	libudev-dev	255.4-1ubuntu8.19	loong64	36b20bdf2cb61230848390b9580e121ec3ccff38508c4aab31ff7218847dffd3	36b20bdf2cb61230848390b9580e121ec3ccff38508c4aab31ff7218847dffd3	0	0	0	0	0	0	0	0	0
libudev1_255.4-1ubuntu8.19_loong64.deb	libudev1	255.4-1ubuntu8.19	loong64	8113a0a431d5ed697d20a344c5886ad094723e48aa03381e140718322ae42fc2	8113a0a431d5ed697d20a344c5886ad094723e48aa03381e140718322ae42fc2	1	1	0	0	0	0	1	1	0
systemd-dev_255.4-1ubuntu8.19_all.deb	systemd-dev	255.4-1ubuntu8.19	all	125fae3dd6351636965957bb18be826f6a3ddfeaa107c40235bcd4f5af5c5d98	125fae3dd6351636965957bb18be826f6a3ddfeaa107c40235bcd4f5af5c5d98	0	0	0	0	0	0	0	0	0
systemd-oomd_255.4-1ubuntu8.19_loong64.deb	systemd-oomd	255.4-1ubuntu8.19	loong64	24ee404f4c3ea00d8bd97f6eadfd0c2ea32eed46eb285441a8ea4431ef58fd1c	9bca9bc1307346c162661004049374430f7c2cf65764393436c3246280b79b3f	2	2	2	0	2	0	0	2	2
systemd-resolved_255.4-1ubuntu8.19_loong64.deb	systemd-resolved	255.4-1ubuntu8.19	loong64	3c5d947b1071da3ec67fb2c9beb38c3aea43dd098ac10013f2de0541cf9645df	2fa3fec7832b436b83672498914be5d93885534c4aed6ad4bdf440912dfbf1d2	2	2	2	0	2	0	0	2	2
systemd-standalone-sysusers_255.4-1ubuntu8.19_loong64.deb	systemd-standalone-sysusers	255.4-1ubuntu8.19	loong64	94ff4ddb794fe2d1011ec59a43a529459297acc7a268930328e294adf8aa03e8	9477ba4e5f8fa4149a4932f0b37e93b35a2b48df5e1da87ea0555ca3089abc5b	1	1	1	0	1	0	0	1	1
systemd-standalone-tmpfiles_255.4-1ubuntu8.19_loong64.deb	systemd-standalone-tmpfiles	255.4-1ubuntu8.19	loong64	5e595347e3651d545f754958629d73b207181d10d654ed1a237c800fd0509545	d827b56f1f04928a6d78f7cf4dac4d7d476d3abe4bb24a824c2594cb17fccadd	1	1	1	0	1	0	0	1	1
systemd-sysv_255.4-1ubuntu8.19_loong64.deb	systemd-sysv	255.4-1ubuntu8.19	loong64	95b5382d7e299e9887d87ddd0fb7350acec1503cbc75ea8421083e331fb06116	95b5382d7e299e9887d87ddd0fb7350acec1503cbc75ea8421083e331fb06116	0	0	0	0	0	0	0	0	0
systemd-timesyncd_255.4-1ubuntu8.19_loong64.deb	systemd-timesyncd	255.4-1ubuntu8.19	loong64	e29565b01826905c14a51dcf27a30ce448b8048231e827991e4075ee7c514606	a0b75d6e40fc0da3c9255c6ae8a59570cafdff506bf4fdd119faf20a90cbbb05	1	1	1	0	1	0	0	1	1
systemd_255.4-1ubuntu8.19_loong64.deb	systemd	255.4-1ubuntu8.19	loong64	d1263deb5c9c772173434d6fcdce5d092d82b316e5f0d9bf3cfbda8566b3ba15	3d8b947dd467e51cf59616fb8f2d5f414db4bf5699a70b2a219986ee6ec5d019	87	87	40	0	87	0	0	87	87
udev_255.4-1ubuntu8.19_loong64.deb	udev	255.4-1ubuntu8.19	loong64	cfe2c99a42fc42d604c21ee2215ed4edaabfd8b50c9512ccd38311a83a748de7	62c6e6e92b4413b7a0b31ff2c2967e78bf475bd8ad8a56d86c218e602164fd82	10	10	4	0	10	0	0	10	10
```

**统计口径说明**：

- 上表 per-package 的 ELF/TEXTREL 计数求和为旧 `114 ELF / 51 TEXTREL`、新 `114 ELF / 0 TEXTREL`；这是按包分别提取时重复计入了两个同名路径：`usr/bin/systemd-sysusers`（`systemd` 与 `systemd-standalone-sysusers` 都有）与 `usr/bin/systemd-tmpfiles`（`systemd` 与 `systemd-standalone-tmpfiles` 都有；旧版两者均 TEXTREL）。
- 全量根目录合并抽取去重后的统计（`ELF-TRANSITIONS.txt` / 晋升后复验）为：**旧 112 ELF、49 unique TEXTREL、EXEC=102/DYN=10；新 112 ELF、0 TEXTREL、DYN=112；102 个 EXEC→DYN**。这与 T52 报告的 “112 ELF/0 TEXTREL” 一致。
- 旧 T46 `systemd` deb（87 ELF、40 TEXTREL）和 `udev`（10 ELF、4 TEXTREL）是主要变化来源；`systemd-oomd`（2/2）、`systemd-resolved`（2/2）、`systemd-standalone-*`（各 1/1）、`systemd-timesyncd`（1/1）也由非 PIE/TEXTREL 变为 DYN/0 TEXTREL；其余包仅 shared libs/dev/sysv 未变。

## 3. 晋升执行与验证

执行日志：`reports/work/m2-systemd-t52-promotion.log`（含 prep/backup 及 promotion 两段）。

步骤：

1. 确认 backup 完整且旧 19 deb `sha256sum -c SHA256SUMS.old` 通过；确认候选 `sha256sum -c SHA256SUMS.new` 通过。
2. 在 `data/processed/w3-build/` 下同文件系统创建临时 staging 目录，`cp -a` 候选 19 个 `.deb` 并校验 `SHA256SUMS.new`。
3. 逐文件 `mv -f "$STAGE/<name>" "data/processed/w3-build/systemd/<name>"`；每个 rename 原子替换旧文件，目标文件名不增不减。脚本记录 `promotion_moves_done=19`；如任意 rename 失败会执行 rollback（`cp -a` backup 旧 19 deb 回 accepted）并退出 1（本次未触发）。
4. 晋升后验证：
   - accepted `*.deb` 数量 = 19；文件名集合与 T52 候选一致（无差异）。
   - `( cd data/processed/w3-build/systemd && sha256sum -c ../systemd-t46-textrel-backup/SHA256SUMS.new )` **19/19 OK**。
   - `accepted_changes_unchanged=yes`、`accepted_buildinfo_unchanged=yes`（T46 `.changes`/`.buildinfo` 未被替换；与 backup 副本字节一致）。
   - `backup_old_intact=yes`、`candidate_t52_intact=yes`（backup 中旧 deb 与 T52 候选 SHA 均未变；T55 使用候选路径仍安全）。
   - 对 accepted 19 deb 全部重新提取扫描：`accepted_post_elf=112 accepted_post_textrel=0 accepted_post_types={'DYN': 112}`，`T54_POST_PROMOTION_ELF_CHECK=OK`，最终 `T54_PROMOTION_OK`。
5. **未改动** accepted 目录里的其他文件：`src/`、`tools/`、`aux/`、`.ddeb`、`.changes`、`.buildinfo`、`.orig.tar.gz` 等均保留 T46 原样（只替换 19 个 `.deb`）。T52 的 `.ddeb`、`.changes`、`.buildinfo` 留在 `data/processed/m2-t52/systemd/` 候选目录未晋升（任务只要求晋升 19 个 PIE `.deb` 且不得改其他数据 artifact）。因此 accepted 目录的 `.changes`/`.buildinfo` 仍描述 T46 build 元数据，T52 完整 build 元数据在候选目录；需要时可用候选路径或 lead 后续决定是否另行同步元数据。

## 4. 回滚与重新晋升

旧 T46 19 deb 的完整回滚（accepted 路径）：

```bash
cd /data/dsh/ubuntu-loongarch64
BACKUP=$PWD/data/processed/w3-build/systemd-t46-textrel-backup
ACCEPT=$PWD/data/processed/w3-build/systemd
cp -a "$BACKUP/debs"/*.deb "$ACCEPT"/
( cd "$ACCEPT" && sed 's#  debs/#  #' "$BACKUP/SHA256SUMS.old" | sha256sum -c - )
test "$(find "$ACCEPT" -maxdepth 1 -name '*.deb' | wc -l)" = 19 && echo rollback_ok
```

- old `.changes`/`.buildinfo`/`.ddeb` 在 accepted 路径从未被修改，无需回滚；回滚只恢复 19 个 `.deb`。
- 回滚后可用 backup 的 `evidence/` 与 T46 报告文件对照旧 SHA；T52 候选路径保持未动，可随时重新晋升：

```bash
cp -a "$PWD/data/processed/m2-t52/systemd"/*.deb "$PWD/data/processed/w3-build/systemd"/
( cd "$PWD/data/processed/w3-build/systemd" && sha256sum -c ../systemd-t46-textrel-backup/SHA256SUMS.new )
```

- 若重新晋升/回滚后需要额外校验，可重跑：

```bash
python3 - "$PWD/data/processed/w3-build/systemd" <<'PY'
# 全量提取并检查 19 deb、112 ELF、0 TEXTREL（参考 T54 promotion 脚本）
PY
```
（T54 实际校验结果已记入 `m2-systemd-t52-promotion.log`；以上检查逻辑见 T52 报告与 `m2-systemd-textrel-build.sh`。）

## 5. 构建脚本集成检查（需 lead 修复；T54 未改 script/patch/docs）

### 5.1 现状（精确位置）

- **通用构建器 `scripts/bootstrap/build-w3-simple.sh:27-38`**：
  - 循环中 `dest="$BUILDROOT/$pkg/src"`（:31）；仅当 `src` 不存在时 `dpkg-source -x`（:32-34）；随后 `dpkg-buildpackage`（:37-38）。
  - **没有任何 `patches/systemd/*` 应用逻辑**。因此：
    - 若从 fresh extract 走该脚本：systemd 会缺少 `0001`（loong64 seccomp）、`0005`（cross D-Bus interfaces）和 `0006`（PIE/no-TEXTREL）全部补丁。
    - 若复用现有 accepted 源树 `data/processed/w3-build/systemd/src`：该树当前有 `0001`/`0005`，但 **没有 `-Db_pie=true`**（`grep -- '-Db_pie=true' data/processed/w3-build/systemd/src/debian/rules` 无匹配；T52 源树 `data/processed/m2-t52/systemd/src/debian/rules:44` 才有），所以 clean rebuild 会回归非 PIE + DT_TEXTREL。
- **T52 专用构建器 `scripts/test/m2-systemd-textrel-build.sh:42-48`**：是当前唯一按顺序应用 `0001`、`0005`、`0006` 的脚本；它把源码解包到隔离 `OUTROOT`（`data/processed/m2-t52/systemd`）并输出候选 debs；其验证打印 `M2_SYSTEMD_T52_TEXTREL_CHECK=OK` / `M2_SYSTEMD_T52_BUILD_OK`。它不是共享通用构建路径。
- **`patches/systemd/series.append:1-3`**：目前只描述 UEFI `0003` 的复制/追加方法，**没有列出 `0005`/`0006`**（也没有 `0001`）；若 lead 后续以 `series.append` 作为 patch 管线，需要补充 0005/0006 及 0001 的处理说明。`patches/systemd` 当前文件为 `0001`、`0002`、`0003`、`0005`、`0006`（`README.md` 由 lead 维护；T54 未编辑）。
- **T52 rootfs 脚本 `scripts/test/m2-systemd-textrel-rootfs.sh:25`**：默认 `SYSTEMD_DEB_DIR=$REPO/data/processed/m2-t52/systemd`，仍可复现 T52 rootfs；accepted 路径现在包含相同的 PIE debs（候选仍保留供 T55 只读使用）。T49 脚本 `scripts/test/m2-systemd-qemu-rootfs.sh` 仍为历史 T49 行为（含 T49 的 MemoryDenyWriteExecute drop-ins），不作为 T52 后干净 rootfs 的推荐路径。

### 5.2 建议的最小修复（lead 执行）

1. **修改共享构建路径**（二选一）：
   - 在 `scripts/bootstrap/build-w3-simple.sh` 的 `dpkg-source -x` 之后、`dpkg-buildpackage` 之前，对 `pkg=systemd` 按序应用：
     `patches/systemd/0001-debian-enable-loong64-seccomp.patch`、
     `patches/systemd/0005-enable-cross-dbus-interfaces.patch`、
     `patches/systemd/0006-enable-pie-for-loong64-cross.patch`
     （UEFI/全量构建时再追加 `0002`/`0003`；需检查幂等/已应用状态，避免重复 patch 失败）；并保留隔离输出或先备份 accepted。或
   - 为 systemd 建独立 wrapper（复用 `m2-systemd-textrel-build.sh` 的 patch loop），默认输出到隔离目录，不直接覆盖 accepted。
2. 同步 `patches/systemd/series.append`/相关 README/docs（lead 维护）以包含 0005/0006（及 0001）；不要只依赖 `0003`。
3. 在共享 clean build 后增加自动回归检查：19 个 `.deb`；所有 ELF `readelf -d` 无 `TEXTREL`；可执行 ELF 为 DYN；与 `SHA256SUMS.new`/manifest 比对；否则禁止晋升 accepted。T52 专用 builder 已内建判断。

### 5.3 Clean-build 回归命令（建议 lead 在更新共享路径后执行；T54 未运行新 build）

当前可用的隔离回归（不覆盖 accepted/T52 候选）：

```bash
cd /data/dsh/ubuntu-loongarch64
rm -rf "$PWD/data/processed/m2-t52/systemd-regress"
OUTROOT="$PWD/data/processed/m2-t52/systemd-regress" \
M2_T52_BUILD_LOG="$PWD/reports/work/m2-systemd-textrel-regress.log" \
scripts/test/m2-systemd-textrel-build.sh
# 期望输出：M2_SYSTEMD_T52_TEXTREL_CHECK=OK / M2_SYSTEMD_T52_BUILD_OK
grep -E 'M2_SYSTEMD_T52_TEXTREL_CHECK=|M2_SYSTEMD_T52_BUILD_OK' reports/work/m2-systemd-textrel-regress.log
```

若 lead 已把 0006 集成进共享构建器，则在其隔离输出路径上做等价回归（不要直接重写 accepted，先确认 19 deb 名称、0 TEXTREL）：

```bash
# 示例（以 lead 更新后的共享 build-w3-systemd 包装器为准）：
OUTROOT="$PWD/data/processed/m2-t52/systemd-regress" \
scripts/bootstrap/build-w3-systemd.sh systemd:255.4-1ubuntu8.19
# 或对现有 build-w3-simple.sh（更新后）使用隔离 BUILDROOT 后执行同样的
# `dpkg-buildpackage -a loong64 -d -b ...` 流程，并在构建后用 readelf 扫描所有 ELF。
```

## 6. 保留项、约束与证据索引

- **未修改**：T46 报告/日志文件、T52 报告/日志、`scripts/`、`patches/`、`docs/`、`README.md`、`docs/handoff.md`；共享 `reports/work/toolchain-cross-bin/target-shlibs.local`、`target-sysroot`、`dpkg-shlibdeps`。
- **未覆盖**：T52 候选 `data/processed/m2-t52/systemd/`；T49/T52 rootfs/initramfs；原始 `rootfs-w3-m2*`；T46 `.ddeb`/`.changes`/`.buildinfo` 及 `src/`/`tools/`/`aux/`。T55 只读使用的 T52 候选路径在晋升后仍通过 `SHA256SUMS.new` 校验（`candidate_t52_intact=yes`）。
- T46 旧 `.deb` 备份 + 旧 `.changes`/`.buildinfo` + evidence + manifest 位于 `data/processed/w3-build/systemd-t46-textrel-backup/`（12M）。
- 新文件（供 lead review/commit；均为未跟踪）：

```text
reports/work/m2-systemd-t52-promotion-report.md
reports/work/m2-systemd-t52-promotion.log
reports/work/m2-systemd-t52-promotion-manifest.tsv
reports/work/m2-systemd-t52-promotion-elf-transitions.txt
```

- 晋升执行记录（`m2-systemd-t52-promotion.log`）包含：备份 prep、旧/新 SHA 校验、19 次 promotion move、`T54_POST_PROMOTION_ELF_CHECK=OK`、`T54_PROMOTION_OK`。
- 本任务没有新增 systemd 构建；T52 的 19 个 PIE deb 即 accepted 新产物。
