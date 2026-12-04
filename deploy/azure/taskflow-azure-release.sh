#!/bin/bash
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077

die() { printf '%s\n' "$*" >&2; exit 1; }

[[ "$EUID" == 0 ]] || die 'Run the installed release helper as root.'
cd /opt/taskflow-azure
exec 9>.release.lock
flock -n 9 || die 'Another Azure application release is running.'

check_mount() {
    local expected actual
    expected=$(cat /etc/taskflow-azure-disk-uuid) || die 'Expected disk UUID is unavailable.'
    actual=$(findmnt -nr -o UUID --mountpoint /srv/taskflow-data) || die 'Data disk is not mounted.'
    [[ -n "$expected" && "$actual" == "$expected" && -d /srv/taskflow-data/postgres ]] ||
        die 'Data disk UUID or PostgreSQL directory check failed.'
}

read_ref() {
    awk -v key="$1" 'index($0, key "=") == 1 { print substr($0, length(key) + 2); count++ }
        END { if (count != 1) exit 1 }' "$2"
}

check_ref() {
    [[ "$1" =~ ^"$2":([a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127})(@sha256:[a-f0-9]{64})?$ &&
       "$1" != "$2:latest" && "$1" != "$2:latest@"* ]]
}

compose() {
    local input=$1
    shift
    env -i PATH="$PATH" HOME=/root \
        docker compose --project-name taskflow-azure --env-file "$input" -f compose.yaml "$@"
}

healthy() {
    local service container status
    systemctl is-active --quiet taskflow-azure.service || return 1
    for service in db api web proxy; do
        container=$(compose .env ps -q "$service" 2>/dev/null) || return 1
        [[ -n "$container" ]] || return 1
        status=$(docker inspect --format '{{.State.Health.Status}} {{.Config.Image}}' "$container" 2>/dev/null) || return 1
        [[ "$status" == 'healthy '* ]] || return 1
        case "$service" in
            api) [[ "$status" == "healthy $api" ]] || return 1 ;;
            web) [[ "$status" == "healthy $web" ]] || return 1 ;;
        esac
    done
    curl --noproxy '*' --fail --silent --max-time 3 --output /dev/null http://127.0.0.1:8000/login
}

api_repo=hirukshanan/taskflow-backend
web_repo=hirukshanan/taskflow-frontend
[[ -f .env && ! -L .env && "$(stat -c '%u:%a' .env)" == '0:600' ]] ||
    die 'Expected a root-owned, mode 0600 .env file.'
check_mount
old_api=$(read_ref API_IMAGE .env) || die 'Expected exactly one API_IMAGE assignment.'
old_web=$(read_ref WEB_IMAGE .env) || die 'Expected exactly one WEB_IMAGE assignment.'
check_ref "$old_api" "$api_repo" && check_ref "$old_web" "$web_repo" ||
    die 'Current images must use the approved repositories and explicit tags.'

case "$#" in
    0)
        IFS= read -r -t 10 -n 190 request || die 'No valid release request received.'
        pattern='^([a-f0-9]{40}) (sha256:[a-f0-9]{64}) (sha256:[a-f0-9]{64})$'
        [[ "$request" =~ $pattern ]] || die 'Release request must contain a commit and two image digests.'
        api="$api_repo:azure-${BASH_REMATCH[1]}@${BASH_REMATCH[2]}"
        web="$web_repo:azure-${BASH_REMATCH[1]}@${BASH_REMATCH[3]}"
        ;;
    1)
        [[ "$1" == --rollback-schema-compatible ]] || die 'Unsupported release operation.'
        api=$(read_ref API_IMAGE .previous-images) || die 'Previous API image is unavailable.'
        web=$(read_ref WEB_IMAGE .previous-images) || die 'Previous frontend image is unavailable.'
        check_ref "$api" "$api_repo" && check_ref "$web" "$web_repo" ||
            die 'Previous image references are invalid.'
        ;;
    *) die 'Unsupported release operation.' ;;
esac

candidate=''
previous=''
cleanup() {
    [[ -z "$candidate" ]] || rm -f -- "$candidate"
    [[ -z "$previous" ]] || rm -f -- "$previous"
}
trap cleanup EXIT
candidate=$(mktemp .env.release.XXXXXXXX)
# Copy other lines verbatim, including secrets, without sourcing or printing them.
sed -e "s|^API_IMAGE=.*|API_IMAGE=$api|" -e "s|^WEB_IMAGE=.*|WEB_IMAGE=$web|" .env > "$candidate"
compose "$candidate" config --quiet >/dev/null 2>&1 || die 'Candidate Compose configuration is invalid.'

for image in "$api" "$web"; do
    if [[ "$image" == *@sha256:* ]]; then
        docker pull --quiet "$image" >/dev/null 2>&1 || die 'Could not pull a pinned application image.'
    else
        docker image inspect "$image" >/dev/null 2>&1 || die 'Previous unpinned image is absent from the local cache.'
    fi
done

check_mount
if [[ "$api" != "$old_api" || "$web" != "$old_web" ]]; then
    if [[ "$#" == 0 ]]; then
        previous=$(mktemp .previous-images.XXXXXXXX)
        printf 'API_IMAGE=%s\nWEB_IMAGE=%s\n' "$old_api" "$old_web" > "$previous"
        mv -fT -- "$previous" .previous-images
    fi
    mv -fT -- "$candidate" .env
fi

systemctl restart taskflow-azure.service ||
    die 'Service restart failed. Check the mount and systemd status from an administrator session.'
for attempt in {1..60}; do
    if healthy; then
        echo 'Azure deployment is healthy. All containers and the loopback endpoint passed.'
        exit 0
    fi
    sleep 3
done
die 'Azure deployment failed health checks. Review database migration compatibility before any rollback.'
