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
  # ram/cpus — ресурсы VM (МБ / vCPU). Значения отражают фактическую раскладку:
  #            GitLab 8 ГБ + 4 vCPU (тяжёлый omnibus, иначе API уходил в 502),
  #            runner 6 ГБ + 4 vCPU (DinD + сборка образа);
  # nat_port — порт NAT для первоначального подключения.
  vms = {
    # GitLab: 8 ГБ — при 6 ГБ omnibus (puma + sidekiq + postgres + gitaly)
    # уходил в 502/timeout под нагрузкой CI. Конфиг puma/sidekiq и отключение
    # мониторинга заданы в ansible/roles/gitlab/templates/docker-compose.gitlab.yml.j2.
    gitlab   = { ip = "192.168.56.20", ram = 8192, cpus = 4, nat_port = 2230 }
    registry = { ip = "192.168.56.22", ram = 1024, cpus = 1, nat_port = 2231 }
    runner   = { ip = "192.168.56.21", ram = 6144, cpus = 4, nat_port = 2232 }
    preprod  = { ip = "192.168.56.23", ram = 1024, cpus = 1, nat_port = 2233 }
  }
}

resource "terraform_data" "vm" {
  for_each = local.vms

  triggers_replace = {
    vm_name   = "lab7-${each.key}"
    static_ip = each.value.ip
  }

  provisioner "local-exec" {
    command = "pwsh -NoProfile -ExecutionPolicy Bypass -File \"create_vm.ps1\" -TargetVm 'lab7-${each.key}' -StaticIp '${each.value.ip}' -NatPort ${each.value.nat_port} -MemoryMb ${each.value.ram} -CpuCount ${each.value.cpus} -SshKey '${var.ssh_key}'"
  }

  provisioner "local-exec" {
    when    = destroy
    command = "pwsh -NoProfile -ExecutionPolicy Bypass -Command \"& 'C:\\Program Files\\Oracle\\VirtualBox\\VBoxManage.exe' controlvm '${self.triggers_replace.vm_name}' poweroff 2>\\$null; Start-Sleep 3; & 'C:\\Program Files\\Oracle\\VirtualBox\\VBoxManage.exe' unregistervm '${self.triggers_replace.vm_name}' --delete 2>\\$null\""
  }
}
