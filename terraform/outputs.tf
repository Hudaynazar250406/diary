output "vm_ips" {
  description = "Host-only IP созданных VM (для Ansible-инвентаря)"
  value       = { for k, v in local.vms : k => v.ip }
}

output "vm_names" {
  description = "Имена VM"
  value       = [for k in keys(local.vms) : "lab7-${k}"]
}
