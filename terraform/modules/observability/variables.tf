variable "name_prefix" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "api_id" {
  type = string
}

variable "booking_api_function_name" {
  type = string
}

variable "ticket_worker_function_name" {
  type = string
}

variable "booking_queue_name" {
  type = string
}

variable "dlq_name" {
  type = string
}

variable "events_table_name" {
  type = string
}

variable "bookings_table_name" {
  type = string
}

variable "alerts_topic_arn" {
  type = string
}

variable "enable_dashboard" {
  type    = bool
  default = true
}

variable "lambda_error_alarm_threshold" {
  type    = number
  default = 1
}

variable "api_5xx_alarm_threshold" {
  type    = number
  default = 3
}
