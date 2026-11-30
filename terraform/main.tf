resource "docker_network" "taskflow_network" {
  name   = "${var.project_name}-network"
  driver = "bridge"
}

resource "docker_volume" "postgres_data" {
  name = "${var.project_name}-postgres-data"
}

resource "docker_image" "postgres" {
  name         = "postgres:17-alpine"
  keep_locally = true
}

resource "docker_container" "database" {
  name    = "${var.project_name}-database"
  image   = docker_image.postgres.image_id
  restart = "unless-stopped"

  env = [
    "POSTGRES_DB=${var.db_name}",
    "POSTGRES_USER=${var.db_username}",
    "POSTGRES_PASSWORD=${var.db_password}"
  ]

  networks_advanced {
    name    = docker_network.taskflow_network.name
    aliases = ["db"]
  }

  volumes {
    volume_name    = docker_volume.postgres_data.name
    container_path = "/var/lib/postgresql/data"
  }

  healthcheck {
    test = [
      "CMD-SHELL",
      "pg_isready -h 127.0.0.1 -U $POSTGRES_USER -d $POSTGRES_DB"
    ]

    interval     = "5s"
    timeout      = "5s"
    retries      = 10
    start_period = "10s"
  }

  wait         = true
  wait_timeout = 120
}