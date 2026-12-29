# ADR 0003：M1 核心包补丁与构建策略决策

- 状态：已采纳（M1 准备期；等待实际构建验证）
- 日期：2026-12-26
- 依据：`docs/work/seccomp-systemd.md`、`docs/work/toolchain.md`、`docs/work/buildfarm.md`

## 决策

### 1. libseccomp：采纳推荐的 8 补丁系列

- 使用 `patches/libseccomp/series.ubuntu`（8 个 Debian/上游补丁）作为 Noble
  `libseccomp 2.5.5-1ubuntu3.1` 的目标补丁集。
- 理由：该系列在 x86_64 宿主上完整 `make check` 通过（8656 通过/0 失败/83 跳过），
  且包含 Linux 6.12 系统调用表更新，使 `fstat`/`newfstatat` 在 LoongArch 上解析为
  真实系统调用号；仅运行时最小集会导致部分规则无效。
- 可测试最小集（5 个）和运行时最小集（2 个）保留为裁剪备选，但 M1 默认使用 8 个。
- 必须先构建补丁版 `libseccomp-dev`，再构建依赖它的 systemd/chrony。

### 2. systemd：分两阶段

- 阶段一：应用 `patches/systemd/0001-debian-enable-loong64-seccomp.patch`
  （仅启用 loong64 seccomp）。
- 阶段二：应用 `0002-debian-enable-loong64-uefi.patch` 与
  `0003-loongarch64-efi-simd-flags-conditional.patch`（UEFI/systemd-boot 打包）。
- 理由：seccomp 与 UEFI 可独立验证；`0003` 是必要的条件化补丁，因为 Noble GCC 13.3
  不接受 `-mno-lsx`/`-mno-lasx`，原样回移植会 FTBFS。

### 3. chrony：与补丁版 libseccomp 一起构建

- `chrony 4.5-1ubuntu4.2` 默认 `DAEMON_OPTS="-F 1"`，若未编译 seccomp 会启动失败。
- 因此优先在补丁版 libseccomp 可用后给 chrony 加 loong64 `libseccomp-dev` 依赖；
  若首轮时间不足，允许临时用 `debian/rules` 去除 `-F 1` 的 workaround，但必须记录
  并列为 M2 修复项。

### 4. apt：M1 不改 seccomp

- `apt 2.7.14` 的 seccomp sandbox 默认关闭（`APT::Sandbox::Seccomp` 默认 false）；
  不启用 libseccomp 不影响 M1 默认功能。M2 再验证并决定是否启用。

### 5. glibc 打包补丁：采纳

- `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch` 作为正式补丁记录；
  仍需在 W2 真实构建中验证。

### 6. W2 首轮允许 `-d` 偏差

- W2 首轮以 `dpkg-buildpackage -a loong64 -d` 跳过声明依赖检查，按
  `binutils → glibc stage1 → gcc-13 → glibc stage2` 顺序推进；gcc-14 暂缓。
- 原因：gcc-13 声明依赖 `gcc-14-base`，而宿主尚未有 loong64 的 gcc-14-base；
  完整 gcc-14 构建需要更多宿主工具和时间。该偏差必须在日志中记录，后续用严格路线
  或补建 gcc-14-base 消除。

### 7. 宿主构建工具安装授权

- 授权 `toolchain-eng` 安装 W2 所需的最小宿主 amd64 构建工具集合（见
  `docs/work/toolchain.md` 4.4），要求：
  - 安装前 `--simulate` 检查，不删除/升级关键系统包；
  - 只安装构建工具，不安装目标架构二进制；
  - 记录安装前后 dpkg 快照和 apt 日志。
