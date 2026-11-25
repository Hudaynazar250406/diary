#!/usr/bin/env bash
# Проверка отказа выпуска: каждый сценарий обязан завершиться ошибкой и не
# изменить принятую версию. Используется на защите ЛР6.
set -u

ENV_FILE="${DEPLOY_ENV_FILE:-deploy/.env.deploy}"
PASS=0
FAIL=0

check_fails() {
  name="$1"; shift
  if "$@" >/tmp/release_check.out 2>&1; then
    printf "FAIL  %s: команда завершилась успешно, ожидалась ошибка\n" "$name"
    FAIL=$((FAIL + 1))
  else
    printf "OK    %s: %s\n" "$name" "$(tail -n 1 /tmp/release_check.out | cut -c1-80)"
    PASS=$((PASS + 1))
  fi
}

[ -f "$ENV_FILE" ] || { echo "Нет файла окружения: $ENV_FILE" >&2; exit 1; }
echo "=== Сценарии отказа (ожидается ошибка) ==="
check_fails "неверный формат тега" env DEPLOY_ENV_FILE="$ENV_FILE" IMAGE_TAG=1.2.3 bash scripts/deploy.sh
check_fails "несуществующий тег" env DEPLOY_ENV_FILE="$ENV_FILE" IMAGE_TAG=release-9999 APP_VERSION=release-9999 bash scripts/deploy.sh
check_fails "недоступный registry" env DEPLOY_ENV_FILE="$ENV_FILE" IMAGE_REPOSITORY=localhost:5999/diary bash scripts/deploy.sh

grep -v "^SECRET_KEY=" "$ENV_FILE" > /tmp/env_no_secret
check_fails "нет SECRET_KEY" env DEPLOY_ENV_FILE=/tmp/env_no_secret bash scripts/deploy.sh
rm -f /tmp/env_no_secret /tmp/release_check.out

echo "--- итог: принято $PASS, провалено $FAIL ---"
[ "$FAIL" -eq 0 ]
