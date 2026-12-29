# M3 T67b — source-enabled release APT repository copy and signed metadata

Date: 2026-12-28 (T67b window ~01:43–01:55 +08:00)
Owner: `m2-deps-build` (subagent of `lead`)
Workspace: `/data/dsh/ubuntu-loongarch64`
Scope: **T67b only, build-host only.** Add Debian/Ubuntu `Sources` metadata and
source pool files to a new copy of the T62 signed repository, re-sign the new
metadata with the T62 project key, and validate it with host apt tooling.

**Status:** complete for the requested build-host repository scope: all 82
inventory rows resolved to **81 unique source/version pairs**; 257 source pool
files (81 `.dsc` + 176 referenced files, including 25 `.asc` signatures) staged;
`Sources`/`Sources.gz`, `Release`/`InRelease`/`Release.gpg`, and `SHA256SUMS`
generated and verified. **No source is missing** for the 82-row inventory.
This is **not** a complete M3 release claim: T62/T64/T63 trees were not edited,
no full release/ISO/rootfs integration was done, no guest/QEMU test was run,
and the repository is a synthetic single-component `main` archive signed by the
local T62 project key, not an official Canonical repository.

No git commits, no docs/README edits, no host package installs, no
SSH/BMC/kexec, and no host QEMU. T67 `qa-dpkg` produced no artifacts/report and
was not used or waited for.

## 1. Source coverage and missing list

Input: `reports/work/m3-sources-inventory.tsv` (82 rows).

- **Resolved records: 82/82** (including the 7 T67 misses).
- **Canonical source/version pairs: 81** (one duplicate input: `util-linux`
  appears once unparenthesized with version `2.39.3-9ubuntu6.7` and once as
  `util-linux (2.39.3-9ubuntu6.7)` with binary version
  `1:2.39.3-9ubuntu6.7`; both map to the same dsc/source version and appear as
  one `Sources` stanza).
- **Missing sources: 0.** `reports/work/m3-sources-missing.tsv` is header-only.
- All 81 selected `.dsc` files parsed successfully; all 257 referenced source
  files exist and match the `.dsc` `Files` sizes and `Checksums-Sha256`
  (also re-checked against the generated `Sources` index). No file is
  fabricated or downloaded from outside the local workspace.

### T67 misses resolved

| T67 inventory source / version | Resolved canonical source / version | Local `.dsc` | Resolution |
|---|---|---|---|
| `db5.3` / `5.3.28+dfsg2-7` | `db5.3` / `5.3.28+dfsg2-7` | `data/raw/w3/db5.3/db5.3_5.3.28+dfsg2-7.dsc` | dsc is clearsigned; `python-debian` parsed its Source/Version; the dsc was present |
| `gcc-14` / `14.2.0-4ubuntu2~24.04.2` | `gcc-14` / `14.2.0-4ubuntu2~24.04.2` | `data/raw/w2/gcc-14_14.2.0-4ubuntu2~24.04.2.dsc` | found under bounded `data/raw/w2` search |
| `glibc` / `2.39-0ubuntu8.14` | `glibc` / `2.39-0ubuntu8.14` | `data/raw/w2/glibc_2.39-0ubuntu8.14.dsc` | found under `data/raw/w2` |
| `gmp` / `2:6.3.0+dfsg-2ubuntu6.1` | `gmp` / `2:6.3.0+dfsg-2ubuntu6.1` | `data/raw/w2/target-libs/gmp_6.3.0+dfsg-2ubuntu6.1.dsc` | source version includes epoch; found under `data/raw/w2/target-libs` |
| `lvm2 (2.03.16-3ubuntu3.2)` / `2:1.02.185-3ubuntu3.2` | `lvm2` / `2.03.16-3ubuntu3.2` | `data/raw/w3/lvm2/lvm2_2.03.16-3ubuntu3.2.dsc` | normalized parenthesized `Source`; binary version differs (library epoch) from source version |
| `util-linux (2.39.3-9ubuntu6.7)` / `1:2.39.3-9ubuntu6.7` | `util-linux` / `2.39.3-9ubuntu6.7` | `data/raw/w3/util-linux/util-linux_2.39.3-9ubuntu6.7.dsc` | normalized parenthesized `Source`; duplicate of the plain `util-linux` row for Sources |
| `zlib` / `1:1.3.dfsg-3.1ubuntu2.3` | `zlib` / `1:1.3.dfsg-3.1ubuntu2.3` | `data/raw/w2/target-libs/zlib_1.3.dfsg-3.1ubuntu2.3.dsc` | source version includes epoch; found under `data/raw/w2/target-libs` |

