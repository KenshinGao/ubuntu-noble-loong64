# systemd 255.4 LoongArch64 适配补丁（Ubuntu Noble 草案）

> 状态：M1 准备期方案，**未在 loong64 上实际构建或启动**。
> 目标包：Ubuntu Noble `systemd 255.4-1ubuntu8` / `255.4-1ubuntu8.19`
> （`noble-updates`；两者 `debian/control` 与 `systemd.manpages` 相同）。
> 参考：Debian `systemd 257.2-2` changelog：`Enable libseccomp on loong64 and hppa`
> / `Enable UEFI on loong64`。
> 编写日期：2026-12-26（Asia/Shanghai）。

## 1. 结论

- **seccomp**：Noble `systemd 255.4` 的上游代码**已经包含 LoongArch64 支持**
  （`seccomp-util.c` 的 `SCMP_ARCH_LOONGARCH64`、`NEWS` 中 “seccomp now supports the
  LoongArch64 architecture”），只是 `debian/control` 的 `libseccomp-dev` 架构列表排除了
  `loong64`。在 libseccomp 已回移植 LoongArch64 补丁后，给该列表加 `loong64` 即可启用。
  建议使用包含 `syscalls_Update...v6.12` 的 libseccomp 推荐集，使 systemd 按名字解析
  `fstat`/`newfstatat` 得到 80/79；否则这两个 syscall 的规则会以 PNR 被忽略
  （见 `patches/libseccomp/README.md` 第 4 节）。
- **systemd-boot / UEFI**：`systemd 255.4` 上游也已有 LoongArch EFI 代码
  （`meson.build` 的 `efi_arch` 含 `loongarch64`、`src/boot/efi/pe.c` 使用
  `0x6264`、`tools/elf2efi.py` 含 `EM_LOONGARCH`）；但 Debian/Ubuntu 的
  `systemd-boot`、`systemd-boot-efi` `Architecture` 列表，以及 `python3-pyelftools`
  的 Build-Depends 列表没有 `loong64`。
- **关键差异**：`systemd 255.4` 早于上游 PR #31608（2024-03-07 合并，v255.4 tag
  日期为 2024-02-27）。该 PR 为 LoongArch EFI 编译加入 `-mno-lsx -mno-lasx`。
  但 Ubuntu Noble 默认 **GCC 13.3 不支持这两个选项**（已实测报错），因此不能原样照搬；
  本目录的 `0003` 用 `cc.get_supported_arguments()` 做了条件化，GCC 13 下为空、
  GCC 14 下生效。
- 另外，`systemd-measure`、`systemd-pcrlock` 二进制仅需 OpenSSL/TPM2，已经会在 loong64
  上构建；一旦启用 UEFI（`ENABLE_BOOTLOADER`），`systemd-pcrextend`、
  `systemd-tpm2-setup`、`systemd-pcrphase*` 等服务/二进制以及上述工具的 manpage 也会
  构建。必须把 `loong64` 加入 `debian/systemd.install` / `debian/systemd.manpages` 的
  对应架构列表，否则 `dh_missing --fail-missing` 会失败。`0002` 已包含这些行。

## 2. 补丁清单

| 文件 | 作用 | 来源 | 适用版本 | 预期冲突 |
|---|---|---|---|---|
| `0001-debian-enable-loong64-seccomp.patch` | `debian/control`：`libseccomp-dev` 架构列表加 `loong64` | Debian 257.2-2 同类改动；Ubuntu 255.4 手工最小化 | 255.4-1ubuntu8 / .19 | 若 control 行被更新，重新检查 |
| `0002-debian-enable-loong64-uefi.patch` | `debian/control`：`python3-pyelftools`、`systemd-boot`、`systemd-boot-efi` 加 `loong64`；`systemd.install`（32 行）与 `systemd.manpages`（21 行）架构列表加 `loong64` | Debian 257.2-2 的 LoongArch 启用范围在 255.4 上的最小化映射 | 255.4-1ubuntu8 / .19 | 若 install/manpages 或包定义更新，重新检查 |
| `0003-loongarch64-efi-simd-flags-conditional.patch` | `src/boot/efi/meson.build`：为 `loongarch64` 条件化 `-mno-lsx -mno-lasx` | 上游 PR #31608（commit `c538e480f83b3ace9c888a5b5e8dd8157342bda7`），按 Noble GCC 13 适配 | 255.4 源码；已测试可叠加在 Ubuntu 现有 97 个 patch 之后 | 若上游已回移植 PR #31608 或修改 `efi_arch_c_args`，重新检查 |

