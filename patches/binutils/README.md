# binutils M1 bootstrap 补丁

## 0001-bootstrap-disable-jansson.patch

- 目的：M1 交叉 bootstrap 首轮不构建 loong64 目标 `libjansson-dev`，因此暂时关闭
  binutils 打包中的 `--enable-jansson`。
- 影响：`ld` 不链接 libjansson；属于 M1 临时裁剪，M2/M3 需在 loong64 目标
  `libjansson` 可用后恢复 `--enable-jansson` 并重建。
- 适用：Ubuntu Noble `binutils 2.42-4ubuntu2.12`。
- 验证：首轮交叉构建在启用 jansson 时失败于 `configure: error: Cannot find jansson
  library`（host pkg-config 找到 amd64 libjansson，但 loong64 链接失败）；关闭后
  重新构建。详见 `docs/work/toolchain.md`。

## 0002-bootstrap-use-bundled-zlib-disable-zstd.patch

- 目的：M1 交叉 bootstrap 首轮没有 loong64 目标 `zlib1g-dev`/`libzstd-dev`，
  暂时使用 binutils 自带 zlib 并关闭 zstd 压缩调试段支持。
- 影响：binutils 的 zlib/zstd 系统库集成被裁剪；M2/M3 需在目标 zlib/zstd 可用后
  恢复 `--with-system-zlib` 并重新启用 zstd，再重建。
- 适用：Ubuntu Noble `binutils 2.42-4ubuntu2.12`。
- 验证：首轮关闭 jansson 后，构建失败于 `cannot find -lz`（host 有 amd64 zlib，
  但 loong64 链接失败）；应用本补丁后重试。
