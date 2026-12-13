variable "ssh_key" {
  description = "Приватный SSH-ключ (Windows-путь) для bootstrap"
  type        = string
  default     = "C:/Users/User/.ssh/studenttrack-preprod/ci_deploy_ed25519"
}

variable "probe_enabled" {
  description = "Создать демонстрационную VM lab7-probe (192.168.56.99) для показа пересоздания"
  type        = bool
  default     = false
}
