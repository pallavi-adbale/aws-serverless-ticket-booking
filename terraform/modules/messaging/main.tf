resource "aws_sqs_queue" "dlq" {
  name                      = "${var.name_prefix}-booking-events-dlq"
  message_retention_seconds = 1209600 # 14 days
  sqs_managed_sse_enabled   = true
}

resource "aws_sqs_queue" "booking_events" {
  name                       = "${var.name_prefix}-booking-events"
  visibility_timeout_seconds = max(var.worker_visibility_buffer, 30)
  message_retention_seconds  = 345600 # 4 days
  receive_wait_time_seconds  = 10     # Long polling reduces empty receives & cost
  sqs_managed_sse_enabled    = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = var.sqs_max_receive_count
  })
}

resource "aws_sqs_queue_redrive_allow_policy" "dlq" {
  queue_url = aws_sqs_queue.dlq.id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.booking_events.arn]
  })
}

resource "aws_sns_topic" "notifications" {
  name              = "${var.name_prefix}-notifications"
  kms_master_key_id = "alias/aws/sns"
}

resource "aws_sns_topic_subscription" "notification_email" {
  count = var.notification_email != "" ? 1 : 0

  topic_arn = aws_sns_topic.notifications.arn
  protocol  = "email"
  endpoint  = var.notification_email
}

resource "aws_sns_topic" "alerts" {
  name              = "${var.name_prefix}-ops-alerts"
  kms_master_key_id = "alias/aws/sns"
}

resource "aws_sns_topic_subscription" "alert_email" {
  count = var.alert_email != "" ? 1 : 0

  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

data "aws_iam_policy_document" "alerts_cloudwatch_policy" {
  statement {
    sid     = "AllowCloudWatchAlarmsPublish"
    effect  = "Allow"
    actions = ["SNS:Publish"]

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com"]
    }

    resources = [aws_sns_topic.alerts.arn]

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceAccount"
      values   = [var.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "alerts" {
  arn    = aws_sns_topic.alerts.arn
  policy = data.aws_iam_policy_document.alerts_cloudwatch_policy.json
}

# --- Amazon EventBridge Custom Bus, Archive & Rules ---

resource "aws_cloudwatch_event_bus" "bookings" {
  name = "${var.name_prefix}-bus"
}

resource "aws_cloudwatch_event_archive" "bookings" {
  name             = "${var.name_prefix}-archive"
  event_source_arn = aws_cloudwatch_event_bus.bookings.arn
  retention_days   = var.event_archive_retention_days
}

# Rule 1: BookingCreated -> SQS Main Queue (unwraps $.detail into SQS message body)
resource "aws_cloudwatch_event_rule" "booking_created" {
  name           = "${var.name_prefix}-booking-created"
  description    = "Routes BookingCreated events to the SQS worker queue."
  event_bus_name = aws_cloudwatch_event_bus.bookings.name

  event_pattern = jsonencode({
    source      = ["ticket-booking.api"]
    detail-type = ["BookingCreated"]
  })
}

resource "aws_cloudwatch_event_target" "booking_created_to_sqs" {
  rule           = aws_cloudwatch_event_rule.booking_created.name
  event_bus_name = aws_cloudwatch_event_bus.bookings.name
  target_id      = "booking-events-sqs"
  arn            = aws_sqs_queue.booking_events.arn
  input_path     = "$.detail"
}

data "aws_iam_policy_document" "sqs_allow_eventbridge" {
  statement {
    sid     = "AllowEventBridgeSendMessage"
    effect  = "Allow"
    actions = ["sqs:SendMessage"]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    resources = [aws_sqs_queue.booking_events.arn]

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_event_rule.booking_created.arn]
    }
  }
}

resource "aws_sqs_queue_policy" "booking_events" {
  queue_url = aws_sqs_queue.booking_events.id
  policy    = data.aws_iam_policy_document.sqs_allow_eventbridge.json
}

# Rule 2: BookingCancelled -> CloudWatch Logs Audit Stream
resource "aws_cloudwatch_log_group" "cancelled_events" {
  name              = "/aws/events/${var.name_prefix}-cancelled"
  retention_in_days = var.log_retention_days
}

data "aws_iam_policy_document" "eventbridge_logs_policy" {
  statement {
    sid    = "AllowEventBridgeWriteLogs"
    effect = "Allow"
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com", "delivery.logs.amazonaws.com"]
    }

    resources = ["${aws_cloudwatch_log_group.cancelled_events.arn}:*"]

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_id]
    }
  }
}

resource "aws_cloudwatch_log_resource_policy" "eventbridge_cancelled" {
  policy_name     = "${var.name_prefix}-eventbridge-cancelled-logs"
  policy_document = data.aws_iam_policy_document.eventbridge_logs_policy.json
}

resource "aws_cloudwatch_event_rule" "booking_cancelled" {
  name           = "${var.name_prefix}-booking-cancelled"
  description    = "Audits BookingCancelled events to CloudWatch Logs."
  event_bus_name = aws_cloudwatch_event_bus.bookings.name

  event_pattern = jsonencode({
    source      = ["ticket-booking.api"]
    detail-type = ["BookingCancelled"]
  })
}

resource "aws_cloudwatch_event_target" "booking_cancelled_to_logs" {
  rule           = aws_cloudwatch_event_rule.booking_cancelled.name
  event_bus_name = aws_cloudwatch_event_bus.bookings.name
  target_id      = "cancelled-events-logs"
  arn            = aws_cloudwatch_log_group.cancelled_events.arn

  depends_on = [aws_cloudwatch_log_resource_policy.eventbridge_cancelled]
}

# Rule 2 Target 2: EventBridge fan-out -> SNS customer cancellation email (no extra Lambda needed)
data "aws_iam_policy_document" "notifications_allow_eventbridge" {
  statement {
    sid     = "AllowEventBridgeCancellationPublish"
    effect  = "Allow"
    actions = ["SNS:Publish"]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    resources = [aws_sns_topic.notifications.arn]

    condition {
      test     = "ArnEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudwatch_event_rule.booking_cancelled.arn]
    }
  }
}

resource "aws_sns_topic_policy" "notifications" {
  arn    = aws_sns_topic.notifications.arn
  policy = data.aws_iam_policy_document.notifications_allow_eventbridge.json
}

resource "aws_cloudwatch_event_target" "booking_cancelled_to_sns" {
  rule           = aws_cloudwatch_event_rule.booking_cancelled.name
  event_bus_name = aws_cloudwatch_event_bus.bookings.name
  target_id      = "cancelled-events-sns"
  arn            = aws_sns_topic.notifications.arn

  input_transformer {
    input_paths = {
      booking_id   = "$.detail.booking_id"
      route        = "$.detail.event_title"
      email        = "$.detail.user_email"
      quantity     = "$.detail.quantity"
      cancelled_at = "$.detail.cancelled_at"
    }
    input_template = "\"Bus Ticket Cancelled | Booking ID: <booking_id> | Route: <route> | Passenger: <email> | Seats Freed: <quantity> | Cancelled At: <cancelled_at> | Your seats have been released back to inventory.\""
  }

  depends_on = [aws_sns_topic_policy.notifications]
}
