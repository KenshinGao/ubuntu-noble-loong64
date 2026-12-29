# Ubuntu Noble 源码包架构声明统计

数据快照：2026-12-26（UTC），来源为 archive.ubuntu.com 的 noble、noble-updates、noble-security、noble-backports、noble-proposed 索引。

判定方法：按 Debian `Architecture` 字段语义对目标架构 `loong64`（kernel `linux`）求值。`any`、`linux-any`、`any-*` 视为可按架构构建；`all` 仅表示架构无关包；显式架构列表不含 `loong64` 的源码包计为需要修改架构声明。该统计只反映源码包的架构声明，不代表代码可编译或可运行。

| Suite | Component | 源码包 | 仅 all | 通配/any | 显式含 loong64* | 显式排除 loong64 | 按声明可构建 loong64 | 需改架构声明 |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| noble | main | 2390 | 1170 | 1133 | 6 | 85 | 2305 | 85 |
| noble | restricted | 23 | 0 | 0 | 0 | 23 | 0 | 23 |
| noble | universe | 34387 | 18258 | 15699 | 63 | 404 | 33983 | 404 |
| noble | multiverse | 506 | 266 | 166 | 2 | 73 | 433 | 73 |
| noble-updates | main | 1164 | 586 | 402 | 4 | 176 | 988 | 176 |
| noble-updates | restricted | 112 | 0 | 0 | 0 | 112 | 0 | 112 |
| noble-updates | universe | 863 | 161 | 631 | 14 | 65 | 798 | 65 |
| noble-updates | multiverse | 48 | 4 | 2 | 0 | 42 | 6 | 42 |
| noble-security | main | 508 | 63 | 281 | 3 | 164 | 344 | 164 |
| noble-security | restricted | 106 | 0 | 0 | 0 | 106 | 0 | 106 |
| noble-security | universe | 620 | 62 | 523 | 11 | 32 | 588 | 32 |
| noble-security | multiverse | 44 | 0 | 2 | 0 | 42 | 2 | 42 |
| noble-backports | main | 2 | 1 | 0 | 0 | 1 | 1 | 1 |
| noble-backports | restricted | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| noble-backports | universe | 21 | 11 | 10 | 0 | 0 | 21 | 0 |
| noble-backports | multiverse | 1 | 1 | 0 | 0 | 0 | 1 | 0 |
| noble-proposed | main | 68 | 14 | 25 | 0 | 29 | 39 | 29 |
| noble-proposed | restricted | 21 | 0 | 0 | 0 | 21 | 0 | 21 |
| noble-proposed | universe | 47 | 23 | 17 | 0 | 7 | 40 | 7 |
| noble-proposed | multiverse | 11 | 0 | 0 | 0 | 11 | 0 | 11 |

注：“显式含 loong64”按 Architecture 字段是否出现 loong64 词元计数；其中部分包同时含 any 通配符。

## 合并快照（每个源码包取最高版本）

- 唯一源码包：37752
- all_only: 19827
- wildcard_any: 17026
- explicit_loong64: 29
- explicit_excludes_loong64: 870
- eligible_other: 0

> 注意：`needs_arch_change` 只是 `Architecture` 字段层面的下限；`Architecture: any` 的包仍可能在 `Build-Depends` 中用 `[amd64 arm64 ...]` 排除 loong64，或在代码中包含架构相关假设。

