#!/usr/bin/env python3
"""Fetch Ubuntu Noble source packages by pinned version and SHA256.

Default mode is ``--dry-run``: it only prints what would be downloaded and
never touches the network or the filesystem.  ``--execute`` downloads into
``data/raw/work/buildfarm/sources/<source>_<version>/`` and verifies every
file against the pins manifest, then validates the ``.dsc`` checksum list.

The manifest is ``manifests/buildfarm-source-pins.yaml`` (schema
``buildfarm-source-pins/v1``) generated from the Ubuntu Sources index snapshot
by ``scripts/build/gen_manifests.py pins``.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import urllib.parse
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import buildfarm_common as common  # noqa: E402


def build_url(mirror: str, directory: str, name: str) -> str:
    quoted = urllib.parse.quote(name, safe="+~._-:%")
    return f"{mirror.rstrip('/')}/{directory.strip('/')}/{quoted}"


def download_verified(
    url: str,
    dest: Path,
    expected_sha256: str,
    expected_size: int,
    timeout: int,
) -> None:
    """Download *url* to *dest* via a .part file, verifying size and SHA256."""
    dest.parent.mkdir(parents=True, exist_ok=True)
    part = dest.with_name(dest.name + ".part")
    digest = hashlib.sha256()
    size = 0
    request = urllib.request.Request(
        url, headers={"User-Agent": "noble-loong64-buildfarm/0.1"}
    )
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response, open(part, "wb") as out:
            while True:
                block = response.read(1 << 20)
                if not block:
                    break
                out.write(block)
                digest.update(block)
                size += len(block)
        if size != expected_size:
            raise RuntimeError(f"size mismatch for {dest.name}: expected {expected_size}, got {size}")
        if digest.hexdigest() != expected_sha256:
            raise RuntimeError(
                f"sha256 mismatch for {dest.name}: expected {expected_sha256}, got {digest.hexdigest()}"
            )
        os.replace(part, dest)
    finally:
        if part.exists():
            part.unlink()


def process_package(
    pin: dict,
    *,
    work_dir: Path,
    mirror: str,
    pins_manifest: str,
    execute: bool,
    timeout: int,
) -> dict:
    source_dir = common.source_dir_for(pin, work_dir)
    result: dict = {
        "source": pin["source"],
        "version": pin["version"],
        "suite": pin.get("suite", ""),
        "component": pin.get("component", ""),
        "source_dir": common.rel_path(source_dir),
        "files": [],
        "errors": [],
    }
    for entry in pin["files"]:
        name = entry["name"]
        url = build_url(mirror, pin.get("directory", ""), name)
        dest = source_dir / name
        file_result = {
            "name": name,
            "url": url,
            "sha256": entry["sha256"],
            "size": entry["size"],
            "status": "",
        }
        if dest.is_file():
            actual_sha = common.sha256_file(dest)
            actual_size = dest.stat().st_size
            if actual_sha == entry["sha256"] and actual_size == entry["size"]:
                file_result["status"] = "present"
            else:
                file_result["status"] = "mismatch"
                result["errors"].append(
                    f"existing file does not match pin: {common.rel_path(dest)} "
                    f"(expected sha256 {entry['sha256']}, got {actual_sha}); "
                    "remove it manually before retrying"
                )
        else:
            if execute:
                try:
                    download_verified(url, dest, entry["sha256"], entry["size"], timeout)
                except Exception as exc:  # noqa: BLE001 - report every download error
                    file_result["status"] = "error"
                    result["errors"].append(f"download failed: {url}: {exc}")
                else:
                    file_result["status"] = "downloaded"
            else:
                file_result["status"] = "to_download"
        result["files"].append(file_result)

    if execute and not result["errors"]:
        dsc_files = [f for f in pin["files"] if f["name"].endswith(".dsc")]
        if not dsc_files:
            result["errors"].append("pin has no .dsc file")
        else:
            dsc_path = source_dir / dsc_files[0]["name"]
            try:
                common.validate_dsc_text(
                    dsc_path.read_text(encoding="utf-8", errors="replace"), pin
                )
            except ValueError as exc:
                result["errors"].append(f"dsc validation failed: {exc}")
        if not result["errors"]:
            record = {
                "schema": "buildfarm-source/v1",
                "source": pin["source"],
                "version": pin["version"],
                "suite": pin.get("suite", ""),
                "component": pin.get("component", ""),
                "directory": pin.get("directory", ""),
                "mirror": mirror,
                "pins_manifest": common.rel_path(pins_manifest),
                "fetched_at": common.iso_now(),
                "files": [
                    {
                        "name": entry["name"],
                        "path": common.rel_path(source_dir / entry["name"]),
                        "sha256": entry["sha256"],
                        "size": entry["size"],
                    }
                    for entry in pin["files"]
                ],
            }
            common.dump_json(record, source_dir / "source.json")
    return result


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", default=str(common.DEFAULT_PINS))
    parser.add_argument("--work-dir", default=str(common.WORK_DIR))
    parser.add_argument("--package", action="append", default=[], help="source name (repeatable)")
    parser.add_argument("--mirror", default=None, help="override mirror URL (e.g. file:///path)")
    parser.add_argument("--timeout", type=int, default=60)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true", help="default: print the plan only")
    mode.add_argument("--execute", action="store_true", help="actually download and verify")
    args = parser.parse_args(argv)

    work_dir = Path(args.work_dir)
    try:
        work_dir = common.ensure_under(work_dir, common.WORK_DIR)
    except ValueError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2

    try:
        pins = common.load_pins(args.manifest)
    except (OSError, ValueError, RuntimeError) as exc:
        print(f"error: cannot load pins: {exc}", file=sys.stderr)
        return 2

    mirror = args.mirror or pins.get("mirror", "http://archive.ubuntu.com/ubuntu")
    selected = []
    for name in args.package:
        try:
            selected.append(common.find_pin(pins, name))
        except (KeyError, ValueError) as exc:
            print(f"error: {exc}", file=sys.stderr)
            return 2
    if not selected:
        selected = list(pins["packages"])

    summary = {
        "mode": "execute" if args.execute else "dry-run",
        "manifest": common.rel_path(args.manifest),
        "mirror": mirror,
        "work_dir": common.rel_path(work_dir),
        "packages": [],
        "errors": [],
    }
    for pin in selected:
        result = process_package(
            pin,
            work_dir=work_dir,
            mirror=mirror,
            pins_manifest=args.manifest,
            execute=args.execute,
            timeout=args.timeout,
        )
        summary["packages"].append(result)
        for error in result["errors"]:
            summary["errors"].append(f"{pin['source']} {pin['version']}: {error}")

    counts = {"present": 0, "to_download": 0, "downloaded": 0, "mismatch": 0, "error": 0}
    for pkg in summary["packages"]:
        for f in pkg["files"]:
            counts[f["status"]] = counts.get(f["status"], 0) + 1
    summary["summary"] = {
        "packages": len(summary["packages"]),
        "files": sum(len(p["files"]) for p in summary["packages"]),
        **counts,
        "errors": len(summary["errors"]),
    }
    common.json_stdout(summary)
    return 2 if summary["errors"] else 0


if __name__ == "__main__":
    raise SystemExit(main())