The bounded search parsed 114 candidate `.dsc` files from:
`data/raw/w3` (depth ≤3), `data/raw/w2` (depth ≤2; added because the four
base sources were not in the directories named in the brief),
`data/raw/work/buildfarm/sources` (depth ≤2), and `data/processed/w3-build`
(depth ≤2). No full recursive `data/raw` scan was performed. Evidence:
`reports/work/m3-sources-resolution.tsv` (82 resolution rows with input and
canonical fields) and `reports/work/m3-sources-pool-files.tsv` (257 files).

### Source pool composition

- 257 files, **328,404,317 bytes (313.2 MiB)**:
  - 81 `.dsc`
  - 69 `.orig` tarballs
  - 68 `.debian` tarballs
  - 14 other dsc-referenced files (native/upstream files)
  - 25 `.asc` signatures (copied because the `.dsc` `Files` lists them)
- Pool path convention: `pool/main/<prefix>/<source>/` with Debian/Ubuntu
  prefix rule (`lib*` → `lib` + next character, otherwise first character).
  80/81 directories match `data/raw/ubuntu/noble_main_Sources.gz`. The
  exception, `libmicrohttpd`, is in Ubuntu `noble_universe_Sources.gz`
  (`pool/universe/libm/libmicrohttpd`); this synthetic repo keeps all T62
  content in `Components: main`, so its files and `Directory` are under
  `pool/main/libm/libmicrohttpd` (same single-component convention as T62).

## 2. New repository paths and sizes

New tree (T62 original preserved):

`data/processed/ubuntu-noble-loong64-apt-repo-release/`

- Canonical repository root: `...-release/repo/` (same `repo/` layout as T62,
  so `prepare-release-full.sh`-style consumers can use `T62_REPO=$OUTROOT` and
  `APT_REPO_DIR=$OUTROOT/repo`).
- Top-level read-only convenience symlinks exist so the literal path
  `...-release/dists/noble/main/source/Sources` also resolves:
  `dists -> repo/dists`, `pool -> repo/pool`.
- Public keys at outer root: archive keyring `.gpg`/`.asc`, fingerprint
  `03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`, and the T62 unrelated-key test
  files; private key is **not** in the repo (remains in gitignored `.secrets`).
- `SHA256SUMS` at outer root (411 entries: 140 debs + 257 source files + 7
  dist files + 6 key files + `signature-verify.log`), copied to
  `reports/work/m3-sources-repo-files.sha256`.

Sizes:

| Path | Size / content |
|---|---|
| `...-release` | 360M (apparent 375,583,740 bytes) |
| `...-release/repo` | 360M |
| `...-release/repo/pool` | 360M: 140 copied T62 `.deb` files (~46M source T62 repo) + 257 source files (313.2 MiB) |
| `...-release/repo/dists` | 600K |
| `...-release/repo/dists/noble/main/source` | 332K: `Sources` + `Sources.gz` |
| `Sources` | 256,081 bytes, 81 stanzas |
| `Sources.gz` | 75,006 bytes |
| `Packages` / `Packages.gz` | 182,986 / 60,649 bytes — byte-identical copies of T62 |
| `Release` / `InRelease` / `Release.gpg` | 2,010 / 2,892 / 833 bytes |

## 3. Metadata and signature verification

### Release metadata

`...-release/repo/dists/noble/Release` fields:

```text
Origin: Ubuntu
Label: Ubuntu 24.04 LTS loong64
Suite: noble
Codename: noble
Architectures: loong64
Components: main
Description: Ubuntu 24.04 LTS loong64 APT archive
Date: Sun, 27 Dec 2026 17:52:53 +0000
```

No `local` in the Description; no internal M1–M4/Txx/m2-systemd/m4-live etc.
tokens in `Release` or `InRelease` headers. `scripts/release/check-apt-release-metadata.sh`
was run for **both** `Release` and `InRelease` (with `APT_REPO_DIR` overridden
to the new `repo/`), both returned `RELEASE_APT_METADATA_OK`; log:
`reports/work/m3-sources-metadata-check.log`.

`Release` has all four checksum blocks (`MD5Sum`, `SHA1`, `SHA256`, `SHA512`),
each covering `main/binary-loong64/Packages`, `.../Packages.gz`,
`main/source/Sources`, and `main/source/Sources.gz`. Internal verification
recomputed sizes/hashes and passed; the new outer `SHA256SUMS` also verifies
(411/411).

### Signatures

- Signed with T62 project key fingerprint
  **`03F7A2D8763E521CF0ACC5626F7C350D82B3D60B`** (RSA4096; private key in
  `.secrets/ubuntu-noble-loong64-archive-gnupg`, not copied; passphrase content
  never logged).
