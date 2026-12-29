# scripts/build — Noble Loong64 build-farm skeleton

> M1 preparation. See [docs/work/buildfarm.md](../../docs/work/buildfarm.md) for the full
> design, schemas, failure handling and traceability chain.
>
> No host packages were installed and no real build/chroot/container was executed in M0/M1-prep.

Quick start (from the repo root):

```bash
# regenerate pins / queue seed from the M0 index snapshot (local, read-only)
python3 scripts/build/gen_manifests.py pins
python3 scripts/build/gen_manifests.py queue

# fetch pinned sources (default is dry-run; --execute downloads into data/raw/work/buildfarm/)
python3 scripts/build/fetch_sources.py --dry-run --package hostname
python3 scripts/build/fetch_sources.py --execute --package hostname

# queue status (runtime state under data/raw/work/buildfarm/queue/queue.json)
python3 scripts/build/build_queue.py init --force
python3 scripts/build/build_queue.py validate
python3 scripts/build/build_queue.py summary
python3 scripts/build/build_queue.py next

# provenance for one build attempt
python3 scripts/build/provenance.py init --build-id <id> --source <name> --version <ver>
python3 scripts/build/provenance.py verify --record <prov.json>

# local APT repository (unsigned, M1 local tests only)
python3 scripts/build/local_repo.py generate --config manifests/buildfarm-local-repo.yaml \
  --debs-dir <dir> --out data/raw/work/buildfarm/repo --dry-run
python3 scripts/build/local_repo.py verify --config manifests/buildfarm-local-repo.yaml \
  --repo data/raw/work/buildfarm/repo

# plan one build (never runs the build in dry-run)
python3 scripts/build/build_one.py --queue data/raw/work/buildfarm/queue/queue.json \
  --id <queue-id> --mode cross --dry-run

# run the synthetic end-to-end dry-run suite (writes reports/work/buildfarm-*)
python3 scripts/build/dryrun_suite.py

# T10: record already-built real artifacts (binutils/libseccomp) without building:
# verifies checksum lists, writes provenance/evidence, builds the local repo,
# refreshes queue seed/runtime state and writes reports/work/buildfarm-t10-*
python3 scripts/build/t10_record.py
```

Rules:

- Mutable state only under `data/raw/work/buildfarm/` (git-ignored); reports only small files
  `reports/work/buildfarm-*` (< 256 KiB).
- No Debian binaries in the final rootfs/repository; only `loong64`/`all` `.deb` files are indexed.
- Templates in `scripts/build/templates/` are **unverified**; read their headers before M1 use.
