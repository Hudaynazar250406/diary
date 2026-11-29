# Terraform: предэксплуатационная VM (ЛР7)

Terraform создаёт инфраструктуру (VM в VirtualBox), Ansible (`../ansible/`)
настраивает ОС и разворачивает приложение.

## Разделение ответственности

| Инструмент | Что делает |
|---|---|
| **Terraform** (`terraform/`) | создаёт/удаляет VM, сетевые адаптеры (host-only + NAT) |
| **Ansible** (`ansible/`) | пакеты, Docker, пользователи, firewall, шаблоны, deploy, smoke |

## Запуск

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # при необходимости

terraform init
terraform fmt -check
terraform validate
terraform plan
terraform apply        # создаёт VM
```

Провайдер `terra-farm/virtualbox` доступен только в alpha-версиях
(`0.2.2-alpha.1`), версия зафиксирована в `main.tf`.

## Проверка в CI

Job `terraform-check` (стадия `lint`) выполняет `terraform fmt -check` и
`terraform validate` — конфигурация проверяется в каждом пайплайне.

## Переменные

| Переменная | По умолчанию | Назначение |
|---|---|---|
| `vm_name` | `preprod` | базовое имя VM |
| `vm_count` | `1` | число VM |
| `box_url` | Ubuntu 22.04 box | базовый образ |
| `cpus` | `2` | vCPU |
| `memory_mb` | `2048` | RAM |
| `hostonly_interface` | `VirtualBox Host-Only Ethernet Adapter` | host-only адаптер |
