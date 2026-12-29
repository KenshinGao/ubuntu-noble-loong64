# T73 governed local overlay for libseccomp 2.5.5-1ubuntu3.1.
# Fresh dpkg-source extraction already applies the two Ubuntu Python patches
# (python_Fix_distutils_DeprecationWarning.patch,
# python_single_version_externally_managed.patch) from the dsc series.
# Apply these eight local LoongArch64 patches, in this order, after that.
syscalls_update_to_Linux_v6.0.patch
tests_add_fstatfs_syscall_in_the_06-sim-actions.patch
arch_Add_64-bit_LoongArch_support.patch
tests_Add_64-bit_LoongArch_support.patch
doc_update_README_and_manpage_for_64-bit_LoongArch.patch
tests_Fix_wrong_syscall-error_in_test_29.patch
tests_only_use_bogus_syscall_numbers_in_test_29.patch
syscalls_Update_the_syscall_table_for_Linux_v6.12-rc5.patch
