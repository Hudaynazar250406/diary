variable "ssh_key" {
  description = "Приватный SSH-ключ (Windows-путь) для bootstrap"
  type        = string
  default     = "C:/Users/User/.ssh/studenttrack-preprod/ci_deploy_ed25519"
}
