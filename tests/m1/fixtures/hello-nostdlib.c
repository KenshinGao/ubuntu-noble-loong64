/* Minimal loong64 static hello: no libc, direct syscalls. */
typedef unsigned long ulong;

static long syscall3(long n, long a, long b, long c)
{
    register long a0 __asm__("$a0") = a;
    register long a1 __asm__("$a1") = b;
    register long a2 __asm__("$a2") = c;
    register long a7 __asm__("$a7") = n;
    __asm__ volatile("syscall 0"
                     : "+r"(a0)
                     : "r"(a1), "r"(a2), "r"(a7)
                     : "memory");
    return a0;
}

void _start(void)
{
    static const char msg[] = "hello loong64\n";
    syscall3(64, 1, (long)msg, sizeof(msg) - 1);
    syscall3(94, 0, 0, 0);
    for (;;) {}
}
