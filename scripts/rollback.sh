#!/usr/bin/env bash
# Возврат предыдущей успешной версии (blue-green).
#
# По умолчанию просто переключает nginx на противоположный слот, который
# остался ЖИВ после деплоя — это мгновенный откат без перезапуска.
# Явный тег (ROLLBACK_TAG) дополнительно перекатывает целевой слот на него.
set -eu

ENV_FILE="${DEPLOY_ENV_FILE:?Set DEPLOY_ENV_FILE}"
COMPOSE_FILE="${COMPOSE_FILE:-deploy/docker-compose.deploy.yml}"
STATE_FILE="${RELEASE_STATE_FILE:-.release-state}"
COLOR_FILE="${COLOR_STATE_FILE:-.active-color}"
UPSTREAM_FILE="${UPSTREAM_FILE:-deploy/upstream.conf}"
ROLLBACK_TAG="${ROLLBACK_TAG:-}"

[ -f "$ENV_FILE" ] || { echo "Deployment env file not found: $ENV_FILE" >&2; exit 1; }

set -a
. "$ENV_FILE"
set +a

compose() { docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" "$@"; }

active="$(cat "$COLOR_FILE" 2>/dev/null || echo blue)"
case "$active" in
  blue) target=green ;;
  green) target=blue ;;
  *) active=blue; target=green ;;
esac

export IMAGE_REPOSITORY NGINX_IMAGE NGINX_PORT="${NGINX_PORT:-8080}"

if [ -n "$ROLLBACK_TAG" ]; then
  case "$ROLLBACK_TAG" in
    release-[0-9]*|[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]*) ;;
    *) echo "ROLLBACK_TAG must be release-* or a commit SHA" >&2; exit 1 ;;
  esac
  echo "Re-deploying web-${target} from ${ROLLBACK_TAG}" >&2
  docker pull "${IMAGE_REPOSITORY}:${ROLLBACK_TAG}"
  export IMAGE_TAG="$ROLLBACK_TAG"
  compose up -d --no-build "web-${target}"
  for attempt in $(seq 1 60); do
    healthy="$(compose ps --status running --format '{{.Health}}' "web-${target}" | grep -c '^healthy$' || true)"
    [ "$healthy" -ge 1 ] && break
    [ "$attempt" -eq 60 ] && { compose ps; exit 1; }
    sleep 2
  done
fi

# Мгновенное переключение на противоположный слот.
printf 'set $upstream "web-%s";\n' "$target" > "$UPSTREAM_FILE"
compose exec -T nginx nginx -s reload

BASE_URL="${BASE_URL:-http://127.0.0.1:${NGINX_PORT:-8080}}" \
EXPECTED_VERSION="${ROLLBACK_VERSION:-${ROLLBACK_TAG:-${APP_VERSION:-}}}" \
bash scripts/release_smoke.sh

previous_state=""
[ -f "$STATE_FILE" ] && previous_state="$(cat "$STATE_FILE")"

printf '%s\n' "$target" > "$COLOR_FILE"
if [ -n "$ROLLBACK_TAG" ]; then
  [ -n "$previous_state" ] && [ "$previous_state" != "$ROLLBACK_TAG" ] && printf '%s\n' "$previous_state" > "${STATE_FILE}.previous"
  printf '%s\n' "$ROLLBACK_TAG" > "${STATE_FILE}.tmp"
  mv "${STATE_FILE}.tmp" "$STATE_FILE"
fi
printf 'Switched traffic to web-%s (zero-downtime rollback).\n' "$target"
