#!/usr/bin/env python3
"""Generate or verify a small local APT repository for M1 testing.

This is a **temporary** repository helper: unsigned by default and intended for
``deb [trusted=yes]`` local tests only.  M3 replaces it with the formal,
signed project repository.

Layout (created under ``data/raw/work/buildfarm/`` by default)::

    <out>/pool/<component>/<prefix>/<source>/<file>.deb
    <out>/dists/<suite>/<component>/binary-loong64/Packages
    <out>/dists/<suite>/<component>/binary-loong64/Packages.gz
    <out>/dists/<suite>/Release
    <out>/dists/<suite>/InRelease          (only with --sign-key)
    <out>/dists/<suite>/Release.gpg        (only with --sign-key)

The generator parses ``.deb`` control data itself (ar + tar.gz/xz/bz2) and
falls back to ``dpkg-deb -f`` for zstd-compressed control members.  It never
installs packages and only copies files under the chosen output directory.
"""
from __future__ import annotations

import argparse
import email.utils
import gzip
import hashlib
import io
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import buildfarm_common as common  # noqa: E402

PACKAGE_FIELD_ORDER = [
    "Package",
    "Source",
    "Version",
    "Architecture",
    "Multi-Arch",
    "Maintainer",
    "Installed-Size",
    "Pre-Depends",
    "Depends",
    "Recommends",
    "Suggests",
    "Enhances",
    "Conflicts",
    "Breaks",
    "Replaces",
    "Provides",
    "Section",
    "Priority",
    "Homepage",
    "Built-Using",
    "Description",
]


def load_config(path: str | Path) -> dict:
    cfg = common.load_yaml(path)
    if not isinstance(cfg, dict) or cfg.get("schema") != common.LOCAL_REPO_SCHEMA:
        raise ValueError(f"{path}: not a {common.LOCAL_REPO_SCHEMA} manifest")
    if cfg.get("architecture") != common.TARGET_ARCH:
        raise ValueError(
            f"{path}: architecture must be {common.TARGET_ARCH}, got {cfg.get('architecture')!r}"
        )
    for key in ("suite", "component"):
        if not cfg.get(key):
            raise ValueError(f"{path}: missing {key}")
    return cfg


def read_ar_member(deb_path: Path, predicate) -> tuple[str, bytes] | None:
    """Return (name, data) for the first ar member matching predicate."""
    with open(deb_path, "rb") as fh:
        if fh.read(8) != b"!<arch>\n":
            raise ValueError(f"{deb_path}: not an ar archive")
        long_names = b""
        while True:
            header = fh.read(60)
            if not header:
                return None
            if len(header) < 60:
                raise ValueError(f"{deb_path}: truncated ar header")
            raw_name = header[:16].decode("utf-8", errors="replace").strip()
            size_text = header[48:58].decode("ascii", errors="replace").strip()
            size = int(size_text or "0")
            data_start = fh.tell()
            if raw_name == "//":
                long_names = fh.read(size)
                fh.seek(data_start + size + (size & 1))
                continue
            name = raw_name.rstrip("/")
            if name.startswith("/") and name[1:].isdigit():
                offset = int(name[1:])
                end = long_names.find(b"/\n", offset)
                if end < 0:
                    end = long_names.find(b"\n", offset)
                name = long_names[offset:end].decode("utf-8", errors="replace")
            if predicate(name):
                return name, fh.read(size)
            fh.seek(data_start + size + (size & 1))


def control_text(deb_path: Path) -> str:
    """Extract the control stanza from a .deb."""
    member = read_ar_member(deb_path, lambda n: n.startswith("control.tar"))
    if member is None:
        raise ValueError(f"{deb_path}: no control.tar member")
    name, data = member
    if name.endswith(".zst"):
        out = common.run_readonly(["dpkg-deb", "-f", str(deb_path)])
        if out is None:
            raise ValueError(
                f"{deb_path}: zstd control.tar requires dpkg-deb (not available or failed)"
            )
        return out
    modes = {".gz": "r:gz", ".xz": "r:xz", ".bz2": "r:bz2", "": "r:"}
    suffix = Path(name).suffix
    mode = modes.get(suffix)
    if mode is None:
        raise ValueError(f"{deb_path}: unsupported control.tar compression: {name}")
    with tarfile.open(fileobj=io.BytesIO(data), mode=mode) as tf:
        for member_info in tf.getmembers():
            if member_info.name.lstrip("./") == "control":
                fh = tf.extractfile(member_info)
                if fh is None:
                    break
                return fh.read().decode("utf-8", errors="replace")
    raise ValueError(f"{deb_path}: control file not found in {name}")


