# Pre-production сервер для демонстрации ЛР6

Контейнер изображает целевой Linux-сервер, на который pipeline развёртывает
релиз по SSH: отдельная учётная запись `deploy`, вход только по ключу,
Docker CLI внутри работает с демоном хоста через проброшенный сокет.

Такой стенд нужен, когда нет отдельной виртуальной машины, но требуется
проверить настоящий путь «registry → pull → миграции → smoke → rollback»
теми же скриптами, что и на реальном сервере.

## Состав

| Файл | Назначение |
|---|---|
| `Dockerfile` | alpine + openssh-server + docker CLI/compose, пользователь `deploy` |
| `entrypoint.sh` | ключ доступа из переменной окружения, доступ к docker-сокету |
| `docker-compose.target.yml` | порт SSH, монтирование репозитория в `/srv/diary` и сокета демона |

## Запуск

```bash
# 1. Ключ для pipeline (без пароля)
ssh-keygen -t ed25519 -N "" -C "studenttrack-ci" -f deploy/target/.ssh/id_ed25519

# 2. Окружение compose: публичный ключ и порт SSH
cat > deploy/target/.env <<EOF
DEPLOY_AUTHORIZED_KEY=$(cat deploy/target/.ssh/id_ed25519.pub)
PREPROD_SSH_PORT=2223
EOF

# 3. Запуск
docker compose -f deploy/target/docker-compose.target.yml --env-file deploy/target/.env up -d --build
```

Проверка:

```bash
ssh -i deploy/target/.ssh/id_ed25519 -p 2223 deploy@127.0.0.1 "docker ps"
```

## Точка входа для pipeline

На сервере установлен `release-tool` — тонкая обёртка, чтобы pipeline не
передавал пути и URL аргументами (иначе они ломаются при разных shell):

```bash
ssh deploy@host "release-tool deploy release-2026-15"    # pull + миграции + smoke
ssh deploy@host "release-tool verify release-2026-15"    # только проверка релиза
ssh deploy@host "release-tool rollback release-2026-14"  # возврат версии
```

Каталог репозитория (`REPO_DIR`), файл окружения и `BASE_URL` берутся из
окружения сервера, по умолчанию `/srv/diary`, `deploy/.env.deploy` и
`http://host.docker.internal:8081`.

## Переменные GitLab

| Переменная | Значение для локального стенда |
|---|---|
| `DEPLOY_HOST` | `host.docker.internal` |
| `DEPLOY_USER` | `deploy` |
| `DEPLOY_PATH` | `/srv/diary` |
| `DEPLOY_ENV_FILE` | `deploy/.env.deploy` |
| `DEPLOY_IMAGE_REPOSITORY` | `localhost:5050/diary` (alias того же registry) |
| `PREPRODUCTION_URL` | `http://host.docker.internal:8081` |
| `DEPLOY_SSH_PRIVATE_KEY` | содержимое `deploy/target/.ssh/id_ed25519` |
| `DEPLOY_KNOWN_HOSTS` | `ssh-keyscan -p 2223` с заменой хоста на `host.docker.internal` |

`CI_REGISTRY` в pipeline указывает на `host.docker.internal:5050`, а сервер
тянет образы как `localhost:5050/...`: это один и тот же registry, но имя
резолвится в контексте того демона, который выполняет `pull`.

## Ограничения

Стенд предназначен для демонстрации: смонтированный сокет Docker даёт
контейнеру права уровня root на хосте, а репозиторий монтируется напрямую.
На реальном сервере используется отдельный пользователь с членством в
группе `docker`, а код доставляется через `git` или артефакт релиза.
