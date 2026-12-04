#!/usr/bin/env bash
# Возврат предыдущей версии (blue-green) — мгновенное переключение слота.
#
# По умолчанию переключает nginx на противоположный слот (он жив) и обновляет
# состояние (.active-color/.release-state), чтобы следующий деплой взял
# корректный «previous». Явный ROLLBACK_TAG дополнительно перекатывает слот.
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

[ -f "$UPSTREAM_FILE" ] || printf 'set $upstream "web-blue";\n' > "$UPSTREAM_FILE"

active="$(cat "$COLOR_FILE" 2>/dev/null || echo blue)"
case "$active" in
  blue) target=green ;;
  green) target=blue ;;
  *) active=blue; target=green ;;
esac

export IMAGE_REPOSITORY NGINX_IMAGE NGINX_PORT="${NGINX_PORT:-8080}"

# Тег целевого слота (для проверки версии и записи в state).
target_tag="$(cat ".color-${target}-tag" 2>/dev/null || true)"

# compose интерполирует ВЕСЬ файл, поэтому IMAGE_TAG и APP_VERSION обязаны быть
# заданы даже для `compose exec`: иначе ${IMAGE_TAG:?} в описании сервисов
# роняет команду ещё до того, как она выполнится. Раньше это ломало откат
# без ROLLBACK_TAG — upstream.conf уже переписан, а nginx не перезагружен.
export IMAGE_TAG="${ROLLBACK_TAG:-${target_tag:-${IMAGE_TAG:-}}}"
: "${IMAGE_TAG:?Set IMAGE_TAG, ROLLBACK_TAG or .color-${target}-tag}"
export APP_VERSION="${ROLLBACK_VERSION:-$IMAGE_TAG}"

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
  target_tag="$ROLLBACK_TAG"
fi

# Мгновенное переключение на целевой (предыдущий) слот.
printf 'set $upstream "web-%s";\n' "$target" > "$UPSTREAM_FILE"
compose exec -T nginx nginx -t
compose exec -T nginx nginx -s reload

BASE_URL="${BASE_URL:-http://127.0.0.1:${NGINX_PORT:-8080}}" \
EXPECTED_VERSION="${ROLLBACK_VERSION:-${target_tag:-$APP_VERSION}}" \
bash scripts/release_smoke.sh

# Состояние: активный слот = target; .release-state = тег целевого слота.
printf '%s\n' "$target" > "$COLOR_FILE"
if [ -n "$target_tag" ]; then
  current="$(cat "$STATE_FILE" 2>/dev/null || true)"
  if [ -n "$current" ] && [ "$current" != "$target_tag" ]; then
    printf '%s\n' "$current" > "${STATE_FILE}.previous"
  fi
  printf '%s\n' "$target_tag" > "${STATE_FILE}.tmp"
  mv "${STATE_FILE}.tmp" "$STATE_FILE"
fi
printf 'Switched traffic to web-%s (zero-downtime rollback).\n' "$target"
