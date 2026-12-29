# M2 T59：full/non-stage1 + UEFI systemd 255.4 构建与验证报告

> 日期：2026-12-27（Asia/Shanghai）
> 执行：`systemd-eng`；任务：T59 full/non-stage1 + UEFI systemd 255.4 隔离构建与验证。
> 结论：**全量非 stage1 + UEFI 构建成功**，隔离输出 `data/processed/m2-t59/systemd/` 共 **27 个 `.deb`**（另 21 个 `.ddeb`、0 个 udeb）；**154 个 ELF 全部 DYN/PIE、0 DT_TEXTREL**；UEFI PE32+ LoongArch64 产物（`systemd-bootloongarch64.efi`、`linuxloongarch64.efi.stub`、`addonloongarch64.efi.stub`）已生成；所有目标特性宏为 1；`M2_SYSTEMD_UEFI_VERIFY=OK`。**未修改** accepted T52/T54/T56 stage1 systemd debs、T57/T49/T55/T57 rootfs/initramfs、T53/T58 artifacts 或 shared `target-sysroot`/`target-shlibs`；未进行 host installs/SSH/BMC/kexec；未 git commit/README/docs/handoff 编辑。

## 0. 摘要

| 项目 | 结果 |
|---|---|
| 构建输出（隔离） | `data/processed/m2-t59/systemd/` |
| 构建包数量 | **27 `.deb`**；21 `.ddeb`；0 `.udeb`；另有 `.changes`/`.buildinfo` |
| 相对 T52 stage1 新增包 | `systemd-container`、`systemd-journal-remote`、`systemd-coredump`、`systemd-userdbd`、`systemd-homed`、`systemd-boot`、`systemd-boot-efi`、`systemd-ukify`（T52 的 19 + 8 = 27） |
| 完整 UEFI 文件 | `systemd-boot-efi` 包内：`systemd-bootloongarch64.efi`、`linuxloongarch64.efi.stub`、`addonloongarch64.efi.stub`（均 PE32+ LoongArch 64-bit） |
| ELF/PIE/TEXTREL | **154 ELF，全部 DYN；0 DT_TEXTREL**；8 个 key binaries 均 `DYN (Position-Independent Executable file)` |
| 特性（`config.h`） | `ENABLE_BOOTLOADER=1`、`ENABLE_POLKIT=1`、`HAVE_SECCOMP/KMOD/DBUS/APPARMOR/LIBIPTC/LIBCRYPTSETUP/LIBCRYPTSETUP_PLUGINS/LIBCURL/MICROHTTPD/ELFUTILS/TPM2/LIBFIDO2/QRENCODE/...=1` |
| `systemd-container` / `libnss-mymachines` | 均存在；`libnss-mymachines` 依赖 `systemd-container (= 255.4-1ubuntu8.19)` |
| UEFI LSX 检查 | `objdump -d` 15824 行；未发现 LSX/LASX 指令（`lsx_or_lasx_mnemonic_matches=0`） |
| 验证脚本结果 | `M2_SYSTEMD_UEFI_VERIFY=OK` |
| T49/T57 rootfs、QEMU、ISO | **未执行**；T57 rootfs 未改动；全量包尚未晋升 accepted |
| 验证状态 | **full/UEFI 构建、打包、产物/特性/依赖审计通过；UEFI 启动/QEMU/真机未验证** |

## 1. 输入、补丁与配置

- 依赖输入：`reports/work/m2-systemd-uefi-deps-report.md`（T53，9/10 前置 dev 依赖）与 `reports/work/m2-systemd-uefi-deps2-report.md`（T58，`libpolkit-gobject-1-dev` 链完成，GIR 精简）。目标 sysroot 当前 146 packages/2334 files；T53/T58 的 10/10 请求 dev 依赖已可用。
- 构建源：fresh `data/raw/w3/systemd/systemd_255.4-1ubuntu8.19.dsc`（`dpkg-source -x`）。
- **补丁（按数字顺序直接 `patch -p1` 应用，0003 未加入 debian/patches/series）**：
  1. `patches/systemd/0001-debian-enable-loong64-seccomp.patch`
  2. `patches/systemd/0002-debian-enable-loong64-uefi.patch`（`debian/control`、`debian/systemd.install`、`debian/systemd.manpages` 加 `loong64`）
  3. `patches/systemd/0003-loongarch64-efi-simd-flags-conditional.patch`（`src/boot/efi/meson.build`，GCC 13 条件空操作）
  4. `patches/systemd/0005-enable-cross-dbus-interfaces.patch`
  5. `patches/systemd/0006-enable-pie-for-loong64-cross.patch`（`-Db_pie=true`）
  - 顺序验证：临时 fresh 树上 5 个补丁全部干净应用；`dpkg-source --before-build` 返回 0；T59 wrapper 在首次构建应用、resume 时检测为 already applied。
