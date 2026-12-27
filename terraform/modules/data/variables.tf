variable "name_prefix" {
  type = string
}

variable "receipts_bucket_name" {
  type = string
}

variable "enable_pitr" {
  type    = bool
  default = false
}

variable "enable_deletion_protection" {
  type    = bool
  default = false
}

variable "receipts_force_destroy" {
  type    = bool
  default = true
}

variable "receipts_retention_days" {
  type    = number
  default = 90
}

variable "seed_events" {
  type    = bool
  default = true
}
