# ЛР6 — шпаргалка (одна страница)

**Суть:** зелёная сборка ≠ работающий релиз. Принят только тот релиз, который развернули и проверили.

**Путь:** код → `make verify` → CI → build → registry → deploy (pull+миграции+smoke) → verify → rollback при провале.

**Что нажимать в pipeline:** publish (авто) → `deploy_preproduction` (руками) → `verify` (авто) → `rollback` (руками при провале).

**Что показать:**
`make verify` · `make container-check` · pipeline №60 · `curl :8081/version` · `make release-checks` · rollback.

**Порядок запуска и проверки:**
1. Поднять preprod-сервер: `docker compose -f deploy/target/docker-compose.target.yml --env-file deploy/target/.env up -d`.
2. Локально: `make verify` → `make container-check` → `make release-checks`.
3. Запушить тег: `git tag release-X HEAD && git push gitlab refs/tags/release-X`.
4. Pipeline: `publish` (авто) → нажать `deploy_preproduction` → `verify` (авто).
5. Проверить: `curl :8081/version` → release-X.
6. Отказ: `docker stop ...-db-1` → `POST /register 500`.
7. Откат: `ssh deploy@127.0.0.1 "release-tool rollback release-Y"` → `/version` снова Y.

**13 пунктов методички:**
1 окружение (8081) · 2 SSH-пользователь deploy · 3 только pull · 4 настройки в .env.deploy · 5 деплой после publish · 6 main/release-*, вручную · 7 4 healthy + smoke · 8 /version · 9 state после успеха · 10 deploy/rollback тега · 11 resource_group · 12 сквозной выпуск · 13 неудачный релиз+откат.

**Сценарии отказа:**
- `IMAGE_TAG=1.2.3` → exit 1
- `IMAGE_TAG=release-9999` → `failed to resolve reference`
- env без `SECRET_KEY` → exit 1
- registry `localhost:5999` → pull error
- `docker stop ...-db-1` → `POST /register 500`
- `ROLLBACK_TAG=release-2026-14` → `/version` снова 14

**Ответы за 10 секунд:**
- сервер не собирает образ → иначе на проде не тот образ, что проверен в CI
- `/health` не трогает БД → поэтому smoke пишет/читает БД
- провал smoke → state не меняется, pipeline красный, ручной откат
- откат ручной → авто-откат прячет проблему
- resource_group → два деплоя не параллелятся
- protected-переменные → секреты только на защищённых тегах
- DinD → не даём job сокет хоста (это root)
- секреты → только env, не в образ; `.dockerignore` + gitleaks
- blue-green → следующий шаг, сейчас 2 реплики + nginx
- `pool_pre_ping` → после рестарта БД первый запрос не 500
