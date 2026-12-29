"""Shared helpers for the Noble Loong64 build-farm tooling (M1 preparation).

Standard library only.  Nothing in this module installs host packages or
modifies the host system: the only subprocess calls are read-only queries
(``dpkg-query``, ``--version`` probes, ``git status``/``git check-ignore``).

Conventions
-----------
* Mutable build-farm state lives under ``data/raw/work/buildfarm/`` which is
  git-ignored (``data/raw/*`` in .gitignore).  Only small reports under
  ``reports/work/buildfarm-*`` are meant to be committed.
* Manifests are YAML (PyYAML if available, otherwise JSON is accepted because
  JSON is a YAML subset).  Machine state (queue/provenance) is JSON.
"""
from __future__ import annotations

import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable

REPO_ROOT = Path(__file__).resolve().parents[2]
WORK_DIR = REPO_ROOT / "data" / "raw" / "work" / "buildfarm"
REPORT_DIR = REPO_ROOT / "reports" / "work"
MANIFEST_DIR = REPO_ROOT / "manifests"

TARGET_ARCH = "loong64"
TARGET_GNU_TYPE = "loongarch64-linux-gnu"
DISTRIBUTION = "noble"

PIN_SCHEMA = "buildfarm-source-pins/v1"
QUEUE_SCHEMA = "buildfarm-queue/v1"
QUEUE_SEED_SCHEMA = "buildfarm-queue-seed/v1"
PROVENANCE_SCHEMA = "buildfarm-provenance/v1"
STATUS_SCHEMA = "buildfarm-status-schema/v1"
LOCAL_REPO_SCHEMA = "buildfarm-local-repo/v1"

DEFAULT_PINS = MANIFEST_DIR / "buildfarm-source-pins.yaml"
DEFAULT_STATUS_SCHEMA = MANIFEST_DIR / "buildfarm-status-schema.yaml"
DEFAULT_LOCAL_REPO_CONFIG = MANIFEST_DIR / "buildfarm-local-repo.yaml"


# ---------------------------------------------------------------------------
# time / hashing / file records
# ---------------------------------------------------------------------------

def iso_now() -> str:
    """UTC timestamp, second precision, ``Z`` suffix."""
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def utc_stamp() -> str:
    """Compact UTC timestamp suitable for file names."""
    return datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: str | os.PathLike[str], chunk: int = 1 << 20) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        while True:
            block = fh.read(chunk)
            if not block:
                break
            h.update(block)
    return h.hexdigest()


def md5_file(path: str | os.PathLike[str], chunk: int = 1 << 20) -> str:
    h = hashlib.md5()
    with open(path, "rb") as fh:
        while True:
            block = fh.read(chunk)
            if not block:
                break
            h.update(block)
    return h.hexdigest()


def rel_path(path: str | os.PathLike[str], base: Path = REPO_ROOT) -> str:
    """Return a repo-relative path when possible, else an absolute path."""
    p = Path(path).resolve()
    try:
        return str(p.relative_to(base.resolve()))
    except ValueError:
        return str(p)


def file_record(path: str | os.PathLike[str], base: Path = REPO_ROOT) -> dict:
    p = Path(path)
    if not p.is_file():
        raise FileNotFoundError(f"not a regular file: {p}")
    return {
        "path": rel_path(p, base),
        "sha256": sha256_file(p),
        "size": p.stat().st_size,
    }


# ---------------------------------------------------------------------------
# YAML / JSON / atomic writes
# ---------------------------------------------------------------------------

def load_yaml(path: str | os.PathLike[str]) -> Any:
    """Load YAML with PyYAML; fall back to JSON if PyYAML is unavailable."""
    text = Path(path).read_text(encoding="utf-8")
    try:
        import yaml  # type: ignore
    except ImportError:
        try:
            return json.loads(text)
        except json.JSONDecodeError as exc:
            raise RuntimeError(
                f"PyYAML is not installed and {path} is not JSON: {exc}"
            ) from exc
    return yaml.safe_load(text)


def dump_yaml(data: Any, path: str | os.PathLike[str], header: str = "") -> None:
    """Write YAML (or JSON if PyYAML is unavailable) atomically."""
    try:
        import yaml  # type: ignore
    except ImportError:
        text = json.dumps(data, indent=2, ensure_ascii=False, sort_keys=False) + "\n"
    else:
        text = yaml.safe_dump(
            data,
            sort_keys=False,
            allow_unicode=True,
            default_flow_style=False,
            width=100,
        )
    atomic_write_text(path, header + text)


