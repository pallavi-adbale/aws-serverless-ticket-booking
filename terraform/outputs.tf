output "api_url" {
  description = "Base HTTPS invoke URL for the Ticket Booking HTTP API and Web UI."
  value       = module.api.api_url
}

output "health_check_url" {
  description = "Health check endpoint URL."
  value       = "${module.api.api_url}/health"
}

output "events_table_name" {
  description = "DynamoDB events table name."
  value       = module.data.events_table_name
}

output "bookings_table_name" {
  description = "DynamoDB bookings table name."
  value       = module.data.bookings_table_name
}

output "receipts_bucket_name" {
  description = "S3 bucket storing encrypted JSON ticket receipts."
  value       = module.data.receipts_bucket_name
}

output "booking_queue_url" {
  description = "SQS main booking events queue URL."
  value       = module.messaging.booking_queue_url
}

output "event_bus_name" {
  description = "Amazon EventBridge custom event bus name."
  value       = module.messaging.event_bus_name
}

output "event_bus_arn" {
  description = "Amazon EventBridge custom event bus ARN."
  value       = module.messaging.event_bus_arn
}

output "dlq_url" {
  description = "SQS Dead-Letter Queue URL for failed booking messages."
  value       = module.messaging.dlq_url
}

output "notifications_topic_arn" {
  description = "SNS topic ARN for ticket confirmation notifications."
  value       = module.messaging.notifications_topic_arn
}

output "alerts_topic_arn" {
  description = "SNS topic ARN for CloudWatch operational alarms."
  value       = module.messaging.alerts_topic_arn
}

output "booking_api_function_name" {
  description = "Booking API Lambda function name."
  value       = module.compute.booking_api_function_name
}

output "ticket_worker_function_name" {
  description = "Ticket Worker Lambda function name."
  value       = module.compute.ticket_worker_function_name
}

output "dashboard_name" {
  description = "CloudWatch dashboard name (null if disabled)."
  value       = module.observability.dashboard_name
}

output "cognito_user_pool_id" {
  description = "Cognito User Pool ID for JWT authentication (null when enable_auth=false)."
  value       = module.auth.user_pool_id
}

output "cognito_client_id" {
  description = "Cognito App Client ID (null when enable_auth=false)."
  value       = module.auth.client_id
}
