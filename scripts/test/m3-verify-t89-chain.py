#!/usr/bin/env python3
"""T89: check T69 blockers and downstream chain with T88+T89 artifacts."""

import csv
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
REPORTS = os.path.join(ROOT, "reports/work")
T69_AUDIT = os.path.join(REPORTS, "t69-source-builddeps-audit.tsv")
T69_TARGET_STATUS = os.path.join(REPORTS, "t69-target-dpkg-status.txt")
T83_MANIFEST = os.path.join(REPORTS, "t83-builddeps-manifest.tsv")
T86_ROOT = os.path.join(ROOT, "data/processed/m3-t86-builddeps")
T88_ROOT = os.path.join(ROOT, "data/processed/m3-t88-builddeps")
T89_ROOT = os.path.join(ROOT, "data/processed/m3-t89-clean")
BLOCKED_AFTER = os.path.join(REPORTS, "t89-blocked-after.tsv")
DOWNSTREAM = os.path.join(REPORTS, "t89-downstream-preflight.tsv")
SUMMARY = os.path.join(REPORTS, "t89-chain-summary.json")


def merged_status_with_debs(debs):
    target_text = open(T69_TARGET_STATUS).read()
    target_names = set(re.findall(r"^Package: (.+)$", target_text, re.M))
    host_text = open("/var/lib/dpkg/status", errors="replace").read()
    kept = []
    for stanza in host_text.strip("\n").split("\n\n"):
        if not stanza.strip():
            continue
        match = re.search(r"^Package: (.+)$", stanza, re.M)
        if match and match.group(1).strip() in target_names:
            continue
        kept.append(stanza)
    parts = ["\n\n".join(kept), target_text]
    for row in csv.DictReader(open(T83_MANIFEST), delimiter="\t"):
        artifact = row.get("artifact", "").strip()
        if not artifact:
            continue
        path = artifact if artifact.startswith("/") else os.path.join(ROOT, artifact)
        control = subprocess.run(
            ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
        ).stdout.strip()
        parts.append("Status: install ok installed\n" + control)
    for path in debs:
        control = subprocess.run(
            ["dpkg-deb", "-f", path], capture_output=True, text=True, check=True
        ).stdout.strip()
        parts.append("Status: install ok installed\n" + control)
    return "\n\n".join(parts) + "\n"


def find_dsc(origin, source):
    base = os.path.join(ROOT, "data/raw", origin + "-sources", source)
    matches = sorted(glob.glob(os.path.join(base, "*", "*.dsc")))
    if len(matches) != 1:
        raise SystemExit("expected one dsc for {}: {}".format(source, matches))
    return matches[0]


def main():
    debs = sorted(
        glob.glob(os.path.join(T86_ROOT, "*", "*.deb"))
        + glob.glob(os.path.join(T88_ROOT, "*", "*.deb"))
        + glob.glob(os.path.join(T89_ROOT, "*", "*.deb"))
    )
    admin = tempfile.mkdtemp(prefix="t89-chain-admin-")
    trees = tempfile.mkdtemp(prefix="t89-chain-src-")
    try:
        open(os.path.join(admin, "status"), "w").write(merged_status_with_debs(debs))

        audit_rows = list(csv.DictReader(open(T69_AUDIT), delimiter="\t"))
        blocked_rows = []
        for row in audit_rows:
            if row["merged_arch_only_ok"] != "no":
                continue
            proc = subprocess.run(
                ["dpkg-checkbuilddeps", "--admindir=" + admin, "-a", "loong64",
                 "-P", "nocheck,nodoc", "-B", "debian/control"],
                cwd=os.path.join(ROOT, row["source_tree"]),
                capture_output=True, text=True,
            )
            msg = (proc.stderr or proc.stdout).strip()
            blocked_rows.append({
                "source": row["canonical_source"],
                "version": row["canonical_version"],
                "status": "passed" if proc.returncode == 0 else "blocked",
                "missing_or_conflict": msg.splitlines()[-1] if msg else "",
                "packages": row["packages"],
            })
        with open(BLOCKED_AFTER, "w", newline="") as handle:
            writer = csv.DictWriter(
                handle, delimiter="\t",
                fieldnames=["source", "version", "status", "missing_or_conflict", "packages"],
            )
            writer.writeheader()
            writer.writerows(blocked_rows)

        downstream = [
            ("libnsl", "t88"),
            ("libtirpc", "t88"),
            ("bluez", "t88"),
            ("krb5", "t86"),
            ("systemtap", "t86"),
            ("python3.12", "t86"),
        ]
        downstream_rows = []
        for source, origin in downstream:
            dsc = find_dsc(origin, source)
            tree = os.path.join(trees, source)
            subprocess.run(
                ["dpkg-source", "--no-check", "-x", dsc, tree],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True,
            )
            row = {"source": source, "origin": origin}
            for label, flag in (("full", []), ("arch", ["-B"])):
                proc = subprocess.run(
                    ["dpkg-checkbuilddeps", "--admindir=" + admin, "-a", "loong64",
                     "-P", "nocheck,nodoc"] + flag + ["debian/control"],
                    cwd=tree, capture_output=True, text=True,
                )
                msg = (proc.stderr or proc.stdout).strip()
                row[label + "_rc"] = proc.returncode
                row[label + "_result"] = msg.splitlines()[-1] if msg else ""
            downstream_rows.append(row)
        with open(DOWNSTREAM, "w", newline="") as handle:
            writer = csv.DictWriter(
                handle, delimiter="\t",
                fieldnames=["source", "origin", "full_rc", "full_result",
                            "arch_rc", "arch_result"],
            )
            writer.writeheader()
            writer.writerows(downstream_rows)

        summary = {
            "blocked_sources_before": len(blocked_rows),
            "blocked_sources_after": sum(1 for row in blocked_rows if row["status"] == "blocked"),
            "unblocked_sources": [row["source"] for row in blocked_rows if row["status"] == "passed"],
            "downstream": [
                {
                    "source": row["source"],
                    "full_rc": row["full_rc"],
                    "arch_rc": row["arch_rc"],
                    "arch_result": row["arch_result"],
                }
                for row in downstream_rows
            ],
        }
        open(SUMMARY, "w").write(json.dumps(summary, indent=2, sort_keys=True) + "\n")
        print(json.dumps(summary, indent=2, sort_keys=True))
    finally:
        shutil.rmtree(admin, ignore_errors=True)
        shutil.rmtree(trees, ignore_errors=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
