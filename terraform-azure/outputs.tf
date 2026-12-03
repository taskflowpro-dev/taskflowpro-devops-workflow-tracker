output "resource_group_name" {
  description = "Azure resource group containing the deployment"
  value       = azurerm_resource_group.taskflow.name
}

output "vm_name" {
  description = "Azure Linux virtual machine name"
  value       = azurerm_linux_virtual_machine.app.name
}

output "public_ip_address" {
  description = "Static public IPv4 address for SSH and the future HTTPS proxy"
  value       = azurerm_public_ip.app.ip_address
}

output "ssh_target" {
  description = "User and host for SSH from an approved source address"
  value       = "${var.admin_username}@${azurerm_public_ip.app.ip_address}"
}

output "postgres_data_disk_name" {
  description = "Dedicated PostgreSQL managed disk to mount during application setup"
  value       = azurerm_managed_disk.postgres.name
}
