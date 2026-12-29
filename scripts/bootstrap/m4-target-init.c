/* Minimal static init for the *installed target* disk in the M4 B2 QEMU
 * milestone.  It is not systemd: it proves that the target ext4 root can be
 * booted from the installed disk, prints evidence on the serial console and
 * records a result file on the target filesystem, then powers off.
 *
 * GRUB's installed entry uses: root=<...> rw console=ttyS0
 *   init=/sbin/m4-target-init m4.target.poweroff=1
 */
#define _GNU_SOURCE
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/utsname.h>
#include <unistd.h>

static char g_cmdline[4096];

static void logmsg(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    vfprintf(stdout, fmt, ap);
    va_end(ap);
    fputc('\n', stdout);
    fflush(stdout);
}

static void mkdir_p(const char *path, mode_t mode)
{
    if (mkdir(path, mode) < 0 && errno != EEXIST)
        logmsg("m4-target-init: mkdir %s: %s", path, strerror(errno));
}

static void mount_ignore(const char *source, const char *target,
                         const char *fstype, unsigned long flags,
                         const char *data)
{
    if (mount(source, target, fstype, flags, data) < 0)
        logmsg("m4-target-init: mount %s: %s", target, strerror(errno));
}

static void load_cmdline(void)
{
    int fd = open("/proc/cmdline", O_RDONLY);
    ssize_t n = -1;
    g_cmdline[0] = '\0';
    if (fd >= 0) {
        n = read(fd, g_cmdline, sizeof(g_cmdline) - 1);
        close(fd);
    }
    if (n <= 0)
        g_cmdline[0] = '\0';
    else
        g_cmdline[n] = '\0';
}

static int cmdline_flag(const char *key)
{
    size_t klen = strlen(key);
    const char *p = g_cmdline;
    while (*p) {
        const char *start;
        size_t len;
        while (*p && isspace((unsigned char)*p))
            p++;
        start = p;
        while (*p && !isspace((unsigned char)*p))
            p++;
        len = (size_t)(p - start);
        if (len == klen && strncmp(start, key, klen) == 0)
            return 1;
        if (len > klen && strncmp(start, key, klen) == 0 && start[klen] == '=') {
            if (len - klen - 1 == 1 && start[klen + 1] == '1')
                return 1;
        }
    }
    return 0;
}

static void dump_file(const char *path)
{
    char buf[1024];
    int fd = open(path, O_RDONLY);
    ssize_t n;
    if (fd < 0) {
        logmsg("m4-target-init: %s: %s", path, strerror(errno));
        return;
    }
    n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n < 0)
        return;
    buf[n] = '\0';
    while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\r'))
        buf[--n] = '\0';
    logmsg("m4-target-init: %s: %s", path, buf);
}

static void write_result(void)
{
    char buf[2048];
    struct utsname u;
    int fd;
    int len = 0;

    if (uname(&u) < 0)
        snprintf(buf, sizeof(buf), "M4_TARGET_BOOT_OK\n");
    else
        len = snprintf(buf, sizeof(buf),
                       "M4_TARGET_BOOT_OK\n"
                       "kernel=%s %s %s\n"
                       "cmdline=%s\n",
                       u.release, u.version, u.machine, g_cmdline);
    (void)len;
    fd = open("/m4-target-result.txt", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) {
        size_t l = strlen(buf);
        if (write(fd, buf, l) != (ssize_t)l)
            logmsg("m4-target-init: short write: %s", strerror(errno));
        fsync(fd);
        close(fd);
        logmsg("m4-target-init: wrote /m4-target-result.txt");
    } else {
        logmsg("m4-target-init: write /m4-target-result.txt: %s",
               strerror(errno));
    }
}

int main(void)
{
    mkdir_p("/proc", 0555);
    mkdir_p("/sys", 0555);
    mkdir_p("/dev", 0755);
    mkdir_p("/run", 0755);
    mkdir_p("/tmp", 01777);
    mount_ignore("proc", "/proc", "proc", 0, NULL);
    mount_ignore("sysfs", "/sys", "sysfs", 0, NULL);
    mount_ignore("devtmpfs", "/dev", "devtmpfs", 0, "mode=0755");
    mkdir_p("/dev/pts", 0755);
    mount_ignore("devpts", "/dev/pts", "devpts", 0, "gid=5,mode=620");

    {
        int cfd = open("/dev/console", O_RDWR | O_NOCTTY);
        if (cfd >= 0) {
            dup2(cfd, 0);
            dup2(cfd, 1);
            dup2(cfd, 2);
            if (cfd > 2)
                close(cfd);
        }
    }
    setvbuf(stdout, NULL, _IONBF, 0);

    load_cmdline();
    logmsg("M4_TARGET_INIT_START");
    logmsg("M4_TARGET_CMDLINE=%s", g_cmdline);
    dump_file("/etc/os-release");
    dump_file("/etc/hostname");
    dump_file("/etc/m4-installed-by");

    {
        struct utsname u;
        if (uname(&u) == 0)
            logmsg("M4_TARGET_KERNEL=%s %s %s", u.release, u.version, u.machine);
    }
    logmsg("M4_TARGET_BOOT_OK");
    write_result();

    /* Exercise the dpkg-installed userland (dash, coreutils, ls, grep). */
    {
        int rc = system("echo M4_TARGET_SHELL_START; "
                        "/bin/sh -c 'echo M4_TARGET_SH_OK'; "
                        "/bin/ls -l /bin/sh /etc/os-release /etc/m4-installed-by /boot 2>&1; "
                        "/usr/bin/dpkg --version 2>&1 | head -1; "
                        "/usr/bin/dpkg --audit 2>&1; "
                        "echo M4_TARGET_SHELL_DONE");
        logmsg("M4_TARGET_SHELL_RC=%d", rc);
    }
    logmsg("M4_TARGET_INIT_DONE");
    sync();
    if (cmdline_flag("m4.target.poweroff")) {
        reboot(RB_POWER_OFF);
        logmsg("M4_TARGET_POWEROFF_REQUESTED");
    }
    for (;;)
        pause();
}
