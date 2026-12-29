# Loong64 测试夹具

> 状态：`hello-static.loong64` 与 `exit42-static.loong64` 已在 x86_64 宿主上通过
> `qemu-loongarch64-static 8.2.2` 运行验证；**未在真机验证**。

这些夹具用于在没有交叉工具链、没有 rootfs 的情况下验证 QEMU user-mode 本身。
它们是无 libc、直接使用 LoongArch 系统调用的极小静态 ELF：

- `hello-static.loong64`：向 stdout 写 `hello loong64\n`，`exit_group(0)`。
- `exit42-static.loong64`：`exit_group(42)`，用于验证退码传播。

源码：

- `hello-nostdlib.c`：`write` 系统调用号 64，`exit_group` 为 94（LoongArch asm-generic）。
- `exit42-nostdlib.c`：同上，退出码 42。
- `hello.c`：带 libc 的 hello，供 `qemu-smoke.sh` 编译静态/动态版本并验证
  argc/argv/env。需要 `libc6-dev-loong64-cross` 等目标开发包。

重建：

```bash
CROSS_GCC=loongarch64-linux-gnu-gcc-13 sh build-fixtures.sh
```

脚本使用 `-nostdlib -static -fno-pic -no-pie -fno-stack-protector -Os`，不依赖目标 libc
开发文件。重建后请更新校验和，并重新运行 `scripts/test/qemu-smoke.sh`。

当前校验和（2026-12-26，使用 Ubuntu Noble `gcc-13-loongarch64-linux-gnu`
13.3.0-6ubuntu2~24.04cross1 重建）：

```text
8a8a96e38c04ce526a805c3cec96efae15ed6eace9d6053051c69e691177b74d  hello-static.loong64
ece347dfcbf9112bb14d7b4493cc01d727a4c7c9f70e15ec3ff3fc7c2b6521c7  exit42-static.loong64
```

注意：

- 不同工具链/链接器版本可能产生不同字节；校验和不同不一定代表功能错误，但需要重新
  验证并更新本文件。
- 夹具只验证用户态 QEMU 执行，不代表内核/固件/硬件兼容性。
- 夹具体积很小（约 1.2–1.4 KB），可以提交；不要提交重新编译出的 libc hello 等大产物。