- **构建 profiles**（非 stage1）：`DEB_BUILD_PROFILES='nocheck nodoc noinsttest'`；`DEB_BUILD_OPTIONS='nocheck nodoc'`。
  - `stage1` 不存在；`noinsttest` 排除 `systemd-tests`；`nodoc` 跳过文档/man；`nocheck` 跳过测试。
  - `debian/rules` 的 `ifeq (, $(filter stage1,...))` 分支启用 full 特性并设置 `-Dukify=enabled`、`-Dbootloader=auto`、TMP/audit/openssl/p11kit 等；`-Dstatic-libsystemd=true`、`-Db_pie=true`、`-Dtests=false`、`-Dman=disabled`。
- 构建环境：
  - `TARGET_SYSROOT=$PWD/data/processed/w3-build/target-sysroot`
  - `PATH=$OUTROOT/tools/bin:$PWD/reports/work/toolchain-cross-bin:$PWD/data/processed/w3-build/systemd/tools/dh-nss/usr/bin:$PATH`
  - `PERL5LIB`/`DH_AUTOSCRIPTDIR` 指向 workspace dh-nss
  - `PYTHONPATH=$PWD/data/processed/w3-build/python-pyelftools/root/usr/lib/python3/dist-packages`（workspace pyelftools 0.30；用于 Meson `bootloader=auto` 检测）
  - `DEB_CPPFLAGS_APPEND`/`DEB_LDFLAGS_APPEND` 指向 `TARGET_SYSROOT` 的 include/lib；`DEB_CFLAGS_APPEND`/`DEB_CXXFLAGS_APPEND='-Wno-error=shift-overflow'`
  - `QEMU_LD_PREFIX=/usr/loongarch64-linux-gnu`；`QEMU_SET_ENV=LD_LIBRARY_PATH=$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu`
  - `-j2`（JOBS=2，满足 2–3 限制）
- 预检：host `meson 1.3.2`、`ninja 1.11.1`、`gperf`、`msgfmt`、cross GCC 13、`qemu-loongarch64-static`、Python 3.12 可用；所有目标 `.pc` 模块 PRESENT（libapparmor/libiptc/libcryptsetup/libcurl/libmicrohttpd/libdw/libelf/polkit-gobject-1/tss2-esys/tss2-mu/libfido2/libqrencode/libseccomp/libkmod/blkid/mount/fdisk/libpcre2-8/audit/libidn2/libselinux/openssl/libcrypt/pam/p11-kit-1/libgcrypt/libzstd/liblz4/liblzma/libacl/libcap）。`python3pefile`/`lxml` 缺失，但在 `nocheck`+`noinsttest` profiles 下构建成功（见 caveats）。

## 2. 构建命令、失败与 resume

T59 本地 wrapper（新增，未修改 shared T56 scripts）：`scripts/test/m2-systemd-uefi-build.sh`。

### 2.1 第一次完整尝试（编译/安装成功；packaging 阶段 shlibdeps 失败）

```bash
cd /data/dsh/ubuntu-loongarch64
W3_SYSTEMD_UEFI_OUTROOT="$PWD/data/processed/m2-t59/systemd" \
W3_SYSTEMD_UEFI_LOG="$PWD/reports/work/m2-systemd-uefi-build.log" \
W3_JOBS=2 \
scripts/test/m2-systemd-uefi-build.sh
```

- 实际编译命令：`cd .../m2-t59/systemd/src && dpkg-buildpackage -a loong64 -d -b -uc -us -j2`。
- 结果：编译、安装、strip 均完成；`dpkg-buildpackage: error: debian/rules binary subprocess returned exit status 2`（attempt1 日志第 284782 行，文件大小 31,325,643 bytes）。
- 失败点：`dh_shlibdeps`（`debian/rules:273`）中 `dpkg-shlibdeps` 找不到 `libcryptsetup.so.12`（attempt1 日志 284764–284774 行，涉及 `systemd-cryptenroll`、`systemd-cryptsetup`、`systemd-veritysetup`、cryptsetup token plugins 等）。
- 根因：T53 的 `libcryptsetup.so.12` 位于 target sysroot **`/lib/loongarch64-linux-gnu/`**，而 shared `dh_shlibdeps`/`dpkg-shlibdeps` wrapper 只添加 `$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu` 搜索路径；`target-shlibs.local` 已有 `libcryptsetup 12 libcryptsetup12 (>= 2:2.7.0)`，所以**不是缺包/缺 shlibs 条目**。未修改 shared sysroot/wrapper。
- 处理：在 T59 输出内创建本地 wrapper `data/processed/m2-t59/systemd/tools/bin/dpkg-shlibdeps`：
  ```bash
  exec "${W3_T59_DPKG_SHLIBDEPS_SHARED:?}" \
    -l"${TARGET_SYSROOT:?}/lib/loongarch64-linux-gnu" "$@"
  ```
  其中 `W3_T59_DPKG_SHLIBDEPS_SHARED` 指向 shared `reports/work/toolchain-cross-bin/dpkg-shlibdeps`；不修改 shared wrapper/target-sysroot/target-shlibs。该逻辑已写入 T59 wrapper，后续 clean build 可直接使用。

