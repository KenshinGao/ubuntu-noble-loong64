/* Minimal B2 "live" init for the Noble Loong64 QEMU-testable ISO path.
 *
 * This replaces casper for the first M4b milestone: a tiny static PID 1 that
 * mounts pseudo filesystems, finds the live media (a raw squashfs device or an
 * ISO9660 image containing /live/rootfs.squashfs), loop-mounts the squashfs,
 * builds an overlayfs root with a tmpfs upper dir, moves /proc /sys /dev /run
 * into the new root, chroots and execs /sbin/m4-live-init (or /bin/sh).
 *
 * It is intentionally small and has no dependency on casper, systemd or an
 * initramfs-tools generated initrd.  The only initrd payload needed is this
 * static /init plus a few /dev nodes.
 */
#define _GNU_SOURCE
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/loop.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/sysmacros.h>
#include <sys/types.h>
#include <sys/utsname.h>
#include <unistd.h>

static char g_cmdline[4096];
static char g_media[256];
static char g_squashfs[512];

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
    char tmp[512];
    size_t len;
    if (strlen(path) >= sizeof(tmp))
        return;
    strcpy(tmp, path);
    len = strlen(tmp);
    while (len > 1 && tmp[len - 1] == '/')
        tmp[--len] = '\0';
    for (char *p = tmp + 1; *p; p++) {
        if (*p == '/') {
            *p = '\0';
            if (mkdir(tmp, mode) < 0 && errno != EEXIST)
                logmsg("m4-live-init: mkdir %s: %s", tmp, strerror(errno));
            *p = '/';
        }
    }
    if (mkdir(tmp, mode) < 0 && errno != EEXIST)
        logmsg("m4-live-init: mkdir %s: %s", tmp, strerror(errno));
}

static int mount_retry(const char *source, const char *target,
                       const char *fstype, unsigned long flags,
                       const char *data)
{
    for (int i = 0; i < 10; i++) {
        if (mount(source, target, fstype, flags, data) == 0)
            return 0;
        if (errno != EBUSY && errno != ENODEV && errno != ENOENT)
            break;
        sleep(1);
    }
    return -1;
}

static void mount_ignore(const char *source, const char *target,
                         const char *fstype, unsigned long flags,
                         const char *data)
{
    if (mount_retry(source, target, fstype, flags, data) < 0)
        logmsg("m4-live-init: mount %s (%s): %s",
               target, fstype, strerror(errno));
}

static void load_cmdline(void)
{
    int fd = open("/proc/cmdline", O_RDONLY | O_CLOEXEC);
    ssize_t n = -1;
    g_cmdline[0] = '\0';
    if (fd >= 0) {
        n = read(fd, g_cmdline, sizeof(g_cmdline) - 1);
        close(fd);
    }
    if (n < 0)
        g_cmdline[0] = '\0';
    else {
        g_cmdline[n] = '\0';
        char *nl = strchr(g_cmdline, '\n');
        if (nl)
            *nl = '\0';
    }
}

static int cmdline_get(const char *key, char *out, size_t outlen)
{
    const char *p = g_cmdline;
    size_t klen = strlen(key);
    while (*p) {
        const char *start;
        size_t len;
        while (*p && isspace((unsigned char)*p))
            p++;
        start = p;
        while (*p && !isspace((unsigned char)*p))
            p++;
        len = (size_t)(p - start);
        if (len > klen && strncmp(start, key, klen) == 0 &&
            start[klen] == '=') {
            size_t vlen = len - klen - 1;
            if (vlen >= outlen)
                vlen = outlen - 1;
            memcpy(out, start + klen + 1, vlen);
            out[vlen] = '\0';
            return 1;
        }
    }
    return 0;
}

/* Mount a regular file (e.g. /media/live/rootfs.squashfs on an ISO9660 image)
 * through a loop device.  CONFIG_BLK_DEV_LOOP=y in the project kernel. */
