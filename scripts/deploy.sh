#!/usr/bin/env bash
# Развёртывание релиза БЕЗ ПРОСТОЯ (blue-green) в предэксплуатационном окружении.
#
# Требования ЛР6:
#   - образ ТОЛЬКО притягивается из registry (по digest), на сервере не собирается;
#   - настройки окружения — в отдельном env-файле (не в образе, не в репозитории);
#   - проверка работающего релиза выполняется ДО признания выпуска успешным;
#   - при провале проверки выполняется возврат к предыдущей успешной версии.
#
# Blue-green: работают два слота (web-blue/web-green). Деплой идёт в НЕАКТИВНЫЙ
# слот, затем nginx мгновенно переключает на него трафик (reload, ~мс).
# Старый слот остаётся жив — это цель мгновенного отката.
set -eu

ENV_FILE="${DEPLOY_ENV_FILE:?Set DEPLOY_ENV_FILE}"
COMPOSE_FILE="${COMPOSE_FILE:-deploy/docker-compose.deploy.yml}"
STATE_FILE="${RELEASE_STATE_FILE:-.release-state}"
COLOR_FILE="${COLOR_STATE_FILE:-.active-color}"
UPSTREAM_FILE="${UPSTREAM_FILE:-deploy/upstream.conf}"

[ -f "$ENV_FILE" ] || { echo "Deployment env file not found: $ENV_FILE" >&2; exit 1; }
[ -f "$COMPOSE_FILE" ] || { echo "Compose file not found: $COMPOSE_FILE" >&2; exit 1; }

set -a
. "$ENV_FILE"
set +a

: "${IMAGE_REPOSITORY:?Set IMAGE_REPOSITORY}"
: "${NGINX_IMAGE:?Set NGINX_IMAGE}"
: "${IMAGE_TAG:?Set IMAGE_TAG}"
: "${IMAGE_DIGEST:?Set IMAGE_DIGEST}"
: "${NGINX_DIGEST:?Set NGINX_DIGEST}"
: "${APP_VERSION:?Set APP_VERSION}"
: "${POSTGRES_USER:?Set POSTGRES_USER}"
: "${POSTGRES_PASSWORD:?Set POSTGRES_PASSWORD}"
: "${POSTGRES_DB:?Set POSTGRES_DB}"
: "${SECRET_KEY:?Set SECRET_KEY}"

case "$IMAGE_TAG" in
  release-[0-9]*|[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]*) ;;
  *) echo "IMAGE_TAG must be release-* or a commit SHA" >&2; exit 1 ;;
esac

compose() { docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" "$@"; }

# Активный слот (по умолчанию blue). Деплой идёт в противоположный.
active="$(cat "$COLOR_FILE" 2>/dev/null || echo blue)"
case "$active" in
  blue) target=green ;;
  green) target=blue ;;
  *) active=blue; target=green ;;
esac

previous=""
[ -f "$STATE_FILE" ] && previous="$(cat "$STATE_FILE")"

# Притягиваем ровно те digest'ы, что прошли CI, и помечаем локальным тегом.
docker pull "${IMAGE_REPOSITORY}@${IMAGE_DIGEST}"
docker tag "${IMAGE_REPOSITORY}@${IMAGE_DIGEST}" "${IMAGE_REPOSITORY}:${IMAGE_TAG}"
docker pull "${NGINX_IMAGE}@${NGINX_DIGEST}"
docker tag "${NGINX_IMAGE}@${NGINX_DIGEST}" "${NGINX_IMAGE}:${IMAGE_TAG}"

export IMAGE_REPOSITORY IMAGE_TAG APP_VERSION IMAGE_DIGEST NGINX_IMAGE NGINX_DIGEST
export NGINX_PORT="${NGINX_PORT:-8080}"

# БД и nginx — стабильные (общие для слотов).
compose up -d --no-build db nginx

# Миграции — one-shot ДО запуска приложения, чтобы новый код не стартовал на
# несовместимой схеме (expand/contract). Контейнер приложения ещё не поднят.
compose run --rm --no-deps "web-${target}" python -m flask --app run db upgrade

# Накатываем релиз в НЕАКТИВНЫЙ слот (приложение стартует уже на новой схеме).
compose up -d --no-build "web-${target}"

# Ждём, пока новый слот станет healthy.
healthy=""
for attempt in $(seq 1 60); do
  healthy="$(compose ps --status running --format '{{.Health}}' "web-${target}" | grep -c '^healthy$' || true)"
  [ "$healthy" -ge 1 ] && break
  [ "$attempt" -eq 60 ] && { compose ps; echo "Slot web-${target} is not healthy" >&2; exit 1; }
  sleep 2
done

# Переключаем nginx на новый слот (мгновенно, reload без простоя).
printf 'set $upstream "web-%s";\n' "$target" > "$UPSTREAM_FILE"
compose exec -T nginx nginx -s reload

# Проверка релиза через nginx (уже на новом слоте).
if ! BASE_URL="${BASE_URL:-http://127.0.0.1:${NGINX_PORT:-8080}}" \
    EXPECTED_VERSION="$APP_VERSION" bash scripts/release_smoke.sh; then
  printf 'Release %s is NOT accepted: smoke check failed. Switching back to web-%s.\n' "$IMAGE_TAG" "$active" >&2
  printf 'set $upstream "web-%s";\n' "$active" > "$UPSTREAM_FILE"
  compose exec -T nginx nginx -s reload || true
  exit 1
fi

# Успех: старый слот остаётся жив (мгновенный откат), состояние обновляется.
[ -n "$previous" ] && [ "$previous" != "$IMAGE_TAG" ] && printf '%s\n' "$previous" > "${STATE_FILE}.previous"
printf '%s\n' "$target" > "$COLOR_FILE"
printf '%s\n' "$IMAGE_TAG" > "${STATE_FILE}.tmp"
mv "${STATE_FILE}.tmp" "$STATE_FILE"
printf 'Release %s accepted on web-%s (zero-downtime).\n' "$IMAGE_TAG" "$target"
