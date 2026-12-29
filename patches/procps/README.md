# procps M1 bootstrap patch

`0001-bootstrap-disable-systemd.patch` changes the configure flags from
`--with-systemd` to `--without-systemd` for the M1 bootstrap build.  The target
`libsystemd-dev` is not available yet; without this patch the cross build can
pick up host headers and fail at link time.

M2/M3 should restore systemd support after target systemd development packages
are built.
