# StudentTrack

StudentTrack — веб-приложение на Flask для учёта успеваемости, расписания и управления пользователями учебного заведения.

Система хранит информацию о студентах, учебных группах, дисциплинах, учебных планах, оценках, расписании занятий, а также реализует регистрацию, авторизацию и разграничение прав доступа по ролям через веб-интерфейс и HTTP API.

## Возможности

- работа с учебными группами, студентами, дисциплинами и учебными планами (CRUD);
- управление оценками с проверкой принадлежности дисциплины учебному плану группы и диапазона оценки (1–5);
- управление расписанием занятий с проверкой пересечений по времени, дню недели и учебному плану группы;
- регистрация и авторизация пользователей (по username или email), безопасное хеширование паролей;
- ролевая модель доступа: `student`, `teacher`, `admin`;
- личный кабинет студента: свои дисциплины, расписание, оценки;
- административная панель управления пользователями и назначением ролей;
- веб-интерфейс (dashboard) на Flask/Jinja2 с динамическим обновлением данных через JavaScript;
- HTTP API в формате JSON;
- единый формат обработки ошибок;
- health-check приложения с идентификатором экземпляра;
- хранение данных в PostgreSQL;
- поле «куратор» у учебной группы (опционально);
- контейнеризация через Docker и Docker Compose: Nginx-балансировщик, два экземпляра приложения, изолированная сеть, ограничения ресурсов, автоматическая проверка окружения (`make container-check`);
- ограничение частоты запросов на Nginx: 10 req/s на IP (burst 20), при превышении — `429 Too Many Requests`; health-check из лимита исключён;
- автоматические тесты (pytest), мутационное тестирование (pytest-gremlins), статический анализ кода (flake8);
- нагрузочное тестирование через Locust (`locustfile.py`).

## Технологии

- Python 3.14 (локальное окружение разработки; контейнерный образ — python:3.13-slim)
- Flask
- Flask-SQLAlchemy / SQLAlchemy
- Flask-Migrate / Alembic
- PostgreSQL 16 (драйвер psycopg 3)
- Gunicorn
- Nginx (обратный прокси, балансировщик и ограничение частоты запросов)
- Werkzeug (хеширование паролей)
- python-dotenv
- Jinja2, HTML/CSS, JavaScript (fetch API)
- Docker, Docker Compose
- pytest, pytest-cov, pytest-xdist, pytest-gremlins, flake8
- Locust (нагрузочное тестирование, устанавливается отдельно)
- Git, GitHub (feature-branch workflow, Pull Request)

## Структура проекта

```text
diary/
|-- app/
|   |-- __init__.py
|   |-- config.py
|   |-- commands.py
|   |-- errors.py
|   |-- extensions.py
|   |-- permissions.py
|   |
|   |-- models/
|   |   |-- __init__.py
|   |   |-- group.py
|   |   |-- student.py
|   |   |-- discipline.py
|   |   |-- study_plan.py
|   |   |-- grade.py
|   |   |-- schedule.py
|   |   \-- user.py
|   |
|   |-- routes/
|   |   |-- __init__.py
|   |   |-- health.py
|   |   |-- groups.py
|   |   |-- students.py
|   |   |-- disciplines.py
|   |   |-- study_plans.py
|   |   |-- grades.py
|   |   |-- schedules.py
|   |   |-- auth.py
|   |   |-- me.py
|   |   |-- admin.py
|   |   \-- web.py
|   |
|   |-- services/
|   |   |-- group_service.py
|   |   \-- student_service.py
|   |
|   |-- static/
|   |   |-- css/style.css
|   |   \-- js/dashboard.js
|   |
|   \-- templates/
|       |-- base.html
|       |-- login.html
|       |-- register.html
|       \-- dashboard.html
|
|-- migrations/
|   |-- env.py
|   \-- versions/
|
|-- nginx/
|   \-- nginx.conf
|
|-- scripts/
|   |-- backup.py
|   |-- restore.py
|   |-- verify.py
|   \-- container_check.py
|
|-- backups/
|-- reports/
|-- docs/
|   |-- api.md
|   \-- schema.md
|
|-- tests/
|   |-- conftest.py
|   |-- test_health.py
|   |-- test_groups.py
|   |-- test_students.py
|   |-- test_disciplines.py
|   |-- test_study_plans.py
|   |-- test_grades.py
|   |-- test_schedules.py
|   |-- test_auth.py
|   |-- test_permissions.py
|   |-- test_admin.py
|   |-- test_commands.py
|   |-- test_me.py
|   |-- test_mutation_killers.py
|   \-- test_mutation_killers_2.py
|
|-- instance/
|-- .env.example
|-- .gitignore
|-- .dockerignore
|-- Dockerfile
|-- docker-compose.yml
|-- docker-compose.dev.yml
|-- Makefile
|-- pyproject.toml
|-- requirements.txt
|-- requirements-prod.lock
|-- setup.cfg
|-- locustfile.py
|-- run.py
|-- CONTRIBUTING.md
\-- README.md
```

