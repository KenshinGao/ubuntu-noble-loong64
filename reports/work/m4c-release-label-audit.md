# T93 — Attempt-4 release label audit (read-only)

**Audit status:** Cleanup complete; **attempt 4 is NOT label-clean for final/host promotion** under the stated requirement. Two findings: (1) the embedded APT binary repository Description contains `local`; (2) a hidden QA verification test-service payload is shipped in the live rootfs/initrd and installed in the verify-mode target.

**Candidate:** `data/processed/release-final/ubuntu-24.04-live-server-loong64/` (attempt 4)
**ISO SHA-256:** `cfad5212fe3c8ae8caa98d01e391b806162097ce77a833c58ded953b6a8844d0` (133,462,016 bytes)
**Scope:** Read-only build-host audit. No candidate, repository, rootfs, ISO, bundle, or host changes; no host SSH/QEMU/BMC/kexec and no host package changes. No official Ubuntu/Canonical or full M3 claim is made.

## 1. Verdict

- **Required label defect:** APT embedded binary repo `Description` contains `local` in the live rootfs/initrd and in both auto and verify targets. The source-repo asset is correct and does not contain `local`.
- **Required decision/fix:** hidden QA verify test-service names are present in the ISO/initrd payload (`/usr/lib/ubuntu-installer/verify.service`, `verify.timer`, `verify-service.sh`). The normal auto target does **not** install them; the verify-mode target does. Under the literal “no benchmark/test-service names” requirement, this is a release-gating finding; alternatively the lead must explicitly approve a QA-only hidden payload exception.
- **Other expected labels pass:** ISO volume/GRUB labels, hostname, os-release/issue, target GRUB, target fstab, APT Origin/Label, ESP/FAT labels, community notice and no-Canonical-claim checks.
- **No project-specific internal labels** (`M1–M4`, `Txx`, `m2-systemd`, `m4-live`, `m4-grub`, `loong64-m2`, task references) were found in user-visible paths/contents. Raw scans produced upstream false positives, documented below.
- **Host QEMU:** not run in T93. Host defaults still point to attempt 4; do not promote attempt 4 as final before fixing finding 1 and resolving finding 2.

Attempt 4 was not modified. Integrity rechecks after the audit were 13/13 core artifacts, 7/7 bundle artifacts, and all preservation/host-manifest entries; the ISO hash above is unchanged.

## 2. Integrity and preconditions

| Check | Result | Evidence |
|---|---|---|
| Core artifact manifest | 13/13 OK | `t93-manifests-core.log` |
| Bundle artifact manifest | 7/7 OK | `t93-manifests-bundle.log` |
| Bundle `SHA256SUMS` verification | 9/9 OK | `t93-manifests-bundle-sha.log` |
| Bundle `SHA256SUMS.asc` gpgv | Good signature; fingerprint `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B` | `t93-manifests-bundle-gpgv.log` |
| Preservation manifest | 156/156 OK | `t93-manifests-preservation.log` |
| Host script bundle manifest | 7/7 OK | `t93-manifests-host.log` |
| Host script defaults | Attempt-4 paths/logs; remote `/home/m1-vm/m4c-release-attempt4` | `t93-host-defaults.log` |

No post-audit artifact changes were found.

## 3. Method

1. Read `docs/naming.md` for required user-visible naming and internal-label prohibitions.
2. Inspected the actual ISO with `xorriso -pvd_info`, `-report_el_torito plain`, extraction, and a path scan. Inspected actual ISO GRUB configurations, not only the release tree.
3. Extracted the live initrd (`zstd -dc | cpio -idm`) and compared selected configs/payload hashes to the release rootfs. Path and regular-text content scans were run on both the release rootfs and extracted initrd.
4. Inspected embedded APT repository metadata in the rootfs/initrd, target images, T70 source-repo asset, and source archive member names.
5. Inspected installed auto-target and verify-target images read-only with `losetup -r -P` and `debugfs` (hostname, os-release, issue, fstab, GRUB, APT source/metadata, dpkg status, systemd verify paths, ESP label).
6. Inspected release/target ESP and ISO EFI FAT labels with `blkid`.
7. Inspected bundle notice/keyring and ran internal-label scans on bundle metadata and source archive member names.
8. Scanned path names and regular text contents for the prohibited patterns. Content scanning used `grep -I` over regular files (configs, units, scripts, APT/dpkg metadata and payload text); exhaustive string extraction from every ELF binary was not part of this pass.

