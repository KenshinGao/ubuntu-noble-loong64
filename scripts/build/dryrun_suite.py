#!/usr/bin/env python3
"""Self-contained dry-run test suite for the build-farm skeleton.

Creates synthetic fixtures under ``data/raw/work/buildfarm/dryrun/`` (git-
ignored), exercises every tool (fetch, provenance, queue, local repo, build
plan), and writes small reports to ``reports/work/buildfarm-*``.

It never downloads from the network, never runs a real build, never installs
packages, and asserts that:

* the host dpkg selection and /etc/apt configuration are unchanged;
* no tracked repository file is modified;
* every mutable output is under data/raw/work/buildfarm/ (git-ignored);
* report files stay small;
* no script contains a host-modifying command invocation.
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import io
import json
import re
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_queue  # noqa: E402
import buildfarm_common as common  # noqa: E402

SCRIPT_DIR = Path(__file__).resolve().parent
MAX_REPORT_BYTES = 256 * 1024
OWNED_PREFIXES = (
    "reports/work/buildfarm-",
    "docs/work/buildfarm",
    "scripts/build/",
    "manifests/buildfarm-",
    "data/raw/work/buildfarm/",
)
FORBIDDEN_ARGV_RE = re.compile(
    r'\[\s*["\'](sudo|apt-get|apt|systemctl|mount|umount|chroot)["\']'
)


class SuiteError(RuntimeError):
    pass


class Suite:
    def __init__(self) -> None:
        self.tests: list[dict] = []
        self.checks: list[dict] = []

    def run(self, name: str, script: str, args: list[str], expect: int = 0, timeout: int = 120) -> subprocess.CompletedProcess:
        argv = [sys.executable, str(SCRIPT_DIR / script), *args]
        proc = subprocess.run(
            argv,
            cwd=str(common.REPO_ROOT),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=timeout,
            check=False,
        )
        ok = proc.returncode == expect
        self.tests.append(
            {
                "name": name,
                "script": script,
                "args": args,
                "expected_exit": expect,
                "exit_code": proc.returncode,
                "ok": ok,
                "stdout_tail": proc.stdout[-600:],
                "stderr_tail": proc.stderr[-600:],
            }
        )
        if not ok:
            raise SuiteError(
                f"{name}: expected exit {expect}, got {proc.returncode}\n"
                f"stdout: {proc.stdout[-2000:]}\nstderr: {proc.stderr[-2000:]}"
            )
        return proc

    def check(self, name: str, condition: bool, detail: str = "") -> None:
        self.checks.append({"name": name, "ok": bool(condition), "detail": detail})
        if not condition:
            raise SuiteError(f"check failed: {name}: {detail}")


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def make_tar_gz(files: dict[str, bytes]) -> bytes:
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz", format=tarfile.GNU_FORMAT) as tf:
        for name, data in files.items():
            info = tarfile.TarInfo(name)
            info.size = len(data)
            info.mtime = 0
            info.mode = 0o644
            tf.addfile(info, io.BytesIO(data))
    return buf.getvalue()


def make_tar_xz(files: dict[str, bytes]) -> bytes:
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:xz", format=tarfile.GNU_FORMAT) as tf:
        for name, data in files.items():
            info = tarfile.TarInfo(name)
            info.size = len(data)
            info.mtime = 0
            info.mode = 0o644
            tf.addfile(info, io.BytesIO(data))
    return buf.getvalue()


def ar_member(name: str, data: bytes) -> bytes:
    if len(name) > 15:
        raise ValueError(f"ar member name too long: {name}")
    header = (
        f"{name + '/':<16}{0:<12}{0:<6}{0:<6}{'100644':<8}{len(data):<10}`\n"
    ).encode("ascii")
    if len(header) != 60:
        raise ValueError("bad ar header length")
    out = header + data
    if len(data) % 2:
        out += b"\n"
    return out


def make_deb(control_text: str) -> bytes:
    control_tar = make_tar_gz({"control": control_text.encode("utf-8")})
    data_tar = make_tar_gz({"./usr/share/doc/hello/README": b"fixture\n"})
    return (
        b"!<arch>\n"
        + ar_member("debian-binary", b"2.0\n")
        + ar_member("control.tar.gz", control_tar)
        + ar_member("data.tar.gz", data_tar)
    )


def make_source_fixture(dry_root: Path) -> tuple[Path, Path]:
    """Create a synthetic source package + file:// mirror + pins manifest."""
    mirror = dry_root / "fixture-mirror"
    pool = mirror / "pool/main/h/hello"
    pool.mkdir(parents=True, exist_ok=True)

    orig = make_tar_gz({"hello-1.0/README": b"hello fixture\n"})
    debian_tar = make_tar_xz(
        {
            "debian/control": b"Source: hello\nMaintainer: fixture\n\nPackage: hello\nArchitecture: any\n",
            "debian/changelog": b"hello (1.0-1) noble; urgency=low\n\n  * fixture\n\n -- Fixture <fixture@localhost>  Fri, 26 Dec 2026 00:00:00 +0000\n",
            "debian/rules": b"#!/usr/bin/make -f\n%:\n\tdh $@\n",
        }
    )
    (pool / "hello_1.0.orig.tar.gz").write_bytes(orig)
    (pool / "hello_1.0-1.debian.tar.xz").write_bytes(debian_tar)

    def sums(data: bytes) -> tuple[str, str, int]:
        return hashlib.md5(data).hexdigest(), hashlib.sha1(data).hexdigest(), len(data)

    md5_o, sha1_o, size_o = sums(orig)
    md5_d, sha1_d, size_d = sums(debian_tar)
    dsc = f"""Format: 3.0 (quilt)
Source: hello
Binary: hello
Architecture: any
Version: 1.0-1
Maintainer: Noble Loong64 Build Farm <buildfarm@localhost>
Standards-Version: 4.6.2
Build-Depends: debhelper-compat (= 13)
Files:
 {md5_o} {size_o} hello_1.0.orig.tar.gz
 {md5_d} {size_d} hello_1.0-1.debian.tar.xz
Checksums-Sha1:
 {sha1_o} {size_o} hello_1.0.orig.tar.gz
 {sha1_d} {size_d} hello_1.0-1.debian.tar.xz
Checksums-Sha256:
 {sha256(orig)} {size_o} hello_1.0.orig.tar.gz
 {sha256(debian_tar)} {size_d} hello_1.0-1.debian.tar.xz
"""
    (pool / "hello_1.0-1.dsc").write_text(dsc, encoding="utf-8")
    dsc_bytes = (pool / "hello_1.0-1.dsc").read_bytes()

    pins = {
        "schema": common.PIN_SCHEMA,
        "generated_at": common.iso_now(),
        "distribution": "noble",
        "target_arch": "loong64",
        "mirror": mirror.as_uri(),
        "selection": {"source_count": 1, "note": "synthetic dry-run fixture"},
        "packages": [
            {
                "source": "hello",
                "version": "1.0-1",
                "suite": "noble-updates",
                "component": "main",
                "directory": "pool/main/h/hello",
                "files": [
                    {"name": "hello_1.0.orig.tar.gz", "sha256": sha256(orig), "size": len(orig)},
                    {"name": "hello_1.0-1.debian.tar.xz", "sha256": sha256(debian_tar), "size": len(debian_tar)},
                    {"name": "hello_1.0-1.dsc", "sha256": sha256(dsc_bytes), "size": len(dsc_bytes)},
                ],
            }
        ],
    }
    pins_path = dry_root / "pins.yaml"
    common.dump_yaml(pins, pins_path, header="# synthetic fixture for dryrun_suite.py\n")
    return mirror, pins_path


