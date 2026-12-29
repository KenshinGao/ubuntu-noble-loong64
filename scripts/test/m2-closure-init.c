/* Minimal static init for the M2 chrony staging initramfs.
 *
 * Mounts pseudo filesystems, runs the target-native chronyd/chronyc version
 * checks, starts an isolated local chronyd (no clock control, no network
 * required), queries `chronyc tracking` over the Unix command socket, stops
 * it, and halts the test VM.  No systemd, no maintainer scripts and no
 * installed dpkg database are involved.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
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
        fprintf(stderr, "m2-chrony-init: mkdir %s: %s\n", path, strerror(errno));
}

static void mount_ignore(const char *source, const char *target,
                         const char *fstype, unsigned long flags,
                         const char *data)
{
    if (mount(source, target, fstype, flags, data) < 0)
        fprintf(stderr, "m2-chrony-init: mount %s (%s): %s\n",
                target, fstype, strerror(errno));
}

static int write_file(const char *path, const char *data, mode_t mode)
{
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, mode);
    ssize_t len = (ssize_t)strlen(data);
    if (fd < 0) {
        fprintf(stderr, "m2-chrony-init: open %s: %s\n", path, strerror(errno));
        return -1;
    }
    if (write(fd, data, (size_t)len) != len) {
        fprintf(stderr, "m2-chrony-init: write %s: %s\n", path, strerror(errno));
        close(fd);
        return -1;
    }
    close(fd);
    return 0;
}

static int wait_for_path(const char *path, int max_ms)
{
    int waited = 0;
    while (waited < max_ms) {
        if (access(path, F_OK) == 0)
            return 0;
        usleep(100000);
        waited += 100;
    }
    return -1;
}

static int run(const char *command)
{
    int rc;
    printf("m2-chrony-init: $ %s\n", command);
    fflush(stdout);
    rc = system(command);
    if (rc < 0) {
        printf("m2-chrony-init: system() failed for: %s\n", command);
        fflush(stdout);
        return 127;
    }
    if (WIFEXITED(rc))
        rc = WEXITSTATUS(rc);
    else
        rc = 128 + (WIFSIGNALED(rc) ? WTERMSIG(rc) : 0);
    printf("m2-chrony-init: rc=%d for: %s\n", rc, command);
    fflush(stdout);
    return rc;
}

int main(void)
{
    static const char test_conf[] =
        "confdir /tmp/chrony-conf.d\n"
        "sourcedir /tmp/chrony-sources.d\n"
        "pidfile /run/chrony/chronyd.pid\n"
        "driftfile /tmp/chrony.drift\n"
        "keyfile /tmp/chrony.keys\n"
        "logdir /tmp/chrony-log\n"
        "bindcmdaddress /run/chrony/chronyd.sock\n"
        "cmdport 0\n"
        "local stratum 10\n"
        "user root\n";
    int rc;
    int have_socket;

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

    mkdir_p("/run", 0755);
    mkdir_p("/run/chrony", 0755);
    chmod("/run/chrony", 0770);
    mkdir_p("/var/lib/chrony", 0750);
    mkdir_p("/var/log/chrony", 0750);
    mkdir_p("/tmp/chrony-conf.d", 0755);
    mkdir_p("/tmp/chrony-sources.d", 0755);
    mkdir_p("/tmp/chrony-log", 0750);
    write_file("/tmp/chrony.keys", "", 0600);
    write_file("/tmp/chrony-test.conf", test_conf, 0644);

    printf("M2_CHRONY_INIT_START\n");
    printf("M2_CHRONY_INIT_UID=%d\n", (int)getuid());
    fflush(stdout);

    /* Version checks: target binaries with the target rootfs libraries. */
    rc = run("/usr/sbin/chronyd -v");
    printf(rc == 0 ? "M2_CHRONYD_VERSION_OK\n" : "M2_CHRONYD_VERSION_FAIL\n");
    fflush(stdout);
    rc = run("/usr/bin/chronyc -v");
    printf(rc == 0 ? "M2_CHRONYC_VERSION_OK\n" : "M2_CHRONYC_VERSION_FAIL\n");
    fflush(stdout);

    /* Start an isolated local chronyd: -x disables clock control, -n keeps it
     * in the foreground, -d logs to stderr (our log file) for diagnostics;
     * no NTP source is configured. */
    rc = run("/usr/sbin/chronyd -d -x -n -f /tmp/chrony-test.conf > /tmp/chronyd.log 2>&1 &");
    if (rc != 0) {
        printf("M2_CHRONYD_START_FAIL\n");
        fflush(stdout);
    } else {
        have_socket = wait_for_path("/run/chrony/chronyd.sock", 20000);
        run("cat /tmp/chronyd.log");
        if (access("/run/chrony/chronyd.pid", F_OK) == 0)
            run("/bin/sh -c 'kill -0 $(cat /run/chrony/chronyd.pid) && echo M2_CHRONYD_ALIVE_OK'");
        if (have_socket == 0) {
            printf("M2_CHRONYD_START_OK\n");
            fflush(stdout);
            rc = run("/usr/bin/chronyc -h /run/chrony/chronyd.sock tracking");
            printf(rc == 0 ? "M2_CHRONYC_TRACKING_OK\n" : "M2_CHRONYC_TRACKING_FAIL\n");
            fflush(stdout);
            rc = run("/usr/bin/chronyc -h /run/chrony/chronyd.sock sources");
            printf(rc == 0 ? "M2_CHRONYC_SOURCES_OK\n" : "M2_CHRONYC_SOURCES_FAIL\n");
            fflush(stdout);
            rc = run("/usr/bin/chronyc -h /run/chrony/chronyd.sock tracking -n");
            printf(rc == 0 ? "M2_CHRONYC_TRACKING_NO_DNS_OK\n" : "M2_CHRONYC_TRACKING_NO_DNS_FAIL\n");
            fflush(stdout);
        } else {
            printf("M2_CHRONYD_START_FAIL\n");
            printf("m2-chrony-init: chronyd command socket did not appear\n");
            fflush(stdout);
        }
    }
    run("/bin/sh -c 'kill $(cat /run/chrony/chronyd.pid) 2>/dev/null; sleep 1'");
    run("cat /tmp/chronyd.log");

    /* iproute2 runtime check: helper package built in this work; needs the
     * libmnl0/libdb5.3t64 runtime libraries extracted into the same rootfs. */
    rc = run("/bin/ip -V");
    printf(rc == 0 ? "M2_IPROUTE2_VERSION_OK\n" : "M2_IPROUTE2_VERSION_FAIL\n");
    fflush(stdout);

    /* T41 closure helper checks: perl-base + adduser modules, passwd tools,
     * debconf, sensible-utils, sysvinit-utils lsb init functions, dpkg. */
    rc = run("/usr/bin/perl -v > /tmp/perl-v.log 2>&1");
    run("sed -n '2p' /tmp/perl-v.log");
    printf(rc == 0 ? "M2_PERL_VERSION_OK\n" : "M2_PERL_VERSION_FAIL\n");
    fflush(stdout);
    rc = run("/usr/bin/perl -MDebian::AdduserCommon -e 'print qq(adduser_perl_module_loaded\\n)'");
    printf(rc == 0 ? "M2_ADDUSER_PERL_MODULE_OK\n" : "M2_ADDUSER_PERL_MODULE_FAIL\n");
    fflush(stdout);
    rc = run("/usr/sbin/useradd --help > /dev/null 2>&1");
    printf(rc == 0 ? "M2_USERADD_OK\n" : "M2_USERADD_FAIL\n");
    fflush(stdout);
    rc = run("/usr/bin/passwd --help > /dev/null 2>&1");
    printf(rc == 0 ? "M2_PASSWD_OK\n" : "M2_PASSWD_FAIL\n");
    fflush(stdout);
    rc = run("/usr/bin/chage --help > /dev/null 2>&1");
    printf(rc == 0 ? "M2_CHAGE_OK\n" : "M2_CHAGE_FAIL\n");
    fflush(stdout);
    rc = run("/usr/sbin/update-rc.d --help 2>&1 | grep -q '^usage: update-rc.d'");
    printf(rc == 0 ? "M2_UPDATE_RCD_OK\n" : "M2_UPDATE_RCD_FAIL\n");
    fflush(stdout);
    rc = run("/usr/bin/debconf --help 2>&1 | grep -q '^Usage: debconf'");
    printf(rc == 0 ? "M2_DEBCONF_OK\n" : "M2_DEBCONF_FAIL\n");
    fflush(stdout);
    rc = run("/bin/sh -c '. /usr/lib/lsb/init-functions; log_success_msg ok' > /dev/null 2>&1");
    printf(rc == 0 ? "M2_LSB_INIT_FUNCTIONS_OK\n" : "M2_LSB_INIT_FUNCTIONS_FAIL\n");
    fflush(stdout);
    rc = run("[ -x /usr/bin/sensible-editor ]");
    printf(rc == 0 ? "M2_SENSIBLE_UTILS_OK\n" : "M2_SENSIBLE_UTILS_FAIL\n");
    fflush(stdout);
    rc = run("dpkg --version > /dev/null 2>&1");
    printf(rc == 0 ? "M2_DPKG_OK\n" : "M2_DPKG_FAIL\n");
    fflush(stdout);

    printf("M2_CLOSURE_INIT_DONE\n");
    printf("M2_CHRONY_INIT_DONE\n");
    fflush(stdout);
    sync();
    reboot(RB_POWER_OFF);
    for (;;)
        pause();
}
