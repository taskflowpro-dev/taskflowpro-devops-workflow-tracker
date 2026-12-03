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

resource "docker_image" "backend" {
  name         = var.backend_image
  keep_locally = true
}

resource "docker_container" "backend" {
  name    = "${var.project_name}-backend"
  image   = docker_image.backend.image_id
  restart = "unless-stopped"

  env = [
    "DATABASE_URL=jdbc:postgresql://db:5432/${var.db_name}",
    "DATABASE_USERNAME=${var.db_username}",
    "DATABASE_PASSWORD=${var.db_password}",
    "JWT_SECRET=${var.jwt_secret}",
    "JWT_EXPIRATION_MS=86400000",
    "FRONTEND_ORIGIN=${var.frontend_origin}",
    "OLLAMA_BASE_URL=http://host.docker.internal:11434"
  ]

  networks_advanced {
    name    = docker_network.taskflow_network.name
    aliases = ["api"]
  }

  ports {
    internal = 8081
    external = var.backend_port
    ip       = "127.0.0.1"
  }

  healthcheck {
    test = [
      "CMD",
      "curl",
      "--fail",
      "--silent",
      "--show-error",
      "http://127.0.0.1:8081/actuator/health"
    ]

    interval     = "30s"
    timeout      = "10s"
    retries      = 3
    start_period = "30s"
  }

  wait         = true
  wait_timeout = 180

  depends_on = [
    docker_container.database
  ]
}

resource "docker_image" "frontend" {
  name         = var.frontend_image
  keep_locally = true
}

resource "docker_container" "frontend" {
  name    = "${var.project_name}-frontend"
  image   = docker_image.frontend.image_id
  restart = "unless-stopped"

  networks_advanced {
    name = docker_network.taskflow_network.name
  }

  ports {
    internal = 3000
    external = var.frontend_port
    ip       = "127.0.0.1"
  }

  healthcheck {
    test = [
      "CMD",
      "node",
      "-e",
      "fetch('http://127.0.0.1:3000').then(response => process.exit(response.ok ? 0 : 1)).catch(() => process.exit(1))"
    ]

    interval     = "10s"
    timeout      = "5s"
    retries      = 6
    start_period = "20s"
  }

  wait         = true
  wait_timeout = 120

  depends_on = [docker_container.backend]
}