static int mount_file_loop(const char *file, const char *target,
                           const char *fstype)
{
    int ctlfd = open("/dev/loop-control", O_RDWR | O_CLOEXEC);
    int num = -1;
    char loopdev[64];

    if (ctlfd < 0 && errno == ENOENT) {
        if (mknod("/dev/loop-control", S_IFCHR | 0600, makedev(10, 237)) == 0 ||
            errno == EEXIST)
            ctlfd = open("/dev/loop-control", O_RDWR | O_CLOEXEC);
    }
    if (ctlfd >= 0) {
        num = ioctl(ctlfd, LOOP_CTL_GET_FREE);
        close(ctlfd);
    }
    if (num < 0) {
        for (int i = 0; i < 16; i++) {
            snprintf(loopdev, sizeof(loopdev), "/dev/loop%d", i);
            if (access(loopdev, F_OK) != 0) {
                num = i;
                break;
            }
        }
    }
    if (num < 0 || num > 63) {
        logmsg("m4-live-init: no free loop device: %s", strerror(errno));
        return -1;
    }
    snprintf(loopdev, sizeof(loopdev), "/dev/loop%d", num);
    if (access(loopdev, F_OK) != 0 &&
        mknod(loopdev, S_IFBLK | 0600, makedev(7, num)) < 0 && errno != EEXIST) {
        logmsg("m4-live-init: mknod %s: %s", loopdev, strerror(errno));
        return -1;
    }

    int lfd = open(loopdev, O_RDWR | O_CLOEXEC);
    if (lfd < 0) {
        logmsg("m4-live-init: open %s: %s", loopdev, strerror(errno));
        return -1;
    }
    int ffd = open(file, O_RDONLY | O_CLOEXEC);
    if (ffd < 0) {
        logmsg("m4-live-init: open %s: %s", file, strerror(errno));
        close(lfd);
        return -1;
    }
    if (ioctl(lfd, LOOP_SET_FD, ffd) < 0) {
        logmsg("m4-live-init: LOOP_SET_FD %s: %s", loopdev, strerror(errno));
        close(ffd);
        close(lfd);
        return -1;
    }
    {
        struct loop_info64 info;
        memset(&info, 0, sizeof(info));
        info.lo_flags = LO_FLAGS_READ_ONLY | LO_FLAGS_AUTOCLEAR;
        snprintf((char *)info.lo_file_name, LO_NAME_SIZE, "%s", file);
        if (ioctl(lfd, LOOP_SET_STATUS64, &info) < 0)
            logmsg("m4-live-init: LOOP_SET_STATUS64 %s: %s",
                   loopdev, strerror(errno));
    }
    close(ffd);
    if (mount_retry(loopdev, target, fstype, MS_RDONLY, NULL) < 0) {
        logmsg("m4-live-init: mount %s on %s: %s",
               loopdev, target, strerror(errno));
        ioctl(lfd, LOOP_CLR_FD, 0);
        close(lfd);
        return -1;
    }
    close(lfd);
    logmsg("m4-live-init: loop %s -> %s (%s)", loopdev, file, fstype);
    return 0;
}