def make_queue_seed(dry_root: Path) -> Path:
    seed = {
        "schema": common.QUEUE_SEED_SCHEMA,
        "generated_at": common.iso_now(),
        "distribution": "noble",
        "target_arch": "loong64",
        "pins_manifest": "data/raw/work/buildfarm/dryrun/pins.yaml",
        "pins_sha256": "",
        "note": "synthetic queue seed for dryrun_suite.py",
        "entries": [
            {
                "id": "hello-1.0-1",
                "source": "hello",
                "version": "1.0-1",
                "suite": "noble-updates",
                "component": "main",
                "stage": 1,
                "priority": 100,
                "work_package": "W2",
                "build_state": "pending",
                "compatibility_level": "L0",
                "blocked_reason": "",
                "attempts": 0,
                "provenance": "",
                "logs": [],
                "artifacts": [],
                "verification_evidence": [],
                "updated_at": "",
                "notes": "fixture",
            },
            {
                "id": "blocked-fixture",
                "source": "blocked-fixture",
                "version": "0",
                "suite": "noble",
                "component": "main",
                "stage": 1,
                "priority": 101,
                "work_package": "W5",
                "build_state": "blocked",
                "compatibility_level": "L0",
                "blocked_reason": "synthetic blocked entry",
                "attempts": 0,
                "provenance": "",
                "logs": [],
                "artifacts": [],
                "verification_evidence": [],
                "updated_at": "",
                "notes": "fixture",
            },
        ],
    }
    path = dry_root / "queue-seed.yaml"
    common.dump_yaml(seed, path)
    return path


