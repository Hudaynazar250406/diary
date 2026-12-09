#!/usr/bin/env bash
# Загрузка CI/CD-переменных проекта в GitLab из файла.
# Адаптировано из HariSekhon/DevOps-Bash-tools (gitlab_project_set_env_vars.sh)
# под проект StudentTrack: без внешних lib, только curl + jq.
#
# Идемпотентно: существующие переменные обновляются, новые создаются.
# Многострочные значения (SSH-ключи, known_hosts) задаются как @путь_к_файлу.
#
# Переменные окружения:
#   GITLAB_URL        — адрес GitLab (по умолчанию http://192.168.56.1:8929)
#   GITLAB_TOKEN      — Personal Access Token (scope: api), обязателен
#   CI_PROJECT        — проект (по умолчанию root/diary), можно числовой ID
#   CI_VARS_FILE      — файл переменных (по умолчанию .ci-vars.env)
#   CI_VARS_MASKED    — auto|1|0 (по умолчанию auto)
#   CI_VARS_PROTECTED — 1|0 (по умолчанию 0: доступны всем веткам)
#
# Использование:
#   GITLAB_TOKEN=glpat-... bash scripts/ci_set_vars.sh [.ci-vars.env]
set -euo pipefail

GITLAB_URL="${GITLAB_URL:-http://192.168.56.1:8929}"
PROJECT="${CI_PROJECT:-root/diary}"
VARS_FILE="${CI_VARS_FILE:-${1:-.ci-vars.env}}"
MASKED="${CI_VARS_MASKED:-auto}"
PROTECTED="${CI_VARS_PROTECTED:-0}"

: "${GITLAB_TOKEN:?Задайте GITLAB_TOKEN (Personal Access Token, scope: api)}"
[ -f "$VARS_FILE" ] || { echo "Файл не найден: $VARS_FILE" >&2; exit 1; }
command -v curl >/dev/null || { echo "Нужен curl" >&2; exit 1; }
command -v jq   >/dev/null || { echo "Нужен jq"   >&2; exit 1; }

# URL-encode имени проекта ("root/diary" -> "root%2Fdiary") через jq.
PROJECT_ENC="$(jq -rn --arg p "$PROJECT" '$p|@uri')"
API="$GITLAB_URL/api/v4/projects/$PROJECT_ENC"

case "$PROTECTED" in 1|true|yes) PROTECTED_BOOL=true ;; *) PROTECTED_BOOL=false ;; esac

# Существующие ключи проекта (для выбора create/update).
existing="$(curl -sS --fail-with-body -H "PRIVATE-TOKEN: $GITLAB_TOKEN" "$API/variables" | jq -r '.[].key')"

# GitLab маскирует только значения >= 8 символов без пробелов и переносов.
maskable() {
    local v="$1"
    local re='^[a-zA-Z0-9_+=:,.@%&*#~/-]+$'
    [ "${#v}" -ge 8 ] && [[ "$v" =~ $re ]]
}

set_var() {
    local key="$1" value="$2" masked_bool=false
    case "$MASKED" in
        1|true|yes) masked_bool=true ;;
        0|false|no) masked_bool=false ;;
        auto) if maskable "$value"; then masked_bool=true; else masked_bool=false; fi ;;
    esac

    if printf '%s\n' "$existing" | grep -Fxq "$key"; then
        echo "  update $key (masked=$masked_bool, protected=$PROTECTED_BOOL)"
        curl -sS --fail-with-body -X PUT \
            "$API/variables/$key?masked=$masked_bool&protected=$PROTECTED_BOOL" \
            -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
            --form-string "value=$value" >/dev/null
    else
        echo "  create $key (masked=$masked_bool, protected=$PROTECTED_BOOL)"
        curl -sS --fail-with-body -X POST \
            "$API/variables?masked=$masked_bool&protected=$PROTECTED_BOOL" \
            -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
            --form-string "key=$key" --form-string "value=$value" >/dev/null
    fi
}

echo "Проект: $PROJECT; файл: $VARS_FILE"
while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    case "$line" in ''|'#'*) continue ;; esac
    key="${line%%=*}"
    [ "$key" = "$line" ] && { echo "  пропуск (нет '='): $line" >&2; continue; }
    value="${line#*=}"
    if [ "${value#@}" != "$value" ]; then
        file="${value#@}"
        [ -f "$file" ] || { echo "  нет файла: $file (для $key)" >&2; exit 1; }
        value="$(cat "$file")"
    fi
    set_var "$key" "$value"
done < "$VARS_FILE"
echo "Готово: переменные загружены в $PROJECT."