## Установка

Клонировать репозиторий:

```bash
git clone https://github.com/Hudaynazar250406/diary.git
cd diary
```

Создать виртуальное окружение:

```bash
python -m venv venv
```

### Windows PowerShell

```powershell
venv\Scripts\Activate.ps1
```

Если PowerShell блокирует выполнение скриптов, один раз выполните:

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

### Git Bash / Linux / macOS

```bash
source venv/bin/activate
```

Установить зависимости:

```bash
pip install -r requirements.txt
```

## Переменные окружения

Создайте файл `.env` на основе `.env.example`:

```powershell
Copy-Item .env.example .env
```

```bash
cp .env.example .env
```

Пример конфигурации:

```env
SECRET_KEY=<generate-a-random-secret-with-python-secrets>
APP_PORT=5000
FLASK_ENV=development

# Переменные для docker compose (подставляются в docker-compose.yml)
POSTGRES_USER=studenttrack
POSTGRES_PASSWORD=<set-a-unique-random-password>
POSTGRES_DB=studenttrack
```

Задайте `SECRET_KEY` (не менее 32 символов) и уникальный `POSTGRES_PASSWORD` до запуска. Например: `python -c "import secrets; print(secrets.token_urlsafe(48))"`. Compose завершится с ошибкой, если обязательные переменные не заданы. Файл `.env` содержит локальную конфигурацию и не должен добавляться в Git; он исключён из build context через `.dockerignore`.

## Запуск в Docker (основной способ)

### Архитектура окружения

```text
                хост
                  |
               :8080 (единственный опубликованный порт, сеть frontend)
                  |
         [ nginx:1.29-alpine ]      <- балансировщик, образ закреплён digest
            |           |
   [ web x2 (gunicorn, USER app) ] <- replicas: 2, порты наружу не открыты
                  |
       [ postgres:16-alpine ]      <- digest, порт не публикуется, данные в volume
                  |
       сеть backend (internal, без доступа наружу)
```

Эксплуатационные требования зафиксированы в `CONTRIBUTING.md`: образы закреплены digest, приложение не от root, секреты только через переменные окружения, healthcheck у каждого сервиса, лишние порты не публикуются.

### Быстрый старт

```bash
cp .env.example .env        # заполнить SECRET_KEY и POSTGRES_PASSWORD
docker compose up --build -d --scale web=2
make migrate                # миграции БД внутри контейнера
```

Приложение доступно через Nginx: http://localhost:8080

| Порт | Назначение |
|---|---|
| `8080` | Nginx — единственный опубликованный порт (HTTP) |
| `5000` | Gunicorn внутри сети `backend` — с хоста недоступен |
| `5432` | PostgreSQL внутри сети `backend` — на хост не публикуется |

### Автоматическая проверка окружения

```bash
make container-check
```

Скрипт `scripts/container_check.py` проверяет:

