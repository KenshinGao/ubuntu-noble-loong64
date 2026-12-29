# 构建基础设施（Build Farm）最小骨架与 dry-run 说明

> 更新时间：2026-12-26（Asia/Shanghai）
> 负责人：`buildfarm-eng`（T4、T10，M1 准备期）
> 状态：**骨架 + 本地合成样例 dry-run 通过；T10 已为 binutils/libseccomp 真实产物建立
> provenance、L1 队列记录和本地临时仓库；未在宿主验证 sbuild/debootstrap/签名**
> 写入范围：`docs/work/buildfarm*.md`、`scripts/build/`、`manifests/buildfarm-*.yaml`、
> `reports/work/buildfarm-*`、`data/raw/work/buildfarm/`
> 相关文档：[M1 实施计划](../m1-plan.md)、[Bootstrap 设计](../bootstrap-design.md)、
> [软件包兼容性](../package-compatibility.md)、[M0 执行记录](../m0-progress.md)、
> [manifests/build-priorities.yaml](../../manifests/build-priorities.yaml)、
> [manifests/bootstrap-package-set.yaml](../../manifests/bootstrap-package-set.yaml)

本任务只交付脚本骨架、清单模板和本地 dry-run 证据。**没有安装任何宿主包，没有执行
真实 chroot/容器构建，没有下载完整源码集，没有访问或修改宿主系统配置，也没有制作仓库签名。**

> **T10 追加（2026-12-26）**：在 T4 骨架之上，已读取 lead 的 binutils W2 产物和
> seccomp-systemd-eng 的 libseccomp T9 产物（只读），建立 provenance 记录、L1 队列证据、
> 本地未签名 APT 仓库和 `reports/work/buildfarm-t10-*` 报告；详见第 13 节。T10 同样没有
> 运行构建、没有安装宿主包、没有修改 `data/processed/w2-build` 或 `libseccomp-build`。

---

## 1. 结论摘要

1. 已实现 6 个标准库优先的 Python 工具脚本、1 个共享模块和 1 个 dry-run 套件（`scripts/build/`）：
   - `gen_manifests.py`：从现有 M0 索引快照生成固定版本/校验值的源码 pin 清单和构建队列种子；
   - `fetch_sources.py`：按 pin 获取 `.dsc`/orig/debian tar，逐文件 SHA256 校验并校验 `.dsc` 内容；
   - `provenance.py`：构建环境、命令、日志、产物 SHA256 的可追溯记录与校验；
   - `build_queue.py`：队列/状态 JSON（L0–L4/BLOCKED）的初始化、校验、取下一个、更新；
   - `local_repo.py`：M1 本地临时 APT 仓库生成与自检（未签名，M3 再正式化）；
   - `build_one.py`：按队列条目生成/执行单包构建计划（execute 路径未验证）；
   - `templates/`：sbuild/debootstrap/交叉构建/apt 源模板（全部标注“未在宿主验证”）。
2. 已从 M0 的 Ubuntu Sources 索引快照（访问日期 2026-12-26）生成：
   - `manifests/buildfarm-source-pins.yaml`：**66 个源码包、200 个文件**的固定版本与 SHA256；
   - `manifests/buildfarm-queue-seed.yaml`：**64 个队列条目**（T4 初始：63 pending、1 blocked=linux，全部 L0；
     T10 后 binutils/libseccomp 为 succeeded/L1，linux 仍 blocked/L0，其余 61 条 pending/L0）；
   - `manifests/buildfarm-status-schema.yaml` 与 `manifests/buildfarm-local-repo.yaml`。
3. `python3 scripts/build/dryrun_suite.py`：**29 个测试、44 个断言全部 PASS**。
   - 宿主指纹（dpkg 选择哈希、`/etc/os-release`、apt 源列表）运行前后完全一致；
   - 本任务写入范围内无已跟踪文件被修改（共享工作区中其他员工的并发变化单独记录）；
     所有可变输出都在被 Git 忽略的 `data/raw/work/buildfarm/`；
   - 静态扫描确认脚本中没有 `sudo`/`apt-get`/`apt`/`chroot`/`mount`/`systemctl`
     之类的宿主修改命令调用，没有 `shell=True`；
   - 报告文件均为小文件（当前最大 `reports/work/buildfarm-dryrun.json` 约 36.8 KB）。
4. 额外做了一次**非构建**的真实归档校验：按 pin 下载并验证很小的 `hostname`
   源码包（2 个文件，共 14,843 字节），证实真实签名 `.dsc` 解析、URL 拼接和
   SHA256 校验路径可用；随后只做了 `build_one.py --dry-run` 计划，没有执行构建。
5. 主要阻塞/待验证项：交叉工具链未安装（`loongarch64-linux-gnu-gcc` 不存在）、
   `sbuild`/`debootstrap` 未安装、loong64 chroot 不存在、本地仓库签名路径未验证、
   Ubuntu 官方没有 loong64 二进制归档。详见第 11 节。

---

## 2. 设计原则与约束

| 约束 | 落实方式 |
|---|---|
| 不修改宿主 | 所有工具只做只读查询（`dpkg-query`、`--version`、`git status`）；没有安装/删除/升级命令；不执行 chroot/容器 |
| 固定版本 + 校验值 | 所有下载文件在 `buildfarm-source-pins.yaml` 中固定 `version`、`sha256`、`size`；下载后强制校验；`.dsc` 的 `Checksums-Sha256` 与 pin 交叉校验 |
| 可追溯 | 每个构建尝试对应一个 provenance JSON：pin 清单哈希、源码文件哈希、环境快照、命令、日志哈希、产物哈希、结果等级 |
| 不误提交大文件 | 原始源码、下载、日志、仓库、fixtures 全部位于 `data/raw/work/buildfarm/`（`.gitignore` 的 `data/raw/*` 已忽略）；`reports/work/` 只写小报告 |
| 标准库优先 | 运行时脚本只用 Python 3.12 标准库；PyYAML 仅用于读取/生成 YAML 便利，缺失时对 JSON 有效内容可回退 |
| 不混入 Debian 二进制 | 仓库生成器只索引目标架构 `loong64`/`all` 的 `.deb`，外来架构会被跳过并在计划中列出 |
| 状态规则可机读 | `manifests/buildfarm-status-schema.yaml` 定义状态集合、字段与 L0–L4/BLOCKED 规则，队列工具依此校验 |
| 失败可见 | 校验失败返回非零退出码且不写入半成品（下载使用 `.part` 临时文件）；队列校验失败不持久化修改 |

---

## 3. 文件清单

### 3.1 脚本（`scripts/build/`）

