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