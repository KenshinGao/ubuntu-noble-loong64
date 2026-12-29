# GRUB 2.12 loong64 平台打包/补丁草案

> 里程碑：M1 准备期（T2）
> 日期：2026-12-26
> 基线：Ubuntu Noble `grub2` 2.12-1ubuntu7.3（GRUB 上游 2.12）
> 参考：Debian `grub2` 2.12-9+deb13u4（同 GRUB 2.12）与 2.14-5
> ADR 0002 已采纳：M2/M4 正式采用 GRUB 2.12，本目录补丁草案继续验证；
> M1 不阻塞在 GRUB 打包，M1 不启用 Secure Boot。
>
> **状态：草案。仅做 patch 应用静态验证；未编译 GRUB、未执行 grub-install、
> 未在 Loongson 真机或 QEMU 验证。**

## 1. 文件

- `0001-ubuntu-noble-add-grub-efi-loong64-platform.patch`
  - 适用于 Ubuntu Noble `grub2` 2.12-1ubuntu7.3 源码根目录（`patch -p1`）；
  - 修改 `debian/control`、`debian/rules`、`debian/postinst.in`、
    `debian/patches/series`，新增 `debian/patches/loongarch64-efi-support.patch`；
  - 新增二进制包：`grub-efi-loong64-bin`、`grub-efi-loong64-dbg`、
    `grub-efi-loong64`。
- `loongarch64-efi-support.patch`
  - 即上述新增 quilt patch 的独立副本，便于 review；
  - 修改 `util/grub-install.c`、`grub-core/Makefile.core.def`、
    `grub-core/loader/efi/peimage.c`。

## 2. 改动清单（对应 Ubuntu 2.12-1ubuntu7.3 的现状）

### 2.1 `debian/control`

- Build-Depends 架构列表加 `loong64`：
  - `squashfs-tools` 加 `any-loong64`；
  - `libefiboot-dev`、`libefivar-dev` 加 `loong64`。
- `Package: grub-efi`：
  - `Architecture` 加 `any-loong64`；
  - `Depends` 加 `grub-efi-loong64 (>= ${binary:Version}) [any-loong64]`。
- `Package: grub-common` 的 `Suggests: mtools` 架构列表加 `loong64`。
- `Package: grub2-common` 与 `Package: grub-theme-starfield` 的
  `Architecture` 加 `any-loong64`。
- 新增（沿用 Ubuntu riscv64 风格，**不拆 `-unsigned`**）：
  - `grub-efi-loong64-bin`（`Architecture: any-loong64`，依赖
    `grub-common (>= 2.02~beta2-9)`，推荐 `efibootmgr`，提供
    `XB-Efi-Vendor`）；
  - `grub-efi-loong64-dbg`；
  - `grub-efi-loong64`（依赖 `grub2-common`、`grub-efi-loong64-bin`、`ucf`）。

### 2.2 `debian/rules`

- `REAL_PACKAGES` 加 `grub-efi-loong64`。
- `COMMON_PLATFORM` 增加 `loong64 -> efi-loong64`。
- Ubuntu recovery 的 `FLICKER_FREE_BOOT` 对 loong64 设为 `no`（与 riscv64 一致）。
- `SB_PLATFORM := loongarch64-efi`、`SB_EFI_NAME := loongarch64`（仅用于
  monolithic image 命名/生成，不表示已签名）。
- configure/build/install 目标列表加 `grub-efi-loong64`；
  `PLATFORM_PACKAGES` 过滤器加 `grub-efi-loong64`。
- 生成的文件名示例：`grubloongarch64.efi`、`gcdloongarch64.efi`、
  `grubnetloongarch64.efi`（与 `util/grub-install.c` 的 efi_suffix 对应）。
- 未改 `SB_PACKAGE`/签名模板逻辑；Ubuntu 的 `grub2-unsigned` 签名流没有 loong64。

### 2.3 `debian/postinst.in`

- EFI 包 case 分支加入 `grub-efi-loong64`；
- `@PACKAGE@` 映射加入 `grub-efi-loong64) target=loongarch64-efi ;;`。

### 2.4 新增 quilt patch `loongarch64-efi-support.patch`

