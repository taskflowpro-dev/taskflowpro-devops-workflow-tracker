#!/usr/bin/env bash
set -euo pipefail

[[ "${TASKFLOW_AZURE_HOST:-}" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]] || {
    echo 'Set TASKFLOW_AZURE_HOST to the approved VM hostname or IPv4 address.' >&2
    exit 1
}
[[ "$AZURE_SSH_USER" =~ ^[a-z_][a-z0-9_-]*$ ]]
[[ "$FULL_SHA" =~ ^[a-f0-9]{40}$ ]]
[[ "$AZURE_API_DIGEST" =~ ^sha256:[a-f0-9]{64}$ ]]
[[ "$AZURE_WEB_DIGEST" =~ ^sha256:[a-f0-9]{64}$ ]]

# OpenSSH can interpret spaces in UserKnownHostsFile as file separators.
known_hosts=$(mktemp /tmp/taskflow-known-hosts.XXXXXXXX)
trap 'rm -f -- "$known_hosts"' EXIT
cp -- "$AZURE_KNOWN_HOSTS" "$known_hosts"

printf '%s %s %s\n' "$FULL_SHA" "$AZURE_API_DIGEST" "$AZURE_WEB_DIGEST" |
    ssh -F /dev/null -T -o BatchMode=yes -o IdentitiesOnly=yes \
        -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$known_hosts" \
        -o GlobalKnownHostsFile=/dev/null -o ConnectTimeout=15 \
        -o ServerAliveInterval=15 -o ServerAliveCountMax=4 \
        -i "$AZURE_SSH_KEY" -l "$AZURE_SSH_USER" -- "$TASKFLOW_AZURE_HOST"
