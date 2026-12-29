"""Helpers for parsing Debian control indices and evaluating architecture fields.

Used by the M0 feasibility audit scripts. Standard library only.
"""
from __future__ import annotations

import gzip
import lzma
import re
from functools import cmp_to_key


def open_control(path: str):
    if path.endswith(".gz"):
        return gzip.open(path, "rt", encoding="utf-8", errors="replace")
    if path.endswith(".xz"):
        return lzma.open(path, "rt", encoding="utf-8", errors="replace")
    return open(path, "rt", encoding="utf-8", errors="replace")


def parse_control(path: str):
    """Yield stanzas (dict of field -> value with folded continuation lines)."""
    d = {}
    key = None
    with open_control(path) as fh:
        for line in fh:
            line = line.rstrip("\n")
            if not line:
                if d:
                    yield d
                d = {}
                key = None
                continue
            if line[0] in " \t":
                d[key] += "\n" + line
            else:
                key, val = line.split(":", 1)
                d[key] = val.strip()
    if d:
        yield d


def eval_arch_restriction(token: str, arch: str = "loong64", kernel: str = "linux") -> bool:
    """Evaluate a single architecture wildcard/name for a target architecture."""
    token = token.strip()
    neg = token.startswith("!")
    if neg:
        token = token[1:]
    if token == "any":
        hit = True
    elif token.endswith("-any"):
        hit = token[:-4] == kernel
    elif token.startswith("any-"):
        hit = token[4:] == arch
    else:
        hit = token == arch
    return (not hit) if neg else hit


def eval_arch_field(field: str, arch: str = "loong64", kernel: str = "linux") -> bool:
    """Debian `Architecture:` source field semantics for a target architecture."""
    toks = field.split()
    if not toks:
        return False
    # `Architecture: all` (alone) means an architecture-independent source
    # package.  In a combined field such as "all amd64 arm64", `all` only
    # describes arch-independent binaries and does NOT make the source
    # buildable on unlisted architectures.
    if toks == ["all"]:
        return True
    toks = [t for t in toks if t != "all"]
    if not toks:
        return False
    pos = [t for t in toks if not t.startswith("!")]
    neg = [t for t in toks if t.startswith("!")]
    if neg and any(eval_arch_restriction(t, arch, kernel) for t in neg):
        return False
    if not pos:
        return True
    return any(eval_arch_restriction(t, arch, kernel) for t in pos)


def split_dep_groups(field: str):
    """Split a dependency field on top-level commas."""
    out, buf, depth = [], [], 0
    for ch in field:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if ch == "," and depth == 0:
            out.append("".join(buf).strip())
            buf = []
        else:
            buf.append(ch)
    if "".join(buf).strip():
        out.append("".join(buf).strip())
    return out


def parse_dep_group(group: str):
    """Return list of alternatives: dict(name, arch_restrict, profiles, arch_qualifier)."""
    alts = []
    for alt in group.split("|"):
        alt = alt.strip()
        if not alt:
            continue
        # Extract <...> build profiles
        profiles = re.findall(r"<([^>]*)>", alt)
        alt = re.sub(r"<[^>]*>", " ", alt)
        # Extract [...] arch restrictions
        arch_restrict = re.findall(r"\[([^\]]*)\]", alt)
        alt = re.sub(r"\[[^\]]*\]", " ", alt)
        # Extract version constraint
        alt = re.sub(r"\([^)]*\)", " ", alt)
        alt = alt.strip()
        name = re.split(r"[\s:]", alt)[0]
        qualifier = None
        m = re.match(r"([^\s:]+):([^\s]+)", alt)
        if m:
            qualifier = m.group(2)
        if name:
            alts.append({
                "name": name,
                "arch_restrict": arch_restrict,
                "profiles": profiles,
                "qualifier": qualifier,
            })
    return alts


def dep_applies(alts, arch="loong64", kernel="linux", enabled_profiles=()):
    """Whether a dependency group applies for target arch and enabled build profiles."""
    for a in alts:
        ok = True
        for r in a["arch_restrict"]:
            toks = r.split()
            if toks and not any(eval_arch_restriction(t, arch, kernel) for t in toks):
                ok = False
        for p in a["profiles"]:
            for tok in p.split():
                neg = tok.startswith("!")
                prof = tok[1:] if neg else tok
                active = prof in enabled_profiles
                if (not neg and not active) or (neg and active):
                    ok = False
        if ok:
            return True
    return False


def parse_build_deps(source_stanza, arch="loong64", enabled_profiles=(), include_indep=True):
    """Return list of dependency groups (list of alternative dicts) that apply."""
    fields = ["Build-Depends"]
    if include_indep:
        fields.append("Build-Depends-Indep")
    fields.append("Build-Depends-Arch")
    groups = []
    for f in fields:
        for g in split_dep_groups(source_stanza.get(f, "")):
            alts = parse_dep_group(g)
            if alts and dep_applies(alts, arch=arch, enabled_profiles=enabled_profiles):
                groups.append(alts)
    return groups


def _order(c):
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


def _split_version(v: str):
    epoch = 0
    if ":" in v:
        e, v = v.split(":", 1)
        epoch = int(e)
    if "-" in v:
        upstream, rev = v.rsplit("-", 1)
    else:
        upstream, rev = v, ""
    return epoch, upstream, rev


def version_compare(a: str, b: str) -> int:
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


def version_key(v: str):
    class K:
        __slots__ = ("v",)
        def __init__(self, v):
            self.v = v
        def __lt__(self, other):
            return version_compare(self.v, other.v) < 0
    return K(v)
