# Реализация CI в DinD

## Цель

Pipeline приведён к требованию задания от 12.11.2026:

> Все проверки внутри pipeline должны выполняться в Docker-in-Docker.

## Изменения в pipeline

Все основные jobs используют DinD-шаблоны:

- `config-guard`
- `lint`
- `test`
- `coverage`
- `health`
- `migrations`
- `backup`
- `gitleaks`
- `pip-audit`
- `trivy-fs`
- `container-check`
- `build`
- `trivy-image`
- `publish`

Базовая конфигурация DinD:

```yaml
image: local/dind-cli:28
services:
  - name: local/dind:28
    alias: docker
variables:
  DOCKER_HOST: tcp://docker:2375
```

Host Docker socket в pipeline не используется.

## Python и PostgreSQL jobs

Добавлен шаблон `.dind-python-job`, который:

- наследует `.dind-job`;
- устанавливает Python, Git, Bash и PostgreSQL client через `apk`;
- создаёт virtualenv;
- устанавливает зависимости из `requirements.txt`;
- использует кэш зависимостей.

`.postgres-job` наследует `.dind-python-job`, поэтому через DinD выполняются:

- `test`;
- `coverage`;
- `migrations`;
- `backup`.

PostgreSQL запускается отдельным service-контейнером как тестовая база.

## Security jobs

`gitleaks` и Trivy больше не выполняются напрямую в специализированном job-образе.

Они запускаются отдельными контейнерами через DinD daemon:

- `gitleaks` — поиск секретов;
- `trivy-fs` — анализ файловой системы, секретов и misconfiguration;
- `trivy-image` — анализ собранного образа.

Отчёты копируются обратно в job workspace и сохраняются как artifacts.

## Граф pipeline

Сохранены стадии:

1. lint;
2. test;
3. migrations;
4. backup;
5. security;
6. container-check;
7. build;
8. container-scan;
9. publish.

Независимые security jobs могут выполняться параллельно. Публикация зависит от:

- успешного `build`;
- успешного `trivy-image`;
- успешных обязательных upstream-проверок.

При падении обязательной проверки `publish` не запускается.

## Build и публикация

Для сборки используется отдельный Buildx builder:

```bash
docker buildx create --name "$builder" --driver docker-container --use
docker buildx inspect --bootstrap
docker buildx build --load --tag "studenttrack:${CI_COMMIT_SHA}" .
```

Образу присваивается тег, связанный с `CI_COMMIT_SHA`.

Публикация разрешена только для push в `main` и выполняется после image scan.

## Защита критических файлов

Расширен `CODEOWNERS`. В список защищённых путей включены:

- `.gitlab-ci.yml`;
- `Makefile`;
- `Dockerfile`;
- `docker-compose.yml`;
- `docker-compose.dev.yml`;
- `.dockerignore`;
- `setup.cfg`;
- `.flake8`;
- `pytest.ini`;
- `requirements*.txt`;
- `requirements*.lock`;
- `tests/`;
- `scripts/`;
- `scripts/check_critical_files.sh`.

Для фактической блокировки merge в GitLab требуется настроить Approval Rule для защищённой ветки и назначить code owner обязательным approver.

## Guard критических файлов

`scripts/check_critical_files.sh` теперь проверяет:

- наличие критических файлов;
- наличие DinD endpoint и service;
- наличие security jobs;
- наличие зависимостей `needs`;
- наличие publish-команды;
- отсутствие `docker.sock` и Unix Docker socket в CI;
- отсутствие tracked `.env`;
- отсутствие hard-coded секретов.

`config-guard` выполняется в DinD и запускает этот guard как обязательную проверку.

## Документация

Обновлена `ИНСТРУКЦИЯ_GITLAB_CI.md`:

- описана архитектура DinD;
- указано требование `privileged = true` для Docker executor runner;
- описаны protected/masked GitLab variables;
- описаны демонстрационные сценарии защиты pipeline;
- указана роль CODEOWNERS и Approval Rules.

## Выполненные проверки

Успешно выполнены:

```text
143 passed
Critical files and CI DinD guard checks passed.
python -m py_compile scripts/container_check.py
 git diff --check
```

Также проверено, что локальный `lab7-runner` runner использует Docker executor с:

```toml
privileged = true
```

## Ограничение проверки

Статическая конфигурация pipeline и локальные проверки прошли успешно.

Повторный динамический запуск вложенного analyzer-контейнера в текущей среде был заблокирован разрешениями Claude Code, поэтому результат полного GitLab pipeline должен быть дополнительно подтверждён запуском pipeline в локальном GitLab.

## Изменённые файлы

- `.gitlab-ci.yml`
- `CODEOWNERS`
- `scripts/check_critical_files.sh`
- `scripts/container_check.py`
- `ИНСТРУКЦИЯ_GITLAB_CI.md`
- `CI_DIND_IMPLEMENTATION.md` — этот отчёт
