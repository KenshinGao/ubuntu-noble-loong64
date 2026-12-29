# scripts/bootstrap — Noble Loong64 bootstrap 脚本骨架

> 状态：**骨架 / 仅部分已在宿主执行验证**。截至 2026-12-26：
> - `check-host.sh` 已执行（W1 安装后检查通过）；
> - `make-cross-wrappers.sh` 与 `verify-hello.sh` 已执行（static/dynamic hello 通过）；
> - `fetch-w2-sources.sh` 的下载结果与 SHA256 已校验（4 个 W2 源码包），脚本 `--check-only` 复核通过；
> - T7：lead 已授权并安装 W2 宿主构建工具（39 个新包）；`build-w2.sh` 已实际执行：binutils（lead 执行，成功）、glibc stage1（成功）、gcc-13（最终成功，24 个 `.deb`）、glibc stage2（成功，9 个 `.deb`）；另外交叉构建了 loong64 目标库 gmp/mpfr4/mpclib3/isl/zlib（全部成功）。gcc-14 未构建。详见 docs/work/toolchain.md 4.4.1–4.4.5。
> - 2026-12-27：W3 已构建 27 个基础源码包；`assemble-w3-rootfs.sh` 组装出 `rootfs-w3`（含 gcc）和 `rootfs-w3-boot`（仅运行时）；`qemu-chroot-w3.sh` 原生编译 hello 成功；`make-w3-initramfs.sh` 生成 initramfs；QEMU 9.1 已启动内核和 initramfs。详见 `docs/work/w3-rootfs.md`。
>
> 本目录脚本只读写工作区和 `/tmp`，不修改 `/etc`、不安装/删除系统包、不执行 git 操作。

## 文件

| 文件 | 用途 | 状态 |
|---|---|---|
| `check-host.sh` | 只读检查 W1 交叉工具链包版本、编译器、qemu、binfmt 以及缺哪些 W2 宿主工具 | 已执行 |
| `make-cross-wrappers.sh` | 在 `reports/work/toolchain-cross-bin/` 下创建 `loongarch64-linux-gnu-{gcc,g++,cpp}` 符号链接，补足 Ubuntu 交叉包不提供的无版本号命令 | 已执行（不修改 `/usr/bin`） |
| `fetch-w2-sources.sh` | 按固定版本/SHA256 下载 binutils、gcc-13、gcc-14、glibc 源码包到 `data/raw/w2/` | 下载/校验已执行，`--check-only` 复核通过 |
| `build-w2.sh` | W2 源码构建顺序（binutils → glibc stage1 → [gcc-14] → gcc-13 → glibc stage2） | T7 已执行 binutils（lead）/glibc stage1/gcc-13/glibc stage2，全部成功；gcc-14 未执行 |
| `verify-hello.sh` | 交叉编译 static/dynamic hello 并用 qemu 运行，输出 `file`/`readelf` | 已执行 |
| `patches/glibc-loong64-arch.patch` | T1 旧副本；**已弃用**，正式补丁为 `patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch`（lead 管理） | 不再使用；glibc stage1/stage2 已用正式补丁构建成功 |
| `patches/zlib-bootstrap-cross-minizip.patch` | zlib minizip 交叉构建修正（T7 使用） | 已应用并成功构建 zlib |
| `patches/mpfr4-bootstrap-nodoc.patch` | mpfr4 `nodoc` 时跳过 build-doc（T7 使用） | 已应用并成功构建 mpfr4 |
| `hello.c` | hello world 测试源码 | 已使用 |
| `build-w3-simple.sh` | 构建 W3 基础源码包（`-a loong64 -d -b`，带 target sysroot 环境、`QEMU_LD_PREFIX`、日志） | 已用于 27 个 W3 源码包 |
| `assemble-w3-rootfs.sh` | 用 `dpkg-deb -x` 组装 W3 rootfs（`--with-gcc` / `--runtime-only`） | 已执行；`rootfs-w3` 与 `rootfs-w3-boot` 已生成 |
| `make-w3-initramfs.sh` | 组装仅运行时 rootfs、编译静态 `/init`、生成 initramfs | 已执行；`data/processed/w3-initramfs.cpio.gz` |
| `w3-init.c` | 最小静态 init：挂载伪文件系统、运行目标命令、打印标记 | 已编译并在 QEMU 9.1 中运行 |
| `../../scripts/test/qemu-chroot-w3.sh` | qemu-user chroot 原生 gcc 编译 hello | 已执行成功 |
| `../../scripts/test/qemu-system-w3.sh` | QEMU 9.1 启动内核/initramfs 冒烟 | 已执行成功 |

## 常用命令

```bash
cd /data/dsh/ubuntu-loongarch64

# 1) 检查宿主
scripts/bootstrap/check-host.sh

# 2) 创建无版本号交叉命令（只写 reports/work/ 下的符号链接）
scripts/bootstrap/make-cross-wrappers.sh
export PATH="$PWD/reports/work/toolchain-cross-bin:$PATH"
loongarch64-linux-gnu-gcc --version

# 3) 验证 hello（不写工作区，使用 /tmp）
scripts/bootstrap/verify-hello.sh

# 4) 下载/校验 W2 源码
scripts/bootstrap/fetch-w2-sources.sh --check-only

# 5) 查看（不是执行）W2 构建计划
scripts/bootstrap/build-w2.sh --dry-run
```

## 关键限制

1. Ubuntu 的 `gcc-13-loongarch64-linux-gnu` 只提供 `loongarch64-linux-gnu-gcc-13` 等带版本号命令；
   不像官方文档示例中的 `loongarch64-linux-gnu-gcc`。`binutils`/`glibc` 的 Debian 打包规则会直接调用
   `$(DEB_HOST_GNU_TYPE)-gcc`，所以构建时必须用 wrapper 目录把无版本号命令放进 `PATH`，或显式覆盖
   `DEB_GCC_VERSION`（glibc 支持，binutils 不支持）。
2. `build-w2.sh` 使用 `dpkg-buildpackage -d`（跳过 Build-Depends 检查）和 `nocheck nodoc` profile，
   因为 amd64 归档中没有 loong64 的目标架构 build-deps。**这是偏差，不是推荐的最终做法**；
   每一次构建仍需记录实际用到的宿主工具版本和日志。
3. T7 已按 lead 授权安装宿主构建工具（debhelper、quilt、bison、flex、texinfo、libisl-dev、libmpc-dev 等），
   并已交叉构建 loong64 目标库 gmp/mpfr4/mpclib3/isl/zlib，解包到 `data/processed/w2-build/target-sysroot/`（未安装到宿主 `/usr`）。
   gcc-13 的 `cross-build-native` 通过 `patches/gcc-13/0001-bootstrap-target-libs.patch`（lead 管理）使用 target-sysroot 的 GMP/MPFR/MPC，并临时 `--without-isl`/`--without-system-zlib`；`-d` 偏差仍存在。
   `build-w2.sh --execute` 仅用于已授权/已就绪的步骤，不要擅自扩大范围。
