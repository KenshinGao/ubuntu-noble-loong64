/* QA fixture: libc hello used for static/dynamic QEMU smoke tests. */
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv)
{
    int i;
    const char *marker = getenv("QA_MARKER");

    printf("hello loong64\n");
    printf("argc=%d\n", argc);
    for (i = 1; i < argc; i++)
        printf("argv[%d]=%s\n", i, argv[i]);
    if (marker)
        printf("env QA_MARKER=%s\n", marker);
    return 0;
}