验证映射：`0001` 用 `meson` 的 `seccomp` 配置、`test-seccomp`、`systemd-analyze security`；
`0002` 检查 `systemd-boot`/`systemd-boot-efi` 产物与包内容；`0003` 用 GCC 13/14 构建并
对 EFI 产物做 `objdump` 检查。详见第 6 节。

> `0001` 与 `0002` 是 packaging 补丁，针对 `debian/`；`0003` 是源码补丁，应放入
> `debian/patches/` 并加入 `debian/patches/series`（或直接 patch 源码）。
> Ubuntu 255.4 的 `systemd-boot` / `systemd-boot-efi` 在 255.4-1ubuntu8 与 .19 都是
> `Architecture: amd64 i386 arm64 armhf riscv64`；`0002` 将其改为
> `amd64 i386 arm64 armhf loong64 riscv64`，与 Debian 257.2-2 一致。

## 3. 上游支持证据

### 3.1 seccomp

- `systemd-stable-255.4/src/shared/seccomp-util.c`：
  `#elif defined(__loongarch_lp64)` → `SCMP_ARCH_LOONGARCH64`。
- `systemd-stable-255.4/NEWS`：`* seccomp now supports the LoongArch64 architecture.`
- 但无 libseccomp 时 `meson.build` 中 `conf.set10('HAVE_SECCOMP', libseccomp.found())`
  为 0；`load-fragment-gperf.gperf.in` 会把 `SystemCallFilter=`、`SystemCallArchitectures=`
  `SystemCallErrorNumber=`、`SystemCallLog=`、`MemoryDenyWriteExecute=`、
  `RestrictNamespaces=`、`RestrictRealtime=`、`RestrictSUIDSGID=`、
  `RestrictAddressFamilies=`、`LockPersonality=` 变成 `config_parse_warn_compat`
  （`DISABLED_CONFIGURATION`，仅 debug 日志并忽略）。
- 因此启用 `libseccomp-dev` 不是“可选硬化”：没有它，上述单元指令全部无效。

### 3.2 systemd-boot / UEFI

- `systemd-stable-255.4/meson.build` 的 `efi_arch` 映射包含
  `'loongarch64' : 'loongarch64'`。
- `systemd-stable-255.4/src/boot/efi/pe.c`：
  `#elif defined(__loongarch__) && __loongarch_grlen == 64` →
  `TARGET_MACHINE_TYPE 0x6264U`。
- `systemd-stable-255.4/tools/elf2efi.py`：`EM_LOONGARCH` 映射到
  `0x6232/0x6264`。
- `systemd-stable-255.4/NEWS`：`Initial support for the LoongArch architecture has been
  added (system call lists, GPT partition table UUIDs, etc).`
- 因此 255.4 不需要回移植“LoongArch EFI 实现”，只需要：
  1. 启用 `python3-pyelftools`（`-Dbootloader=auto` 依赖它）；
  2. 把 `loong64` 加入 `systemd-boot`/`systemd-boot-efi` 的 `Architecture`；
  3. 补齐因启用 UEFI 而新增构建物对应的 install/manpages 架构列表；
  4. 处理旧编译器的 SIMD 风险（0003）。

## 4. 为什么 0003 要做条件化（实测）

在宿主 Ubuntu Noble 上测试已安装的交叉编译器（2026-12-26）：