- конфигурацию: digest внешних образов, отсутствие лишних портов, healthcheck, внутреннюю сеть backend, непривилегированного пользователя и лимиты ресурсов;
- сборку образа и запуск окружения (ожидание `healthy` у всех контейнеров);
- доступность сервиса через Nginx;
- балансировку: не менее двух разных идентификаторов `instance` в ответах `/health`;
- пользователя процесса web (не `root`);
- применение миграций и сохранность контрольной записи при пересоздании PostgreSQL;
- backup и восстановление данных в новый временный volume;
- отказоустойчивость: остановку одного экземпляра, доступность сервиса, корректное завершение контейнера по SIGTERM (код выхода 0) и восстановление экземпляра.

Проверка использует отдельный случайно названный Compose-проект и тестовые секреты, затем удаляет только его контейнеры и volume (`down -v`). Основной проект и его данные не затрагиваются. Изменение контейнерного окружения принимается только при успешном выполнении этой команды.

### Масштабирование и отказоустойчивость

- Два экземпляра приложения запускаются через `docker compose up --scale web=2` (в том числе целью `make up`). Встроенный DNS Docker отдаёт для имени `web` адреса обеих реплик; Nginx периодически перечитывает список и распределяет запросы между экземплярами.
- Ответ `/health` содержит `instance` — hostname контейнера, обработавшего запрос. Это позволяет увидеть балансировку на практике.
- При недоступности одного экземпляра Nginx повторяет идемпотентный запрос на другом (`proxy_next_upstream error timeout http_502 http_503`). POST-запросы не дублируются.
- Проверка вручную: `docker compose stop` одного контейнера web (например, `docker stop studenttrack-web-2`) — сервис продолжает отвечать через http://localhost:8080/health.

Что ограничивает горизонтальное масштабирование приложения сейчас:

- **PostgreSQL — единственный компонент с состоянием.** Реплики web читают и пишут в один primary-экземпляр; для масштабирования самой БД потребовалось бы внешнее решение (managed PostgreSQL, Patroni и т. п.). До этого предела сами реплики web масштабируются свободно.
- **Миграции БД должны выполняться один раз** (`make migrate`), а не при старте каждой реплики, иначе возможна гонка между конкурирующими миграциями.
- **Сессии — клиентские подписанные cookie Flask**, состояние на сервере не хранится, поэтому реплики взаимозаменяемы и sticky-сессии не нужны. Обязательное требование: одинаковый `SECRET_KEY` у всех экземпляров (задаётся через `.env`).
- Общих файлов (загрузок) у приложения нет; при их появлении потребуется общее хранилище (общий volume или объектное хранилище).
- Ограничения Nginx open source: нет активных проверок upstream, список реплик обновляется по DNS (`valid=5s`), а не мгновенно.

### Ограничение частоты запросов (rate limit)

На Nginx действует ограничение частоты запросов: `10 req/s` с одного IP-адреса, всплеск до `20` запросов (`burst=20 nodelay`); при превышении клиент получает `429 Too Many Requests`. Конфигурация — `limit_req_zone ... rate=10r/s` и `limit_req_status 429` в `nginx/nginx.conf`. Отдельный `location = /health` не подпадает под лимит, чтобы Docker healthcheck и мониторинг не получали `429` из-за чужого трафика.

Проверка вручную:

```bash
# серия запросов, превышающая лимит
for i in $(seq 1 30); do curl -s -o /dev/null -w "%{http_code}\n" http://localhost:8080/groups; done
# ожидается: 200 ... и затем 429
```

### Сохранность данных, бэкап и восстановление

Данные PostgreSQL хранятся в именованном volume `studenttrack_pgdata` и переживают пересоздание контейнеров и обновление образа:

```bash
# проверка сохранности после пересоздания
docker compose down
docker compose up -d
# данные на месте
```

Резервное копирование и восстановление выполняются в контейнерной среде:

```bash
make backup     # pg_dump в backups/backup_YYYYMMDD_HHMMSS.sql
make restore    # восстановление из последнего дампа (или: python scripts/restore.py backups/<файл>.sql)
```

Восстановление в новый volume проверяется через `make container-check` в
отдельном временном Compose-проекте. Не используйте `docker compose down -v`
на рабочем проекте: эта команда удаляет volume и данные БД.

### Остановка окружения

```bash
docker compose down
```

