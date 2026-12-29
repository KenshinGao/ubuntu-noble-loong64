#!/usr/bin/env python3
"""Generate a loong64 cross-build config for Ubuntu Noble perl 5.38.2.

The Ubuntu perl source only ships debian/cross/<arch>/config.sh.* files up to
5.36.  Cross builds require config.sh.static (and shared/debug patches) whose
`version=` matches 5.38.2.  This script starts from the matching 5.38.2
config.sh.* files shipped in the official Ubuntu riscv64 libperl5.38t64
package (closest 64-bit little-endian, signed-char, glibc architecture),
renames riscv64 -> loongarch64, and disables the GDBM_File/NDBM_File
extensions because the target sysroot has no libgdbm-dev/libgdbm-compat-dev
(only perl-base is needed by the M2 closure helpers).

Outputs into <src>/debian/cross/loong64:
  config.sh.static, config.sh.shared, config.sh.debug,
  config.sh.shared.patch, config.sh.debug.patch
"""
from __future__ import annotations

import argparse
import glob
import gzip
import hashlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
DEFAULT_DEB = REPO / "data/processed/w3-build/perl/tools/libperl5.38t64_5.38.2-3.2ubuntu0.9_riscv64.deb"
DEFAULT_OUT = REPO / "data/processed/w3-build/perl/src/debian/cross/loong64"
DEFAULT_SYSROOT = REPO / "data/processed/w3-build/target-sysroot"

GDBM_KEYS = {
    "i_gdbm", "i_gdbm_ndbm", "i_gdbmndbm",
    "d_gdbm_ndbm_h_uses_prototypes", "d_gdbmndbm_h_uses_prototypes",
}
DROP_EXT = {"GDBM_File", "NDBM_File", "ODBM_File"}
WORD_FILTER = {
    "dynamic_ext": lambda t: t not in DROP_EXT,
    "extensions": lambda t: t not in DROP_EXT,
    "known_extensions": lambda t: t not in DROP_EXT,
    "libs": lambda t: t not in {"-lgdbm", "-lgdbm_compat"},
    "libswanted": lambda t: "gdbm" not in t,
    "libsfiles": lambda t: not t.startswith("libgdbm"),
    "libsfound": lambda t: "libgdbm" not in t,
}


def transform(text: str, sysroot: str) -> str:
    text = text.replace("riscv64", "loongarch64")
    cppflags_extra = (f" -I{sysroot}/usr/include"
                      f" -I{sysroot}/usr/include/loongarch64-linux-gnu")
    ldflags_extra = (f" -L{sysroot}/usr/lib/loongarch64-linux-gnu"
                     f" -Wl,-rpath-link,{sysroot}/usr/lib/loongarch64-linux-gnu")
    out = []
    for line in text.splitlines():
        if "=" in line and not line.startswith("#"):
            key, val = line.split("=", 1)
            if key in GDBM_KEYS:
                line = f"{key}='undef'"
            elif key == "cppsymbols":
                # riscv64's GCC built-in macros (__riscv*) must not leak into
                # the loong64 config; add the LoongArch LP64 built-ins instead.
                body = re.sub(r"\s*__riscv[A-Za-z0-9_]*=[^\s]*", "", val)
                body = body.rstrip("'")
                body += " __loongarch__=1 __loongarch_grlen=64 __loongarch_lp64=1'"
                line = f"{key}={body}"
            elif key in ("ccflags", "cppflags") and val.endswith("'"):
                line = f"{key}={val[:-1]}{cppflags_extra}'"
            elif key in ("ldflags", "lddlflags") and val.endswith("'"):
                line = f"{key}={val[:-1]}{ldflags_extra}'"
            elif key in WORD_FILTER:
                s = val.strip()
                quoted = len(s) >= 2 and s[0] == "'" and s[-1] == "'"
                body = s[1:-1] if quoted else s
                words = [w for w in body.split() if WORD_FILTER[key](w)]
                joined = " ".join(words)
                line = f"{key}='{joined}'" if quoted else f"{key}={joined}"
        out.append(line)
    return "\n".join(out) + "\n"


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def make_patch(a: Path, b: Path, out: Path) -> None:
    r = subprocess.run(["diff", "-u0", "--label", "config.sh.static",
                        "--label", f"config.sh.{b.name.rsplit('.', 1)[-1]}",
                        str(a), str(b)],
                       capture_output=True, text=True)
    if r.returncode not in (0, 1):
        raise SystemExit(f"diff failed: {r.stderr}")
    out.write_text(r.stdout)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--deb", default=str(DEFAULT_DEB))
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    ap.add_argument("--sysroot", default=str(DEFAULT_SYSROOT))
    args = ap.parse_args()
    deb = Path(args.deb)
    out = Path(args.out)
    if not deb.is_file():
        raise SystemExit(f"missing riscv64 libperl deb: {deb}")
    out.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="perl-cross-") as td:
        tmp = Path(td)
        subprocess.run(["dpkg-deb", "-x", str(deb), str(tmp)], check=True)
        found = {}
        for typ in ("static", "shared", "debug"):
            matches = glob.glob(str(tmp / "**" / f"config.sh.{typ}.gz"), recursive=True)
            if len(matches) != 1:
                raise SystemExit(f"expected one config.sh.{typ}.gz, got {matches}")
            raw = gzip.open(matches[0], "rb").read().decode("utf-8")
            transformed = transform(raw, args.sysroot)
            if "riscv" in transformed:
                raise SystemExit(f"riscv reference left in {typ}")
            dest = out / f"config.sh.{typ}"
            dest.write_text(transformed)
            found[typ] = dest
            print(f"wrote {dest} sha256={sha256(dest)}")
    make_patch(found["static"], found["shared"], out / "config.sh.shared.patch")
    make_patch(found["static"], found["debug"], out / "config.sh.debug.patch")
    for name in ("shared.patch", "debug.patch"):
        p = out / f"config.sh.{name}"
        print(f"wrote {p} sha256={sha256(p)} size={p.stat().st_size}")
    print(f"source deb: {deb} sha256={sha256(deb)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
