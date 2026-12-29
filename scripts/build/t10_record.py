#!/usr/bin/env python3
"""T10: record already-built binutils/libseccomp loong64 artifacts.

Reads the read-only inputs in ``manifests/buildfarm-t10-inputs.yaml``, verifies
the owners' SHA256 lists, creates provenance records (``provenance.py`` data
model), stages the target-architecture ``.deb`` files and generates/verifies a
local unsigned APT repository (``local_repo.py``), writes the evidence overlay
``manifests/buildfarm-evidence.yaml`` and refreshes the queue seed/runtime
state with ``gen_manifests.py`` and ``build_queue.py``.

It never builds anything, never installs host packages and never modifies the
source artifact directories.  All outputs go to git-ignored locations under
``data/raw/work/buildfarm/`` or to small ``reports/work/buildfarm-t10-*`` files.
"""
from __future__ import annotations

import argparse
import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import buildfarm_common as common  # noqa: E402
import build_queue  # noqa: E402
import local_repo  # noqa: E402
import provenance  # noqa: E402

T10_SCHEMA = "buildfarm-t10-inputs/v1"
EVIDENCE_SCHEMA = "buildfarm-evidence/v1"
REPORT_DIR = common.REPORT_DIR


def parse_sha256sum(path: Path) -> list[tuple[str, str]]:
    out: list[tuple[str, str]] = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) != 2:
            raise ValueError(f"malformed sha256sum line in {path}: {line!r}")
        out.append((parts[0], parts[1]))
    return out


def artifact_type(name: str) -> str:
    suffix = Path(name).suffix
    return {
        ".deb": "deb",
        ".ddeb": "ddeb",
        ".changes": "changes",
        ".buildinfo": "buildinfo",
    }.get(suffix, suffix.lstrip(".") or "file")


def deb_meta(path: Path) -> dict:
    if path.suffix not in (".deb", ".ddeb"):
        return {}
    try:
        control = local_repo.read_control(path)
    except Exception as exc:  # noqa: BLE001 - report, don't hide
        return {"control_error": str(exc)}
    return {
        "package": control.get("Package", ""),
        "version": control.get("Version", ""),
        "architecture": control.get("Architecture", ""),
        "source": control.get("Source", control.get("Package", "")).split(" ")[0],
    }


def verify_checksums(artifact_dir: Path, checksum_file: Path) -> dict:
    entries = parse_sha256sum(checksum_file)
    files: list[dict] = []
    missing: list[str] = []
    mismatched: list[str] = []
    for digest, name in entries:
        p = artifact_dir / name
        rec = {"name": name, "expected_sha256": digest, "path": common.rel_path(p)}
        if not p.is_file():
            rec["ok"] = False
            rec["error"] = "missing"
            missing.append(name)
        else:
            actual = common.sha256_file(p)
            rec["sha256"] = actual
            rec["size"] = p.stat().st_size
            rec["ok"] = actual == digest
            if not rec["ok"]:
                mismatched.append(name)
        files.append(rec)
    listed = {name for _, name in entries}
    present: list[Path] = []
    for pattern in ("*.deb", "*.ddeb"):
        present.extend(sorted(artifact_dir.glob(pattern)))
    unlisted = [p.name for p in present if p.name not in listed]
    return {
        "checksum_file": common.rel_path(checksum_file),
        "files": files,
        "missing": missing,
        "mismatched": mismatched,
        "unlisted_binary_packages": unlisted,
        "summary": {
            "listed": len(entries),
            "verified": sum(1 for f in files if f.get("ok")),
            "missing": len(missing),
            "mismatched": len(mismatched),
            "unlisted_binary_packages": len(unlisted),
        },
    }


