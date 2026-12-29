#!/bin/sh
# Non-interactive SSH_ASKPASS helper: reads the password from the environment.
# Used by scripts/test/loongson-ssh.sh / loongson-scp.sh; never logs the value.
printf '%s\n' "${LOONGSON_SSH_PASS:-}"
