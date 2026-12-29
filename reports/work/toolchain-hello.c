#include <stdio.h>
#include <sys/utsname.h>

int main(void) {
    struct utsname u;
    if (uname(&u) == 0)
        printf("hello from LoongArch64: %s %s %s\n", u.sysname, u.release, u.machine);
    else
        printf("hello from LoongArch64 (uname failed)\n");
    return 0;
}
