/* QA fixture: libc-free loong64 program that exits with status 42. */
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
    syscall3(94, 42, 0, 0);
    for (;;) {}
}
