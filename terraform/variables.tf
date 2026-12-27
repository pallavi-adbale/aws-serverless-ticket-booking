variable "aws_region" {
  description = "AWS region to deploy the serverless ticket booking platform."
  type        = string
  default     = "us-east-2"
}

variable "project_name" {
  description = "Short project prefix used across resource names."
  type        = string
  default     = "ticket-booking"

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.project_name))
    error_message = "project_name must contain only lowercase letters, numbers, and hyphens."
  }
}

variable "environment" {
  description = "Deployment environment name (e.g., dev, staging, prod)."
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, staging, prod."
  }
}

variable "notification_email" {
  description = "Optional email address subscribed to the SNS ticket confirmation topic."
  type        = string
  default     = ""
}

variable "alert_email" {
  description = "Optional email address subscribed to the SNS CloudWatch ops alert topic."
  type        = string
  default     = ""
}

variable "enable_pitr" {
  description = "Enable DynamoDB Point-in-Time Recovery (recommended true for prod)."
  type        = bool
  default     = false
}

variable "enable_deletion_protection" {
  description = "Enable DynamoDB deletion protection (recommended true for prod)."
  type        = bool
  default     = false
}

variable "receipts_force_destroy" {
  description = "Allow terraform destroy to empty the S3 receipts bucket (true only for dev/lab)."
  type        = bool
  default     = true
}

variable "receipts_retention_days" {
  description = "Lifecycle expiration days for non-current receipt object versions."
  type        = number
  default     = 90
}

variable "log_retention_days" {
  description = "CloudWatch Log Group retention in days for Lambda and API Gateway logs."
  type        = number
  default     = 14
}

variable "lambda_memory_mb" {
  description = "Memory allocation in MB for Lambda functions."
  type        = number
  default     = 256
}

variable "lambda_timeout_seconds" {
  description = "Timeout in seconds for Lambda functions."
  type        = number
  default     = 15
}

variable "api_reserved_concurrency" {
  description = "Optional reserved concurrency for the Booking API Lambda (null uses unreserved pool)."
  type        = number
  default     = null
}

variable "worker_reserved_concurrency" {
  description = "Optional reserved concurrency for the Ticket Worker Lambda (null uses unreserved pool)."
  type        = number
  default     = null
}

variable "sqs_max_receive_count" {
  description = "Number of failed SQS delivery attempts before moving a message to the DLQ."
  type        = number
  default     = 3
}

variable "sqs_batch_size" {
  description = "Maximum number of SQS messages delivered to the Ticket Worker Lambda per batch."
  type        = number
  default     = 5
}

variable "api_throttling_burst_limit" {
  description = "API Gateway default route burst limit."
  type        = number
  default     = 50
}

variable "api_throttling_rate_limit" {
  description = "API Gateway default route steady-state requests per second."
  type        = number
  default     = 25
}

variable "cors_allow_origins" {
  description = "Allowed CORS origins for API Gateway HTTP API."
  type        = list(string)
  default     = ["*"]
}

variable "seed_events" {
  description = "Pre-populate initial sample events in DynamoDB via Terraform (ignores live seat drift)."
  type        = bool
  default     = true
}

variable "enable_dashboard" {
  description = "Create a CloudWatch observability dashboard."
  type        = bool
  default     = true
}

variable "lambda_error_alarm_threshold" {
  description = "Number of Lambda errors within 5 minutes that triggers a CloudWatch alarm."
  type        = number
  default     = 1
}

variable "api_5xx_alarm_threshold" {
  description = "Number of API Gateway 5xx responses within 5 minutes that triggers an alarm."
  type        = number
  default     = 3
}

variable "enable_auth" {
  description = "Enable Amazon Cognito User Pool and JWT authorization on booking routes."
  type        = bool
  default     = false
}

variable "event_archive_retention_days" {
  description = "Number of days to retain booking domain events in the EventBridge archive for replay."
  type        = number
  default     = 7
}
