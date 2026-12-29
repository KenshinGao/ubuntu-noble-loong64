# Attempt-5 host QEMU acceptance report

Date: 2026-12-28 (Asia/Shanghai; host log start `2026-12-28T01:32:12Z`)
Owner: lead (host run); test host `192.0.2.133`

**Result: PASS.** The Loongson openEuler host ran the attempt-5 final release candidate and reported:

```text
M4C_T94_AUTO_INSTALL_OK
M4C_T94_AUTO_TARGET_OK
M4C_T94_TRY_LIVE_OK
M4C_T94_INSTALLER_PATHS_OK
M4C_RELEASE_QEMU_OK
M4C_RELEASE_HOST_OK
M4C_HOST_EXIT=0
M4C_RELEASE_QEMU_HOST_OK
```

## Host and bundle

- Host architecture: `loongarch64`; kernel `5.10.0-60.116.0.143.oe2203.loongarch64`.
- QEMU: `/home/m1-vm/qemu-9.1-install/bin/qemu-system-loongarch64`, version 9.1.0.
- Host test date (UTC): `2026-12-28T01:32:12Z`.
- Upload bundle: `reports/work/m4c-release-host-bundle-attempt5.tar.gz`, 336,916,469 bytes.
- Downloaded guest logs: `reports/work/m4c-release-host-logs-attempt5.tar.gz` (39 KiB).
- Host transcript: `reports/work/m4c-release-host-attempt5.log`.
- Host-side bundle manifest check: 7/7 entries OK (ISO, ESP, initrd, target ESP, flag, `m4c-release-qemu.sh`, `QEMU_EFI.fd`).

## Validation method

Because attempt 5 intentionally removed the QA verify service and `VERIFY` branch from the final ISO, the old `m4c-release-qemu.sh` install/target checks are not applicable to the final media. The host script was adapted to run the attempt-5 installer-paths harness:

- it uploads the final ISO/ESP/initrd/target-ESP/flag, firmware, the attempt-5 installer-paths and target-inspect scripts, and a minimal reference subset of release files;
- on the host it runs auto install (no flag, `AUTO=1`, `VERIFY=0`), boots the installed target and performs read-only target inspection, then runs the default Try-live path with an untouched/zero target;
- no QA verify service is installed or required; no host packages were installed; no BMC/kexec or host boot-path changes were used.

The only workspace changes required for the host run were:

- `scripts/test/m4c-release-attempt5-target-inspect.sh`: allow `M4C_T96_REF_RELEASE_DIR` for the minimal reference tree (default unchanged);
- `scripts/test/m4c-release-qemu-host.sh`: run the attempt-5 installer-paths harness instead of the superseded verify-service path and package the required scripts/reference subset.

The old `m4c-release-qemu.sh` remains present in the bundle for the existing host manifest entry, but was not used for attempt-5 validation.

## Guest target evidence

Downloaded target inspection reports include:

- 140 dpkg packages / 140 installed / 0 other; dpkg status SHA-256 `9306c58e177c6b915b71a161a45dd1114010ebd0ffe274c0c1b7de780533f342` matches the release status.
- `base-files` version `13ubuntu10`, installed size 423, `/usr/bin/locale-check` machine 258 (LoongArch), SHA-256 `37fab5452a998298332e47d701608dd24a688e9e9b225aaf79be472ef1ff555b`.
- Target hostname `ubuntu-server`; `PRETTY_NAME=Ubuntu 24.04 LTS`; issue Ubuntu.
- Target APT repo Description `Ubuntu 24.04 LTS loong64 APT archive`, no `local`; target InRelease signature Good.
- Target internal-label path/content counts 0; verify payload/service/timer/wants absent; no installer payload/units.
- No foreign ELF files (`TARGET_FOREIGN_ELF_COUNT=0`).

The full host log and logs archive are the authoritative evidence; this is a community-port candidate, not an official Ubuntu/Canonical release. No Secure Boot, interactive installer UI, physical-install, or full M3 clean closure is claimed.
