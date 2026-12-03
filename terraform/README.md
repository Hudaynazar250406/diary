# Terraform: 4 VM для «правильной» архитектуры ЛР7

Terraform создаёт **4 VM** в VirtualBox (GitLab-VM + runner-VM + registry-VM +
preprod-VM). VM создаются через `local-exec` + VBoxManage: сначала делается
«золотая база» (клон `app-server`), затем она клонируется для каждой VM.

## VM

| VM | IP | Роль |
|---|---|---|
| `lab7-gitlab` | 192.168.56.20 | GitLab CE + Container Registry |
| `lab7-runner` | 192.168.56.21 | GitLab Runner (docker executor) |
| `lab7-registry` | 192.168.56.22 | registry:2 (TLS + htpasswd) |
| `lab7-preprod` | 192.168.56.23 | цель CD (deploy + smoke) |

## Запуск

```bash
cd terraform
terraform init
terraform fmt -check
terraform validate
terraform apply      # создаёт 4 VM
terraform destroy    # удаляет их
```

## Как устроено

- `main.tf` — `terraform_data` + `local-exec` (for_each по 4 VM);
- `create_vm.ps1` — «золотая база» из `app-server`, клонирование, настройка
  памяти/netplan/hostname/passwordless-sudo;
- скрипт идемпотентен: повторный запуск использует уже созданные VM.

## Проверка в CI

Job `terraform-check` выполняет `terraform fmt -check` + `terraform validate`.

## Дальше

После `terraform apply` — настроить VM через Ansible:
`ansible-playbook -i ansible/inventory/preproduction ansible/site.yml`.
