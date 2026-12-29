# T96 / attempt-5 target-inspection harness fix and local installer-paths rerun

**Status: fixed. Attempt-5 local installer-paths validation now passes: `M4C_T94_INSTALLER_PATHS_OK` (QEMU console exit `T96_QEMU_PATHS_RC=0`). Auto no-flag install (`M4C_T94_AUTO_INSTALL_OK`), auto-target boot/inspection (`M4C_T94_AUTO_TARGET_OK`), and Try-live (`M4C_T94_TRY_LIVE_OK`) all pass with `checks_failed=0`. Only a validation script was changed; the attempt-5 ISO/rootfs/initrd/bundle/release metadata and attempt-4 evidence were not changed. Host QEMU remains pending because the test host is OFF.**

> **Community-port disclaimer.** No official Ubuntu/Canonical signing, endorsement, or release claim is made. This is the internal community-port attempt-5 candidate. Full M3 closure is not claimed.

## 1. Validation-script fix

Changed only `scripts/test/m4c-release-attempt5-target-inspect.sh`. It now emits the seven fields checked by the harness, using the same read-only target-root extraction (`debugfs rdump`) already used for the ELF audit:

- `TARGET_HOSTNAME` from the extracted `/etc/hostname`
- `TARGET_OS_PRETTY` from the extracted `/usr/lib/os-release` `PRETTY_NAME`
- `TARGET_ISSUE_UBUNTU` from the extracted `/etc/issue`
- `TARGET_REPO_RELEASE_DESCRIPTION` from the extracted repo `Release`
- `TARGET_REPO_RELEASE_DESCRIPTION_NO_LOCAL`
- `TARGET_INTERNAL_LABEL_PATH_COUNT`
- `TARGET_INTERNAL_LABEL_CONTENT_COUNT`

The internal-label checks use the T95 scan pattern and the documented upstream false-positive classification: udev `hwdb.d` model strings, dpkg `DEP17 M4` comments, and the installer error phrase `full systemd rootfs` are excluded from the internal-label count. No target or candidate artifact is modified by the inspection.

Evidence:

- Original target-inspect script copy: `reports/work/t96-attempt5/original-m4c-release-attempt5-target-inspect.sh`
- Old hash: `ced571a5e5f2a8887542b9d4b9748a7209c52b79ae71b3a309c58b79cd44fb17`
- New hash: `1556c03e3bd5f206ea5af8fd5c1b53337c295a23885e0bc7238d651b7c68e45f`
- Diff: `reports/work/t96-attempt5-target-inspect.diff` (94 lines)
- Harness unchanged: `scripts/test/m4c-release-attempt5-installer-paths-qemu.sh`, SHA-256 `4a734b684c925a5fc67c99a905587bae43a41d8d97b68024b643c022bcf0edaa`
- Host script unchanged: `scripts/test/m4c-release-qemu-host.sh`, SHA-256 `b147c966500d2c5af9789f88bf8707bae3e09d393e78fa40a3fc8be35ad4da3c`

`bash -n` passes for the modified script.

## 2. Preserved-target check

Before any QEMU rerun, the fixed inspector was run directly against the preserved T95 auto-target image
`data/processed/release-t95-test/auto-target.img`. Result: `reports/work/t96-attempt5-target-inspect-preserved.txt`.

```
TARGET_HOSTNAME=ubuntu-server
TARGET_OS_PRETTY=Ubuntu 24.04 LTS
TARGET_ISSUE_UBUNTU=yes
TARGET_REPO_RELEASE_DESCRIPTION=Ubuntu 24.04 LTS loong64 APT archive
TARGET_REPO_RELEASE_DESCRIPTION_NO_LOCAL=yes
TARGET_INTERNAL_LABEL_PATH_COUNT=0
TARGET_INTERNAL_LABEL_CONTENT_COUNT=0
```

The existing checks in that same inspection remain green: 140 packages, status matches release, base-files `13ubuntu10`, Localecheck machine 258/LoongArch, target repo InRelease signature good, 0 foreign ELF files. The T95 target image itself was not modified.

## 3. Full local QEMU installer-paths rerun

