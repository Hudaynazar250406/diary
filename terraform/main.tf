# Terraform: создание предэксплуатационной VM в VirtualBox.
#
# Провайдер terra-farm/virtualbox (alpha) несовместим с VirtualBox 7.2,
# поэтому VM создаётся через local-exec + VBoxManage (тот же способ, что
# используется вручную). Скрипт create_vm.ps1 клонирует базовую VM и сам
# настраивает её (netplan, hostname, sudo) — без ручных действий.
#
# Используется встроенный ресурс terraform_data (Terraform >= 1.4),
# поэтому init не требует загрузки провайдеров.
#
# Разделение ответственности:
#   - Terraform создаёт/удаляет инфраструктуру (VM);
#   - Ansible (../ansible/) настраивает приложение.

terraform {
  required_version = ">= 1.4"
}

resource "terraform_data" "preprod_vm" {
  triggers_replace = {
    target_vm = var.vm_name
    static_ip = var.static_ip
  }

  provisioner "local-exec" {
    # pwsh (7) корректно парсит скрипт; VBoxManage и 127.0.0.1 (NAT)
    # доступны только с хоста, поэтому путь конвертируется из WSL в Windows.
    command = "pwsh -NoProfile -ExecutionPolicy Bypass -File \"$(wslpath -w ${path.module}/create_vm.ps1)\" -SourceVm '${var.source_vm}' -TargetVm '${var.vm_name}' -StaticIp '${var.static_ip}' -NatPort ${var.nat_port} -SshKey '${var.ssh_key}'"
  }

  provisioner "local-exec" {
    when    = destroy
    command = "powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \"& 'C:\\Program Files\\Oracle\\VirtualBox\\VBoxManage.exe' controlvm '${self.triggers_replace.target_vm}' poweroff; Start-Sleep 3; & 'C:\\Program Files\\Oracle\\VirtualBox\\VBoxManage.exe' unregistervm '${self.triggers_replace.target_vm}' --delete\""
  }
}
