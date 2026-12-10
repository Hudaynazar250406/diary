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

## 4. Локальный прогон релиза (26.11.2026)

Цикл проверен целиком на локальном registry `localhost:5050` и локальном
pre-production Compose (порт 8081, проект `studenttrack-release`).

| Шаг | Команда | Результат |
|---|---|---|
| Публикация | `docker push localhost:5050/diary:release-2026-12` | образ с digest в registry |
| Развёртывание | `IMAGE_TAG=release-2026-12 bash scripts/deploy.sh` | `pull` без сборки, миграции, все контейнеры healthy |
| Проверка релиза | `/health`, `/version`, регистрация → вход → кабинет | `{"status":"ok","version":"release-2026-12"}` |
| Повторный релиз | `IMAGE_TAG=release-2026-10` | state: текущий `release-2026-10`, предыдущий `release-2026-11` |
| Rollback | `ROLLBACK_TAG=release-2026-11 bash scripts/rollback.sh` | `/version` снова `release-2026-11` |

Отрицательные сценарии:

| Сценарий | Проверка | Результат |
|---|---|---|
| Неверный формат тега | `IMAGE_TAG=1.2.3` | `IMAGE_TAG must be release-* or a commit SHA`, exit 1 |
| Отсутствующая переменная | env без `SECRET_KEY` | `SECRET_KEY: Set SECRET_KEY`, exit 1 |
| Недоступный registry | `localhost:5999` | `failed to resolve reference`, exit 1, state не изменён |
| Приложение живо, сценарий сломан | остановлена БД | `POST /register returned HTTP 500`, release не принят |

Последний сценарий важен методически: `/health` и страница `/register` при
остановленной БД отвечают `200`, поэтому прежняя проверка «есть ли форма»
пропускала нерабочий релиз. Новый smoke-сценарий пишет и читает БД и
обнаруживает отказ.

Дополнительно исправлено: после перезапуска PostgreSQL первый запрос падал с
`500` из-за мёртвого соединения в пуле. В `app/config.py` включён
`pool_pre_ping`, после чего релиз переживает аварию БД без перезапуска
контейнеров (проверено: `docker stop/start db` → smoke проходит сразу).

## 5. Прогон в локальном GitLab

Проверка выполнена на локальном GitLab (`http://localhost:8929`) с DinD-раннером
и registry на `localhost:5050`.

Что настроено в проекте:

- защищённые ветка `main` и шаблон тегов `release-*` — без этого protected-переменные
  (`TEST_DB_PASSWORD`, `CI_REGISTRY_PASSWORD`) не передаются в job, сервис
  `postgres` стартует с пустым паролем и тесты падают;
- переменные `DEPLOY_HOST`, `DEPLOY_USER`, `DEPLOY_PATH`, `DEPLOY_ENV_FILE`,
  `DEPLOY_SSH_PRIVATE_KEY`, `DEPLOY_KNOWN_HOSTS`;
- deploy/verify/rollback закреплены на docker-раннере тегом `lab7-runner`;
- на сервере установлен `release-tool` — pipeline передаёт только тег релиза,
  а пути, env-файл и `BASE_URL` разрешаются на самом сервере.

Схема прогона:

```text
git push --tags release-2026-15
  → config-guard, lint, test, coverage, health, migrations, backup
  → gitleaks, pip-audit, trivy-fs
  → container-check
  → build, trivy-image
  → publish (SHA + release-2026-15)
  → deploy_preproduction (manual) → release-tool deploy
  → verify_preproduction → release-tool verify
  → rollback_preproduction (manual) → release-tool rollback
```

### Результат прогона (pipeline #60, тег release-2026-15)

Все 17 job завершились успешно:

```text
config-guard, lint, test, coverage, health, migrations, backup,
gitleaks, pip-audit, trivy-fs, container-check, build, trivy-image,
publish, deploy_preproduction, verify_preproduction, rollback_preproduction  -> success
```

Ключевые точки:

- `deploy_preproduction` (ручной, после publish): `pull`, 4 healthy,
  миграции, `Release smoke checks passed for release-2026-15`;
- `verify_preproduction` (автоматически после deploy): та же проверка,
  `/version` == `release-2026-15`;
- `rollback_preproduction` (ручной, `ROLLBACK_TAG=release-2026-14`):
  `Release smoke checks passed for release-2026-14`, и после отката
  `GET /version` отдаёт `release-2026-14`.

Это доказывает полный путь «коммит → CI → образ → registry → деплой →
проверка → откат» и сценарий ручного возврата предыдущей версии.

## 6. Проверка и ограничения

Локально проверены: тесты, сборка и публикация образов, развёртывание,
smoke-сценарий, rollback и отрицательные сценарии. Остаются внешние
зависимости, которые проверяются только на защите: GitLab Runner с DinD,
целевой сервер по SSH и переменные `DEPLOY_HOST`/`DEPLOY_USER`/`DEPLOY_SSH_PRIVATE_KEY`.

