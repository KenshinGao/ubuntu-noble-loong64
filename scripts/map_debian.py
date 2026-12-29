#!/usr/bin/env python3
"""Map Debian loong64 binary packages to Ubuntu Noble source packages.

Inputs:
  data/raw/ubuntu/*_Sources.gz
  data/raw/debian/sid_*_loong64_Packages.xz
Outputs:
  manifests/debian-loong64-to-ubuntu-noble.csv.xz
  reports/debian-mapping.md
"""
from __future__ import annotations

import collections
import csv
import lzma
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lib_control as L

SUITES = ["noble", "noble-updates", "noble-security", "noble-backports", "noble-proposed"]
COMPONENTS = ["main", "restricted", "universe", "multiverse"]
DEB_COMPS = ["main", "contrib", "non-free", "non-free-firmware"]


def main():
    # Ubuntu release baseline and latest versions
    release = {}
    latest = {}
    for suite in SUITES:
        for comp in COMPONENTS:
            fn = f"data/raw/ubuntu/{suite}_{comp}_Sources.gz"
            if not os.path.exists(fn):
                continue
            for d in L.parse_control(fn):
                name = d["Package"]
                rec = {
                    "version": d.get("Version", ""),
                    "component": comp,
                    "architecture": d.get("Architecture", ""),
                    "suite": suite,
                }
                if suite == "noble":
                    release[name] = rec
                cur = latest.get(name)
                if cur is None or L.version_compare(rec["version"], cur["version"]) > 0:
                    latest[name] = rec
                elif L.version_compare(rec["version"], cur["version"]) == 0 and suite == "noble":
                    latest[name] = rec

    # Debian loong64 binary packages
    deb = collections.defaultdict(lambda: {"binaries": [], "components": set(), "versions": set()})
    deb_main_sources = set()
    total_bin = 0
    for comp in DEB_COMPS:
        fn = f"data/raw/debian/sid_{comp}_loong64_Packages.xz"
        if not os.path.exists(fn):
            continue
        for d in L.parse_control(fn):
            total_bin += 1
            src = d.get("Source", d["Package"]).split(" ")[0]
            rec = deb[src]
            rec["binaries"].append(d["Package"])
            rec["components"].add(comp)
            rec["versions"].add(d.get("Version", ""))
            if comp == "main":
                deb_main_sources.add(src)

    all_sources = sorted(set(release) | set(latest) | set(deb))
    rows = []
    for name in all_sources:
        r = release.get(name)
        l = latest.get(name)
        d = deb.get(name)
        deb_version = ""
        if d and d["versions"]:
            deb_version = max(d["versions"], key=L.version_key)
        rel = ""
        if r and deb_version:
            c = L.version_compare(deb_version, r["version"])
            rel = "debian_newer" if c > 0 else ("equal" if c == 0 else "ubuntu_newer")
        arch = (r or l or {}).get("architecture", "")
        rows.append({
            "source": name,
            "in_noble_release": "yes" if r else "no",
            "noble_release_version": r["version"] if r else "",
            "latest_version": l["version"] if l else "",
            "ubuntu_component": (r or l or {}).get("component", ""),
            "ubuntu_architecture": arch,
            "ubuntu_arch_eligible_loong64": "yes" if arch and L.eval_arch_field(arch) else ("no" if arch else ""),
            "debian_loong64_built": "yes" if d else "no",
            "debian_loong64_version": deb_version,
            "debian_loong64_binary_count": len(d["binaries"]) if d else 0,
            "debian_components": ",".join(sorted(d["components"])) if d else "",
            "debian_main_loong64_built": "yes" if name in deb_main_sources else "no",
            "version_relation_vs_noble_release": rel,
        })

    with lzma.open("manifests/debian-loong64-to-ubuntu-noble.csv.xz", "wt", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)

    # Summary statistics
    release_names = set(release)
    mapped_release = release_names & set(deb)
    mapped_main = release_names & deb_main_sources
    lines = ["# Debian loong64 与 Ubuntu Noble 源码包映射\n"]
    lines.append("数据快照：2026-12-26（UTC）。Debian 使用 `deb.debian.org` 的 sid 主仓库 loong64 二进制索引（main/contrib/non-free/non-free-firmware）；Ubuntu 使用 Noble 各套件源码索引。\n")
    lines.append("## 规模\n")
    lines.append(f"- Debian sid loong64 二进制包：{total_bin:,} 个（4 个组件）")
    lines.append(f"- Debian sid loong64 覆盖的唯一源码包名：{len(deb):,} 个")
    lines.append(f"- 其中 Debian main 组件覆盖的唯一源码包名：{len(deb_main_sources):,} 个")
    lines.append(f"- Ubuntu Noble release 源码包：{len(release_names):,} 个；合并各套件后的唯一源码包：{len(latest):,} 个\n")
    lines.append("## 映射结果（以 Ubuntu Noble release 37,306 个源码包为分母）\n")
    lines.append("| 指标 | 数量 | 比例 |")
    lines.append("|---|---:|---:|")
    lines.append(f"| 同名源码包在 Debian loong64 任一组件已构建 | {len(mapped_release):,} | {len(mapped_release)/len(release_names)*100:.1f}% |")
    lines.append(f"| 同名源码包在 Debian main loong64 已构建 | {len(mapped_main):,} | {len(mapped_main)/len(release_names)*100:.1f}% |")
    lines.append("")
    lines.append("| Ubuntu 组件 | Noble release 源码包 | Debian loong64 任一组件映射 | Debian main 映射 |")
    lines.append("|---|---:|---:|---:|")
    for comp in COMPONENTS:
        us = {n for n, r in release.items() if r["component"] == comp}
        lines.append(f"| {comp} | {len(us):,} | {len(us & set(deb)):,} | {len(us & deb_main_sources):,} |")
    lines.append("")
    # version relation for release-mapped
    relc = collections.Counter()
    for n in mapped_release:
        dv = max(deb[n]["versions"], key=L.version_key)
        c = L.version_compare(dv, release[n]["version"])
        relc["debian_newer" if c > 0 else ("equal" if c == 0 else "ubuntu_newer")] += 1
    lines.append("## 版本关系（仅同名且已映射的 Noble release 源码包）\n")
    lines.append(f"- Debian sid 版本更高：{relc['debian_newer']:,}")
    lines.append(f"- 版本字符串完全相同：{relc['equal']:,}")
    lines.append(f"- Ubuntu Noble 版本更高：{relc['ubuntu_newer']:,}\n")
    lines.append("> 重要限制：Debian sid 的软件包版本普遍新于 Ubuntu Noble，且 Debian 二进制包不能混入最终 Ubuntu 仓库。这里的映射只用于评估“该源码包在 Debian loong64 是否已证明可构建/可运行”，不等于 Ubuntu Noble 对应版本可直接复用，也不代表补丁和 ABI 兼容。\n")
    open("reports/debian-mapping.md", "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print("deb sources:", len(deb), "release mapped:", len(mapped_release), "main mapped:", len(mapped_main))


if __name__ == "__main__":
    main()
