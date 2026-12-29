#!/usr/bin/env python3
"""Plan or run one queued build (M1 skeleton; the execute path is untested).

``--dry-run`` (default) validates the queue entry and pinned source files and
prints the exact command/environment that would be used.  It never runs a
build or writes anything except an optional plan JSON.

``--execute`` runs the build command on the host.  It is intentionally
unexercised in M0/M1-preparation because the cross toolchain and the loong64
sbuild chroot do not exist yet.  The execute path records a provenance file,
the build log and the artifacts, and updates the queue only after validation.

Modes
-----
cross
    ``dpkg-buildpackage -a loong64`` on an amd64 Noble host with the Ubuntu
    official loong64 cross toolchain.  Build-Depends must be satisfiable (use
    ``--skip-builddeps-check`` only as an explicit, documented workaround).
sbuild
    ``sbuild --arch=loong64`` against a loong64 chroot (native or qemu-user
    binfmt).  The chroot and the sbuild config are M1 work.
"""
from __future__ import annotations

import argparse
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import buildfarm_common as common  # noqa: E402
import build_queue  # noqa: E402
import provenance  # noqa: E402


def host_gnu_type() -> str:
    out = common.run_readonly(["dpkg-architecture", "-qDEB_BUILD_GNU_TYPE"])
    if out and out.strip():
        return out.strip()
    mapping = {
        "x86_64": "x86_64-linux-gnu",
        "aarch64": "aarch64-linux-gnu",
        "loongarch64": "loongarch64-linux-gnu",
    }
    return mapping.get(platform.machine(), platform.machine() + "-linux-gnu")


def build_env(profiles: str, build_options: str) -> dict[str, str]:
    return {
        "DEB_BUILD_OPTIONS": build_options,
        "DEB_BUILD_PROFILES": profiles,
        "DEB_HOST_ARCH": common.TARGET_ARCH,
        "DEB_HOST_GNU_TYPE": common.TARGET_GNU_TYPE,
        "DEB_BUILD_GNU_TYPE": host_gnu_type(),
        "LC_ALL": "C.UTF-8",
    }


def build_command(
    mode: str,
    source_dir: Path,
    dsc_path: Path,
    build_dir: Path,
    skip_builddeps_check: bool,
) -> list[str]:
    if mode == "cross":
        argv = ["dpkg-buildpackage", "-a", common.TARGET_ARCH, "-us", "-uc", "-b"]
        if skip_builddeps_check:
            argv.insert(2, "-d")
        return argv
    if mode == "sbuild":
        return [
            "sbuild",
            f"--arch={common.TARGET_ARCH}",
            f"--dist={common.DISTRIBUTION}",
            "--chroot-mode=unshare",
            "--build-dir",
            str(build_dir),
            str(dsc_path),
        ]
    raise ValueError(f"unknown mode: {mode}")


def make_plan(
    entry: dict,
    pin: dict,
    source_dir: Path,
    *,
    mode: str,
    profiles: str,
    build_options: str,
    skip_builddeps_check: bool,
    work_dir: Path,
    pins_path: Path,
) -> dict:
    issues = common.verify_source_dir(pin, source_dir)
    if issues:
        raise ValueError("source verification failed: " + "; ".join(issues))
    dsc_name = next((f["name"] for f in pin["files"] if f["name"].endswith(".dsc")), None)
    if not dsc_name:
        raise ValueError("pin has no .dsc file")
    dsc_path = source_dir / dsc_name
    stamp = common.utc_stamp()
    build_id = f"{common.sanitize_id(entry['id'])}-{stamp}"
    build_dir = work_dir / "build" / common.sanitize_id(entry["id"])
    artifact_dir = source_dir.parent if mode == "cross" else build_dir
    argv = build_command(mode, source_dir, dsc_path, build_dir, skip_builddeps_check)
    env = build_env(profiles, build_options)
    tool = argv[0]
    tool_path = shutil.which(tool)
    plan = {
        "mode": "dry-run",
        "build_id": build_id,
        "queue_entry": {
            "id": entry["id"],
            "source": entry["source"],
            "version": entry["version"],
            "build_state": entry["build_state"],
            "compatibility_level": entry["compatibility_level"],
        },
        "build_mode": mode,
        "source_dir": common.rel_path(source_dir),
        "dsc": common.rel_path(dsc_path),
        "cwd": common.rel_path(source_dir),
        "argv": argv,
        "env": env,
        "tools": {
            "required": tool,
            "required_path": tool_path,
            "loongarch64-linux-gnu-gcc": shutil.which("loongarch64-linux-gnu-gcc"),
            "qemu-loongarch64-static": shutil.which("qemu-loongarch64-static"),
            "sbuild": shutil.which("sbuild"),
        },
        "artifact_dir": common.rel_path(artifact_dir),
        "log_path": common.rel_path(work_dir / "logs" / common.sanitize_id(entry["id"]) / f"{stamp}.log"),
        "provenance_path": common.rel_path(work_dir / "provenance" / f"{build_id}.json"),
        "pins_manifest": common.rel_path(pins_path),
        "sbuild_config_template": "scripts/build/templates/sbuild-loong64-native.conf",
        "note": (
            "dry-run only: no command was executed, no host or queue state changed; "
            "execute path is untested in M0/M1-prep"
        ),
    }
    return plan