### 2.2 Resume（使用已配置/已编译树，-nc）

先保留失败日志：

```bash
cp reports/work/m2-systemd-uefi-build.log reports/work/m2-systemd-uefi-build-attempt1.log
```

然后：

```bash
cd /data/dsh/ubuntu-loongarch64
W3_SYSTEMD_UEFI_NC=1 \
W3_SYSTEMD_UEFI_OUTROOT="$PWD/data/processed/m2-t59/systemd" \
W3_SYSTEMD_UEFI_LOG="$PWD/reports/work/m2-systemd-uefi-build.log" \
W3_JOBS=2 \
scripts/test/m2-systemd-uefi-build.sh
```

- resume 命令实际为 `dpkg-buildpackage -a loong64 -d -b -nc -uc -us -j2`（未重新编译）。
- 结果：**`T59_RESUME_RC=0`**，最终日志 `reports/work/m2-systemd-uefi-build.log` 第 1663 行 `===== EXIT systemd full/UEFI rc=0 =====`，第 1664 行 `output_debs=27`。
- 当前 wrapper 已包含本地 shlibdeps wrapper，因此从 fresh 源重新 clean build 也会自动使用该 `/lib` 搜索路径；本轮通过 resume 验证了 packaging 成功。

## 3. 产物、SHA 与日志

- 隔离输出目录：`data/processed/m2-t59/systemd/`
  - 27 个 `.deb`、21 个 `.ddeb`、0 个 udeb；`systemd_255.4-1ubuntu8.19_loong64.changes`/`.buildinfo`、`systemd_255.4.orig.tar.gz`、`src/`、`tools/`。
- 新增 full 非 stage1 包（T52 的 19 个包之外）：
  - `systemd-container`（49 files）
  - `systemd-journal-remote`（16 files）
  - `systemd-coredump`（14 files）
  - `systemd-userdbd`（9 files）
  - `systemd-homed`（16 files）
  - `systemd-boot`（15 files）
  - `systemd-boot-efi`（6 files，含 UEFI PE 二进制）
  - `systemd-ukify`（6 files；Architecture all）
- 关键新增包 SHA256：
  - `systemd_255.4-1ubuntu8.19_loong64.deb` `353aedbbdbc7cfafb57924e3a9d5833d282bdec1b730a4c97a0e9f7a04aeee82`
  - `systemd-container_...` `0eed9125f84f82ab05caaa914ed2f12efe2510e633e4747106b9a6d44b10b39a`
  - `libnss-mymachines_...` `a0f4a76e91a763684de8adbe0e56f2486f2cf8b0ed8a83885527ec9a401968c6`
  - `systemd-boot_...` `42bbc7d39bc46098a65a888be10f307286ca90c86b490ca48dac2f25ef444cb2`
  - `systemd-boot-efi_...` `0d68829a499cd45c5d4ba1ae0361e5d7e10161ddf997724902452f1c15686924`
  - `systemd-ukify_...` `9e1938a6d888d5d6f9aa77e91fa0f133d7aa51a001d0f57e5002ae23cd40594b`
  - `systemd-homed_...` `b1da904fb1838c7a71eae6852db7b56192127bbc60d076f53d031d2590b128cc`
  - `systemd-journal-remote_...` `d74605c5c6dbcff04f2507c11f64043d7b1090ea5c80cde0837dd728cd07a9bc`
  - `systemd-coredump_...` `99ce16103cf85c499a8c8cd9ae75606fd11e618ffe7a5ee9004c324d4496ce03`
  - `systemd-userdbd_...` `25c9c391094ede75549da304ec9b7dfee93750d77e08dbced9f60fe24702cf1e`
- 全部 27 个 `.deb` SHA256（完整）：

