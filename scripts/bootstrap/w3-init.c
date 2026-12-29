/* Minimal static init for the W3 bootstrap initramfs.
 *
 * It mounts the pseudo filesystems, runs a few target-native checks, and powers
 * off the machine.  It is intentionally tiny and is not a replacement for
 * systemd or any real init system.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

static void mkdir_p(const char *path, mode_t mode)
{
    if (mkdir(path, mode) < 0 && errno != EEXIST)
        fprintf(stderr, "w3-init: mkdir %s: %s\n", path, strerror(errno));
}

static void mount_ignore(const char *source, const char *target,
                         const char *fstype, unsigned long flags,
                         const char *data)
{
    if (mount(source, target, fstype, flags, data) < 0)
        fprintf(stderr, "w3-init: mount %s (%s): %s\n",
                target, fstype, strerror(errno));
}

static void run(const char *command)
{
    int rc;
    printf("w3-init: $ %s\n", command);
    fflush(stdout);
    rc = system(command);
    printf("w3-init: rc=%d for: %s\n", rc, command);
    fflush(stdout);
}

int main(void)
{
    mkdir_p("/proc", 0555);
    mkdir_p("/sys", 0555);
    mkdir_p("/dev", 0755);
    mkdir_p("/dev/pts", 0755);
    mkdir_p("/tmp", 01777);

    mount_ignore("proc", "/proc", "proc", 0, NULL);
    mount_ignore("sysfs", "/sys", "sysfs", 0, NULL);
    mount_ignore("devtmpfs", "/dev", "devtmpfs", 0, NULL);
    mkdir_p("/dev/pts", 0755);
    mount_ignore("devpts", "/dev/pts", "devpts", 0, "gid=5,mode=620");

    printf("W3_INIT_START\n");
    printf("W3_INIT_UID=%d\n", (int)getuid());
    fflush(stdout);

    run("/bin/uname -a");
    run("cat /etc/os-release");
    run("/bin/sh -c 'echo W3_SHELL_OK; echo hello from W3 rootfs > /tmp/hello; cat /tmp/hello'");
    run("ls -l / /usr/bin/dash");
    if (access("/usr/bin/gcc-13", X_OK) == 0) {
        run("/usr/bin/gcc-13 --version | head -2");
        run("cd /tmp && printf '#include <stdio.h>\\nint main(void){puts(\"hello from W3 native gcc\");return 0;}\\n' > hello.c && gcc-13 hello.c -o hello && ./hello");
    } else {
        printf("w3-init: gcc-13 not present in this rootfs\n");
        fflush(stdout);
    }

    printf("W3_INIT_DONE\n");
    fflush(stdout);
    sync();
    /* QEMU's firmware-less direct boot has no ACPI poweroff.  Ask the kernel
     * to power off; it will report "System halted instead" and stay alive.
     * The test harness watches for W3_INIT_DONE and terminates QEMU. */
    reboot(RB_POWER_OFF);
    /* If the reboot syscall did not take effect, keep the VM alive for inspection. */
    for (;;)
        pause();
}
