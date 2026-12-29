#!/usr/bin/env python3
"""Enrich the first-batch core package audit and build the core build-dependency graph."""
from __future__ import annotations

import collections
import csv
import lzma
import os
import sys

import yaml

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lib_control as L

SUITES = ["noble", "noble-updates", "noble-security", "noble-backports", "noble-proposed"]
COMPONENTS = ["main", "restricted", "universe", "multiverse"]
BOOT_PROFILES = ("stage1", "nocheck", "nodoc")


def load_sources():
    by_suite = collections.defaultdict(dict)
    for suite in SUITES:
        for comp in COMPONENTS:
            fn = f"data/raw/ubuntu/{suite}_{comp}_Sources.gz"
            if not os.path.exists(fn):
                continue
            for d in L.parse_control(fn):
                d = dict(d)
                d["_suite"] = suite
                d["_component"] = comp
                by_suite[suite][d["Package"]] = d
    return by_suite


def load_binary_map():
    binmap = {}
    provides = collections.defaultdict(set)
    files = [
        "data/raw/ubuntu/noble_main_amd64_Packages.xz",
        "data/raw/ubuntu/noble_universe_amd64_Packages.xz",
        "data/raw/ubuntu/noble_restricted_amd64_Packages.xz",
        "data/raw/ubuntu/noble_multiverse_amd64_Packages.xz",
        "data/raw/ubuntu/noble-updates_main_amd64_Packages.xz",
        "data/raw/ubuntu/noble-updates_universe_amd64_Packages.xz",
    ]
    for fn in files:
        if not os.path.exists(fn):
            continue
        for d in L.parse_control(fn):
            src = d.get("Source", d["Package"]).split(" ")[0]
            binmap.setdefault(d["Package"], src)
            for pv in d.get("Provides", "").split(","):
                pv = pv.strip()
                if pv:
                    provides[pv.split(" ")[0].split(":")[0]].add(src)
    return binmap, provides