def _guard_plan_output(path: Path) -> Path:
    resolved = path.resolve()
    if resolved.name.startswith("buildfarm-") and common.REPORT_DIR.resolve() in resolved.parents:
        return resolved
    return common.ensure_under(resolved, common.WORK_DIR)


def execute_build(plan: dict, entry: dict, queue_path: Path, schema: dict, pins_path: Path) -> int:
    if not plan["tools"]["required_path"]:
        print(f"error: required tool not found: {plan['tools']['required']}", file=sys.stderr)
        return 2
    source_dir = common.REPO_ROOT / plan["source_dir"]
    log_path = common.REPO_ROOT / plan["log_path"]
    prov_path = common.REPO_ROOT / plan["provenance_path"]
    queue = build_queue.load_queue(queue_path)

    record = provenance.new_record(
        plan["build_id"],
        pins_path,
        entry["source"],
        entry["version"],
        source_dir,
        host_role="loong64-native" if platform.machine() == "loongarch64" else "amd64-cross",
    )
    common.dump_json(record, prov_path)

    # Mark running before the build so a crash leaves visible state.
    build_queue.apply_set(queue, schema, entry["id"], build_state="running")
    build_queue.save_queue(queue, queue_path)

    artifact_dir = common.REPO_ROOT / plan["artifact_dir"]
    suffix_set = (".deb", ".buildinfo", ".changes")

    def snapshot_artifacts() -> dict[Path, tuple[int, int]]:
        out: dict[Path, tuple[int, int]] = {}
        if artifact_dir.is_dir():
            for path in artifact_dir.glob("*"):
                if path.is_file() and path.suffix in suffix_set:
                    st = path.stat()
                    out[path] = (st.st_size, st.st_mtime_ns)
        return out

    pre_existing = snapshot_artifacts()
    env = {**os.environ, **plan["env"]}
    log_path.parent.mkdir(parents=True, exist_ok=True)
    started = common.iso_now()
    with open(log_path, "wb") as log_fh:
        proc = subprocess.run(
            plan["argv"],
            cwd=str(source_dir),
            env=env,
            stdout=log_fh,
            stderr=subprocess.STDOUT,
            check=False,
        )
    finished = common.iso_now()
    rc = proc.returncode
    provenance.add_command(record, plan["argv"], log_path, rc, started, finished)

    artifacts: list[Path] = []
    if rc == 0:
        post = snapshot_artifacts()
        artifacts = sorted(
            p for p, sig in post.items() if pre_existing.get(p) != sig
        )
        debs = [p for p in artifacts if p.suffix == ".deb"]
        if not debs:
            provenance.set_result(
                record, "failed", "L0", "build exited 0 but no .deb artifact was found"
            )
            common.dump_json(record, prov_path)
            queue = build_queue.load_queue(queue_path)
            build_queue.apply_set(
                queue,
                schema,
                entry["id"],
                build_state="failed",
                level="L0",
                provenance=common.rel_path(prov_path),
                logs=[str(log_path)],
                note="build exited 0 but no .deb artifact was found",
            )
            build_queue.save_queue(queue, queue_path)
            print("error: build exited 0 but no .deb artifact was found", file=sys.stderr)
            return 2
        for path in artifacts:
            provenance.add_artifact(
                record,
                path,
                kind=path.suffix.lstrip("."),
                package=entry["source"] if path.suffix == ".deb" else None,
            )
        provenance.set_result(record, "succeeded", "L1")
        common.dump_json(record, prov_path)
        queue = build_queue.load_queue(queue_path)
        build_queue.apply_set(
            queue,
            schema,
            entry["id"],
            build_state="succeeded",
            level="L1",
            provenance=common.rel_path(prov_path),
            logs=[str(log_path)],
            artifacts=[str(p) for p in artifacts],
            note=f"build succeeded; {len(debs)} .deb artifact(s) recorded",
        )
        build_queue.save_queue(queue, queue_path)
    else:
        provenance.set_result(record, "failed", "L0", f"build command exited {rc}")
        common.dump_json(record, prov_path)
        queue = build_queue.load_queue(queue_path)
        build_queue.apply_set(
            queue,
            schema,
            entry["id"],
            build_state="failed",
            level="L0",
            provenance=common.rel_path(prov_path),
            logs=[str(log_path)],
            note=f"build command exited {rc}",
        )
        build_queue.save_queue(queue, queue_path)

    common.json_stdout(
        {
            "build_id": plan["build_id"],
            "exit_code": rc,
            "log": common.rel_path(log_path),
            "provenance": common.rel_path(prov_path),
            "artifacts": [common.rel_path(p) for p in artifacts],
            "queue": common.rel_path(queue_path),
        }
    )
    return rc if rc != 0 else 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--queue", default=str(common.WORK_DIR / "queue" / "queue.json"))
    parser.add_argument("--id", required=True)
    parser.add_argument("--mode", choices=["cross", "sbuild"], default="cross")
    parser.add_argument("--source-dir", default=None)
    parser.add_argument("--work-dir", default=str(common.WORK_DIR))
    parser.add_argument("--profiles", default="stage1 cross")
    parser.add_argument("--build-options", default="nocheck nodoc")
    parser.add_argument("--skip-builddeps-check", action="store_true")
    parser.add_argument("--pins", default=str(common.DEFAULT_PINS))
    parser.add_argument("--schema", default=str(common.DEFAULT_STATUS_SCHEMA))
    parser.add_argument("--plan-output", default=None)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true", help="default: print the plan only")
    mode.add_argument("--execute", action="store_true", help="run the build command")
    args = parser.parse_args(argv)

    try:
        work_dir = common.ensure_under(args.work_dir, common.WORK_DIR)
        queue_path = common.ensure_under(args.queue, common.WORK_DIR)
        schema = build_queue.load_schema(args.schema)
        queue = build_queue.load_queue(queue_path)
        entry = build_queue.find_entry(queue, args.id)
    except (OSError, ValueError, KeyError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2

    if entry.get("build_state") == "blocked" or entry.get("compatibility_level") == "BLOCKED":
        print(
            f"error: entry {args.id} is blocked: {entry.get('blocked_reason', '')}",
            file=sys.stderr,
        )
        return 2

    pins_path = Path(args.pins)
    try:
        pins = common.load_pins(pins_path)
        pin = common.find_pin(pins, entry["source"], entry.get("version"))
        source_dir = (
            Path(args.source_dir) if args.source_dir else common.source_dir_for(pin, work_dir)
        )
        plan = make_plan(
            entry,
            pin,
            source_dir,
            mode=args.mode,
            profiles=args.profiles,
            build_options=args.build_options,
            skip_builddeps_check=args.skip_builddeps_check,
            work_dir=work_dir,
            pins_path=pins_path,
        )
    except (OSError, ValueError, KeyError, RuntimeError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2

    if args.execute:
        plan["mode"] = "execute"
        try:
            return execute_build(plan, entry, queue_path, schema, pins_path)
        except (OSError, ValueError, KeyError, RuntimeError) as exc:
            print(f"error: {exc}", file=sys.stderr)
            return 2

    if args.plan_output:
        try:
            out = _guard_plan_output(Path(args.plan_output))
        except ValueError as exc:
            print(f"error: {exc}", file=sys.stderr)
            return 2
        common.dump_json(plan, out)
        plan["plan_output"] = common.rel_path(out)
    common.json_stdout(plan)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
