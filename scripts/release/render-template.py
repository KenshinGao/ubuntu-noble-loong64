#!/usr/bin/env python3
"""Render @NAME@ placeholders in a release template from the environment."""
import os
import re
import sys

if len(sys.argv) != 2:
    sys.stderr.write("usage: render-template.py TEMPLATE\n")
    sys.exit(2)

path = sys.argv[1]
try:
    with open(path, "r", encoding="utf-8") as fh:
        text = fh.read()
except OSError as exc:
    sys.stderr.write(f"render-template: cannot read {path}: {exc}\n")
    sys.exit(1)

missing = []


def replace(match):
    key = match.group(1)
    value = os.environ.get(key)
    if value is None:
        missing.append(key)
        return ""
    return value


rendered = re.sub(r"@([A-Z0-9_]+)@", replace, text)
if missing:
    sys.stderr.write("render-template: missing template variables: "
                     + ", ".join(sorted(set(missing))) + "\n")
    sys.exit(1)
sys.stdout.write(rendered)