def read_control(deb_path: Path) -> dict[str, str]:
    stanzas = common.parse_deb822(control_text(deb_path))
    if not stanzas:
        raise ValueError(f"{deb_path}: empty control")
    return stanzas[0]


def pool_prefix(name: str) -> str:
    if name.startswith("lib") and len(name) >= 4:
        return name[:4]
    return name[0]


def format_stanza(control: dict[str, str], filename: str, size: int, md5: str, sha1: str, sha256: str) -> str:
    out: list[str] = []
    emitted: set[str] = set()
    for key in PACKAGE_FIELD_ORDER:
        if key in control:
            out.append(f"{key}: {control[key]}")
            emitted.add(key)
    for key in sorted(control):
        if key not in emitted:
            out.append(f"{key}: {control[key]}")
    out.extend(
        [
            f"Filename: {filename}",
            f"Size: {size}",
            f"MD5sum: {md5}",
            f"SHA1: {sha1}",
            f"SHA256: {sha256}",
        ]
    )
    return "\n".join(out) + "\n"


def index_packages(debs_dir: Path, cfg: dict, allow_empty: bool) -> tuple[list[dict], list[dict]]:
    """Parse debs read-only; return (target packages, skipped foreign packages)."""
    packages: list[dict] = []
    skipped: list[dict] = []
    for deb in sorted(debs_dir.rglob("*.deb")):
        control = read_control(deb)
        arch = control.get("Architecture", "")
        pkg_name = control.get("Package", "")
        version = control.get("Version", "")
        if arch not in (common.TARGET_ARCH, "all"):
            skipped.append({"path": str(deb), "package": pkg_name, "version": version, "architecture": arch})
            continue
        source = control.get("Source", pkg_name).split(" ")[0]
        filename = f"pool/{cfg['component']}/{pool_prefix(source)}/{source}/{deb.name}"
        packages.append(
            {
                "deb": deb,
                "control": control,
                "source": source,
                "package": pkg_name,
                "version": version,
                "architecture": arch,
                "filename": filename,
                "sha256": common.sha256_file(deb),
                "md5": common.md5_file(deb),
                "sha1": _sha1_file(deb),
                "size": deb.stat().st_size,
            }
        )
    seen: dict[tuple[str, str, str], Path] = {}
    for p in packages:
        key = (p["package"], p["version"], p["architecture"])
        if key in seen:
            raise ValueError(
                f"duplicate package in repository input: {p['package']} {p['version']} "
                f"{p['architecture']}: {seen[key]} and {p['deb']}"
            )
        seen[key] = p["deb"]
    if not packages and not allow_empty:
        raise ValueError(
            f"no {common.TARGET_ARCH}/all .deb files found in {debs_dir}; use --allow-empty to override"
        )
    return packages, skipped


def _sha1_file(path: Path) -> str:
    h = hashlib.sha1()
    with open(path, "rb") as fh:
        while True:
            block = fh.read(1 << 20)
            if not block:
                break
            h.update(block)
    return h.hexdigest()


def _release_checksum_lines(entries: list[tuple[str, int, str, str, str, str]]) -> dict[str, str]:
    """entries: (relpath, size, md5, sha1, sha256, sha512)"""
    sections = {"MD5Sum": [], "SHA1": [], "SHA256": [], "SHA512": []}
    for relpath, size, md5, sha1, sha256, sha512 in entries:
        sections["MD5Sum"].append(f" {md5} {size} {relpath}")
        sections["SHA1"].append(f" {sha1} {size} {relpath}")
        sections["SHA256"].append(f" {sha256} {size} {relpath}")
        sections["SHA512"].append(f" {sha512} {size} {relpath}")
    return {k: "\n".join(v) for k, v in sections.items()}


def _sha512_file(path: Path) -> str:
    h = hashlib.sha512()
    with open(path, "rb") as fh:
        while True:
            block = fh.read(1 << 20)
            if not block:
                break
            h.update(block)
    return h.hexdigest()


def _gzip_bytes(data: bytes) -> bytes:
    return gzip.compress(data, compresslevel=9, mtime=0)


