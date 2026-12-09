#!/usr/bin/env bash
# Проверка работающего релиза после развертывания.
# Проверяет служебный адрес, версию и основной пользовательский сценарий
# (регистрация -> вход -> личный кабинет), то есть пишет и читает БД.
set -eu

BASE_URL="${BASE_URL:?Set BASE_URL}"
EXPECTED_VERSION="${EXPECTED_VERSION:?Set EXPECTED_VERSION}"
BASE_URL="${BASE_URL%/}"

CURL="curl --fail --silent --show-error --retry 3 --retry-delay 1 --connect-timeout 5 --max-time 15"

fail() {
  printf "Smoke check failed: %s\n" "$1" >&2
  exit 1
}

json_has() {
  printf "%s" "$1" | grep -Eq "$2"
}

# 1. Служебный адрес.
health="$($CURL "$BASE_URL/health")" || fail "GET /health is not reachable"
json_has "$health" '"status"[[:space:]]*:[[:space:]]*"ok"' || fail "unexpected /health payload: $health"

# 2. Версия работающего релиза.
# `nginx -s reload` асинхронный: старые воркеры доживают несколько сотен
# миллисекунд и могут ещё отдать предыдущий слот. Одиночная проверка из-за
# этого падала на исправном релизе ("running version does not match"), поэтому
# сверяем версию с повторами.
attempt=1
while :; do
  version="$($CURL "$BASE_URL/version")" || fail "GET /version is not reachable"
  if json_has "$version" "\"version\"[[:space:]]*:[[:space:]]*\"$EXPECTED_VERSION\""; then
    break
  fi
  if [ "$attempt" -ge 10 ]; then
    fail "running version does not match expected $EXPECTED_VERSION: $version"
  fi
  attempt=$((attempt + 1))
  sleep 1
done

# 3. Страница регистрации отдается приложением.
$CURL "$BASE_URL/register" | grep -q "<form" || fail "GET /register does not return a form"

# 4. Основной пользовательский сценарий: регистрация -> вход -> кабинет.
suffix="$(date +%s)$RANDOM"
user="smoke$suffix"
password="smoke-pass-$suffix"
jar="$(mktemp)"
trap 'rm -f "$jar"' EXIT

code="$(curl --silent --output /dev/null --write-out "%{http_code}" --max-time 15 \
  --data-urlencode "username=$user" \
  --data-urlencode "email=$user@example.invalid" \
  --data-urlencode "password=$password" \
  --data-urlencode "password_confirm=$password" \
  "$BASE_URL/register")" || fail "POST /register failed"
[ "$code" = "302" ] || fail "POST /register returned HTTP $code (database write does not work)"

code="$(curl --silent --output /dev/null --write-out "%{http_code}" --max-time 15 \
  --cookie-jar "$jar" \
  --data-urlencode "identifier=$user" \
  --data-urlencode "password=$password" \
  "$BASE_URL/login")" || fail "POST /login failed"
[ "$code" = "302" ] || fail "POST /login returned HTTP $code (authentication does not work)"

code="$(curl --silent --output /dev/null --write-out "%{http_code}" --max-time 15 \
  --cookie "$jar" "$BASE_URL/dashboard")" || fail "GET /dashboard failed"
[ "$code" = "200" ] || fail "GET /dashboard returned HTTP $code (user session does not work)"

printf "Release smoke checks passed for %s (health, version, register, login, dashboard)\n" "$EXPECTED_VERSION"