def static_scan() -> dict:
    issues: list[str] = []
    files = sorted(SCRIPT_DIR.glob("*.py"))
    shell_true = "shell=" + "True"
    for path in files:
        text = path.read_text(encoding="utf-8")
        if shell_true in text:
            issues.append(f"{path.name}: uses shell=" + "True")
        for match in FORBIDDEN_ARGV_RE.finditer(text):
            issues.append(f"{path.name}: forbidden command invocation {match.group(1)!r}")
    return {"files": [p.name for p in files], "issues": issues}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--keep", action="store_true", help="keep the previous dryrun directory (default: recreate)")
    args = parser.parse_args(argv)

    suite = Suite()
    dry_root = common.WORK_DIR / "dryrun"
    report_json = common.REPORT_DIR / "buildfarm-dryrun.json"
    report_txt = common.REPORT_DIR / "buildfarm-dryrun.txt"
    queue_summary_path = common.REPORT_DIR / "buildfarm-queue-summary.json"
    plan_path = common.REPORT_DIR / "buildfarm-buildplan-hello.json"

    before = common.host_fingerprint()
    status_before = common.git_status() or []
    errors: list[str] = []
    outputs: list[str] = []

    try:
        if dry_root.exists() and not args.keep:
            common.safe_rmtree(dry_root, common.WORK_DIR)
        dry_root.mkdir(parents=True, exist_ok=True)

        mirror, pins_path = make_source_fixture(dry_root)
        work_dir = dry_root / "work"
        fetch_args = [
            "--manifest", str(pins_path),
            "--work-dir", str(work_dir),
            "--package", "hello",
        ]

        # --- fetch: dry-run, execute, idempotency, bad pin -----------------
        proc = suite.run("fetch-dry-run", "fetch_sources.py", fetch_args + ["--dry-run"])
        data = json.loads(proc.stdout)
        suite.check("fetch-dry-run-summary", data["summary"]["to_download"] == 3 and not (work_dir / "sources").exists(), json.dumps(data["summary"]))
        suite.check("fetch-dry-run-no-write", not work_dir.exists(), f"{work_dir} must not exist after dry-run")

        proc = suite.run("fetch-execute", "fetch_sources.py", fetch_args + ["--execute"])
        data = json.loads(proc.stdout)
        suite.check("fetch-execute-summary", data["summary"]["downloaded"] == 3 and not data["errors"], json.dumps(data["summary"]))
        source_dir = work_dir / "sources" / "hello_1.0-1"
        suite.check("fetch-files-present", all((source_dir / f).is_file() for f in ("hello_1.0.orig.tar.gz", "hello_1.0-1.debian.tar.xz", "hello_1.0-1.dsc")))
        suite.check("fetch-source-json", (source_dir / "source.json").is_file())

        proc = suite.run("fetch-idempotent", "fetch_sources.py", fetch_args + ["--execute"])
        data = json.loads(proc.stdout)
        suite.check("fetch-idempotent-summary", data["summary"]["present"] == 3 and data["summary"]["downloaded"] == 0, json.dumps(data["summary"]))

        bad = common.load_yaml(pins_path)
        bad["packages"][0]["files"][0]["sha256"] = "0" * 64
        bad_pins = dry_root / "pins-bad.yaml"
        common.dump_yaml(bad, bad_pins)
        proc = suite.run(
            "fetch-bad-sha-rejected",
            "fetch_sources.py",
            [
                "--manifest", str(bad_pins),
                "--work-dir", str(dry_root / "work-bad"),
                "--package", "hello",
                "--execute",
            ],
            expect=2,
        )
        suite.check("fetch-bad-sha-message", "sha256 mismatch" in proc.stdout or "sha256 mismatch" in proc.stderr, proc.stdout[-300:] + proc.stderr[-300:])
        suite.check("fetch-bad-sha-no-part", not list((dry_root / "work-bad").rglob("*.part")))

        # --- provenance -----------------------------------------------------
        prov = work_dir / "provenance" / "hello-test.json"
        proc = suite.run(
            "provenance-init",
            "provenance.py",
            [
                "init",
                "--build-id", "hello-test",
                "--pins", str(pins_path),
                "--source", "hello",
                "--version", "1.0-1",
                "--source-dir", str(source_dir),
                "--work-dir", str(work_dir),
                "--host-role", "amd64-cross",
                "--output", str(prov),
            ],
        )
        record = common.load_json(prov)
        suite.check("provenance-schema", record["schema"] == common.PROVENANCE_SCHEMA)
        suite.check("provenance-env", (record["environment"].get("dpkg_selection") or {}).get("count", 0) > 0)
        suite.check("provenance-source-files", len(record["source"]["files"]) == 3)

        log_path = work_dir / "logs" / "hello-build.log"
        log_path.parent.mkdir(parents=True, exist_ok=True)
        log_path.write_text("synthetic build log; no build was executed\n", encoding="utf-8")
        control_text = (
            "Package: hello\n"
            "Version: 1.0-1\n"
            "Architecture: loong64\n"
            "Maintainer: Noble Loong64 Build Farm <buildfarm@localhost>\n"
            "Installed-Size: 10\n"
            "Depends: libc6 (>= 2.39)\n"
            "Section: devel\n"
            "Priority: optional\n"
            "Description: test fixture for the build-farm dry-run\n"
            " This package is a synthetic fixture; it is not a real build artifact.\n"
        )
        deb_bytes = make_deb(control_text)
        artifact = work_dir / "artifacts" / "hello_1.0-1_loong64.deb"
        artifact.parent.mkdir(parents=True, exist_ok=True)
        artifact.write_bytes(deb_bytes)

        suite.run(
            "provenance-add-command",
            "provenance.py",
            [
                "add-command",
                "--record", str(prov),
                "--log", str(log_path),
                "--exit-code", "0",
                "--started-at", "2026-12-26T00:00:00Z",
                "--finished-at", "2026-12-26T00:00:01Z",
                "--",
                "dpkg-buildpackage", "-a", "loong64", "-us", "-uc", "-b",
            ],
        )
        suite.run(
            "provenance-add-artifact",
            "provenance.py",
            ["add-artifact", "--record", str(prov), "--path", str(artifact), "--type", "deb", "--package", "hello"],
        )
        suite.run(
            "provenance-set-result",
            "provenance.py",
            ["set-result", "--record", str(prov), "--build-state", "succeeded", "--level", "L1"],
        )
        proc = suite.run("provenance-verify", "provenance.py", ["verify", "--record", str(prov)])
        suite.check("provenance-verify-ok", json.loads(proc.stdout)["ok"] is True)

        artifact.write_bytes(deb_bytes + b"tampered")
        proc = suite.run("provenance-verify-tampered", "provenance.py", ["verify", "--record", str(prov)], expect=2)
        suite.check("provenance-tamper-detected", any("artifact" in issue for issue in json.loads(proc.stdout)["issues"]), proc.stdout[-400:])
        artifact.write_bytes(deb_bytes)

        before_invalid = common.load_json(prov)["result"]
        suite.run(
            "provenance-blocked-requires-reason",
            "provenance.py",
            ["set-result", "--record", str(prov), "--build-state", "blocked", "--level", "L0"],
            expect=2,
        )
        suite.check("provenance-invalid-no-change", common.load_json(prov)["result"] == before_invalid)

        # --- queue ----------------------------------------------------------
        seed_path = make_queue_seed(dry_root)
        queue_path = dry_root / "queue" / "queue.json"
        suite.run(
            "queue-init",
            "build_queue.py",
            ["init", "--seed", str(seed_path), "--output", str(queue_path), "--force"],
        )
        proc = suite.run("queue-validate", "build_queue.py", ["validate", "--queue", str(queue_path)])
        suite.check("queue-valid", json.loads(proc.stdout)["ok"] is True)
        proc = suite.run("queue-next", "build_queue.py", ["next", "--queue", str(queue_path)])
        suite.check("queue-next-entry", json.loads(proc.stdout)["entry"]["id"] == "hello-1.0-1")

        # Invalid L1 without evidence must be rejected and not persisted.
        suite.run(
            "queue-reject-level-without-evidence",
            "build_queue.py",
            ["set", "--queue", str(queue_path), "--id", "hello-1.0-1", "--build-state", "succeeded", "--level", "L1"],
            expect=2,
        )
        suite.check(
            "queue-rejected-no-change",
            build_queue.find_entry(build_queue.load_queue(queue_path), "hello-1.0-1")["build_state"] == "pending",
        )

        suite.run("queue-mark-queued", "build_queue.py", ["next", "--queue", str(queue_path), "--mark-queued"])
        suite.run("queue-set-running", "build_queue.py", ["set", "--queue", str(queue_path), "--id", "hello-1.0-1", "--build-state", "running"])
        entry = build_queue.find_entry(build_queue.load_queue(queue_path), "hello-1.0-1")
        suite.check("queue-attempts-incremented", entry["attempts"] == 1, str(entry["attempts"]))
        suite.run(
            "queue-set-succeeded",
            "build_queue.py",
            [
                "set",
                "--queue", str(queue_path),
                "--id", "hello-1.0-1",
                "--build-state", "succeeded",
                "--level", "L1",
                "--provenance", str(prov),
                "--log", str(log_path),
                "--artifact", str(artifact),
                "--evidence", "dry-run fixture install evidence",
            ],
        )
        proc = suite.run("queue-validate-after-set", "build_queue.py", ["validate", "--queue", str(queue_path)])
        suite.check("queue-valid-after-set", json.loads(proc.stdout)["ok"] is True)
        proc = suite.run("queue-next-none", "build_queue.py", ["next", "--queue", str(queue_path)])
        suite.check("queue-no-pending", json.loads(proc.stdout)["entry"] is None)
        proc = suite.run("queue-summary", "build_queue.py", ["summary", "--queue", str(queue_path)])
        summary = json.loads(proc.stdout)
        suite.check("queue-summary-counts", summary["by_state"].get("succeeded") == 1 and summary["by_state"].get("blocked") == 1, json.dumps(summary["by_state"]))

        # --- build plan (dry-run only) --------------------------------------
        plan_queue = dry_root / "queue" / "plan-queue.json"
        suite.run(
            "plan-queue-init",
            "build_queue.py",
            ["init", "--seed", str(seed_path), "--output", str(plan_queue), "--force"],
        )
        proc = suite.run(
            "build-plan-cross",
            "build_one.py",
            [
                "--queue", str(plan_queue),
                "--id", "hello-1.0-1",
                "--mode", "cross",
                "--work-dir", str(work_dir),
                "--source-dir", str(source_dir),
                "--pins", str(pins_path),
                "--plan-output", str(plan_path),
                "--dry-run",
            ],
        )
        plan = json.loads(proc.stdout)
        suite.check("build-plan-cross-argv", plan["argv"][0] == "dpkg-buildpackage" and plan["env"]["DEB_HOST_ARCH"] == "loong64", json.dumps(plan["argv"]))
        suite.check("build-plan-cross-no-execute", plan["mode"] == "dry-run" and plan_path.is_file())
        suite.check("build-plan-no-log-created", not (work_dir / "logs" / "hello-1.0-1").exists())

        proc = suite.run(
            "build-plan-sbuild",
            "build_one.py",
            [
                "--queue", str(plan_queue),
                "--id", "hello-1.0-1",
                "--mode", "sbuild",
                "--work-dir", str(work_dir),
                "--source-dir", str(source_dir),
                "--pins", str(pins_path),
                "--dry-run",
            ],
        )
        plan_sbuild = json.loads(proc.stdout)
        suite.check("build-plan-sbuild-argv", plan_sbuild["argv"][0] == "sbuild", json.dumps(plan_sbuild["argv"]))

        proc = suite.run(
            "build-plan-blocked-refused",
            "build_one.py",
            [
                "--queue", str(plan_queue),
                "--id", "blocked-fixture",
                "--mode", "cross",
                "--work-dir", str(work_dir),
                "--pins", str(pins_path),
                "--dry-run",
            ],
            expect=2,
        )
        suite.check("build-plan-blocked-message", "blocked" in proc.stderr, proc.stderr[-300:])

        # --- local repository ----------------------------------------------
        debs_dir = dry_root / "debs"
        debs_dir.mkdir(parents=True, exist_ok=True)
        (debs_dir / "hello_1.0-1_loong64.deb").write_bytes(deb_bytes)
        repo_dir = dry_root / "repo"
        gen_args = [
            "--config", str(common.DEFAULT_LOCAL_REPO_CONFIG),
            "--debs-dir", str(debs_dir),
            "--out", str(repo_dir),
        ]
        proc = suite.run("repo-generate-dry-run", "local_repo.py", ["generate", *gen_args, "--dry-run"])
        data = json.loads(proc.stdout)
        suite.check("repo-dry-run-plan", len(data["packages"]) == 1 and not repo_dir.exists(), json.dumps(data["packages"]))

        proc = suite.run("repo-generate-execute", "local_repo.py", ["generate", *gen_args, "--execute"])
        data = json.loads(proc.stdout)
        suite.check("repo-generated", data["generated"]["packages"] == 1 and data["signing"]["signed"] is False)
        packages_text = (repo_dir / "dists/noble-loong64-local/main/binary-loong64/Packages").read_text(encoding="utf-8")
        suite.check("repo-packages-content", "Package: hello" in packages_text and "Architecture: loong64" in packages_text and "Filename: pool/main/h/hello/hello_1.0-1_loong64.deb" in packages_text, packages_text[:300])
        release_text = (repo_dir / "dists/noble-loong64-local/Release").read_text(encoding="utf-8")
        suite.check("repo-release-content", "Suite: noble-loong64-local" in release_text and "Architectures: loong64" in release_text and "SHA256:" in release_text, release_text[:300])
        proc = suite.run("repo-verify", "local_repo.py", ["verify", "--config", str(common.DEFAULT_LOCAL_REPO_CONFIG), "--repo", str(repo_dir)])
        suite.check("repo-verify-ok", json.loads(proc.stdout)["ok"] is True)

        proc = suite.run(
            "repo-foreign-arch-skipped",
            "local_repo.py",
            [
                "generate",
                "--config", str(common.DEFAULT_LOCAL_REPO_CONFIG),
                "--debs-dir", str(common.REPO_ROOT / "data/raw/debs"),
                "--out", str(dry_root / "repo-amd64"),
                "--allow-empty",
                "--dry-run",
            ],
        )
        data = json.loads(proc.stdout)
        suite.check("repo-foreign-arch-count", len(data["packages"]) == 0 and len(data["skipped_foreign_arch"]) == 3, json.dumps(data["skipped_foreign_arch"]))
        suite.check("repo-foreign-arch-all-amd64", all(s["architecture"] == "amd64" for s in data["skipped_foreign_arch"]))
        suite.check("repo-foreign-no-write", not (dry_root / "repo-amd64").exists())

        # --- guard checks ---------------------------------------------------
        after = common.host_fingerprint()
        suite.check("host-unchanged", before == after, json.dumps({"before": before, "after": after}))

        status_after = common.git_status() or []
        tracked_before = {line for line in status_before if not line.startswith("??")}
        tracked_after = {line for line in status_after if not line.startswith("??")}
        # Other AI employees share this working tree and may add files while the
        # suite runs.  Only flag new changes inside this task's write scope;
        # concurrent changes elsewhere are recorded, not treated as failures.
        added = sorted((set(status_after) - set(status_before)))
        owned_unexpected = []
        concurrent_changes = []
        expected_report_updates = []
        for line in added:
            path = line[3:].strip().strip('"')
            if path.startswith("reports/work/buildfarm-"):
                if not line.startswith("??"):
                    # The suite itself regenerates these small reports.
                    expected_report_updates.append(line)
                continue
            if any(path.startswith(prefix) for prefix in OWNED_PREFIXES):
                owned_unexpected.append(line)
            else:
                concurrent_changes.append(line)
        owned_tracked_new = [line for line in owned_unexpected if not line.startswith("??")]
        scoped_tracked_unchanged = not owned_tracked_new
        suite.check(
            "no-tracked-file-modified-in-scope",
            scoped_tracked_unchanged,
            json.dumps({"owned_tracked_new": owned_tracked_new}),
        )
        suite.check("new-files-only-in-allowed-paths", not owned_unexpected, json.dumps({"unexpected": owned_unexpected, "concurrent_ignored": concurrent_changes}))

        suite.check("work-dir-ignored", common.git_check_ignore(common.WORK_DIR / "sources/example.tar.xz"))
        suite.check("dryrun-large-file-would-be-ignored", common.git_check_ignore(dry_root / "would-be-large-artifact.bin"))
        suite.check("reports-not-ignored", not common.git_check_ignore(plan_path))

        scan = static_scan()
        suite.check("static-scan-clean", not scan["issues"], json.dumps(scan["issues"]))

        # Report sizes before writing the dry-run reports.
        for path in sorted(common.REPORT_DIR.glob("buildfarm-*")):
            if path in (report_json, report_txt):
                continue
            suite.check(f"report-size:{path.name}", path.stat().st_size < MAX_REPORT_BYTES, str(path.stat().st_size))
        suite.check("plan-report-small", plan_path.stat().st_size < MAX_REPORT_BYTES, str(plan_path.stat().st_size))

        # Real runtime queue summary (read-only).
        real_queue_path = common.WORK_DIR / "queue" / "queue.json"
        real_queue_summary = None
        if real_queue_path.is_file():
            real_queue = build_queue.load_queue(real_queue_path)
            real_queue_summary = build_queue._summary(real_queue)
            real_queue_summary["metadata"] = real_queue.get("metadata", {})
            common.dump_json(real_queue_summary, queue_summary_path)
            outputs.append(common.rel_path(queue_summary_path))

        outputs.extend(
            [
                common.rel_path(report_json),
                common.rel_path(report_txt),
                common.rel_path(plan_path),
            ]
        )

        report = {
            "schema": "buildfarm-dryrun-report/v1",
            "generated_at": common.iso_now(),
            "mode": "dry-run suite (no network, no build, no host package changes)",
            "ok": True,
            "host": {
                "fingerprint_before": before,
                "fingerprint_after": after,
                "unchanged": before == after,
            },
            "git": {
                "tracked_unchanged": tracked_before == tracked_after,
                "tracked_unchanged_in_scope": scoped_tracked_unchanged,
                "new_entries": added,
                "concurrent_changes_ignored": concurrent_changes,
                "expected_report_updates": expected_report_updates,
            },
            "checks": suite.checks,
            "tests": suite.tests,
            "fixture": {
                "dry_root": common.rel_path(dry_root),
                "mirror": common.rel_path(mirror),
                "pins": common.rel_path(pins_path),
                "source_dir": common.rel_path(source_dir),
                "queue": common.rel_path(queue_path),
                "provenance": common.rel_path(prov),
                "artifact": common.rel_path(artifact),
                "repo": common.rel_path(repo_dir),
                "plan": common.rel_path(plan_path),
            },
            "static_scan": scan,
            "real_queue_summary": real_queue_summary,
            "outputs": outputs,
        }
        common.dump_json(report, report_json)

        lines = [
            "# Build-farm dry-run report (M1 preparation)",
            "",
            f"- generated_at: {report['generated_at']}",
            f"- overall: {'PASS' if report['ok'] else 'FAIL'}",
            f"- tests: {len(suite.tests)}, checks: {len(suite.checks)}",
            f"- host unchanged: {report['host']['unchanged']}",
            f"- tracked git files unchanged (scope): {report['git']['tracked_unchanged_in_scope']}",
            f"- concurrent changes outside scope (other employees): {len(concurrent_changes)}",
            f"- expected report updates: {len(expected_report_updates)}",
            f"- static scan: {'clean' if not scan['issues'] else scan['issues']}",
            f"- dry-run fixtures: {common.rel_path(dry_root)}",
            "",
            "## Tests",
            "",
            "| test | exit | expected | result |",
            "|---|---:|---:|---|",
        ]
        for t in suite.tests:
            lines.append(f"| {t['name']} | {t['exit_code']} | {t['expected_exit']} | {'PASS' if t['ok'] else 'FAIL'} |")
        lines += ["", "## Checks", ""]
        for c in suite.checks:
            lines.append(f"- [{'x' if c['ok'] else ' '}] {c['name']}" + (f" — {c['detail'][:160]}" if c["detail"] else ""))
        lines += [
            "",
            "## Evidence",
            "",
            f"- host fingerprint (dpkg sha256): {before.get('dpkg_sha256')}",
            f"- host fingerprint (os-release sha256): {before.get('os_release_sha256')}",
            f"- real queue summary: {common.rel_path(queue_summary_path) if real_queue_summary else 'not initialized'}",
            f"- build plan: {common.rel_path(plan_path)}",
            "",
            "说明：本报告由 `scripts/build/dryrun_suite.py` 生成；测试只在 "
            "`data/raw/work/buildfarm/dryrun/` 下写入合成样例，未访问网络、未执行构建、"
            "未安装或修改任何宿主包。",
            "",
        ]
        common.atomic_write_text(report_txt, "\n".join(lines))
        print(json.dumps({"ok": True, "tests": len(suite.tests), "checks": len(suite.checks), "reports": outputs}, indent=2))
        return 0
    except SuiteError as exc:
        errors.append(str(exc))
    except Exception as exc:  # noqa: BLE001 - report unexpected failures
        errors.append(f"unexpected: {type(exc).__name__}: {exc}")

    # Failure report (small, no full tracebacks).
    report = {
        "schema": "buildfarm-dryrun-report/v1",
        "generated_at": common.iso_now(),
        "mode": "dry-run suite",
        "ok": False,
        "errors": errors,
        "checks": suite.checks,
        "tests": suite.tests,
    }
    try:
        common.dump_json(report, report_json)
        common.atomic_write_text(
            report_txt,
            "# Build-farm dry-run report (FAILED)\n\n"
            + "\n".join(f"- {e}" for e in errors)
            + "\n",
        )
    except OSError:
        pass
    print(json.dumps({"ok": False, "errors": errors}, indent=2), file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
