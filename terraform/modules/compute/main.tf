data "archive_file" "booking_api" {
  type        = "zip"
  source_dir  = "${var.lambdas_root}/booking_api"
  output_path = "${path.module}/.build/booking_api.zip"
}

data "archive_file" "ticket_worker" {
  type        = "zip"
  source_dir  = "${var.lambdas_root}/ticket_worker"
  output_path = "${path.module}/.build/ticket_worker.zip"
}

data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

# --- CloudWatch Log Groups (explicit retention to control cost) ---

resource "aws_cloudwatch_log_group" "booking_api" {
  name              = "/aws/lambda/${var.name_prefix}-booking-api"
  retention_in_days = var.log_retention_days
}

resource "aws_cloudwatch_log_group" "ticket_worker" {
  name              = "/aws/lambda/${var.name_prefix}-ticket-worker"
  retention_in_days = var.log_retention_days
}

# --- Booking API Lambda IAM (Least Privilege) ---

resource "aws_iam_role" "booking_api" {
  name               = "${var.name_prefix}-booking-api-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "booking_api" {
  statement {
    sid    = "WriteOwnLogs"
    effect = "Allow"
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]
    resources = ["${aws_cloudwatch_log_group.booking_api.arn}:*"]
  }

  statement {
    sid    = "DynamoDBBookingTransactions"
    effect = "Allow"
    actions = [
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:Scan",
      "dynamodb:Query",
      "dynamodb:UpdateItem",
    ]
    resources = [
      var.events_table_arn,
      var.bookings_table_arn,
      "${var.bookings_table_arn}/index/*",
    ]
  }

  statement {
    sid       = "PublishBookingDomainEvents"
    effect    = "Allow"
    actions   = ["events:PutEvents"]
    resources = [var.event_bus_arn]
  }
}

resource "aws_iam_role_policy" "booking_api" {
  name   = "${var.name_prefix}-booking-api-policy"
  role   = aws_iam_role.booking_api.id
  policy = data.aws_iam_policy_document.booking_api.json
}

# --- Ticket Worker Lambda IAM (Least Privilege) ---

resource "aws_iam_role" "ticket_worker" {
  name               = "${var.name_prefix}-ticket-worker-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "ticket_worker" {
  statement {
    sid    = "WriteOwnLogs"
    effect = "Allow"
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]
    resources = ["${aws_cloudwatch_log_group.ticket_worker.arn}:*"]
  }

  statement {
    sid    = "PollBookingQueue"
    effect = "Allow"
    actions = [
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
    ]
    resources = [var.booking_queue_arn]
  }

  statement {
    sid    = "UpdateBookingConfirmation"
    effect = "Allow"
    actions = [
      "dynamodb:UpdateItem",
      "dynamodb:GetItem",
    ]
    resources = [var.bookings_table_arn]
  }

  statement {
    sid       = "ArchiveReceiptToS3"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["${var.receipts_bucket_arn}/receipts/*"]
  }

  statement {
    sid       = "PublishTicketConfirmation"
    effect    = "Allow"
    actions   = ["sns:Publish"]
    resources = [var.notifications_topic_arn]
  }
}

resource "aws_iam_role_policy" "ticket_worker" {
  name   = "${var.name_prefix}-ticket-worker-policy"
  role   = aws_iam_role.ticket_worker.id
  policy = data.aws_iam_policy_document.ticket_worker.json
}

# --- Lambda Functions (Graviton2 ARM64) ---

resource "aws_lambda_function" "booking_api" {
  function_name                  = "${var.name_prefix}-booking-api"
  role                           = aws_iam_role.booking_api.arn
  handler                        = "handler.lambda_handler"
  runtime                        = "python3.12"
  architectures                  = ["arm64"]
  filename                       = data.archive_file.booking_api.output_path
  source_code_hash               = data.archive_file.booking_api.output_base64sha256
  memory_size                    = var.lambda_memory_mb
  timeout                        = var.lambda_timeout_seconds
  reserved_concurrent_executions = var.api_reserved_concurrency

  environment {
    variables = {
      EVENTS_TABLE   = var.events_table_name
      BOOKINGS_TABLE = var.bookings_table_name
      EVENT_BUS_NAME = var.event_bus_name
      APP_REGION     = var.aws_region
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.booking_api,
    aws_iam_role_policy.booking_api,
  ]
}

resource "aws_lambda_function" "ticket_worker" {
  function_name                  = "${var.name_prefix}-ticket-worker"
  role                           = aws_iam_role.ticket_worker.arn
  handler                        = "handler.lambda_handler"
  runtime                        = "python3.12"
  architectures                  = ["arm64"]
  filename                       = data.archive_file.ticket_worker.output_path
  source_code_hash               = data.archive_file.ticket_worker.output_base64sha256
  memory_size                    = var.lambda_memory_mb
  timeout                        = var.lambda_timeout_seconds
  reserved_concurrent_executions = var.worker_reserved_concurrency

  environment {
    variables = {
      BOOKINGS_TABLE  = var.bookings_table_name
      RECEIPTS_BUCKET = var.receipts_bucket_name
      SNS_TOPIC_ARN   = var.notifications_topic_arn
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.ticket_worker,
    aws_iam_role_policy.ticket_worker,
  ]
}

resource "aws_lambda_event_source_mapping" "sqs_to_worker" {
  event_source_arn                   = var.booking_queue_arn
  function_name                      = aws_lambda_function.ticket_worker.arn
  batch_size                         = var.sqs_batch_size
  maximum_batching_window_in_seconds = 2
  function_response_types            = ["ReportBatchItemFailures"]
}
