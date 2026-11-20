#!/usr/bin/env bash
set -eu

ENV_FILE="${DEPLOY_ENV_FILE:?Set DEPLOY_ENV_FILE}"
COMPOSE_FILE="${COMPOSE_FILE:-deploy/docker-compose.deploy.yml}"
STATE_FILE="${RELEASE_STATE_FILE:-.release-state}"
ROLLBACK_TAG="${ROLLBACK_TAG:-}"

[ -f "$ENV_FILE" ] || { echo "Deployment env file not found: $ENV_FILE" >&2; exit 1; }
[ -n "$ROLLBACK_TAG" ] || [ -f "$STATE_FILE" ] || {
  echo "No saved release found; set ROLLBACK_TAG explicitly" >&2
  exit 1
}

set -a
. "$ENV_FILE"
set +a

if [ -z "$ROLLBACK_TAG" ]; then
  ROLLBACK_TAG="$(cat "$STATE_FILE")"
fi
case "$ROLLBACK_TAG" in
  release-[0-9]*|[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]*) ;;
  *) echo "ROLLBACK_TAG must be release-* or a commit SHA" >&2; exit 1 ;;
esac

export IMAGE_TAG="$ROLLBACK_TAG"
export APP_VERSION="${ROLLBACK_VERSION:-$ROLLBACK_TAG}"
export DEPLOY_ENV_FILE="$ENV_FILE"

compose() { docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" "$@"; }
compose pull
compose up -d --no-build --scale web=2

for attempt in $(seq 1 60); do
  healthy="$(compose ps --status running --format '{{.Health}}' | grep -c '^healthy$' || true)"
  if [ "$healthy" -ge 4 ]; then break; fi
  [ "$attempt" -eq 60 ] && { compose ps; exit 1; }
  sleep 2
done

BASE_URL="${BASE_URL:-http://127.0.0.1:${NGINX_PORT:-8080}}" \
EXPECTED_VERSION="$APP_VERSION" scripts/release_smoke.sh

printf '%s\n' "$ROLLBACK_TAG" > "${STATE_FILE}.tmp"
mv "${STATE_FILE}.tmp" "$STATE_FILE"