Приложение завершается корректно: Docker посылает SIGTERM, Gunicorn прекращает приём новых соединений и дожидается завершения текущих запросов (`stop_grace_period: 30s`).

## База данных (локальная разработка без полного контура)

Проект использует **PostgreSQL 16+** в качестве основной СУБД.

SQLite не используется для запуска приложения: при конкурентной записи нескольких пользователей одновременно (администратор, преподаватели, студенты) SQLite допускает только одну активную пишущую транзакцию и блокирует базу целиком, что приводит к ошибкам `database is locked`. PostgreSQL использует MVCC и построчные блокировки, обеспечивая корректную параллельную запись. Исключение — автоматические тесты, которые продолжают использовать изолированную временную SQLite-базу для быстрого прогона (см. раздел «Тестирование»).

### Вариант 1. БД в Docker, приложение локально

В основном `docker-compose.yml` порт БД не публикуется. Для локальной разработки используется оверрейд `docker-compose.dev.yml`, который открывает порт 5432 на хост:

```bash
make dev-db
python run.py
```

### Вариант 2. Локальная установка PostgreSQL

Установите PostgreSQL 16 (например, через `winget install --id=PostgreSQL.PostgreSQL.16 -e` на Windows) и создайте базу данных и пользователя:

```sql
CREATE USER studenttrack WITH PASSWORD 'studenttrack';
CREATE DATABASE studenttrack OWNER studenttrack;
```

## Запуск приложения локально

Перед первым запуском примените миграции — они создают все таблицы в базе:

```bash
python -m flask --app run db upgrade
```

(в контейнерном окружении та же операция — `make migrate`).

Запуск:

```bash
python run.py
```

После запуска приложение доступно по адресу:

```text
http://127.0.0.1:5000
```

### Создание администратора

Для доступа к панели администратора создайте учётную запись через CLI-команду:

```bash
flask --app run create-admin <username> <email>
```

Команда запросит пароль (минимум 8 символов). Роль `admin` можно назначить только через CLI — это ограничение реализовано намеренно, назначить её через веб-API нельзя.

Изменить роль существующего пользователя (`student` или `teacher`):

```bash
flask --app run set-role <username> <role>
```

## Continuous Delivery и проверка релиза

Pipeline публикует два immutable-образа: приложение и Nginx. На целевом pre-production-сервере используется только `deploy/docker-compose.deploy.yml`: в нём нет `build`, поэтому сервер получает образы через `docker compose pull` и не пересобирает их.

Публикация и развёртывание разделены:

1. `publish` запускается только для `main` или тега `release-*` после тестов, security-проверок и image scan.
2. `deploy_preproduction` запускается вручную, использует отдельную SSH-учётную запись и `resource_group`, исключающую два конкурирующих deploy.
3. `verify_preproduction` проверяет `/health`, `/version` и основной пользовательский сценарий — регистрация, вход и личный кабинет, то есть запись и чтение БД. Ошибка любой проверки делает job и pipeline неуспешными.
4. `rollback_preproduction` запускается вручную с защищённой переменной `ROLLBACK_TAG`; сервер снова делает только pull и выполняет те же smoke-проверки.

### Версия релиза

```bash
curl http://localhost:8080/version
# {"status":"ok","version":"release-2026-01"}
```

`APP_VERSION` передаётся в контейнер из окружения сервера, а не встраивается в образ. Фактический tag образа (`IMAGE_TAG`) и отображаемая версия должны совпадать в deploy job.

### Переменные GitLab

В protected/masked variables задаются `DEPLOY_HOST`, `DEPLOY_USER`, `DEPLOY_PATH`, `DEPLOY_SSH_PRIVATE_KEY`, `DEPLOY_KNOWN_HOSTS`, `DEPLOY_ENV_FILE` и `PREPRODUCTION_URL`. Registry-переменные предоставляются GitLab: `CI_REGISTRY`, `CI_REGISTRY_IMAGE`, `CI_REGISTRY_USER`, `CI_REGISTRY_PASSWORD`.

