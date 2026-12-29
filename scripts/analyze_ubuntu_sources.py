#!/usr/bin/env python3
"""Build the Ubuntu Noble source snapshot and architecture-declaration statistics.

Inputs (downloaded by scripts/fetch_indices.sh):
  data/raw/ubuntu/<suite>_<component>_Sources.gz

Outputs:
  manifests/ubuntu-noble-sources.csv.xz
  manifests/architecture-stats.csv
  reports/architecture-stats.md
  reports/snapshot-summary.md
"""
from __future__ import annotations

import csv
import glob
import lzma
import os
import sys
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lib_control as L

SUITES = ["noble", "noble-updates", "noble-security", "noble-backports", "noble-proposed"]
COMPONENTS = ["main", "restricted", "universe", "multiverse"]
SUITE_ORDER = {s: i for i, s in enumerate(SUITES)}


def classify_arch(arch_field: str) -> str:
    toks = arch_field.split()
    if toks == ["all"]:
        return "all_only"
    eligible = L.eval_arch_field(arch_field)
    if eligible:
        if any(t in ("any", "all") or t.endswith("-any") or t.startswith("any-") for t in toks):
            return "wildcard_any"
        if "loong64" in toks:
            return "explicit_loong64"
        return "eligible_other"
    return "explicit_excludes_loong64"


def main():
    per_suite = defaultdict(dict)  # suite -> source -> stanza
    stats_rows = []
    for suite in SUITES:
        for comp in COMPONENTS:
            fn = f"data/raw/ubuntu/{suite}_{comp}_Sources.gz"
            if not os.path.exists(fn):
                continue
            rows = list(L.parse_control(fn))
            c = Counter()
            for d in rows:
                arch = d.get("Architecture", "")
                cls = classify_arch(arch)
                c[cls] += 1
                c["eligible" if L.eval_arch_field(arch) else "needs_arch_change"] += 1
                if "loong64" in arch.split():
                    c["explicit_loong64_token"] += 1
                d = dict(d)
                d["_component"] = comp
                per_suite[suite][d["Package"]] = d
            stats_rows.append({
                "suite": suite,
                "component": comp,
                "source_packages": len(rows),
                "arch_all_only": c["all_only"],
                "arch_wildcard_any": c["wildcard_any"],
                "arch_explicit_loong64": c["explicit_loong64_token"],
                "arch_explicit_excludes_loong64": c["explicit_excludes_loong64"],
                "loong64_eligible_by_arch_field": c["eligible"],
                "needs_arch_change": c["needs_arch_change"],
            })

    # Build merged snapshot
    all_names = sorted(set().union(*[set(v) for v in per_suite.values()]))
    out_rows = []
    latest_stats = Counter()
    for name in all_names:
        versions = {s: per_suite.get(s, {}).get(name, {}).get("Version", "") for s in SUITES}
        present = [(s, v) for s, v in versions.items() if v]
        latest_suite, latest_version = max(
            present, key=lambda sv: (L.version_compare(sv[1], "0"), -SUITE_ORDER[sv[0]])
        ) if False else None, None
        # choose max version, tie-break by preferred suite order (release > security > updates > backports > proposed)
        best_suite = best_version = None
        for s in SUITES:
            v = versions[s]
            if not v:
                continue
            if best_version is None or L.version_compare(v, best_version) > 0:
                best_version, best_suite = v, s
        # Determine component/arch from the latest stanza
        stanza = per_suite[best_suite][name]
        arch = stanza.get("Architecture", "")
        eligible = L.eval_arch_field(arch)
        latest_stats[classify_arch(arch)] += 1
        out_rows.append({
            "source": name,
            "component": stanza.get("_component", ""),
            "noble_version": versions["noble"],
            "noble_updates_version": versions["noble-updates"],
            "noble_security_version": versions["noble-security"],
            "noble_backports_version": versions["noble-backports"],
            "noble_proposed_version": versions["noble-proposed"],
            "latest_version": best_version,
            "latest_suite": best_suite,
            "architecture": arch,
            "loong64_eligible_by_arch_field": "yes" if eligible else "no",
            "architecture_class": classify_arch(arch),
            "directory": stanza.get("Directory", ""),
        })

    os.makedirs("manifests", exist_ok=True)
    os.makedirs("reports", exist_ok=True)
    with lzma.open("manifests/ubuntu-noble-sources.csv.xz", "wt", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(out_rows[0].keys()))
        w.writeheader()
        w.writerows(out_rows)
    with open("manifests/architecture-stats.csv", "w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(stats_rows[0].keys()))
        w.writeheader()
        w.writerows(stats_rows)

    # Markdown report
    lines = []
    lines.append("# Ubuntu Noble 源码包架构声明统计\n")
    lines.append("数据快照：2026-12-26（UTC），来源为 archive.ubuntu.com 的 noble、noble-updates、noble-security、noble-backports、noble-proposed 索引。\n")
    lines.append("判定方法：按 Debian `Architecture` 字段语义对目标架构 `loong64`（kernel `linux`）求值。`any`、`linux-any`、`any-*` 视为可按架构构建；`all` 仅表示架构无关包；显式架构列表不含 `loong64` 的源码包计为需要修改架构声明。该统计只反映源码包的架构声明，不代表代码可编译或可运行。\n")
    lines.append("| Suite | Component | 源码包 | 仅 all | 通配/any | 显式含 loong64* | 显式排除 loong64 | 按声明可构建 loong64 | 需改架构声明 |")
    lines.append("|---|---|---:|---:|---:|---:|---:|---:|---:|")
    for r in stats_rows:
        lines.append("| {suite} | {component} | {source_packages} | {arch_all_only} | {arch_wildcard_any} | {arch_explicit_loong64} | {arch_explicit_excludes_loong64} | {loong64_eligible_by_arch_field} | {needs_arch_change} |".format(**r))
    lines.append("")
    lines.append("注：“显式含 loong64”按 Architecture 字段是否出现 loong64 词元计数；其中部分包同时含 any 通配符。\n")
    lines.append("## 合并快照（每个源码包取最高版本）\n")
    total = len(out_rows)
    lines.append(f"- 唯一源码包：{total}")
    for k in ["all_only", "wildcard_any", "explicit_loong64", "explicit_excludes_loong64", "eligible_other"]:
        lines.append(f"- {k}: {latest_stats[k]}")
    lines.append("")
    lines.append("> 注意：`needs_arch_change` 只是 `Architecture` 字段层面的下限；`Architecture: any` 的包仍可能在 `Build-Depends` 中用 `[amd64 arm64 ...]` 排除 loong64，或在代码中包含架构相关假设。\n")
    open("reports/architecture-stats.md", "w", encoding="utf-8").write("\n".join(lines) + "\n")

    # Snapshot summary
    lines = ["# Ubuntu Noble 源码包快照摘要\n", "快照时间：2026-12-26（UTC）。\n"]
    lines.append("| Suite | 源码包条目数 |")
    lines.append("|---|---:|")
    for s in SUITES:
        n = sum(1 for d in per_suite.get(s, {}).values())
        lines.append(f"| {s} | {n} |")
    lines.append("")
    lines.append(f"合并后唯一源码包：{total}。完整字段见 `manifests/ubuntu-noble-sources.csv.xz`。\n")
    open("reports/snapshot-summary.md", "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print("sources:", total, "stats rows:", len(stats_rows))


if __name__ == "__main__":
    main()
