#!/usr/bin/env bash
# Развёртывание релиза в предэксплуатационном окружении.
#
# Требования ЛР6:
#   - образ ТОЛЬКО притягивается из registry (по digest), на сервере не собирается;
#   - настройки окружения — в отдельном env-файле (не в образе, не в репозитории);
#   - проверка работающего релиза выполняется ДО признания выпуска успешным;
#   - при провале проверки выполняется возврат к предыдущей успешной версии.
set -eu

ENV_FILE="${DEPLOY_ENV_FILE:?Set DEPLOY_ENV_FILE}"
COMPOSE_FILE="${COMPOSE_FILE:-deploy/docker-compose.deploy.yml}"
STATE_FILE="${RELEASE_STATE_FILE:-.release-state}"

[ -f "$ENV_FILE" ] || { echo "Deployment env file not found: $ENV_FILE" >&2; exit 1; }
[ -f "$COMPOSE_FILE" ] || { echo "Compose file not found: $COMPOSE_FILE" >&2; exit 1; }

set -a
. "$ENV_FILE"
set +a

: "${IMAGE_REPOSITORY:?Set IMAGE_REPOSITORY}"
: "${NGINX_IMAGE:?Set NGINX_IMAGE}"
: "${IMAGE_TAG:?Set IMAGE_TAG}"
# Digest обязателен: развёртывается ровно тот образ, который прошёл проверки.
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

previous=""
if [ -f "$STATE_FILE" ]; then previous="$(cat "$STATE_FILE")"; fi

# Притягиваем ровно те digest'ы, которые прошли CI-проверки, и помечаем их
# локальным тегом для compose. Сборки на сервере нет.
docker pull "${IMAGE_REPOSITORY}@${IMAGE_DIGEST}"
docker tag "${IMAGE_REPOSITORY}@${IMAGE_DIGEST}" "${IMAGE_REPOSITORY}:${IMAGE_TAG}"
docker pull "${NGINX_IMAGE}@${NGINX_DIGEST}"
docker tag "${NGINX_IMAGE}@${NGINX_DIGEST}" "${NGINX_IMAGE}:${IMAGE_TAG}"

export IMAGE_REPOSITORY IMAGE_TAG APP_VERSION IMAGE_DIGEST NGINX_IMAGE NGINX_DIGEST

compose up -d --no-build --scale web=2

for attempt in $(seq 1 60); do
  if compose ps --status running --format '{{.Health}}' | grep -q '^healthy$' \
      && [ "$(compose ps --status running --format '{{.Health}}' | grep -c '^healthy$')" -ge 4 ]; then
    break
  fi
  [ "$attempt" -eq 60 ] && { compose ps; exit 1; }
  sleep 2
done

# Миграции — один раз на релиз и до smoke-проверки.
compose exec -T --index 1 web python -m flask --app run db upgrade

if ! BASE_URL="${BASE_URL:-http://127.0.0.1:${NGINX_PORT:-8080}}" \
    EXPECTED_VERSION="$APP_VERSION" bash scripts/release_smoke.sh; then
  printf 'Release %s is NOT accepted: smoke check failed.\n' "$IMAGE_TAG" >&2
  if [ -n "$previous" ] && [ "$previous" != "$IMAGE_TAG" ]; then
    printf 'Rolling back to previous release %s ...\n' "$previous" >&2
    DEPLOY_ENV_FILE="$ENV_FILE" ROLLBACK_TAG="$previous" bash scripts/rollback.sh
  fi
  exit 1
fi

if [ -n "$previous" ] && [ "$previous" != "$IMAGE_TAG" ]; then
  printf '%s\n' "$previous" > "${STATE_FILE}.previous"
fi
printf '%s\n' "$IMAGE_TAG" > "${STATE_FILE}.tmp"
mv "${STATE_FILE}.tmp" "$STATE_FILE"
printf 'Release %s accepted.\n' "$IMAGE_TAG"
