# 数据来源、版本与访问日期

> 访问/下载日期：2026-12-26（Asia/Shanghai）。
> 原始数据位于 `data/raw/`（不纳入 Git）；SHA256 清单见
> [manifests/raw-data-sha256.txt](../manifests/raw-data-sha256.txt)。

## 1. Ubuntu Noble

| 数据/页面 | URL | 用途/备注 |
|---|---|---|
| Noble Release | <http://archive.ubuntu.com/ubuntu/dists/noble/Release> | 官方架构列表；无 loong64 |
| Noble updates Release | <http://archive.ubuntu.com/ubuntu/dists/noble-updates/Release> | 架构列表；无 loong64 |
| Noble security Release | <http://archive.ubuntu.com/ubuntu/dists/noble-security/Release> | 架构列表；无 loong64 |
| Noble backports Release | <http://archive.ubuntu.com/ubuntu/dists/noble-backports/Release> | 架构列表；无 loong64 |
| Noble proposed Release | <http://archive.ubuntu.com/ubuntu/dists/noble-proposed/Release> | 架构列表；无 loong64 |
| Noble Sources（5 suites × 4 components） | `http://archive.ubuntu.com/ubuntu/dists/<suite>/<component>/source/Sources.gz` | 37,306 release 源码包；合并 37,752 |
| Noble amd64 Packages | `http://archive.ubuntu.com/ubuntu/dists/noble/<component>/binary-amd64/Packages.xz` | 最小 rootfs 与二进制依赖分析 |
| noble-updates amd64 Packages | `http://archive.ubuntu.com/ubuntu/dists/noble-updates/{main,universe}/binary-amd64/Packages.xz` | 交叉工具链、更新版包 |
| Ubuntu ports Noble Release | <http://ports.ubuntu.com/ubuntu-ports/dists/noble/Release> | 无 loong64 |
| Ubuntu 支持架构 | <https://wiki.ubuntu.com/UbuntuSupportedArchitectures> | 官方支持架构说明 |
| Ubuntu 24.04.5 镜像列表 | <https://cdimage.ubuntu.com/ubuntu/releases/24.04.5/release/> | 未见 loong64 镜像 |
| Launchpad edk2 bug #2146540 | <https://bugs.launchpad.net/ubuntu/+source/edk2/+bug/2146540> | 官方说明不提供 loongarch64 包/镜像 |
| Ubuntu Server 系统需求 | <https://documentation.ubuntu.com/server/reference/system-requirements/> | 官方支持架构列表（amd64/arm64/armhf/ppc64el/riscv64/s390x） |
| Subiquity Snap 页面 | <https://snapcraft.io/subiquity> | Ubuntu Server 安装器以 snap 分发 |
| Subiquity releases | <https://github.com/canonical/subiquity/releases> | 发布说明提到 snap refresh / live-server ISO |
| 交叉工具链源码 | `gcc-13-cross-ports` 16ubuntu3.3、`gcc-14-cross-ports` 5ubuntu4.2、`cross-toolchain-base-ports` 64ubuntu4.3、`binutils` 2.42-4ubuntu2.12 | 见 Noble updates/security Sources 与 Packages |

## 2. 关键源码包（补丁对比）

| 包 | Ubuntu Noble 基线 | Debian 对比版本 | 来源 |
|---|---|---|---|
| binutils | 2.42-4ubuntu2 | 2.42-4 | Ubuntu pool + Debian snapshot |
| gcc-13 | 13.2.0-23ubuntu4 | 13.2.0-23 | 同上 |
| glibc | 2.39-0ubuntu8 | 2.39-1 | 同上 |
| dpkg | 1.22.6ubuntu6 | 1.22.6 | 同上（native tar） |
| apt | 2.7.14build2 | 2.7.14 | 同上（native tar） |
| systemd | 255.4-1ubuntu8 / updates 255.4-1ubuntu8.19 | 255.4-1；后续 257.2-2 | 同上 |
| libseccomp | 2.5.5-1ubuntu3 / updates 2.5.5-1ubuntu3.1 | 2.5.5-2 | 同上 |
| grub2 | 2.12-1ubuntu7 / updates 2.12-1ubuntu7.3 | 2.14-5（sid） | 同上；另检查 2.12 orig tar |
| linux | 6.8.0-31.31 / updates 6.8.0-163.163 | — | Ubuntu pool diff.gz |
| casper / livecd-rootfs | 1.498 / 24.04.69 | — | Ubuntu pool |

