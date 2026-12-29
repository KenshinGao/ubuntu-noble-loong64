#!/usr/bin/env python3
"""Generate build-farm manifests from the existing M0 Ubuntu index snapshot.

Subcommands
-----------
``pins``
    Read ``data/raw/ubuntu/*_Sources.gz`` (no network) and emit
    ``manifests/buildfarm-source-pins.yaml`` with exact version, pool
    directory, file list and SHA256 for each selected source package.
``queue``
    Combine the pins with ``manifests/build-priorities.yaml`` and emit
    ``manifests/buildfarm-queue-seed.yaml`` for the M1 scope.

Both commands are read-only except for writing their output manifest.
"""
from __future__ import annotations

import argparse
import gzip
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import buildfarm_common as common  # noqa: E402

SUITE_RANK = {"noble-updates": 0, "noble-security": 1, "noble": 2}
COMPONENT_RANK = {"main": 0, "universe": 1, "restricted": 2, "multiverse": 3}
DEFAULT_SUITES = "noble-updates,noble-security,noble"
DEFAULT_EXTRA_SOURCES = ["linux", "kmod", "iproute2", "net-tools", "initramfs-tools"]

STAGE_WORK_PACKAGE = {1: "W2", 2: "W3", 3: "W3", 4: "W4", 5: "W4", 8: "W5"}
EVIDENCE_SCHEMA = "buildfarm-evidence/v1"

KNOWN_NOTES = {
    "binutils": "Build first; target binutils is needed by glibc/gcc (W2).",
    "gcc-14": "Provides gcc-14-base needed by gcc-13 (W2).",
    "gcc-13": "Build-Depends includes gcc-14-base; break the gcc-13/gcc-14 cycle (W2).",
    "glibc": "Needs stage1/stage2 configuration and a linux-libc-dev input (W2/W5).",
    "linux": "Ubuntu Noble linux Architecture excludes loong64; needs kernel config/packaging (W5).",
    "dpkg": "First package-management source after the runtime libraries (W3).",
    "perl": "perl-base is Essential; part of the bootstrap SCC (W3/W4).",
    "debhelper": "Part of the 15-source bootstrap SCC; host tools and profiles needed (W4).",
    "libseccomp": "Noble 2.5.5 lacks loong64 seccomp support; disable seccomp or backport the Debian patch (W6).",
    "systemd": "systemd-boot lacks loong64 in Architecture; seccomp depends on the libseccomp backport (W4/W6).",
    "apt": "Build-Depends libseccomp-dev excludes loong64; seccomp is optional (W4/W6).",
    "python3.12": "Needs host python3 tools; part of the bootstrap cycle (W4).",
    "python3-defaults": "Depends on python3.12; bootstrap with host tools (W4).",
}


def index_key(path: Path) -> tuple[str, str] | None:
    name = path.name
    if not name.endswith("_Sources.gz"):
        return None
    suite, component = name[: -len("_Sources.gz")].rsplit("_", 1)
    return suite, component


def pick_best(rows: list[dict]) -> dict:
    best: dict | None = None
    for row in rows:
        if best is None:
            best = row
            continue
        cmp = common.dpkg_version_compare(row["version"], best["version"])
        row_rank = (SUITE_RANK.get(row["suite"], 9), COMPONENT_RANK.get(row["component"], 9))
        best_rank = (SUITE_RANK.get(best["suite"], 9), COMPONENT_RANK.get(best["component"], 9))
        if cmp > 0 or (cmp == 0 and row_rank < best_rank):
            best = row
    assert best is not None
    return best


