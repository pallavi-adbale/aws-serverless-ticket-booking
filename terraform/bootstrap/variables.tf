variable "aws_region" {
  description = "AWS region for the Terraform remote state bucket."
  type        = string
  default     = "us-east-2"
}

variable "project_name" {
  description = "Short project prefix used in resource names."
  type        = string
  default     = "ticket-booking"
}

variable "state_force_destroy" {
  description = "Allow destroying the state bucket in lab environments (keep false in production)."
  type        = bool
  default     = false
}