def generate(cfg: dict, debs_dir: Path, out_dir: Path, sign_key: str | None, dry_run: bool, allow_empty: bool) -> dict:
    packages, skipped = index_packages(debs_dir, cfg, allow_empty)
    suite = cfg["suite"]
    component = cfg["component"]
    arch = cfg["architecture"]
    dist_dir = out_dir / "dists" / suite
    pkg_dir = dist_dir / component / f"binary-{arch}"
    plan = {
        "mode": "dry-run" if dry_run else "execute",
        "config_suite": suite,
        "component": component,
        "architecture": arch,
        "out_dir": common.rel_path(out_dir),
        "packages": [
            {
                "package": p["package"],
                "version": p["version"],
                "architecture": p["architecture"],
                "source": p["source"],
                "filename": p["filename"],
                "sha256": p["sha256"],
                "size": p["size"],
            }
            for p in packages
        ],
        "skipped_foreign_arch": skipped,
        "planned_files": [
            common.rel_path(pkg_dir / "Packages"),
            common.rel_path(pkg_dir / "Packages.gz"),
            common.rel_path(dist_dir / "Release"),
        ],
        "signing": {
            "enabled": bool(sign_key),
            "key_id": sign_key or "",
            "note": "signing path is a skeleton and has not been validated in M0/M1-prep",
        },
        "warnings": [],
    }
    if skipped:
        plan["warnings"].append(
            f"skipped {len(skipped)} foreign-architecture .deb file(s); only {arch}/all are indexed"
        )
    if not sign_key:
        plan["warnings"].append(
            "repository is unsigned; use deb [trusted=yes] only for M1 local tests"
        )
    if dry_run:
        return plan

    # Copy pool files.
    for p in packages:
        dest = out_dir / p["filename"]
        dest.parent.mkdir(parents=True, exist_ok=True)
        if dest.exists():
            if common.sha256_file(dest) != p["sha256"]:
                raise ValueError(f"pool file already exists with different content: {dest}")
        else:
            shutil.copy2(p["deb"], dest)

    stanzas = [
        format_stanza(p["control"], p["filename"], p["size"], p["md5"], p["sha1"], p["sha256"])
        for p in packages
    ]
    packages_text = "\n".join(stanzas)
    if packages_text and not packages_text.endswith("\n"):
        packages_text += "\n"
    packages_bytes = packages_text.encode("utf-8")
    packages_gz = _gzip_bytes(packages_bytes)
    pkg_dir.mkdir(parents=True, exist_ok=True)
    common.atomic_write_bytes(pkg_dir / "Packages", packages_bytes)
    common.atomic_write_bytes(pkg_dir / "Packages.gz", packages_gz)

    rel_packages = f"{component}/binary-{arch}/Packages"
    rel_packages_gz = f"{component}/binary-{arch}/Packages.gz"
    entries = []
    for rel, data in ((rel_packages, packages_bytes), (rel_packages_gz, packages_gz)):
        entries.append(
            (
                rel,
                len(data),
                hashlib.md5(data).hexdigest(),
                hashlib.sha1(data).hexdigest(),
                hashlib.sha256(data).hexdigest(),
                hashlib.sha512(data).hexdigest(),
            )
        )
    checks = _release_checksum_lines(entries)
    release = [
        f"Origin: {cfg.get('origin', 'Noble Loong64 Local')}",
        f"Label: {cfg.get('label', 'Noble Loong64 Local')}",
        f"Suite: {suite}",
        f"Codename: {suite}",
        f"Date: {email.utils.formatdate(usegmt=True)}",
        f"Architectures: {arch}",
        f"Components: {component}",
        f"Description: {cfg.get('description', 'Temporary local APT repository for M1 testing')}",
        f"MD5Sum:\n{checks['MD5Sum']}",
        f"SHA1:\n{checks['SHA1']}",
        f"SHA256:\n{checks['SHA256']}",
        f"SHA512:\n{checks['SHA512']}",
    ]
    release_text = "\n".join(release) + "\n"
    release_path = dist_dir / "Release"
    common.atomic_write_text(release_path, release_text)

    signing_result = {"enabled": False, "signed": False}
    if sign_key:
        signing = cfg.get("signing") or {}
        base = ["gpg", "--batch", "--yes", "--local-user", sign_key, "--pinentry-mode", "loopback"]
        passphrase_file = signing.get("passphrase_file") or ""
        if passphrase_file:
            base += ["--passphrase-file", passphrase_file]
        inrelease = dist_dir / "InRelease"
        release_gpg = dist_dir / "Release.gpg"
        commands = [
            base + ["--clearsign", "--output", str(inrelease), str(release_path)],
            base + ["--armor", "--detach-sign", "--output", str(release_gpg), str(release_path)],
        ]
        if not shutil.which("gpg"):
            raise ValueError("gpg not found; cannot sign repository")
        for cmd in commands:
            proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, check=False)
            if proc.returncode != 0:
                raise ValueError(f"gpg signing failed: {' '.join(cmd)}: {proc.stderr.strip()}")
        signing_result = {"enabled": True, "signed": True, "key_id": sign_key}

    plan["signing"] = {**plan["signing"], **signing_result}
    plan["generated"] = {
        "packages": len(packages),
        "packages_sha256": hashlib.sha256(packages_bytes).hexdigest(),
        "release_sha256": hashlib.sha256(release_text.encode("utf-8")).hexdigest(),
    }
    return plan