| 文件 | 作用 | 状态 |
|---|---|---|
| `buildfarm_common.py` | 共享：哈希、Deb822 解析、pin/dsc 校验、只读环境快照、Git 只读查询、dpkg 版本比较 | dry-run 覆盖 |
| `gen_manifests.py` | `pins`：从 `data/raw/ubuntu/*_Sources.gz` 生成 pin 清单；`queue`：生成队列种子 | 已实际运行 |
| `fetch_sources.py` | 固定版本/校验值获取源码；`--dry-run`（默认）/`--execute` | 合成镜像 + 真实小包验证 |
| `provenance.py` | provenance 记录创建/追加/结果/校验；`env` 环境快照 | dry-run 覆盖 |
| `build_queue.py` | 队列初始化、校验、`next`、`set`、`summary`、`list` | dry-run 覆盖 |
| `local_repo.py` | 本地 APT 仓库 `generate`/`verify`；签名骨架 | 未签名路径已验证；签名未验证 |
| `build_one.py` | 单包构建计划/执行包装；默认 dry-run | 仅 dry-run 计划已验证；execute 未验证 |
| `dryrun_suite.py` | 合成样例端到端 dry-run + 宿主不变断言 | 已运行 PASS |
| `t10_record.py` | T10：校验真实产物、生成 provenance/evidence、本地仓库、刷新队列并写报告 | 已对 binutils/libseccomp 真实产物运行 |
| `templates/` | sbuild/debootstrap/交叉环境/apt 源模板与 README | **未在宿主验证** |

### 3.2 清单（`manifests/buildfarm-*.yaml`）

| 文件 | schema | 说明 |
|---|---|---|
| `buildfarm-source-pins.yaml` | `buildfarm-source-pins/v1` | 66 个源码包的固定版本、suite/component、pool 目录、文件 SHA256/size、索引快照哈希 |
| `buildfarm-queue-seed.yaml` | `buildfarm-queue-seed/v1` | 64 个 M1 队列条目（来自 `build-priorities.yaml` 的 stage 1–5 + `linux`）；初始 L0，T10 后 binutils/libseccomp 为 L1 |
| `buildfarm-status-schema.yaml` | `buildfarm-status-schema/v1` | 队列/状态字段、合法状态、等级规则 |
| `buildfarm-local-repo.yaml` | `buildfarm-local-repo/v1` | M1 本地临时仓库配置（suite/component/arch/签名占位） |
| `buildfarm-evidence.yaml` | `buildfarm-evidence/v1` | T10 真实产物证据覆盖层：provenance 路径、日志、产物列表、证据与尝试次数 |
| `buildfarm-t10-inputs.yaml` | `buildfarm-t10-inputs/v1` | T10 输入清单：真实产物目录、校验值文件、构建日志、命令与环境 |

### 3.3 报告与运行数据

- `reports/work/buildfarm-dryrun.json`：dry-run 结构化结果（测试/断言/环境指纹/输出清单）；
- `reports/work/buildfarm-dryrun.txt`：dry-run 人工可读摘要；
- `reports/work/buildfarm-queue-summary.json`：当前运行时队列的只读统计；
- `reports/work/buildfarm-buildplan-hello.json`：合成样例的交叉构建计划示例；
- `reports/work/buildfarm-t10-summary.md`：T10 人工可读摘要；
- `reports/work/buildfarm-t10-artifacts-verify.json`：T10 产物 SHA256/架构/元数据校验；
- `reports/work/buildfarm-t10-provenance-verify.json`：T10 provenance 校验结果；
- `reports/work/buildfarm-t10-repo-verify.json`：T10 本地仓库校验与外来架构跳过检查；
- `reports/work/buildfarm-t10-queue-summary.json`：T10 后的队列统计；
- `data/raw/work/buildfarm/`（Git 忽略）：
  - `queue/queue.json`：运行时队列状态（64 条；T10 后 2 条 succeeded/L1、61 条 pending/L0、1 条 blocked/L0）；
  - `dryrun/`：合成样例（fixture mirror、源码、provenance、仓库、debs）；
  - `sources/hostname_3.23+nmu2ubuntu2/`：真实小包下载验证（2 个文件 + `source.json`）；
  - `sources/binutils_2.42-4ubuntu2.12/`、`sources/libseccomp_2.5.5-1ubuntu3.1/`：T10 按 pin 校验的源码（3 + 4 个文件）；
  - `provenance/t10-binutils-*.json`、`provenance/t10-libseccomp-*.json`：T10 provenance 记录；
  - `t10-debs/`：T10 仓库输入的 `.deb` 符号链接；`repo-t10/`：T10 生成的本地仓库；
  - 后续运行还会生成 `sources/`、`logs/`、`provenance/`、`repo/`、`build/`。

---

## 4. 数据布局与隔离

```
data/raw/work/buildfarm/          # Git 忽略（.gitignore: data/raw/*）
├── sources/<source>_<version>/   # 按 pin 获取的 .dsc / orig / debian tar + source.json
├── logs/<queue-id>/<UTC>.log     # 构建日志（execute 时）
├── provenance/<build-id>.json    # provenance 记录
├── queue/queue.json              # 运行时队列状态
├── repo/                         # local_repo.py 生成的临时 APT 仓库
└── dryrun/                       # dryrun_suite.py 合成样例（每次运行重建）
reports/work/buildfarm-*          # 纳入 Git 的小报告（< 256 KiB 约束）
manifests/buildfarm-*.yaml        # 纳入 Git 的清单/配置
scripts/build/                    # 纳入 Git 的脚本与模板
```

`git check-ignore` 已验证 `data/raw/work/buildfarm/...` 被忽略，而 `reports/work/buildfarm-*`
不被忽略（只提交小报告）。下载/仓库输出路径通过 `ensure_under(..., WORK_DIR)` 限制在
工作区数据目录内；`reports/` 输出限制为 `reports/work/buildfarm-*`。

---

## 5. 组件设计与用法

### 5.1 源码 pin 清单（`gen_manifests.py pins`）

生成命令（只读本地索引，不联网）：

```bash
cd /data/dsh/ubuntu-loongarch64
python3 scripts/build/gen_manifests.py pins
# 输出 manifests/buildfarm-source-pins.yaml
```

输入：`data/raw/ubuntu/*_Sources.gz`（M0 快照）、`manifests/bootstrap-package-set.yaml`
（`runtime_minimum.sources` + `self_hosting_seed.additional_sources`），并额外加入
`linux`、`kmod`、`iproute2`、`net-tools`、`initramfs-tools`（默认 `--extra-source`）。

选择规则：

- 只考虑 `noble-updates`、`noble-security`、`noble` 三个 suite（排除 `noble-proposed`、
  `noble-backports`）；
- 同一源码包取 **dpkg 版本最高者**；版本相同按 suite `noble-updates > noble-security > noble`、
  组件 `main > universe > restricted > multiverse` 决胜；
- 记录 `.dsc`、orig tar（及 `.asc` 签名等）、`.debian.tar.*` 全部文件的 SHA256 与大小。

当前结果：66 个源码包、200 个文件；清单内 `index_snapshot` 记录所用 12 个索引文件的
SHA256/大小（便于说明 pin 的来源快照）。

