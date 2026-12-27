resource "aws_cloudwatch_metric_alarm" "booking_api_errors" {
  alarm_name          = "${var.name_prefix}-booking-api-errors"
  alarm_description   = "Triggers when Booking API Lambda records errors."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = var.lambda_error_alarm_threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = var.booking_api_function_name
  }

  alarm_actions = [var.alerts_topic_arn]
  ok_actions    = [var.alerts_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "ticket_worker_errors" {
  alarm_name          = "${var.name_prefix}-ticket-worker-errors"
  alarm_description   = "Triggers when Ticket Worker Lambda records errors."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = var.lambda_error_alarm_threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = var.ticket_worker_function_name
  }

  alarm_actions = [var.alerts_topic_arn]
  ok_actions    = [var.alerts_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "dlq_depth" {
  alarm_name          = "${var.name_prefix}-dlq-messages-visible"
  alarm_description   = "Triggers when failed booking events land in the SQS Dead-Letter Queue."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    QueueName = var.dlq_name
  }

  alarm_actions = [var.alerts_topic_arn]
  ok_actions    = [var.alerts_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "api_5xx_errors" {
  alarm_name          = "${var.name_prefix}-api-5xx-errors"
  alarm_description   = "Triggers when API Gateway HTTP API returns elevated 5xx responses."
  namespace           = "AWS/ApiGateway"
  metric_name         = "5xx"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = var.api_5xx_alarm_threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    ApiId = var.api_id
  }

  alarm_actions = [var.alerts_topic_arn]
  ok_actions    = [var.alerts_topic_arn]
}

resource "aws_cloudwatch_dashboard" "main" {
  count = var.enable_dashboard ? 1 : 0

  dashboard_name = "${var.name_prefix}-overview"
  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "API Gateway Traffic & Errors"
          region = var.aws_region
          stat   = "Sum"
          period = 60
          metrics = [
            ["AWS/ApiGateway", "Count", "ApiId", var.api_id, { label = "Requests" }],
            [".", "4xx", ".", ".", { label = "4xx Errors" }],
            [".", "5xx", ".", ".", { label = "5xx Errors" }],
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "API Gateway Latency (ms)"
          region = var.aws_region
          period = 60
          metrics = [
            ["AWS/ApiGateway", "Latency", "ApiId", var.api_id, { stat = "Average", label = "Avg Latency" }],
            ["...", { stat = "p95", label = "p95 Latency" }],
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 12
        height = 6
        properties = {
          title  = "Lambda Invocations & Errors"
          region = var.aws_region
          stat   = "Sum"
          period = 60
          metrics = [
            ["AWS/Lambda", "Invocations", "FunctionName", var.booking_api_function_name, { label = "API Invocations" }],
            [".", "Errors", ".", ".", { label = "API Errors" }],
            [".", "Invocations", ".", var.ticket_worker_function_name, { label = "Worker Invocations" }],
            [".", "Errors", ".", ".", { label = "Worker Errors" }],
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 6
        width  = 12
        height = 6
        properties = {
          title  = "SQS Queue & Dead-Letter Depth"
          region = var.aws_region
          stat   = "Maximum"
          period = 60
          metrics = [
            ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", var.booking_queue_name, { label = "Main Queue Visible" }],
            [".", "ApproximateNumberOfMessagesVisible", ".", var.dlq_name, { label = "DLQ Visible" }],
            [".", "ApproximateAgeOfOldestMessage", ".", var.booking_queue_name, { label = "Oldest Msg Age (s)" }],
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 12
        width  = 24
        height = 6
        properties = {
          title  = "DynamoDB Consumed Capacity"
          region = var.aws_region
          stat   = "Sum"
          period = 300
          metrics = [
            ["AWS/DynamoDB", "ConsumedReadCapacityUnits", "TableName", var.events_table_name, { label = "Events RCU" }],
            [".", "ConsumedWriteCapacityUnits", ".", ".", { label = "Events WCU" }],
            [".", "ConsumedReadCapacityUnits", ".", var.bookings_table_name, { label = "Bookings RCU" }],
            [".", "ConsumedWriteCapacityUnits", ".", ".", { label = "Bookings WCU" }],
          ]
        }
      },
    ]
  })
}
