/*
 * M1-baremetal init: boot the cross-built kernel + W3 rootfs on the Loongson
 * physical machine, run native checks, persist the result to a result device,
 * and reboot back to the host OS.
 *
 * The result device is parsed from the kernel command line:
 *   m1.result_dev=/dev/sda2
 * The default is /dev/sda2 (the openEuler /boot partition).  The file written
 * is /mnt/m1-baremetal-result.txt.  This program is intentionally not an
 * installer and does not modify any boot configuration.
 */
#define _GNU_SOURCE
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
#include <sys/wait.h>
#include <unistd.h>

static int result_fd = -1;

static void write_both(const char *s)
{
    size_t n = strlen(s);
    ssize_t r;

    r = write(STDOUT_FILENO, s, n);
    (void)r;
    if (result_fd >= 0) {
        r = write(result_fd, s, n);
        (void)r;
    }
}

static void note(const char *fmt, ...)
{
    char buf[2048];
    va_list ap;
    int n;

    va_start(ap, fmt);
    n = vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    if (n < 0)
        return;
    if ((size_t)n >= sizeof(buf))
        n = (int)sizeof(buf) - 1;
    buf[n] = '\0';
    write_both(buf);
}

static void mkdir_p(const char *path, mode_t mode)
{
    if (mkdir(path, mode) < 0 && errno != EEXIST)
        note("M1_BAREMETAL_MKDIR_FAILED path=%s errno=%d (%s)\n",
             path, errno, strerror(errno));
}

static void mount_ignore(const char *source, const char *target,
                         const char *fstype, unsigned long flags,
                         const char *data)
{
    if (mount(source, target, fstype, flags, data) < 0)
        note("M1_BAREMETAL_MOUNT_WARN target=%s fstype=%s errno=%d (%s)\n",
             target, fstype, errno, strerror(errno));
}

/* Capture stdout/stderr of a shell command into both the console and result. */
static int run_capture(const char *command)
{
    FILE *p;
    char line[1024];
    int status, rc = -1;

    note("M1_BAREMETAL_CMD: %s\n", command);
    p = popen(command, "r");
    if (!p) {
        note("M1_BAREMETAL_CMD_OPEN_FAILED errno=%d (%s)\n",
             errno, strerror(errno));
        return 127;
    }
    while (fgets(line, sizeof(line), p)) {
        write_both(line);
        if (line[0] != '\0' && line[strlen(line) - 1] != '\n')
            write_both("\n");
    }
    status = pclose(p);
    if (WIFEXITED(status))
        rc = WEXITSTATUS(status);
    else if (WIFSIGNALED(status))
        rc = 128 + WTERMSIG(status);
    note("M1_BAREMETAL_CMD_RC=%d\n", rc);
    return rc;
}

static void choose_result_dev(char *out, size_t outsz)
{
    char cmdline[4096];
    int fd;
    ssize_t n;
    char *p;

    strncpy(out, "/dev/sda2", outsz - 1);
    out[outsz - 1] = '\0';
    fd = open("/proc/cmdline", O_RDONLY);
    if (fd < 0)
        return;
    n = read(fd, cmdline, sizeof(cmdline) - 1);
    close(fd);
    if (n <= 0)
        return;
    cmdline[n] = '\0';
    p = strstr(cmdline, "m1.result_dev=");
    if (p) {
        char tmp[128];
        p += strlen("m1.result_dev=");
        if (sscanf(p, "%127s", tmp) == 1 && tmp[0] == '/') {
            strncpy(out, tmp, outsz - 1);
            out[outsz - 1] = '\0';
        }
    }
}

static void write_hello_source(void)
{
    static const char src[] =
        "#include <stdio.h>\n"
        "int main(void) { puts(\"hello from M1 baremetal native gcc\"); return 0; }\n";
    FILE *f = fopen("/tmp/hello.c", "w");
    if (!f) {
        note("M1_BAREMETAL_HELLO_SOURCE_FAILED errno=%d (%s)\n",
             errno, strerror(errno));
        return;
    }
    fputs(src, f);
    fclose(f);
}

int main(void)
{
    char result_dev[128];
    struct utsname u;
    int rc;

    setenv("PATH",
           "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
           1);
    setenv("HOME", "/root", 1);
    setenv("TERM", "linux", 1);

    mkdir_p("/proc", 0555);
    mkdir_p("/sys", 0555);
    mkdir_p("/dev", 0755);
    mkdir_p("/dev/pts", 0755);
    mkdir_p("/tmp", 01777);
    mkdir_p("/mnt", 0755);
    chmod("/tmp", 01777);

    mount_ignore("proc", "/proc", "proc", 0, NULL);
    mount_ignore("sysfs", "/sys", "sysfs", 0, NULL);
    mount_ignore("devtmpfs", "/dev", "devtmpfs", 0, NULL);
    mount_ignore("devpts", "/dev/pts", "devpts", 0, "gid=5,mode=620");

    choose_result_dev(result_dev, sizeof(result_dev));
    note("M1_BAREMETAL_START\n");
    note("M1_BAREMETAL_RESULT_DEV=%s\n", result_dev);
    note("M1_BAREMETAL_UID=%d\n", (int)getuid());

    if (mount(result_dev, "/mnt", "ext4", 0, "") < 0) {
        note("M1_BAREMETAL_RESULT_MOUNT_FAILED errno=%d (%s)\n",
             errno, strerror(errno));
    } else {
        result_fd = open("/mnt/m1-baremetal-result.txt",
                         O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (result_fd < 0)
            note("M1_BAREMETAL_RESULT_OPEN_FAILED errno=%d (%s)\n",
                 errno, strerror(errno));
        else
            note("M1_BAREMETAL_RESULT_FILE=/mnt/m1-baremetal-result.txt\n");
    }

    note("M1_BAREMETAL_KERNEL_UNAME=%s %s %s\n",
         (uname(&u) == 0 ? u.sysname : "?"),
         (uname(&u) == 0 ? u.release : "?"),
         (uname(&u) == 0 ? u.machine : "?"));

    run_capture("cat /proc/cmdline");
    run_capture("uname -a");
    run_capture("cat /etc/os-release");
    run_capture("uname -m");
    run_capture("head -20 /proc/cpuinfo");
    run_capture("head -3 /proc/meminfo");
    run_capture("ls -l / /usr/bin/gcc-13 /bin/sh");
    run_capture("/bin/sh -c 'echo M1_BAREMETAL_SHELL_OK; echo hello from M1 baremetal > /tmp/hello; cat /tmp/hello'");

    rc = run_capture("/usr/bin/gcc-13 --version | head -2");
    if (rc == 0)
        note("M1_BAREMETAL_GCC_VERSION_OK\n");

    write_hello_source();
    rc = run_capture("cd /tmp && gcc-13 -O2 hello.c -o hello && ./hello");
    if (rc == 0)
        note("M1_BAREMETAL_GCC_OK\n");
    else
        note("M1_BAREMETAL_GCC_FAIL rc=%d\n", rc);

    run_capture("ls -l /tmp/hello /tmp/hello.c");
    note("M1_BAREMETAL_DONE\n");
    sync();
    if (result_fd >= 0) {
        fsync(result_fd);
        close(result_fd);
        result_fd = -1;
    }
    sync();
    note("M1_BAREMETAL_REBOOT=RB_AUTOBOOT\n");
    sync();
    if (reboot(RB_AUTOBOOT) < 0)
        note("M1_BAREMETAL_REBOOT_FAILED errno=%d (%s)\n",
             errno, strerror(errno));
    for (;;)
        pause();
}