```text
215fde8f471b589368fd8f44b97ca9676e04d03817f47f797853be2b6ab14373  libnss-myhostname_255.4-1ubuntu8.19_loong64.deb
a0f4a76e91a763684de8adbe0e56f2486f2cf8b0ed8a83885527ec9a401968c6  libnss-mymachines_255.4-1ubuntu8.19_loong64.deb
a6782982518feb4f4b6892fc1b2e7e796fc3475a0d7ee44c625eb24b2031743c  libnss-resolve_255.4-1ubuntu8.19_loong64.deb
69618df8a23a2866ba30a04807518ffe7a9852c1a948c8e01ccc57c5bd3ac71b  libnss-systemd_255.4-1ubuntu8.19_loong64.deb
0d1ad1315fbe31e1c12acf29b3fc85675c6602609648b13f6723b3c321b29fc0  libpam-systemd_255.4-1ubuntu8.19_loong64.deb
b2bb4f75e2f2467aa399a464af5b617117644d23730c7a046d6374bdb435fa17  libsystemd0_255.4-1ubuntu8.19_loong64.deb
4f057179d03a356bb2b20f1d9976e802d812dc4461316191f2c9553d28860692  libsystemd-dev_255.4-1ubuntu8.19_loong64.deb
c810364559da3890b2bbf3ea3c0268a719457ac88f4e66930fb1dfd8e60db253  libsystemd-shared_255.4-1ubuntu8.19_loong64.deb
8113a0a431d5ed697d20a344c5886ad094723e48aa03381e140718322ae42fc2  libudev1_255.4-1ubuntu8.19_loong64.deb
36b20bdf2cb61230848390b9580e121ec3ccff38508c4aab31ff7218847dffd3  libudev-dev_255.4-1ubuntu8.19_loong64.deb
353aedbbdbc7cfafb57924e3a9d5833d282bdec1b730a4c97a0e9f7a04aeee82  systemd_255.4-1ubuntu8.19_loong64.deb
42bbc7d39bc46098a65a888be10f307286ca90c86b490ca48dac2f25ef444cb2  systemd-boot_255.4-1ubuntu8.19_loong64.deb
0d68829a499cd45c5d4ba1ae0361e5d7e10161ddf997724902452f1c15686924  systemd-boot-efi_255.4-1ubuntu8.19_loong64.deb
0eed9125f84f82ab05caaa914ed2f12efe2510e633e4747106b9a6d44b10b39a  systemd-container_255.4-1ubuntu8.19_loong64.deb
99ce16103cf85c499a8c8cd9ae75606fd11e618ffe7a5ee9004c324d4496ce03  systemd-coredump_255.4-1ubuntu8.19_loong64.deb
f476e942684b1dc5a17ddfc5f375047bcdfe50f9ef57a43dcd74a18c93906622  systemd-dev_255.4-1ubuntu8.19_all.deb
b1da904fb1838c7a71eae6852db7b56192127bbc60d076f53d031d2590b128cc  systemd-homed_255.4-1ubuntu8.19_loong64.deb
d74605c5c6dbcff04f2507c11f64043d7b1090ea5c80cde0837dd728cd07a9bc  systemd-journal-remote_255.4-1ubuntu8.19_loong64.deb
9bca9bc1307346c162661004049374430f7c2cf65764393436c3246280b79b3f  systemd-oomd_255.4-1ubuntu8.19_loong64.deb
c3d4e6b6120230f889e2fd0c22e2a1306527fddbadb5c4545228748488851472  systemd-resolved_255.4-1ubuntu8.19_loong64.deb
838199eeeefa33f376994bd2ee7002f6b0a4ef30212f00a51f9c3cc74b4d9238  systemd-standalone-sysusers_255.4-1ubuntu8.19_loong64.deb
d4b301d82f1c1d7f7865f38da44662926c25d44c0225ea174c4c73897e2a3db7  systemd-standalone-tmpfiles_255.4-1ubuntu8.19_loong64.deb
95b5382d7e299e9887d87ddd0fb7350acec1503cbc75ea8421083e331fb06116  systemd-sysv_255.4-1ubuntu8.19_loong64.deb
a0b75d6e40fc0da3c9255c6ae8a59570cafdff506bf4fdd119faf20a90cbbb05  systemd-timesyncd_255.4-1ubuntu8.19_loong64.deb
9e1938a6d888d5d6f9aa77e91fa0f133d7aa51a001d0f57e5002ae23cd40594b  systemd-ukify_255.4-1ubuntu8.19_all.deb
25c9c391094ede75549da304ec9b7dfee93750d77e08dbced9f60fe24702cf1e  systemd-userdbd_255.4-1ubuntu8.19_loong64.deb
93d6c1ed743c021f3554905a6727f581fdeb77b1960936dba9df1bbb2410a0a9  udev_255.4-1ubuntu8.19_loong64.deb
```

