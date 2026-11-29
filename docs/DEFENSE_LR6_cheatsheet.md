# ЛР6 — шпаргалка (копируй и вставляй)

**Суть:** зелёная сборка ≠ работающий релиз. Принят только тот релиз, который развернули и проверили.

> Всё в блоках ниже можно копировать целиком.

## 1. Поднять preprod-сервер

```bash
docker compose -f deploy/target/docker-compose.target.yml --env-file deploy/target/.env up -d
ssh -i deploy/target/.ssh/id_ed25519 deploy@127.0.0.1 "whoami"   # должен ответить deploy
```

## 2. Локальные проверки

```bash
make verify
make container-check
make release-checks
```

## 3. Выпустить релиз (тег)

```bash
git tag release-2026-16 HEAD
git push gitlab refs/tags/release-2026-16
```

Дальше в GitLab: `publish` идёт сам → нажать `deploy_preproduction` → `verify` идёт сам.

## 4. Проверить релиз

```bash
curl http://127.0.0.1:8081/version
curl http://127.0.0.1:8081/health
```

## 5. Сценарии отказа (должны падать)

```bash
make release-checks
IMAGE_TAG=1.2.3 bash scripts/deploy.sh
IMAGE_TAG=release-9999 bash scripts/deploy.sh
IMAGE_REPOSITORY=localhost:5999/diary bash scripts/deploy.sh
docker stop studenttrack-release-db-1        # потом smoke: POST /register 500
docker start studenttrack-release-db-1
```

## 6. Откат

```bash
ssh deploy@127.0.0.1 "release-tool rollback release-2026-15"
curl http://127.0.0.1:8081/version            # снова release-2026-15
```

## 13 пунктов методички

1 окружение (8081) · 2 SSH-пользователь deploy · 3 только pull · 4 настройки в `.env.deploy` · 5 деплой после publish · 6 main/release-*, вручную · 7 4 healthy + smoke · 8 `/version` · 9 state после успеха · 10 deploy/rollback тега · 11 resource_group · 12 сквозной выпуск · 13 неудачный релиз + откат.

## Ответы за 10 секунд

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
