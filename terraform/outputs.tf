output "vm_name" {
  description = "Имя созданной VM"
  value       = var.vm_name
}

output "vm_ip" {
  description = "Host-only IP созданной VM (для Ansible-инвентаря)"
  value       = var.static_ip
}