def load_json(path: str | os.PathLike[str]) -> Any:
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def dump_json(data: Any, path: str | os.PathLike[str]) -> None:
    atomic_write_text(
        path, json.dumps(data, indent=2, ensure_ascii=False, sort_keys=False) + "\n"
    )


def atomic_write_bytes(path: str | os.PathLike[str], data: bytes) -> None:
    p = Path(path)
    p.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=f".{p.name}.", suffix=".tmp", dir=str(p.parent))
    try:
        with os.fdopen(fd, "wb") as fh:
            fh.write(data)
            fh.flush()
            os.fsync(fh.fileno())
        os.chmod(tmp, 0o644)
        os.replace(tmp, p)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def atomic_write_text(path: str | os.PathLike[str], text: str) -> None:
    atomic_write_bytes(path, text.encode("utf-8"))


def ensure_under(path: str | os.PathLike[str], root: str | os.PathLike[str]) -> Path:
    """Resolve *path* and fail unless it is inside *root*."""
    p = Path(path).resolve()
    r = Path(root).resolve()
    if p != r and r not in p.parents:
        raise ValueError(f"refusing path outside {r}: {p}")
    return p


def safe_rmtree(path: str | os.PathLike[str], root: str | os.PathLike[str]) -> None:
    """Remove a directory tree only if it is strictly inside *root*."""
    p = Path(path).resolve()
    r = Path(root).resolve()
    if p == r or r not in p.parents:
        raise ValueError(f"refusing to remove path outside {r}: {p}")
    if p.is_symlink():
        raise ValueError(f"refusing to remove symlink: {p}")
    shutil.rmtree(p)


def guard_work_output(path: str | os.PathLike[str], work_dir: str | os.PathLike[str]) -> Path:
    """Mutable build-farm outputs must stay under the chosen work directory."""
    return ensure_under(path, work_dir)


def guard_report_output(path: str | os.PathLike[str]) -> Path:
    """Reports may only be small files under reports/work/buildfarm-*."""
    p = ensure_under(path, REPORT_DIR)
    if not p.name.startswith("buildfarm-"):
        raise ValueError(f"report files must be named buildfarm-*: {p}")
    return p


# ---------------------------------------------------------------------------
# Debian control / dsc parsing
# ---------------------------------------------------------------------------

def iter_deb822(fh: Iterable[str]):
    """Stream stanzas from an open control-index file (low memory)."""
    cur: dict[str, str] = {}
    key: str | None = None
    for raw in fh:
        line = raw.rstrip("\r\n")
        if not line.strip():
            if cur:
                yield cur
                cur = {}
                key = None
            continue
        if line[0] in " \t" and key is not None:
            cur[key] += "\n" + line
        elif ":" in line:
            key, val = line.split(":", 1)
            key = key.strip()
            cur[key] = val.strip()
        else:
            key = None
    if cur:
        yield cur


def parse_deb822(text: str) -> list[dict[str, str]]:
    """Parse Debian control stanzas.  Continuation lines keep their leading space."""
    stanzas: list[dict[str, str]] = []
    cur: dict[str, str] = {}
    key: str | None = None
    for raw in text.replace("\r\n", "\n").split("\n"):
        line = raw.rstrip()
        if not line.strip():
            if cur:
                stanzas.append(cur)
                cur = {}
                key = None
            continue
        if line[0] in " \t" and key is not None:
            cur[key] += "\n" + line
        elif ":" in line:
            key, val = line.split(":", 1)
            key = key.strip()
            cur[key] = val.strip()
        else:
            # Non-field line (e.g. PGP armor) outside a stanza: ignore.
            key = None
    if cur:
        stanzas.append(cur)
    return stanzas


def parse_checksum_lines(text: str, expected_len: int | None = None) -> list[dict]:
    """Parse ``<hex> <size> <name>`` lines from Files/Checksums-* fields."""
    out: list[dict] = []
    for line in text.splitlines():
        parts = line.split()
        if len(parts) != 3:
            continue
        digest, size, name = parts
        if expected_len is not None and len(digest) != expected_len:
            continue
        if not digest.isalnum() or not size.isdigit():
            continue
        out.append({"name": name, "digest": digest, "size": int(size)})
    return out