- 全部 50 个构建 artifact（27 `.deb` + 21 `.ddeb` + `.changes` + `.buildinfo`）的 SHA256 与独立清单：
  - `reports/work/m2-systemd-uefi-artifacts.sha256`（50 行）
  - `reports/work/m2-systemd-uefi-artifacts.tsv`（27 行；含 package/version/arch/size/sha/file_count/Depends/Pre-Depends）
- UEFI 文件（位于 `systemd-boot-efi` 包）：
  - `usr/lib/systemd/boot/efi/systemd-bootloongarch64.efi`，91136 bytes，SHA256 `4dc222c42f9ab6f6fe5fdc30f179e28da8f51151504bcb7b0e137bcd791d447b`
  - `usr/lib/systemd/boot/efi/linuxloongarch64.efi.stub`，60928 bytes，SHA256 `d8b6d0429b70fb702a32a6b117cd886bd138f0eb528d702d5d9853bdb8a301a6`
  - `usr/lib/systemd/boot/efi/addonloongarch64.efi.stub`，2560 bytes，SHA256 `afdd132df678900b1b9a1ee47c2077e5b02bf658d9aaf3daf1c0cc219d51b74f`
  - 三个文件 `file` 均识别为 `PE32+ executable (EFI application) LoongArch 64-bit`；`objdump -d` 15824 行中未命中 `vadd|vld|vst|lsx|lasx`（`lsx_or_lasx_mnemonic_matches=0`）。
  - 文件清单证据：`reports/work/m2-systemd-uefi-uefi-files.tsv`、`reports/work/m2-systemd-uefi-uefi-lsx-check.txt`。
- 日志/证据（均未修改旧报告）：

| 文件 | 大小 / 行数 | SHA256 |
|---|---|---|
| `reports/work/m2-systemd-uefi-build-attempt1.log` | 31,325,643 B / 284,782 行 | `49a68d71f4619edacd31bf127f8f870e5cc90972442d880924015fea378452dc` |
| `reports/work/m2-systemd-uefi-build.log` | 226,926 B / 1,665 行（resume） | `b25319285da6f9cc2fd52c74b7c28aa0f2b52c0848df5a73e207594ce10314e6` |
| `reports/work/m2-systemd-uefi-verify.log` | 1,935 B | `e917f1f1ce980811d88c543f6e9822a678cd72d9be9b63da5ad66e54b7e67ef2` |
| `reports/work/m2-systemd-uefi-artifacts.tsv` | 8,017 B | `79524abe1500405fd87899a2f179895585608c0395cfb6ba3a8faa8003431ed3` |
| `reports/work/m2-systemd-uefi-artifacts.sha256` | 5,745 B / 50 行 | `799787a0cc211c67ef98aac8f904eae38f2d31425d2be49a3176a43ca13b1b4c` |
| `reports/work/m2-systemd-uefi-config.h` | 12,876 B | `b60db6fe5ed5b34d3adf5ca8a145e5dd398686fbfc87479f947e4478dd5cebd5` |
| `reports/work/m2-systemd-uefi-uefi-files.tsv` | 787 B | `f5941ecc594f0fe26d9fd2135b226a6fa06b5fee2e761a8b87bd4e8cce9a692e` |
| `reports/work/m2-systemd-uefi-uefi-lsx-check.txt` | 252 B | `b2b7563808890050247bbe4b17a99459f89ad5fcf82fc332627cd1a4cd93c127` |

- build log（`m2-systemd-uefi-build.log` 与 `attempt1.log`）匹配 `.gitignore` 的 `reports/work/m2-*-build*.log`，为 gitignored evidence；其余 reports 文件可正常 review。
- 隔离输出目录中的 `src/obj-loongarch64-linux-gnu/config.h` 已复制为 `reports/work/m2-systemd-uefi-config.h`；`meson configure` 输出保存在 `reports/work/m2-systemd-uefi-meson-options.txt`。

## 4. 配置与特性验证

- `config.h` 目标特性（均 =1）：
  - UEFI：**`ENABLE_BOOTLOADER=1`**（`bootloader=auto` 在 workspace pyelftools 0.30 + `python3` 检测后启用）。
  - polkit：**`ENABLE_POLKIT=1`**（C `libpolkit-gobject-1`；无 GIR 依赖）。
  - seccomp/kmod/dbus/apparmor/iptc/cryptsetup/curl/microhttpd/elfutils/tpm2/fido2/qrencode：`HAVE_SECCOMP`、`HAVE_KMOD`、`HAVE_DBUS`、`HAVE_APPARMOR`、`HAVE_LIBIPTC`、`HAVE_LIBCRYPTSETUP`、`HAVE_LIBCRYPTSETUP_PLUGINS`、`HAVE_LIBCURL`、`HAVE_MICROHTTPD`、`HAVE_ELFUTILS`、`HAVE_TPM2`、`HAVE_LIBFIDO2`、`HAVE_QRENCODE` 全部 =1。
  - 其他：`HAVE_OPENSSL=1`、`HAVE_P11KIT=1`、`HAVE_PCRE2=1`、`HAVE_AUDIT=1`、`HAVE_LIBIDN2=1`、`HAVE_SELINUX=1`、`HAVE_ACL=1`、`HAVE_GCRYPT=1`、`HAVE_ZLIB=1`、`HAVE_LZ4=1`、`HAVE_ZSTD=1`。
