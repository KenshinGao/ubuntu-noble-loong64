#!/usr/bin/env bash
# Shared internal-only tokens checked by the release validators (internal file;
# not installed in any release image).
# Explicit project/internal tokens: scanned across the whole release tree.
RELEASE_INTERNAL_RE='(M2_SYSTEMD|M4_|m2-systemd|m2-apt|m4-live|m4-target|m4-installer|m4-powerctl|loong64-m2|w3-bootstrap|milestone|QEMU-only|full/UEFI)'
# Generic milestone/task IDs: scanned only in release-authored runtime/config
# paths (Ubuntu package data legitimately contains M1/M2/M3/M4/B2/Txx strings).
RELEASE_TASK_RE='(\bM[1-4][a-z]?\b|\bB2\b|\bT[0-9]{2}\b)'
RELEASE_FORBIDDEN_RE="($RELEASE_INTERNAL_RE|$RELEASE_TASK_RE)"

# Human-readable list of internal filenames that must not survive in a release.
RELEASE_INTERNAL_NAMES='m2-* m4-* *t60* *t61* *t63* *smoke* w3-*'