def dsc_body(text: str) -> str:
    """Strip optional PGP clearsign armor from a .dsc and return the body."""
    text = text.replace("\r\n", "\n")
    if "-----BEGIN PGP SIGNED MESSAGE-----" not in text:
        return text
    lines = text.split("\n")
    start = lines.index("-----BEGIN PGP SIGNED MESSAGE-----") + 1
    # Skip armor headers (Hash:, Comment:) and the following blank line.
    while start < len(lines) and lines[start].strip() and ":" in lines[start]:
        start += 1
    if start < len(lines) and not lines[start].strip():
        start += 1
    body: list[str] = []
    for line in lines[start:]:
        if line.startswith("-----BEGIN PGP SIGNATURE-----"):
            break
        body.append(line)
    return "\n".join(body)


def parse_dsc_checksums(text: str) -> tuple[dict[str, str], dict[str, str]]:
    """Return (source/version fields, name -> sha256) from a .dsc body."""
    stanzas = parse_deb822(dsc_body(text))
    if not stanzas:
        raise ValueError("empty .dsc")
    dsc = stanzas[0]
    sums = parse_checksum_lines(dsc.get("Checksums-Sha256", ""), expected_len=64)
    return dsc, {s["name"]: s["digest"] for s in sums}


# ---------------------------------------------------------------------------
# Source pins
# ---------------------------------------------------------------------------

def load_pins(path: str | os.PathLike[str] = DEFAULT_PINS) -> dict:
    data = load_yaml(path)
    if not isinstance(data, dict) or data.get("schema") != PIN_SCHEMA:
        raise ValueError(f"{path}: not a {PIN_SCHEMA} manifest")
    if not isinstance(data.get("packages"), list):
        raise ValueError(f"{path}: missing packages list")
    return data


def find_pin(pins: dict, source: str, version: str | None = None) -> dict:
    matches = [
        p
        for p in pins["packages"]
        if p.get("source") == source and (version is None or p.get("version") == version)
    ]
    if not matches:
        raise KeyError(f"source not pinned: {source}" + (f" {version}" if version else ""))
    if len(matches) > 1:
        raise ValueError(
            f"ambiguous pins for {source}"
            + (f" {version}" if version else "")
            + f": {[m.get('version') for m in matches]}"
        )
    return matches[0]


def validate_dsc_text(text: str, pin: dict) -> None:
    """Validate a .dsc against a pin entry; raise ValueError on mismatch."""
    dsc, sums = parse_dsc_checksums(text)
    if dsc.get("Source") != pin["source"]:
        raise ValueError(
            f"dsc Source {dsc.get('Source')!r} != pin source {pin['source']!r}"
        )
    if dsc.get("Version") != pin["version"]:
        raise ValueError(
            f"dsc Version {dsc.get('Version')!r} != pin version {pin['version']!r}"
        )
    if not sums:
        raise ValueError("dsc has no Checksums-Sha256 field")
    pin_by_name = {f["name"]: f for f in pin["files"]}
    dsc_names = {n for n in pin_by_name if n.endswith(".dsc")}
    expected = set(pin_by_name) - dsc_names
    actual = set(sums)
    missing = sorted(expected - actual)
    unexpected = sorted(actual - expected)
    if missing:
        raise ValueError(f"pinned files not listed in dsc Checksums-Sha256: {missing}")
    if unexpected:
        raise ValueError(f"dsc lists files not present in pins: {unexpected}")
    for f in pin["files"]:
        if f["name"] in dsc_names:
            continue
        if sums.get(f["name"]) != f["sha256"]:
            raise ValueError(f"dsc sha256 mismatch for {f['name']}")


