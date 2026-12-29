# Debian loong64 与 Ubuntu Noble 源码包映射

数据快照：2026-12-26（UTC）。Debian 使用 `deb.debian.org` 的 sid 主仓库 loong64 二进制索引（main/contrib/non-free/non-free-firmware）；Ubuntu 使用 Noble 各套件源码索引。

## 规模

- Debian sid loong64 二进制包：74,728 个（4 个组件）
- Debian sid loong64 覆盖的唯一源码包名：42,159 个
- 其中 Debian main 组件覆盖的唯一源码包名：41,769 个
- Ubuntu Noble release 源码包：37,306 个；合并各套件后的唯一源码包：37,752 个

## 映射结果（以 Ubuntu Noble release 37,306 个源码包为分母）

| 指标 | 数量 | 比例 |
|---|---:|---:|
| 同名源码包在 Debian loong64 任一组件已构建 | 33,283 | 89.2% |
| 同名源码包在 Debian main loong64 已构建 | 32,949 | 88.3% |

| Ubuntu 组件 | Noble release 源码包 | Debian loong64 任一组件映射 | Debian main 映射 |
|---|---:|---:|---:|
| main | 2,390 | 1,831 | 1,822 |
| restricted | 23 | 0 | 0 |
| universe | 34,387 | 31,098 | 31,075 |
| multiverse | 506 | 354 | 52 |

## 版本关系（仅同名且已映射的 Noble release 源码包）

- Debian sid 版本更高：27,609
- 版本字符串完全相同：5,539
- Ubuntu Noble 版本更高：135

> 重要限制：Debian sid 的软件包版本普遍新于 Ubuntu Noble，且 Debian 二进制包不能混入最终 Ubuntu 仓库。这里的映射只用于评估“该源码包在 Debian loong64 是否已证明可构建/可运行”，不等于 Ubuntu Noble 对应版本可直接复用，也不代表补丁和 ABI 兼容。

