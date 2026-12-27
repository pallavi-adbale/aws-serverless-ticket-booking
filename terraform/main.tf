module "data" {
  source = "./modules/data"

  name_prefix                = local.name_prefix
  receipts_bucket_name       = local.receipts_bucket_name
  enable_pitr                = var.enable_pitr
  enable_deletion_protection = var.enable_deletion_protection
  receipts_force_destroy     = var.receipts_force_destroy
  receipts_retention_days    = var.receipts_retention_days
  seed_events                = var.seed_events
}

module "messaging" {
  source = "./modules/messaging"

  name_prefix                  = local.name_prefix
  account_id                   = local.account_id
  sqs_max_receive_count        = var.sqs_max_receive_count
  worker_visibility_buffer     = var.lambda_timeout_seconds * 6
  notification_email           = var.notification_email
  alert_email                  = var.alert_email
  log_retention_days           = var.log_retention_days
  event_archive_retention_days = var.event_archive_retention_days
}

module "compute" {
  source = "./modules/compute"

  name_prefix                 = local.name_prefix
  aws_region                  = var.aws_region
  account_id                  = local.account_id
  lambdas_root                = local.lambdas_root
  events_table_name           = module.data.events_table_name
  events_table_arn            = module.data.events_table_arn
  bookings_table_name         = module.data.bookings_table_name
  bookings_table_arn          = module.data.bookings_table_arn
  receipts_bucket_name        = module.data.receipts_bucket_name
  receipts_bucket_arn         = module.data.receipts_bucket_arn
  booking_queue_arn           = module.messaging.booking_queue_arn
  event_bus_name              = module.messaging.event_bus_name
  event_bus_arn               = module.messaging.event_bus_arn
  notifications_topic_arn     = module.messaging.notifications_topic_arn
  log_retention_days          = var.log_retention_days
  lambda_memory_mb            = var.lambda_memory_mb
  lambda_timeout_seconds      = var.lambda_timeout_seconds
  api_reserved_concurrency    = var.api_reserved_concurrency
  worker_reserved_concurrency = var.worker_reserved_concurrency
  sqs_batch_size              = var.sqs_batch_size
}

module "auth" {
  source = "./modules/auth"

  name_prefix = local.name_prefix
  enable_auth = var.enable_auth
}

module "api" {
  source = "./modules/api"

  name_prefix                = local.name_prefix
  booking_api_function_name  = module.compute.booking_api_function_name
  booking_api_invoke_arn     = module.compute.booking_api_invoke_arn
  log_retention_days         = var.log_retention_days
  cors_allow_origins         = var.cors_allow_origins
  api_throttling_burst_limit = var.api_throttling_burst_limit
  api_throttling_rate_limit  = var.api_throttling_rate_limit
  enable_auth                = var.enable_auth
  cognito_issuer_url         = var.enable_auth ? "https://${module.auth.user_pool_endpoint}" : ""
  cognito_client_id          = var.enable_auth ? module.auth.client_id : ""
}

module "observability" {
  source = "./modules/observability"

  name_prefix                  = local.name_prefix
  aws_region                   = var.aws_region
  api_id                       = module.api.api_id
  booking_api_function_name    = module.compute.booking_api_function_name
  ticket_worker_function_name  = module.compute.ticket_worker_function_name
  booking_queue_name           = module.messaging.booking_queue_name
  dlq_name                     = module.messaging.dlq_name
  events_table_name            = module.data.events_table_name
  bookings_table_name          = module.data.bookings_table_name
  alerts_topic_arn             = module.messaging.alerts_topic_arn
  enable_dashboard             = var.enable_dashboard
  lambda_error_alarm_threshold = var.lambda_error_alarm_threshold
  api_5xx_alarm_threshold      = var.api_5xx_alarm_threshold
}