На сервере один раз создаётся `deploy/.env.deploy` по шаблону `deploy/.env.deploy.example`; в нём хранятся PostgreSQL-параметры и `SECRET_KEY`. Файл не добавляется в Git.

Локальная демонстрация rollback:

```bash
DEPLOY_ENV_FILE=deploy/.env.deploy ROLLBACK_TAG=release-2026-01 scripts/rollback.sh
```

Перед smoke-проверкой `scripts/deploy.sh` применяет миграции к свежей БД (`flask db upgrade`), поэтому проверяется актуальная схема, а не только запущенные контейнеры. Если smoke падает, скрипт завершается с ошибкой, не обновляет `.release-state` и печатает готовую команду rollback.

### Локальная репетиция релиза

Полный цикл проверяется без GitLab — на локальном registry и локальном pre-production Compose:

```bash
# 1. Собрать и опубликовать релиз в registry
docker build -t localhost:5050/diary:release-2026-12 .
docker tag studenttrack-nginx:1.0.0 localhost:5050/diary-nginx:release-2026-12
docker push localhost:5050/diary:release-2026-12
docker push localhost:5050/diary-nginx:release-2026-12

# 2. Развернуть (pull, миграции, smoke)
DEPLOY_ENV_FILE=deploy/.env.deploy IMAGE_TAG=release-2026-12 APP_VERSION=release-2026-12 bash scripts/deploy.sh
curl http://127.0.0.1:8081/version

# 3. Вернуть предыдущий релиз
DEPLOY_ENV_FILE=deploy/.env.deploy ROLLBACK_TAG=release-2026-11 bash scripts/rollback.sh
```

Отрицательные сценарии (должны завершаться ошибкой и не менять `.release-state`):

| Сценарий | Команда |
|---|---|
| Неверный формат тега | `IMAGE_TAG=1.2.3 bash scripts/deploy.sh` |
| Отсутствующая переменная | `DEPLOY_ENV_FILE=env-without-secret bash scripts/deploy.sh` |
| Недоступный registry | `IMAGE_REPOSITORY=localhost:5999/diary bash scripts/deploy.sh` |
| Приложение живо, но сценарий не работает | остановить `db` и запустить `release_smoke.sh` — регистрация вернёт `500` |

## Проверка работоспособности

```text
GET /health
```

```bash
curl http://localhost:8080/health    # контейнерное окружение (через Nginx)
curl http://127.0.0.1:5000/health    # локальный запуск
```

Ожидаемый ответ (`instance` — hostname контейнера, обработавшего запрос):

```json
{
  "status": "ok",
  "instance": "3f2a1b9c7d"
}
```

## Роли и разграничение доступа

| Роль | Права доступа |
|---|---|
| `student` | Доступ только к собственным данным через `/me/*` (свои дисциплины, расписание, оценки). |
| `teacher` | Просмотр групп, студентов, дисциплин, учебных планов; создание/изменение/удаление оценок и расписания. |
| `admin` | Полный доступ ко всем сущностям; управление пользователями (роли, привязка студента). Назначается только через CLI. |

Доступ на уровне маршрутов контролируется декораторами `login_required` и `role_required` (`app/permissions.py`).

## Веб-интерфейс

- `GET /register`, `POST /register` — регистрация (новый пользователь получает роль `student`);
- `GET /login`, `POST /login` — вход по username или email;
- `POST /logout` — выход;
- `GET /dashboard` — панель управления с разделами в зависимости от роли: обзор, группы, студенты, дисциплины, учебные планы, расписание, оценки, пользователи (для `admin`), либо личные разделы для `student` (мои дисциплины / моё расписание / мои оценки).

Веб-интерфейс обращается к тому же HTTP API через JavaScript `fetch()` — отдельного front-end сервера не требуется.

## API

### Health-check

| Метод | URL | Описание |
|---|---|---|
| GET | `/health` | Проверка работоспособности приложения; в ответе поле `instance` — идентификатор экземпляра |

### Аутентификация

| Метод | URL | Описание |
|---|---|---|
| GET/POST | `/register` | Регистрация пользователя |
| GET/POST | `/login` | Вход по username или email |
| POST | `/logout` | Выход из системы |

