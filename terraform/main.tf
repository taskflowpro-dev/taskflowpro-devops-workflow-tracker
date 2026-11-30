resource "docker_network" "taskflow_network" {
  name   = "${var.project_name}-network"
  driver = "bridge"
}

resource "docker_volume" "postgres_data" {
  name = "${var.project_name}-postgres-data"
}