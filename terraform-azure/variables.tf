variable "subscription_id" {
  description = "Azure subscription ID for the deployment"
  type        = string
}

variable "location" {
  description = "Azure region for the regional workload resources"
  type        = string
  default     = "eastasia"
}

variable "resource_group_location" {
  description = "Existing resource group's metadata region; defaults to the workload region for a new deployment"
  type        = string
  default     = null
}

variable "name_prefix" {
  description = "Lowercase prefix used for Azure resource names"
  type        = string
  default     = "taskflow-azure"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,28}[a-z0-9]$", var.name_prefix))
    error_message = "Use 3 to 30 lowercase letters, digits or hyphens, starting with a letter and ending with a letter or digit."
  }
}

variable "vm_size" {
  description = "Azure VM size available in the selected region"
  type        = string
  default     = "Standard_B2ls_v2"
}

variable "admin_username" {
  description = "Linux user for SSH administration"
  type        = string
  default     = "taskflowadmin"
}

variable "ssh_public_key_path" {
  description = "Path to an OpenSSH public key file for the VM administrator"
  type        = string

  validation {
    condition     = can(regex("^(ssh-ed25519|ssh-rsa) [A-Za-z0-9+/=]+( [^\r\n]+)?$", trimspace(file(pathexpand(var.ssh_public_key_path)))))
    error_message = "Provide a readable OpenSSH Ed25519 or RSA public key file."
  }
}

variable "admin_source_cidrs" {
  description = "Approved public IPv4 CIDRs that can connect to SSH"
  type        = list(string)

  validation {
    condition = length(var.admin_source_cidrs) > 0 && alltrue([
      for cidr in var.admin_source_cidrs : can(cidrnetmask(cidr)) && try(tonumber(split("/", cidr)[1]) > 0, false)
    ])
    error_message = "Provide at least one valid IPv4 CIDR. A prefix length of zero is not allowed. Use /32 for an individual address."
  }
}

variable "data_disk_size_gb" {
  description = "Size in GiB of the dedicated managed disk for PostgreSQL data"
  type        = number
  default     = 32

  validation {
    condition     = var.data_disk_size_gb >= 32 && floor(var.data_disk_size_gb) == var.data_disk_size_gb
    error_message = "Choose a whole number of at least 32 GiB."
  }
}
