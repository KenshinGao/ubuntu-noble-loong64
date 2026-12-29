# Build-farm templates (M1 preparation)

> 状态：**模板，尚未在宿主验证**。M0/M1-prep 没有安装 sbuild/debootstrap，
> 也没有创建 loong64 chroot 或执行任何真实构建。M1 宿主就绪后逐项验证并记录。

| 文件 | 用途 | 验证状态 |
|---|---|---|
| `sbuild-loong64-native.conf` | 原生 loong64 宿主上的 sbuild 配置 | 未验证；需 `man sbuild.conf` 核对键名 |
| `sbuild-loong64-qemu.conf` | amd64 宿主 + qemu-user-static binfmt 的 loong64 chroot | 未验证；需确认 binfmt_misc 与 chroot 可用 |
| `debootstrap-loong64.sh` | 两阶段 debootstrap 骨架（MIRROR 指向项目本地镜像） | 未验证；**不可**对 archive.ubuntu.com 直接运行（无 loong64） |
| `dpkg-buildpackage-cross.env` | 交叉构建环境变量模板 | 未验证；`stage1 cross` 需逐包调整 |
| `apt-source-local.list` | M1 本地仓库 apt 源（trusted=yes） | 仅 M1 本地测试 |

共同前提：

1. M1 宿主准备（W1）由用户/`lead` 确认后执行；这些模板不会被本仓库脚本自动执行。
2. 最终 rootfs 只能使用项目从 Ubuntu Noble 源码构建的包；不得混入 Debian 二进制包。
3. 每个真实构建都必须生成 provenance 记录（`scripts/build/provenance.py`）并更新队列状态。
