# audit M1 bootstrap patch

`0001-bootstrap-disable-optional-deps.patch` disables GSSAPI/Kerberos,
AppArmor and libwrap support for the M1 bootstrap build.  Target development
packages for those optional features are not built yet; the host headers are
visible to the cross compiler and would otherwise make configure enable them
and fail at link time.

Build with `DEB_BUILD_PROFILES="nocheck nodoc nopython pkg.audit.noldap"` and
`W3_ARCH_ONLY=1` to also disable Python bindings and LDAP/zos-remote.
M2/M3 should restore these optional features after target dependencies exist.
