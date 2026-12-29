# T70 / attempt-4 release bundle, source-repo asset, and project signature — report

**Status: complete locally on the build host. The attempt-4 release tree has a new project-signed `release-bundle/` whose source-repo asset carries the T69-clean `base-files` package. Attempt 3 and its T68 bundle are preserved and are not the final candidate. Host QEMU for attempt 4 remains pending because the test host is OFF. No official Ubuntu/Canonical signing, Secure Boot, or installer-UI claim is made.**

> **Community port disclaimer.** Internal community-port candidate. This is **not an official Ubuntu release** and makes no Canonical endorsement/support claim. The signature is a project/community signature, **not** a Canonical/Ubuntu signature.

## 1. Inputs and governed repo update

T70 built new repo copies from the preserved T62/T67b originals; originals were not modified:

- T70 binary repo (embedded in attempt-4 rootfs): `data/processed/ubuntu-noble-loong64-apt-repo-t70`
- T70 release repo (binary+source, used for source asset): `data/processed/ubuntu-noble-loong64-apt-repo-release-t70`

For both, `pool/main/b/base-files/base-files_13ubuntu10_loong64.deb` was replaced with the T69 clean package:

- Clean deb: `data/processed/m3-t69-clean/base-files/base-files_13ubuntu10_loong64.deb`
- SHA-256 `2c01360b1cc3fb25ede62f190b8cf4253cf9b9183e7feda2868f2713db9f7f6f`
- Version `13ubuntu10`; Installed-Size 423; `Depends: libc6 (>= 2.39), libcrypt1 (>= 1:4.4.10-10ubuntu3)`

Packages/Packages.gz and Release were regenerated; InRelease and Release.gpg were re-signed with the T62 project key. T70 binary repo has 140 package entries and a verified 152-entry top-level manifest; T70 release repo has 140 binary entries, 81 source packages, and a verified 411-entry top-level manifest. Source metadata is unchanged from T67b (`Sources` `2993a212...`, `Sources.gz` `63c7d91f...`; source package `dsc`/`tar.xz` unchanged). The T70 binary repo is binary-only and has no source pool; no source pool was added to the ISO/initrd.

- T70 release InRelease/Release hashes: `6b89d278...` / `910e82cb...`
- T70 binary InRelease/Release hashes: `6aeb87fa...` / `da3088a4...`
- Repo verification log: `reports/work/m4c-release-attempt4-repo-verify.log`
- T62 and T67b original manifests still verify: 411/411 and 152/152.

## 2. Attempt-4 bundle contents

Path: `data/processed/release-final/ubuntu-24.04-live-server-loong64/release-bundle/`

| File | Bytes | SHA-256 | Role |
|---|---:|---|---|
| `SHA256SUMS` | 912 | `c1bedf0ca1865811d88af6fae70264b1f1356210f4cfc927f0ca7cbe8e6e8b93` | signed checksum manifest |
| `SHA256SUMS.asc` | 833 | `25842aeaa174feee65282ccb8cc6c7ec5db0d56b224f62ef26fd256c5883baf1` | ASCII-armored detached signature |
| `SIGNING-NOTICE.txt` | 1124 | `d68b6e61f53c3a0888fd121b223f11ece3f7d4243c3eb77df04d76cff9ae848c` | community-signing / no-official notice |
| `release-keyring.gpg` | 1214 | `ec94361dabfca9cd5629944cc6ac89d0dd13b5d756820c9b75e920fc807421d7` | public binary keyring (same as T67b/T62) |
| `release-keyring.asc` | 1725 | `01d35f15fe5adb8d1e8b4e4df75de3ec30f11a42e532d5c4d4ed35c08d8800b3` | public ASCII keyring |
| `release-keyring.fingerprint` | 41 | `f854b8fd9e05412973e26b834b1f62edf4c5b08777562d194d9ad87b2eeb2a41` | expected fingerprint text |
| `ubuntu-24.04-live-server-loong64-source-repo.tar.zst` | 373,047,139 | `4dce8d9897da17aa184c126d6ff1659299282ec3844cfdc86806e09be6503b6d` | updated T70 release repo asset |

