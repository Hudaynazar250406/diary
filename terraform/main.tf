# Terraform: создание 4 VM для «правильной» архитектуры ЛР7
# (GitLab-VM + runner-VM + registry-VM + preprod-VM).
#
# VM создаются через local-exec + VBoxManage (провайдер terra-farm/virtualbox
# несовместим с VirtualBox 7.2). Скрипт create_vm.ps1 сначала делает
# «золотую базу» (клон app-server), затем клонирует её для каждой VM.
#
# Кроссплатформенность: local-exec вызывает pwsh с ОТНОСИТЕЛЬНЫМ путём
# (`create_vm.ps1`). Terraform выполняет provisioner в каталоге модуля, и
# WSL при запуске Windows-бинарника транслирует cwd в Windows-путь — поэтому
# ни $(wslpath), ни abspath-нормализация не нужны; работает и из WSL, и из Windows.

terraform {
  required_version = ">= 1.4"
}

locals {
  # ip       — host-only адрес;
  # ram      — память VM (МБ); по регламенту GitLab 6 ГБ, runner 4 ГБ;
  # nat_port — порт NAT для первоначального подключения.
  vms = {
    gitlab   = { ip = "192.168.56.20", ram = 6144, nat_port = 2230 }
    registry = { ip = "192.168.56.22", ram = 1024, nat_port = 2231 }
    runner   = { ip = "192.168.56.21", ram = 4096, nat_port = 2232 }
    preprod  = { ip = "192.168.56.23", ram = 1024, nat_port = 2233 }
  }
}

resource "terraform_data" "vm" {
  for_each = local.vms

  triggers_replace = {
    vm_name   = "lab7-${each.key}"
    static_ip = each.value.ip
  }

  provisioner "local-exec" {
    command = "pwsh -NoProfile -ExecutionPolicy Bypass -File \"create_vm.ps1\" -TargetVm 'lab7-${each.key}' -StaticIp '${each.value.ip}' -NatPort ${each.value.nat_port} -MemoryMb ${each.value.ram} -SshKey '${var.ssh_key}'"
  }

  provisioner "local-exec" {
    when    = destroy
    command = "pwsh -NoProfile -ExecutionPolicy Bypass -Command \"& 'C:\\Program Files\\Oracle\\VirtualBox\\VBoxManage.exe' controlvm '${self.triggers_replace.vm_name}' poweroff 2>\\$null; Start-Sleep 3; & 'C:\\Program Files\\Oracle\\VirtualBox\\VBoxManage.exe' unregistervm '${self.triggers_replace.vm_name}' --delete 2>\\$null\""
  }
}
