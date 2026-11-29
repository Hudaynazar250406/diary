#!/bin/sh
# Проверка цикла резервного копирования и восстановления (make backup-check).
#
# Сценарий обязательной структуры CI, пункт 6:
#   backup -> повреждение тестовых данных -> restore -> проверка восстановления.
#
# Скрипт использует только официальные утилиты PostgreSQL (pg_dump/psql) и POSIX
# shell, поэтому выполняется в контейнере официального образа postgres
# (в том числе alpine-варианта). Подключение задаётся переменными
# PGHOST/PGPORT/PGUSER/PGPASSWORD/PGDATABASE.
set -eu

: "${PGHOST:?Set PGHOST}"
: "${PGUSER:?Set PGUSER}"
: "${PGDATABASE:?Set PGDATABASE}"
: "${PGPASSWORD:?Set PGPASSWORD}"
export PGPASSWORD

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

marker="backup-check-$(date +%s)-$$"

echo "1. Подготовка тестовых данных"
psql --no-password -v ON_ERROR_STOP=1 -q <<SQL
CREATE TABLE IF NOT EXISTS backup_check_marker (
    id serial PRIMARY KEY,
    value text NOT NULL
);
DELETE FROM backup_check_marker;
INSERT INTO backup_check_marker (value) VALUES ('${marker}');
SQL
echo "   маркер: ${marker}"

echo "2. Резервная копия"
# --clean --if-exists делает дамп самодостаточным для восстановления
# поверх существующей схемы.
pg_dump --no-password --format=plain --clean --if-exists --file="$workdir/dump.sql"
echo "   дамп: $(wc -c <"$workdir/dump.sql") байт"

echo "3. Повреждение тестовых данных"
psql --no-password -v ON_ERROR_STOP=1 -q -c "DELETE FROM backup_check_marker;"
corrupted="$(psql --no-password -tA -c 'SELECT count(*) FROM backup_check_marker;')"
if [ "$corrupted" != "0" ]; then
    echo "Повреждение не выполнено: строк осталось ${corrupted}" >&2
    exit 1
fi
echo "   строк после повреждения: ${corrupted}"

echo "4. Восстановление из резервной копии"
psql --no-password -v ON_ERROR_STOP=1 -q -f "$workdir/dump.sql" >/dev/null

restored="$(psql --no-password -tA -c 'SELECT value FROM backup_check_marker;')"
if [ "$restored" != "$marker" ]; then
    echo "Восстановление не подтверждено: получено '${restored}', ожидалось '${marker}'" >&2
    exit 1
fi

echo "Backup/restore cycle verified (marker ${restored})"
