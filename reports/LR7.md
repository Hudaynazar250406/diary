# Лабораторная работа №7 — Управление конфигурацией и воспроизводимая инфраструктура

## 1. Что было проделано

Ветка реализации: `feature/lab7-configuration`.

Выбран Ansible. Playbook разделён на шесть отдельных переиспользуемых ролей:

| Роль | Ответственность |
|---|---|
| `common` | базовые пакеты и общие предпосылки узла |
| `users` | системная группа и пользователь без интерактивного shell |
| `docker` | Docker group, включение и запуск Docker service |
| `firewall` | разрешение только SSH и application port; ошибки не скрываются |
| `studenttrack` | каталог приложения, Compose/env-шаблоны, валидация и управляемый запуск |
| `smoke_check` | проверка `/health` с retry |

Роли подключены в `ansible/site.yml` в явном порядке: `common → users → docker → firewall → studenttrack → smoke_check`.

В репозитории также есть:

- inventory для `dev` и `preproduction`;
- общие и окруженческие переменные без секретов;
- Jinja-шаблоны Compose и `.env.deploy.example`;
- явные флаги `studenttrack_deploy`, `studenttrack_run_smoke`, `studenttrack_manage_firewall`;
- `ansible/collections/requirements.yml` с `community.general`;
- защита `/ansible/` и checker через `CODEOWNERS`;
- CI job `infra-check` и команда `make ansible-check`.

Секретный `.env.deploy` не хранится в Git и создаётся через Ansible Vault или protected CI variable.

## 2. Как запускать

Установить коллекцию:

```bash
ansible-galaxy collection install -r ansible/collections/requirements.yml
```

Проверить синтаксис и dry-run:

```bash
ansible-playbook -i ansible/inventory/dev ansible/site.yml --syntax-check
ansible-playbook -i ansible/inventory/dev ansible/site.yml --check --diff
```

Применить к реальному pre-production узлу:

```bash
ansible-playbook \
  -i ansible/inventory/preproduction \
  ansible/site.yml \
  -e studenttrack_deploy=false \
  -e studenttrack_manage_firewall=true
```

После безопасного создания `.env.deploy` можно включить запуск и smoke-check:

```bash
ansible-playbook \
  -i ansible/inventory/preproduction \
  ansible/site.yml \
  -e studenttrack_deploy=true \
  -e studenttrack_run_smoke=true \
  -e studenttrack_manage_firewall=true
```

Проверки репозитория:

```bash
python scripts/ansible_check.py
make ansible-check
```

Повторный запуск должен показывать `changed=0` для уже приведённых к состоянию задач.

## 3. Что показать на защите

1. Показать шесть ролей и объяснить границы ответственности каждой.
2. Показать `ansible/site.yml`: порядок `common → users → docker → firewall → studenttrack → smoke_check`.
3. На чистой Linux-машине выполнить `--check`, затем реальное применение.
4. Показать системного пользователя, отсутствие shell и права `/opt/studenttrack`.
5. Показать установленные Docker/Compose и отсутствие открытого порта PostgreSQL.
6. Вручную изменить управляемый параметр, например mode каталога или compose-файл, повторно запустить playbook и показать восстановление.
7. Повторить playbook без изменений и показать идемпотентность (`changed=0`).
8. Включить firewall-флаг и показать разрешённые только SSH и application port.
9. Показать, что секреты находятся только в Vault/protected variables, а не в Git.
10. Показать `infra-check`, `CODEOWNERS` и dependency `community.general`.

## 4. Проверка и ограничения

Локально пройдена статическая проверка `scripts/ansible_check.py`. Фактические `--check`, повторный запуск, firewall, SSH и восстановление на чистой Linux-машине требуют доступного Linux-узла; их нельзя честно заявлять выполненными без демонстрации на сервере.
