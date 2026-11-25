#!/usr/bin/env bash
set -eu

ENV_FILE="${DEPLOY_ENV_FILE:?Set DEPLOY_ENV_FILE}"
COMPOSE_FILE="${COMPOSE_FILE:-deploy/docker-compose.deploy.yml}"
STATE_FILE="${RELEASE_STATE_FILE:-.release-state}"
requested_image_repository="${IMAGE_REPOSITORY:-}"
requested_nginx_image="${NGINX_IMAGE:-}"
requested_image_tag="${IMAGE_TAG:-}"
requested_app_version="${APP_VERSION:-}"

[ -f "$ENV_FILE" ] || { echo "Deployment env file not found: $ENV_FILE" >&2; exit 1; }
[ -f "$COMPOSE_FILE" ] || { echo "Compose file not found: $COMPOSE_FILE" >&2; exit 1; }

set -a
. "$ENV_FILE"
set +a

[ -n "${requested_image_repository:-}" ] && IMAGE_REPOSITORY="$requested_image_repository"
[ -n "${requested_nginx_image:-}" ] && NGINX_IMAGE="$requested_nginx_image"
[ -n "${requested_image_tag:-}" ] && IMAGE_TAG="$requested_image_tag"
[ -n "${requested_app_version:-}" ] && APP_VERSION="$requested_app_version"
: "${IMAGE_REPOSITORY:?Set IMAGE_REPOSITORY}"
: "${NGINX_IMAGE:?Set NGINX_IMAGE}"
: "${IMAGE_TAG:?Set IMAGE_TAG}"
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
if [ -n "$previous" ] && [ "$previous" != "$IMAGE_TAG" ]; then
  printf '%s\n' "$previous" > "${STATE_FILE}.previous"
fi

compose pull
compose up -d --no-build --scale web=2

for attempt in $(seq 1 60); do
  if compose ps --status running --format '{{.Health}}' | grep -q '^healthy$' \
      && [ "$(compose ps --status running --format '{{.Health}}' | grep -c '^healthy$')" -ge 4 ]; then
    break
  fi
  [ "$attempt" -eq 60 ] && { compose ps; exit 1; }
  sleep 2
done

# Миграции применяются один раз на релиз и до smoke-проверки: иначе
# пользовательский сценарий проверяется на устаревшей схеме БД.
compose exec -T --index 1 web python -m flask --app run db upgrade

if ! BASE_URL="${BASE_URL:-http://127.0.0.1:${NGINX_PORT:-8080}}" \
    EXPECTED_VERSION="$APP_VERSION" bash scripts/release_smoke.sh; then
  printf 'Release %s is NOT accepted: smoke check failed.\n' "$IMAGE_TAG" >&2
  printf 'Rollback: DEPLOY_ENV_FILE=%s ROLLBACK_TAG=%s bash scripts/rollback.sh\n' \
    "$ENV_FILE" "$previous" >&2
  exit 1
fi

printf '%s\n' "$IMAGE_TAG" > "${STATE_FILE}.tmp"
mv "${STATE_FILE}.tmp" "$STATE_FILE"