Debian snapshot 页面示例：

- <https://snapshot.debian.org/package/systemd/257.2-2/>
- <https://snapshot.debian.org/package/libseccomp/2.5.5-2/>

## 3. Debian

| 数据/页面 | URL | 用途/备注 |
|---|---|---|
| Debian sid Release | <https://deb.debian.org/debian/dists/sid/Release> | `Architectures` 含 loong64 |
| Debian trixie Release | <https://deb.debian.org/debian/dists/trixie/Release> | 13.8，无 loong64 |
| Debian sid loong64 Packages | `https://deb.debian.org/debian/dists/sid/{main,contrib,non-free,non-free-firmware}/binary-loong64/Packages.xz` | 74,728 个二进制包 / 42,159 个源码名 |
| Debian sid main Sources | <https://deb.debian.org/debian/dists/sid/main/source/Sources.xz> | 43,840 个源码包 |
| Debian ports README | <https://deb.debian.org/debian-ports/README> | 说明 debian-ports 只支持部分架构/suite |
| Debian ports sid Release | <https://deb.debian.org/debian-ports/dists/sid/Release> | 不再列 loong64 |
| Debian buildd 统计 | <https://buildd.debian.org/stats/> | 官方 buildd 统计入口 |
| Debian loong64 buildd | <https://buildd.debian.org/status/architecture.php?a=loong64&suite=sid> | 19,697 installed 等 |
| Debian wiki LoongArch | <https://wiki.debian.org/LoongArch> | 移植背景、porterbox、文档 |
| Debian wiki Ports/loong64 | <https://wiki.debian.org/Ports/loong64> | 工具链、ABI、硬件、镜像状态 |
| Debian 软件包页 | <https://packages.debian.org/sid/grub-efi-loong64>、<https://packages.debian.org/sid/linux-image-loong64>、<https://packages.debian.org/sid/systemd-boot> | 启动链参考 |

## 4. LoongArch / 硬件 / 内核

| 来源 | URL | 用途 |
|---|---|---|
| Loongson 3C6000 发布 | <https://www.loongson.cn/index.php/news/show?id=757> | 3C6000/S、3C6000/D（3D6000）、3C6000/Q（3E6000）规格 |
| 中科院计算所 3C6000 | <http://english.ict.cas.cn/events/annu/202504/t20250411_1041052.html> | LA664、16 核、2.2 GHz、虚拟化 |
| Loongson 固件 | <https://github.com/loongson/Firmware> | UEFI/固件更新 |
| Loongson Linux | <https://github.com/loongson/linux> | 厂商内核参考 |
| LoongArch QEMU | <https://github.com/loongson/qemu> | QEMU 参考 |
| Linux 6.8 cpu-probe.c | <https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/arch/loongarch/kernel/cpu-probe.c?h=v6.8> | LA464/LA664 识别 |
| Linux 6.8 Kconfig | <https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/tree/arch/loongarch/Kconfig?h=v6.8> | 2K2000/2K3000/3A5000/3C5000/3D5000 文本 |
| Phoronix EDAC | <https://www.phoronix.com/news/LoongArch-ECC-EDAC-Driver> | loongson_edac 6.14 合并队列 |

## 5. 数据快照与可复现性

- 快照时间：2026-12-26；Ubuntu/Debian 索引会随时间变化，正式构建前应重新抓取并记录日期。
- 脚本：`scripts/analyze_ubuntu_sources.py`、`scripts/map_debian.py`、`scripts/analyze_core.py`。
- 原始文件 SHA256：`manifests/raw-data-sha256.txt`。
- 限制：部分页面（如 wiki）可能滞后于索引；结论优先以 Release/Packages/Sources 索引和源码为准。
