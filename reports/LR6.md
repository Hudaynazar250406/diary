# Лабораторная работа №6 — Continuous Delivery и проверка работающего релиза

## 1. Что было проделано

Ветка реализации: `feature/lab6-cd`.

Реализованы:

- pre-production Compose-конфигурация без `build` — сервер получает готовые образы через `docker compose pull`;
- отдельный шаблон окружения `deploy/.env.deploy.example`;
- публикация web- и Nginx-образов с immutable tag;
- endpoint `GET /version`, возвращающий `APP_VERSION` из окружения;
- ручной deploy после публикации для `main` и тегов `release-*`;
- отдельная SSH-учётная запись pipeline через переменные GitLab;
- `resource_group` для блокировки конфликтующих deploy;
- проверки `/health`, `/version` и `/register` после deploy;
- ручной rollback конкретного тега;
- атомарное сохранение state: неуспешный smoke-check не делает неудачный релиз текущим.

Основные файлы:

- `.gitlab-ci.yml`
- `deploy/docker-compose.deploy.yml`
- `scripts/deploy.sh`
- `scripts/release_smoke.sh`
- `scripts/rollback.sh`
- `app/routes/version.py`
- `tests/test_version.py`

## 2. Как запускать

### Локальная проверка endpoint

```bash
set APP_VERSION=release-demo
python -m pytest -q tests/test_version.py
```

### Подготовка сервера

1. Скопировать `deploy/.env.deploy.example` в закрытый `deploy/.env.deploy`.
2. Заполнить registry, PostgreSQL, `SECRET_KEY`, `IMAGE_TAG`, `APP_VERSION`.
3. Установить Docker Compose и выполнить вход в registry.

```bash
DEPLOY_ENV_FILE=deploy/.env.deploy \
IMAGE_TAG=release-2026-01 \
APP_VERSION=release-2026-01 \
bash scripts/deploy.sh
```

Скрипт делает только `pull`, запускает Compose с `--no-build`, ждёт healthcheck и выполняет smoke-проверку.

### Rollback

```bash
DEPLOY_ENV_FILE=deploy/.env.deploy \
ROLLBACK_TAG=release-2025-12 \
bash scripts/rollback.sh
```

State обновляется только после успешной проверки `/health`, `/version` и `/register`.

## 3. Что показать на защите

1. Показать job `publish`, `deploy_preproduction`, `verify_preproduction`, `rollback_preproduction`.
2. Объяснить, почему сервер не собирает образ: в `deploy/docker-compose.deploy.yml` отсутствует `build`, используется `pull`.
3. Показать `/version` и совпадение версии с immutable tag.
4. Запустить deploy с неверным `IMAGE_TAG` — он должен завершиться до запуска.
5. Удалить обязательную CI-переменную — job должен завершиться с понятной ошибкой.
6. Остановить сервис или задать неверный `EXPECTED_VERSION` — verify должен упасть.
7. Выполнить rollback предыдущего тега и снова показать `/version`.
8. Объяснить `resource_group` и защищённые/masked variables.

## 4. Проверка и ограничения

Локально проверены тесты приложения и shell diff. Полный deploy нельзя считать доказанным без целевого Linux-сервера, registry, SSH-пользователя и GitLab Runner; эти внешние зависимости нужно показать на защите фактическим запуском.
