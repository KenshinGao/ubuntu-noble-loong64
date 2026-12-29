#!/usr/bin/env bash
# scp to/from the Loongson openEuler server; same credentials as loongson-ssh.sh.
# Usage: loongson-scp.sh LOCAL root@192.0.2.133:/remote/path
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
exec setsid -w scp \
  -o StrictHostKeyChecking=accept-new \
  -o UserKnownHostsFile="$REPO/reports/work/known_hosts-loongson" \
  -o PreferredAuthentications=password -o PubkeyAuthentication=no \
  -P 9999 "$@"
