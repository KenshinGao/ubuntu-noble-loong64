#!/usr/bin/env python3
"""Manage the build queue / package status JSON (schema buildfarm-queue/v1).

Runtime queue state is stored under ``data/raw/work/buildfarm/`` (git-ignored).
The seed queue (``manifests/buildfarm-queue-seed.yaml``) is generated from
``manifests/build-priorities.yaml`` and the pinned versions.

States: pending, queued, running, succeeded, failed, blocked
Compatibility levels: L0, L1, L2, L3, L4, BLOCKED (M0 rules)

The tool only writes the queue file; it never runs builds or touches the host.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import buildfarm_common as common  # noqa: E402

DEFAULTS = {
    "build_state": "pending",
    "compatibility_level": "L0",
    "blocked_reason": "",
    "attempts": 0,
    "provenance": "",
    "logs": [],
    "artifacts": [],
    "verification_evidence": [],
    "updated_at": "",
    "notes": "",
}


def load_schema(path: str | Path = common.DEFAULT_STATUS_SCHEMA) -> dict:
    schema = common.load_yaml(path)
    if not isinstance(schema, dict) or schema.get("schema") != common.STATUS_SCHEMA:
        raise ValueError(f"{path}: not a {common.STATUS_SCHEMA} manifest")
    for key in ("build_states", "compatibility_levels", "required_entry_fields"):
        if not isinstance(schema.get(key), list):
            raise ValueError(f"{path}: missing list {key}")
    return schema


def load_queue(path: str | Path) -> dict:
    queue = common.load_json(path)
    if not isinstance(queue, dict) or queue.get("schema") != common.QUEUE_SCHEMA:
        raise ValueError(f"{path}: not a {common.QUEUE_SCHEMA} queue")
    return queue


def save_queue(queue: dict, path: str | Path) -> None:
    queue.setdefault("metadata", {})["updated_at"] = common.iso_now()
    common.dump_json(queue, path)


def validate_queue(queue: dict, schema: dict) -> list[str]:
    errors: list[str] = []
    if queue.get("schema") != common.QUEUE_SCHEMA:
        errors.append(f"queue schema is {queue.get('schema')!r}, expected {common.QUEUE_SCHEMA}")
    if not isinstance(queue.get("metadata"), dict):
        errors.append("queue metadata must be an object")
    entries = queue.get("entries")
    if not isinstance(entries, list):
        errors.append("queue entries must be a list")
        return errors
    meta = queue.get("metadata") or {}
    if isinstance(meta.get("entry_count"), int) and meta["entry_count"] != len(entries):
        errors.append(f"metadata.entry_count={meta['entry_count']} != {len(entries)} entries")

    states = set(schema["build_states"])
    levels = set(schema["compatibility_levels"])
    required = schema["required_entry_fields"]
    seen: set[str] = set()
    for i, entry in enumerate(entries):
        label = entry.get("id", f"#{i}") if isinstance(entry, dict) else f"#{i}"
        if not isinstance(entry, dict):
            errors.append(f"{label}: entry must be an object")
            continue
        for field in required:
            if field not in entry:
                errors.append(f"{label}: missing field {field}")
        entry_id = entry.get("id")
        if not isinstance(entry_id, str) or not entry_id:
            errors.append(f"{label}: id must be a non-empty string")
        elif entry_id in seen:
            errors.append(f"{label}: duplicate id")
        else:
            seen.add(entry_id)
        if entry.get("build_state") not in states:
            errors.append(f"{label}: invalid build_state {entry.get('build_state')!r}")
        level = entry.get("compatibility_level")
        if level not in levels:
            errors.append(f"{label}: invalid compatibility_level {level!r}")
        if entry.get("build_state") == "blocked" and not entry.get("blocked_reason"):
            errors.append(f"{label}: build_state=blocked requires blocked_reason")
        if level == "BLOCKED" and not entry.get("blocked_reason"):
            errors.append(f"{label}: compatibility_level=BLOCKED requires blocked_reason")
        if level in ("L1", "L2", "L3", "L4"):
            if entry.get("build_state") != "succeeded":
                errors.append(f"{label}: level {level} requires build_state=succeeded")
            if not entry.get("provenance"):
                errors.append(f"{label}: level {level} requires a provenance record")
            if not entry.get("artifacts"):
                errors.append(f"{label}: level {level} requires at least one artifact")
            if not entry.get("logs"):
                errors.append(f"{label}: level {level} requires at least one log")
        if level in ("L2", "L3", "L4") and not entry.get("verification_evidence"):
            errors.append(f"{label}: level {level} requires verification_evidence")
        if not isinstance(entry.get("attempts", 0), int) or entry.get("attempts", 0) < 0:
            errors.append(f"{label}: attempts must be a non-negative integer")
        for list_field in ("logs", "artifacts", "verification_evidence"):
            if list_field in entry and not isinstance(entry[list_field], list):
                errors.append(f"{label}: {list_field} must be a list")
    return errors


def init_queue(seed: dict, seed_path: str | Path, schema: dict) -> dict:
    if not isinstance(seed, dict) or seed.get("schema") != common.QUEUE_SEED_SCHEMA:
        raise ValueError(f"{seed_path}: not a {common.QUEUE_SEED_SCHEMA} manifest")
    entries: list[dict] = []
    for raw in seed.get("entries", []):
        entry = dict(DEFAULTS)
        entry.update(raw)
        entry["logs"] = list(entry.get("logs") or [])
        entry["artifacts"] = list(entry.get("artifacts") or [])
        entry["verification_evidence"] = list(entry.get("verification_evidence") or [])
        entries.append(entry)
    queue = {
        "schema": common.QUEUE_SCHEMA,
        "metadata": {
            "created_at": common.iso_now(),
            "updated_at": common.iso_now(),
            "distribution": seed.get("distribution", common.DISTRIBUTION),
            "target_arch": seed.get("target_arch", common.TARGET_ARCH),
            "seed_manifest": common.rel_path(seed_path),
            "seed_sha256": common.sha256_file(seed_path),
            "pins_manifest": seed.get("pins_manifest", ""),
            "pins_sha256": seed.get("pins_sha256", ""),
            "entry_count": len(entries),
            "note": seed.get("note", ""),
        },
        "entries": entries,
    }
    errors = validate_queue(queue, schema)
    if errors:
        raise ValueError("invalid seed queue: " + "; ".join(errors))
    return queue


def find_entry(queue: dict, entry_id: str) -> dict:
    for entry in queue["entries"]:
        if entry.get("id") == entry_id:
            return entry
    raise KeyError(f"no queue entry with id {entry_id!r}")


def apply_set(
    queue: dict,
    schema: dict,
    entry_id: str,
    *,
    build_state: str | None = None,
    level: str | None = None,
    blocked_reason: str | None = None,
    provenance: str | None = None,
    attempts: int | None = None,
    logs: list[str] | None = None,
    artifacts: list[str] | None = None,
    evidence: list[str] | None = None,
    note: str | None = None,
) -> dict:
    entry = find_entry(queue, entry_id)
    if build_state is not None:
        entry["build_state"] = build_state
        if build_state == "running":
            entry["attempts"] = int(entry.get("attempts", 0)) + 1
    if attempts is not None:
        entry["attempts"] = int(attempts)
    if level is not None:
        entry["compatibility_level"] = level
    if blocked_reason is not None:
        entry["blocked_reason"] = blocked_reason
    if provenance is not None:
        entry["provenance"] = provenance
    for path in logs or []:
        entry.setdefault("logs", []).append(common.file_record(path))
    for path in artifacts or []:
        entry.setdefault("artifacts", []).append(common.file_record(path))
    for item in evidence or []:
        entry.setdefault("verification_evidence", []).append(item)
    if note is not None:
        entry["notes"] = note
    entry["updated_at"] = common.iso_now()
    errors = validate_queue(queue, schema)
    if errors:
        raise ValueError("queue validation failed: " + "; ".join(errors))
    return entry


def _queue_output(path: str | Path) -> Path:
    return common.ensure_under(path, common.WORK_DIR)


def _cmd_init(args: argparse.Namespace) -> int:
    schema = load_schema(args.schema)
    seed = common.load_yaml(args.seed)
    output = _queue_output(args.output)
    if output.exists() and not args.force:
        print(f"error: {output} exists; use --force to overwrite", file=sys.stderr)
        return 2
    try:
        queue = init_queue(seed, args.seed, schema)
    except (ValueError, KeyError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    common.dump_json(queue, output)
    common.json_stdout(
        {
            "output": common.rel_path(output),
            "entries": len(queue["entries"]),
            "pending": sum(1 for e in queue["entries"] if e["build_state"] == "pending"),
            "blocked": sum(1 for e in queue["entries"] if e["build_state"] == "blocked"),
        }
    )
    return 0


def _cmd_validate(args: argparse.Namespace) -> int:
    schema = load_schema(args.schema)
    try:
        queue = load_queue(args.queue)
    except (OSError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    errors = validate_queue(queue, schema)
    common.json_stdout(
        {"queue": common.rel_path(args.queue), "ok": not errors, "entries": len(queue.get("entries", [])), "errors": errors}
    )
    return 0 if not errors else 2


def _cmd_next(args: argparse.Namespace) -> int:
    schema = load_schema(args.schema)
    queue_path = _queue_output(args.queue)
    queue = load_queue(queue_path)
    pending = [e for e in queue["entries"] if e.get("build_state") == "pending"]
    pending.sort(key=lambda e: (int(e.get("priority", 10**9)), e.get("id", "")))
    if not pending:
        common.json_stdout({"entry": None, "message": "no pending entries"})
        return 0
    entry = pending[0]
    if args.mark_queued:
        apply_set(queue, schema, entry["id"], build_state="queued")
        save_queue(queue, queue_path)
    common.json_stdout({"entry": entry, "marked_queued": bool(args.mark_queued)})
    return 0


def _cmd_set(args: argparse.Namespace) -> int:
    schema = load_schema(args.schema)
    queue_path = _queue_output(args.queue)
    queue = load_queue(queue_path)
    try:
        entry = apply_set(
            queue,
            schema,
            args.id,
            build_state=args.build_state,
            level=args.level,
            blocked_reason=args.blocked_reason,
            provenance=args.provenance,
            attempts=args.attempts,
            logs=args.log,
            artifacts=args.artifact,
            evidence=args.evidence,
            note=args.note,
        )
    except (KeyError, ValueError, FileNotFoundError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    save_queue(queue, queue_path)
    common.json_stdout({"entry": entry})
    return 0


def _summary(queue: dict) -> dict:
    entries = queue.get("entries", [])
    by_state: dict[str, int] = {}
    by_level: dict[str, int] = {}
    for e in entries:
        by_state[e.get("build_state", "?")] = by_state.get(e.get("build_state", "?"), 0) + 1
        by_level[e.get("compatibility_level", "?")] = by_level.get(e.get("compatibility_level", "?"), 0) + 1
    pending = sorted(
        (e for e in entries if e.get("build_state") == "pending"),
        key=lambda e: (int(e.get("priority", 10**9)), e.get("id", "")),
    )
    return {
        "entries": len(entries),
        "by_state": dict(sorted(by_state.items())),
        "by_level": dict(sorted(by_level.items())),
        "blocked": [
            {"id": e["id"], "reason": e.get("blocked_reason", "")}
            for e in entries
            if e.get("build_state") == "blocked" or e.get("compatibility_level") == "BLOCKED"
        ],
        "next": pending[0]["id"] if pending else None,
    }


def _cmd_summary(args: argparse.Namespace) -> int:
    queue = load_queue(args.queue)
    common.json_stdout(_summary(queue))
    return 0


def _cmd_list(args: argparse.Namespace) -> int:
    queue = load_queue(args.queue)
    entries = queue.get("entries", [])
    if args.state:
        entries = [e for e in entries if e.get("build_state") == args.state]
    if args.level:
        entries = [e for e in entries if e.get("compatibility_level") == args.level]
    if args.json:
        common.json_stdout(entries)
        return 0
    cols = ["id", "source", "version", "stage", "priority", "work_package", "build_state", "compatibility_level", "blocked_reason"]
    print("\t".join(cols))
    for e in entries:
        print("\t".join(str(e.get(c, "")) for c in cols))
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--schema", default=str(common.DEFAULT_STATUS_SCHEMA))
    sub = parser.add_subparsers(dest="command", required=True)

    p_init = sub.add_parser("init", help="initialize runtime queue from the seed manifest")
    p_init.add_argument("--seed", default=str(common.REPO_ROOT / "manifests/buildfarm-queue-seed.yaml"))
    p_init.add_argument("--output", default=str(common.WORK_DIR / "queue" / "queue.json"))
    p_init.add_argument("--force", action="store_true")
    p_init.set_defaults(func=_cmd_init)

    p_validate = sub.add_parser("validate", help="validate a runtime queue")
    p_validate.add_argument("--queue", default=str(common.WORK_DIR / "queue" / "queue.json"))
    p_validate.set_defaults(func=_cmd_validate)

    p_next = sub.add_parser("next", help="show the next pending entry")
    p_next.add_argument("--queue", default=str(common.WORK_DIR / "queue" / "queue.json"))
    p_next.add_argument("--mark-queued", action="store_true")
    p_next.set_defaults(func=_cmd_next)

    p_set = sub.add_parser("set", help="update one queue entry")
    p_set.add_argument("--queue", default=str(common.WORK_DIR / "queue" / "queue.json"))
    p_set.add_argument("--id", required=True)
    p_set.add_argument("--build-state", choices=["pending", "queued", "running", "succeeded", "failed", "blocked"])
    p_set.add_argument("--level", choices=["L0", "L1", "L2", "L3", "L4", "BLOCKED"])
    p_set.add_argument("--blocked-reason", default=None)
    p_set.add_argument("--provenance", default=None)
    p_set.add_argument("--attempts", type=int, default=None, help="explicit attempt count (backfill)")
    p_set.add_argument("--log", action="append", default=[])
    p_set.add_argument("--artifact", action="append", default=[])
    p_set.add_argument("--evidence", action="append", default=[])
    p_set.add_argument("--note", default=None)
    p_set.set_defaults(func=_cmd_set)

    p_summary = sub.add_parser("summary", help="print queue statistics")
    p_summary.add_argument("--queue", default=str(common.WORK_DIR / "queue" / "queue.json"))
    p_summary.set_defaults(func=_cmd_summary)

    p_list = sub.add_parser("list", help="list queue entries")
    p_list.add_argument("--queue", default=str(common.WORK_DIR / "queue" / "queue.json"))
    p_list.add_argument("--state", default=None)
    p_list.add_argument("--level", default=None)
    p_list.add_argument("--json", action="store_true")
    p_list.set_defaults(func=_cmd_list)

    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
