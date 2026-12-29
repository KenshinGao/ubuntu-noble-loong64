#!/usr/bin/env python3
"""T91: recheck libnsl/gnupg2 (and openldap) against the T91 chain admin."""
import csv, glob, os, re, shutil, subprocess, tempfile, textwrap

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
REPORTS = os.path.join(ROOT, "reports/work")
TARGET_SYSROOT = os.path.join(ROOT, "data/processed/w3-build/target-sysroot")


def read(path):
    return open(path, errors="replace").read()


def extract_deb(path):
    return subprocess.run(["dpkg-deb", "-f", path], capture_output=True, text=True, check=True).stdout


def successful_t91_debs():
    out = []
    for d in glob.glob(os.path.join(ROOT, "data/processed/m3-t91-builddeps/*")):
        st = os.path.join(d, "t91-build-status.txt")
        if os.path.isfile(st) and re.search(r"build_rc=0\b", read(st)):
            out.extend(sorted(glob.glob(os.path.join(d, "*.deb"))))
    return out


def main():
    log = []
    def say(s=""):
        print(s); log.append(s)

    host = read("/var/lib/dpkg/status")
    target = read(os.path.join(REPORTS, "t69-target-dpkg-status.txt"))
    target_names = set(re.findall(r"^Package: (.+)$", target, re.M))
    kept = []
    for block in host.strip("\n").split("\n\n"):
        if not block.strip():
            continue
        m = re.search(r"^Package: (.+)$", block, re.M)
        if m and m.group(1).strip() in target_names:
            continue
        kept.append(block)
    parts = ["\n\n".join(kept), target]
    for r in csv.DictReader(open(os.path.join(REPORTS, "t83-builddeps-manifest.tsv")), delimiter="\t"):
        p = os.path.join(ROOT, r["artifact"])
        parts.append("Status: install ok installed\n" + extract_deb(p))
    for pat in [
        "data/processed/m3-t86-builddeps/*/*.deb",
        "data/processed/m3-t88-builddeps/*/*.deb",
        "data/processed/m3-t89-clean/sqlite3/*.deb",
    ]:
        for p in sorted(glob.glob(os.path.join(ROOT, pat))):
            parts.append("Status: install ok installed\n" + extract_deb(p))
    for p in successful_t91_debs():
        parts.append("Status: install ok installed\n" + extract_deb(p))

    admin = tempfile.mkdtemp(prefix="t91-down-admin-")
    try:
        open(os.path.join(admin, "status"), "w").write("\n\n".join(parts) + "\n")
        say("T91 downstream build-dependency recheck (no build; no -d)")
        say("temporary admin: host + T69 target + T83 + T86 + T88 + T89 sqlite3 + T91 successful debs")
        say("target sysroot is read-only; no host package installs")
        say("")
        cases = []
        # Fresh source extraction for libnsl and openldap; gnupg2 uses its T69 tree.
        tmp = tempfile.mkdtemp(prefix="t91-down-src-")
        def extract(dsc, name):
            dest = os.path.join(tmp, name)
            subprocess.run(["dpkg-source", "--no-check", "-x", os.path.join(ROOT, dsc), dest],
                           capture_output=True, text=True, check=True)
            return dest
        cases.append(("libnsl", extract("data/raw/t88-sources/libnsl/1.3.0-3build3/libnsl_1.3.0-3build3.dsc", "libnsl")))
        gnupg2 = os.path.join(ROOT, "data/processed/w3-build/gnupg2/src")
        cases.append(("gnupg2", gnupg2))
        cases.append(("openldap", extract("data/raw/t86-sources/openldap/2.6.10+dfsg-0ubuntu0.24.04.1/openldap_2.6.10+dfsg-0ubuntu0.24.04.1.dsc", "openldap")))
        for name, src in cases:
            say(f"== {name} ({os.path.relpath(src, ROOT)})")
            if not os.path.isfile(os.path.join(src, "debian/control")):
                say("source control missing; skipped"); say(""); continue
            for label, args in [("full", []), ("arch-only -B", ["-B"])]:
                p = subprocess.run(
                    ["dpkg-checkbuilddeps", "--admindir=" + admin, "-a", "loong64",
                     "-P", "nocheck,nodoc"] + args + ["debian/control"],
                    cwd=src, capture_output=True, text=True)
                msg = (p.stderr or p.stdout).strip() or "(satisfied)"
                say(f"{label}: rc={p.returncode} {msg}")
            say("")
        open(os.path.join(REPORTS, "t91-downstream-preflight.log"), "w").write("\n".join(log) + "\n")
        print("wrote", os.path.join(REPORTS, "t91-downstream-preflight.log"))
    finally:
        shutil.rmtree(admin, ignore_errors=True)


if __name__ == "__main__":
    main()
