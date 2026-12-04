#!/usr/bin/env bash
# Проверка критических файлов приёмки и инвариантов CI.
#
# Запускается в job config-guard (.gitlab-ci.yml) и локально.
# Проверяет:
#   1. критические файлы существуют;
#   2. приёмочные тесты не удалены, не отключены и порог покрытия не снижен;
#   3. локальный и серверный контуры используют одни и те же цели Makefile;
#   4. CI сохраняет обязательные свойства: DinD с TLS, официальные закреплённые
#      образы, обязательный анализ образа, отсутствие обходов;
#   5. публикация зависит от всех обязательных проверок;
#   6. секреты не попадают в репозиторий.
set -euo pipefail

fail() {
  echo "$1" >&2
  exit 1
}

critical_files=(
  .dockerignore
  .gitleaks.toml
  .gitlab-ci.yml
  .trivyignore
  CODEOWNERS
  Dockerfile
  Makefile
  # Инфраструктурный код (ЛР7): роли, шаблоны и секреты Ansible.
  ansible/ansible.cfg
  ansible/site.yml
  ansible/group_vars/all.yml
  ansible/group_vars/secrets.yml
  ansible/inventory/dev/group_vars/app.yml
  ansible/inventory/preproduction/group_vars/app.yml
  ansible/roles/studenttrack/tasks/main.yml
  ansible/roles/studenttrack/templates/preprod.env.j2
  ansible/roles/studenttrack/templates/env.deploy.j2
  ci/Dockerfile
  # Контур выкатки (ЛР6): раскладка compose и скрипты выпуска.
  deploy/docker-compose.deploy.yml
  # upstream.conf — рантайм-состояние переключателя blue-green, в .gitignore
  # и создаётся deploy.sh при первом запуске. В чистом клоне (CI) его нет:
  # проверяем шаблон, который является частью репозитория.
  deploy/upstream.conf.example
  docker-compose.yml
  pyproject.toml
  scripts/check_critical_files.sh
  scripts/container_check.py
  scripts/deploy.sh
  scripts/migrate_check.py
  scripts/rollback.sh
  setup.cfg
  tests/conftest.py
)
for file in "${critical_files[@]}"; do
  test -f "$file" || fail "Отсутствует критический файл: ${file}"
done

# --- защита приёмочных тестов -------------------------------------------
# Самопроверка инструментов (только ASCII, чтобы не зависеть от локали):
# если grep -E не работает, проверка должна падать явно, а не «молча проходить».
echo "self-check-abc-123" | grep -qE 'self-check-[a-z]+-[0-9]+' ||
  fail "Самопроверка grep -E не прошла: проверки ниже недостоверны"

test_files=$(find tests -maxdepth 1 -name 'test_*.py' -type f)
test_modules=$(printf '%s\n' "${test_files}" | grep -c . || true)
if [ "${test_modules}" -lt 10 ]; then
  fail "Слишком мало модулей тестов: ${test_modules} (ожидается >= 10)"
fi

# xargs + grep -l вместо grep --include: --include не поддерживается
# busybox-вариантом grep, из-за чего проверка ранее не срабатывала в CI.
skip_markers=$(
  printf '%s\n' "${test_files}" |
    xargs grep -lE 'pytest\.mark\.skip|@unittest\.skip|pytest\.mark\.xfail' 2>/dev/null || true
)
if [ -n "${skip_markers}" ]; then
  printf 'Пропуск тестов запрещён, найдено:\n%s\n' "${skip_markers}" >&2
  exit 1
fi

grep -Fq -- '--cov-fail-under=80' Makefile || fail "Порог покрытия 80% не задан в Makefile"

# --- единство локального и серверного контуров ---------------------------
for target in verify test quality format-check sast audit deps-check migrate-check backup-check container-check; do
  grep -Eq "^${target}:" Makefile || fail "В Makefile отсутствует цель ${target}"
done

ci=.gitlab-ci.yml

require() {
  grep -Fq -- "$1" "${ci}" || fail "CI: отсутствует обязательный элемент: $1"
}

forbid() {
  if grep -Eq -- "$1" "${ci}"; then
    fail "CI: запрещённая конструкция: $1"
  fi
}

# DinD с TLS (официальная схема), без отключения TLS.
require 'DOCKER_TLS_CERTDIR: "/certs"'
require 'DOCKER_HOST: "tcp://docker:2376"'
require 'DOCKER_TLS_VERIFY: "1"'
require 'DOCKER_CERT_PATH: "/certs/client"'
forbid 'DOCKER_TLS_CERTDIR: ""'
forbid 'tcp://docker:2375'

# Образы DinD и CLI — официальные и закреплённые digest'ом.
require 'docker:29.10.1-cli@sha256:'
require 'docker:29.10.1-dind@sha256:'
forbid 'local/dind'

# Сокет хоста в CI не монтируется.
forbid 'docker\.sock'
forbid 'DOCKER_HOST: unix://'

# Обязательность проверок: анализатор образа обязан падать при находках,
# ни одна обязательная проверка не может быть неблокирующей.
require '--exit-code 1'
forbid 'allow_failure: true'

# Код возврата проверки нельзя терять. Два запрещённых приёма:
#  - канал tee, который возвращает код tee, а не проверки;
#  - `status=$?` отдельной строкой script: Runner выполняет между строками
#    служебные команды, и код возврата всегда получается нулевым
#    (именно так Secret Detection однажды пропустил найденную утечку).
forbid '\|[[:space:]]*tee[[:space:]]'
forbid '^[[:space:]]*-[[:space:]]*status=\$\?'

# Публикация зависит от всех обязательных проверок (DAG через needs).
for required_job in lint format-check deps-check sast dependency-scan secret-detection \
  unit-tests coverage migrations backup-restore container-check image-scan; do
  grep -Fq -- "- {job: ${required_job}, artifacts: false}" "${ci}" ||
    fail "Публикация не зависит от обязательной проверки: ${required_job}"
done

# Защита критических файлов: блокирующий manual job по изменениям.
require 'critical-files-approval'
require 'allow_failure: false'

# --- секреты -------------------------------------------------------------
if git ls-files --error-unmatch .env >/dev/null 2>&1; then
  fail ".env не должен отслеживаться репозиторием"
fi

if git grep -nE "(SECRET_KEY|PASSWORD|TOKEN|API_KEY)[[:space:]]*=[[:space:]]*['\"][^$'\"][^'\"]{15,}['\"]" \
  -- ':!*.lock' ':!requirements*.txt' ':!scripts/check_critical_files.sh' ':!.env.example' \
  ':!scripts/migrate_check.py' >/dev/null 2>&1; then
  fail "Обнаружен похожий на секрет литерал в репозитории"
fi

echo "Критические файлы и инварианты CI проверены."
