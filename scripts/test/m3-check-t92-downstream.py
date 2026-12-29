#!/usr/bin/env python3
"""T92: recheck bluez-chain and python3.12 Build-Depends after T92 outputs."""
import csv, glob, os, re, shutil, subprocess, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
REPORTS = os.path.join(ROOT, "reports/work")


def read(path):
    return open(path, errors="replace").read()


def deb_fields(path):
    return subprocess.run(["dpkg-deb", "-f", path], capture_output=True, text=True, check=True).stdout


def successful_debs(root_pattern, status_name):
    out = []
    for d in glob.glob(os.path.join(ROOT, root_pattern, "*")):
        st = os.path.join(d, status_name)
        if os.path.isfile(st) and re.search(r"build_rc=0\b", read(st)):
            out.extend(sorted(glob.glob(os.path.join(d, "*.deb"))))
    return out


def build_admin():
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
        parts.append("Status: install ok installed\n" + deb_fields(os.path.join(ROOT, r["artifact"])))
    for pat in ["data/processed/m3-t86-builddeps/*/*.deb", "data/processed/m3-t88-builddeps/*/*.deb",
                "data/processed/m3-t89-clean/sqlite3/*.deb"]:
        for p in sorted(glob.glob(os.path.join(ROOT, pat))):
            parts.append("Status: install ok installed\n" + deb_fields(p))
    for p in successful_debs("data/processed/m3-t91-builddeps", "t91-build-status.txt"):
        parts.append("Status: install ok installed\n" + deb_fields(p))
    for p in successful_debs("data/processed/m3-t92-builddeps", "t92-build-status.txt"):
        parts.append("Status: install ok installed\n" + deb_fields(p))
    admin = tempfile.mkdtemp(prefix="t92-down-admin-")
    open(os.path.join(admin, "status"), "w").write("\n\n".join(parts) + "\n")
    return admin


def main():
    log = []
    def say(s=""):
        print(s); log.append(s)

    admin = build_admin()
    tmp = tempfile.mkdtemp(prefix="t92-down-src-")
    try:
        say("T92 downstream Build-Depends recheck (no build; no -d)")
        say("temporary admin: host + T69 target + T83 + T86 + T88 + T89 sqlite3 + T91 + T92 successful debs")
        say("target sysroot read-only; no host package installs")
        say("")
        cases = [
            ("bluez", "data/raw/t88-sources/bluez/5.72-0ubuntu5.8/bluez_5.72-0ubuntu5.8.dsc", ["full", "-B"]),
            ("libical3", "data/raw/t88-sources/libical3/3.0.17-1.1build3/libical3_3.0.17-1.1build3.dsc", ["full", "-B"]),
            ("alsa-lib", "data/raw/t88-sources/alsa-lib/1.2.11-1ubuntu0.6/alsa-lib_1.2.11-1ubuntu0.6.dsc", ["full", "-B"]),
            ("python-docutils", "data/raw/t88-sources/python-docutils/0.20.1+dfsg-3/python-docutils_0.20.1+dfsg-3.dsc", ["full", "-A"]),
            ("python-roman", "data/raw/t92-sources/python-roman/3.3-3/python-roman_3.3-3.dsc", ["full", "-A"]),
            ("python3.12", "data/raw/t86-sources/python3.12/3.12.3-1ubuntu0.19/python3.12_3.12.3-1ubuntu0.19.dsc", ["full", "-B"]),
        ]
        for name, dsc, modes in cases:
            src = os.path.join(tmp, name)
            subprocess.run(["dpkg-source", "--no-check", "-x", os.path.join(ROOT, dsc), src],
                           capture_output=True, text=True, check=True)
            say(f"== {name}")
            for mode in modes:
                args = [] if mode == "full" else [mode]
                p = subprocess.run(["dpkg-checkbuilddeps", "--admindir=" + admin, "-a", "loong64",
                                    "-P", "nocheck,nodoc"] + args + ["debian/control"],
                                   cwd=src, capture_output=True, text=True)
                msg = (p.stderr or p.stdout).strip() or "(satisfied)"
                say(f"{mode}: rc={p.returncode} {msg}")
            say("")
        open(os.path.join(REPORTS, "t92-downstream-preflight.log"), "w").write("\n".join(log) + "\n")
        print("wrote", os.path.join(REPORTS, "t92-downstream-preflight.log"))
    finally:
        shutil.rmtree(admin, ignore_errors=True)
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