- Meson options（`m2-systemd-uefi-meson-options.txt`）：`apparmor enabled`、`audit enabled`、`elfutils enabled`、`libcryptsetup enabled`、`libcryptsetup-plugins enabled`、`libcurl enabled`、`libfido2 enabled`、`libidn2 enabled`、`libiptc enabled`、`microhttpd enabled`、`openssl enabled`、`p11kit enabled`、`pcre2 enabled`、`qrencode enabled`、`seccomp auto`、`selinux enabled`、`tpm2 enabled`、`ukify enabled`、`bootloader auto`；`tests false`、`man disabled`。`polkit auto` 解析为 ENABLE_POLKIT=1。
- Python 检测：attempt1 日志第 443 行 `Program python3 (elftools) found: YES (/usr/bin/python3) modules: elftools`；`PYTHONPATH` 指向 `data/processed/w3-build/python-pyelftools/root/usr/lib/python3/dist-packages`（elftools 0.30）；`python3-jinja2` 可用；`pefile`/`lxml` 缺失不影响该 profiles 的构建。
- UEFI 编译证据：attempt1 日志第 152763/152765 行执行 `tools/elf2efi.py` 生成 `linuxloongarch64.efi.stub`、`systemd-bootloongarch64.efi`；第 283347/283348 行安装到 `usr/lib/systemd/boot/efi/`。build.ninja 配置期已有对应目标。
- 无 LSX/LASX：`loongarch64-linux-gnu-objdump -d systemd-bootloongarch64.efi` rc=0、15824 行、无匹配（GCC 13 + 0003 条件化）。

## 5. 包/文件/依赖审计

- 包集合：27 `.deb`，package 名称与预期 full 非 stage1 集合完全一致（T52 19 + 8 新增包）；**0 udeb**；**0 `systemd-tests`**（`noinsttest` 排除）。`systemd-ukify` 为 `Architecture: all`；其余新增 full 包为 `loong64`；`systemd-boot-efi` 架构经 0002 确认为 `loong64`。
- 文件审计（`m2-systemd-uefi-artifacts.tsv` 含每包 file_count/Depends/Pre-Depends）：
  - `systemd` 624 files；`systemd-container` 49；`systemd-boot` 15；`systemd-boot-efi` 6；`systemd-ukify` 6；`systemd-homed` 16；`systemd-journal-remote` 16；`systemd-coredump` 14；`systemd-userdbd` 9；`libnss-mymachines` 5。
  - UEFI 文件全部在 **`systemd-boot-efi`** 包；`systemd-boot` 包为 bootctl/`systemd-bless-boot` 等用户态工具（15 files），依赖 `systemd-boot-efi (= 255.4-1ubuntu8.19)`。
  - `systemd-ukify` 含 `/usr/bin/ukify`、`/usr/lib/systemd/ukify`、`/usr/lib/kernel/install.d/60-ukify.install` 等。
- 依赖审计：
  - `libnss-mymachines` → `systemd-container (= 255.4-1ubuntu8.19)`；`systemd-boot` → `systemd-boot-efi (= 255.4-1ubuntu8.19)`；`systemd-homed` → `systemd-userdbd`/`systemd`；`systemd-journal-remote` → `libcurl4t64`/`libmicrohttpd12t64`/`systemd`；`systemd-container` → `libcurl4t64`/`libseccomp2` 等；`systemd` 声明 `libapparmor1`/`libaudit1`/`libcryptsetup12`/`libseccomp2` 等运行时依赖。
  - `systemd-ukify` 声明 `python3-pefile` 运行时依赖（见 caveats；构建阶段因 `nocheck/noinsttest` 未要求 host pefile）。
  - 所有 built debs 的 Depends/Pre-Depends 均无 `gir1.2-*` / `libgirepository*` / `${gir:...}` 依赖（验证脚本显式扫描）；GIR 运行时不作为构建或运行依赖引入。
  - 本轮仅构建包级/依赖声明审计；完整 T49/T57 rootfs 运行时 closure 尚未在本任务执行（见 next steps）。
