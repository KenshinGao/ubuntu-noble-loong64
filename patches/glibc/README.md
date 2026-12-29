# glibc 2.39（Ubuntu Noble）loong64 打包补丁

## 补丁

- `0001-debian-add-loong64-to-libc6-archs.patch`
  - 来源：本项目 M1 准备期（toolchain-eng T1）对 Ubuntu Noble `glibc 2.39-0ubuntu8.14`
    的 `debian/rules.d/control.mk` 审计。
  - 作用：将 `loong64` 加入 `libc6_archs`，使重新生成的 `debian/control` 中
    `libc6`、`libc6-dev` 等二进制包声明 `Architecture: ... loong64`。
  - 适用版本：Ubuntu Noble `glibc 2.39-0ubuntu8.14`（及同系列 2.39-0ubuntu8.x，需逐版本确认）。
  - 状态：**打包补丁草案**；已在临时副本上验证可干净应用，并验证
    `DEB_HOST_ARCH=loong64 DEB_GCC_VERSION=-13 debian/rules debian/control`
    后 4 处 `Architecture` 行包含 `loong64`；**完整 glibc 构建尚未验证**。
  - 上游状态：不是上游源码补丁，是 Ubuntu 打包元数据修改；后续需确认是否向 Ubuntu
    提交或仅项目内维护。

## 使用方式

```bash
# 在 dpkg-source -x 解出的 glibc 源码树中
patch -p1 < patches/glibc/0001-debian-add-loong64-to-libc6-archs.patch
DEB_HOST_ARCH=loong64 DEB_GCC_VERSION=-13 debian/rules debian/control
grep -n '^Architecture:.*loong64' debian/control
```

## 限制

- 该补丁只解决 `Architecture` 字段/打包控制文件；不解决 glibc 源码中可能的
  loong64 构建/测试问题。
- 应用后需要重新生成 `debian/control`，不能直接编辑 `debian/control`。
- 构建仍需处理 `gcc-14-base`、`binutils-for-host`、`linux-libc-dev` 等自举依赖；
  见 `docs/work/toolchain.md`。
