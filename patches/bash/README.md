# bash M1 bootstrap patch

`0001-bootstrap-skip-static-bash.patch` skips the `bash-static` build for the M1
bootstrap (the static link currently fails to resolve `tputs` because the target
ncurses static libs are not fully wired). The normal `bash` package is still built.
M2/M3 should restore `bash-static` after target ncurses dev packages are complete.