- ELF 审计：提取 27 debs 后 **154 ELF，`textrel_count=0`，类型全部 `DYN`**；8 个 key binaries（`systemd`、`systemd-journald`、`systemd-logind`、`udevadm`、`systemd-resolved`、`systemd-analyze`、`bootctl`、`machinectl`）均为 `DYN (Position-Independent Executable file)`。
- 验证脚本：`python3 scripts/test/m2-systemd-uefi-verify.py <outroot> --out-tsv ...`，输出 `M2_SYSTEMD_UEFI_VERIFY=OK`。

## 6. GIR / 特性精简与已知限制

- **GIR/introspection 刻意不引入**：T58 构建 glib2.0/gobject-introspection/policykit-1 时关闭 GIR；systemd full/UEFI 仅使用 C `polkit-gobject-1`（`ENABLE_POLKIT=1`），未构建/依赖 `gir1.2-polkit-1.0`、`gir1.2-glib-2.0*`、`gir1.2-girepository-*` 或 `libgirepository1.0-dev` metapackage；所有 27 deb 无 GIR 依赖。
- **继承的 T53/T58 feature reductions**（本轮未重建这些库）：
  - curl 使用 OpenSSL-only 最小特性（GSSAPI/LDAP/nghttp2/brotli/libpsl/librtmp/libssh/libssh2 关闭）；systemd 配置 `HAVE_LIBCURL=1` 并链接 `libcurl4t64`。
  - libssh GSSAPI 关闭（移除 2 个 GSSAPI symbols）；lvm2 无 lvmlockd/dlm/sanlock/dbusd；apparmor 为 library-only（`libapparmor1`/`libapparmor-dev`）；systemd `HAVE_APPARMOR=1`/`HAVE_LIBCRYPTSETUP=1` 等仍启用。
  - `nodoc`/`nocheck`/`noinsttest`：本轮未生成/安装 man 文档、未运行测试、未构建 `systemd-tests`。
  - `systemd-ukify` 依赖 `python3-pefile`（host 缺失，构建未验证其运行时）；`python3-pyelftools` 仅作为 workspace 构建工具通过 `PYTHONPATH` 使用，不在 target sysroot。
  - 目标 Python 3.12 / GI 工具运行时 ABI、polkitd/agent 等服务端运行时、`systemd-homed`/`systemd-ukify` 的实际运行行为未在 target 上执行/验证。
- 未验证：UEFI firmware/QEMU 启动、`systemd-boot` 在 LoongArch 真机固件上的行为、Secure Boot/signing（Noble 无 loong64 `shim` / `qemu-efi-loongarch64` 可用）；未做 rootfs/ISO/QEMU 集成。

## 7. Lead 需要处理的集成改动（T59 未改共享脚本/文档）

1. **共享 shlibdeps 搜索路径**：`reports/work/toolchain-cross-bin/dpkg-shlibdeps` / `dh_shlibdeps` wrapper 只加 `$TARGET_SYSROOT/usr/lib/loongarch64-linux-gnu`（另有 `/usr/loongarch64-linux-gnu/lib`），未搜索 target sysroot `/lib/loongarch64-linux-gnu`；full systemd 打包时 `libcryptsetup.so.12` 位于该 `/lib` 路径导致 `dh_shlibdeps` 失败。T59 的绕行是隔离输出内的 `tools/bin/dpkg-shlibdeps`（追加 `-l$TARGET_SYSROOT/lib/loongarch64-linux-gnu`）；建议正式修复 shared wrapper（同时考虑一般 multiarch `/lib` 路径），或确认 T53 cryptsetup 库放置/搜索约定。未修改 shared wrapper/sysroot/target-shlibs。
2. **T56 shared systemd build helper 扩展**：`scripts/bootstrap/prepare-w3-systemd-source.sh` 目前只应用 0001/0005/0006；`scripts/bootstrap/build-w3-systemd.sh` 默认 stage1 profiles 并检查 19-deb/T56 verifier。full/UEFI 需要 0002/0003、profiles 去掉 stage1（`nocheck nodoc noinsttest`）、`-b`（含 arch-all `systemd-ukify`）、27-deb 验证；T59 目前用独立 `scripts/test/m2-systemd-uefi-build.sh` + `m2-systemd-uefi-verify.py`。是否晋升/合并由 lead 决定。
3. **补丁文档/管线**：`patches/systemd/series.append` 仍只列 0003；若使用 quilt series 管线，需加入 0001/0005/0006（及 UEFI 0002/0003 的处理）；`patches/systemd/README.md` 已有 UEFI 顺序说明，建议补充 T59 实测结果、`/lib` shlibdeps 搜路径注意点、`systemd-ukify` 的 `python3-pefile` 运行时依赖和 T59 报告链接。T59 按约束未编辑 README/series.append；0003 通过直接 `patch -p1` 应用（未改 source 的 debian/patches/series）。
4. **rootfs/ISO 后续**：T59 仅构建系统包，未改 T57 rootfs/initramfs 或 ISO；任何 T49/T57-style rootfs 集成需增加 full/UEFI 包（至少 systemd-boot、systemd-boot-efi、systemd-container、libnss-mymachines、systemd-ukify、systemd-homed、systemd-journal-remote、systemd-coredump、systemd-userdbd 及相应运行时库），并补 `python3-pefile`/目标 Python 运行时（若使用 ukify）和 UEFI ESP/固件测试；T57/T55 artifacts 未被 T59 修改。
5. **accepted 晋升**：27 debs 当前仅在隔离 `data/processed/m2-t59/systemd`；T52/T54/T56 accepted stage1 debs 保持保护。若 lead 决定晋升 full/UEFI 产物，建议按 T54 流程备份旧 accepted、明确 T52→T59 包集合差异（+8 debs）后再替换，勿直接覆盖。

