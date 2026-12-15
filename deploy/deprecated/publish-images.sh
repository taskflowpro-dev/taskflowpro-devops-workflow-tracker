#!/usr/bin/env bash
set -euo pipefail
umask 077

export DOCKER_CONFIG
DOCKER_CONFIG=$(mktemp -d)
trap 'docker logout >/dev/null 2>&1 || true; rm -rf -- "$DOCKER_CONFIG"' EXIT
printf '%s\n' "$DH_TOKEN" | docker login --username "$DH_USER" --password-stdin >&2

for repository in "$API_REPO" "$WEB_REPO"; do
    output=$(docker push "$repository:azure-$FULL_SHA")
    printf '%s\n' "$output" >&2
    printf '%s\n' "$output" | awk -v tag="azure-$FULL_SHA:" \
        '$1 == tag && $2 == "digest:" { print $3; matches++ } END { if (matches != 1) exit 1 }'
done
