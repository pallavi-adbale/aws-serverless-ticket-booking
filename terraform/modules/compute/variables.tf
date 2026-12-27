variable "name_prefix" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "account_id" {
  type = string
}

variable "lambdas_root" {
  type = string
}

variable "events_table_name" {
  type = string
}

variable "events_table_arn" {
  type = string
}

variable "bookings_table_name" {
  type = string
}

variable "bookings_table_arn" {
  type = string
}

variable "receipts_bucket_name" {
  type = string
}

variable "receipts_bucket_arn" {
  type = string
}

variable "booking_queue_arn" {
  type = string
}

variable "event_bus_name" {
  type = string
}

variable "event_bus_arn" {
  type = string
}

variable "notifications_topic_arn" {
  type = string
}

variable "log_retention_days" {
  type    = number
  default = 14
}

variable "lambda_memory_mb" {
  type    = number
  default = 256
}

variable "lambda_timeout_seconds" {
  type    = number
  default = 15
}

variable "api_reserved_concurrency" {
  type    = number
  default = null
}

variable "worker_reserved_concurrency" {
  type    = number
  default = null
}

variable "sqs_batch_size" {
  type    = number
  default = 5
}