static int try_media(const char *dev, const char *squashfs_path)
{
    struct stat st;

    if (stat(dev, &st) < 0 || !S_ISBLK(st.st_mode))
        return -1;

    /* Case 1: the device itself is a raw squashfs (e.g. squashfs partition). */
    if (mount_retry(dev, "/lower", "squashfs", MS_RDONLY, NULL) == 0) {
        snprintf(g_media, sizeof(g_media), "%s", dev);
        snprintf(g_squashfs, sizeof(g_squashfs), "%s", dev);
        logmsg("m4-live-init: direct squashfs on %s", dev);
        return 0;
    }

    /* Case 2: ISO9660 filesystem containing /live/rootfs.squashfs. */
    if (mount_retry(dev, "/media", "iso9660", MS_RDONLY, NULL) == 0) {
        char path[768];
        if (squashfs_path[0] == '/')
            snprintf(path, sizeof(path), "/media%s", squashfs_path);
        else
            snprintf(path, sizeof(path), "/media/%s", squashfs_path);
        if (access(path, R_OK) == 0 &&
            mount_file_loop(path, "/lower", "squashfs") == 0) {
            snprintf(g_media, sizeof(g_media), "%s", dev);
            snprintf(g_squashfs, sizeof(g_squashfs), "%s", path);
            logmsg("m4-live-init: ISO9660 %s, squashfs %s", dev, path);
            return 0;
        }
        if (access(path, R_OK) != 0)
            logmsg("m4-live-init: %s on %s: %s", path, dev, strerror(errno));
        umount("/media");
    }
    return -1;
}

static void move_mount_tree(const char *src, const char *dst)
{
    if (mount(src, dst, NULL, MS_MOVE, NULL) < 0)
        logmsg("m4-live-init: move %s -> %s: %s", src, dst, strerror(errno));
}

/* Load an uncompressed kernel module packed in the initramfs.  The packaged
 * kernel has SCSI core and virtio-blk built in but SCSI_VIRTIO=m; UEFI
 * CD-ROM boot in QEMU exposes the ISO through virtio-scsi, so the live
 * initramfs carries just virtio_scsi.ko.  (A real initramfs will use kmod /
 * initramfs-tools once those target packages are built.) */
static void load_module_file(const char *path)
{
    struct stat st;
    int fd;
    char *buf;
    ssize_t got;
    long rc;

    if (access(path, R_OK) != 0) {
        logmsg("m4-live-init: module %s not present", path);
        return;
    }
    fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0 || fstat(fd, &st) < 0 || st.st_size <= 0 || st.st_size > 16 * 1024 * 1024) {
        logmsg("m4-live-init: module %s stat/open: %s", path, strerror(errno));
        if (fd >= 0)
            close(fd);
        return;
    }
    buf = malloc((size_t)st.st_size);
    if (!buf) {
        close(fd);
        return;
    }
    got = read(fd, buf, (size_t)st.st_size);
    close(fd);
    if (got != st.st_size) {
        logmsg("m4-live-init: module %s short read", path);
        free(buf);
        return;
    }
    errno = 0;
    rc = syscall(SYS_init_module, buf, (unsigned long)st.st_size, "");
    if (rc < 0)
        logmsg("m4-live-init: init_module %s: %s", path, strerror(errno));
    else
        logmsg("M4_LIVE_MODULE_LOADED=%s", path);
    free(buf);
}