> 版本说明：pin 选择的是 2026-12-26 索引中 `noble-updates`/`noble-security`/`noble`
> 的最高版本，因此部分包的版本比 `manifests/package-status.csv` 中记录的更早/更新版
> （例如 `apt 2.8.4ubuntu0.1`、`glibc 2.39-0ubuntu8.14`、`linux 6.8.0-163.163`）；
> M1 构建应以本 pin 清单为固定输入，而不是直接沿用旧文档里的版本字符串。

> **注意**：pin 是 **2026-12-26 快照**，不是永久不变的归档。归档会更新，刷新方法就是重新
> 运行 `gen_manifests.py pins`；每次下载仍以 pin 的 SHA256 为准，若归档文件被替换会直接失败，
> 不会静默接受新内容。`manifests/buildfarm-queue-seed.yaml` 当前记录的是生成时的 pin 哈希，
> 刷新 pin 后需重新生成/初始化队列（见 5.4）。

### 5.2 固定版本/校验值获取（`fetch_sources.py`）

```bash
# 默认 dry-run：只打印计划，不联网、不写文件
python3 scripts/build/fetch_sources.py --dry-run --package hostname

# 全量 dry-run（66 个包的计划，输出较大，可重定向）
python3 scripts/build/fetch_sources.py --dry-run > /tmp/buildfarm-fetch-plan.json

# 真正下载并校验（写入 data/raw/work/buildfarm/sources/）
python3 scripts/build/fetch_sources.py --execute --package hostname
python3 scripts/build/fetch_sources.py --execute                 # 全部 66 个包（约 604 MiB 源码）
```

行为：

1. 每个文件先检查目标目录是否已存在：
   - 存在且 SHA256/大小与 pin 一致 → `present`（幂等，不重复下载）；
   - 存在但哈希不符 → `mismatch`，**报错且不覆盖**，提示人工先检查/删除；
   - 不存在 → dry-run 为 `to_download`；`--execute` 时下载到 `.part`，校验大小与 SHA256 后
     原子重命名。
2. `--execute` 在文件校验通过后解析 `.dsc`（支持 PGP clearsign armor）：
   - `Source`/`Version` 必须与 pin 一致；
   - `.dsc` 的 `Checksums-Sha256` 必须覆盖 pin 中除 `.dsc` 自身外的每个文件，且哈希/大小一致；
   - `.dsc` 中不得出现 pin 之外的文件（防注入/不一致）。
3. 成功后写 `source.json`（schema `buildfarm-source/v1`），记录来源 suite/component、
   mirror、pin 清单路径、文件哈希与抓取时间。

退出码：`0` 成功（dry-run 无错误即成功）；`2` 任一 pin/文件/dsc 校验或下载失败
（JSON 的 `errors` 列出全部失败，不静默忽略）。

> 真实归档验证（本次 M0/M1-prep 额外执行，非构建）：
> ```
> python3 scripts/build/fetch_sources.py --execute --package hostname
> ```
> 结果：`hostname 3.23+nmu2ubuntu2`（`noble/main`，native 3.0 格式，已签名 `.dsc`）下载
> 2 个文件（`.dsc` 1567 B、`hostname_3.23+nmu2ubuntu2.tar.xz` 13276 B），SHA256 与 pin 一致，
> `.dsc` 校验通过；未执行任何构建。目录：`data/raw/work/buildfarm/sources/hostname_3.23+nmu2ubuntu2/`。

### 5.3 Provenance 记录（`provenance.py`）

schema：`buildfarm-provenance/v1`（JSON）。字段：

| 字段 | 内容 |
|---|---|
| `build_id` | 构建尝试标识（`<queue-id>-<UTC时间戳>`，字符受限） |
| `created_at` / `updated_at` | UTC ISO 时间 |
| `target` | 目标架构 `loong64`、发行版 `noble` |
| `source` | 源码包名/版本/suite/component/pool 目录、pin 清单路径与 SHA256、`.dsc` 文件记录、全部源码文件 `{path,sha256,size}` |
| `builder` | `agent`、声明的 `host_role`（`unknown`/`amd64-cross`/`loong64-native`/`loong64-qemu`）及说明 |
| `environment` | 只读宿主快照：captured_at、hostname、platform（system/release/machine/python）、`/etc/os-release` 字段、dpkg 选择（count + SHA256 + 完整 `package\tversion\tarch` 列表）、apt 源文件哈希、工具版本/路径（dpkg、dpkg-buildpackage、gcc、loongarch64-linux-gnu-gcc、qemu、sbuild、debootstrap、gpg、git、python3） |
| `commands[]` | 每条 `{argv, log{path,sha256,size}, exit_code, started_at, finished_at}` |
| `logs[]` | 额外日志文件记录（同样 `{path,sha256,size}`） |
| `artifacts[]` | 产物 `{path,sha256,size,type,package?}`（.deb/.buildinfo/.changes 等） |
| `result` | `{build_state, compatibility_level, blocked_reason}` |

CLI 用法：

```bash
# 记录一次只读环境快照
python3 scripts/build/provenance.py env --output data/raw/work/buildfarm/env-snapshot.json

# 用已校验的源码目录创建记录（会再次校验 pin/.dsc）
python3 scripts/build/provenance.py init \
  --build-id hello-1.0-1-20261226T000001Z \
  --source hello --version 1.0-1 \
  --source-dir data/raw/work/buildfarm/sources/hello_1.0-1 \
  --host-role amd64-cross \
  --output data/raw/work/buildfarm/provenance/hello-1.0-1-20261226T000001Z.json

# 构建后追加命令与日志（不负责执行命令）
python3 scripts/build/provenance.py add-command \
  --record data/raw/work/buildfarm/provenance/hello-test.json \
  --log data/raw/work/buildfarm/logs/hello.log --exit-code 0 \
  -- dpkg-buildpackage -a loong64 -us -uc -b

# 追加产物；设置结果；校验全部哈希
python3 scripts/build/provenance.py add-artifact --record ... --path .../hello_1.0-1_loong64.deb --type deb --package hello
python3 scripts/build/provenance.py set-result --record ... --build-state succeeded --level L1
python3 scripts/build/provenance.py verify --record ...
```

`verify` 会重新计算 pin 清单、源码文件、`.dsc` 内容、命令日志、额外日志、所有产物的
SHA256/大小，并检查等级规则（L1–L4 需要 `succeeded`、至少一个产物、至少一条命令；
BLOCKED 需要原因）。任何不一致返回退出码 2。

### 5.4 构建队列/状态（`build_queue.py` + schema）

- 运行时队列：`data/raw/work/buildfarm/queue/queue.json`（schema `buildfarm-queue/v1`，Git 忽略）；
- 种子清单：`manifests/buildfarm-queue-seed.yaml`（由 `gen_manifests.py queue` 生成）；
- 规则清单：`manifests/buildfarm-status-schema.yaml`。

条目字段（最小 schema）：