```text
$ loongarch64-linux-gnu-gcc-13 -mno-lsx -mno-lasx -c ...
loongarch64-linux-gnu-gcc-13: error: unrecognized command-line option ‘-mno-lsx’
loongarch64-linux-gnu-gcc-13: error: unrecognized command-line option ‘-mno-lasx’
$ loongarch64-linux-gnu-gcc-14 -mno-lsx -mno-lasx -c ...
GCC14-MNO-LSX-OK
```

- GCC 13.3 的 LoongArch 目标没有 LSX/LASX 支持（`-mlsx`/`-mlasx` 选项都不存在），
  因此不会生成 LSX 指令；原样应用 PR #31608 反而会让 Noble 默认 GCC 13 构建失败。
- GCC 14.2 支持这两个选项，并且默认 `-march=la64v1.0` 带 `__loongarch_sx`；
  这时需要 0003 的 `get_supported_arguments()` 在支持的编译器上禁用 SIMD。
- 0003 写法：

```meson
'loongarch64' : cc.get_supported_arguments(['-mno-lsx', '-mno-lasx']),
```

Meson 在 GCC 13 下返回空数组，在 GCC 14 下返回两个选项；`systemd 255.4` 自身已在本文件
使用 `cc.get_supported_arguments()`，不引入新 API 风险。
> 注：本宿主未安装 meson，未做 Meson 实际 configure 验证；上面只直接验证了 GCC 13/14
> 对这两个选项的接受性。

> 仍需注意：如果发行版 GCC 的 libgcc 在构建时默认包含 LSX 指令，仅靠编译选项可能
> 不能完全解决（上游讨论中提到的边界情况）。Ubuntu Noble 的 `gcc-13-loongarch64-linux-gnu`
> 默认 `-march=loongarch64`、无 SIMD；但项目自建 GCC 时需复核 configure 参数。

## 5. 应用顺序

### 5.1 仅启用 seccomp（推荐作为 M1/M2 第一步）

```bash
# 在 systemd 255.4-1ubuntu8.19 源码树
patch -p1 < <repo>/patches/systemd/0001-debian-enable-loong64-seccomp.patch
# 先确保 libseccomp 已包含 LoongArch64 补丁，并已安装 libseccomp-dev
```

此时 `python3-pyelftools` 仍未加入 Build-Depends，`-Dbootloader=auto` 会关闭
bootloader；`systemd-boot` 包仍不构建。需要保证构建环境没有预装 `python3-pyelftools`，
否则 `auto` 会意外启用 UEFI 而 `debian/control` 的包列表尚未准备好。
（可在 chroot 中验证：`Build-Depends` 不含 `python3-pyelftools`。）

### 5.2 启用 UEFI（与 seccomp 一起或之后）

```bash
patch -p1 < <repo>/patches/systemd/0002-debian-enable-loong64-uefi.patch
# 将 0003 放入 debian/patches/ 并追加到 debian/patches/series
cp <repo>/patches/systemd/0003-loongarch64-efi-simd-flags-conditional.patch \
   debian/patches/loongarch64-efi-simd-flags-conditional.patch
echo loongarch64-efi-simd-flags-conditional.patch >> debian/patches/series
```

`0002` 已用 `python3-pyelftools [.. loong64 ..]` 保证 `auto` 在 loong64 上找到
pyelftools；`systemd-boot` 和 `systemd-boot-efi` 的 Architecture 已包含 `loong64`。
**不建议**只应用 0002 而不应用 0003：GCC 14 构建时 EFI 二进制可能含 LSX，
在固件上无法执行（Loongson Firmware issue #93）；GCC 13 下 0003 是空操作但无害。

### 5.3 依赖顺序

1. 先构建/安装带回移植补丁的 `libseccomp-dev`（带 loong64 的 `libseccomp2`）；
2. 再构建 `systemd`（0001 + 必要时 0002/0003）；
3. 再构建 `chrony`（加 loong64 到 `libseccomp-dev` 列表）；
4. `apt` 暂不启用 seccomp（见主文档 T3.2）。

