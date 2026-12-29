# T68 release bundle, source-repo asset, and project signature — report

**Status: complete locally on the build host. The attempt-3 release tree now has a `release-bundle/` containing a signed checksum manifest, public key exports/notice, and a compressed source-repository asset. No official Ubuntu/Canonical signing or endorsement is claimed. Host QEMU for attempt 3 remains pending because the test host is OFF.**

> **Community port disclaimer.** This is an internal release-metadata bundle for an experimental community port of Ubuntu 24.04 LTS to LoongArch64. The signature is a project/community signature, **not** a Canonical/Ubuntu signature. This is not an official Ubuntu release; no Canonical endorsement, support, Secure Boot certification, or interactive installer-UI claim is made.

## 1. Inputs, scope, and preservation

T68 was build-host-only and did not use SSH/BMC/kexec, host package installation, git commits, README/docs edits, or any host QEMU run. The attempt-3 ISO was **not rebuilt**, and the source pool was **not embedded** in the ISO or initrd.

Inputs:

- Attempt-3 release tree: `data/processed/release-final/ubuntu-24.04-live-server-loong64/`
  - ISO SHA-256 `5ed704d40f7b583b6999fbc83afea26eea883cd36dbd39cc043e2acc2f02dc2f`
  - ESP SHA-256 `67455a061a9bed3393e094899922c72eba18a8990a58a0be47b0e9525f1b947e`
  - initrd SHA-256 `66c67c8f6c261be114a4e1902894f209d89ac9f87279d8e78277be8ca97e0f56`
  - target ESP SHA-256 `923a42f680d9d80e7b4872f031f5747a1dc9400034d3a71c1319b3d801bbfef7`
- T67b source/binary release repository: `data/processed/ubuntu-noble-loong64-apt-repo-release/` (signed `Release`/`InRelease`, 81 source packages, 140 `.deb`s)
- T62 local project keyring: `.secrets/ubuntu-noble-loong64-archive-gnupg`; fingerprint `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`
- T67b report: `reports/work/m3-sources-report.md`
- Attempt-3 config, rootfs, target ESP, test flag, and T63/T66 reports were left intact.

Preservation checks after T68:

- `reports/work/m4c-release-artifacts.sha256`: **13/13 OK** before and after (attempt-3 core artifacts/config/key/repo metadata unchanged).
- T67b repository: **411/411 OK** against its `SHA256SUMS` before and after; 404 repo files, 360 MiB; repo signatures unchanged.
- T63 originals, T67b repository, and T62 keyring were not modified. Attempt-3 core assets (ISO/ESP/initrd/target ESP/config/rootfs/test flag) were not modified either; the only addition to the attempt-3 release tree is the new `release-bundle/` directory. Signing used a temporary GPG home copy; the original T62 keyring/passphrase files were only read and no new keyring files (e.g., `random_seed` or sockets) appeared in `.secrets`. The temporary GPG home was removed.
- Existing T64 `m4c-release-artifacts.sha256` was not rewritten; a new bundle manifest/logs were added under `reports/work/`.

## 2. `release-bundle/` contents

Path: `data/processed/release-final/ubuntu-24.04-live-server-loong64/release-bundle/`

| File | Bytes | SHA-256 | Role |
|---|---:|---|---|
| `SHA256SUMS` | 912 | `661aab1c3cc594ad2d82c54d1de4a367efe3bc03db0da2a57911aa7b3fe9e949` | unsigned checksum manifest (signed by `.asc`) |
| `SHA256SUMS.asc` | 833 | `5a31bf76c4f64f2661d348f79cf233faf2ce16572b24066d569905fab3269eea` | ASCII-armored detached signature |
| `SIGNING-NOTICE.txt` | 1124 | `d68b6e61f53c3a0888fd121b223f11ece3f7d4243c3eb77df04d76cff9ae848c` | community-signing / no-official claim notice |
| `release-keyring.gpg` | 1214 | `ec94361dabfca9cd5629944cc6ac89d0dd13b5d756820c9b75e920fc807421d7` | public key export, binary keyring |
| `release-keyring.asc` | 1725 | `01d35f15fe5adb8d1e8b4e4df75de3ec30f11a42e532d5c4d4ed35c08d8800b3` | public key export, ASCII-armored |
| `release-keyring.fingerprint` | 41 | `f854b8fd9e05412973e26b834b1f62edf4c5b08777562d194d9ad87b2eeb2a41` | expected fingerprint text |
| `ubuntu-24.04-live-server-loong64-source-repo.tar.zst` | 373,029,563 | `d89b071769d4983368b964bc9e809b148d4ffd9e6b8546c8fae9d15c1c2613e5` | compressed T67b `repo/` source/binary asset |