## 4. Results matrix

| Area | Expected | Actual | Result |
|---|---|---|---|
| ISO volume ID | `Ubuntu 24.04 LTS loong64` | exact | PASS |
| ISO publisher/application/system | no Canonical/official claim | Publisher/App/System blank; Preparer `XORRISO-1.5.6...` | PASS |
| ISO boot | UEFI El Torito | UEFI image `/boot/grub/efi.img` | PASS |
| ISO files | no internal label paths | 7 files; identical names in extracted tree; 0 internal-label path hits | PASS |
| Live GRUB labels | `Try Ubuntu Server`; `Install Ubuntu Server (automated)` | exact; timeout `5`, default `0` | PASS |
| Installed target GRUB | `Ubuntu Server` | exact | PASS |
| Live/target hostname | `ubuntu-server` | exact in rootfs, initrd, auto target, verify target | PASS |
| Live/target os-release | Ubuntu 24.04 LTS fields | stock `Ubuntu 24.04 LTS`; target `/etc/os-release` is symlink to `../usr/lib/os-release` | PASS |
| Live/target issue | Ubuntu identity | `Ubuntu 24.04 LTS \n \l` | PASS |
| APT Origin/Label | `Origin: Ubuntu`; `Label: Ubuntu 24.04 LTS loong64` | exact in rootfs and targets | PASS |
| APT Description | no `local` | **`Ubuntu 24.04 LTS loong64 local APT archive`** in embedded binary repo; source-repo asset is correctly `... APT archive` | **FAIL** |
| Target fstab | normal root filesystem | auto/verify targets have root ext4 only; no test mounts | PASS |
| ESP/FAT labels | `UBUNTU` / `UBUNTU_EFI` | release ESP and both target ESPs `UBUNTU`; ISO EFI image `UBUNTU_EFI` | PASS |
| dpkg metadata | 140 packages; no project labels | 140 packages in targets; target status SHA-256 `9306c58e...`; no project labels | PASS |
| Source archive member names | no internal labels | 634 members; 0 hits | PASS |
| Bundle notice/keyring | community notice; no Canonical claim | community notice; key UID `Ubuntu 24.04 LTS loong64 Local Archive Signing Key <local-archive@loong64.invalid>`; no Canonical claim | PASS |
| Hidden QA verify test service | no test-service names in final artifact | **verify payload/service names present** in rootfs/initrd; auto target clean, verify target has `ubuntu-release-verify.*` | **HOLD / decision required** |

## 5. Findings and required fixes

### 5.1 REQUIRED FIX — embedded binary APT Description contains `local`

Exact occurrences:

```text
rootfs/var/lib/ubuntu-apt/repo/dists/noble/Release:5:
Description: Ubuntu 24.04 LTS loong64 local APT archive

rootfs/var/lib/ubuntu-apt/repo/dists/noble/InRelease:8:
Description: Ubuntu 24.04 LTS loong64 local APT archive
```

The live initrd contains the same files (selected file hashes match the release rootfs). Both installed target images also contain the embedded repository with the same Description; this is visible after install as well as in the ISO/rootfs.

The source-repo asset is correct and is **not** the source of this defect:

```text
source-repo asset Release/InRelease Description:
Description: Ubuntu 24.04 LTS loong64 APT archive
```

Required fix:

1. Regenerate the T70 binary APT repository `Release` with `Description: Ubuntu 24.04 LTS loong64 APT archive` (no `local`); re-sign `InRelease`.
2. Replace the embedded/binary repo in the rootfs, then rebuild the affected attempt artifacts (rootfs, initrd, ISO, ESP as applicable) and any target images that embed it.
3. Regenerate manifests, release-bundle `SHA256SUMS`/signature, and host artifacts; rerun T64/T70 local checks and target inspection.
4. Confirm both live rootfs/initrd and installed targets show the non-`local` Description.

This is the only expected-label failure other than the QA verify-service issue. It must be fixed before the candidate is promoted as final.

### 5.2 HOLD / REQUIRED DECISION — hidden QA verify test-service names

The live rootfs and initrd contain exactly these hidden QA payload paths (path scan hit count 3):

```text
usr/lib/ubuntu-installer/verify.service
usr/lib/ubuntu-installer/verify.timer
usr/lib/ubuntu-installer/verify-service.sh
```

