import os
import secrets

import pytest
from flask_migrate import upgrade
from sqlalchemy import text

from app import create_app
from app.config import Config
from app.extensions import db
from app.models.user import User

# Тестовая БД — PostgreSQL, отдельная от рабочей базы приложения.
# Строка подключения приходит извне (CI: service postgres; локально: make dev-db),
# чтобы не было скрытого перехода на другую СУБД, чем поставляется в образе.
TEST_DATABASE_URL = os.getenv("TEST_DATABASE_URL")

if not TEST_DATABASE_URL:
    # Без тестовой БД не подставляем другую СУБД «по умолчанию»: проверять
    # пришлось бы не то, что поставляется. Завершаемся с одним явным сообщением.
    pytest.exit(
        "TEST_DATABASE_URL не задан. Тесты выполняются только на PostgreSQL: "
        "укажите строку подключения к отдельной тестовой базе, например "
        "postgresql+psycopg://user:password@127.0.0.1:5432/studenttrack_test",
        returncode=1,
    )


class TestConfig(Config):
    TESTING = True
    # Ключ подписи сессии генерируется на запуск: в коде нет статического
    # литерала-секрета, а тесты не зависят от конкретного значения.
    SECRET_KEY = secrets.token_hex(32)
    SQLALCHEMY_DATABASE_URI = TEST_DATABASE_URL

    # Тестовая БД живёт в CI-сервисе, а не рядом с приложением. На медленных
    # раннерах (эмуляция CPU, общая нагрузка) пять секунд из базового конфига
    # не хватает: psycopg отдаёт ConnectionTimeout, и тест падает не из-за
    # логики, а из-за ожидания сокета. Даём запас и переподключение.
    SQLALCHEMY_ENGINE_OPTIONS = {
        "pool_pre_ping": True,
        "pool_recycle": 1800,
        "connect_args": {"connect_timeout": 60},
    }


def _truncate_all_tables():
    """Очистить данные между тестами, сохранив схему, созданную миграциями."""
    names = ", ".join(f'"{table.name}"' for table in reversed(db.metadata.sorted_tables))
    db.session.rollback()
    db.session.execute(text(f"TRUNCATE {names} RESTART IDENTITY CASCADE"))
    db.session.commit()
    db.session.remove()


@pytest.fixture(scope="session")
def _migrated_database():
    """Один раз за сессию: чистая тестовая БД со схемой из миграций Alembic.

    Тесты проверяют именно ту схему, которую получит поставляемое приложение,
    поэтому расхождение «в тестах одна схема, в релизе другая» невозможно.
    """
    application = create_app(TestConfig)

    with application.app_context():
        db.session.execute(text("DROP SCHEMA IF EXISTS public CASCADE; CREATE SCHEMA public"))
        db.session.commit()
        upgrade()
        db.session.remove()
        db.engine.dispose()

    return TEST_DATABASE_URL


@pytest.fixture
def app(_migrated_database):
    """Новое приложение на каждый тест с чистыми данными.

    Приложение создаётся заново, поэтому изменения app.config внутри одного
    теста не влияют на следующий. Данные очищаются усечением таблиц, схема
    (из миграций) сохраняется.
    """
    application = create_app(TestConfig)

    with application.app_context():
        yield application
        _truncate_all_tables()
        db.session.remove()
        db.engine.dispose()


@pytest.fixture
def anonymous_client(app):
    """Неавторизованный тестовый клиент."""
    return app.test_client()


@pytest.fixture
def make_user_client(app):
    """Создаёт авторизованный клиент с указанной ролью."""

    counter = {"value": 0}

    def create_client(
        role,
        student_id=None,
        username=None,
        email=None,
    ):
        counter["value"] += 1
        number = counter["value"]

        if username is None:
            username = f"{role}_{number}"

        if email is None:
            email = f"{role}_{number}@example.com"

        with app.app_context():
            user = User(
                username=username,
                email=email,
                role=role,
                student_id=student_id,
            )

            user.set_password("password123")

            db.session.add(user)
            db.session.commit()

            user_id = user.id

        test_client = app.test_client()

        with test_client.session_transaction() as session:
            session["user_id"] = user_id

        return test_client

    return create_client


@pytest.fixture
def client(make_user_client):
    """Авторизованный администратор для обычных CRUD-тестов."""

    return make_user_client(
        User.ROLE_ADMIN,
        username="test_admin",
        email="test_admin@example.com",
    )


@pytest.fixture
def teacher_client(make_user_client):
    """Авторизованный преподаватель."""

    return make_user_client(
        User.ROLE_TEACHER,
    )


@pytest.fixture
def student_client(make_user_client):
    """Авторизованный студент без привязки к записи Student."""

    return make_user_client(
        User.ROLE_STUDENT,
    )
