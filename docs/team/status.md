# 团队状态

> 更新时间：2026-12-27（Asia/Shanghai）

## 当前阶段

- M0 已完成并提交。
- M1 进行中：W2/W3 已构建，W3 rootfs 已通过 qemu-user chroot 与 QEMU 9.1 启动冒烟；
  龙芯服务器当前为 openEuler，SSH/虚拟化接入待用户确认（ADR 0005）。

## 第一轮产出（review）

| 员工 | 任务 | 产出 |
|---|---|---|
| `toolchain-eng` | T1 交叉工具链 W1 + W2 前提 | W1 安装/hello 验证完成；发现 glibc 打包缺 loong64；W2 未编译 |
| `kernel-boot-eng` | T2 内核与启动链 | 内核配置草案已交叉编译 vmlinuz.efi；GRUB 补丁草案；Secure Boot 结论 |
| `seccomp-systemd-eng` | T3 libseccomp/systemd | 8 补丁系列；systemd 3 补丁；chrony 阻塞发现 |
| `buildfarm-eng` | T4 构建脚本 | 构建/仓库/provenance 脚本 + dry-run 29/29 PASS |
| `qa-hw-eng` | T5 硬件/测试 | 硬件采集脚本、QEMU 冒烟、M1 测试矩阵 |
| `installer-eng` | T6 安装器审计 | Subiquity/Curtin 无 loong64；M4 方案比较 |

## 已做决策

- ADR 0002：内核方案 A（linux-loong + linux-meta-loong）、Debian 风格 meta 命名、
  M1 关闭模块签名/lockdown、M1 不做 Secure Boot、M1 不阻塞在 GRUB 打包。
- ADR 0003：libseccomp 8 补丁系列；systemd 两阶段；chrony 与补丁版 libseccomp 一起；
  apt seccomp 暂缓；W2 首轮允许 `-d` 偏差；授权最小宿主构建工具。

## 第二轮（进行中/待启动）

- T7：toolchain-eng 安装宿主构建工具并执行 W2。
- T8：kernel-boot-eng 按 ADR 0002 更新配置并推进内核打包。
- T9：seccomp-systemd-eng 构建补丁版 libseccomp（等 T7 宿主工具）。
- T10：buildfarm-eng 接入真实构建 provenance（等 T7 产物）。

## 待用户

- 龙芯 openEuler 服务器的 SSH/虚拟化接入方式与硬件信息；
- Secure Boot 是否硬性要求（当前默认 M1 不做）。
