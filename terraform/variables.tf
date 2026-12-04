variable "project_name" {
  description = "Name of the project"
  type        = string
  default     = "taskflow-terraform"
}

variable "docker_host" {
  description = "Docker Engine connection"
  type        = string
  default     = "npipe:////./pipe/docker_engine"
}

variable "db_name" {
  type    = string
  default = "taskflow_db"
}

variable "db_username" {
  type    = string
  default = "taskflow_app"
}

variable "db_password" {
  type      = string
  sensitive = true
}

variable "backend_image" {
  description = "TaskFlow backend Docker image"
  type        = string
  default     = "hirukshanan/taskflow-backend:latest"
}

variable "backend_port" {
  description = "Backend host port"
  type        = number
  default     = 8081
}

variable "jwt_secret" {
  description = "JWT authentication secret"
  type        = string
  sensitive   = true
}

variable "frontend_origin" {
  description = "Allowed frontend origin"
  type        = string
  default     = "http://localhost:3000"
}

variable "frontend_image" {
  description = "TaskFlow frontend Docker image built with the browser-accessible backend API URL"
  type        = string
  default     = "hirukshanan/taskflow-frontend:latest"
}

variable "frontend_port" {
  description = "Frontend host port; frontend_origin must match the published browser URL"
  type        = number
  default     = 3000

  validation {
    condition     = var.frontend_port >= 1 && var.frontend_port <= 65535 && floor(var.frontend_port) == var.frontend_port
    error_message = "The frontend port must be a whole number between 1 and 65535."
  }
}
