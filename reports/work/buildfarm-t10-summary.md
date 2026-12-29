# T10: real-artifact provenance and local repository (M1 preparation)

- generated_at: 2026-12-26T15:02:04Z
- scope: evidence backfill only; no builds executed, no host packages installed
- inputs manifest: manifests/buildfarm-t10-inputs.yaml
- evidence overlay: manifests/buildfarm-evidence.yaml
- local repository (unsigned, trusted=yes for M1 tests): data/raw/work/buildfarm/repo-t10
- staged .deb files: 23; indexed packages: 23
- repository verify: PASS

## Packages

| source | version | attempts | level | provenance | artifacts | checksum verify |
|---|---|---:|---|---|---:|---|
| binutils | 2.42-4ubuntu2.12 | 4 | L1 | `data/raw/work/buildfarm/provenance/t10-binutils-2.42-4ubuntu2.12.json` | 22 | 20/20 OK |
| libseccomp | 2.5.5-1ubuntu3.1 | 2 | L1 | `data/raw/work/buildfarm/provenance/t10-libseccomp-2.5.5-1ubuntu3.1.json` | 7 | 7/7 OK |

## Repository contents

- binutils-common 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/binutils-common_2.42-4ubuntu2.12_loong64.deb`
- binutils-dev 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/binutils-dev_2.42-4ubuntu2.12_loong64.deb`
- binutils-doc 2.42-4ubuntu2.12 (all): `pool/main/b/binutils/binutils-doc_2.42-4ubuntu2.12_all.deb`
- binutils-for-build 2.42-4ubuntu2.12 (all): `pool/main/b/binutils/binutils-for-build_2.42-4ubuntu2.12_all.deb`
- binutils-for-host 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/binutils-for-host_2.42-4ubuntu2.12_loong64.deb`
- binutils-loongarch64-linux-gnu-dbg 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/binutils-loongarch64-linux-gnu-dbg_2.42-4ubuntu2.12_loong64.deb`
- binutils-loongarch64-linux-gnu 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/binutils-loongarch64-linux-gnu_2.42-4ubuntu2.12_loong64.deb`
- binutils-multiarch-dbg 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/binutils-multiarch-dbg_2.42-4ubuntu2.12_loong64.deb`
- binutils-multiarch-dev 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/binutils-multiarch-dev_2.42-4ubuntu2.12_loong64.deb`
- binutils-multiarch 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/binutils-multiarch_2.42-4ubuntu2.12_loong64.deb`
- binutils-source 2.42-4ubuntu2.12 (all): `pool/main/b/binutils/binutils-source_2.42-4ubuntu2.12_all.deb`
- binutils 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/binutils_2.42-4ubuntu2.12_loong64.deb`
- libbinutils-dbg 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/libbinutils-dbg_2.42-4ubuntu2.12_loong64.deb`
- libbinutils 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/libbinutils_2.42-4ubuntu2.12_loong64.deb`
- libctf-nobfd0-dbg 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/libctf-nobfd0-dbg_2.42-4ubuntu2.12_loong64.deb`
- libctf-nobfd0 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/libctf-nobfd0_2.42-4ubuntu2.12_loong64.deb`
- libctf0-dbg 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/libctf0-dbg_2.42-4ubuntu2.12_loong64.deb`
- libctf0 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/libctf0_2.42-4ubuntu2.12_loong64.deb`
- libseccomp-dev 2.5.5-1ubuntu3.1 (loong64): `pool/main/libs/libseccomp/libseccomp-dev_2.5.5-1ubuntu3.1_loong64.deb`
- libseccomp2 2.5.5-1ubuntu3.1 (loong64): `pool/main/libs/libseccomp/libseccomp2_2.5.5-1ubuntu3.1_loong64.deb`
- libsframe1-dbg 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/libsframe1-dbg_2.42-4ubuntu2.12_loong64.deb`
- libsframe1 2.42-4ubuntu2.12 (loong64): `pool/main/b/binutils/libsframe1_2.42-4ubuntu2.12_loong64.deb`
- seccomp 2.5.5-1ubuntu3.1 (loong64): `pool/main/libs/libseccomp/seccomp_2.5.5-1ubuntu3.1_loong64.deb`

## Foreign-architecture skip check (dry-run on data/raw/debs)

- indexed: 0
- skipped: 3
  - gcc-13-loongarch64-linux-gnu 13.3.0-6ubuntu2~24.04cross1 (amd64)
  - qemu-system-misc 1:8.2.2+ds-0ubuntu1 (amd64)
  - qemu-user-static 1:8.2.2+ds-0ubuntu1 (amd64)

## Verification commands

```bash
python3 scripts/build/t10_record.py
python3 scripts/build/provenance.py verify --record <provenance.json>
python3 scripts/build/local_repo.py verify --config manifests/buildfarm-local-repo.yaml \
  --repo data/raw/work/buildfarm/repo-t10
python3 scripts/build/build_queue.py validate
python3 scripts/build/build_queue.py summary
```

Notes: the repository is unsigned (M1 local tests only; `[trusted=yes]`);
dbgsym `.ddeb` files are recorded in provenance but not indexed by
`local_repo.py` (it indexes `*.deb` only). L1 means loong64 .deb produced;
no L2/L3/L4 evidence is claimed.
