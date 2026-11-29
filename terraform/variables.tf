variable "source_vm" {
  description = "Базовая VM, с которой клонируется предэксплуатационная"
  type        = string
  default     = "app-server"
}

variable "vm_name" {
  description = "Имя создаваемой VM"
  type        = string
  default     = "preprod-tf"
}

variable "static_ip" {
  description = "Статический host-only IP создаваемой VM"
  type        = string
  default     = "192.168.56.12"
}

variable "nat_port" {
  description = "Порт NAT-проброса для первого подключения (bootstrap)"
  type        = number
  default     = 2227
}

variable "ssh_key" {
  description = "Приватный SSH-ключ (Windows-путь) для подключения к клону"
  type        = string
  default     = "C:/Users/User/.ssh/studenttrack-preprod/ci_deploy_ed25519"
}
