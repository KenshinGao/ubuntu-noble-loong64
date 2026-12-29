# util-linux M1 bootstrap patches

`0001-bootstrap-disable-su-runuser.patch` and
`0001b-bootstrap-disable-su-runuser-install.patch` disable building/shipping
`su` and `runuser` during the M1 `stage1` bootstrap build.  The target `libpam`
is not built yet, and the host PAM headers are visible to the cross compiler,
which would otherwise make configure enable PAM and then fail at link time
(`cannot find -lpam`).

M2/M3 should build target `libpam`, restore `su`/`runuser`, and remove both
patches.  The `stage1` profile already disables systemd, udev and audit.
