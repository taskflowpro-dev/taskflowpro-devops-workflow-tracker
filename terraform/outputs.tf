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

output "backend_container" {
  value = docker_container.backend.name
}

output "backend_url" {
  value = "http://localhost:${var.backend_port}"
}

output "backend_health_url" {
  value = "http://localhost:${var.backend_port}/actuator/health"
}

output "frontend_container" {
  description = "TaskFlow frontend container name"
  value       = docker_container.frontend.name
}

output "frontend_url" {
  description = "TaskFlow frontend application URL"
  value       = "http://localhost:${var.frontend_port}"
}