## 8. 剩余下一步（供后续 T49/T57-style rootfs/QEMU/ISO）

1. 将 T59 的 27 debs（或根文件系统实际需要的子集）按 dpkg 方式纳入 full/UEFI rootfs，更新包清单/closure 与 rootfs initramfs；T57 现有 stage1 rootfs 不含本轮 full 包。
2. 在 rootfs/ESP 集成 `systemd-boot`/`systemd-boot-efi`（含 `systemd-bootloongarch64.efi`、`linuxloongarch64.efi.stub`），准备 UEFI 变量/启动条目与 bootloader firmware；Noble 当前无 `qemu-efi-loongarch64` 包时需外部/自定义固件才能 QEMU 验证。
3. 若使用 `systemd-ukify`，准备 `python3-pefile` 及目标 Python 3.12 运行时；验证 `/usr/bin/ukify` 运行。
4. 验证 full/UEFI 运行时：`systemd-homed`、`systemd-container`/`machinectl`、`systemd-journal-remote`、`systemd-coredump`、`systemd-boot`；包括 T53/T58 精简后的 curl/libssh/lvm2/apparmor 行为；若有 GIR 需求再按 T58 restore 路径重建 glib/GI/polkit（当前无 GIR 依赖假设）。
5. 真机/UEFI 固件验证（不以 QEMU 替代真机验收）；Secure Boot/shim/signing 仍需独立任务。

## 9. 约束遵守与证据索引

- 未进行 host package installs、SSH、Loongson host、BMC、kexec；无 shared `target-sysroot`/`target-shlibs` 修改（只读使用）；无 git commit；未编辑 README/docs/handoff/`patches/systemd/README.md`/`patches/systemd/series.append`/T56 shared build scripts；未修改 accepted T52/T54/T56 systemd debs、T52 candidates、T46 backup、T49/T52/T55/T57 rootfs/initramfs、T57 final artifacts、T53/T58 artifacts。T59 新增 `scripts/test/m2-systemd-uefi-build.sh`、`scripts/test/m2-systemd-uefi-verify.py` 及 `reports/work/m2-systemd-uefi-*` 证据/报告；构建输出在隔离 `data/processed/m2-t59/systemd`。
- 完整性检查：accepted T52 debs（`SHA256SUMS.new`）、T52 candidates（同）、T46 backup（`SHA256SUMS.old`）全部 intact；无 T57/T53/T58 写入。
- 主要证据：
  - `reports/work/m2-systemd-uefi-build-attempt1.log`（编译+安装+失败）
  - `reports/work/m2-systemd-uefi-build.log`（resume packaging 成功）
  - `reports/work/m2-systemd-uefi-verify.log`（`M2_SYSTEMD_UEFI_VERIFY=OK`）
  - `reports/work/m2-systemd-uefi-artifacts.tsv` / `.sha256`（27 deb + 21 ddeb + metadata 的 SHA/依赖/文件统计）
  - `reports/work/m2-systemd-uefi-config.h`、`m2-systemd-uefi-meson-options.txt`
  - `reports/work/m2-systemd-uefi-uefi-files.tsv`、`m2-systemd-uefi-uefi-lsx-check.txt`
  - `reports/work/m2-systemd-uefi-build-report.md`（本报告）
  - 隔离构建树：`data/processed/m2-t59/systemd/`（含 `src/`、27 `.deb`、21 `.ddeb`、`tools/bin/dpkg-shlibdeps`）