def verify_repo(cfg: dict, repo_dir: Path) -> list[str]:
    issues: list[str] = []
    suite = cfg["suite"]
    component = cfg["component"]
    arch = cfg["architecture"]
    dist_dir = repo_dir / "dists" / suite
    release_path = dist_dir / "Release"
    if not release_path.is_file():
        return [f"missing Release: {release_path}"]
    stanzas = common.parse_deb822(release_path.read_text(encoding="utf-8", errors="replace"))
    if not stanzas:
        return ["empty Release"]
    release = stanzas[0]
    for field, algo in (("MD5Sum", "md5"), ("SHA1", "sha1"), ("SHA256", "sha256"), ("SHA512", "sha512")):
        for line in release.get(field, "").splitlines():
            parts = line.split()
            if len(parts) != 3:
                continue
            digest, size, rel = parts
            target = dist_dir / rel
            if not target.is_file():
                issues.append(f"Release {field}: missing {rel}")
                continue
            data = target.read_bytes()
            if len(data) != int(size):
                issues.append(f"Release {field}: size mismatch for {rel}")
            h = hashlib.new(algo)
            h.update(data)
            if h.hexdigest() != digest:
                issues.append(f"Release {field}: digest mismatch for {rel}")
    packages_path = dist_dir / component / f"binary-{arch}" / "Packages"
    if not packages_path.is_file():
        issues.append(f"missing Packages: {packages_path}")
        return issues
    gz_path = packages_path.with_name("Packages.gz")
    if gz_path.is_file():
        if gzip.decompress(gz_path.read_bytes()) != packages_path.read_bytes():
            issues.append("Packages.gz does not match Packages")
    for stanza in common.parse_deb822(packages_path.read_text(encoding="utf-8", errors="replace")):
        filename = stanza.get("Filename", "")
        target = repo_dir / filename
        if not target.is_file():
            issues.append(f"Packages: missing file {filename}")
            continue
        if target.stat().st_size != int(stanza.get("Size", "-1")):
            issues.append(f"Packages: size mismatch for {filename}")
        if common.sha256_file(target) != stanza.get("SHA256"):
            issues.append(f"Packages: sha256 mismatch for {filename}")
    return issues


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    p_gen = sub.add_parser("generate", help="index .deb files into a local repository")
    p_gen.add_argument("--config", default=str(common.DEFAULT_LOCAL_REPO_CONFIG))
    p_gen.add_argument("--debs-dir", required=True)
    p_gen.add_argument("--out", default=str(common.WORK_DIR / "repo"))
    p_gen.add_argument("--sign-key", default=None)
    p_gen.add_argument("--allow-empty", action="store_true")
    mode = p_gen.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true", help="default: print the plan only")
    mode.add_argument("--execute", action="store_true", help="write the repository")
    p_gen.set_defaults(func=_cmd_generate)

    p_ver = sub.add_parser("verify", help="verify a generated repository")
    p_ver.add_argument("--config", default=str(common.DEFAULT_LOCAL_REPO_CONFIG))
    p_ver.add_argument("--repo", default=str(common.WORK_DIR / "repo"))
    p_ver.set_defaults(func=_cmd_verify)

    args = parser.parse_args(argv)
    return args.func(args)


def _cmd_generate(args: argparse.Namespace) -> int:
    try:
        cfg = load_config(args.config)
        out_dir = common.ensure_under(args.out, common.WORK_DIR)
        debs_dir = Path(args.debs_dir)
        if not debs_dir.is_dir():
            raise ValueError(f"debs dir not found: {debs_dir}")
        sign_key = args.sign_key
        if sign_key is None:
            signing = cfg.get("signing") or {}
            if signing.get("enabled"):
                sign_key = signing.get("key_id") or ""
                if not sign_key:
                    raise ValueError("signing is enabled in config but key_id is empty")
        plan = generate(cfg, debs_dir, out_dir, sign_key, not args.execute, args.allow_empty)
    except (OSError, ValueError, RuntimeError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    common.json_stdout(plan)
    return 0


def _cmd_verify(args: argparse.Namespace) -> int:
    try:
        cfg = load_config(args.config)
        repo_dir = common.ensure_under(args.repo, common.WORK_DIR)
        issues = verify_repo(cfg, repo_dir)
    except (OSError, ValueError, RuntimeError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    common.json_stdout(
        {"repo": common.rel_path(repo_dir), "ok": not issues, "issues": issues}
    )
    return 0 if not issues else 2


if __name__ == "__main__":
    raise SystemExit(main())
