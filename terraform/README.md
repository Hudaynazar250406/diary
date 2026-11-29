# Terraform: автоматическое создание VM (ЛР7)

Terraform создаёт рабочую предэксплуатационную VM в VirtualBox **полностью
автоматически**: `terraform apply` клонирует базовую VM (`app-server`) и сам
настраивает её — netplan, hostname, passwordless sudo, очистка унаследованного
релиза. Ручных действий нет.

## Как это работает

- `main.tf` — ресурс `terraform_data` + `local-exec`, вызывающий `create_vm.ps1`
  через `pwsh` (PowerShell 7).
- `create_vm.ps1` — клонирует базовую VM, поднимает клон через NAT, переводит
  на статический IP, чистит унаследованный релиз. Скрипт идемпотентен:
  повторный запуск использует уже созданную VM.

Провайдер `terra-farm/virtualbox` (единственная версия — alpha) несовместим с
VirtualBox 7.2, поэтому используется `local-exec` + `VBoxManage`.

## Разделение ответственности

| Инструмент | Что делает |
|---|---|
| **Terraform** (`terraform/`) | создаёт/удаляет VM и сетевые адаптеры |
| **Ansible** (`../ansible/`) | настраивает ОС и разворачивает приложение |

## Запуск

```bash
terraform init
terraform fmt -check
terraform validate
terraform apply      # создаёт VM автоматически
terraform destroy    # удаляет VM
```

## Проверка в CI

Job `terraform-check` (стадия `lint`) выполняет `terraform fmt -check` и
`terraform validate`.

## Переменные

| Переменная | По умолчанию | Назначение |
|---|---|---|
| `source_vm` | `app-server` | базовая VM для клонирования |
| `vm_name` | `preprod-tf` | имя создаваемой VM |
| `static_ip` | `192.168.56.12` | статический host-only IP |
| `nat_port` | `2227` | порт NAT для первоначального подключения |
| `ssh_key` | `C:/Users/User/.ssh/studenttrack-preprod/ci_deploy_ed25519` | SSH-ключ для bootstrap |

## Зависимости

- `VBoxManage` (VirtualBox 7.x) на хосте;
- Windows + PowerShell 7 (`pwsh`);
- базовая VM `app-server` с Docker и deploy-ключом.
