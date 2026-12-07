
#!/usr/bin/env bash
set -euo pipefail

[[ "${TASKFLOW_AZURE_HOST:-}" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]] || {
    echo 'Invalid Azure VM hostname or IP address.' >&2
    exit 1
}

[[ "$AZURE_SSH_USER" =~ ^[a-z_][a-z0-9_-]*$ ]]
[[ "$FULL_SHA" =~ ^[a-f0-9]{40}$ ]]
[[ "$AZURE_API_DIGEST" =~ ^sha256:[a-f0-9]{64}$ ]]
[[ "$AZURE_WEB_DIGEST" =~ ^sha256:[a-f0-9]{64}$ ]]

: "${SSHPASS:?Azure VM password is missing}"

command -v sshpass >/dev/null || {
    echo 'sshpass is not installed.' >&2
    exit 1
}

known_hosts=$(mktemp /tmp/taskflow-known-hosts.XXXXXXXX)

trap 'rm -f -- "$known_hosts"' EXIT

cp -- "$AZURE_KNOWN_HOSTS" "$known_hosts"

printf '%s %s %s\n' \
    "$FULL_SHA" \
    "$AZURE_API_DIGEST" \
    "$AZURE_WEB_DIGEST" |
    sshpass -e ssh -F /dev/null -T \
        -o BatchMode=no \
        -o PubkeyAuthentication=no \
        -o PreferredAuthentications=password \
        -o NumberOfPasswordPrompts=1 \
        -o StrictHostKeyChecking=yes \
        -o HostKeyAlgorithms=ssh-ed25519 \
        -o UserKnownHostsFile="$known_hosts" \
        -o GlobalKnownHostsFile=/dev/null \
        -o ConnectTimeout=15 \
        -o ServerAliveInterval=15 \
        -o ServerAliveCountMax=4 \
        -l "$AZURE_SSH_USER" \
        -- "$TASKFLOW_AZURE_HOST" \
        '/usr/bin/sudo -n /usr/local/sbin/taskflow-azure-release'
