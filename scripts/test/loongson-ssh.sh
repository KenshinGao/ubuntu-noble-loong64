#!/usr/bin/env bash
# Run ssh against the Loongson openEuler server (test/validation only).
# Password is read from $LOONGSON_SSH_PASS or .secrets/loongson-ssh.pass
# (gitignored). Do not pass the password on the command line or log it.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS="${LOONGSON_SSH_PASS:-}"
if [ -z "$PASS" ] && [ -r "$REPO/.secrets/loongson-ssh.pass" ]; then
  PASS="$(cat "$REPO/.secrets/loongson-ssh.pass")"
fi
if [ -z "$PASS" ]; then
  echo "error: set LOONGSON_SSH_PASS or create .secrets/loongson-ssh.pass" >&2
  exit 2
fi
export LOONGSON_SSH_PASS="$PASS"
export SSH_ASKPASS="$REPO/scripts/test/ssh-askpass.sh"
export SSH_ASKPASS_REQUIRE=force
export DISPLAY="${DISPLAY:-:0}"
exec setsid -w ssh \
  -o StrictHostKeyChecking=accept-new \
  -o UserKnownHostsFile="$REPO/reports/work/known_hosts-loongson" \
  -o PreferredAuthentications=password -o PubkeyAuthentication=no \
  -o ConnectTimeout=15 -o ServerAliveInterval=30 \
  -p 9999 root@192.0.2.133 "$@"
