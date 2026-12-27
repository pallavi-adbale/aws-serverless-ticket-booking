output "booking_queue_url" {
  value = aws_sqs_queue.booking_events.id
}

output "booking_queue_arn" {
  value = aws_sqs_queue.booking_events.arn
}

output "booking_queue_name" {
  value = aws_sqs_queue.booking_events.name
}

output "dlq_url" {
  value = aws_sqs_queue.dlq.id
}

output "dlq_arn" {
  value = aws_sqs_queue.dlq.arn
}

output "dlq_name" {
  value = aws_sqs_queue.dlq.name
}

output "notifications_topic_arn" {
  value = aws_sns_topic.notifications.arn
}

output "alerts_topic_arn" {
  value = aws_sns_topic.alerts.arn
}

output "event_bus_name" {
  value = aws_cloudwatch_event_bus.bookings.name
}

output "event_bus_arn" {
  value = aws_cloudwatch_event_bus.bookings.arn
}
