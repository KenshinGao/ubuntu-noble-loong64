# libcap-ng M1 bootstrap patch

`0001-bootstrap-nopython-install.patch` skips the Python bindings directory move
when building with the `nopython` profile (`PY3VERS=dummy`), because no
`debian/tmp/usr/lib/python3` directory is produced by `--without-python3`.
M2/M3 should restore the Python bindings after target Python development
packages are available.