`SHA256SUMS` has 9 entries: attempt-4 ISO/ESP/initrd/target ESP (`../...`), source asset, signing notice, and public key/fingerprint files. It is signed in place by `SHA256SUMS.asc`; the signature itself is not listed.

- Attempt-4 core hashes in the signed list:
  - ISO `cfad5212fe3c8ae8caa98d01e391b806162097ce77a833c58ded953b6a8844d0`
  - ESP `1c0f6aea5afb5258209d56c0f12d197d16fd400087c4d4e962c27ba1ef1ed14e`
  - initrd `2b5ff43b688a7fea35feb7b2c8d15d8cdc8367b248b7d88118db461f501fad61`
  - target ESP `923a42f680d9d80e7b4872f031f5747a1dc9400034d3a71c1319b3d801bbfef7`
- Verification (from bundle directory):
  ```bash
  cd data/processed/release-final/ubuntu-24.04-live-server-loong64/release-bundle
  sha256sum -c SHA256SUMS
  gpgv --keyring ./release-keyring.gpg SHA256SUMS.asc SHA256SUMS
  ```
- `gpgv`: Good signature, fingerprint `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`; `sha256sum -c`: 9/9 OK.
- No secret-key material was included; signing used a temporary GPG home copy. The T62 keyring/passphrase were not copied into the bundle or logs. The private key is not present.

## 3. Attempt-4 source-repo asset

Created from T70 release repo with `repo/` as archive root (`repo/dists/noble/...`, `repo/pool/...`).

- 373,047,139 bytes (356 MiB); 634 members (404 regular files plus directories); 81 source packages; 140 binary debs.
- Extracted verification: 404/404 files match the T70 release repo subset; InRelease and Release.gpg both verify Good signature with the project key; extracted base-files pool/package SHA is clean `2c0136...`; `Sources`/`Sources.gz` hashes match `Release`; source package count 81.
- The T69 wrong `base-files` is absent from the asset. No internal task-label/project-test-service names appear in the archive member path scan; T67b top-level convenience symlinks/test keyring files are excluded.
- Source pool remains outside the ISO/initrd; attempt-4 rootfs embedded repo is the T70 binary-only repo.
- Logs: `reports/work/m4c-release-bundle-source-archive-list.txt`, `m4c-release-bundle-source-archive-verify.log`, `m4c-release-bundle-source-archive.sha256`.

## 4. Signature and key-trust notes

- Key: `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`, UID `Ubuntu 24.04 LTS loong64 Local Archive Signing Key <local-archive@loong64.invalid>`, local project key.
- Bundle `release-keyring.gpg`/`.asc` are identical to the T67b public keyring exports (hashes above).
- This is a self-asserted project/community key. A good `gpgv` result proves possession of the corresponding private key but does **not** establish Canonical/official status. Pin/distribute the fingerprint through an independent trusted channel before relying on it.
- Production signing still requires a key ceremony with hardware token/HSM/offline custody, documented key distribution/revocation, and independent publication of the fingerprint. Official Canonical signing/Secure Boot/installer UI remain out of scope.

## 5. Attempt-3 T68 preservation

Attempt 3 and its T68 bundle remain at:

- `data/processed/release-final-t64-attempt3/ubuntu-24.04-live-server-loong64/` including `release-bundle/` with old `SHA256SUMS` `661aab1c...` and `.asc` `5a31bf76...`
- `reports/work/m4c-release-attempt3/` with the old T64/T68 reports, manifests, old T68 logs, and relocated artifact/bundle manifests.

Attempt 3 is historical evidence and is **not** the final host candidate; its base-files defect is fixed only in attempt 4.

## 6. Host and remaining work

- Host QEMU for attempt 4 is pending; test host is OFF. Host script defaults now target `/home/m1-vm/m4c-release-attempt4` with local bundle/log names `...-attempt4...`; rerun command:
  ```bash
  scripts/test/m4c-release-qemu-host.sh
  ```
- T70 no-flag path tests were local-build-host only. T64 verify-mode local validation passed on attempt 4; host acceptance still pending.
- Full M3 clean closure remains incomplete; only clean base-files was adopted from T69. Official signing/Secure Boot/installer UI and full M3/M4 closure remain open.

No attempt-5 tree was created. No official Ubuntu release claim is made.
