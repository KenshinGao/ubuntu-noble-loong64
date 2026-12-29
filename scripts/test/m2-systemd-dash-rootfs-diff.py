#!/usr/bin/env python3
"""Compare two unpacked rootfs trees without following symlinks.

The T55 rootfs intentionally contains dangling symlinks (for example
/etc/sysctl.d/99-sysctl.conf) and device nodes, so plain `diff -qr` reports
compare errors.  This helper records each entry type, mode, symlink target,
SHA256 (regular files), or device major/minor and prints a deterministic diff.
"""
import hashlib
import os
import stat
import sys


def file_sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def scan(root):
    entries = {}

    def walk(path, rel):
        with os.scandir(path) as it:
            children = sorted(it, key=lambda e: e.name)
        for e in children:
            relp = f"{rel}/{e.name}" if rel else e.name
            st = e.stat(follow_symlinks=False)
            mode = stat.S_IMODE(st.st_mode)
            if stat.S_ISLNK(st.st_mode):
                entries[relp] = ("symlink", mode, os.readlink(e.path))
            elif stat.S_ISDIR(st.st_mode):
                entries[relp] = ("dir", mode, "")
                walk(e.path, relp)
            elif stat.S_ISREG(st.st_mode):
                entries[relp] = ("file", mode, st.st_size, file_sha256(e.path))
            elif stat.S_ISCHR(st.st_mode):
                entries[relp] = ("chr", mode, os.major(st.st_rdev), os.minor(st.st_rdev))
            elif stat.S_ISBLK(st.st_mode):
                entries[relp] = ("blk", mode, os.major(st.st_rdev), os.minor(st.st_rdev))
            elif stat.S_ISFIFO(st.st_mode):
                entries[relp] = ("fifo", mode, "")
            elif stat.S_ISSOCK(st.st_mode):
                entries[relp] = ("socket", mode, "")
            else:
                entries[relp] = ("other", mode, "")

    walk(root, "")
    return entries


def fmt(ent):
    kind = ent[0]
    mode = f"{ent[1]:04o}"
    if kind == "file":
        return f"file mode=0{mode} size={ent[2]} sha256={ent[3]}"
    if kind == "symlink":
        return f"symlink mode=0{mode} target={ent[2]}"
    if kind in ("chr", "blk"):
        return f"{kind} mode=0{mode} major={ent[2]} minor={ent[3]}"
    return f"{kind} mode=0{mode}"


def main():
    if len(sys.argv) != 3:
        print("usage: m2-systemd-dash-rootfs-diff.py OLD_ROOTFS NEW_ROOTFS", file=sys.stderr)
        return 2
    old_root, new_root = map(os.path.abspath, sys.argv[1:3])
    old = scan(old_root)
    new = scan(new_root)
    added = sorted(set(new) - set(old))
    removed = sorted(set(old) - set(new))
    changed = sorted(p for p in old.keys() & new.keys() if old[p] != new[p])
    print(f"# rootfs diff (no symlink following)")
    print(f"# old: {old_root}")
    print(f"# new: {new_root}")
    print(f"# added={len(added)} removed={len(removed)} changed={len(changed)}")
    for rel in removed:
        print(f"REMOVED {rel}: {fmt(old[rel])}")
    for rel in added:
        print(f"ADDED   {rel}: {fmt(new[rel])}")
    for rel in changed:
        print(f"CHANGED {rel}")
        print(f"  old: {fmt(old[rel])}")
        print(f"  new: {fmt(new[rel])}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