- `InRelease` clearsign and `Release.gpg` armored detached signature both
  verified by `gpgv --keyring <new-root>/ubuntu-noble-loong64-archive-keyring.gpg`;
  both report `Good signature`. Log:
  `...-release/signature-verify.log` (also included in new `SHA256SUMS`).
- **Key-trust residual:** this is the local T62 signing key, whose UID still
  reads `Ubuntu 24.04 LTS loong64 Local Archive Signing Key
  <local-archive@loong64.invalid>`. It is trusted only because clients are
  given the copied public keyring; it is not a Canonical/Ubuntu archive signing
  key. Formal fields/labels do not make this an official Ubuntu repository.

### Source and inner-index integrity

`reports/work/m3-sources-integrity.log` (generated by
`scripts/test/m3-verify-sources-repo.py`) confirms:

- 81 `Sources` stanzas exactly match the 81 unique resolved source/version
  pairs; each `Directory` equals its pool path; each `Files`/`Checksums-Sha256`
  entry matches on-disk size and MD5/SHA256; **257/257** files verified.
- `Sources.gz` decompresses byte-identical to `Sources`.
- All 140 copied `.deb` files are byte-identical to the T62 originals
  (`t62_debs == new_debs`); `Packages` and `Packages.gz` are unchanged.
- Pool total is 397 files = 140 debs + 257 source files; 81 `.dsc` files.
- `dpkg-scansources` independently parses the pool as 81 stanzas
  (`m3-sources-dpkg-scansources.log`).
- T62 original preservation: `sha256sum -c SHA256SUMS` in the T62 root passes
  **152/152** entries (`m3-sources-t62-preserved.log`). T62/T64/T63 were not
  edited.

## 4. Build-host apt consumability test

Tested on the build host only, in a fresh temporary apt state root (no host
`apt` config/list/cache touched, no package installed, no QEMU/guest):

- `apt-get update` using
  `deb [signed-by=<new keyring>] file:<new-repo> noble main` and `deb-src ...`:
  **rc=0**, fetched `InRelease [2892 B]`, `main/source/Sources [75.0 kB]`, and
  `main/loong64/Packages [60.6 kB]`.
- `apt-cache showsrc` for `acl`, `db5.3`, `gmp`, `lvm2`, `util-linux`, `zlib`
  returned the expected `Package`/`Version`/`Directory` (covering normal,
  clearsigned-dsc, epoch, and parenthesized-Source cases).
- `apt-get source --download-only` succeeded for **acl, db5.3 (signed dsc),
  gmp (epoch), lvm2 (binary/source version mismatch), util-linux
  (parenthesized Source)** in the temporary state root.
- Full `apt-get source acl` (including `dpkg-source` extraction into a temp
  directory) also succeeded; `acl-2.3.2` was extracted.
- A separate quick temp-state `apt-get update` using the top-level
  `...-release` path (through the `dists`/`pool` convenience symlinks) also
  fetched InRelease/Sources/Packages successfully; the canonical tested apt
  root remains `...-release/repo`.
- Logs: `m3-sources-apt-update.log`, `m3-sources-apt-showsrc.log`,
  `m3-sources-apt-source.log`, `m3-sources-apt-source-extract.log`;
  runner: `scripts/test/m3-verify-sources-repo.sh`.

**Limits:** no guest/rootfs/QEMU/in-target `apt-get source` test was run
(test host is OFF; T67 `qa-dpkg` has no artifacts to test here); no network
HTTP mirror test (only local `file:` repository); only the five listed source
packages were downloaded and only `acl` was extracted; all 81 are covered by
the on-disk index/checksum validation. Large sources (`gcc-14`, `glibc`, etc.)
were not download-tested.

## 5. Commands, scripts, logs

Run from `/data/dsh/ubuntu-loongarch64`:

```sh
python3 scripts/test/m3-resolve-sources.py
bash scripts/test/m3-build-sources-repo.sh
bash scripts/test/m3-verify-sources-repo.sh
```

New scripts (untracked; no git commits):

- `scripts/test/m3-resolve-sources.py` — bounded `.dsc` discovery, Source/Version
  normalization, per-file validation, emits the resolution/files/missing TSVs.
- `scripts/test/m3-build-sources-repo.sh` — copies T62 repo into the new tree,
  stages source pool files, builds `Sources`/`Sources.gz` via
  `apt-ftparchive sources`, generates formal `Release`, signs `InRelease` and
  `Release.gpg`, runs gpgv/metadata/integrity checks, emits `SHA256SUMS`.
- `scripts/test/m3-verify-sources-repo.py` — internal Sources/pool/Release/
  binary-preservation integrity checks.
- `scripts/test/m3-verify-sources-repo.sh` — T62/T62-manifest preservation,
  `dpkg-scansources`, temp-apt update/showsrc/source/extract tests.

Evidence files:

