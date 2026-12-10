# Лабораторная работа №7 — Управление конфигурацией

Ветка реализации: `feature/lab7-multi-vm`.

## 1. Что сделано

### 1.1 Ansible — управление конфигурацией

Playbook разделён на **10 переиспользуемых ролей** и **4 play** по группам хостов:

| Play | Хосты | Роли |
|---|---|---|
| GitLab (control plane) | `gitlab` | `common → users → docker → gitlab` |
| Registry | `registry` | `common → users → docker → registry` |
| Runner | `runner` | `common → users → docker → runner` |
| Preprod (цель CD) | `app` | `common → users → docker → firewall → studenttrack → smoke_check` |

Плюс отдельный `bootstrap.yml` с ролью `gitlab_bootstrap` — создаёт проект и
токены при первичной настройке GitLab (не входит в `site.yml` осознанно).

В репозитории:

- inventory `dev` и `preproduction` (разделение параметров по окружениям);
- общие и окруженческие переменные **без секретов** (`group_vars/all.yml`, `inventory/<env>/group_vars/*`);
- секреты только в Ansible Vault (`ansible/group_vars/secrets.yml` зашифрован);
- Jinja-шаблоны и флаги `studenttrack_deploy`, `studenttrack_run_smoke`, `studenttrack_manage_firewall`;
- коллекция `community.general` (`ansible/collections/requirements.yml`).

### 1.2 Виртуальные машины

4 VM в VirtualBox (host-only `192.168.56.0/24`):

| VM | IP | Роль |
|---|---|---|
| `lab7-gitlab` | 192.168.56.20 | GitLab CE + встроенный registry |
| `lab7-runner` | 192.168.56.21 | GitLab Runner (docker executor) |
| `lab7-registry` | 192.168.56.22 | `registry:2` (TLS + htpasswd) |
| `lab7-preprod` | 192.168.56.23 | цель CD (blue-green) |

VM создаются скриптом `scripts/vbox/create_vm.ps1` (клон «золотой базы»
`lab7-golden`, настройка netplan/hostname/sudo через `VBoxManage`).
**Terraform в ЛР7 не используется** — см. раздел 5.

### 1.3 Непрерывная интеграция

| Job | Что делает |
|---|---|
| `infra-check` | статическая проверка контракта Ansible (`scripts/ansible_check.py`): роли подключены, секретов нет, лишние порты не публикуются |
| `ansible-deploy` | по тегу `release-*`: провижининг + деплой + smoke на preprod (`--limit app`) |

## 2. Как запускать

Создать VM (если их нет):

```powershell
cd C:\Users\User\Desktop\DEVOPS\diary
pwsh scripts/vbox/create_vm.ps1 -TargetVm lab7-gitlab  -StaticIp 192.168.56.20 -NatPort 2230 -MemoryMb 8192 -CpuCount 4
pwsh scripts/vbox/create_vm.ps1 -TargetVm lab7-runner  -StaticIp 192.168.56.21 -NatPort 2232 -MemoryMb 6144 -CpuCount 4
pwsh scripts/vbox/create_vm.ps1 -TargetVm lab7-registry -StaticIp 192.168.56.22 -NatPort 2231 -MemoryMb 1024 -CpuCount 1
pwsh scripts/vbox/create_vm.ps1 -TargetVm lab7-preprod -StaticIp 192.168.56.23 -NatPort 2233 -MemoryMb 1024 -CpuCount 1
```

Настроить (в WSL/Linux):

```bash
ansible-galaxy collection install -r ansible/collections/requirements.yml
ansible-playbook -i ansible/inventory/preproduction ansible/site.yml \
  --vault-password-file ansible/.vault_pass
```

Деплой приложения:

```bash
ansible-playbook -i ansible/inventory/preproduction ansible/site.yml \
  --limit app \
  --vault-password-file ansible/.vault_pass \
  --extra-vars "studenttrack_deploy=true studenttrack_run_smoke=true studenttrack_image_tag=release-18 studenttrack_app_version=release-18"
```

Повторный запуск должен быть идемпотентным: `changed=0`.

## 3. Что показать на защите

1. Показать 4 play и 10 ролей, объяснить границы ответственности.
2. Показать `ansible/site.yml` и порядок ролей.
3. Показать `scripts/vbox/create_vm.ps1` — создание VM скриптом.
4. На VM показать системного пользователя `studenttrack` (nologin) и права `/opt/studenttrack`.
5. Показать Docker/Compose и отсутствие опубликованного порта PostgreSQL.
6. Повторить Ansible — идемпотентность (`changed=0`).
7. Вручную изменить управляемый параметр и повторным запуском показать восстановление.
8. Включить firewall-флаг и показать разрешённые только SSH и application port.
9. Показать, что секреты только в Vault, а не в Git.
10. Показать CI-jobs `infra-check`, `ansible-deploy` и `CODEOWNERS`.

## 4. Проверка (фактические результаты)

- Пайплайн на стенде: зелёный (**#48**, тег `release-29`, коммит `5f18f12`).
- Ansible deploy в CI (`--limit app`, `studenttrack_deploy=true`):
  `preprod-vm : ok=20 changed=4 unreachable=0 failed=0 skipped=5`.
- `/health` → `{"status":"ok"}`, `/version` → тег релиза.
- 3 контейнера на preprod — `healthy`; blue-green переключён.

## 5. Почему в проекте нет Terraform

Единственный VirtualBox-провайдер (`terra-farm/virtualbox`) — alpha и
несовместим с VirtualBox 7.2. Вариант «Terraform + `local-exec` + `VBoxManage`» —
не IaC, а обёртка над скриптом: нет реального ресурса в state, нет провайдера,
в CI не запускается. Поэтому Terraform не используется, а VM создаются скриптом.
IaC-часть ЛР7 реализована на Ansible: декларативные роли, идемпотентность,
Vault, инвентари и проверка в CI.