The full `PHASE=all` harness was rerun with the local workspace QEMU and a **new** T96 test/log directory so T95 images and raw logs remain preserved:

```bash
M4C_T94_ISO="$PWD/data/processed/release-final/ubuntu-24.04-live-server-loong64/ubuntu-24.04-live-server-loong64.iso" \
M4C_T94_FIRMWARE="$PWD/data/processed/m4-grub/firmware-built/QEMU_EFI.fd" \
M4C_T94_QEMU="$PWD/data/processed/qemu-9.1-install/bin/qemu-system-loongarch64" \
M4C_T94_TESTDIR="$PWD/data/processed/release-t96-test" \
M4C_T94_LOGDIR="$PWD/reports/work/t96-attempt5-paths" \
M4C_T94_REF_RELEASE_DIR="$PWD/data/processed/release-final/ubuntu-24.04-live-server-loong64" \
M4C_T94_PHASE=all bash scripts/test/m4c-release-attempt5-installer-paths-qemu.sh
```

Results:

- Auto install, no flag, `AUTO=1 VERIFY=0`: `M4C_T94_AUTO_INSTALL_OK`, `checks_failed=0`
- Auto target boot + disk inspection: `M4C_T94_AUTO_TARGET_OK`, `checks_failed=0`; all seven previously missing fields now checked and passing
- Try-live, no install: `M4C_T94_TRY_LIVE_OK`, `checks_failed=0`; target disk untouched as before
- Overall: `M4C_T94_INSTALLER_PATHS_OK`; console `T96_QEMU_PATHS_RC=0`; no `CHECK_FAIL` lines in the result files

Target inspection values from the rerun: target hostname `ubuntu-server`, OS `Ubuntu 24.04 LTS`, issue Ubuntu, repo Description `Ubuntu 24.04 LTS loong64 APT archive` with no `local`, internal-label path/content counts `0`, 140 packages, base-files `13ubuntu10`, target repo signature good, 0 foreign ELF files.

Raw logs: `reports/work/t96-attempt5-paths/`; copied summary logs: `reports/work/t96-attempt5-qemu-*`; QEMU artifact manifest: `reports/work/t96-attempt5-qemu-manifest.sha256` (23/23 verify). New target images are under `data/processed/release-t96-test/`; T95 target images under `data/processed/release-t95-test/` remain in place.

## 4. T95 evidence status and refreshed manifests

- Attempt-5 core artifacts, release bundle, embedded repo metadata, and T95 label evidence were not changed by T96. Current core manifest 13/13 and bundle manifest 7/7 continue to verify.
- The lead updated the T95 report with a “Lead decisions” section at 07:51 and normalized four derived T95 logs/metadata files at the same time. That makes the old T95 manifest/preservation hashes stale for those files; the intact T95 target images and raw `reports/work/t95-attempt5-paths/` originals still verify. T96 did not rewrite the lead-updated T95 report or the old T95 manifest; the old T95 preservation copy is preserved at `reports/work/t96-attempt5/t95-preservation-before-t96.sha256`.
- The historical `t95-attempt5-qemu-manifest.sha256` fails only for the three whitespace-normalized T95 log copies and the changed target-inspect script; the T96 QEMU manifest records the current script and rerun logs.
- The current `reports/work/m4c-release-preservation.sha256` is refreshed for the current T95 state plus T96 evidence; T96 files are also covered by `reports/work/t96-attempt5-manifest.sha256`.
- Attempt-4 tree/bundle and T93/T70/T68/T62/T67b evidence remain untouched.

## 5. A5 decision and host status

Per the lead decision in the T95 report section 8, **no A5 snapshot is required**. The preserved T70 release repo at `data/processed/ubuntu-noble-loong64-apt-repo-release-t70` is the canonical source asset, and no source-asset rebuild was performed. The attempt-5 source asset remains the T95 asset `e99eac90...`.

Host script defaults remain attempt 5; it was not executed because the test host is OFF. Exact host command:

```bash
scripts/test/m4c-release-qemu-host.sh
```

The local target-inspection harness failure is resolved; any host QEMU run is still pending host availability. No host package install, SSH/BMC/kexec, host `/etc` or `/usr` change, or host QEMU was used by T96.