### Учебные группы

| Метод | URL | Описание | Доступ |
|---|---|---|---|
| GET | `/groups` | Список групп | teacher, admin |
| GET | `/groups/<id>` | Группа по ID | teacher, admin |
| POST | `/groups` | Создать группу | admin |
| PUT | `/groups/<id>` | Изменить группу | admin |
| DELETE | `/groups/<id>` | Удалить группу | admin |

### Студенты

| Метод | URL | Описание | Доступ |
|---|---|---|---|
| GET | `/students` | Список студентов (фильтр по `group_id`) | teacher, admin |
| GET | `/students/<id>` | Студент по ID | teacher, admin |
| POST | `/students` | Создать студента | admin |
| PUT | `/students/<id>` | Изменить студента | admin |
| DELETE | `/students/<id>` | Удалить студента | admin |

### Дисциплины

| Метод | URL | Описание | Доступ |
|---|---|---|---|
| GET | `/disciplines` | Список дисциплин | teacher, admin |
| GET | `/disciplines/<id>` | Дисциплина по ID | teacher, admin |
| POST | `/disciplines` | Создать дисциплину | admin |
| PUT | `/disciplines/<id>` | Изменить дисциплину | admin |
| DELETE | `/disciplines/<id>` | Удалить дисциплину | admin |

### Учебные планы

| Метод | URL | Описание | Доступ |
|---|---|---|---|
| GET | `/study_plans` | Список учебных планов | teacher, admin |
| GET | `/study_plans/<id>` | Учебный план по ID | teacher, admin |
| POST | `/study_plans` | Создать учебный план | admin |
| PUT | `/study_plans/<id>` | Изменить учебный план | admin |
| DELETE | `/study_plans/<id>` | Удалить учебный план | admin |

### Оценки

| Метод | URL | Описание | Доступ |
|---|---|---|---|
| GET | `/grades` | Список оценок | teacher, admin |
| GET | `/grades/<id>` | Оценка по ID | teacher, admin |
| POST | `/grades` | Создать оценку | teacher, admin |
| PUT | `/grades/<id>` | Изменить оценку | teacher, admin |
| DELETE | `/grades/<id>` | Удалить оценку | teacher, admin |

### Расписание

| Метод | URL | Описание | Доступ |
|---|---|---|---|
| GET | `/schedules` | Список занятий | teacher, admin |
| POST | `/schedules` | Создать занятие | teacher, admin |
| PUT | `/schedules/<id>` | Изменить занятие | teacher, admin |
| DELETE | `/schedules/<id>` | Удалить занятие | teacher, admin |

### Личный кабинет студента

| Метод | URL | Описание | Доступ |
|---|---|---|---|
| GET | `/me/disciplines` | Мои дисциплины | student |
| GET | `/me/schedule` | Моё расписание | student |
| GET | `/me/grades` | Мои оценки | student |

### Администрирование пользователей

| Метод | URL | Описание | Доступ |
|---|---|---|---|
| GET | `/admin/users` | Список пользователей | admin |
| PUT | `/admin/users/<id>/role` | Назначить роль student/teacher | admin |
| PUT | `/admin/users/<id>/student` | Привязать/отвязать студента | admin |

## Основные сущности

```text
Group
Student
Discipline
StudyPlan
Grade
Schedule
User
```

Основные связи:

```text
Group        1:N  Student
Group        1:N  StudyPlan
Group        1:N  Schedule
Discipline   1:N  StudyPlan
Discipline   1:N  Grade
Discipline   1:N  Schedule
Student      1:N  Grade
Student      1:1  User (через users.student_id)
```

Модель `Group` дополнительно содержит опциональное поле `curator` (ФИО куратора группы, до 100 символов); уникальность — пара `group_name` + `year`.

Связи внешних ключей:

```text
groups.id       -> students.group_id
groups.id       -> study_plans.group_id
groups.id       -> schedules.group_id
disciplines.id  -> study_plans.discipline_id
disciplines.id  -> grades.discipline_id
disciplines.id  -> schedules.discipline_id
students.id     -> grades.student_id
students.id     -> users.student_id (unique)
```

