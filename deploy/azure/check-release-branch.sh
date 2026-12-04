#!/bin/sh
set -eu

branch=feature/terraform-integration
test -z "${CHANGE_ID:-}${CHANGE_BRANCH:-}${CHANGE_TARGET:-}${TAG_NAME:-}"
test -z "${BRANCH_NAME:-}" || test "$BRANCH_NAME" = "$branch"
test "${CHECKED_OUT_BRANCH:-}" = "origin/$branch"
tip=$(git rev-parse --verify "refs/remotes/origin/$branch")
test "$(git rev-parse HEAD)" = "$tip"
