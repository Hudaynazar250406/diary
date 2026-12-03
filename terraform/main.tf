# Terraform: создание 4 VM для правильной архитектуры ЛР7
# (GitLab-VM + runner-VM + registry-VM + preprod-VM).
#
# VM создаются через local-exec + VBoxManage (провайдер terra-farm/virtualbox
# несовместим с VirtualBox 7.2). Скрипт create_vm.ps1 сначала делает
# «золотую базу» (клон app-server), затем клонирует её для каждой VM.

terraform {
  required_version = ">= 1.4"
}

locals {
  # ip       — host-only адрес;
  # ram      — память VM (МБ);
  # nat_port — порт NAT для первоначального подключения.
  vms = {
    gitlab   = { ip = "192.168.56.20", ram = 2048, nat_port = 2230 }
    registry = { ip = "192.168.56.22", ram = 512, nat_port = 2231 }
    runner   = { ip = "192.168.56.21", ram = 1024, nat_port = 2232 }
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
    command = "pwsh -NoProfile -ExecutionPolicy Bypass -File \"$(wslpath -w ${path.module}/create_vm.ps1)\" -TargetVm 'lab7-${each.key}' -StaticIp '${each.value.ip}' -NatPort ${each.value.nat_port} -MemoryMb ${each.value.ram} -SshKey '${var.ssh_key}'"
  }

  provisioner "local-exec" {
    when    = destroy
    command = "pwsh -NoProfile -ExecutionPolicy Bypass -Command \"& 'C:\\Program Files\\Oracle\\VirtualBox\\VBoxManage.exe' controlvm '${self.triggers_replace.vm_name}' poweroff 2>\\$null; Start-Sleep 3; & 'C:\\Program Files\\Oracle\\VirtualBox\\VBoxManage.exe' unregistervm '${self.triggers_replace.vm_name}' --delete 2>\\$null\""
  }
}
