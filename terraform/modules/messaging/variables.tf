variable "name_prefix" {
  type = string
}

variable "account_id" {
  type = string
}

variable "sqs_max_receive_count" {
  type    = number
  default = 3
}

variable "worker_visibility_buffer" {
  type    = number
  default = 90
}

variable "notification_email" {
  type    = string
  default = ""
}

variable "alert_email" {
  type    = string
  default = ""
}

variable "log_retention_days" {
  type    = number
  default = 14
}

variable "event_archive_retention_days" {
  type    = number
  default = 7
}
