output "network_name" {
  description = "TaskFlow Docker network"
  value       = docker_network.taskflow_network.name
}

output "database_volume" {
  description = "PostgreSQL persistent volume"
  value       = docker_volume.postgres_data.name
}