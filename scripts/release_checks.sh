#!/usr/bin/env bash
# Сценарии неудачного выпуска (защита ЛР6, пункты 9 и 13).
#
# Каждый сценарий обязан:
#   - завершиться ошибкой;
#   - упасть по ОЖИДАЕМОЙ причине (проверяется текст ошибки);
#   - не изменить принятую версию (.release-state).
#
# Запуск на целевом сервере из каталога развёртывания:
#   DEPLOY_ENV_FILE=/etc/studenttrack/preprod.env bash scripts/release_checks.sh
#     — отказы до запуска контейнеров (работающий релиз не затрагивается);
#   DEPLOY_ENV_FILE=... CANDIDATE_TAG=release-N bash scripts/release_checks.sh --live
#     — плюс отказы после запуска: неуспешный healthcheck и неработающий
#       основной сценарий. Кандидат разворачивается, отклоняется, и сервер
#       автоматически возвращается к принятой версии.
set -u

ENV_FILE="${DEPLOY_ENV_FILE:-deploy/.env.deploy}"
STATE_FILE="${RELEASE_STATE_FILE:-.release-state}"
PROJECT="${COMPOSE_PROJECT:-studenttrack-release}"
LIVE=0
[ "${1:-}" = "--live" ] && LIVE=1

[ -f "$ENV_FILE" ] || { echo "Нет файла окружения: $ENV_FILE" >&2; exit 1; }

env_value() { sed -n "s/^$1=//p" "$ENV_FILE" | tail -n 1; }
state() { cat "$STATE_FILE" 2>/dev/null || true; }

REGISTRY_REPO="$(env_value IMAGE_REPOSITORY)"
NGINX_REPO="$(env_value NGINX_IMAGE)"
BASE_URL="${BASE_URL:-http://127.0.0.1:$(env_value NGINX_PORT | grep . || echo 8080)}"
ZERO_DIGEST="sha256:$(printf '0%.0s' $(seq 1 64))"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PASS=0
FAIL=0

# check <название> <regex ожидаемой ошибки> <команда...>
check() {
  name="$1"; expected="$2"; shift 2
  before="$(state)"
  "$@" >"$WORK/out" 2>&1
  rc=$?
  after="$(state)"
  reason="$(grep -Ei "$expected" "$WORK/out" | tail -n 1 | cut -c1-110)"
  if [ "$rc" -eq 0 ]; then
    printf 'FAIL  %s: команда завершилась успешно\n' "$name"; FAIL=$((FAIL + 1))
  elif [ -z "$reason" ]; then
    printf 'FAIL  %s: упала не по той причине: %s\n' "$name" "$(tail -n 1 "$WORK/out" | cut -c1-110)"; FAIL=$((FAIL + 1))
  elif [ "$before" != "$after" ]; then
    printf 'FAIL  %s: принятая версия изменилась (%s -> %s)\n' "$name" "$before" "$after"; FAIL=$((FAIL + 1))
  else
    printf 'OK    %s: %s\n' "$name" "$reason"; PASS=$((PASS + 1))
  fi
}

deploy() { env DEPLOY_ENV_FILE="$ENV_FILE" "$@" bash scripts/deploy.sh; }

echo "=== Отказы до запуска контейнеров (принятая версия: $(state)) ==="

check "неверный формат тега" "must be release-\* or a commit SHA" \
  deploy IMAGE_TAG=1.2.3 APP_VERSION=1.2.3 IMAGE_DIGEST="$ZERO_DIGEST" NGINX_DIGEST="$ZERO_DIGEST"

check "тега нет в registry" "not found|manifest unknown" \
  env DEPLOY_ENV_FILE="$ENV_FILE" ROLLBACK_TAG=release-9999 bash scripts/rollback.sh

check "digest нет в registry" "not found|manifest unknown" \
  deploy IMAGE_TAG=release-9999 APP_VERSION=release-9999 IMAGE_DIGEST="$ZERO_DIGEST" NGINX_DIGEST="$ZERO_DIGEST"

grep -v '^SECRET_KEY=' "$ENV_FILE" >"$WORK/env-no-secret"
check "нет переменной SECRET_KEY" "SECRET_KEY: Set SECRET_KEY" \
  env DEPLOY_ENV_FILE="$WORK/env-no-secret" IMAGE_TAG=release-9999 APP_VERSION=release-9999 \
  IMAGE_DIGEST="$ZERO_DIGEST" NGINX_DIGEST="$ZERO_DIGEST" bash scripts/deploy.sh

check "нет переменной IMAGE_DIGEST" "IMAGE_DIGEST: Set IMAGE_DIGEST" \
  deploy IMAGE_TAG=release-9999 APP_VERSION=release-9999 NGINX_DIGEST="$ZERO_DIGEST"

check "недоступный registry" "connection refused|no such host|i/o timeout|dial tcp" \
  deploy IMAGE_REPOSITORY=127.0.0.1:5999/diary IMAGE_TAG=release-9999 APP_VERSION=release-9999 \
  IMAGE_DIGEST="$ZERO_DIGEST" NGINX_DIGEST="$ZERO_DIGEST"

