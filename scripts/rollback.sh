#!/usr/bin/env bash
# Возврат предыдущей успешной версии (или явно указанного тега).
#
# По умолчанию берётся .release-state.previous — версия, которая работала
# до текущего релиза. Явный тег можно задать через ROLLBACK_TAG.
set -eu

ENV_FILE="${DEPLOY_ENV_FILE:?Set DEPLOY_ENV_FILE}"
COMPOSE_FILE="${COMPOSE_FILE:-deploy/docker-compose.deploy.yml}"
STATE_FILE="${RELEASE_STATE_FILE:-.release-state}"
PREVIOUS_FILE="${STATE_FILE}.previous"
ROLLBACK_TAG="${ROLLBACK_TAG:-}"

[ -f "$ENV_FILE" ] || { echo "Deployment env file not found: $ENV_FILE" >&2; exit 1; }

# Явно переданный адрес registry важнее значения из env-файла (как в deploy.sh).
registry_overrides="$(export -p | grep -E '^declare -x (IMAGE_REPOSITORY|NGINX_IMAGE)=' || true)"

set -a
. "$ENV_FILE"
set +a

eval "$registry_overrides"

if [ -z "$ROLLBACK_TAG" ]; then
  if [ -f "$PREVIOUS_FILE" ]; then
    ROLLBACK_TAG="$(cat "$PREVIOUS_FILE")"
  elif [ -f "$STATE_FILE" ]; then
    ROLLBACK_TAG="$(cat "$STATE_FILE")"
  else
    echo "No previous release recorded; set ROLLBACK_TAG explicitly" >&2
    exit 1
  fi
fi

case "$ROLLBACK_TAG" in
  release-[0-9]*|[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]*) ;;
  *) echo "ROLLBACK_TAG must be release-* or a commit SHA" >&2; exit 1 ;;
esac

# Версия, с которой откатываемся, становится предыдущей.
previous_state=""
if [ -f "$STATE_FILE" ]; then previous_state="$(cat "$STATE_FILE")"; fi

export IMAGE_TAG="$ROLLBACK_TAG"
export APP_VERSION="${ROLLBACK_VERSION:-$ROLLBACK_TAG}"

compose() { docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" "$@"; }

# Откат использует релизный тег (иммутабельный). Digest-проверка не требуется:
# тег release-* публикуется один раз и не перезаписывается.
# Притягиваются только образы приложения (web/nginx) из локального registry;
# образ БД уже есть локально и не зависит от внешнего Docker Hub.
docker pull "${IMAGE_REPOSITORY}:${ROLLBACK_TAG}"
docker pull "${NGINX_IMAGE}:${ROLLBACK_TAG}"
# Digest откатываемого образа тоже попадает в /version.
export IMAGE_DIGEST="$(docker image inspect "${IMAGE_REPOSITORY}:${ROLLBACK_TAG}" --format '{{index .RepoDigests 0}}')"
export IMAGE_DIGEST="${IMAGE_DIGEST##*@}"
compose up -d --no-build --scale web=2

for attempt in $(seq 1 60); do
  healthy="$(compose ps --status running --format '{{.Health}}' | grep -c '^healthy$' || true)"
  if [ "$healthy" -ge 4 ]; then break; fi
  [ "$attempt" -eq 60 ] && { compose ps; exit 1; }
  sleep 2
done

BASE_URL="${BASE_URL:-http://127.0.0.1:${NGINX_PORT:-8080}}" \
EXPECTED_VERSION="$APP_VERSION" scripts/release_smoke.sh

if [ -n "$previous_state" ] && [ "$previous_state" != "$ROLLBACK_TAG" ]; then
  printf '%s\n' "$previous_state" > "${PREVIOUS_FILE}"
fi
printf '%s\n' "$ROLLBACK_TAG" > "${STATE_FILE}.tmp"
mv "${STATE_FILE}.tmp" "$STATE_FILE"
printf 'Rolled back to %s.\n' "$ROLLBACK_TAG"
