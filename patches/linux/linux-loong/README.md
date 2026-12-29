# linux-loong debian.loong skeleton (review copy)

This is the review copy of the `debian.loong/` tree added by
`patches/linux/0002-create-linux-loong-source.patch`.  It is not a standalone
source tree: apply the patch (on top of 0001) to an Ubuntu Noble `linux`
6.8.0-163.163 source tree, or use
`patches/linux/scripts/apply-linux-loong-packaging.sh --mode loong`.

Key files:

- `config/annotations`: M1 loong64 annotations (generated from
  `patches/linux/config/loong64-annotations.draft`; includes
  `../../debian.master/config/annotations`).
- `control.stub.in`, `control.d/vars.generic`, `control.d/flavour-control.stub`:
  reduced M1 Build-Depends and package definitions.
- `rules.d/loong64.mk`: build_arch=loongarch, image=vmlinuz.efi,
  do_extras/do_dtbs/do_tools=false.
- `changelog`: source `linux-loong`, version `6.8.0-163.163.1` (draft; version
  scheme to be confirmed by lead/buildfarm).

No `.deb` has been built from this tree yet; no boot test.
