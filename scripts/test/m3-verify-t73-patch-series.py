#!/usr/bin/env python3
"""T73: record governed patch series, application results, and clean-build blockers."""

import csv
import hashlib
import json
import os
import re

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SERIES = {
    "libseccomp": "patches/libseccomp/series.m3",
    "gnupg2": "patches/gnupg2/series",
}
LOG_ROOT = os.path.join(ROOT, "reports/work")
OUT_ROOT = os.path.join(ROOT, "data/processed/m3-t73-clean")
PATCH_TSV = os.path.join(LOG_ROOT, "t73-patch-series.tsv")
RESULT_TSV = os.path.join(LOG_ROOT, "t73-clean-build-results.tsv")
SUMMARY = os.path.join(LOG_ROOT, "t73-clean-build-summary.json")


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def parse_series(path):
    entries = []
    base = os.path.dirname(path)
    for line in open(path):
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        if os.path.isabs(line):
            patch = line
        elif os.path.isfile(os.path.join(base, line)):
            patch = os.path.join(base, line)
        else:
            patch = os.path.join(ROOT, line)
        entries.append((line, patch))
    return entries


def read_status(path):
    fields = {}
    if os.path.isfile(path):
        for token in open(path).read().split():
            if "=" in token:
                key, value = token.split("=", 1)
                fields[key] = value
    return fields