Ограничения целостности на уровне БД:

- `grades.grade` — CHECK, диапазон 1–5;
- `schedules.weekday` — CHECK, диапазон 1–7 (1 — понедельник, 7 — воскресенье);
- `users.username`, `users.email` — UNIQUE;
- `users.student_id` — UNIQUE (один аккаунт на одного студента).

Подробное описание структуры базы данных: `docs/schema.md`.

## Бизнес-правила

### Оценки

- значение оценки — только целое число от 1 до 5;
- оценку можно выставить только по дисциплине, входящей в учебный план группы студента;
- при нарушении правил сервер возвращает `400 Bad Request`, при отсутствии студента/дисциплины — `404 Not Found`.

### Расписание

- группа и дисциплина, указанные в занятии, должны существовать;
- дисциплина должна присутствовать в учебном плане указанной группы;
- день недели — целое число от 1 до 7;
- время окончания должно быть позже времени начала;
- у одной группы не может быть двух занятий, пересекающихся по времени в один день недели.

### Регистрация и роли

- новый пользователь всегда получает роль `student`;
- username и email должны быть уникальны;
- пароль — минимум 8 символов, хранится только в виде хеша;
- роль `admin` невозможно получить через веб-интерфейс или API — только через CLI-команды `create-admin` / `set-role`.

## Обработка ошибок

Единый формат ошибок: `{"error": "текст ошибки"}`.

| Ситуация | HTTP-код |
|---|---|
| Успешное получение данных | `200 OK` |
| Успешное создание записи | `201 Created` |
| Успешное удаление | `204 No Content` |
| Некорректный запрос / нарушение бизнес-правила | `400 Bad Request` |
| Недостаточно прав | `403 Forbidden` |
| Ресурс не найден | `404 Not Found` |
| Превышен лимит запросов (rate limit Nginx) | `429 Too Many Requests` |
| Внутренняя ошибка сервера | `500 Internal Server Error` |

## Тестирование

Автоматические тесты используют изолированную временную SQLite-базу (создаётся и уничтожается на каждый тестовый прогон) — это сознательное решение, не связанное с отказом от PostgreSQL в целом: тесты не требуют внешнего сервера БД и работают быстрее, при этом полностью покрывают бизнес-логику, так как код работает с БД только через SQLAlchemy ORM.

Запуск всех тестов:

```bash
python -m pytest -v
```

Запуск тестов конкретного модуля:

```bash
python -m pytest tests/test_schedules.py -v
```

Тестовые модули:

| Файл | Покрываемая функциональность |
|---|---|
| `test_health.py` | health-check и идентификатор экземпляра |
| `test_groups.py` | CRUD групп |
| `test_students.py` | CRUD студентов |
| `test_disciplines.py` | CRUD дисциплин |
| `test_study_plans.py` | CRUD учебных планов |
| `test_grades.py` | CRUD оценок и бизнес-правила |
| `test_schedules.py` | CRUD расписания, пересечения занятий |
| `test_auth.py` | регистрация и авторизация |
| `test_permissions.py` | декораторы доступа по ролям |
| `test_admin.py` | администрирование пользователей |
| `test_commands.py` | CLI-команды create-admin, set-role |
| `test_me.py` | личный кабинет студента |
| `test_mutation_killers.py` | граничные тесты, уничтожающие выживших мутантов (часть 1) |
| `test_mutation_killers_2.py` | граничные тесты, уничтожающие выживших мутантов (часть 2) |

Всего собирается 146 тестов.

### Мутационное тестирование

Качество тестов проверяется мутационным анализом через **pytest-gremlins**:
инструмент вносит точечные изменения (мутации) в исходный код `app/` —
заменяет операторы, возвращаемые значения, границы условий — и прогоняет
тесты. Если тесты падают, мутация «уничтожена» (zapped); если проходят —
гремлин «выжил» (survived), значит тесты не ловят такое изменение.

```bash
make mutation
```

