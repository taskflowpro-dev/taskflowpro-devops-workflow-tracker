output "network_name" {
  description = "TaskFlow Docker network"
  value       = docker_network.taskflow_network.name
}

output "database_volume" {
  description = "PostgreSQL persistent volume"
  value       = docker_volume.postgres_data.name
}

output "database_container" {
  value = docker_container.database.name
}

output "database_url" {
  value = "jdbc:postgresql://db:5432/${var.db_name}"
}