def main():
    patch_rows = []
    result_rows = []
    summary = {
        "sources": {},
        "patch_count": 0,
        "clean_debs": 0,
        "successful_clean_builds": 0,
        "build_dep_blocked_builds": 0,
    }
    for source, series_rel in SERIES.items():
        series_path = os.path.join(ROOT, series_rel)
        log_path = os.path.join(LOG_ROOT, "t73-clean-{}.log".format(source))
        out_dir = os.path.join(OUT_ROOT, source)
        log = open(log_path, errors="replace").read() if os.path.isfile(log_path) else ""
        status = read_status(os.path.join(out_dir, "t73-build-status.txt"))
        series_sha = sha256(series_path) if os.path.isfile(series_path) else ""
        patch_rcs = {
            int(match.group(1)): int(match.group(2))
            for match in re.finditer(r"patch_rc\[(\d+)\]=(\d+)", log)
        }
        entries = parse_series(series_path)
        for order, (line, patch_path) in enumerate(entries, 1):
            patch_rows.append({
                "source": source,
                "series": series_rel,
                "series_sha256": series_sha,
                "order": order,
                "series_entry": line,
                "patch_file": os.path.relpath(patch_path, ROOT),
                "patch_sha256": sha256(patch_path),
                "applied_rc": patch_rcs.get(order, ""),
            })
        missing = re.findall(r"Unmet build dependencies: (.*)", log)
        missing_full = missing[0] if missing else ""
        missing_arch = missing[1] if len(missing) > 1 else ""
        patch_count = int(status.get("patch_count", len(entries)))
        patch_failed = int(status.get("patch_failed", "0"))
        check_rc = int(status.get("check_rc", -1))
        check_arch_only_rc = int(status.get("check_arch_only_rc", -1))
        build_rc = int(status.get("build_rc", -1))
        if build_rc == 0:
            result = "SUCCESS"
            summary["successful_clean_builds"] += 1
        elif check_rc != 0 or check_arch_only_rc != 0:
            result = "BLOCKED_BUILD_DEPS"
            summary["build_dep_blocked_builds"] += 1
        else:
            result = "FAILED_BUILD"
        deb_paths = []
        if os.path.isdir(out_dir):
            deb_paths = sorted(
                os.path.join(out_dir, name)
                for name in os.listdir(out_dir)
                if name.endswith(".deb")
            )
        summary["clean_debs"] += len(deb_paths)
        evidence = []
        if source == "libseccomp":
            for rel in ("src/src/arch-loongarch64.c", "src/src/arch-loongarch64.h"):
                full = os.path.join(out_dir, rel)
                evidence.append(
                    "{}={}".format(rel, sha256(full) if os.path.isfile(full) else "MISSING")
                )
            ref_patches = os.path.join(
                ROOT, "data/processed/libseccomp-build/libseccomp-2.5.5/debian/patches"
            )
            same = sum(
                1
                for _, patch_path in entries
                if os.path.isfile(os.path.join(ref_patches, os.path.basename(patch_path)))
                and sha256(patch_path)
                == sha256(os.path.join(ref_patches, os.path.basename(patch_path)))
            )
            evidence.append("matches_t62_debian_patches={}/{}".format(same, len(entries)))
        elif source == "gnupg2":
            for rel in ("debian/rules", "debian/control"):
                applied = os.path.join(out_dir, "src", rel)
                t62 = os.path.join(ROOT, "data/processed/w3-build/gnupg2/src", rel)
                evidence.append(
                    "{}_matches_t62_tree={}".format(
                        rel,
                        "yes" if os.path.isfile(applied) and os.path.isfile(t62)
                        and sha256(applied) == sha256(t62) else "no",
                    )
                )
            for original, copy_rel in (
                ("reports/work/gnupg2-gpgv-minimal.patch",
                 "patches/gnupg2/0001-gpgv-minimal-rules.patch"),
                ("reports/work/gnupg2-gpgv-minimal-control.patch",
                 "patches/gnupg2/0002-gpgv-minimal-control.patch"),
            ):
                same = (
                    os.path.isfile(os.path.join(ROOT, original))
                    and sha256(os.path.join(ROOT, original)) == sha256(os.path.join(ROOT, copy_rel))
                )
                evidence.append("{}_copy_matches_original={}".format(
                    os.path.basename(copy_rel), "yes" if same else "no"))
        result_rows.append({
            "source": source,
            "source_version": status.get("dsc_version", ""),
            "series": series_rel,
            "series_sha256": series_sha,
            "patch_count": patch_count,
            "patch_failed": patch_failed,
            "check_rc": check_rc,
            "check_arch_only_rc": check_arch_only_rc,
            "build_rc": build_rc,
            "result": result,
            "missing_build_deps_full": missing_full,
            "missing_build_deps_arch_only": missing_arch,
            "artifacts": ";".join(os.path.relpath(p, ROOT) for p in deb_paths),
            "log": os.path.relpath(log_path, ROOT),
            "post_patch_evidence": "; ".join(evidence),
        })
        summary["patch_count"] += len(entries)
        summary["sources"][source] = {
            "series": series_rel,
            "series_sha256": series_sha,
            "patches": len(entries),
            "patch_failed": patch_failed,
            "check_rc": check_rc,
            "check_arch_only_rc": check_arch_only_rc,
            "build_rc": build_rc,
            "result": result,
            "clean_debs": len(deb_paths),
        }

    def write_tsv(path, rows, fields):
        with open(path, "w", newline="") as handle:
            writer = csv.DictWriter(handle, delimiter="\t", fieldnames=fields)
            writer.writeheader()
            writer.writerows(rows)

    write_tsv(
        PATCH_TSV,
        patch_rows,
        [
            "source",
            "series",
            "series_sha256",
            "order",
            "series_entry",
            "patch_file",
            "patch_sha256",
            "applied_rc",
        ],
    )
    write_tsv(
        RESULT_TSV,
        result_rows,
        [
            "source",
            "source_version",
            "series",
            "series_sha256",
            "patch_count",
            "patch_failed",
            "check_rc",
            "check_arch_only_rc",
            "build_rc",
            "result",
            "missing_build_deps_full",
            "missing_build_deps_arch_only",
            "artifacts",
            "log",
            "post_patch_evidence",
        ],
    )
    with open(SUMMARY, "w") as handle:
        json.dump(summary, handle, indent=2, sort_keys=True)
    print(json.dumps(summary, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