`SHA256SUMS` contains 9 entries: the four attempt-3 release assets (referenced as `../...`), the source-repo asset, `SIGNING-NOTICE.txt`, and the three public key/fingerprint files. It is signed in place; `SHA256SUMS.asc` is the detached signature. The signature file is not listed in `SHA256SUMS` (normal self-reference avoidance).

Included in the signed checksum list:

- `../ubuntu-24.04-live-server-loong64.iso`
- `../ubuntu-24.04-live-server-loong64.esp.img`
- `../ubuntu-24.04-live-server-loong64.initrd`
- `../ubuntu-24.04-live-server-loong64-target-esp.img`
- `ubuntu-24.04-live-server-loong64-source-repo.tar.zst`
- metadata: `SIGNING-NOTICE.txt`, `release-keyring.gpg`, `release-keyring.asc`, `release-keyring.fingerprint`

Excluded from the bundle checksum list / bundle:

- `config/`, `rootfs/`, and the test-only `test/ubuntu-autoinstall-flag.img` are preserved in the attempt-3 tree but are not separately checksummed by this bundle. Config/rootfs are build inputs; the test flag is test-only. Existing T64 artifact metadata remains the reference for those.
- T67b top-level convenience symlinks (`dists`, `pool`), T67b `SHA256SUMS`, `signature-verify.log`, top-level archive keyring copies, and unrelated-key test files were **not** included. The source asset itself carries the self-contained `repo/` layout and signed metadata.
- The T62 private key/passphrase are **not** in the bundle, reports, or logs.

Verification is performed from the bundle directory because `SHA256SUMS` uses bundle-relative paths; parent attempts assets are `../...`:

```bash
cd data/processed/release-final/ubuntu-24.04-live-server-loong64/release-bundle
sha256sum -c SHA256SUMS
gpgv --keyring ./release-keyring.gpg SHA256SUMS.asc SHA256SUMS
```

## 3. Source-repository asset

Created with:

```bash
tar --sort=name --owner=0 --group=0 --numeric-owner \
    -C data/processed/ubuntu-noble-loong64-apt-repo-release -cf - repo \
  | zstd -T0 -3 -q -o release-bundle/ubuntu-24.04-live-server-loong64-source-repo.tar.zst
```

Asset facts:

- 373,029,563 bytes (356 MiB); source `repo/` was ~360 MiB. The modest reduction is expected because the repository already contains compressed `.deb`/source archives.
- 634 tar members (404 regular files plus directories); 404 files after extraction.
- Layout preserved as `repo/dists/noble/...` and `repo/pool/...`.
- The asset includes the full T67b `repo/` (not just `main/source`): 7 dists/metadata files and 397 pool files; 81 source packages (`.dsc`), 140 binary `.deb`s, and 175 upstream source archives.
- The T67b `repo/dists/noble/InRelease` and `Release.gpg`/`Release` signatures are intact; both verify with the T62/T67b public keyring (fingerprint `03F7...B60B`).
- Extracted `repo/dists/noble/Release` SHA-256 entries match `main/source/Sources` (`2993a212...`) and `main/source/Sources.gz` (`63c7d91f...`); the extracted `Sources` contains 81 `Package:` records.
- Extraction verification compared all **404/404** extracted repo files against the T67b `./repo/...` checksum subset; all OK.
- Archive member-path scan found no internal task labels or project test-service names. The source pool was not added to the ISO/initrd and no ISO rebuild was performed.

Related logs: `reports/work/m4c-release-bundle-source-archive-list.txt`, `m4c-release-bundle-source-archive-verify.log`, `m4c-release-bundle-t67b-sha256sums-before.log`, `...-after.log`, `...-inrelease-verify.log`, `...-release-verify.log`.

## 4. Signature and key verification

Key used:

- Fingerprint: `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`
- UID: `Ubuntu 24.04 LTS loong64 Local Archive Signing Key <local-archive@loong64.invalid>`
- Type: RSA local archive/project signing key. This key is the same local key used for the T62/T67b repository signatures; it is **not** a Canonical key.
- Public exports in the bundle are byte-identical to the T67b public keyring exports:
  - `release-keyring.gpg` SHA-256 `ec94361d...` (matches T67b public keyring and the attempt-3 rootfs keyring)
  - `release-keyring.asc` SHA-256 `01d35f15...` (matches T67b public export)

