# Noble Loong64

**A community port of Ubuntu 24.04 LTS (Noble) for LoongArch64.**

**Author and maintainer:** [KenshinGao](https://github.com/KenshinGao)   && DSH DeepSeek v4.1 Flash 1214

[简体中文](README.zh-CN.md)

> **Status (2026-12-29): QEMU-validated installable preview (attempt 5) — not a production release, not an official Ubuntu release, and not affiliated with Canonical.**
>
> The current image boots under QEMU, installs to a disk, and reboots into the installed system. It still has the release-blocking gaps documented below.

**Download the current ISO:** [GitHub Releases — iso-attempt5](https://github.com/KenshinGao/ubuntu-noble-loong64/releases/tag/iso-attempt5)

## Overview

Noble Loong64 is a community effort to bring up Ubuntu 24.04 LTS (Noble) on LoongArch using Ubuntu's source packages, patches, package metadata, and build/validation tooling. This repository holds the patches, scripts, manifests, tests, and engineering reports used to produce a minimal 140-package system, build an installable ISO, and validate the result under QEMU.

Architecture naming follows the distribution conventions:

- Kernel, `uname -m`, and systemd: **`loongarch64`**
- Debian/Ubuntu package architecture (`dpkg`, `apt`, `.deb`): **`loong64`**
- GNU triplet: **`loongarch64-linux-gnu`**

The project is deliberately explicit about its maturity. This is an engineering preview, not a supported distribution, and it should not be used for production systems.

## Current status

As of **2026-12-29**, the current candidate is **attempt 5** (built 2026-12-28). It has been exercised on a QEMU 9.1/TCG setup on both the build host and a LoongArch64 validation host.

| Area | State |
|---|---|
| UEFI GRUB boot from ISO | Verified under QEMU |
| `Try Ubuntu Server` live path | Verified under QEMU |
| `Install Ubuntu Server (automated)` | Verified under QEMU |
| Install to virtual disk and reboot into target | Verified under QEMU |
| Target systemd boot | Verified under QEMU |
| Package closure | 140 dpkg packages; 140/140 installed in test target |
| Formal user-visible labels | Verified in the current candidate |
| Build from clean Ubuntu Noble sources | Partial; release-blocking gaps remain |
| Interactive installer UI | Not implemented |
| Networking / OpenSSH in the installed target | Not included |
| Kernel module packaging (`linux-modules`, `/lib/modules`) | Not included |
| Secure Boot / UKI / systemd-boot | Not implemented |
| Physical hardware validation | Not performed |

The current ISO is a **minimal** 140-package image. The absence of networking, OpenSSH, and kernel-module packaging is intentional for this candidate's automation scope, but is not sufficient for a general-purpose Ubuntu Server release.

## Current candidate ISO

- File: `release-assets/ubuntu-24.04-live-server-loong64.iso`
- Size: **133,468,160 bytes**
- SHA-256: **`3ac551ee124ef8f342e6338848fd45969fc0a42e293fd5b15396e2b35cb6f470`**
- Boot flow: UEFI firmware → GRUB → Linux 6.8.0-163-generic + initrd
- Menu entries: `Try Ubuntu Server` and `Install Ubuntu Server (automated)`

The ISO is published as a prerelease at tag `iso-attempt5`. `release-assets/` remains a local staging directory for the companion release files and is excluded from Git (see `.gitignore`). The release workflow reassembles the ISO from `release-src/attempt5/` and attaches it to the prerelease. The ESP, initrd, target ESP, and source bundle are currently only in the local staging set.

## Known limitations and open release work

The following gaps are known and explicitly not hidden:

1. **Incomplete clean-source closure.** At the time of this snapshot, clean rebuilds cover 53 of 81 sources and 66 of 140 packages. 28 sources remain blocked by Build-Depends gaps, and 14 of 19 locally patched source recipes still need governed patch series. Upstream `.dsc` signature verification/keyring coverage and full reproducibility are incomplete.
2. **No production signing.** Current release checksums are signed with a community/project test key, not a production release key. There is no Canonical signature or endorsement.
3. **Installed target is incomplete for general server use.** The target has no `openssh-server`, `openssh-client`, `netplan.io`, `network-manager`, or `ifupdown`, and no network configuration. The kernel image is present at `/boot/vmlinuz-6.8.0-163-generic`, but there is no `linux-image-*`/`linux-modules-*` dpkg package and no `/lib/modules`.
4. **Installer and boot-chain gaps.** There is no interactive installer UI. Complete target GRUB packages and NVRAM/BootOrder handling are not fully closed. Secure Boot, UKI, and direct systemd-boot support are not part of this candidate; there is no LoongArch `shim`.
5. **No physical validation.** All acceptance testing is QEMU-based. Booting and installing on physical LoongArch hardware remains future work.
6. **QEMU-only verification fixture.** Validation uses an external EDK2 UEFI firmware test fixture; it is not a production firmware deliverable and is not embedded in the ISO.

These items must be addressed, followed by a rebuild, re-signing, and a fresh QEMU acceptance run, before the project can claim a formal release.

## Repository layout

| Path | Purpose |
|---|---|
| `patches/` | Source patches applied to Ubuntu 24.04 packages |
| `scripts/` | Build, packaging, release, and QEMU/test harness scripts |
| `docs/` | Architecture, decisions, boot/installer notes, and working handoff |
| `manifests/` | Package/source mapping and build manifests |
| `tests/` | Validation helpers and test cases |
| `reports/` | Historical engineering reports, logs, and evidence |
| `release-src/attempt5/` | ISO chunks and release notes used by the GitHub Actions publishing workflow |
| `release-assets/` | Local GitHub Releases staging (gitignored; not part of the repository history) |
| `AUTHORS` / `MAINTAINERS` | Project author and maintainer |
| `README.zh-CN.md` | Simplified Chinese README |
| `NOTICE.md` | Licensing and third-party notices |
| `PUBLIC_EXPORT.md` | Scope and sanitization notes for this public snapshot |

Historical reports can mention internal task/milestone identifiers and intermediate lab states. The current public status is the one in this README.

## Build and validation

This repository is an engineering working tree rather than a turnkey distro builder. The build starts from Ubuntu 24.04 LTS source packages and requires an Ubuntu-based build host with the LoongArch cross toolchain, target sysroot, and packaging helpers. Validation uses QEMU 9.1 with LoongArch support and an external EDK2 UEFI firmware fixture.

Start with:

- [docs/architecture.md](docs/architecture.md) — overall architecture and boot path
- [docs/handoff.md](docs/handoff.md) — detailed build/work state and commands
- [docs/decisions/](docs/decisions/) — design decisions and accepted constraints
- [scripts/](scripts/) — build, release, and test entry points
- [reports/](reports/) — evidence and historical validation results

Some test harnesses were used against a private lab validation host. Hard-coded lab addresses have been replaced with documentation addresses in this public export; adapt them for your own environment. There is no turnkey CI workflow at present.

## Release assets and validation

The current ISO is attached to the GitHub prerelease `iso-attempt5`, together with its `.sha256` file. The local `release-assets/` staging area also contains the full attempt-5 release set:

- `ubuntu-24.04-live-server-loong64.iso`
- `ubuntu-24.04-live-server-loong64.esp.img`
- `ubuntu-24.04-live-server-loong64.initrd`
- `ubuntu-24.04-live-server-loong64-target-esp.img`
- `release-bundle/` with the source-repo tarball, `SHA256SUMS`, the detached signature, the release-keyring files, and the signing notice

The ISO SHA-256 is listed above. The signed checksum file lives in `release-assets/release-bundle/SHA256SUMS` and uses relative paths to the core artifacts; keep the directory layout when verifying. The signature uses the community project key, fingerprint `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`. That key is not Canonical's key and does not imply official Ubuntu status.

The source-repo tarball contains the current source metadata and packages for provenance and license compliance. Its presence does not change the incomplete clean-source status described above.

## Public export

This GitHub copy is a sanitized export of a private working tree. Credentials, private keys, hardware inventory, raw host log archives, and large build caches have been omitted. Private IPv4 addresses have been replaced with documentation-range addresses. See [PUBLIC_EXPORT.md](PUBLIC_EXPORT.md) for details. Historical engineering reports may still contain internal task labels and notes; they are included as project evidence, not as a compatibility guarantee.

## License and notices

No project-wide license has been selected yet. Until a `LICENSE` file is added, no license is granted for project-specific code or documentation. Third-party source packages, Linux, QEMU, EDK2, GRUB, Ubuntu, and other components remain under their own licenses; see [NOTICE.md](NOTICE.md).

Ubuntu and Canonical are trademarks of Canonical Ltd. This project is not affiliated with, endorsed by, or supported by Canonical.

## Summary

- **What this is:** a community Ubuntu 24.04 LTS LoongArch port in QEMU-validated preview form.
- **What it is not:** an official Ubuntu release, a production-ready server image, or a fully reproducible distribution.
- **What is next:** complete source closure, add the missing target functionality, produce a production signing key, rebuild, and repeat validation.
