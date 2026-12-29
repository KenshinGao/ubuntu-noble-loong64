# sed M1 bootstrap patch

`0001-bootstrap-rm-rf-info.patch` replaces `rmdir debian/sed/usr/share/info`
with `rm -rf` in the `nodoc` path; the directory contains installed info files
and the upstream rule fails. M1 bootstrap deviation only.
