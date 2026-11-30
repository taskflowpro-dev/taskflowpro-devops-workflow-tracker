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