def cmd_pins(args: argparse.Namespace) -> int:
    bootstrap = common.load_yaml(args.bootstrap)
    try:
        sources = list(bootstrap["runtime_minimum"]["sources"])
        sources += list(bootstrap["self_hosting_seed"]["additional_sources"])
    except (KeyError, TypeError) as exc:
        print(f"error: unexpected bootstrap manifest structure: {exc}", file=sys.stderr)
        return 2
    sources += list(args.extra_source)
    seen: set[str] = set()
    ordered: list[str] = []
    for src in sources:
        if src not in seen:
            seen.add(src)
            ordered.append(src)

    suites = {s.strip() for s in args.suites.split(",") if s.strip()}
    index_dir = Path(args.index_dir)
    index_files: list[dict] = []
    candidates: dict[str, list[dict]] = {}
    for path in sorted(index_dir.glob("*_Sources.gz")):
        key = index_key(path)
        if key is None:
            continue
        suite, component = key
        if suite not in suites:
            continue
        index_files.append(
            {
                "path": common.rel_path(path),
                "suite": suite,
                "component": component,
                "sha256": common.sha256_file(path),
                "size": path.stat().st_size,
            }
        )
        with gzip.open(path, "rt", encoding="utf-8", errors="replace") as fh:
            for stanza in common.iter_deb822(fh):
                name = stanza.get("Package")
                if name not in seen:
                    continue
                sums = common.parse_checksum_lines(
                    stanza.get("Checksums-Sha256", ""), expected_len=64
                )
                if not sums:
                    continue
                candidates.setdefault(name, []).append(
                    {
                        "source": name,
                        "version": stanza.get("Version", ""),
                        "suite": suite,
                        "component": component,
                        "directory": stanza.get("Directory", ""),
                        "architecture": stanza.get("Architecture", ""),
                        "files": [
                            {"name": s["name"], "sha256": s["digest"], "size": s["size"]}
                            for s in sums
                        ],
                    }
                )

    packages: list[dict] = []
    missing: list[str] = []
    for name in ordered:
        rows = candidates.get(name, [])
        if not rows:
            missing.append(name)
            continue
        best = pick_best(rows)
        packages.append(best)

    if missing:
        print(
            "error: sources missing from index snapshot: " + ", ".join(sorted(missing)),
            file=sys.stderr,
        )
        if not args.allow_missing:
            return 2

    pins = {
        "schema": common.PIN_SCHEMA,
        "generated_at": common.iso_now(),
        "distribution": common.DISTRIBUTION,
        "target_arch": common.TARGET_ARCH,
        "mirror": args.mirror,
        "selection": {
            "suites": sorted(suites, key=lambda s: SUITE_RANK.get(s, 9)),
            "policy": (
                "highest dpkg version across the selected suites; ties prefer "
                "noble-updates > noble-security > noble and main > universe > "
                "restricted > multiverse; noble-proposed and noble-backports are excluded"
            ),
            "bootstrap_manifest": common.rel_path(args.bootstrap),
            "extra_sources": list(args.extra_source),
            "source_count": len(packages),
        },
        "index_snapshot": index_files,
        "packages": packages,
    }
    header = (
        "# Generated by scripts/build/gen_manifests.py pins from the M0 Ubuntu\n"
        "# Sources index snapshot.  Versions/checksums are a 2026-12-26 snapshot;\n"
        "# fetch_sources.py always verifies these SHA256 values.\n"
    )
    common.dump_yaml(pins, args.output, header=header)
    common.json_stdout(
        {
            "command": "pins",
            "output": common.rel_path(args.output),
            "packages": len(packages),
            "files": sum(len(p["files"]) for p in packages),
            "index_files": len(index_files),
            "missing": missing,
            "warnings": [
                "snapshot pins only; refresh from the archive index before M1 builds",
            ],
        }
    )
    return 0