def verify_source_dir(pin: dict, source_dir: str | os.PathLike[str], require_dsc: bool = True) -> list[str]:
    """Verify every pinned file in *source_dir*; return a list of problems."""
    issues: list[str] = []
    sd = Path(source_dir)
    dsc_names = [f["name"] for f in pin["files"] if f["name"].endswith(".dsc")]
    for f in pin["files"]:
        p = sd / f["name"]
        if not p.is_file():
            issues.append(f"missing file: {p}")
            continue
        actual = sha256_file(p)
        if actual != f["sha256"]:
            issues.append(
                f"sha256 mismatch: {p.name} expected {f['sha256']} got {actual}"
            )
        if p.stat().st_size != f["size"]:
            issues.append(
                f"size mismatch: {p.name} expected {f['size']} got {p.stat().st_size}"
            )
    if require_dsc:
        if not dsc_names:
            issues.append("pins contain no .dsc file")
        else:
            dsc_path = sd / dsc_names[0]
            if dsc_path.is_file():
                try:
                    validate_dsc_text(dsc_path.read_text(encoding="utf-8", errors="replace"), pin)
                except ValueError as exc:
                    issues.append(f"dsc validation: {exc}")
    return issues


# ---------------------------------------------------------------------------
# Read-only host snapshots
# ---------------------------------------------------------------------------

