/* Tiny static power/reboot helper for the M4 B2 live/target QEMU tests.
 * Usage: m4-powerctl poweroff|reboot|halt
 */
#define _GNU_SOURCE
#include <stdio.h>
#include <string.h>
#include <sys/reboot.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    int cmd;

    if (argc < 2) {
        fprintf(stderr, "usage: %s poweroff|reboot|halt\n", argv[0]);
        return 2;
    }
    if (strcmp(argv[1], "poweroff") == 0)
        cmd = RB_POWER_OFF;
    else if (strcmp(argv[1], "reboot") == 0)
        cmd = RB_AUTOBOOT;
    else if (strcmp(argv[1], "halt") == 0)
        cmd = RB_HALT_SYSTEM;
    else {
        fprintf(stderr, "unknown command: %s\n", argv[1]);
        return 2;
    }
    sync();
    if (reboot(cmd) < 0)
        perror("reboot");
    return 1;
}