def cmd_queue(args: argparse.Namespace) -> int:
    pins = common.load_pins(args.pins)
    priorities = common.load_yaml(args.priorities)
    evidence_entries: list[dict] = []
    evidence_path: Path | None = None
    if args.evidence:
        evidence_path = Path(args.evidence)
    elif (common.MANIFEST_DIR / "buildfarm-evidence.yaml").is_file():
        evidence_path = common.MANIFEST_DIR / "buildfarm-evidence.yaml"
    if evidence_path is not None:
        evidence_doc = common.load_yaml(evidence_path)
        if not isinstance(evidence_doc, dict) or evidence_doc.get("schema") != EVIDENCE_SCHEMA:
            print(f"error: {evidence_path}: not a {EVIDENCE_SCHEMA} manifest", file=sys.stderr)
            return 2
        evidence_entries = list(evidence_doc.get("entries", []))
    include_stages = {int(s) for s in args.stages.split(",") if s.strip()}
    boot_sources = set(args.boot_source)
    entries: list[dict] = []
    missing: list[str] = []
    seen_sources: set[str] = set()
    for stage in priorities.get("stages", []):
        stage_no = stage.get("stage")
        if stage_no not in include_stages:
            continue
        for idx, src in enumerate(stage.get("sources", [])):
            if stage_no == 8 and src not in boot_sources:
                continue
            if src in seen_sources:
                print(f"error: source appears in more than one stage: {src}", file=sys.stderr)
                return 2
            seen_sources.add(src)
            try:
                pin = common.find_pin(pins, src)
            except KeyError:
                missing.append(src)
                continue
            blocked = src == "linux"
            entries.append(
                {
                    "id": common.sanitize_id(f"{src}-{pin['version']}"),
                    "source": src,
                    "version": pin["version"],
                    "suite": pin.get("suite", ""),
                    "component": pin.get("component", ""),
                    "stage": stage_no,
                    "priority": stage_no * 100 + idx,
                    "work_package": STAGE_WORK_PACKAGE.get(stage_no, "W?"),
                    "build_state": "blocked" if blocked else "pending",
                    "compatibility_level": "L0",
                    "blocked_reason": (
                        "Ubuntu Noble linux Architecture field excludes loong64; "
                        "kernel config/packaging required (M1 W5)."
                        if blocked
                        else ""
                    ),
                    "attempts": 0,
                    "provenance": "",
                    "logs": [],
                    "artifacts": [],
                    "verification_evidence": [],
                    "updated_at": "",
                    "notes": KNOWN_NOTES.get(src, ""),
                }
            )

    if missing:
        print(
            "error: sources in build-priorities are not pinned: " + ", ".join(sorted(missing)),
            file=sys.stderr,
        )
        return 2

    evidence_applied: list[str] = []
    by_key = {(e.get("source"), e.get("version")): e for e in evidence_entries}
    for entry in entries:
        ev = by_key.get((entry["source"], entry["version"]))
        if not ev:
            continue
        for field in ("build_state", "compatibility_level", "blocked_reason", "provenance"):
            if field in ev:
                entry[field] = ev[field]
        if "attempts" in ev:
            entry["attempts"] = int(ev["attempts"])
        if "verification_evidence" in ev:
            entry["verification_evidence"] = list(ev["verification_evidence"] or [])
        if "notes" in ev:
            entry["notes"] = ev["notes"]
        for field in ("logs", "artifacts"):
            if field in ev:
                records = []
                for item in ev[field] or []:
                    if isinstance(item, dict):
                        records.append(item)
                    else:
                        try:
                            records.append(common.file_record(item))
                        except FileNotFoundError as exc:
                            print(
                                f"error: evidence file missing for {entry['id']}: {exc}",
                                file=sys.stderr,
                            )
                            return 2
                entry[field] = records
        entry["updated_at"] = common.iso_now()
        evidence_applied.append(entry["id"])
    unused = sorted(
        f"{s} {v}"
        for (s, v) in by_key
        if not any(e["source"] == s and e["version"] == v for e in entries)
    )
    if unused:
        print(
            "error: evidence entries not present in selected queue stages: "
            + ", ".join(unused),
            file=sys.stderr,
        )
        return 2

    seed = {
        "schema": common.QUEUE_SEED_SCHEMA,
        "generated_at": common.iso_now(),
        "distribution": common.DISTRIBUTION,
        "target_arch": common.TARGET_ARCH,
        "pins_manifest": common.rel_path(args.pins),
        "pins_sha256": common.sha256_file(args.pins),
        "priorities_manifest": common.rel_path(args.priorities),
        "priorities_sha256": common.sha256_file(args.priorities),
        "evidence_manifest": common.rel_path(evidence_path) if evidence_path else "",
        "evidence_sha256": common.sha256_file(evidence_path) if evidence_path else "",
        "note": (
            "M1 seed queue derived from build-priorities stages; entries default to "
            "pending/L0 unless a buildfarm-evidence overlay records real build "
            "evidence. Linux is blocked until W5 kernel work. Status is runtime "
            "state: initialize with build_queue.py init into data/raw/work/buildfarm/."
        ),
        "entries": entries,
    }
    header = (
        "# Generated by scripts/build/gen_manifests.py queue.  Do not hand-edit;\n"
        "# runtime state is kept in data/raw/work/buildfarm/queue/queue.json.\n"
    )
    common.dump_yaml(seed, args.output, header=header)
    common.json_stdout(
        {
            "command": "queue",
            "output": common.rel_path(args.output),
            "entries": len(entries),
            "stages": sorted(include_stages),
            "blocked": [e["id"] for e in entries if e["build_state"] == "blocked"],
            "evidence_applied": evidence_applied,
        }
    )
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    p_pins = sub.add_parser("pins", help="generate buildfarm-source-pins.yaml")
    p_pins.add_argument("--index-dir", default=str(common.REPO_ROOT / "data/raw/ubuntu"))
    p_pins.add_argument(
        "--bootstrap", default=str(common.REPO_ROOT / "manifests/bootstrap-package-set.yaml")
    )
    p_pins.add_argument("--output", default=str(common.DEFAULT_PINS))
    p_pins.add_argument("--mirror", default="http://archive.ubuntu.com/ubuntu")
    p_pins.add_argument("--suites", default=DEFAULT_SUITES)
    p_pins.add_argument("--extra-source", action="append", default=DEFAULT_EXTRA_SOURCES)
    p_pins.add_argument("--allow-missing", action="store_true")
    p_pins.set_defaults(func=cmd_pins)

    p_queue = sub.add_parser("queue", help="generate buildfarm-queue-seed.yaml")
    p_queue.add_argument("--pins", default=str(common.DEFAULT_PINS))
    p_queue.add_argument(
        "--priorities", default=str(common.REPO_ROOT / "manifests/build-priorities.yaml")
    )
    p_queue.add_argument("--output", default=str(common.REPO_ROOT / "manifests/buildfarm-queue-seed.yaml"))
    p_queue.add_argument("--stages", default="1,2,3,4,5,8")
    p_queue.add_argument("--boot-source", action="append", default=["linux"])
    p_queue.add_argument(
        "--evidence",
        default=None,
        help="evidence overlay manifest (default: manifests/buildfarm-evidence.yaml if present)",
    )
    p_queue.set_defaults(func=cmd_queue)

    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
