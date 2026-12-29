# ADR 0002：M1 内核与启动链决策

- 状态：已采纳（由 `lead` 在 M1 准备期决定；等待真机验证）
- 日期：2026-12-26
- 依据：`docs/work/kernel-boot.md`、`docs/work/kernel-boot-evidence.md`

## 决策

1. **内核源码组织采用方案 A：独立 `linux-loong` + `linux-meta-loong`。**
   - 以 Ubuntu Noble `linux` 6.8 源码/打包为基线，新增 `debian.loong/`（参考
     `debian.riscv/` 骨架）和 `linux-meta-loong`。
   - 主 `linux` 源码只做最小增量，使 `linux-libc-dev` 可为 loong64 构建；
     不把 loong64 大规模合入共享 `debian.master` annotations。
   - 理由：减少对 Ubuntu 官方内核打包的侵入，loong64 配置独立维护；代价是需同步
     `linux` 与 `linux-loong` 版本/ABI。

2. **`linux-libc-dev` 由主 `linux` 源码产出。**
   - 与 Ubuntu `linux-riscv` 对 riscv64 的处理方式一致；`linux-loong` 不重复产出
     `linux-libc-dev`（其打包草案中 `do_libc_dev_package=false`）。

3. **meta 包采用 Debian 风格命名：`linux-image-loong64`、`linux-headers-loong64`、
   `linux-modules-loong64`、`linux-loong64`。**
   - 理由：与 Debian loong64 生态命名一致，避免与 Ubuntu 官方
     `linux-image-generic` 等 meta 包混淆；后续如需 Ubuntu 风格别名可再加。

4. **M1 内核配置先关闭 `CONFIG_MODULE_SIG` 与 `CONFIG_SECURITY_LOCKDOWN_LSM`。**
   - 理由：当前没有项目自管签名密钥；内核自动生成 `certs/signing_key.pem` 会使构建
     不可复现，且 Secure Boot 链（shim）目前不存在。
   - M2/M4 在建立项目密钥管理与签名流程后，再按需启用模块签名和 lockdown；不得嵌入
     Canonical 官方证书。

5. **M1 启动验证不阻塞在 GRUB/systemd-boot 打包上。**
   - 优先使用 QEMU + `vmlinuz.efi`（EFI stub / `qemu-system-loongarch64`）验证内核与
     最小 rootfs。
   - M2/M4 正式采用 GRUB 2.12；采纳 `patches/grub2/` 的 `grub-efi-loong64` 平台打包
     补丁草案，编译/真机验证后再定稿。
   - systemd-boot 作为可选方案，交由 systemd 打包改动（`patches/systemd/`）评估，
     不作为 M1 前置条件。

6. **M1 不启用 Secure Boot。**
   - 事实：Ubuntu Noble `shim` 仅 amd64/arm64；上游 shim 15.8 无 loongarch 移植；
     Debian loong64 无 `shim-signed` 二进制包。
   - 若用户后续明确要求 Secure Boot，单独立项（shim 移植、签名基础设施、GRUB
     peimage 支持），不影响 M1/M2 主路线。

7. **GRUB 2.12 适配以 Debian 2.12-9+deb13u4 / 2.14-5 的 loong64 打包为参考，但以
   Ubuntu Noble 2.12-1ubuntu7.3 为基线。**
   - 已在 `patches/grub2/` 准备补丁草案；仅完成 patch 级静态验证，未编译/未真机验证。

## 待验证

- 内核 `.deb` 打包（`linux-loong` / `linux-meta-loong`）与实际安装/升级；
- `vmlinuz.efi` 在 QEMU loongarch64 和目标龙芯硬件上的启动；
- GRUB 补丁编译、`grub-install` 在 ESP 上安装、目标固件启动；
- systemd-boot EFI 构建与目标固件启动；
- 目标机器 CPU/固件/外设信息（见 `docs/hardware-requirements.md`）。
