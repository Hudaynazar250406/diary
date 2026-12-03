# ЛР6 — схемы

## Полный путь релиза

```mermaid
flowchart LR
  A[Задача] --> B[Ветка feature]
  B --> C[make verify]
  C --> D[CI: lint → test → security → container-check]
  D --> E[build → образ]
  E --> F[registry: SHA + release-tag]
  F --> G[deploy: pull + миграции + smoke]
  G --> H[verify]
  H -->|ok| I[Принято, /version = release-*]
  H -->|fail| J[rollback на прошлый тег]
```

## Стадии GitLab-пайплайна

```mermaid
flowchart TD
  L[lint] --> T[test / coverage / health]
  T --> M[migrations → backup]
  M --> S[security: gitleaks / pip-audit / trivy]
  S --> CC[container-check]
  CC --> B[build → trivy-image]
  B --> P[publish: SHA + release-tag]
  P --> DP[deploy_preproduction — auto по release-*, manual из main]
  DP -->|проверка внутри deploy.sh ok| DONE[Принято]
  DP -->|fail| AR[автооткат к принятой версии, job красный]
  DONE -.->|решили вернуть| RB[rollback_preproduction — manual]
```

## Логика deploy.sh

```mermaid
flowchart TD
  A[deploy.sh] --> B{env-файл и переменные есть?}
  B -->|нет| X1[exit 1]
  B -->|да| C{IMAGE_TAG валиден?}
  C -->|нет| X2[exit 1]
  C -->|да| D[docker pull по digest]
  D -->|registry/digest недоступен| X3[exit 1, ничего не запущено]
  D --> E[compose up -d --no-build --scale web=2]
  E --> F{4 контейнера healthy?}
  F -->|нет| R[NOT accepted → rollback.sh к принятой версии, exit 1]
  F -->|да| G[flask db upgrade]
  G -->|ошибка| R
  G --> H[release_smoke.sh]
  H -->|ok| I[записать .release-state, exit 0]
  H -->|fail| R
```

## Логика rollback

```mermaid
flowchart LR
  A[rollback_preproduction] --> B[release-tool rollback <tag>]
  B --> C[compose pull + up]
  C --> D[smoke: health/version/register/login]
  D -->|ok| E[state = tag, /version старый]
```

## Сценарий «база упала»

```mermaid
flowchart LR
  A[БД остановлена] --> B[/health = 200, /register = 200]
  B --> C[smoke: POST /register]
  C --> D[HTTP 500]
  D --> E[релиз не принят → автооткат]
```

## Картинки

![Путь релиза](pipeline-flow.svg)

![Откат](rollback-flow.svg)
