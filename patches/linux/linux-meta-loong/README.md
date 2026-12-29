# linux-meta-loong skeleton (review copy)

This is the review copy of the `linux-meta-loong` source package added by
`patches/linux/0003-create-linux-meta-loong.patch`.  Apply the patch in an
empty directory, or use
`patches/linux/scripts/apply-linux-loong-packaging.sh --mode meta --target DIR`.

Packages (Debian-style names per ADR 0002):

- `linux-image-loong64`
- `linux-headers-loong64`
- `linux-modules-loong64`
- `linux-loong64`

`debian/control` is the generated review copy.  Regenerate with
`make -f debian/rules debian/control` after changing `control.d/loong64`.
`debian/dkms-versions` is empty in M1 (DKMS modules are deferred).  No `.deb`
has been built yet.