| 字段 | 说明 |
|---|---|
| `id` | 唯一 ID（`<source>-<version>` 清洗后的安全字符） |
| `source` / `version` / `suite` / `component` | 对应 pin |
| `stage` / `priority` | 来自 `build-priorities.yaml`，priority 越小越先 |
| `work_package` | M1 工作包映射（W2/W3/W4/W5） |
| `build_state` | `pending`、`queued`、`running`、`succeeded`、`failed`、`blocked` |
| `compatibility_level` | `L0`、`L1`、`L2`、`L3`、`L4`、`BLOCKED`（定义见 `docs/package-compatibility.md` 第 1 节） |
| `blocked_reason` | 阻塞原因；`blocked` 状态或 `BLOCKED` 等级必须非空 |
| `attempts` | 进入 `running` 时自动 +1 |
| `provenance` | provenance 记录路径（L1+ 必填） |
| `logs[]` / `artifacts[]` | `{path,sha256,size}` 列表（L1+ 至少各一项） |
| `verification_evidence[]` | L2+ 必填的安装/功能/稳定性/升级/安全/性能测试证据（字符串/引用） |
| `updated_at` / `notes` | 更新 UTC 时间、备注 |

等级规则（与 schema 一致）：

- `L0`：未评估/无构建证据（**当前全部 64 条均为 L0**，与 M0 结论一致）；
- `L1`：`build_state=succeeded`、provenance 非空、至少一个产物、至少一条日志/命令；
- `L2`：L1 + 非空 `verification_evidence`（安装/卸载测试）；
- `L3`：L2 + 核心功能测试证据；
- `L4`：L3 + 稳定性、升级、安全、性能测试证据；
- `BLOCKED`：必须给出 `blocked_reason`。

当前种子（64 条，stages 1–5 + `linux`）：

- stage 1（W2 工具链）：`binutils`、`gcc-14`、`glibc`、`gcc-13`；
- stage 2（W3）：`dpkg`、`base-files`、`base-passwd`、`bash`、`coreutils` 等 17 个；
- stage 3（W3）：最小运行时的库/Shell 集合 30 个；
- stage 4（W4）：`make-dfsg`、`pkgconf`、`python3.12`、`python3-defaults`、`debhelper`、`libseccomp`；
- stage 5（W4）：`systemd`、`apt`、`kmod`、`iproute2`、`net-tools`、`initramfs-tools`；
- stage 8 的 `linux`（W5）：因 Ubuntu Noble `linux` 的 `Architecture` 字段排除 loong64，
  初始 `build_state=blocked`、`blocked_reason` 写明需内核配置/打包工作；等级仍为 L0（不擅自提升为 BLOCKED 等级）。

CLI：

```bash
python3 scripts/build/build_queue.py init --force        # 从 seed 初始化 data/raw/work/buildfarm/queue/queue.json
python3 scripts/build/build_queue.py validate            # 校验运行时队列
python3 scripts/build/build_queue.py summary             # 统计（状态/等级/阻塞/下一个）
python3 scripts/build/build_queue.py list --state pending
python3 scripts/build/build_queue.py next                # 取最高优先级 pending 条目
python3 scripts/build/build_queue.py next --mark-queued  # 取并标记 queued
python3 scripts/build/build_queue.py set --id <id> --build-state running
python3 scripts/build/build_queue.py set --id <id> --build-state succeeded --level L1 \
  --provenance <prov.json> --log <log> --artifact <deb> --evidence "install test: ..."
```

`set` 在持久化前对整队列重新校验；非法状态、缺证据的 L1+、缺原因的 blocked 都会返回
退出码 2 并且不写文件。`next` 选 `pending` 中 `(priority, id)` 最小者；没有待办时输出
`{"entry": null}` 并返回 0。

### 5.5 本地临时 APT 仓库（`local_repo.py`）

配置：`manifests/buildfarm-local-repo.yaml`（suite `noble-loong64-local`、component `main`、
architecture `loong64`、signing 占位）。**仅用于 M1 本地测试，未签名（`trusted=yes`），M3 再正式化。**

```bash
# 默认 dry-run：解析 .deb、打印计划，不写文件
python3 scripts/build/local_repo.py generate --config manifests/buildfarm-local-repo.yaml \
  --debs-dir /path/to/debs --out data/raw/work/buildfarm/repo --dry-run

# 生成仓库
python3 scripts/build/local_repo.py generate --config manifests/buildfarm-local-repo.yaml \
  --debs-dir /path/to/debs --out data/raw/work/buildfarm/repo --execute

# 自检：Release 校验和、Packages.gz 一致性、Packages 中每个 Filename 的存在性/大小/SHA256
python3 scripts/build/local_repo.py verify --config manifests/buildfarm-local-repo.yaml \
  --repo data/raw/work/buildfarm/repo
```

生成的布局：

```
<out>/pool/<component>/<prefix>/<source>/<file>.deb
<out>/dists/<suite>/<component>/binary-loong64/Packages
<out>/dists/<suite>/<component>/binary-loong64/Packages.gz
<out>/dists/<suite>/Release
<out>/dists/<suite>/InRelease      # 仅 --sign-key（或配置启用签名）时；未验证
<out>/dists/<suite>/Release.gpg    # 仅 --sign-key（或配置启用签名）时；未验证
```

要点：

- `.deb` 控制信息由工具自行解析（ar + tar.gz/xz/bz2）；control 为 zstd 时回退调用宿主
  `dpkg-deb -f`（只读）。只索引 `Architecture: loong64` 或 `all`；其他架构（例如现有
  `data/raw/debs/*.deb` 均为 amd64）会被跳过并在计划的 `skipped_foreign_arch` 中列出，
  不会混入 loong64 仓库；重复的 `(Package, Version, Architecture)` 会直接报错。
- `Packages` 中包含 `Package`/`Version`/`Architecture`/`Maintainer`/`Depends`/`Description`
  等控制字段，以及 `Filename`、`Size`、`MD5sum`、`SHA1`、`SHA256`；
  `Release` 含 `MD5Sum`/`SHA1`/`SHA256`/`SHA512` 四套索引校验和。
- 签名为**骨架**：使用 `gpg --clearsign` 生成 `InRelease`、`gpg --armor --detach-sign` 生成
  `Release.gpg`，支持配置 `signing.passphrase_file`；本次未生成/使用任何密钥，该路径**未验证**。
  M1 本地测试默认未签名，apt 源示例见 `scripts/build/templates/apt-source-local.list`。
- 未生成 `Sources` 索引（M1 安装测试只需要二进制 Packages）；M3 正式仓库再补全。

### 5.6 单包构建包装（`build_one.py`）

```bash
# 默认 dry-run：校验队列条目与 pin/源码，打印完整命令与环境，不执行
python3 scripts/build/build_one.py --queue data/raw/work/buildfarm/queue/queue.json \
  --id hostname-3.23+nmu2ubuntu2 --mode cross --dry-run

# 生成计划 JSON（可写到 reports/work/buildfarm-*）
python3 scripts/build/build_one.py ... --mode sbuild --plan-output reports/work/buildfarm-buildplan-<id>.json

# 真正执行（M0/M1-prep 不运行；需工具链/chroot 就绪）
python3 scripts/build/build_one.py --queue ... --id ... --mode cross --execute
```

