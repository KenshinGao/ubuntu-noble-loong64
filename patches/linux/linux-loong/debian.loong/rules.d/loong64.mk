human_arch     = LoongArch
build_arch     = loongarch
defconfig      = loongson3_defconfig
flavours       = generic
build_image    = vmlinuz.efi
kernel_file    = arch/$(build_arch)/boot/vmlinuz.efi
install_file   = vmlinuz

vdso           = vdso_install
no_dumpfile    = true

# M1: no modules-extra split (the loongson3 defconfig builds most drivers as
# modules in the main linux-modules package), no DTBs (Loongson-3 uses ACPI),
# no tools (perf/cpupower/bpftool are a later task).
do_extras_package = false
do_dtbs           = false
do_tools          = false
do_tools_common   = false
do_tools_usbip    = false
do_tools_cpupower = false
do_tools_perf     = false
do_tools_perf_jvmti = false
do_tools_perf_python = false
do_tools_bpftool  = false

# linux-libc-dev is built from the main Ubuntu linux source, not from
# linux-loong.  In 6.8.0-163 the old do_libc_dev_package variable has been
# removed; debian/rules only includes debian/control.d/linux-libc-dev.stub
# when src_pkg_name == "linux", which is false for linux-loong.
