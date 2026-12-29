#!/usr/bin/env python3
"""Create and verify build provenance records (schema buildfarm-provenance/v1).

A provenance record links one build attempt to:

* the pinned source files (name, version, SHA256, size) and the pins manifest;
* a read-only snapshot of the build environment (OS, dpkg selection, tools);
* every recorded command with its log file SHA256 and exit code;
* every build artifact with its SHA256 and size;
* the resulting build state and compatibility level (L0-L4/BLOCKED).

The tool never executes builds and never modifies the host.  A build wrapper
(M1) calls ``init``, runs the build, then ``add-command``/``add-artifact``/
``set-result``.  ``verify`` recomputes every recorded hash.
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import buildfarm_common as common  # noqa: E402

BUILD_STATES = ("pending", "queued", "running", "succeeded", "failed", "blocked")
LEVELS = ("L0", "L1", "L2", "L3", "L4", "BLOCKED")
BUILD_ID_RE = re.compile(r"^[A-Za-z0-9.+~_-]+$")


def load_record(path: str | Path) -> dict:
    record = common.load_json(path)
    if not isinstance(record, dict) or record.get("schema") != common.PROVENANCE_SCHEMA:
        raise ValueError(f"{path}: not a {common.PROVENANCE_SCHEMA} record")
    return record


def save_record(record: dict, path: str | Path) -> None:
    record["updated_at"] = common.iso_now()
    common.dump_json(record, path)


def new_record(
    build_id: str,
    pins_path: str | Path,
    source: str,
    version: str | None,
    source_dir: str | Path,
    host_role: str = "unknown",
) -> dict:
    if not BUILD_ID_RE.match(build_id):
        raise ValueError(f"invalid build id: {build_id!r}")
    pins = common.load_pins(pins_path)
    pin = common.find_pin(pins, source, version)
    issues = common.verify_source_dir(pin, source_dir)
    if issues:
        raise ValueError("source verification failed: " + "; ".join(issues))
    dsc_name = next((f["name"] for f in pin["files"] if f["name"].endswith(".dsc")), None)
    files = [common.file_record(Path(source_dir) / f["name"]) for f in pin["files"]]
    return {
        "schema": common.PROVENANCE_SCHEMA,
        "build_id": build_id,
        "created_at": common.iso_now(),
        "updated_at": common.iso_now(),
        "target": {
            "architecture": common.TARGET_ARCH,
            "distribution": common.DISTRIBUTION,
        },
        "source": {
            "name": pin["source"],
            "version": pin["version"],
            "suite": pin.get("suite", ""),
            "component": pin.get("component", ""),
            "directory": pin.get("directory", ""),
            "pins_manifest": common.rel_path(pins_path),
            "pins_sha256": common.sha256_file(pins_path),
            "dsc": common.file_record(Path(source_dir) / dsc_name) if dsc_name else None,
            "files": files,
        },
        "builder": {
            "agent": "buildfarm-eng",
            "host_role": host_role,
            "note": "host_role is declarative; environment is the observed host snapshot",
        },
        "environment": common.env_snapshot(),
        "commands": [],
        "logs": [],
        "artifacts": [],
        "result": {
            "build_state": "pending",
            "compatibility_level": "L0",
            "blocked_reason": "",
        },
    }


def add_command(
    record: dict,
    argv: list[str],
    log_path: str | Path,
    exit_code: int,
    started_at: str | None = None,
    finished_at: str | None = None,
    env: dict[str, str] | None = None,
    cwd: str | None = None,
) -> None:
    log = common.file_record(log_path)
    command = {
        "argv": list(argv),
        "log": log,
        "exit_code": int(exit_code),
        "started_at": started_at or common.iso_now(),
        "finished_at": finished_at or common.iso_now(),
    }
    if env:
        command["env"] = dict(sorted(env.items()))
    if cwd:
        command["cwd"] = cwd
    record.setdefault("commands", []).append(command)


def add_log(record: dict, path: str | Path) -> None:
    record.setdefault("logs", []).append(common.file_record(path))


def add_artifact(record: dict, path: str | Path, kind: str = "deb", package: str | None = None) -> None:
    rec = common.file_record(path)
    rec["type"] = kind
    if package:
        rec["package"] = package
    record.setdefault("artifacts", []).append(rec)


def set_result(record: dict, build_state: str, level: str, blocked_reason: str = "") -> None:
    if build_state not in BUILD_STATES:
        raise ValueError(f"invalid build_state: {build_state}")
    if level not in LEVELS:
        raise ValueError(f"invalid compatibility_level: {level}")
    if build_state == "blocked" and not blocked_reason:
        raise ValueError("build_state=blocked requires --blocked-reason")
    if level == "BLOCKED" and not blocked_reason:
        raise ValueError("compatibility_level=BLOCKED requires --blocked-reason")
    record["result"] = {
        "build_state": build_state,
        "compatibility_level": level,
        "blocked_reason": blocked_reason,
    }


def verify_record(record: dict) -> list[str]:
    issues: list[str] = []

    def check_file(label: str, rec: dict) -> None:
        p = common.REPO_ROOT / rec["path"]
        if not p.is_file():
            issues.append(f"{label}: missing file {rec['path']}")
            return
        if p.stat().st_size != rec["size"]:
            issues.append(f"{label}: size mismatch for {rec['path']}")
        if common.sha256_file(p) != rec["sha256"]:
            issues.append(f"{label}: sha256 mismatch for {rec['path']}")

    source = record.get("source", {})
    for f in source.get("files", []):
        check_file("source", f)
    if source.get("dsc"):
        check_file("source.dsc", source["dsc"])

    pins_path = common.REPO_ROOT / source.get("pins_manifest", "")
    if source.get("pins_manifest"):
        if not pins_path.is_file():
            issues.append(f"pins manifest missing: {source['pins_manifest']}")
        else:
            if common.sha256_file(pins_path) != source.get("pins_sha256"):
                issues.append("pins manifest sha256 mismatch")
            try:
                pins = common.load_pins(pins_path)
                pin = common.find_pin(pins, source["name"], source.get("version"))
                dsc = source.get("dsc")
                if dsc:
                    dsc_path = common.REPO_ROOT / dsc["path"]
                    if dsc_path.is_file():
                        common.validate_dsc_text(dsc_path.read_text(encoding="utf-8", errors="replace"), pin)
            except (ValueError, KeyError, RuntimeError) as exc:
                issues.append(f"source/pins validation: {exc}")

    for cmd in record.get("commands", []):
        check_file("command log", cmd["log"])
    for log in record.get("logs", []):
        check_file("log", log)
    for artifact in record.get("artifacts", []):
        check_file("artifact", artifact)

    result = record.get("result", {})
    if result.get("build_state") not in BUILD_STATES:
        issues.append(f"invalid result build_state: {result.get('build_state')!r}")
    level = result.get("compatibility_level")
    if level not in LEVELS:
        issues.append(f"invalid result compatibility_level: {level!r}")
    if level in ("L1", "L2", "L3", "L4"):
        if result.get("build_state") != "succeeded":
            issues.append(f"level {level} requires build_state=succeeded")
        if not record.get("artifacts"):
            issues.append(f"level {level} requires at least one artifact")
        if not record.get("commands"):
            issues.append(f"level {level} requires at least one recorded command")
    if level == "BLOCKED" and not result.get("blocked_reason"):
        issues.append("level BLOCKED requires blocked_reason")
    return issues


def _cmd_env(args: argparse.Namespace) -> int:
    out = common.ensure_under(args.output, common.WORK_DIR)
    common.dump_json(common.env_snapshot(), out)
    common.json_stdout({"output": common.rel_path(out), "captured_at": common.iso_now()})
    return 0


def _cmd_init(args: argparse.Namespace) -> int:
    work_dir = common.ensure_under(args.work_dir, common.WORK_DIR)
    pins = common.load_pins(args.pins)
    pin = common.find_pin(pins, args.source, args.version)
    source_dir = Path(args.source_dir) if args.source_dir else common.source_dir_for(pin, work_dir)
    output = (
        Path(args.output)
        if args.output
        else work_dir / "provenance" / f"{args.build_id}.json"
    )
    output = common.ensure_under(output, work_dir)
    try:
        record = new_record(
            args.build_id, args.pins, args.source, args.version, source_dir, args.host_role
        )
    except ValueError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    common.dump_json(record, output)
    env = record["environment"]
    common.json_stdout(
        {
            "output": common.rel_path(output),
            "build_id": args.build_id,
            "source": record["source"]["name"],
            "version": record["source"]["version"],
            "source_dir": common.rel_path(source_dir),
            "files": len(record["source"]["files"]),
            "dpkg_selection": {
                "count": (env.get("dpkg_selection") or {}).get("count"),
                "sha256": (env.get("dpkg_selection") or {}).get("sha256"),
            },
        }
    )
    return 0


def _record_arg(args: argparse.Namespace) -> Path:
    path = Path(args.record)
    return common.ensure_under(path, common.WORK_DIR)


def _cmd_add_command(args: argparse.Namespace) -> int:
    record_path = _record_arg(args)
    argv = list(args.argv)
    if argv and argv[0] == "--":
        argv = argv[1:]
    if not argv:
        print("error: command argv required after --", file=sys.stderr)
        return 2
    env: dict[str, str] = {}
    for item in args.env or []:
        if "=" not in item:
            print(f"error: --env expects KEY=VALUE, got {item!r}", file=sys.stderr)
            return 2
        key, value = item.split("=", 1)
        env[key] = value
    record = load_record(record_path)
    try:
        add_command(
            record,
            argv,
            args.log,
            args.exit_code,
            args.started_at,
            args.finished_at,
            env=env or None,
            cwd=args.cwd,
        )
    except FileNotFoundError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    save_record(record, record_path)
    common.json_stdout({"record": common.rel_path(record_path), "commands": len(record["commands"])})
    return 0


def _cmd_add_log(args: argparse.Namespace) -> int:
    record_path = _record_arg(args)
    record = load_record(record_path)
    try:
        add_log(record, args.path)
    except FileNotFoundError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    save_record(record, record_path)
    common.json_stdout({"record": common.rel_path(record_path), "logs": len(record["logs"])})
    return 0


def _cmd_add_artifact(args: argparse.Namespace) -> int:
    record_path = _record_arg(args)
    record = load_record(record_path)
    try:
        add_artifact(record, args.path, args.type, args.package)
    except FileNotFoundError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    save_record(record, record_path)
    common.json_stdout({"record": common.rel_path(record_path), "artifacts": len(record["artifacts"])})
    return 0


def _cmd_set_result(args: argparse.Namespace) -> int:
    record_path = _record_arg(args)
    record = load_record(record_path)
    try:
        set_result(record, args.build_state, args.level, args.blocked_reason or "")
    except ValueError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    save_record(record, record_path)
    common.json_stdout({"record": common.rel_path(record_path), "result": record["result"]})
    return 0


def _cmd_verify(args: argparse.Namespace) -> int:
    try:
        record = load_record(args.record)
    except (OSError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    issues = verify_record(record)
    common.json_stdout(
        {
            "record": common.rel_path(args.record),
            "ok": not issues,
            "issues": issues,
            "commands": len(record.get("commands", [])),
            "logs": len(record.get("logs", [])),
            "artifacts": len(record.get("artifacts", [])),
        }
    )
    return 0 if not issues else 2


def _cmd_show(args: argparse.Namespace) -> int:
    record = load_record(args.record)
    common.json_stdout(record)
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    p_env = sub.add_parser("env", help="write a read-only environment snapshot")
    p_env.add_argument("--output", required=True)
    p_env.set_defaults(func=_cmd_env)

    p_init = sub.add_parser("init", help="create a provenance record for a fetched source")
    p_init.add_argument("--build-id", required=True)
    p_init.add_argument("--pins", default=str(common.DEFAULT_PINS))
    p_init.add_argument("--source", required=True)
    p_init.add_argument("--version", default=None)
    p_init.add_argument("--source-dir", default=None)
    p_init.add_argument("--work-dir", default=str(common.WORK_DIR))
    p_init.add_argument("--output", default=None)
    p_init.add_argument(
        "--host-role",
        default="unknown",
        choices=["unknown", "amd64-cross", "loong64-native", "loong64-qemu"],
    )
    p_init.set_defaults(func=_cmd_init)

    p_cmd = sub.add_parser("add-command", help="record an executed command and its log")
    p_cmd.add_argument("--record", required=True)
    p_cmd.add_argument("--log", required=True)
    p_cmd.add_argument("--exit-code", type=int, required=True)
    p_cmd.add_argument("--started-at", default=None)
    p_cmd.add_argument("--finished-at", default=None)
    p_cmd.add_argument("--env", action="append", default=[], help="KEY=VALUE (repeatable)")
    p_cmd.add_argument("--cwd", default=None, help="working directory of the command")
    p_cmd.add_argument("argv", nargs=argparse.REMAINDER)
    p_cmd.set_defaults(func=_cmd_add_command)

    p_log = sub.add_parser("add-log", help="record an extra log file")
    p_log.add_argument("--record", required=True)
    p_log.add_argument("--path", required=True)
    p_log.set_defaults(func=_cmd_add_log)

    p_art = sub.add_parser("add-artifact", help="record a build artifact")
    p_art.add_argument("--record", required=True)
    p_art.add_argument("--path", required=True)
    p_art.add_argument("--type", default="deb")
    p_art.add_argument("--package", default=None)
    p_art.set_defaults(func=_cmd_add_artifact)

    p_res = sub.add_parser("set-result", help="set build state and compatibility level")
    p_res.add_argument("--record", required=True)
    p_res.add_argument("--build-state", required=True, choices=BUILD_STATES)
    p_res.add_argument("--level", required=True, choices=LEVELS)
    p_res.add_argument("--blocked-reason", default="")
    p_res.set_defaults(func=_cmd_set_result)

    p_verify = sub.add_parser("verify", help="recompute every recorded hash")
    p_verify.add_argument("--record", required=True)
    p_verify.set_defaults(func=_cmd_verify)

    p_show = sub.add_parser("show", help="print a provenance record")
    p_show.add_argument("--record", required=True)
    p_show.set_defaults(func=_cmd_show)

    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
