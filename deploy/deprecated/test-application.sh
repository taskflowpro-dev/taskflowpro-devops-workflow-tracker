#!/usr/bin/env bash
set -euo pipefail

network=$(docker network create "taskflow-test-$(cat /proc/sys/kernel/random/uuid)")
db=''
cleanup() {
    if [[ -n "$db" ]]; then docker rm -f -v "$db" >/dev/null || true; fi
    docker network rm "$network" >/dev/null || true
}
trap cleanup EXIT

# Disposable PostgreSQL reachable only on the CI test network.
db=$(docker run -d --network "$network" --network-alias pg \
    -e POSTGRES_HOST_AUTH_METHOD=trust -e POSTGRES_DB=taskflow_test postgres:17-alpine)
for attempt in {1..45}; do
    if docker exec "$db" pg_isready -h 127.0.0.1 -U postgres -d taskflow_test >/dev/null; then
        break
    fi
    if [[ "$attempt" == 45 ]]; then
        echo 'CI PostgreSQL did not become ready.' >&2
        exit 1
    fi
    sleep 2
done

git archive HEAD backend database | docker run --rm -i --network "$network" \
    -e DATABASE_URL=jdbc:postgresql://pg:5432/taskflow_test -e DATABASE_USERNAME=postgres \
    -e TEST_DATABASE_URL=jdbc:postgresql://pg:5432/taskflow_test -e TEST_DATABASE_USERNAME=postgres \
    -e JWT_SECRET=ci-disposable-test-signing-value-only \
    -e SPRING_FLYWAY_LOCATIONS=filesystem:../database/migrations \
    eclipse-temurin:25-jdk sh -ec 'tar -xf -; cd backend; sh ./mvnw -B test'

git archive HEAD frontend | docker run --rm -i node:22-alpine \
    sh -ec 'tar -xf -; cd frontend; npm ci; npm test'