def process_entry(entry: dict, pins_path: Path, work_dir: Path) -> dict:
    source = entry["source"]
    version = entry["version"]
    pins = common.load_pins(pins_path)
    pin = common.find_pin(pins, source, version)
    source_dir = Path(entry["source_dir"])
    artifact_dir = Path(entry["artifact_dir"])
    checksum_file = Path(entry["checksum_file"])

    checksum_result = verify_checksums(artifact_dir, checksum_file)
    if (
        checksum_result["missing"]
        or checksum_result["mismatched"]
        or checksum_result["unlisted_binary_packages"]
    ):
        raise RuntimeError(
            f"{source}: artifact checksum verification failed: "
            f"missing={checksum_result['missing']} "
            f"mismatched={checksum_result['mismatched']} "
            f"unlisted={checksum_result['unlisted_binary_packages']}"
        )
    src_issues = common.verify_source_dir(pin, source_dir)
    if src_issues:
        raise RuntimeError(f"{source}: pinned source verification failed: {src_issues}")

    build_id = f"t10-{common.sanitize_id(source)}-{common.sanitize_id(version)}"
    prov_path = work_dir / "provenance" / f"{build_id}.json"
    record = provenance.new_record(
        build_id,
        pins_path,
        source,
        version,
        source_dir,
        entry.get("host_role", "unknown"),
    )
    for cmd in entry.get("commands", []):
        provenance.add_command(
            record,
            list(cmd["argv"]),
            cmd["log"],
            int(cmd.get("exit_code", 0)),
            cmd.get("started_at"),
            cmd.get("finished_at"),
            env=cmd.get("env"),
            cwd=cmd.get("cwd"),
        )
    for log in entry.get("extra_logs", []) or []:
        provenance.add_log(record, log)

    artifact_paths: list[Path] = []
    artifact_records: list[dict] = []
    names = [name for _, name in parse_sha256sum(checksum_file)]
    names += list(entry.get("extra_artifacts") or [])
    seen: set[str] = set()
    for name in names:
        p = Path(name) if "/" in name else artifact_dir / name
        if not p.is_file():
            raise RuntimeError(f"{source}: artifact not found: {p}")
        if p.name in seen:
            continue
        seen.add(p.name)
        meta = deb_meta(p)
        provenance.add_artifact(
            record, p, kind=artifact_type(p.name), package=meta.get("package") or None
        )
        artifact_paths.append(p)
        artifact_records.append(
            {
                "path": common.rel_path(p),
                "name": p.name,
                "type": artifact_type(p.name),
                "sha256": common.sha256_file(p),
                "size": p.stat().st_size,
                **meta,
            }
        )

    provenance.set_result(record, "succeeded", "L1")
    common.dump_json(record, prov_path)
    issues = provenance.verify_record(record)
    if issues:
        raise RuntimeError(f"{source}: provenance verification failed: {issues}")

    evidence = {
        "source": source,
        "version": version,
        "build_state": "succeeded",
        "compatibility_level": "L1",
        "blocked_reason": "",
        "attempts": int(entry.get("attempts", 0)),
        "provenance": common.rel_path(prov_path),
        "logs": [common.rel_path(cmd["log"]) for cmd in entry.get("commands", [])]
        + [common.rel_path(log) for log in entry.get("extra_logs", []) or []],
        "artifacts": [common.rel_path(p) for p in artifact_paths],
        "verification_evidence": list(entry.get("verification_evidence", []) or []),
        "notes": entry.get("notes", ""),
    }
    return {
        "source": source,
        "version": version,
        "checksum_result": checksum_result,
        "provenance_path": prov_path,
        "provenance_verify": {
            "ok": not issues,
            "issues": issues,
            "commands": len(record["commands"]),
            "logs": len(record["logs"]),
            "artifacts": len(record["artifacts"]),
            "result": record["result"],
        },
        "artifact_records": artifact_records,
        "evidence": evidence,
    }


