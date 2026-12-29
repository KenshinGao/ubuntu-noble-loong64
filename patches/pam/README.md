# pam M1 bootstrap patches

`0001-bootstrap-disable-optional-deps.patch` disables logind, libdb, libeconf,
prelude and documentation for the M1 bootstrap build.  The `stage1` profile
already disables audit; NIS is already disabled by the Debian rules.

Target development packages for those optional features are not built yet, and
the host versions would otherwise be picked up by the cross compiler.
M2/M3 should restore the options after target dependencies exist.
