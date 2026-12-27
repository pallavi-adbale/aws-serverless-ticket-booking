output "booking_api_function_name" {
  value = aws_lambda_function.booking_api.function_name
}

output "booking_api_arn" {
  value = aws_lambda_function.booking_api.arn
}

output "booking_api_invoke_arn" {
  value = aws_lambda_function.booking_api.invoke_arn
}

output "ticket_worker_function_name" {
  value = aws_lambda_function.ticket_worker.function_name
}

output "ticket_worker_arn" {
  value = aws_lambda_function.ticket_worker.arn
}
