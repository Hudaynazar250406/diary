# Лабораторная работа №7 — Управление конфигурацией и воспроизводимая инфраструктура

## 1. Что сделано

Ветка реализации: `feature/lab7-configuration`.

### 1.1 Ansible — управление конфигурацией

Playbook разделён на шесть переиспользуемых ролей:

| Роль | Ответственность |
|---|---|
| `common` | базовые пакеты и общие предпосылки узла |
| `users` | системная группа и пользователь без интерактивного shell |
| `docker` | установка **официального** Docker CE из repo.docker.com (`docker-ce`, `containerd.io`, `docker-compose-plugin`), удаление конфликтующих пакетов Ubuntu, `daemon.json`, Docker group, запуск службы и проверка, что демон отвечает на сокете |
| `firewall` | разрешение только SSH и application port; ошибки не скрываются |
| `studenttrack` | каталог приложения, Compose/env-шаблоны, валидация и управляемый запуск |
| `smoke_check` | проверка `/health` с retry |

Роли подключены в `ansible/site.yml` в явном порядке: `common → users → docker → firewall → studenttrack → smoke_check`.

В репозитории также есть:

- inventory для `dev` и `preproduction` (разделение параметров по окружениям);
- общие и окруженческие переменные без секретов;
- Jinja-шаблоны Compose и `.env.deploy.example`;
- явные флаги `studenttrack_deploy`, `studenttrack_run_smoke`, `studenttrack_manage_firewall`;
- `ansible/collections/requirements.yml` с `community.general`;
- секреты только в Ansible Vault (`ansible/group_vars/secrets.yml` зашифрован); `.env.deploy` создаётся из Vault/защищённой переменной;
- защита `/ansible/` и `/terraform/` через `CODEOWNERS`.

### 1.2 Terraform — воспроизводимая инфраструктура

Terraform создаёт рабочую VM в VirtualBox **полностью автоматически**: `terraform apply`
клонирует базовую VM (`app-server`) и сам настраивает её — netplan, hostname,
passwordless sudo, очистку унаследованного релиза. Ручных шагов нет.

- `terraform/main.tf` — ресурс `terraform_data` + `local-exec`, вызывающий `create_vm.ps1`
  через `pwsh` (PowerShell 7);
- `terraform/create_vm.ps1` — клонирование и настройка VM; идемпотентен (повторный
  запуск использует уже созданную VM);
- `terraform/variables.tf`, `outputs.tf` (вывод `vm_ip`), `README.md`;
- провайдер `terra-farm/virtualbox` (единственная версия — alpha) несовместим с
  VirtualBox 7.2, поэтому используется `local-exec` + `VBoxManage`.

Разделение ответственности: **Terraform создаёт VM → Ansible настраивает ОС и
разворачивает приложение**.

### 1.3 Непрерывная интеграция

| Job | Что делает |
|---|---|
| `infra-check` | статическая проверка контракта Ansible-ролей (`scripts/ansible_check.py`) |
| `terraform-check` | `terraform fmt -check` + `terraform validate` (образ `hashicorp/terraform`) |
| `ansible-deploy` (stage deploy) | `ansible-playbook` против preproduction: provision → deploy → smoke; автоматически по тегу `release-*`, вручную на `main`; `resource_group` |

## 2. Как запускать

Установить коллекцию и проверить синтаксис:

```bash
ansible-galaxy collection install -r ansible/collections/requirements.yml
ansible-playbook -i ansible/inventory/dev ansible/site.yml --syntax-check
```

Применить к реальному pre-production узлу:

```bash
ansible-playbook \
  -i ansible/inventory/preproduction \
  ansible/site.yml \
  --vault-password-file ~/.studenttrack_vault_pass \
  --extra-vars "studenttrack_deploy=true studenttrack_run_smoke=true"
```

Создать инфраструктуру через Terraform:

```bash
cd terraform
terraform init
terraform fmt -check
terraform validate
terraform apply      # создаёт VM автоматически
terraform destroy    # удаляет VM
```

Проверки репозитория:

```bash
python scripts/ansible_check.py
make ansible-check
```

Повторный запуск Ansible должен показывать `changed=0` для уже приведённых к
состоянию задач.

## 3. Что показать на защите

1. Показать шесть ролей и объяснить границы ответственности каждой.
2. Показать `ansible/site.yml`: порядок `common → users → docker → firewall → studenttrack → smoke_check`.
3. Выполнить `terraform apply` — автоматическое создание рабочей VM (клон + настройка).
4. На созданной VM показать системного пользователя, отсутствие shell и права `/opt/studenttrack`.
5. Показать установленные Docker/Compose: `docker --version`, `docker compose version`,
   `systemctl is-active docker` → `active`, `docker info` → демон отвечает.
6. Повторить `terraform apply`/Ansible — идемпотентность (`changed=0`).
7. Вручную изменить управляемый параметр и повторным запуском показать восстановление.
8. Включить firewall-флаг и показать разрешённые только SSH и application port.
9. Показать, что секреты находятся только в Vault, а не в Git.
10. Показать CI-jobs `infra-check`, `terraform-check`, `ansible-deploy` и `CODEOWNERS`.

## 4. Проверка (фактические результаты)

- **Docker (роль `docker`)**: на «голой» Ubuntu один прогон плейбука без ручных
  шагов ставит Docker CE 29.10.1 + Compose 5.8.1; `systemctl is-active docker` →
  `active`, `docker info` отвечает. Раньше первый прогон падал на
  `No package matching 'docker-ce'` (не успевал apt-кэш) — добавлены
  `retries/until` на `apt update` и загрузку ключа, плюс fallback на suite `noble`,
  если для релиза Ubuntu официального репозитория ещё нет.
- **Ansible deploy** на preprod: `ok=20 changed=4 failed=0`;
  4 контейнера healthy, `/version` = `release-29`, `/health` = ok.
- **Идемпотентность** (provision-only): `changed=0`.
- **CI**: `infra-check` и `ansible-deploy` — успешно (пайплайн #48 зелёный).
