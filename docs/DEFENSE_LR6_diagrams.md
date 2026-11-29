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
  P --> DP[deploy_preproduction — manual]
  DP --> V[verify_preproduction — auto]
  V -->|ok| DONE[Принято]
  V -->|fail| RB[rollback_preproduction — manual]
```

## Логика deploy.sh

```mermaid
flowchart TD
  A[deploy.sh] --> B{env-файл и переменные есть?}
  B -->|нет| X1[exit 1]
  B -->|да| C{IMAGE_TAG валиден?}
  C -->|нет| X2[exit 1]
  C -->|да| D[compose pull]
  D --> E[compose up -d --no-build --scale web=2]
  E --> F{4 контейнера healthy?}
  F -->|нет| X3[exit 1]
  F -->|да| G[flask db upgrade]
  G --> H[release_smoke.sh]
  H -->|ok| I[записать .release-state, exit 0]
  H -->|fail| J[state не менять, exit 1 + команда rollback]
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
  D --> E[релиз не принят]
```

## Картинки

![Путь релиза](pipeline-flow.svg)

![Откат](rollback-flow.svg)
