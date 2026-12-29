# base-passwd M1 bootstrap patch

`0001-bootstrap-disable-selinux.patch` disables SELinux support in the M1
bootstrap build because the loong64 target `libselinux` is not yet built.
M2/M3 should restore SELinux after `libselinux` is available.