Конфигурация — `pyproject.toml` (`[tool.pytest-gremlins]`): цели, исключения,
параллельность, кэш, отчёты. Результат: сводка в консоли + JSON-отчёт в
`coverage/gremlins/gremlins.json`. Прогон занимает несколько минут
(параллельные воркеры + выбор только покрывающих тестов), поэтому в
`make verify` не входит и запускается отдельно.

### Нагрузочное тестирование

Сценарий нагрузки описан в `locustfile.py` (Locust): виртуальные пользователи
с периодом ожидания 1–3 секунды чаще запрашивают список групп (`/groups`,
вес 3), реже — health-check (`/health`, вес 1).

Locust не входит в `requirements.txt` и устанавливается отдельно:

```bash
pip install locust
```

Запуск веб-интерфейса Locust против контейнерного окружения:

```bash
locust -f locustfile.py --host http://localhost:8080
```

После открытия http://localhost:8089 задаётся число пользователей и темп
спауна; в реальном времени отображаются RPS, время ответа и доля ошибок
(включая `429` при превышении rate limit Nginx). Без веб-интерфейса —
headless-режим:

```bash
locust -f locustfile.py --host http://localhost:8080 --headless -u 50 -r 5 -t 60s
```

## Статический анализ

```bash
flake8 .
```

Если команда завершается без вывода — проверка пройдена успешно.

## Git-процесс

Разработка ведётся через отдельные feature-ветки с последующим Pull Request в `main`:

```text
Issue -> Feature branch -> Commits -> Pull Request -> Code Review -> Merge into main
```

Примеры веток:

```text
feature/flask-sqlite-init
feature/disciplines
feature/study-plans
feature/crud-grades
feature/groups-students-crud
feature/front-ui
feature/postgres-migration
```

Перед объединением ветки необходимо убедиться, что проходят тесты и статический анализ:

```bash
python -m pytest -v
flake8 .
```

Для изменений контейнерного окружения дополнительно обязательна команда `make container-check`.

## Документация

- `docs/schema.md` — структура базы данных, таблицы, внешние ключи, бизнес-правила;
- `docs/api.md` — описание HTTP API;
- `CONTRIBUTING.md` — требования к эксплуатации контейнерного окружения и порядок внесения изменений;
- `reports/LR2.md` — отчёт о развёртывании и проверке защищённости системы;
- `reports/LR4.md` — отчёт по контейнеризации и автоматической проверке окружения;
- `reports/LR6.md` — отчёт по Continuous Delivery и проверке работающего релиза;
- `docs/COMPLIANCE.md` — сверка репозитория с методичкой (ЛР1–ЛР8): что подтверждено, что осталось;
- `deploy/target/README.md` — демонстрационный pre-production сервер с SSH для прогона релиза без отдельной ВМ.

## Статус проекта

Реализовано и объединено в `main`:

- HTTP API и веб-интерфейс (dashboard) с ролевой моделью;
- регистрация, авторизация, управление пользователями;
- CRUD для групп (с полем «куратор»), студентов, дисциплин, учебных планов, оценок, расписания;
- обработка ошибок, health-check;
- основная СУБД — PostgreSQL 16, миграции схемы через Alembic/Flask-Migrate;
- контейнерное окружение: Nginx-балансировщик, два экземпляра приложения (Gunicorn, непривилегированный пользователь), PostgreSQL в изолированной сети с volume, ограничения ресурсов, healthcheck'и;
- ограничение частоты запросов на Nginx (10 r/s на IP, `429` при превышении, `/health` исключён);
- автоматическая проверка окружения (`make container-check`);
- скрипты резервного копирования и восстановления базы данных (`scripts/backup.py`, `scripts/restore.py`);
- Continuous Delivery: endpoint `/version`, публикация образов в registry, ручной deploy в pre-production, smoke-проверка релиза и ручной rollback (`scripts/deploy.sh`, `scripts/rollback.sh`, `scripts/release_smoke.sh`);
- автоматические тесты (146), мутационное тестирование (pytest-gremlins) и статический анализ кода;
- сценарий нагрузочного тестирования на Locust (`locustfile.py`).