if [ "$LIVE" -eq 1 ]; then
  accepted="$(state)"
  candidate="${CANDIDATE_TAG:?Set CANDIDATE_TAG (релиз из registry, отличный от принятого)}"
  [ -n "$accepted" ] || { echo "Нет принятой версии: сначала разверните релиз" >&2; exit 1; }
  [ "$candidate" != "$accepted" ] || { echo "CANDIDATE_TAG совпадает с принятой версией $accepted" >&2; exit 1; }

  # Digest кандидата берётся из registry так же, как его передаёт publish.
  repo_digest() {
    docker pull --quiet "$1:$candidate" >/dev/null || return 1
    docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$1:$candidate" \
      | sed -n "s|^$1@||p" | head -n 1
  }
  web_digest="$(repo_digest "$REGISTRY_REPO")" && nginx_digest="$(repo_digest "$NGINX_REPO")" \
    || { echo "Кандидата $candidate нет в registry" >&2; exit 1; }

  container() {
    docker ps -q --filter "label=com.docker.compose.project=$PROJECT" \
      --filter "label=com.docker.compose.service=$1" \
      --filter "label=com.docker.compose.container-number=${2:-1}"
  }
  db_sql() { docker exec -i "$(container db)" sh -c 'psql -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"'; }

  # Кандидат отклонён, сервер вернулся к принятой версии.
  live_check() {
    name="$1"; expected="$2"
    check "$name" "$expected" deploy IMAGE_TAG="$candidate" APP_VERSION="$candidate" \
      IMAGE_DIGEST="$web_digest" NGINX_DIGEST="$nginx_digest"
    running="$(curl -s --max-time 5 "$BASE_URL/version" | grep -o '"version": *"[^"]*"' | grep -o '"[^"]*"$' | tr -d '"')"
    if grep -q "Rolled back to $accepted" "$WORK/out" && [ "$running" = "$accepted" ]; then
      printf 'OK    %s: автоматический откат, работает %s\n' "$name" "$running"; PASS=$((PASS + 1))
    else
      printf 'FAIL  %s: после отказа работает "%s", ожидался %s\n' "$name" "$running" "$accepted"; FAIL=$((FAIL + 1))
      grep -vE 'Pull|Download|Extract|Verif|Waiting|fs layer|^[a-f0-9]{12}' "$WORK/out" | tail -n 12 | sed 's/^/      | /'
      # Сценарий не сработал: возвращаем принятую версию, чтобы следующий
      # сценарий начинался с того же состояния.
      env DEPLOY_ENV_FILE="$ENV_FILE" ROLLBACK_TAG="$accepted" bash scripts/rollback.sh >/dev/null 2>&1 \
        && printf '      восстановлена принятая версия %s\n' "$accepted"
    fi
  }

  echo "=== Отказы после запуска (кандидат $candidate, принятая версия $accepted) ==="

  # 1. Неуспешный healthcheck: как только web-2 кандидата запущен, его воркеры
  #    gunicorn замораживаются — /health внутри контейнера перестаёт отвечать.
  #    Повтор, пока не заморожены оба воркера (сразу после старта их ещё нет).
  freeze_workers='n=0
    for p in /proc/[0-9]*; do
      pid=${p#/proc/}
      { [ "$pid" = 1 ] || [ "$pid" = "$$" ]; } && continue
      grep -qa gunicorn "$p/cmdline" 2>/dev/null && kill -STOP "$pid" 2>/dev/null && n=$((n + 1))
    done
    [ "$n" -ge 2 ]'
  # Лог очищается до запуска наблюдателя: он не должен увидеть строки
  # предыдущего сценария.
  : >"$WORK/out"
  (
    for _ in $(seq 1 600); do
      if grep -Eq 'web-2 +Started' "$WORK/out" 2>/dev/null; then
        docker exec "$(container web 2)" sh -c "$freeze_workers" 2>/dev/null && break
      fi
      sleep 0.3
    done
  ) &
  watcher=$!
  live_check "неуспешный healthcheck" "NOT accepted: containers"
  kill "$watcher" 2>/dev/null; wait "$watcher" 2>/dev/null

  # 2. Приложение запускается (healthcheck и /health в порядке), но основной
  #    сценарий не работает: запись пользователей в БД запрещена триггером.
  #    Триггер снимается, как только начинается откат к принятой версии.
  db_sql <<'SQL'
SET client_min_messages = warning;
CREATE OR REPLACE FUNCTION release_check_block_insert() RETURNS trigger
LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'release check: users insert blocked'; END $$;
DROP TRIGGER IF EXISTS release_check_block ON users;
CREATE TRIGGER release_check_block BEFORE INSERT ON users
FOR EACH ROW EXECUTE FUNCTION release_check_block_insert();
SQL
  drop_trigger() { printf '%s\n' 'SET client_min_messages = warning;' \
    'DROP TRIGGER IF EXISTS release_check_block ON users;' \
    'DROP FUNCTION IF EXISTS release_check_block_insert();' | db_sql; }
  trap 'drop_trigger >/dev/null 2>&1; rm -rf "$WORK"' EXIT
  : >"$WORK/out"
  (
    for _ in $(seq 1 1200); do
      grep -q 'Rolling back' "$WORK/out" 2>/dev/null && { drop_trigger; break; }
      sleep 0.2
    done
  ) &
  watcher=$!
  live_check "основной сценарий не работает" "POST /register returned HTTP 500"
  kill "$watcher" 2>/dev/null; wait "$watcher" 2>/dev/null
  drop_trigger >/dev/null 2>&1
fi

echo "--- итог: прошло $PASS, провалено $FAIL; принятая версия: $(state) ---"
[ "$FAIL" -eq 0 ]