Signature:

- `SHA256SUMS.asc` is an ASCII-armored detached signature over `SHA256SUMS`, made in batch mode with `--pinentry-mode loopback --passphrase-file` and `--digest-algo SHA512`. The passphrase was never printed or copied; the T62 private key was accessed through a temporary GPG home that was removed.
- `gpgv --keyring ./release-keyring.gpg SHA256SUMS.asc SHA256SUMS` reports:
  - `using RSA key 03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`
  - `Good signature from "Ubuntu 24.04 LTS loong64 Local Archive Signing Key <local-archive@loong64.invalid>"`
  - `VALIDSIG 03F7A2D8763E521CF0ACC5626F7C350D82B3D60B ...`
- `sha256sum -c SHA256SUMS` reports **all 9 entries OK**.
- Public exports were scanned for PGP private-key blocks; none were found. The private key and passphrase are not present in the bundle.

**Key-trust caveat:** A good `gpgv` result proves possession of the private key corresponding to the bundle's public key; it does not establish Canonical/official status. This is a self-contained project/community key. Consumers should distribute/pin the fingerprint (`03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`) through an independent trusted channel before relying on it for release trust. No Secure Boot or official Ubuntu signing is claimed.

## 5. Logs and manifests

- `reports/work/m4c-release-bundle-artifacts.sha256` — SHA-256 manifest of all 7 `release-bundle/` files (verified OK).
- `reports/work/m4c-release-bundle-source-archive.sha256` — source asset hash.
- `reports/work/m4c-release-bundle-source-archive-list.txt` — full `tar --zstd -tf` member list.
- `reports/work/m4c-release-bundle-source-archive-verify.log` — extraction/404-file checksum, repo signature, and Sources hash verification.
- `reports/work/m4c-release-bundle-t67b-sha256sums-before.log` / `...-after.log` — T67b top-level 411-entry checksum verification.
- `reports/work/m4c-release-bundle-t67b-inrelease-verify.log`, `...-release-verify.log` — source repo signatures.
- `reports/work/m4c-release-bundle-attempt3-sums-before.log` / `...-after.log` — attempt-3 13-entry artifact verification.
- `reports/work/m4c-release-bundle-sign.log` — signing command log (no secret output).
- `reports/work/m4c-release-bundle-gpgv-verify.log` — detached-signature verification.
- `reports/work/m4c-release-bundle-sha256sums-verify.log` — 9/9 checksum verification.

Relevant command forms (passphrase path/content not reproduced):

```bash
# source asset
tar --sort=name --owner=0 --group=0 --numeric-owner -C <T67b> -cf - repo | zstd -T0 -3 -q -o <asset>

# checksum + project signature
( cd release-bundle && sha256sum ../ubuntu-24.04-live-server-loong64.iso ... ) > SHA256SUMS
GNUPGHOME=<temporary-keyring-copy> gpg --batch --no-tty --pinentry-mode loopback \
  --passphrase-file <T62-passphrase-file> --local-user 03F7...D60B --digest-algo SHA512 \
  --detach-sign --armor --output SHA256SUMS.asc SHA256SUMS

# verification
gpgv --keyring ./release-keyring.gpg SHA256SUMS.asc SHA256SUMS
sha256sum -c SHA256SUMS
```

## 6. Next steps / remaining items

- **Host QEMU acceptance remains pending.** The attempt-3 host run was not executed; the existing command remains `scripts/test/m4c-release-qemu-host.sh`, with defaults targeting `/home/m1-vm/m4c-release-attempt3`.
- **Production signing/key distribution:** the current key is a local project key in `.secrets` and is not production-hardened. For a production release, use a documented key ceremony and hardware token/HSM/offline key, define custody/rotation/revocation, publish the public key/fingerprint through a trusted independent channel, and sign release metadata from the controlled environment. Consider separate source/artifact signing keys and reproducible-build evidence.
- **Official-status items remain out of scope:** Canonical/Ubuntu official signing, Secure Boot, interactive installer UI, and official archive acceptance are not supplied by T68. The bundle notice and report explicitly state this.
- The source-repo asset is delivered separately alongside the ISO, not embedded; delivery instruction should keep it next to the ISO and verify it with `SHA256SUMS`.

No attempt-4 tree was created. No official Ubuntu, Secure Boot, or installer-UI claim is made.