def run_tool(argv: list[str]) -> dict:
    proc = subprocess.run(
        argv,
        cwd=str(common.REPO_ROOT),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )
    return {
        "argv": argv[1:],
        "exit_code": proc.returncode,
        "stdout_tail": proc.stdout[-800:],
        "stderr_tail": proc.stderr[-800:],
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", default=str(common.MANIFEST_DIR / "buildfarm-t10-inputs.yaml"))
    parser.add_argument("--pins", default=str(common.DEFAULT_PINS))
    parser.add_argument("--work-dir", default=str(common.WORK_DIR))
    parser.add_argument("--debs-dir", default=str(common.WORK_DIR / "t10-debs"))
    parser.add_argument("--repo-dir", default=str(common.WORK_DIR / "repo-t10"))
    parser.add_argument(
        "--evidence-out", default=str(common.MANIFEST_DIR / "buildfarm-evidence.yaml")
    )
    parser.add_argument("--skip-queue-refresh", action="store_true")
    args = parser.parse_args(argv)

    work_dir = common.ensure_under(args.work_dir, common.WORK_DIR)
    debs_dir = common.ensure_under(args.debs_dir, work_dir)
    repo_dir = common.ensure_under(args.repo_dir, work_dir)
    config_path = Path(args.config)
    pins_path = Path(args.pins)

    try:
        config = common.load_yaml(config_path)
    except (OSError, ValueError, RuntimeError) as exc:
        print(f"error: cannot load config: {exc}", file=sys.stderr)
        return 2
    if not isinstance(config, dict) or config.get("schema") != T10_SCHEMA:
        print(f"error: {config_path}: not a {T10_SCHEMA} manifest", file=sys.stderr)
        return 2

    results: list[dict] = []
    errors: list[str] = []
    for entry in config.get("entries", []):
        try:
            results.append(process_entry(entry, pins_path, work_dir))
        except (OSError, ValueError, KeyError, RuntimeError) as exc:
            errors.append(f"{entry.get('source', '?')}: {exc}")
    if errors:
        print(json.dumps({"ok": False, "errors": errors}, indent=2, ensure_ascii=False), file=sys.stderr)
        return 2

    # Evidence overlay (consumed by gen_manifests.py queue).
    evidence_doc = {
        "schema": EVIDENCE_SCHEMA,
        "metadata": {
            "task": "T10",
            "generated_at": common.iso_now(),
            "inputs_manifest": common.rel_path(config_path),
            "inputs_sha256": common.sha256_file(config_path),
            "note": (
                "Real artifact evidence backfill. L1 only (loong64 .deb produced); "
                "no L2/L3 evidence. Provenance records and artifacts live under "
                "git-ignored paths."
            ),
        },
        "entries": [r["evidence"] for r in results],
    }
    common.dump_yaml(
        evidence_doc,
        args.evidence_out,
        header=(
            "# Generated by scripts/build/t10_record.py from real build artifacts.\n"
            "# Do not hand-edit; regenerate with t10_record.py.\n"
        ),
    )

    # Stage target-architecture .deb files (symlinks) for the local repository.
    if debs_dir.exists():
        common.safe_rmtree(debs_dir, work_dir)
    debs_dir.mkdir(parents=True, exist_ok=True)
    staged: list[str] = []
    for r in results:
        for rec in r["artifact_records"]:
            if rec["type"] != "deb":
                continue
            src = common.REPO_ROOT / rec["path"]
            dest = debs_dir / src.name
            if dest.exists():
                raise RuntimeError(f"duplicate staged deb name: {dest.name}")
            os.symlink(src, dest)
            staged.append(common.rel_path(dest))

    cfg = local_repo.load_config(common.DEFAULT_LOCAL_REPO_CONFIG)
    if repo_dir.exists():
        common.safe_rmtree(repo_dir, work_dir)
    repo_plan = local_repo.generate(cfg, debs_dir, repo_dir, None, False, False)
    repo_issues = local_repo.verify_repo(cfg, repo_dir)

    foreign_source = common.REPO_ROOT / "data/raw/debs"
    foreign_plan = local_repo.generate(
        cfg,
        foreign_source,
        work_dir / "repo-foreign-dryrun",
        None,
        True,
        True,
    )

    # Reports.
    artifacts_report = {
        "schema": "buildfarm-t10-artifacts-verify/v1",
        "generated_at": common.iso_now(),
        "entries": [
            {
                "source": r["source"],
                "version": r["version"],
                **r["checksum_result"],
                "artifacts": r["artifact_records"],
            }
            for r in results
        ],
        "summary": {
            "packages": len(results),
            "checksum_files": sum(len(r["checksum_result"]["files"]) for r in results),
            "verified": sum(r["checksum_result"]["summary"]["verified"] for r in results),
            "missing": sum(r["checksum_result"]["summary"]["missing"] for r in results),
            "mismatched": sum(r["checksum_result"]["summary"]["mismatched"] for r in results),
        },
    }
    common.dump_json(artifacts_report, REPORT_DIR / "buildfarm-t10-artifacts-verify.json")

    provenance_report = {
        "schema": "buildfarm-t10-provenance-verify/v1",
        "generated_at": common.iso_now(),
        "records": [
            {
                "source": r["source"],
                "version": r["version"],
                "record": common.rel_path(r["provenance_path"]),
                **r["provenance_verify"],
            }
            for r in results
        ],
        "ok": all(r["provenance_verify"]["ok"] for r in results),
    }
    common.dump_json(provenance_report, REPORT_DIR / "buildfarm-t10-provenance-verify.json")

    repo_report = {
        "schema": "buildfarm-t10-repo-verify/v1",
        "generated_at": common.iso_now(),
        "config": common.rel_path(common.DEFAULT_LOCAL_REPO_CONFIG),
        "repo": common.rel_path(repo_dir),
        "debs_dir": common.rel_path(debs_dir),
        "staged_debs": len(staged),
        "indexed_packages": len(repo_plan.get("packages", [])),
        "packages": [
            {
                "package": p["package"],
                "version": p["version"],
                "architecture": p["architecture"],
                "filename": p["filename"],
                "sha256": p["sha256"],
                "size": p["size"],
            }
            for p in repo_plan.get("packages", [])
        ],
        "skipped_foreign_arch": repo_plan.get("skipped_foreign_arch", []),
        "signing": repo_plan.get("signing"),
        "warnings": repo_plan.get("warnings", []),
        "verify": {"ok": not repo_issues, "issues": repo_issues},
        "foreign_arch_check": {
            "source": common.rel_path(foreign_source),
            "dry_run": True,
            "indexed": len(foreign_plan.get("packages", [])),
            "skipped": foreign_plan.get("skipped_foreign_arch", []),
        },
    }
    common.dump_json(repo_report, REPORT_DIR / "buildfarm-t10-repo-verify.json")

    # Queue refresh: seed (with evidence overlay) then runtime queue.
    queue_steps: list[dict] = []
    queue_summary = None
    if not args.skip_queue_refresh:
        steps = [
            [sys.executable, "scripts/build/gen_manifests.py", "queue"],
            [sys.executable, "scripts/build/build_queue.py", "init", "--force"],
            [sys.executable, "scripts/build/build_queue.py", "validate"],
        ]
        for step in steps:
            result = run_tool(step)
            queue_steps.append(result)
            if result["exit_code"] != 0:
                print(
                    json.dumps({"ok": False, "queue_step_failed": result}, indent=2, ensure_ascii=False),
                    file=sys.stderr,
                )
                return 2
        queue = build_queue.load_queue(common.WORK_DIR / "queue" / "queue.json")
        queue_summary = build_queue._summary(queue)
        queue_summary["metadata"] = queue.get("metadata", {})
        common.dump_json(queue_summary, REPORT_DIR / "buildfarm-t10-queue-summary.json")

    # Human-readable summary.
    lines = [
        "# T10: real-artifact provenance and local repository (M1 preparation)",
        "",
        f"- generated_at: {common.iso_now()}",
        "- scope: evidence backfill only; no builds executed, no host packages installed",
        f"- inputs manifest: {common.rel_path(config_path)}",
        f"- evidence overlay: {common.rel_path(args.evidence_out)}",
        f"- local repository (unsigned, trusted=yes for M1 tests): {common.rel_path(repo_dir)}",
        f"- staged .deb files: {len(staged)}; indexed packages: {len(repo_plan.get('packages', []))}",
        f"- repository verify: {'PASS' if not repo_issues else 'FAIL'}",
        "",
        "## Packages",
        "",
        "| source | version | attempts | level | provenance | artifacts | checksum verify |",
        "|---|---|---:|---|---|---:|---|",
    ]
    for r in results:
        lines.append(
            f"| {r['source']} | {r['version']} | {r['evidence']['attempts']} | "
            f"{r['evidence']['compatibility_level']} | `{r['evidence']['provenance']}` | "
            f"{len(r['artifact_records'])} | "
            f"{r['checksum_result']['summary']['verified']}/{r['checksum_result']['summary']['listed']} OK |"
        )
    lines += [
        "",
        "## Repository contents",
        "",
    ]
    for p in repo_plan.get("packages", []):
        lines.append(f"- {p['package']} {p['version']} ({p['architecture']}): `{p['filename']}`")
    lines += [
        "",
        "## Foreign-architecture skip check (dry-run on data/raw/debs)",
        "",
        f"- indexed: {len(foreign_plan.get('packages', []))}",
        f"- skipped: {len(foreign_plan.get('skipped_foreign_arch', []))}",
    ]
    for s in foreign_plan.get("skipped_foreign_arch", []):
        lines.append(f"  - {s.get('package')} {s.get('version')} ({s.get('architecture')})")
    lines += [
        "",
        "## Verification commands",
        "",
        "```bash",
        "python3 scripts/build/t10_record.py",
        "python3 scripts/build/provenance.py verify --record <provenance.json>",
        "python3 scripts/build/local_repo.py verify --config manifests/buildfarm-local-repo.yaml \\",
        f"  --repo {common.rel_path(repo_dir)}",
        "python3 scripts/build/build_queue.py validate",
        "python3 scripts/build/build_queue.py summary",
        "```",
        "",
        "Notes: the repository is unsigned (M1 local tests only; `[trusted=yes]`);",
        "dbgsym `.ddeb` files are recorded in provenance but not indexed by",
        "`local_repo.py` (it indexes `*.deb` only). L1 means loong64 .deb produced;",
        "no L2/L3/L4 evidence is claimed.",
        "",
    ]
    common.atomic_write_text(REPORT_DIR / "buildfarm-t10-summary.md", "\n".join(lines))

    summary = {
        "ok": not repo_issues and all(r["provenance_verify"]["ok"] for r in results),
        "packages": [
            {
                "source": r["source"],
                "version": r["version"],
                "provenance": common.rel_path(r["provenance_path"]),
                "artifacts": len(r["artifact_records"]),
                "checksum_ok": r["checksum_result"]["summary"]["verified"],
            }
            for r in results
        ],
        "repo": common.rel_path(repo_dir),
        "indexed_packages": len(repo_plan.get("packages", [])),
        "repo_verify_ok": not repo_issues,
        "foreign_arch_skipped": len(foreign_plan.get("skipped_foreign_arch", [])),
        "evidence": common.rel_path(args.evidence_out),
        "reports": [
            common.rel_path(REPORT_DIR / name)
            for name in (
                "buildfarm-t10-artifacts-verify.json",
                "buildfarm-t10-provenance-verify.json",
                "buildfarm-t10-repo-verify.json",
                "buildfarm-t10-summary.md",
            )
        ]
        + ([common.rel_path(REPORT_DIR / "buildfarm-t10-queue-summary.json")] if queue_summary else []),
        "queue_steps": queue_steps,
    }
    common.json_stdout(summary)
    return 0 if summary["ok"] else 2


if __name__ == "__main__":
    raise SystemExit(main())
