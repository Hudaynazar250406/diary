# ЛР6 — порядок запуска и проверки (чек-лист методички)

Последовательность, по которой принимают лабу: сначала локальный контур,
затем CI, затем CD (деплой и проверка релиза), затем сценарии отказа и откат.
Номер в скобках — пункт задания из методички.

## 0. Одноразовая подготовка окружения

```bash
# 1. Docker Desktop запущен (GitLab, registry, runner уже подняты).
docker ps --format "{{.Names}}" | grep -E "gitlab|registry|runner"

# 2. Pre-production сервер (SSH-контейнер):
docker compose -f deploy/target/docker-compose.target.yml --env-file deploy/target/.env up -d
ssh -i deploy/target/.ssh/id_ed25519 deploy@127.0.0.1 "whoami"   # -> deploy

# 3. Файл окружения релиза (в git не попадает):
test -f deploy/.env.deploy && echo OK
```

В GitLab заранее: защищены ветка `main` и шаблон тегов `release-*`,
заданы переменные `DEPLOY_HOST`, `DEPLOY_USER`, `DEPLOY_SSH_PRIVATE_KEY`,
`DEPLOY_KNOWN_HOSTS`, `DEPLOY_PATH`, `DEPLOY_ENV_FILE`.

## 1. Локальный проверочный контур (п. 1, 3, 4, 7, 9, 12)

```bash
make verify           # тесты (146), покрытие 93,5 %, flake8, /health
make container-check  # сборка, 2 реплики, backup/restore, SIGTERM
make release-checks   # 6 сценариев отказа выпуска (см. шаг 4)
```

## 2. CI: публикация образа (п. 5, 9, 11, 12)

```bash
git tag release-2026-16 HEAD
git push gitlab refs/tags/release-2026-16
```

В GitLab открыть pipeline и показать стадии:
`lint → test/coverage/health → migrations → backup → security → container-check → build → publish`.
`publish` пушит два тега: commit SHA и `release-2026-16`.

## 3. CD: деплой и проверка релиза (п. 2, 3, 4, 5, 6, 7, 8, 11)

1. Для тега `release-*` job `deploy_preproduction` запускается сам после
   `publish`; из `main` — вручную.
2. В логе job проверить: `pull` по digest без сборки → 4 healthy → миграции →
   `Release smoke checks passed for release-2026-16` → `Release release-2026-16 accepted.`
3. Проверка релиза выполняется внутри `deploy.sh` (`release_smoke.sh`):
   job не завершится успешно, пока проверка не пройдёт.

```bash
curl http://127.0.0.1:8081/health
curl http://127.0.0.1:8081/version   # {"status":"ok","version":"release-2026-16"}
```

## 4. Сценарии отказа (проверка на защите, п. 9, 13)

На сервере, из каталога развёртывания:

```bash
# Отказы до запуска контейнеров (работающий релиз не затрагивается):
DEPLOY_ENV_FILE=/etc/studenttrack/preprod.env bash scripts/release_checks.sh

# Плюс отказы после запуска: кандидат разворачивается, отклоняется,
# сервер сам возвращается к принятой версии (~5 минут):
DEPLOY_ENV_FILE=/etc/studenttrack/preprod.env CANDIDATE_TAG=release-2026-15 \
  bash scripts/release_checks.sh --live
```

| Сценарий | Ожидаемая ошибка |
|---|---|
| неверный формат тега | `IMAGE_TAG must be release-* or a commit SHA` |
| тега нет в registry | `failed to resolve reference … not found` |
| digest нет в registry | `failed to resolve reference … not found` |
| нет переменной | `SECRET_KEY: Set SECRET_KEY`, `IMAGE_DIGEST: Set IMAGE_DIGEST` |
| недоступный registry | `connection refused` |
| неуспешный healthcheck (`--live`) | `NOT accepted: containers failed healthcheck` → автооткат |
| основной сценарий не работает (`--live`) | `POST /register returned HTTP 500` → автооткат |

Каждый сценарий проверяет текст ошибки и то, что `.release-state` не изменился.
Для живых сценариев `/health` при этом отвечает 200: сломанный релиз отличает
только проверка основного сценария (регистрация → вход → кабинет).

## 5. Откат (п. 10, 13)

```bash
# через pipeline: rollback_preproduction с переменной ROLLBACK_TAG=release-2026-15
# или локально:
ssh deploy@127.0.0.1 "release-tool rollback release-2026-15"
curl http://127.0.0.1:8081/version   # вернулся release-2026-15
```

## Чек-лист методички → где проверяем

| № | Требование | Где в этой последовательности |
|---|---|---|
| 1 | Отдельное окружение | шаг 0, порт 8081, проект `studenttrack-release` |
| 2 | Доступ по SSH отдельной учёткой | шаг 0/3, пользователь `deploy`, только ключ |
| 3 | Образ из registry, без сборки | шаг 3, в deploy-compose нет `build` |
| 4 | Настройки отдельно от образа | шаг 0, `deploy/.env.deploy` |
| 5 | Деплой после публикации | шаг 3, job после `publish` |
| 6 | Ограничение веткой/тегом/вручную | шаг 2/3, `main`/`release-*`, `when: manual` |
| 7 | Проверка контейнеров, адреса, версии, сценария | шаг 3, `deploy.sh` + smoke |
| 8 | `/version` | шаг 3, `curl /version` |
| 9 | Провал проверки ≠ релиз | шаг 4, state не меняется |
| 10 | Деплой тега и ручной откат | шаг 5 |
| 11 | Запрет конкурирующих деплоев | `resource_group` |
| 12 | Сквозной выпуск | шаг 2–3 целиком |
| 13 | Неудачный релиз и возврат | шаг 4–5 |