若跳过步骤 1 直接给 systemd 加 loong64，`seccomp-util.c` 中
`SCMP_ARCH_LOONGARCH64` 可能在未打补丁的 libseccomp 头文件中未定义，导致编译失败；
即使编译通过（例如用旧库），运行时 `seccomp_init()` 也无法识别 loong64。

## 6. 验证方法（尚未执行）

### 6.1 seccomp

```bash
# 在 loong64 构建环境中
grep -E 'HAVE_SECCOMP|ENABLE_BOOTLOADER' /path/to/build/config.h
grep -i 'seccomp' /path/to/build/meson-logs/meson-log.txt | tail
meson configure /path/to/build | grep -E 'seccomp|bootloader'
# 运行 systemd 自带测试
systemd-analyze security --offline=yes /path/to/unit.service
systemctl show <unit> -p SystemCallFilter
# 或查看 test-seccomp 是否被构建
```

验收点：

- `meson` 配置输出中 `HAVE_SECCOMP=1`；
- `systemd-analyze security` 不再报告 seccomp 相关项为 disabled；
- 使用 `SystemCallFilter=@system-service` 的服务可正常启动；
- 使用 `SystemCallFilter=~@mount` 等的服务行为符合预期。

### 6.2 UEFI / systemd-boot

```bash
# 构建后检查产物
find debian/tmp/usr/lib/systemd/boot -type f
# 期望看到 systemd-bootloongarch64.efi、linuxloongarch64.efi.stub 等
# 检查是否含 LSX 指令（需要 loongarch64 objdump）
loongarch64-linux-gnu-objdump -d systemd-bootloongarch64.efi | grep -E 'vadd|vld|vst|lsx' || true
# QEMU 固件冒烟（若 Noble 有 qemu-efi-loongarch64 / qemu-system-loongarch64）
qemu-system-loongarch64 -bios /usr/share/qemu-efi-loongarch64/QEMU_EFI.fd ...
# 真机：用 `bootctl install` / 固件启动菜单验证
```

验收点：

- `systemd-bootloongarch64.efi`、`linuxloongarch64.efi.stub` 已安装；
- 反汇编无 LSX/LASX 指令（GCC 14 路径）；
- QEMU + `QEMU_EFI.fd` 能进入 systemd-boot 菜单；
- 真机固件能列出/启动该 EFI 应用（不以 QEMU 成功代替真机）。

> 注意：Noble 当前没有 `systemd-boot-efi` 签名包；Secure Boot 链本身在 loong64 也缺
> `shim`。本补丁不解决 Secure Boot/签名，只解决 UEFI 可执行与打包。

## 7. 已知风险与待验证项

- `systemd 255.4` 的 `systemd-boot` 在 LoongArch 上的实际启动行为未在真机验证；
  上游 `linux.c` 注释只列出 ARM/AArch64、x86、RISC-V，虽 `pe.c`/`efi_arch` 已支持
  LoongArch，仍需真机确认内核 EFI stub 协议兼容性。
- GCC 13 与 GCC 14 的差异：GCC 13 无 LSX，0003 为空；若项目改用 GCC 14，需确认
  `libgcc` 不夹带 LSX，并验证 0003 生效。
- `systemd.install`/`systemd.manpages` 中新增 `loong64` 的 53 行依赖“启用 UEFI 后
  TPM/PCR/EFI 工具会被构建”这一前提；若某构建用 `-Dtpm2=disabled` 或 `-Dman=disabled`，
  对应 install 行可能因文件不存在而失败（这是与其他架构共有的打包约束，需按实际选项检查）。
- `python3-pyelftools` 为 Architecture: all（Noble `0.30-1`），但项目 loong64 仓库需要
  先构建/发布该包；它本身无架构相关代码。
