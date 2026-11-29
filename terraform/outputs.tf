output "vm_names" {
  description = "Имена созданных VM"
  value       = virtualbox_vm.preprod[*].name
}

output "vm_status" {
  description = "Текущий статус VM (running/poweredoff)"
  value       = virtualbox_vm.preprod[*].status
}