def main():
    core = yaml.safe_load(open("manifests/core-package-list.yaml", encoding="utf-8"))["packages"]
    core_names = [p["source"] for p in core]
    by_suite = load_sources()
    binmap, provides = load_binary_map()

    def resolve(name):
        if name in binmap:
            return binmap[name]
        if name in provides:
            s = provides[name]
            if len(s) == 1:
                return next(iter(s))
            for x in sorted(s):
                if x in core_names or any(x in by_suite[st] for st in SUITES):
                    return x
        return None

    # Latest stanza per core source (highest version; release wins ties)
    snap = {}
    with lzma.open("manifests/ubuntu-noble-sources.csv.xz", "rt", encoding="utf-8", newline="") as fh:
        for row in csv.DictReader(fh):
            snap[row["source"]] = row

    # Debian mapping
    deb = {}
    with lzma.open("manifests/debian-loong64-to-ubuntu-noble.csv.xz", "rt", encoding="utf-8", newline="") as fh:
        for row in csv.DictReader(fh):
            deb[row["source"]] = row

    status_rows = []
    edges = collections.defaultdict(set)  # source -> set of core dep sources
    edge_detail = []
    for p in core:
        name = p["source"]
        row = snap.get(name)
        if not row:
            status_rows.append({
                "source": name, "binaries": " ".join(p.get("binaries", [])),
                "category": p["category"], "difficulty": p["difficulty"],
                "ubuntu_latest_version": "", "latest_suite": "", "ubuntu_component": "",
                "architecture": "", "loong64_eligible_by_arch_field": "unknown",
                "debian_loong64_built": "unknown", "debian_loong64_version": "",
                "build_depends_excluded_for_loong64": "", "notes": p.get("notes", ""),
            })
            continue
        suite = row["latest_suite"]
        stanza = by_suite[suite][name]
        excluded = []
        for f in ["Build-Depends", "Build-Depends-Indep", "Build-Depends-Arch"]:
            for g in L.split_dep_groups(stanza.get(f, "")):
                alts = L.parse_dep_group(g)
                if not alts:
                    continue
                if not L.dep_applies(alts, arch="loong64", enabled_profiles=("nocheck", "nodoc")):
                    # Only report groups that would apply if the architecture
                    # restriction were ignored (i.e. the blocker is the
                    # architecture list, not an inactive build profile).
                    profile_possible = False
                    arch_ok = False
                    for a in alts:
                        prof_ok = True
                        for profspec in a["profiles"]:
                            for tok in profspec.split():
                                neg = tok.startswith("!")
                                prof = tok[1:] if neg else tok
                                active = prof in ("nocheck", "nodoc")
                                if (not neg and not active) or (neg and active):
                                    prof_ok = False
                        if not prof_ok:
                            continue
                        profile_possible = True
                        ok = True
                        for r in a["arch_restrict"]:
                            toks = r.split()
                            if toks and not any(L.eval_arch_restriction(t, "loong64", "linux") for t in toks):
                                ok = False
                        if ok:
                            arch_ok = True
                    if profile_possible and not arch_ok:
                        excluded.append(g.strip().split("\n")[0][:160])
        for alts in L.parse_build_deps(stanza, arch="loong64", enabled_profiles=BOOT_PROFILES):
            resolved = None
            for a in alts:
                r = resolve(a["name"])
                if r:
                    resolved = r
                    break
            if resolved and resolved in core_names and resolved != name:
                edges[name].add(resolved)
                edge_detail.append({"source": name, "dep_source": resolved, "dep_binary": " | ".join(a["name"] for a in alts)})
        d = deb.get(name, {})
        status_rows.append({
            "source": name,
            "binaries": " ".join(p.get("binaries", [])),
            "category": p["category"],
            "difficulty": p["difficulty"],
            "ubuntu_latest_version": row["latest_version"],
            "latest_suite": suite,
            "ubuntu_component": row["component"],
            "architecture": row["architecture"],
            "loong64_eligible_by_arch_field": row["loong64_eligible_by_arch_field"],
            "debian_loong64_built": d.get("debian_loong64_built", "no"),
            "debian_loong64_version": d.get("debian_loong64_version", ""),
            "build_depends_excluded_for_loong64": " ; ".join(list(dict.fromkeys(excluded))[:6]) + (" ; ..." if len(list(dict.fromkeys(excluded))) > 6 else ""),
            "notes": p.get("notes", ""),
        })

    with open("manifests/package-status.csv", "w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(status_rows[0].keys()))
        w.writeheader()
        w.writerows(status_rows)
    with open("reports/core-build-deps.csv", "w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=["source", "dep_source", "dep_binary"])
        w.writeheader()
        w.writerows(edge_detail)

    # Graphviz DOT and Mermaid (core-to-core edges only)
    colors = {"toolchain": "#e8f0fe", "package-management": "#e6f4ea", "base": "#fff4e5",
              "server": "#f3e8fd", "runtime": "#fde8ef", "application": "#e0f7fa",
              "container": "#f1f8e9", "emulation": "#fce4ec", "boot": "#ede7f6",
              "installer": "#e8eaf6", "build-tooling": "#f5f5f5", "system-library": "#fffde7"}
    cat = {p["source"]: p["category"] for p in core}
    dot = ["digraph core_build_deps {", "  rankdir=LR;", '  node [shape=box, fontsize=10, style="rounded,filled"];']
    for n in core_names:
        dot.append(f'  "{n}" [fillcolor="{colors.get(cat.get(n), "#ffffff")}"];')
    for s in sorted(edges):
        for d in sorted(edges[s]):
            dot.append(f'  "{s}" -> "{d}";')
    dot.append("}")
    open("reports/core-build-deps.dot", "w", encoding="utf-8").write("\n".join(dot) + "\n")

    # Mermaid: show core edges; may be dense but useful in Markdown
    mmd = ["flowchart LR"]
    for n in core_names:
        mmd.append(f'  {n.replace("-", "_")}["{n}"]')
    for s in sorted(edges):
        for d in sorted(edges[s]):
            mmd.append(f"  {s.replace('-', '_')} --> {d.replace('-', '_')}")
    open("reports/core-build-deps.mmd", "w", encoding="utf-8").write("\n".join(mmd) + "\n")

    # Dependency analysis summary
    # Raw closure with bootstrap profiles and all Build-Depends
    closure = set(core_names)
    stack = list(core_names)
    unresolved = collections.Counter()
    full_edges = {}
    while stack:
        s = stack.pop()
        if s not in snap:
            unresolved["MISSING:" + s] += 1
            continue
        st = by_suite[snap[s]["latest_suite"]].get(s)
        if not st:
            continue
        ds = set()
        for alts in L.parse_build_deps(st, arch="loong64", enabled_profiles=BOOT_PROFILES):
            r = None
            for a in alts:
                r = resolve(a["name"])
                if r:
                    break
            if r:
                ds.add(r)
            else:
                unresolved[" | ".join(a["name"] for a in alts)] += 1
        full_edges[s] = ds
        for x in ds:
            if x not in closure:
                closure.add(x)
                stack.append(x)

    # Tarjan SCC
    sys.setrecursionlimit(1000000)
    index = {}
    low = {}
    on = set()
    stk = []
    idx = [0]
    sccs = []

    def strong(v):
        index[v] = low[v] = idx[0]
        idx[0] += 1
        stk.append(v)
        on.add(v)
        for w in full_edges.get(v, ()):
            if w not in closure:
                continue
            if w not in index:
                strong(w)
                low[v] = min(low[v], low[w])
            elif w in on:
                low[v] = min(low[v], index[w])
        if low[v] == index[v]:
            comp = []
            while True:
                w = stk.pop()
                on.discard(w)
                comp.append(w)
                if w == v:
                    break
            if len(comp) > 1:
                sccs.append(comp)

    for v in sorted(closure):
        if v not in index:
            strong(v)
    sccs.sort(key=len, reverse=True)

    arch_blockers = []
    for s in core_names:
        row = snap.get(s)
        if row and row["loong64_eligible_by_arch_field"] == "no":
            arch_blockers.append((s, row["architecture"]))

    lines = ["# 核心包依赖分析\n"]
    lines.append("图与数据使用 2026-12-26 的 Ubuntu Noble 最新源码版本；构建依赖按目标架构 `loong64` 求值，并启用 build profile `stage1 nocheck nodoc` 以近似 bootstrap 场景。\n")
    lines.append("## 核心包之间的直接构建依赖\n")
    lines.append(f"- 核心源码包：{len(core_names)}")
    lines.append(f"- 核心包之间直接构建依赖边：{sum(len(v) for v in edges.values())}")
    lines.append(f"- 依赖边明细见 `reports/core-build-deps.csv`，图见 `reports/core-build-deps.dot` / `.mmd`。\n")
    lines.append("## 原始 Build-Depends 递归闭包（仅作规模参考）\n")
    lines.append(f"- 闭包源码包数：{len(closure):,}（占快照 {len(snap):,} 个源码包的 {len(closure)/len(snap)*100:.1f}%）")
    lines.append(f"- 未解析的依赖组：{sum(unresolved.values())}（不同依赖组 {len(unresolved)}）")
    for u, c in unresolved.most_common(10):
        lines.append(f"  - {c}× `{u}`")
    lines.append(f"- 强连通分量（含环）数量：{len(sccs)}")
    lines.append(f"- 最大环规模：{len(sccs[0]) if sccs else 0} 个源码包\n")
    lines.append("> 这个闭包包含大量测试、文档、可选特性和构建工具依赖，且存在巨大环，不能当作构建顺序使用。它只说明：如果机械地满足所有 Build-Depends，启动构建会立刻陷入 debhelper/po4a/python3 等宿主工具循环。实际 bootstrap 必须依赖阶段 A 宿主工具、build profiles（如 stage1）和裁剪的 Build-Depends。\n")
    lines.append("## 核心包中 Architecture 字段排除 loong64 的项\n")
    for s, a in arch_blockers:
        lines.append(f"- `{s}`: `Architecture: {a}`")
    if not arch_blockers:
        lines.append("- 无")
    lines.append("")
    open("reports/dependency-analysis.md", "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print("core:", len(core_names), "core edges:", sum(len(v) for v in edges.values()),
          "closure:", len(closure), "sccs:", len(sccs), "arch blockers:", len(arch_blockers))


if __name__ == "__main__":
    main()