- 未检查 `systemd` 255.4 的 `debian/tests/control` 中 `systemd-boot-efi`、`qemu-system-misc`
  等 autopkgtest 依赖；启用 UEFI 后可另开任务补齐，避免把 autopkgtest 与 M1 构建绑定。
- Noble 当前 Packages 索引中未发现 `qemu-efi-loongarch64`（2026-12-26 查询），QEMU UEFI
  冒烟需要外部固件；不能把 QEMU 成功当作真机验收。
- 未构建、未提交、未修改宿主系统。

## 8. 回滚

1. 删除 `debian/patches/loongarch64-efi-simd-flags-conditional.patch` 并从
   `debian/patches/series` 删除对应行；
2. `patch -R` 撤销 `0001`/`0002`（或 `git checkout` 由 lead 执行）；
3. 重新生成源码包并构建；不涉及已安装系统包或宿主修改。

## 9. 来源与日期

- Ubuntu `systemd 255.4-1ubuntu8.19` 与 `255.4-1ubuntu8` 源码（`debian/` 文件，
  2026-12-26 读取）；`http://archive.ubuntu.com/ubuntu/pool/main/s/systemd/`
- Debian `systemd 257.2-2` changelog 与源码（`debian/control`、`systemd.install`、
  `systemd.manpages`、`debian/rules`）；<https://snapshot.debian.org/package/systemd/257.2-2/>
- systemd 上游 `v255.4` 源码（`meson.build`、`src/boot/efi/pe.c`、
  `src/shared/seccomp-util.c`、`tools/elf2efi.py`、`NEWS`）；
  <https://github.com/systemd/systemd/tree/v255.4>
- 上游 PR #31608 `loongarch64: disable simd when build efi`（2024-03-07 合并，
  commit `c538e480f83b3ace9c888a5b5e8dd8157342bda7`）：
  <https://github.com/systemd/systemd/pull/31608>
- systemd v255.4 tag 日期 2024-02-27（GitHub API 查询）。
- Ubuntu `gcc-13.3.0-6ubuntu2~24.04cross1` / `gcc-14.2.0-4ubuntu2~24.04cross1`
  实测（2026-12-26）。
- Debian `systemd 263-1` control（验证 `libseccomp-dev` / `python3-pyelftools` 已含
  `loong64`）来自 `data/raw/debian/sid_main_Sources.xz`，2026-12-26。

## 10. 补丁 SHA256

```text
3c9fb62ed27bf123ed299bcbbfe1b34740ce6395bd370781aba33d0ce29c364a  0001-debian-enable-loong64-seccomp.patch
2ba49d5eb85acfbae880d7722a834eb55c579cec7e9f73d86a704ea3048de499  0002-debian-enable-loong64-uefi.patch
06a65eadf0bf86a20cac48ebed05e0dd8603af2d6442cbb7b009cb8068ed46a7  0003-loongarch64-efi-simd-flags-conditional.patch
```

## 11. T46/T52 cross-build follow-up patches

- `0005-enable-cross-dbus-interfaces.patch` (T46): export the D-Bus XML
  interfaces during the cross build and install them under the correct
  `datadir` (avoid `PKG_CONFIG_SYSROOT_DIR` contaminating install paths).
- `0006-enable-pie-for-loong64-cross.patch` (T52): add `-Db_pie=true` to
  `debian/rules` `CONFFLAGS`. Without it the loong64 cross build produced
  `ET_EXEC` binaries with `DT_TEXTREL`; with `MemoryDenyWriteExecute=yes`
  the loader's text-relocation `mprotect` fails, so `systemd-journald`,
  `systemd-udevd` and `systemd-logind` failed in T49 until staging drop-ins
  disabled MDWE. T52 clean PIE reconstruction: 19 debs, 112 ELFs checked,
  0 TEXTREL; T49-style rootfs without any MDWE/console drop-ins passes
  local and Loongson test-host QEMU (`M2_SYSTEMD_QEMU_OK`, failed units
  empty; PID1 `/usr/lib/systemd/systemd`). New rootfs work must use the PIE
  candidates (`data/processed/m2-t52/systemd/`) or rebuild with 0006.
