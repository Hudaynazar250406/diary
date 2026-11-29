# Terraform: создание предэксплуатационной VM в VirtualBox.
#
# Разделение ответственности:
#   - Terraform создаёт/удаляет инфраструктуру (VM, сетевые адаптеры);
#   - Ansible (см. ../ansible/) настраивает ОС и разворачивает приложение.
#
# Провайдер terra-farm/virtualbox доступен только в alpha-версиях,
# поэтому версия зафиксирована явно.

terraform {
  required_version = ">= 1.5"
  required_providers {
    virtualbox = {
      source  = "terra-farm/virtualbox"
      version = "0.2.2-alpha.1"
    }
  }
}

provider "virtualbox" {
  # Провайдер использует бинарь VBoxManage с хоста. На Windows путь к нему
  # можно задать переменной окружения VBOX_MSI_INSTALL_PATH.
}

resource "virtualbox_vm" "preprod" {
  count  = var.vm_count
  name   = "${var.vm_name}-${count.index + 1}"
  image  = var.box_url
  cpus   = var.cpus
  memory = "${var.memory_mb} mib"

  # Управляющий интерфейс (host-only) — по нему работает SSH и Ansible.
  network_adapter {
    type           = "hostonly"
    host_interface = var.hostonly_interface
  }

  # Второй адаптер — NAT (доступ в интернет для установки пакетов/образов).
  network_adapter {
    type = "nat"
  }
}