def run_readonly(argv: list[str], timeout: int = 30) -> str | None:
    """Run a read-only command and return stdout, or None when unavailable."""
    try:
        proc = subprocess.run(
            argv,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=timeout,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    if proc.returncode != 0:
        return None
    return proc.stdout


def read_os_release(path: str = "/etc/os-release") -> dict[str, str]:
    out: dict[str, str] = {}
    p = Path(path)
    if not p.is_file():
        return out
    for line in p.read_text(encoding="utf-8", errors="replace").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        val = val.strip()
        if len(val) >= 2 and val[0] == val[-1] and val[0] in "\"'":
            val = val[1:-1]
        out[key.strip()] = val
    return out


def dpkg_selection() -> dict | None:
    """Snapshot installed dpkg packages (read-only)."""
    out = run_readonly(
        ["dpkg-query", "-W", "-f=${Package}\t${Version}\t${Architecture}\n"]
    )
    if out is None:
        return None
    lines = sorted(line for line in out.splitlines() if line.strip())
    payload = ("\n".join(lines) + "\n").encode("utf-8")
    return {"count": len(lines), "sha256": sha256_bytes(payload), "packages": lines}


def apt_sources_snapshot() -> list[dict]:
    files: list[Path] = []
    main = Path("/etc/apt/sources.list")
    if main.is_file():
        files.append(main)
    d = Path("/etc/apt/sources.list.d")
    if d.is_dir():
        files.extend(sorted(p for p in d.iterdir() if p.suffix in (".list", ".sources") and p.is_file()))
    out = []
    for p in files:
        out.append({"path": str(p), "sha256": sha256_file(p), "size": p.stat().st_size})
    return out


def _first_line(text: str | None) -> str | None:
    if not text:
        return None
    for line in text.splitlines():
        line = line.strip()
        if line:
            return line[:300]
    return None


def tool_versions() -> dict[str, dict]:
    probes = {
        "dpkg": ["dpkg", "--version"],
        "dpkg-buildpackage": ["dpkg-buildpackage", "--version"],
        "gcc": ["gcc", "--version"],
        "loongarch64-linux-gnu-gcc": ["loongarch64-linux-gnu-gcc", "--version"],
        "loongarch64-linux-gnu-gcc-13": ["loongarch64-linux-gnu-gcc-13", "--version"],
        "loongarch64-linux-gnu-g++-13": ["loongarch64-linux-gnu-g++-13", "--version"],
        "qemu-loongarch64-static": ["qemu-loongarch64-static", "--version"],
        "dh": ["dh", "--version"],
        "quilt": ["quilt", "--version"],
        "gperf": ["gperf", "--version"],
        "sbuild": ["sbuild", "--version"],
        "debootstrap": ["debootstrap", "--version"],
        "gpg": ["gpg", "--version"],
        "git": ["git", "--version"],
        "python3": [sys.executable, "--version"],
    }
    out: dict[str, dict] = {}
    for name, argv in probes.items():
        path = shutil.which(argv[0]) if not os.path.isabs(argv[0]) else argv[0]
        if name == "python3":
            path = sys.executable
        out[name] = {
            "path": path,
            "version": _first_line(run_readonly(argv, timeout=15)) if path else None,
        }
    return out


def env_snapshot() -> dict:
    """Read-only snapshot of the build environment for provenance records."""
    return {
        "captured_at": iso_now(),
        "hostname": platform.node(),
        "platform": {
            "system": platform.system(),
            "release": platform.release(),
            "machine": platform.machine(),
            "python": platform.python_version(),
        },
        "os_release": read_os_release(),
        "dpkg_selection": dpkg_selection(),
        "apt_sources": apt_sources_snapshot(),
        "tools": tool_versions(),
    }


def host_fingerprint() -> dict:
    """Small fingerprint used to prove a dry-run did not change the host."""
    dp = dpkg_selection()
    osrel = read_os_release()
    apts = apt_sources_snapshot()
    return {
        "dpkg_count": dp["count"] if dp else None,
        "dpkg_sha256": dp["sha256"] if dp else None,
        "os_release_sha256": sha256_bytes(
            json.dumps(osrel, sort_keys=True, ensure_ascii=False).encode("utf-8")
        ),
        "apt_sources_sha256": sha256_bytes(
            json.dumps(apts, sort_keys=True, ensure_ascii=False).encode("utf-8")
        ),
    }


# ---------------------------------------------------------------------------
# git helpers (read-only)
# ---------------------------------------------------------------------------

def git_status() -> list[str] | None:
    out = run_readonly(
        ["git", "-C", str(REPO_ROOT), "status", "--porcelain=v1", "-uall"]
    )
    return out.splitlines() if out is not None else None


def git_check_ignore(path: str | os.PathLike[str]) -> bool:
    p = Path(path)
    try:
        p = p.resolve().relative_to(REPO_ROOT)
    except ValueError:
        p = Path(os.path.relpath(Path(path).resolve(), REPO_ROOT))
    try:
        proc = subprocess.run(
            ["git", "-C", str(REPO_ROOT), "check-ignore", "-q", "--", str(p)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
    except OSError:
        return False
    return proc.returncode == 0


# ---------------------------------------------------------------------------
# Debian version comparison (same semantics as scripts/lib_control.py)
# ---------------------------------------------------------------------------

def _order(c: str) -> int:
    if c.isdigit():
        return 0
    if c.isalpha():
        return ord(c)
    if c == "~":
        return -1
    return ord(c) + 256


def _verrevcmp(a: str, b: str) -> int:
    i = j = 0
    la, lb = len(a), len(b)
    while i < la or j < lb:
        while (i < la and not a[i].isdigit()) or (j < lb and not b[j].isdigit()):
            ac = _order(a[i]) if i < la and not a[i].isdigit() else 0
            bc = _order(b[j]) if j < lb and not b[j].isdigit() else 0
            if ac != bc:
                return ac - bc
            i += 1
            j += 1
        while i < la and a[i] == "0":
            i += 1
        while j < lb and b[j] == "0":
            j += 1
        first_diff = 0
        while i < la and a[i].isdigit() and j < lb and b[j].isdigit():
            if first_diff == 0:
                first_diff = ord(a[i]) - ord(b[j])
            i += 1
            j += 1
        if i < la and a[i].isdigit():
            return 1
        if j < lb and b[j].isdigit():
            return -1
        if first_diff:
            return first_diff
    return 0


def _split_version(v: str) -> tuple[int, str, str]:
    epoch = 0
    if ":" in v:
        e, v = v.split(":", 1)
        epoch = int(e)
    if "-" in v:
        upstream, rev = v.rsplit("-", 1)
    else:
        upstream, rev = v, ""
    return epoch, upstream, rev


def dpkg_version_compare(a: str, b: str) -> int:
    """Return -1, 0 or 1 following dpkg's version comparison rules."""
    ea, ua, ra = _split_version(a)
    eb, ub, rb = _split_version(b)
    if ea != eb:
        return -1 if ea < eb else 1
    c = _verrevcmp(ua, ub)
    if c:
        return -1 if c < 0 else 1
    c = _verrevcmp(ra, rb)
    if c:
        return -1 if c < 0 else 1
    return 0


def sanitize_id(text: str) -> str:
    """Make a safe identifier/file-name fragment."""
    return re.sub(r"[^A-Za-z0-9.+~_-]", "_", text)


def source_dir_for(pin: dict, work_dir: str | os.PathLike[str] = WORK_DIR) -> Path:
    """Canonical directory for one fetched source package."""
    return Path(work_dir) / "sources" / sanitize_id(f"{pin['source']}_{pin['version']}")


def json_stdout(data: Any) -> None:
    print(json.dumps(data, indent=2, ensure_ascii=False, sort_keys=False))
