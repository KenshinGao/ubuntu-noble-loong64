#!/usr/bin/env python3
"""T92: verify built libnsl/krb5 chain debs and their ELF payloads."""
import csv, glob, hashlib, io, json, os, re, subprocess, tarfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BUILDROOT = os.path.join(ROOT, "data/processed/m3-t92-builddeps")
REPORTS = os.path.join(ROOT, "reports/work")
EM_LOONGARCH = 258


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def build_status(source_dir):
    path = os.path.join(source_dir, "t92-build-status.txt")
    if not os.path.isfile(path):
        return None
    text = open(path, errors="replace").read().strip()
    m = re.match(
        r"source=(\S+) build_flag=(\S+) check_rc=(\d+) mode_check_rc=(\d+) "
        r"build_rc=(\d+) include_style=(\S+)", text
    )
    if not m:
        return None
    return {
        "source": m.group(1),
        "build_flag": m.group(2),
        "check_rc": int(m.group(3)),
        "mode_check_rc": int(m.group(4)),
        "build_rc": int(m.group(5)),
        "include_style": m.group(6),
        "status": text,
    }


def inspect_elf(data):
    if len(data) < 20 or data[:4] != b"\x7fELF":
        return None
    endian = "little" if data[5] == 1 else "big" if data[5] == 2 else "?"
    machine = int.from_bytes(data[18:20], endian)
    return {"class": data[4], "endian": endian, "machine": machine}


def main():
    sources = []
    for d in sorted(glob.glob(os.path.join(BUILDROOT, "*"))):
        if not os.path.isdir(d):
            continue
        st = build_status(d)
        if st and st["build_rc"] == 0:
            sources.append((d, st))

    deb_rows = []
    result_rows = []
    all_foreign = []
    for d, st in sources:
        debs = sorted(glob.glob(os.path.join(d, "*.deb")))
        source_elf = 0
        source_foreign = 0
        for deb in debs:
            pkg = subprocess.run(
                ["dpkg-deb", "-f", deb, "Package"], capture_output=True, text=True, check=True
            ).stdout.strip()
            ver = subprocess.run(
                ["dpkg-deb", "-f", deb, "Version"], capture_output=True, text=True, check=True
            ).stdout.strip()
            arch = subprocess.run(
                ["dpkg-deb", "-f", deb, "Architecture"], capture_output=True, text=True, check=True
            ).stdout.strip()
            fsize = os.path.getsize(deb)
            elf_files = []
            foreign = []
            file_count = 0
            raw = subprocess.run(
                ["dpkg-deb", "--fsys-tarfile", deb], capture_output=True, check=True
            ).stdout
            with tarfile.open(fileobj=io.BytesIO(raw), mode="r:") as tf:
                for member in tf.getmembers():
                    if not member.isfile():
                        continue
                    file_count += 1
                    f = tf.extractfile(member)
                    if f is None:
                        continue
                    data = f.read()
                    info = inspect_elf(data)
                    if info is None:
                        continue
                    name = member.name.lstrip("./")
                    elf_files.append(name)
                    if info["machine"] != EM_LOONGARCH or info["class"] != 2 or info["endian"] != "little":
                        foreign.append((name, info))
            source_elf += len(elf_files)
            source_foreign += len(foreign)
            all_foreign.extend((pkg, n, i) for n, i in foreign)
            deb_rows.append({
                "source": st["source"],
                "package": pkg,
                "version": ver,
                "architecture": arch,
                "deb": os.path.relpath(deb, ROOT),
                "sha256": sha256(deb),
                "size": fsize,
                "files": file_count,
                "elf_files": len(elf_files),
                "foreign_elf": len(foreign),
                "elf_list": ";".join(elf_files),
                "foreign_detail": ";".join(f"{n}:m={i['machine']},c={i['class']},e={i['endian']}" for n, i in foreign),
            })
        result_rows.append({
            "source": st["source"],
            "build_flag": st["build_flag"],
            "check_rc": st["check_rc"],
            "mode_check_rc": st["mode_check_rc"],
            "build_rc": st["build_rc"],
            "include_style": st["include_style"],
            "deb_count": len(debs),
            "elf_files": source_elf,
            "foreign_elf": source_foreign,
            "status": "SUCCESS" if st["build_rc"] == 0 else "FAILED",
        })

    with open(os.path.join(REPORTS, "t92-chain-debs-manifest.tsv"), "w", newline="") as f:
        fields = ["source", "package", "version", "architecture", "deb", "sha256", "size",
                  "files", "elf_files", "foreign_elf", "elf_list", "foreign_detail"]
        w = csv.DictWriter(f, fieldnames=fields, delimiter="\t")
        w.writeheader(); w.writerows(deb_rows)
    with open(os.path.join(REPORTS, "t92-chain-builds-results.tsv"), "w", newline="") as f:
        fields = ["source", "build_flag", "check_rc", "mode_check_rc", "build_rc",
                  "include_style", "deb_count", "elf_files", "foreign_elf", "status"]
        w = csv.DictWriter(f, fieldnames=fields, delimiter="\t")
        w.writeheader(); w.writerows(result_rows)

    packages = {r["package"] for r in deb_rows}
    summary = {
        "successful_sources": [r["source"] for r in result_rows],
        "builds": len(result_rows),
        "debs": len(deb_rows),
        "elf_files": sum(r["elf_files"] for r in result_rows),
        "foreign_elf": sum(r["foreign_elf"] for r in result_rows),
        "architectures": sorted({r["architecture"] for r in deb_rows}),
        "key_packages": {p: (p in packages) for p in [
            "python3-roman", "python3-docutils", "docutils-common", "docutils-doc",
            "bluez", "libbluetooth-dev", "libical-dev", "libasound2-dev"]},
        "elf_machine": "LoongArch (258)",
        "include_style": "isystem",
    }
    with open(os.path.join(REPORTS, "t92-chain-summary.json"), "w") as f:
        json.dump(summary, f, indent=2, sort_keys=True); f.write("\n")

    print("successful_sources", summary["successful_sources"])
    print("debs", summary["debs"], "elf_files", summary["elf_files"], "foreign_elf", summary["foreign_elf"])
    print("architectures", summary["architectures"])
    print("key_packages", summary["key_packages"])
    if all_foreign:
        print("FOREIGN", all_foreign[:20])
        raise SystemExit(1)


if __name__ == "__main__":
    main()