- `reports/work/m3-sources-resolution.tsv` (82 rows), `m3-sources-missing.tsv`
  (header only), `m3-sources-pool-files.tsv` (257 files), `m3-sources-inventory.tsv`
  (T67 input, unchanged), `m3-sources-repo-files.sha256`.
- Build/verification logs: `m3-sources-repo-build.log`,
  `m3-sources-metadata-check.log`, `m3-sources-integrity.log`,
  `m3-sources-verify.log`, `m3-sources-apt-update.log`,
  `m3-sources-apt-showsrc.log`, `m3-sources-apt-source.log`,
  `m3-sources-apt-source-extract.log`, `m3-sources-apt-ftparchive-sources.log`,
  `m3-sources-dpkg-scansources.log`, `m3-sources-t62-preserved.log`,
  `m3-sources-manifest-verify.log`.
- New repo: `data/processed/ubuntu-noble-loong64-apt-repo-release` (path and
  sizes above). T62 original:
  `data/processed/ubuntu-noble-loong64-apt-repo` — unchanged, manifest verified.

## 6. Residual blockers / limitations

1. **Not full M3/official release.** The new tree is a source-enabled copy of
   T62; `data/processed/release-final*`, T64 final tree, T63 artifacts, rootfs
   and ISO were not updated/tested. No guest/QEMU or network-mirror test.
   T67 QA produced no report/artifacts and was not used.
2. **Key trust.** Local T62 project key only; copied public keyring is the sole
   trust anchor; UID contains "Local Archive Signing Key"; no Canonical archive
   key chain or key-rotation policy. Private key/passphrase remain in
   gitignored `.secrets` and are required to re-sign.
3. **Upstream source signatures not validated.** The `.dsc` files are signed
   upstream, but validation with host
   `/usr/share/keyrings/ubuntu-archive-keyring.gpg` failed (0/81); signers
   (e.g. acl `568BF22A66337CBFC9A6B9B72C83DBC8E9BD0E37`, db5.3
   `76B534B2E99007E0`) are not in the host's dated keyring. `.asc` files are
   copied because the dsc lists them, but no upstream signature/keyring trust
   was established. Release integrity rests on the local project-key signature
   and `Sources` checksums over the copied files.
4. **Reproducibility / clean build.** No source package was rebuilt; binaries
   are the existing T62 outputs and sources are packaging sources copied from
   local workspace (including `data/raw/w2` base sources). `Release` uses the
   build timestamp; GPG signatures carry timestamps; `Sources.gz` is generated
   with default gzip timestamp handling and no pinned `SOURCE_DATE_EPOCH`;
   `SHA256SUMS` includes generated logs. Re-running the builder will not be
   bit-identical unless timestamps/determinism are addressed.
5. **Synthetic component layout.** All content is `Components: main`; the
   source `libmicrohttpd` is from Ubuntu universe but is stored under
   `pool/main/libm` (T62 binary repo uses the same synthetic convention).
   A strict Ubuntu archive fidelity claim would need component splitting and
   archive-key trust.
6. **Inventory dependence / scope of bounded search.** Resolution starts from
   the T67 82-row inventory; its 7 misses required `data/raw/w2` (including
   `data/raw/w2/target-libs`), which was outside the directories named in the
   brief. The resolver script now includes bounded `data/raw/w2` globs. A new
   source outside those bounded locations would need an extension, not a full
   recursive `data/raw` scan.
7. **Host tool dependencies.** Builder/verifier use host `python3-debian`,
   `apt-ftparchive`, `apt-get`/`apt-cache`, `dpkg-scansources`, `dpkg-source`,
   `gpg`, `gpgv`, `gzip`; they are present here but not installed by this task.

## 7. Next steps for lead / integration

- To use the new repo in release tooling, point both paths:
  `T62_REPO=$REPO/data/processed/ubuntu-noble-loong64-apt-repo-release` and
  `APT_REPO_DIR=$T62_REPO/repo` (or set `T62_ROOT`/environment appropriately);
  `release-profile.env` and related scripts currently still default to the
  original T62 paths and were intentionally not edited here.
- Preserve T62 original and T64 final tree per task; copy/verify the new tree
  into the release flow only after lead review.
- If strict/complete M3 is required: split Ubuntu components
  (`main`/`universe`), validate upstream dsc/`.asc` signatures with a current
  trusted Ubuntu keyring, define deterministic rebuild/signing
  (`SOURCE_DATE_EPOCH`, gzip determinism, reproducible Release/signatures),
  and run guest/rootfs `apt`/`apt-get source` tests when the test host is
  available. Until then this remains a build-host-verified source-enabled
  repository copy for the T62 binary closure, with 81 unique sources (82
  inventory rows) and no source gaps.
