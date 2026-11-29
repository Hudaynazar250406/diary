variable "vm_name" {
  description = "Базовое имя предэксплуатационной VM"
  type        = string
  default     = "preprod"
}

variable "vm_count" {
  description = "Количество VM (обычно одна)"
  type        = number
  default     = 1
}

variable "box_url" {
  description = "URL или локальный путь к базовому образу (Vagrant box / .box)"
  type        = string
  default     = "https://app.vagrantup.com/ubuntu/boxes/22.04"
}

variable "cpus" {
  description = "Количество vCPU"
  type        = number
  default     = 2
}

variable "memory_mb" {
  description = "Объём RAM в МБ"
  type        = number
  default     = 2048
}

variable "hostonly_interface" {
  description = "Имя host-only адаптера VirtualBox на хосте"
  type        = string
  default     = "VirtualBox Host-Only Ethernet Adapter"
}
