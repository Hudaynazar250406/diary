#!/usr/bin/env bash
# Валидация .gitlab-ci.yml через GitLab API /ci/lint.
# Адаптировано из HariSekhon/DevOps-Bash-tools (gitlab_validate_ci_yaml.sh)
# под проект StudentTrack: без внешних lib, только curl + jq.
#
# Переменные окружения:
#   GITLAB_URL   — адрес GitLab (по умолчанию http://192.168.56.1:8929)
#   GITLAB_TOKEN — Personal Access Token (scope: api), обязателен
#
# Использование:
#   GITLAB_TOKEN=glpat-... bash scripts/ci_validate.sh [.gitlab-ci.yml]
set -euo pipefail

GITLAB_URL="${GITLAB_URL:-http://192.168.56.1:8929}"
CI_FILE="${1:-.gitlab-ci.yml}"

: "${GITLAB_TOKEN:?Задайте GITLAB_TOKEN (Personal Access Token, scope: api)}"

[ -f "$CI_FILE" ] || { echo "Файл не найден: $CI_FILE" >&2; exit 1; }
command -v curl >/dev/null || { echo "Нужен curl" >&2; exit 1; }
command -v jq   >/dev/null || { echo "Нужен jq"   >&2; exit 1; }

# jq -Rs читает файл как строку и заворачивает в {"content": "..."} — без python.
payload="$(jq -Rs '{content: .}' "$CI_FILE")"

if ! resp="$(curl -sS --fail-with-body -X POST "$GITLAB_URL/api/v4/ci/lint" \
        -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
        -H "Content-Type: application/json" \
        --data "$payload")"; then
    echo "Ошибка запроса к $GITLAB_URL/api/v4/ci/lint" >&2
    printf '%s\n' "$resp" >&2
    exit 1
fi

# GitLab 16+ возвращает .valid (bool); старые — .status == "valid".
ok="$(printf '%s' "$resp" | jq -r 'if has("valid") then .valid else (.status == "valid") end')"
if [ "$ok" = "true" ]; then
    echo "OK: $CI_FILE валиден"
    exit 0
fi

echo "FAIL: $CI_FILE невалиден" >&2
printf '%s' "$resp" | jq -r '.errors[]?'   >&2 || true
printf '%s' "$resp" | jq -r '.warnings[]?' >&2 || true
exit 1