1. `util/grub-install.c`：为 `GRUB_INSTALL_PLATFORM_LOONGARCH64_EFI` 补上
   `efi_suffix = "loongarch64"` / `efi_suffix_upper = "LOONGARCH64"`。
   Ubuntu 的 `ubuntu-install-signed.patch` 用 `xasprintf("BOOT%s.EFI",
   efi_suffix_upper)` 生成 removable 路径名；缺少映射时 `efi_suffix == NULL`，
   会报 `You've found a bug`。
2. `grub-core/Makefile.core.def`：给 `peimage` 模块加
   `enable = loongarch64_efi;`。
3. `grub-core/loader/efi/peimage.c`：`machines[]` 增加
   `#elif defined(__loongarch__) && __loongarch_grlen == 64` /
   `GRUB_PE32_MACHINE_LOONGARCH64`（该常量在 Ubuntu 的
   `include/grub/efi/pe32.h` 中已存在：`0x6264`）。

## 3. 与 Debian 的对照（已核实）

Debian `grub2` **2.12-9+deb13u4**（同为 GRUB 2.12）的打包包含完全相同的
loong64 改动点：

- `debian/rules` 的 `COMMON_PLATFORM := efi-loong64`、
  `SB_PLATFORM := loongarch64-efi`、`SB_EFI_NAME := loongarch64`；
- `debian/patches/install-signed.patch` 中：
  `efi_suffix = "loongarch64"`、`efi_suffix_upper = "LOONGARCH64"`；
- `debian/patches/secure-boot/efi-use-peimage-shim.patch` 中：
  `enable = loongarch64_efi` 和
  `GRUB_PE32_MACHINE_LOONGARCH64`。

差异：Debian 把 EFI monolithic 镜像拆成 `grub-efi-loong64-unsigned` 包；
Ubuntu 2.12 的 riscv64/arm64 模式使用 `-bin` 包携带 monolithic 镜像，且没有
loong64 的签名模板。本草案跟随 Ubuntu 现有模式，后续若做 Secure Boot 签名再
重新设计分包。

## 4. 验证结果

在 `data/raw/work/kernel/grub2-verify/`（上游 GRUB 2.12 + Ubuntu 2.12-1ubuntu7.3
`debian/`）中执行：

```bash
patch -p1 -s --no-backup-if-mismatch \
  < /data/dsh/ubuntu-loongarch64/patches/grub2/0001-ubuntu-noble-add-grub-efi-loong64-platform.patch
# rc=0

while read -r p; do
  [ -z "$p" ] && continue
  patch -p1 -s --no-backup-if-mismatch < "debian/patches/$p"
done < debian/patches/series
# 全部成功（含新增 loongarch64-efi-support.patch）
```

结果检查：

- `util/grub-install.c` 中出现 `efi_suffix = "loongarch64"`（第 1323 行附近）；
- `grub-core/Makefile.core.def` 的 `peimage` 模块出现
  `enable = loongarch64_efi;`（新增条目在 1887 行附近）；
- `grub-core/loader/efi/peimage.c` 出现
  `GRUB_PE32_MACHINE_LOONGARCH64`（第 66 行附近）。

## 5. 未完成/风险

- 未编译 GRUB；未对 grub-install/grub-mkimage 做构建验证；
- 未在 Loongson 固件测试；ESP 命名/固件兼容性需要 `qa-hw-eng` 验证；
- 本补丁不解决 Secure Boot：没有 loong64 shim、没有签名 GRUB；
  即使有签名流程，Ubuntu 的 grub2 2.12 peimage 也需要本补丁后的 LoongArch
  支持（本补丁只补齐了基础 enable/machine type，完整 Secure Boot 还需要签名
  与密钥策略）；
- 未增加 `debian/changelog` 条目（避免伪造上传版本）；正式打包时需加入；
- 未修改 `grub-efi-loong64` 的安装器（Subiquity等）集成；M4 需要单独评估。

## 6. systemd-boot / shim 交接

- systemd-boot 的 loong64 打包改动不在本目录（避免修改其他员工文件范围）：
  见 `docs/work/kernel-boot.md` 5.5 节；应交给 `seccomp-systemd-eng` /
  `lead` 排期。
- shim 无 loong64（Ubuntu 15.8 与 Debian 16.1 均只有 amd64/arm64；上游 15.8
  也没有 loongarch 移植）。M1 不做 Secure Boot。
