"""Проверка миграций на чистой и на заполненной БД (make migrate-check).

Проверяются два сценария обязательной структуры CI:
4. миграции на чистой БД — схема собирается с нуля до head;
5. миграции на БД, уже содержащей данные — данные переживают применение
   последующих ревизий.

Скрипт работает с отдельной БД (значение из MIGRATE_CHECK_DATABASE_URL или
TEST_DATABASE_URL) и на старте пересоздаёт в ней схему public, поэтому рабочие
данные не затрагиваются.
"""

import os
import re
import secrets
import sys
from pathlib import Path

from flask_migrate import upgrade
from sqlalchemy import text

# Скрипт запускается как scripts/migrate_check.py, поэтому корень проекта
# добавляется в sys.path до импорта пакета app.
ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from app import create_app  # noqa: E402
from app.config import Config  # noqa: E402
from app.extensions import db  # noqa: E402

MIGRATIONS_DIR = ROOT / "migrations" / "versions"

DATABASE_URL = os.getenv("MIGRATE_CHECK_DATABASE_URL") or os.getenv("TEST_DATABASE_URL")

# Таблицы, которые обязана создать baseline-ревизия.
EXPECTED_TABLES = (
    "disciplines",
    "groups",
    "schedules",
    "students",
    "study_plans",
    "grades",
    "users",
)

failures = []


def check(name, ok, detail=""):
    mark = "OK" if ok else "FAIL"
    suffix = f" ({detail})" if detail else ""
    print(f"  [{mark}] {name}{suffix}")
    if not ok:
        failures.append(f"{name}{suffix}")


def migration_chain():
    """Вернуть (упорядоченный список ревизий, head) по файлам миграций."""
    entries = {}
    for path in MIGRATIONS_DIR.glob("*.py"):
        content = path.read_text(encoding="utf-8")
        rev = re.search(r"^revision\s*=\s*[\"']([^\"']+)", content, re.MULTILINE)
        down = re.search(r"^down_revision\s*=\s*(?:[\"']([^\"']+)[\"']|None)", content, re.MULTILINE)
        if rev:
            entries[rev.group(1)] = down.group(1) if down and down.group(1) else None

    if not entries:
        raise RuntimeError("не найдено ни одного файла миграций")

    children = {down: rev for rev, down in entries.items()}
    ordered = []
    current = None
    while current in children or not ordered:
        nxt = children.get(current)
        if nxt is None:
            break
        ordered.append(nxt)
        current = nxt

    if len(ordered) != len(entries):
        raise RuntimeError(
            f"цепочка миграций не линейна или повреждена: ревизий {len(entries)}, в цепочке {len(ordered)}"
        )

    return ordered, ordered[-1]


def reset_schema():
    db.session.execute(text("DROP SCHEMA IF EXISTS public CASCADE"))
    db.session.execute(text("CREATE SCHEMA public"))
    db.session.commit()
    # Соединение освобождается: иначе открытая транзакция сессии держит
    # разделяемые блокировки и DDL миграций ждёт её завершения.
    db.session.remove()


def current_revision():
    row = db.session.execute(text("SELECT version_num FROM alembic_version")).first()
    return row[0] if row else None


def table_names():
    rows = db.session.execute(
        text(
            "SELECT table_name FROM information_schema.tables "
            "WHERE table_schema = 'public' AND table_type = 'BASE TABLE'"
        )
    )
    return {row[0] for row in rows}


def check_clean_database(application, head):
    """Сценарий 4: миграции на чистой БД."""
    print("1. Миграции на чистой БД")
    with application.app_context():
        reset_schema()

        check("до миграций таблиц нет", not table_names())

        db.session.remove()
        upgrade()

        tables = table_names()
        missing = [name for name in EXPECTED_TABLES if name not in tables]
        check("все таблицы созданы", not missing, ", ".join(missing))

        revision = current_revision()
        check("БД находится на head", revision == head, "" if revision == head else f"{revision} != {head}")


def check_populated_database(application, chain, head):
    """Сценарий 5: миграции на БД, уже содержащей данные."""
    print("2. Миграции на БД с данными")
    first_revision = chain[0]
    marker_name = "MIGRATE-CHECK-GROUP"

    with application.app_context():
        reset_schema()

        # Поднимаем схему только до первой ревизии и заполняем её данными.
        upgrade(revision=first_revision)
        check("схема собрана до первой ревизии", current_revision() == first_revision)

        db.session.execute(
            text("INSERT INTO groups (group_name, year) VALUES (:name, :year)"),
            {"name": marker_name, "year": 2026},
        )
        db.session.commit()

        before = db.session.execute(
            text("SELECT count(*) FROM groups WHERE group_name = :name"), {"name": marker_name}
        ).scalar_one()
        check("данные вставлены до применения следующих ревизий", before == 1, str(before))

        # Применяем оставшиеся ревизии поверх данных.
        db.session.remove()
        upgrade()

        after = db.session.execute(
            text("SELECT count(*) FROM groups WHERE group_name = :name"), {"name": marker_name}
        ).scalar_one()
        check("данные сохранились после миграций", after == 1, str(after))

        columns = {
            row[0]
            for row in db.session.execute(
                text(
                    "SELECT column_name FROM information_schema.columns "
                    "WHERE table_schema = 'public' AND table_name = 'groups'"
                )
            )
        }
        check("колонка curator добавлена последней ревизией", "curator" in columns)

        enrolled = {
            row[0]
            for row in db.session.execute(
                text(
                    "SELECT column_name FROM information_schema.columns "
                    "WHERE table_schema = 'public' AND table_name = 'students'"
                )
            )
        }
        check("колонка enrolled_at добавлена ревизией", "enrolled_at" in enrolled)

        head_now = current_revision()
        check("БД находится на head", head_now == head, "" if head_now == head else str(head_now))

        # Приложение должно работать на получившейся схеме.
        curator = db.session.execute(
            text("SELECT curator FROM groups WHERE group_name = :name"), {"name": marker_name}
        ).scalar_one()
        check("новая колонка доступна и пуста для старых строк", curator is None, str(curator))

        db.session.execute(text("DELETE FROM groups WHERE group_name = :name"), {"name": marker_name})
        db.session.commit()


def main():
    if not DATABASE_URL:
        print(
            "MIGRATE_CHECK_DATABASE_URL или TEST_DATABASE_URL не задан: укажите строку подключения к отдельной базе",
            file=sys.stderr,
        )
        return 1

    class CheckConfig(Config):
        TESTING = True
        # Для миграций ключ подписи не используется; генерируется на запуск,
        # чтобы в коде не было статической строки-секрета.
        SECRET_KEY = secrets.token_hex(32)
        SQLALCHEMY_DATABASE_URI = DATABASE_URL

    chain, head = migration_chain()
    print(f"Цепочка миграций: {' -> '.join(chain)}")
    print(f"head: {head}")

    application = create_app(CheckConfig)
    try:
        check_clean_database(application, head)
        check_populated_database(application, chain, head)
    finally:
        with application.app_context():
            db.session.remove()
            db.engine.dispose()

    print()
    if failures:
        print("ПРОВЕРКА МИГРАЦИЙ НЕ ПРОЙДЕНА:", file=sys.stderr)
        for failure in failures:
            print(f"  - {failure}", file=sys.stderr)
        return 1

    print("Миграции проверены на чистой и на заполненной БД.")
    return 0


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main())
