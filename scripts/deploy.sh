#!/usr/bin/env bash
# Развёртывание релиза БЕЗ ПРОСТОЯ (blue-green).
#
# Требования ЛР6:
#   - образ ТОЛЬКО притягивается из registry (по digest), на сервере не собирается;
#   - настройки окружения — в отдельном env-файле (не в образе, не в репозитории);
#   - проверка работающего релиза выполняется ДО признания выпуска успешным;
#   - при провале проверки выполняется возврат к предыдущей успешной версии.
#
# Blue-green: два слота (web-blue/web-green). Релиз идёт в НЕАКТИВНЫЙ слот,
# затем nginx мгновенно переключает трафик. nginx — стабильная точка входа,
# НЕ пересоздаётся (иначе теряется смысл zero-downtime). Старый слот остаётся
# жив — это цель мгновенного отката; упавший слот останавливается.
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

# upstream.conf — состояние (gitignored), создаём при первом запуске.
[ -f "$UPSTREAM_FILE" ] || printf 'set $upstream "web-blue";\n' > "$UPSTREAM_FILE"

# Активный слот и целевой (на первом релизе активного ещё нет → blue).
if [ -f "$COLOR_FILE" ]; then
  active="$(cat "$COLOR_FILE")"
  case "$active" in
    blue) target=green ;;
    green) target=blue ;;
    *) active=blue; target=green ;;
  esac
else
  active=""
  target=blue
fi

previous=""
[ -f "$STATE_FILE" ] && previous="$(cat "$STATE_FILE")"

# Притягиваем ровно те digest'ы, что прошли CI, и помечаем локальным тегом.
docker pull "${IMAGE_REPOSITORY}@${IMAGE_DIGEST}"
docker tag "${IMAGE_REPOSITORY}@${IMAGE_DIGEST}" "${IMAGE_REPOSITORY}:${IMAGE_TAG}"
docker pull "${NGINX_IMAGE}@${NGINX_DIGEST}"
docker tag "${NGINX_IMAGE}@${NGINX_DIGEST}" "${NGINX_IMAGE}:${IMAGE_TAG}"

export IMAGE_REPOSITORY IMAGE_TAG APP_VERSION IMAGE_DIGEST NGINX_IMAGE NGINX_DIGEST
export NGINX_PORT="${NGINX_PORT:-8080}"

# db — обновляем; nginx — НЕ пересоздаём (точка входа должна работать всегда).
compose up -d --no-build db

# Ждём healthy у db. Без этого `compose run --no-deps` стартует раньше, чем
# контейнер db получил адрес в сети, и Docker embedded DNS ещё не отдаёт имя
# "db" — psycopg падает с "failed to resolve host 'db'" (наблюдалось в #35).
for attempt in $(seq 1 60); do
  db_health="$(compose ps --status running --format '{{.Health}}' db 2>/dev/null | head -1)"
  [ "$db_health" = "healthy" ] && break
  [ "$attempt" -eq 60 ] && { echo "db не стал healthy за 120с" >&2; compose ps db; exit 1; }
  sleep 2
done

compose up -d --no-recreate --no-build nginx

# Миграции — one-shot ДО старта приложения (expand/contract).
# Повторяем при сбое: DNS внутри Docker может отвалиться на секунду под
# нагрузкой (pull образов, старт контейнеров), и разовый провал не должен
# ронять весь релиз.
migrate_ok=0
for attempt in $(seq 1 5); do
  if compose run --rm --no-deps "web-${target}" python -m flask --app run db upgrade; then
    migrate_ok=1
    break
  fi
  echo "Миграция не прошла (попытка ${attempt}/5), повтор через 5с" >&2
  sleep 5
done
[ "$migrate_ok" -eq 1 ] || { echo "Миграции не применились" >&2; exit 1; }

# Накатываем релиз в НЕАКТИВНЫЙ слот (уже на новой схеме).
compose up -d --no-build "web-${target}"

# Ждём healthy именно нового слота.
for attempt in $(seq 1 60); do
  healthy="$(compose ps --status running --format '{{.Health}}' "web-${target}" | grep -c '^healthy$' || true)"
  [ "$healthy" -ge 1 ] && break
  [ "$attempt" -eq 60 ] && { compose ps; echo "Slot web-${target} is not healthy" >&2; exit 1; }
  sleep 2
done

# Переключаем nginx на новый слот (с проверкой конфига — reload без простоя).
printf 'set $upstream "web-%s";\n' "$target" > "$UPSTREAM_FILE"
compose exec -T nginx nginx -t
compose exec -T nginx nginx -s reload

# Проверка релиза через nginx (уже на новом слоте).
if ! BASE_URL="${BASE_URL:-http://127.0.0.1:${NGINX_PORT:-8080}}" \
    EXPECTED_VERSION="$APP_VERSION" bash scripts/release_smoke.sh; then
  printf 'Release %s is NOT accepted: smoke check failed.\n' "$IMAGE_TAG" >&2
  # Гасим упавший слот и возвращаем трафик на предыдущий (если он был).
  compose stop "web-${target}" >/dev/null 2>&1 || true
  if [ -n "$active" ]; then
    printf 'set $upstream "web-%s";\n' "$active" > "$UPSTREAM_FILE"
    compose exec -T nginx nginx -t >/dev/null 2>&1 && compose exec -T nginx nginx -s reload >/dev/null 2>&1 || true
  fi
  exit 1
fi

# Успех: старый слот остаётся жив (мгновенный откат), состояние обновляется.
[ -n "$previous" ] && [ "$previous" != "$IMAGE_TAG" ] && printf '%s\n' "$previous" > "${STATE_FILE}.previous"
printf '%s\n' "$IMAGE_TAG" > ".color-${target}-tag"
printf '%s\n' "$target" > "$COLOR_FILE"
printf '%s\n' "$IMAGE_TAG" > "${STATE_FILE}.tmp"
mv "${STATE_FILE}.tmp" "$STATE_FILE"
printf 'Release %s accepted on web-%s (zero-downtime).\n' "$IMAGE_TAG" "$target"