- `cross` 模式（默认）：在 amd64 Noble 宿主使用官方交叉工具链，计划命令为
  `dpkg-buildpackage -a loong64 -us -uc -b`（可选 `--skip-builddeps-check` 追加 `-d`），
  环境变量：`DEB_BUILD_OPTIONS="nocheck nodoc"`、`DEB_BUILD_PROFILES="stage1 cross"`、
  `DEB_HOST_ARCH=loong64`、`DEB_HOST_GNU_TYPE=loongarch64-linux-gnu`、
  `DEB_BUILD_GNU_TYPE`（由 `dpkg-architecture` 探测/回退映射）、`LC_ALL=C.UTF-8`。
- `sbuild` 模式：计划命令为
  `sbuild --arch=loong64 --dist=noble --chroot-mode=unshare --build-dir <...> <dsc>`，
  依赖 M1 的 loong64 chroot 与 `templates/sbuild-loong64-*.conf`；**未验证**。
- 入口保护：队列条目为 `blocked` 或等级 `BLOCKED` 时直接拒绝（退出码 2）；dry-run 不创建
  日志/provenance、不改队列；`--plan-output` 仅允许写到 `data/raw/work/buildfarm/` 或
  `reports/work/buildfarm-*`。
- `--execute` 路径（**未执行、未验证**）设计为：创建 provenance → 队列置 `running`
  （attempts+1）→ 运行命令并写日志 → 记录命令/日志 → 收集 `*.deb`/`*.buildinfo`/`*.changes`
  → 成功则 `L1` + 队列 `succeeded`；失败则 `L0` + 队列 `failed`，日志与 provenance 保留。
  若命令退出 0 但没有任何 `.deb`，按失败处理（避免把空结果当成功）。

### 5.7 配置模板（`scripts/build/templates/`，全部未在宿主验证）

| 模板 | 说明 | 前置/风险 |
|---|---|---|
| `sbuild-loong64-native.conf` | 原生 loong64 宿主/loong64 chroot 的 sbuild 配置 | 需 M1 宿主验证键名（`man sbuild.conf`）；`$chroot_mode='unshare'` 的可用性待验证 |
| `sbuild-loong64-qemu.conf` | amd64 宿主 + `qemu-user-static` binfmt 运行 loong64 chroot | 需确认 `/proc/sys/fs/binfmt_misc/qemu-loongarch64` 与 chroot 已存在；QEMU 结果不等于真机兼容性 |
| `debootstrap-loong64.sh` | 两阶段 `debootstrap --foreign --variant=minbase` 骨架 | **不能**对 `archive.ubuntu.com` 直接运行：Ubuntu 无 loong64 二进制归档；`MIRROR` 必须指向项目本地镜像（种子 `.deb` 生成后） |
| `dpkg-buildpackage-cross.env` | 交叉构建环境变量模板 | `stage1 cross` 需逐包验证；部分包需裁剪 Build-Depends |
| `apt-source-local.list` | M1 本地仓库源（`[trusted=yes]`） | 仅 M1 本地测试；M3 用签名仓库替换 |

---

## 6. 输入/输出与退出码

| 脚本 | 输入 | 输出 | 非零退出码 |
|---|---|---|---|
| `gen_manifests.py pins` | `data/raw/ubuntu/*_Sources.gz`、`bootstrap-package-set.yaml` | `manifests/buildfarm-source-pins.yaml` | 2：缺源包/结构异常 |
| `gen_manifests.py queue` | pins、`build-priorities.yaml` | `manifests/buildfarm-queue-seed.yaml` | 2：pin 缺失/重复 stage |
| `fetch_sources.py` | pins、`--mirror`（或清单 mirror） | dry-run：stdout JSON；execute：`sources/<...>/` + `source.json` | 2：哈希/大小/dsc/下载失败 |
| `provenance.py` | pins、源码目录、日志、产物 | `data/raw/work/buildfarm/provenance/*.json` 等 | 2：校验/等级规则/参数错误 |
| `build_queue.py` | seed、schema | `data/raw/work/buildfarm/queue/queue.json`、stdout JSON | 2：校验失败/非法更新/条目不存在 |
| `local_repo.py generate` | `buildfarm-local-repo.yaml`、`.deb` 目录 | dry-run：计划 JSON；execute：`<out>/pool/...`、`dists/...` | 2：架构/重复包/解析/gpg 失败 |
| `local_repo.py verify` | 仓库目录 | stdout JSON（`ok`/`issues`） | 2：校验失败 |
| `build_one.py` | 队列、pins、源码目录 | dry-run：计划（可选计划 JSON）；execute：日志/provenance/产物/队列更新 | 2：入口/工具缺失/校验失败；execute 时返回构建命令退出码 |
| `dryrun_suite.py` | 自带合成样例 | `reports/work/buildfarm-dryrun.{json,txt}`、队列摘要、计划示例 | 1：任一测试/断言失败 |

---

## 7. 失败处理与状态机

- **下载**：先写 `.part`；大小或 SHA256 不符即删除 `.part`、保留已存在文件不动，JSON
  `errors` 与退出码 2 明确报告；已有文件不匹配时不会覆盖。
- **`.dsc` 不一致**：`Source`/`Version`/文件列表/哈希任一不一致即失败（防止 pin 与归档内容错配）。
- **队列**：修改前加载、修改后整队列校验；不合法则不写文件。`blocked` 或 `BLOCKED` 条目
  不会被 `build_one` 执行。`running` 时 attempts+1，崩溃后条目保持 `running`，需要人工
  用 `set --build-state failed --note ...` 或重新排队，不会自动重试。
- **仓库**：只接受 `loong64`/`all`；重复 `(Package,Version,Architecture)` 报错；签名失败
  返回非零（此时 `Release` 可能已写入但仍为未签名状态，M1 本地测试不受影响）。
- **构建（execute，未验证）**：失败时记录日志、provenance `failed`/`L0`、队列 `failed`；
  退出码非零向上传递；若退出 0 但没有 `.deb` 也视为失败。

---

## 8. 可追溯性链

```
data/raw/ubuntu/*_Sources.gz (12 个索引 SHA256 记录在 pins.index_snapshot)
        │ gen_manifests.py pins
        ▼
manifests/buildfarm-source-pins.yaml (version + 每个文件 SHA256/size)
        │ fetch_sources.py --execute
        ▼
data/raw/work/buildfarm/sources/<source>_<version>/ (.dsc + tarballs + source.json)
        │ provenance.py init（复核 pin 与 .dsc）
        ▼
provenance JSON（环境快照 + 命令/日志哈希 + 产物哈希 + 结果等级）
        │ add-command / add-artifact / set-result
        ▼
队列条目（provenance 路径 + logs/artifacts 哈希 + L0–L4/BLOCKED + 证据）
        │ local_repo.py generate
        ▼
本地仓库 Packages/Packages.gz/Release（索引与产物 SHA256；M3 再加签名 InRelease）
```

规则：

1. 每个最终 rootfs 中的二进制都必须能回溯到 Ubuntu Noble 源码包 + 补丁 + 构建环境 +
   日志 + 产物 SHA256；**不得把 Debian 二进制包安装进最终 rootfs 或仓库**。