Exact content references:

```text
usr/lib/ubuntu-installer/verify.service:2  Description=Ubuntu Server release verification
usr/lib/ubuntu-installer/verify.service:7  ExecStart=/usr/lib/ubuntu-verify/verify-service.sh
usr/lib/ubuntu-installer/verify.timer:2    Description=Ubuntu Server release verification timer
usr/lib/ubuntu-installer/verify.timer:7    Unit=ubuntu-release-verify.service
usr/lib/ubuntu-installer/verify-service.sh:2  # Test-only release verification for an installed target.
```

The installer copies them only when `VERIFY=1`:

```text
usr/lib/ubuntu-installer/ubuntu-installer.sh:183-187
install verify-service.sh, verify.service, verify.timer and the
timers.target.wants/ubuntu-release-verify.timer link into the target.
```

Target evidence:

- **Auto target (normal, no verify):** all of `/etc/systemd/system/ubuntu-release-verify.service`, its timer and wants link, `/usr/lib/ubuntu-verify`, and `/usr/lib/ubuntu-installer` are **absent**.
- **Verify target (QA mode):** `/etc/systemd/system/ubuntu-release-verify.service`, `/etc/systemd/system/ubuntu-release-verify.timer`, `/etc/systemd/system/timers.target.wants/ubuntu-release-verify.timer`, and `/usr/lib/ubuntu-verify/verify-service.sh` are **present**. The installed service has `Description=Ubuntu Server release verification`; the script begins with the `Test-only release verification...` comment and emits `UBUNTU_TARGET_*` QA markers.

The service is not enabled by default in the live rootfs, and the normal auto target is clean. Nevertheless, the final ISO/initrd ships the hidden `verify` payload and test-service names, which the stated requirement says must not appear (and explicitly asks to include hidden/test-service units or payloads in the scan).

Required resolution under the literal requirement:

- Remove the verify payload and its installer install branch from the final rootfs/ISO, and keep a separate QA-only verify image/artifact for T64/host verification; or
- Obtain an explicit lead-approved exception that hidden QA-only verify units/payloads are permitted and document it in the release report. The default/auto target must remain clean of them.

Removing them from the final ISO may require changing the host verify workflow; T93 did not modify the host scripts or candidate.

### 5.3 No project-specific internal labels found

No occurrences of `m4-live`, `m4-grub`, `m2-systemd`, `loong64-m2`, `m4c`, `M4c`, `M4C`, `full systemd`, or `M[1-4]_`/`m[1-4]_` were found as actual project labels. No project task references were found in the visible hostname, ISO/GRUB labels, os-release/issue, APT fields, target configs, source archive member names, or bundle metadata.

Raw content scans returned 195 lines in both rootfs and initrd; classification:

| Category | Lines | Explanation |
|---|---:|---|
| udev hwdb hardware names | 178 | includes `M1`/`M4`, `T60`/`T61`/`T70`, and other upstream device names |
| libstdc++ mangled-symbol substrings | 4 | e.g. `filesystem4copy`, `St10` matched by broad `m4c`/`Txx` regexes |
| `cryptsetup` package symbols | 2 | `crypt_benchmark`, `crypt_benchmark_pbkdf`; upstream package symbols |
| Debian DEP17 `M4` protective-diversion comments | 3 | upstream base-files/libc6 package scripts |
| QA verify/test-service references | 8 | the real finding in 5.2 |

Additional strong-token false positives included `TM4C` and `TM-T70` hardware model names. Lower-case `t64` package-transition suffixes in upstream package filenames are also not task labels. The complete raw hits are retained in `t93-rootfs-content-scan.log`, `t93-initrd-content-scan.log`, and the classification context in `t93-strong-token-context.log`.

Path scans:

- Rootfs: 3 hits, all the hidden verify payload files above.
- Initrd: same 3 hits.
- ISO file list: 0 hits; source archive members: 0 hits; bundle metadata: 0 hits.

### 5.4 Canonical/community notice

- Bundle `SIGNING-NOTICE.txt` states this is a project/community signature and is **NOT** a Canonical/Ubuntu official signature; it also states the bundle is not an official Ubuntu release. This is a permitted negative disclaimer, not a Canonical claim.
- The keyring UID uses `Local Archive` and `local-archive@loong64.invalid`; it is a local project key, not a Canonical key.
- The notice contains the word “Canonical” only in the negative disclaimer; no positive Canonical endorsement or official-support claim was found.
- No Canonical publisher/application ID was found in ISO metadata.