int main(void)
{
    char media_arg[256] = "auto";
    char squashfs_arg[512] = "/live/rootfs.squashfs";
    const char *candidates[] = {
        "/dev/sr0", "/dev/vda", "/dev/vda1", "/dev/vda2",
        "/dev/vdb", "/dev/vdb1", "/dev/vdb2", "/dev/vdc",
        "/dev/sda", "/dev/sda1", "/dev/sda2",
        "/dev/nvme0n1", "/dev/nvme0n1p1", "/dev/nvme0n1p2",
        NULL
    };
    int found = 0;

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
    mount_ignore("tmpfs", "/run", "tmpfs", 0, "mode=0755");

    /* Re-open the console so output remains visible after mount moves. */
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

    logmsg("M4_LIVE_INIT_START");
    {
        struct utsname u;
        if (uname(&u) == 0)
            logmsg("M4_LIVE_KERNEL=%s %s %s", u.release, u.version, u.machine);
    }
    load_cmdline();
    logmsg("M4_LIVE_CMDLINE=%s", g_cmdline);
    load_module_file("/modules/virtio_scsi.ko");
    if (cmdline_get("m4.live.media", media_arg, sizeof(media_arg)))
        logmsg("M4_LIVE_MEDIA_ARG=%s", media_arg);
    if (cmdline_get("m4.live.squashfs", squashfs_arg, sizeof(squashfs_arg)))
        logmsg("M4_LIVE_SQUASHFS_ARG=%s", squashfs_arg);

    mkdir_p("/lower", 0755);
    mkdir_p("/media", 0755);
    mkdir_p("/cow", 0755);
    mkdir_p("/newroot", 0755);

    if (strcmp(media_arg, "auto") != 0) {
        if (try_media(media_arg, squashfs_arg) == 0)
            found = 1;
    } else {
        for (int i = 0; candidates[i] != NULL; i++) {
            if (try_media(candidates[i], squashfs_arg) == 0) {
                found = 1;
                break;
            }
        }
    }
    if (!found) {
        logmsg("M4_LIVE_INIT_FAILED reason=no-live-media media=%s", media_arg);
        for (;;)
            pause();
    }
    logmsg("M4_LIVE_MEDIA=%s", g_media);
    logmsg("M4_LIVE_SQUASHFS=%s", g_squashfs);
    setenv("M4_LIVE_MEDIA", g_media, 1);
    setenv("M4_LIVE_SQUASHFS", g_squashfs, 1);

    /* Writable overlay: read-only squashfs lower + tmpfs upper. */
    if (mount("tmpfs", "/cow", "tmpfs", 0, "mode=0755,size=50%") < 0)
        logmsg("m4-live-init: mount tmpfs /cow: %s", strerror(errno));
    mkdir_p("/cow/upper", 0755);
    mkdir_p("/cow/work", 0755);
    if (mount("overlay", "/newroot", "overlay", 0,
              "lowerdir=/lower,upperdir=/cow/upper,workdir=/cow/work") < 0) {
        logmsg("m4-live-init: overlay mount failed (%s), using read-only squashfs",
               strerror(errno));
        if (mount("/lower", "/newroot", NULL, MS_BIND | MS_REC, NULL) < 0) {
            logmsg("m4-live-init: bind lower failed: %s", strerror(errno));
            logmsg("M4_LIVE_INIT_FAILED reason=root-mount");
            for (;;)
                pause();
        }
        logmsg("M4_LIVE_OVERLAY=no");
    } else {
        logmsg("M4_LIVE_OVERLAY=yes");
    }

    mkdir_p("/newroot/proc", 0555);
    mkdir_p("/newroot/sys", 0555);
    mkdir_p("/newroot/dev", 0755);
    mkdir_p("/newroot/run", 0755);
    mkdir_p("/newroot/run/live", 0755);
    mkdir_p("/newroot/tmp", 01777);
    mkdir_p("/newroot/mnt", 0755);
    move_mount_tree("/proc", "/newroot/proc");
    move_mount_tree("/sys", "/newroot/sys");
    move_mount_tree("/dev", "/newroot/dev");
    move_mount_tree("/run", "/newroot/run");

    setenv("PATH", "/usr/sbin:/usr/bin:/sbin:/bin", 1);
    setenv("HOME", "/root", 1);
    setenv("TERM", "linux", 1);
    setenv("M4_LIVE", "1", 1);
    logmsg("M4_LIVE_ROOT_READY");
    if (chdir("/newroot") < 0 || chroot("/newroot") < 0 || chdir("/") < 0) {
        logmsg("M4_LIVE_INIT_FAILED reason=chroot: %s", strerror(errno));
        for (;;)
            pause();
    }
    if (access("/sbin/m4-live-init", X_OK) == 0) {
        execl("/sbin/m4-live-init", "/sbin/m4-live-init", (char *)NULL);
        logmsg("m4-live-init: exec /sbin/m4-live-init: %s", strerror(errno));
    }
    execl("/bin/sh", "sh", (char *)NULL);
    logmsg("M4_LIVE_INIT_FAILED reason=no-init: %s", strerror(errno));
    for (;;)
        pause();
}