2. `Architecture: all` 的 Ubuntu Noble 包若仅作为种子复用，也必须在队列/provenance 中
   记录来源并最终重建发布（M3）。
3. 原始源码、日志、仓库、构建产物都在 Git 忽略目录；提交进 Git 的只有小报告、清单和脚本。
4. 本次 dry-run 的合成样例仅用于验证脚本逻辑，**不是构建产物，也不得作为软件包来源**。

---

## 9. 与 M1 工作包的衔接

| M1 工作包 | 使用方式 | 当前状态 |
|---|---|---|
| W1 宿主准备与可复现性 | 用 `provenance.py env` 记录宿主；核对 pins 中交叉工具链条目版本；安装后把 `dpkg-query` 快照与该记录对比 | 工具就绪；`loongarch64-linux-gnu-gcc`/`sbuild`/`debootstrap` 尚未安装，`dpkg-buildpackage` 已在宿主 |
| W2 工具链源码构建 | `fetch_sources.py --execute --package binutils --package gcc-14 --package glibc --package gcc-13`；`build_one.py --mode cross`；`provenance.py` 记录日志/产物 | 源码获取与计划已验证（小包真实路径；合成样例）；真实构建未执行 |
| W3 最小 rootfs | 按队列 stage 2/3 顺序 `next`/`build_one`；用 `local_repo.py` 汇总 `.deb`；`debootstrap` 模板指向本地镜像组装 rootfs | 仓库生成/校验已用合成 `.deb` 验证；rootfs 未组装 |
| W4 原生自举与构建工具 | 在 loong64 rootfs 中使用 `build_one.py --mode sbuild` 与 `stage1/nocheck/nodoc`；每次构建入队列/provenance | sbuild 仅计划；需 chroot 与 sbuild 配置验证 |
| W5 内核头文件与内核配置 | 队列中 `linux` 初始为 blocked；W5 需要先修改源码/配置后重新生成 pin/队列条目并附证据 | 未开始；阻塞原因已记录 |
| W6 补丁与 Build-Depends | libseccomp 补齐 loong64 补丁后，在 provenance 中记录补丁来源/版本；队列备注已提示先禁用 seccomp | 未开始 |
| W7 测试 | 测试证据写入队列 `verification_evidence`；L2/L3/L4 必须有对应证据 | 仅框架字段；无真实测试 |
| W8 文档与交付 | 用 `reports/work/buildfarm-*` 和队列摘要更新里程碑报告 | 本任务产出已就绪 |

**M1 宿主就绪后的推荐首轮命令（尚未执行，需 lead/用户确认后）：**

```bash
# 1) 复核 pin 快照并按需刷新（会改变 pin 哈希，需同步重新生成队列）
python3 scripts/build/gen_manifests.py pins
python3 scripts/build/gen_manifests.py queue
python3 scripts/build/build_queue.py init --force

# 2) 获取 W2 源码（按包逐个执行，避免一次性下载全部）
python3 scripts/build/fetch_sources.py --execute --package binutils --package gcc-14 \
  --package glibc --package gcc-13
# W5 的 linux 源码单独按需获取（约 233 MiB，先确认磁盘/带宽）
python3 scripts/build/fetch_sources.py --execute --package linux

# 3) 先 dry-run 检查计划与工具可用性，再决定 --execute
python3 scripts/build/build_one.py --queue data/raw/work/buildfarm/queue/queue.json \
  --id binutils-2.42-4ubuntu2.12 --mode cross --dry-run

# 4) 每次实际构建后验证 provenance 并查看队列统计
python3 scripts/build/provenance.py verify --record <prov.json>
python3 scripts/build/build_queue.py validate
python3 scripts/build/build_queue.py summary
```

> 说明：`linux-libc-dev` 不是独立源码包名，W5 的 `linux-libc-dev` 由 `linux` 源码构建；
> 交叉包 `linux-libc-dev-loong64-cross` 只可作为 S1 头文件输入，不能进入最终仓库。

---

## 10. 本次 dry-run 结果与证据

- 命令：`python3 scripts/build/dryrun_suite.py`（可重复运行；每次重建 `data/raw/work/buildfarm/dryrun/`）；
- 结果：**PASS**，29 个测试、44 个断言（`reports/work/buildfarm-dryrun.txt` / `.json`）；
- 覆盖：
  1. `fetch_sources.py` dry-run（不联网、不建目录）、file:// 合成镜像下载、幂等重复下载、
     错误 SHA256 被拒绝且无 `.part` 残留；
  2. `provenance.py` init（只读环境快照 + pin/dsc 校验）、add-command/add-artifact/
     set-result、verify 通过、篡改产物后 verify 失败、blocked 缺原因被拒绝；
  3. `build_queue.py` init/validate/next/next --mark-queued/set running（attempts=1）/
     set succeeded L1/缺证据的 L1 被拒绝且不落盘/summary；
  4. `build_one.py` cross 与 sbuild 两种 dry-run 计划、blocked 条目被拒绝、不创建日志；
  5. `local_repo.py` 合成 `.deb` 的 dry-run 与 execute 生成、Packages/Release 内容检查、
     `verify` 通过；现有 `data/raw/debs/*.deb`（3 个 amd64）全部被跳过；
  6. 宿主指纹前后一致（dpkg 计数 1481、`dpkg_sha256=be030b59…`、
     `os_release_sha256=ac241b17…`、apt 源哈希）；本任务范围内无已跟踪文件变化
     （其他员工在共享工作区的并发变化不影响本套件结论，报告中单独列出）；
     静态扫描无禁用命令、无 `shell=True`；报告大小均小于 256 KiB。
- 运行时队列：64 条（63 pending、1 blocked=linux），等级全部 L0，下一个待办为
  `binutils-2.42-4ubuntu2.12`（`reports/work/buildfarm-queue-summary.json`）。
- 真实归档小包校验（额外、非构建）：`hostname 3.23+nmu2ubuntu2` 2 个文件已下载并校验通过；
  `build_one.py --dry-run` 显示 `dpkg-buildpackage` 存在（`/usr/bin/dpkg-buildpackage`）、
  `loongarch64-linux-gnu-gcc` 与 `sbuild` 缺失、`qemu-loongarch64-static` 存在。
- 报告文件（均为 644 权限、小文件）：
  - `reports/work/buildfarm-dryrun.json`（约 36.8 KB）
  - `reports/work/buildfarm-dryrun.txt`（约 5.3 KB）
  - `reports/work/buildfarm-queue-summary.json`（约 1.0 KB）
  - `reports/work/buildfarm-buildplan-hello.json`（约 1.6 KB）

---

## 11. 风险与待验证项