- T56 shared W3 build integration: `scripts/bootstrap/build-w3-systemd.sh`
  wraps `build-w3-simple.sh` with an isolated `W3_BUILDROOT`;
  `scripts/bootstrap/prepare-w3-systemd-source.sh` applies 0001/0005/0006
  idempotently, and `scripts/bootstrap/check-w3-systemd-debs.py` rejects any
  missing expected deb, any TEXTREL, or non-PIE key binary. T52 scripts remain
  for the historical T52 build/resume path; report
  `reports/work/m2-systemd-build-integration-report.md`. T52 report:
  `reports/work/m2-systemd-textrel-report.md`.

```text
3ee8123605595ebd15081b1d16c4c7ce1993657597a2e62e706d39180dfaf97c  0005-enable-cross-dbus-interfaces.patch
4357d0ef08734147a8df250bbbf00fbc54edee2bbcb53e74cb3ffe46065466b2  0006-enable-pie-for-loong64-cross.patch
```

## 12. T56 共享 W3 clean-build 集成（2026-12-27）

`scripts/bootstrap/build-w3-systemd.sh` 是推荐的隔离 systemd clean-build 入口：

```bash
W3_SYSTEMD_OUTROOT="$PWD/data/processed/m2-t56/systemd-buildroot" \
W3_LOG="$PWD/reports/work/m2-systemd-build-integration.log" W3_JOBS=2 \
scripts/bootstrap/build-w3-systemd.sh
```

- 需要 fresh source 时先删除 `$W3_SYSTEMD_OUTROOT/systemd/src`；
- `build-w3-simple.sh` 对 systemd 强制 `W3_BUILDROOT` 隔离，拒绝写入 canonical
  `data/processed/w3-build`；构建前自动调用 `prepare-w3-systemd-source.sh`，
  构建后自动运行 `check-w3-systemd-debs.py`；失败即非零退出；
- T56 实际隔离 clean rebuild 结果：`T56_BUILD_RC=0`、19 debs、112 ELF、
  **0 TEXTREL、112 DYN**、6 个 key binaries 全为 PIE、
  `M2_SYSTEMD_BUILD_REGRESSION=OK`；19 个 deb SHA256 与 accepted T52
  **逐个相同**；
- accepted `data/processed/w3-build/systemd/src` 仍是 T46 源树（无 0006）；
  共享构建器现在隔离并在构建前自动补丁，不依赖该旧源树；若直接复用
  accepted 源码树，需先对其运行 `prepare-w3-systemd-source.sh`（属数据变更，
  先备份）；
- UEFI `0002`/`0003` 仍是 future/full-build 事项，当前 helper 不应用；
- 证据：`reports/work/m2-systemd-build-integration-report.md`、
  `m2-systemd-build-integration-debs.sha256`；构建日志
  `reports/work/m2-systemd-build-integration.log` 因 `.gitignore` 的 build-log
  规则不入库（本地保留）；patch 幂等测试
  `m2-systemd-build-integration-patch-test.log`。

## 13. T59 full/non-stage1 + UEFI 构建（2026-12-27）

- 构建脚本：`scripts/test/m2-systemd-uefi-build.sh`（按序直接应用
  0001→0002→0003→0005→0006；`DEB_BUILD_PROFILES='nocheck nodoc noinsttest'`，
  非 stage1；`dpkg-buildpackage -a loong64 -d -b -uc -us -j2`）。
- 隔离输出 `data/processed/m2-t59/systemd/`：**27 `.deb`**（T52 19 + 8 full：
  `systemd-container`、`systemd-journal-remote`、`systemd-coredump`、
  `systemd-userdbd`、`systemd-homed`、`systemd-boot`、`systemd-boot-efi`、
  `systemd-ukify`）；验证 `M2_SYSTEMD_UEFI_VERIFY=OK`；154 ELF 全部 DYN、
  0 TEXTREL；8 个 key binaries 全 PIE。
