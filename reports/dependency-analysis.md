# 核心包依赖分析

图与数据使用 2026-12-26 的 Ubuntu Noble 最新源码版本；构建依赖按目标架构 `loong64` 求值，并启用 build profile `stage1 nocheck nodoc` 以近似 bootstrap 场景。

## 核心包之间的直接构建依赖

- 核心源码包：50
- 核心包之间直接构建依赖边：171
- 依赖边明细见 `reports/core-build-deps.csv`，图见 `reports/core-build-deps.dot` / `.mmd`。

## 原始 Build-Depends 递归闭包（仅作规模参考）

- 闭包源码包数：3,267（占快照 37,752 个源码包的 8.7%）
- 未解析的依赖组：3（不同依赖组 3）
  - 1× `python3-distutils`
  - 1× `node-jupyterlab`
  - 1× `node-jupyterlab-rendermime-interfaces`
- 强连通分量（含环）数量：5
- 最大环规模：3087 个源码包

> 这个闭包包含大量测试、文档、可选特性和构建工具依赖，且存在巨大环，不能当作构建顺序使用。它只说明：如果机械地满足所有 Build-Depends，启动构建会立刻陷入 debhelper/po4a/python3 等宿主工具循环。实际 bootstrap 必须依赖阶段 A 宿主工具、build profiles（如 stage1）和裁剪的 Build-Depends。

## 核心包中 Architecture 字段排除 loong64 的项

- `linux`: `Architecture: all amd64 armhf arm64 ppc64el s390x i386 riscv64`
- `shim`: `Architecture: amd64 arm64`