| 项 | 状态/风险 | 处理建议 |
|---|---|---|
| PyYAML 依赖 | 宿主 PyYAML 6.0.1 可用；运行时脚本对清单 YAML 需要 PyYAML（JSON 有效内容可回退） | 若 M1 宿主无 PyYAML，可 `pip`/系统包安装前由 lead 确认，或把清单转成 JSON 等价文件 |
| pin 快照漂移 | 归档会更新；当前 66 包是 2026-12-26 快照（含 `noble-updates`/`noble-security` 当前版本） | 每次 M1 构建前刷新 pin 并重新初始化队列；下载始终校验 SHA256 |
| 真实交叉构建参数 | `dpkg-buildpackage -a loong64`、`DEB_BUILD_PROFILES="stage1 cross"`、Build-Depends 能否满足均未验证 | W1/W2 逐包 dry-run 后小步验证，记录 profile/裁剪/失败原因 |
| 交叉工具链未安装 | 当前 `loongarch64-linux-gnu-gcc` 缺失（符合 M0 不装宿主包）；`qemu-loongarch64-static` 已存在 | 按 `docs/m1-plan.md` W1 由 lead/用户批准后安装固定版本并记录 |
| sbuild/debootstrap 未安装/未验证 | 模板键名、`unshare`、binfmt、chroot 路径均未验证 | 先在 M1 宿主验证工具版本与模板，再创建 loong64 chroot |
| Ubuntu 无 loong64 归档 | `debootstrap` 不能直接用 `archive.ubuntu.com` | 先用交叉构建产出种子 `.deb` + `local_repo.py` 本地镜像，再执行 debootstrap 模板 |
| 本地仓库未签名 | 默认 unsigned + `trusted=yes`；gpg 签名骨架未实测 | M1 仅本地测试；M3 设计正式签名密钥、离线/受控签名与发布流程 |
| zstd 控制包解析 | `control.tar.zst` 依赖宿主 `dpkg-deb -f` 回退（当前宿主可用；现有 amd64 样本解析成功） | 若 M1 宿主缺 `dpkg-deb`，需在仓库生成前补充环境或改用其他解析方式 |
| 内核 `linux` 阻塞 | `linux` 条目标记为 blocked（Architecture 排除 loong64） | 由 W5 完成内核配置/打包后解除；不要把 QEMU 启动当硬件兼容 |
| 硬件/真机 | 本任务不涉及真机；龙芯服务器当前为 openEuler，接入方式待确认（ADR 0005） | M1 验收等待 `qa-hw-eng` 的硬件信息 |
| 合成样例与真实产物 | `dryrun/` 下的 `.deb`/源码是合成 fixture | 不得当作构建产物使用；真实数据只会在 `sources/`、`repo/`、`provenance/` 生成 |
| 未更新团队文件 | `docs/team/backlog.md`、`docs/team/README.md` 不在本任务写入范围 | 由 lead 决定是否更新 T4 状态与团队文档 |

---

## 12. 下一步建议

1. 由 `lead` 审阅本骨架与报告后，将 T4 状态更新为 `review`；
2. M1 宿主批准安装交叉工具链/sbuild/debootstrap 后：
   - 用 `provenance.py env` 记录 W1 宿主快照与工具版本；
   - 按第 9 节顺序刷新 pin、初始化队列，先对 `binutils`、`gcc-14`、`glibc`、`gcc-13`
     做 `build_one.py --mode cross --dry-run` 核对参数，再逐个 `--execute`；
3. 首个真实 `.deb` 产出后，用 `local_repo.py generate --execute` + `verify` 生成并自检本地仓库，
   在 loong64 rootfs 中验证 `apt update` 与安装/卸载，并把证据写入队列 `verification_evidence`；
4. 由 W5/W6 分别处理 `linux` 内核配置/打包与 libseccomp loong64 补丁，解除 `linux` 阻塞；
5. M3 之前保持本地仓库不签名、仅在隔离测试环境使用 `[trusted=yes]`；M3 设计正式签名与
   `Sources`/发布流程。

---

## 13. T10：真实产物可追溯记录与本地仓库（2026-12-26）

> 任务：T10（第二轮，轻量）。只读输入，不运行构建、不安装宿主包、不修改
> `data/processed/w2-build/` 与 `data/processed/libseccomp-build/`。
> 驱动脚本：`scripts/build/t10_record.py`；输入清单：`manifests/buildfarm-t10-inputs.yaml`。

### 13.1 真实产物来源（lead / T9 已完成）

| 源码包 | 版本 | 产物目录（只读） | 产物 | 校验值文件 | 构建日志 | 尝试次数 |
|---|---|---|---|---|---|---:|
| binutils | 2.42-4ubuntu2.12 | `data/processed/w2-build/binutils/` | 20 个 `.deb`（17 loong64 + 3 all）+ `.changes` + `.buildinfo` | `reports/work/toolchain-w2-binutils-artifacts.sha256` | `reports/work/toolchain-w2-binutils-retry3.log`（`EXIT=0`） | 4 |
| libseccomp | 2.5.5-1ubuntu3.1 | `data/processed/libseccomp-build/` | 3 个 `.deb`（loong64）+ 2 个 `.ddeb` + `.changes` + `.buildinfo` | `reports/work/seccomp-libseccomp-artifacts.sha256` | `reports/work/seccomp-libseccomp-build.log`（`EXIT_CODE=0`） | 2 |

- binutils 实际命令（lead 执行）：`bash scripts/bootstrap/build-w2.sh --execute --only binutils --jobs 4`，
  `PATH` 前置 `reports/work/toolchain-cross-bin`，`DEB_BUILD_PROFILES="nocheck nodoc"`、
  `DEB_BUILD_OPTIONS="nocheck nodoc"`；wrapper 内部执行
  `dpkg-buildpackage -a loong64 -d -b -uc -us -j4`。
- libseccomp 实际命令（T9 执行）：`dpkg-buildpackage -b -a loong64 -d -uc -us -j4`，
  `DEB_BUILD_PROFILES=nopython`、`DEB_BUILD_OPTIONS=nocheck`、
  `CC=loongarch64-linux-gnu-gcc-13`、`CXX=loongarch64-linux-gnu-g++-13`，
  `PATH` 前置 `data/raw/work/libseccomp/t9-bin`（无版本号交叉 gcc/g++/cpp 符号链接），
  并使用 `dh_shlibdeps -l/usr/loongarch64-linux-gnu/lib` 包装器。
- 产物 SHA256 已由 `t10_record.py` 对 owners 的校验值文件逐项复核：
  binutils **20/20 OK**，libseccomp **7/7 OK**；无缺失、无不匹配、无未列出的 `.deb`/`.ddeb`。

### 13.2 源码与 provenance 记录

- 用 `fetch_sources.py --execute --package binutils --package libseccomp` 把 pin 固定的源码取到
  `data/raw/work/buildfarm/sources/binutils_2.42-4ubuntu2.12/`（3 个文件）与
  `data/raw/work/buildfarm/sources/libseccomp_2.5.5-1ubuntu3.1/`（4 个文件）；
  7 个文件全部通过 pin SHA256 与 `.dsc` 交叉校验（`source.json` 记录抓取信息）。
