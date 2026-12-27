variable "name_prefix" {
  type = string
}

variable "booking_api_function_name" {
  type = string
}

variable "booking_api_invoke_arn" {
  type = string
}

variable "log_retention_days" {
  type    = number
  default = 14
}

variable "cors_allow_origins" {
  type    = list(string)
  default = ["*"]
}

variable "api_throttling_burst_limit" {
  type    = number
  default = 50
}

variable "api_throttling_rate_limit" {
  type    = number
  default = 25
}

variable "enable_auth" {
  type    = bool
  default = false
}

variable "cognito_issuer_url" {
  type    = string
  default = ""
}

variable "cognito_client_id" {
  type    = string
  default = ""
}