## 6. Evidence details

- ISO actual volume ID: `Ubuntu 24.04 LTS loong64`.
- ISO contents: `boot.catalog`, `boot/grub/efi.img`, `boot/grub/grub.cfg`, `boot/initrd.img`, `boot/vmlinuz-6.8.0-163-generic`, `EFI/BOOT/BOOTLOONGARCH64.EFI`, `EFI/BOOT/grub.cfg`. There is no separate rootfs file; the live rootfs is inside `boot/initrd.img`.
- ISO/initrd selected config and payload hashes match the release rootfs (hostname, os-release, issue, APT Release/InRelease, installer/verify payload, installer unit).
- Target images: auto target and verify target both show hostname `ubuntu-server`, stock Ubuntu os-release/issue, target GRUB menu `Ubuntu Server`, root-only fstab, APT `Origin: Ubuntu`/`Label: Ubuntu 24.04 LTS loong64`, and the `local` Description defect; target ESP labels are `UBUNTU`.
- Release ESP label is `UBUNTU`; ISO EFI image label is `UBUNTU_EFI`.
- Source-repo asset `Release`/`InRelease` Description is `Ubuntu 24.04 LTS loong64 APT archive`; the source asset checksum passes and the bundle signature is by the local project key. Source archive member names contain no prohibited project labels.

## 7. Residual risks and handoff

1. **Do not promote attempt 4 as final.** Finding 5.1 is a required label fix; finding 5.2 requires removal of the hidden QA verify payload from the final ISO or an explicit approved exception.
2. **Host QEMU remains pending.** T93 did not run host QEMU or modify host scripts. After the fix/decision, rebuild the candidate, update manifests/bundle/host defaults to the new attempt, rerun T64/T70 local checks, and then run host QEMU.
3. **QA-only verify workflow dependency.** The T64 verify path currently depends on the hidden verify payload/service; separating it into a QA-only image preserves verification while keeping the final ISO clean of test-service names.
4. **Version-control note:** this audit was read-only; attempt 3 and earlier preserved copies were not changed.
5. **Content-scan scope:** this pass audited path names and regular text content of user-visible configs, units, scripts, APT/dpkg metadata, and payload text; exhaustive extraction of strings from every ELF binary was not performed.
6. **No official claim:** the community notice is present in the bundle; no Canonical claim was found. This audit is not an official Ubuntu/M3 completion statement.

## 8. Evidence logs

All under `reports/work/`:

```text
t93-manifests-core.log
t93-manifests-bundle.log
t93-manifests-bundle-sha.log
t93-manifests-bundle-gpgv.log
t93-manifests-preservation.log
t93-manifests-host.log
t93-host-defaults.log

t93-iso-metadata.log
t93-iso-boot-report.log
t93-iso-files.txt
t93-iso-path-scan.log
t93-iso-extract.log

t93-rootfs-suspicious-paths.txt
t93-rootfs-content-scan.log
t93-content-hit-classification.log
t93-strong-token-context.log

t93-initrd-files.txt
t93-initrd-hash-compare.log
t93-initrd-suspicious-paths.txt
t93-initrd-content-scan.log

t93-apt-fields.log
t93-target-auto.log
t93-target-verify.log
t93-target-auto-os-apt.log
t93-target-esp-labels.log
t93-esp-labels.log

t93-bundle-internal-scan.log
t93-bundle-notice-keyring.log
t93-source-archive-members.txt
t93-source-archive-suspicious-members.log
```

Temporary ISO/initrd/source extraction directories were removed after inspection; no candidate artifacts were changed.

## 9. Lead decision (2026-12-28)

- Finding 1 (embedded binary APT `Description` containing `local`) is a required fix; formal Description must match the clean source-repo form without `local`.
- Finding 2: no hidden-QA exception is granted for the final release candidate. Remove the verify service/timer/script payload and the VERIFY-only installer branch from the final ISO/initrd/rootfs; a separate QA-only verify image may be retained outside the release if needed for internal tests.
- Attempt 4 is **not** the final/host candidate. T94 creates attempt 5, preserving attempt 4 and its evidence, rebuilds/re-signs, and re-runs local checks; host attempt 5 remains pending test-host power-on.