- UEFI 产物在 `systemd-boot-efi`：`systemd-bootloongarch64.efi`、
  `linuxloongarch64.efi.stub`、`addonloongarch64.efi.stub`（PE32+ LoongArch64；
  `objdump -d` 无 LSX/LASX）。`ENABLE_BOOTLOADER=1`、`ENABLE_POLKIT=1`，
  seccomp/kmod/dbus/apparmor/iptc/libcryptsetup/libcurl/libmicrohttpd/
  elfutils/tpm2/fido2/qrencode/openssl 等 HAVE_* 全为 1。
- 注意：shared `dh_shlibdeps`/`dpkg-shlibdeps` 目前只搜索
  `$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu`，未搜索 sysroot
  `/lib/loongarch64-linux-gnu`（cryptsetup 库）；T59 用隔离 wrapper 绕过，
  T60 修复共享路径。`systemd-ukify` 运行依赖 `python3-pefile`，尚未 staged；
  GIR/introspection 精简保持。T56 共享 helper 仍只覆盖 stage1
  0001/0005/0006；full/UEFI 的共享集成与 rootfs/QEMU 验证由 T60 继续。
- 报告：`reports/work/m2-systemd-uefi-build-report.md`；
  验证日志 `m2-systemd-uefi-verify.log`、清单
  `m2-systemd-uefi-artifacts.tsv`/`.sha256`；构建大日志按 `.gitignore`
  规则不入库。

## 14. T60 full/UEFI systemd rootfs + 共享构建修复（2026-12-27）

- 共享 `reports/work/toolchain-cross-bin/{dpkg-shlibdeps,dh_shlibdeps}` 已加
  `$TARGET_SYSROOT/lib/loongarch64-linux-gnu`（`-d` 守卫），保留 `/usr/lib`
  与 `target-shlibs.local` 合并/fallback；`m2-systemd-shlibdeps-path-test.sh`
  通过（旧路径失败/新路径成功，libcryptsetup12）。
- `scripts/bootstrap/build-w3-systemd-full.sh` 为 full/UEFI 共享入口：
  `W3_SYSTEMD_FULL_UEFI=1` 时 `prepare-w3-systemd-source.sh --full-uefi`
  应用 0001→0002→0003→0005→0006，非 stage1 profiles，并运行
  `check-w3-systemd-full-debs.py`（27 deb、154 ELF DYN/0 TEXTREL、
  UEFI PE32+、full 特性）；stage1 默认行为/ T56 verifier 保持。
- T60 real-dpkg rootfs `data/processed/rootfs-m2-systemd-full-t60`：140 包
  （T57 125 + T59 23 安装/4 排除 + 7 runtime deps），含 systemd-container/
  boot/boot-efi/journal-remote/coredump/userdbd/homed/libnss-mymachines；
  initramfs 69,852,457 B SHA `ad452161b7df5b9be4d5540a4377db8711c2e2712c864bc35183c4cb628c0b81`。
- 本地+试验机 QEMU 9.1 TCG `M2_SYSTEMD_UEFI_ROOTFS_QEMU_OK`（140/140 exact，
  audit/CRC clean，PID1 systemd/running，failed units 0，stock chrony 无
  drop-in、MDWX=yes；UEFI 文件在 rootfs，但未做 UEFI 固件/ESP/ISO 启动）。
- `systemd-ukify` 未安装：缺 target `python3`/`python3-pefile`
  （QEMU `UKIFY_PRESENT=no` 明确记录）；GIR/introspection、curl/libssh/lvm2
  feature reduction 保持。T61 继续 UEFI 启动；后续补 python3/pefile/ukify。
- 证据：`reports/work/m2-systemd-uefi-rootfs-report.md`、T60 QEMU/host/
  manifest/audit 日志、共享 shlibdeps/full patch/verifier 测试日志。