- provenance 记录（schema `buildfarm-provenance/v1`，位于 Git 忽略目录）：
  - `data/raw/work/buildfarm/provenance/t10-binutils-2.42-4ubuntu2.12.json`
    —— 1 条命令、1 个命令日志 + 2 个额外日志、22 个产物（20 `.deb` + `.changes` + `.buildinfo`），
    `result={build_state: succeeded, compatibility_level: L1}`；`provenance.py verify`：**ok，无 issues**。
  - `data/raw/work/buildfarm/provenance/t10-libseccomp-2.5.5-1ubuntu3.1.json`
    —— 1 条命令、1 个命令日志 + 3 个额外日志、7 个产物（3 `.deb` + 2 `.ddeb` + `.changes` + `.buildinfo`），
    `result={build_state: succeeded, compatibility_level: L1}`；`provenance.py verify`：**ok，无 issues**。
- 记录中保存了命令 `argv`、`cwd`、关键环境变量、日志/产物 SHA256、源码文件哈希与只读宿主环境快照。
  说明：`environment` 快照是 **T10 记录时**采集的（构建之后），不是构建瞬间快照；构建时环境以日志头部/
  构建日志为准。binutils 的 `started_at` 取上一次尝试日志 mtime、`finished_at` 取成功日志 mtime，
  是近似值（日志本身无时间戳）；libseccomp 的 `started_at` 取日志头部 `date:`，`finished_at` 取日志 mtime。

### 13.3 证据覆盖层与队列状态

- `manifests/buildfarm-evidence.yaml`（schema `buildfarm-evidence/v1`）由 `t10_record.py` 生成，
  记录两个包的 provenance 路径、日志、产物路径、`verification_evidence`、`attempts` 和备注。
- `gen_manifests.py queue` 新增 `--evidence`（默认自动读取 `manifests/buildfarm-evidence.yaml`），
  重新生成 `manifests/buildfarm-queue-seed.yaml`；`build_queue.py init --force` 刷新运行时队列并 `validate` 通过。
- 队列结果（64 条）：**binutils = succeeded / L1（attempts=4）**、**libseccomp = succeeded / L1（attempts=2）**、
  `linux` 仍为 **blocked / L0**（原因不变）、其余 61 条 pending / L0；**没有标记任何 L2/L3/L4**。
- L1 判定依据仅限“已生成 loong64 `.deb`”；qemu 冒烟（binutils 的 as/ld/readelf、libseccomp 的
  `scmp_sys_resolver`/rule_add 测试）只作为附加证据写入 `verification_evidence`，不提升等级。

### 13.4 本地临时 APT 仓库

- 路径：`data/raw/work/buildfarm/repo-t10/`（Git 忽略；由 `t10_record.py` 生成，可重复运行）。
- 配置：`manifests/buildfarm-local-repo.yaml`（suite `noble-loong64-local`、component `main`、arch `loong64`）。
- 内容：23 个包索引 —— binutils 17 个 `loong64` + 3 个 `all`（`binutils-doc`、`binutils-for-build`、
  `binutils-source`），libseccomp 3 个 `loong64`（`libseccomp2`、`libseccomp-dev`、`seccomp`）；
  文件为 `dists/noble-loong64-local/main/binary-loong64/{Packages,Packages.gz}`、
  `dists/noble-loong64-local/Release` 和 `pool/main/...`。
- 架构过滤：只索引 `loong64`/`all`；对 `data/raw/debs` 的 3 个 amd64 交叉包做 dry-run 检查，结果为
  **0 索引 / 3 跳过**（`gcc-13-loongarch64-linux-gnu`、`qemu-system-misc`、`qemu-user-static`）。
- **未签名**（无 `InRelease`/`Release.gpg`），仅 M1 本地测试，apt 源使用 `[trusted=yes]`；
  签名路径仍为未验证骨架，M3 再正式化。
- `.ddeb`（dbgsym）已记录在 provenance 与队列产物中，但 `local_repo.py` 只索引 `*.deb`，未进入仓库；
  本次也未生成 `Sources` 索引。
- `local_repo.py verify --config manifests/buildfarm-local-repo.yaml --repo data/raw/work/buildfarm/repo-t10`：
  **ok=true，issues=[]**。

### 13.5 新增/调整的工具能力（均为向后兼容的可选项）

- `provenance.py add-command` 新增 `--env KEY=VALUE`（可重复）与 `--cwd`，用于记录构建命令的环境与工作目录；
- `build_queue.py set` 新增 `--attempts N`，用于回填真实构建尝试次数（避免把 `running` 当成运行过）；
- `gen_manifests.py queue` 新增 `--evidence`，支持把真实产物证据合入队列种子；
- `dryrun_suite.py` 把 `reports/work/buildfarm-*` 的预期更新与范围外并发改动分开记录，
  复跑仍为 **29 个测试、49 个断言 PASS**。

### 13.6 验证命令

```bash
cd /data/dsh/ubuntu-loongarch64

# 重新生成 provenance/evidence/repo/队列（只读输入，输出到 gitignored 路径与 reports/work/buildfarm-t10-*）
python3 scripts/build/t10_record.py

# 校验 provenance（两个记录分别执行）
python3 scripts/build/provenance.py verify \
  --record data/raw/work/buildfarm/provenance/t10-binutils-2.42-4ubuntu2.12.json
python3 scripts/build/provenance.py verify \
  --record data/raw/work/buildfarm/provenance/t10-libseccomp-2.5.5-1ubuntu3.1.json

# 校验本地仓库
python3 scripts/build/local_repo.py verify \
  --config manifests/buildfarm-local-repo.yaml \
  --repo data/raw/work/buildfarm/repo-t10

# 队列状态
python3 scripts/build/build_queue.py validate
python3 scripts/build/build_queue.py summary
```

### 13.7 T10 未验证项与风险

| 项 | 状态 |
|---|---|
| `apt update` / `apt install` 对 `repo-t10` 的真实使用 | 未验证：当前没有 loong64 rootfs/真机；只在宿主用 `local_repo.py verify` 做了索引与哈希自检 |
| 仓库签名（`InRelease`/`Release.gpg`） | 未验证；`repo-t10` 未签名，仅限本地 `[trusted=yes]` 测试 |
| L2/L3/L4 | 未评估、未声称；只有 L1（loong64 `.deb` 已生成）与 qemu 冒烟附加证据 |
| `.ddeb` 进入仓库 | 未进入（工具只索引 `*.deb`）；如 M1 需要调试符号仓库，再单独设计 |
| `Sources` 索引 | 未生成（M1 本地安装测试只需要二进制 `Packages`） |
| 构建环境快照时点 | `environment` 为 T10 记录时采集，非构建瞬间；构建时环境见日志 |
| 可复现重建 | T10 只做证据回填，未重跑构建；同一源码/补丁/环境能否重建出相同 `.deb` 仍待验证 |
| 构建偏差 | binutils 使用 `-d`、禁用 jansson、自带 zlib、禁用 zstd、交叉 shlibdeps 包装器；libseccomp 使用 `nopython`/`nocheck` 与 8 个 loong64 补丁；均需在 M2/M3 消除或复核 |
