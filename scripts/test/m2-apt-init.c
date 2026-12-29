/* Minimal static init for the M2 apt/gpgv installed-rootfs initramfs.
 *
 * Mounts the pseudo filesystems, runs the verification script, and stops.
 * It is not a systemd replacement.  Firmware-less QEMU direct boot has no
 * ACPI poweroff; the host harness watches for the completion marker.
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
#include <sys/wait.h>
#include <unistd.h>

static void mkdir_p(const char *path, mode_t mode)
{
    if (mkdir(path, mode) < 0 && errno != EEXIST)
        fprintf(stderr, "m2-apt-init: mkdir %s: %s\n", path, strerror(errno));
}

static void mount_ignore(const char *source, const char *target,
                         const char *fstype, unsigned long flags,
                         const char *data)
{
    if (mount(source, target, fstype, flags, data) < 0)
        fprintf(stderr, "m2-apt-init: mount %s (%s): %s\n",
                target, fstype, strerror(errno));
}

static void run(const char *command)
{
    int status;

    printf("m2-apt-init: $ %s\n", command);
    fflush(stdout);
    status = system(command);
    printf("m2-apt-init: system() status=%d\n", status);
    if (status < 0) {
        printf("M2_APT_VM_INIT_TEST_EXIT=unknown\n");
    } else if (WIFEXITED(status)) {
        printf("M2_APT_VM_INIT_TEST_EXIT=%d\n", WEXITSTATUS(status));
    } else {
        printf("M2_APT_VM_INIT_SIGNAL=%d\n",
               WIFSIGNALED(status) ? WTERMSIG(status) : -1);
    }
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

    printf("M2_APT_VM_INIT_START\n");
    fflush(stdout);

    run("/bin/sh /m2-apt-verify.sh");

    printf("M2_APT_VM_INIT_DONE\n");
    fflush(stdout);
    sync();
    reboot(RB_POWER_OFF);
    for (;;)
        pause();
}
