output "events_table_name" {
  value = aws_dynamodb_table.events.name
}

output "events_table_arn" {
  value = aws_dynamodb_table.events.arn
}

output "bookings_table_name" {
  value = aws_dynamodb_table.bookings.name
}

output "bookings_table_arn" {
  value = aws_dynamodb_table.bookings.arn
}

output "receipts_bucket_name" {
  value = aws_s3_bucket.receipts.id
}

output "receipts_bucket_arn" {
  value = aws_s3_bucket.receipts.arn
}
