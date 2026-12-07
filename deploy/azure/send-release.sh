#!/usr/bin/env bash
set -euo pipefail

die() {
    printf '%s\n' "$*" >&2
    exit 1
}

: "${AZURE_SSH_PASSWORD:?Missing Jenkins VM password}"
: "${TASKFLOW_AZURE_HOST_FINGERPRINT:?Missing pinned Azure host fingerprint}"

[[ "${TASKFLOW_AZURE_HOST:-}" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]] ||
    die 'Invalid Azure hostname or IP.'
[[ "${AZURE_SSH_USER:-}" =~ ^[a-z_][a-z0-9_-]*$ ]] ||
    die 'Invalid Azure SSH username.'
[[ "${FULL_SHA:-}" =~ ^[a-f0-9]{40}$ ]] ||
    die 'Invalid release commit SHA.'
[[ "${AZURE_API_DIGEST:-}" =~ ^sha256:[a-f0-9]{64}$ ]] ||
    die 'Invalid backend image digest.'
[[ "${AZURE_WEB_DIGEST:-}" =~ ^sha256:[a-f0-9]{64}$ ]] ||
    die 'Invalid frontend image digest.'
[[ -s "${AZURE_KNOWN_HOSTS:-}" ]] ||
    die 'The Jenkins known_hosts file is empty or missing.'

ssh_dir=$(mktemp -d /tmp/taskflow-ssh.XXXXXXXX)
known_hosts="$ssh_dir/known_hosts"
askpass="$ssh_dir/askpass"
trap 'rm -f -- "$known_hosts" "$askpass"; rmdir -- "$ssh_dir"' EXIT

host_entries=$(ssh-keygen -F "$TASKFLOW_AZURE_HOST" -f "$AZURE_KNOWN_HOSTS") ||
    die "No saved SSH host key for $TASKFLOW_AZURE_HOST."

while read -r host key_type public_key rest; do
    [[ "$key_type" == ssh-ed25519 ]] || continue

    fingerprint=$(printf '%s %s\n' "$key_type" "$public_key" |
        ssh-keygen -E sha256 -lf - | awk '{print $2}') || continue

    if [[ "$fingerprint" == "$TASKFLOW_AZURE_HOST_FINGERPRINT" ]]; then
        printf '%s %s %s\n' "$TASKFLOW_AZURE_HOST" "$key_type" "$public_key" > "$known_hosts"
        break
    fi
done <<< "$host_entries"

[[ -s "$known_hosts" ]] ||
    die 'The Azure ED25519 host key does not match the pinned fingerprint.'

# OpenSSH calls this script to read the password from Jenkins's environment.
cat > "$askpass" <<'EOF'
#!/bin/sh
printf '%s\n' "$AZURE_SSH_PASSWORD"
EOF
chmod 700 "$askpass"

export SSH_ASKPASS="$askpass"
export SSH_ASKPASS_REQUIRE=force

printf '%s %s %s\n' "$FULL_SHA" "$AZURE_API_DIGEST" "$AZURE_WEB_DIGEST" |
    ssh -F /dev/null -T \
        -o BatchMode=no \
        -o PreferredAuthentications=password \
        -o PubkeyAuthentication=no \
        -o NumberOfPasswordPrompts=1 \
        -o StrictHostKeyChecking=yes \
        -o HostKeyAlgorithms=ssh-ed25519 \
        -o UserKnownHostsFile="$known_hosts" \
        -o GlobalKnownHostsFile=/dev/null \
        -o ConnectTimeout=15 \
        -o ServerAliveInterval=15 \
        -o ServerAliveCountMax=4 \
        -l "$AZURE_SSH_USER" -- "$TASKFLOW_AZURE_HOST" \
        '/usr/bin/sudo -n /usr/local/sbin/taskflow-azure-release'
