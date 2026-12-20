variable "name" {
  description = "Prefix for everything that is created"
  type        = string
  default     = "payments"
}

variable "region" {
  type    = string
  default = "eu-central-1"
}

variable "production" {
  description = "Production survives the loss of a data centre and can't be deleted by accident. Both cost more."
  type        = bool
  default     = false
}

variable "admin_cidrs" {
  description = "Networks that may reach the Kubernetes API, for example [\"203.0.113.7/32\"]"
  type        = list(string)

  validation {
    condition     = length(var.admin_cidrs) > 0 && !contains(var.admin_cidrs, "0.0.0.0/0")
    error_message = "Name your own networks. 0.0.0.0/0 would open the Kubernetes API to everyone."
  }
}
