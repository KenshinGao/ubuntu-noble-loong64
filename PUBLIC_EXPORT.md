# Public export notes

This directory is a sanitized public snapshot of a private working tree. It is intended for publication on GitHub; it is not the private lab working copy.

## Included

- Source patches under `patches/`
- Build, release, and test scripts under `scripts/`
- Architecture, decision, and work notes under `docs/`
- Package/source manifests under `manifests/`
- Test helpers under `tests/`
- Selected historical engineering reports and logs under `reports/`
- The current candidate's release assets under `release-assets/` (gitignored)

## Excluded

- `.secrets/`, passwords, passphrases, private keys, and host credentials
- The internal working README and internal operational notes that contain credentials
- Hardware inventory, BMC data, serial numbers, and raw hardware reports
- Raw validation-host log archives (`.tar.gz`)
- Large build caches and processed output trees (`data/processed/`)
- Build-host private signing material and private repository history (`.git/`)

## Sanitization

- Private lab IPv4 addresses have been replaced with documentation-range addresses.
- Hard-coded private test-host addresses in scripts are placeholders and need to be adapted for another environment.
- Credential values and private key blocks are not included.

## Historical context

Reports under `reports/` are historical engineering evidence. They may contain internal task/milestone identifiers, absolute paths, stale statements, or intermediate failures. The current public status and limitations are documented in [README.md](README.md) and [README.zh-CN.md](README.zh-CN.md).

If you find an unintended sensitive string, please report it privately to KenshinGao (the project author and maintainer) rather than redistributing it.

## Release assets

`release-assets/` is intentionally ignored by Git. The current ISO is published through a GitHub Actions workflow as the prerelease `iso-attempt5`; three ISO chunks and the release notes are tracked under `release-src/attempt5/` so the workflow can reassemble and attach the asset. The remaining companion release files stay in the local `release-assets/` staging directory until separately attached.
