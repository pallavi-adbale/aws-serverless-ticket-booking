output "user_pool_id" {
  value = var.enable_auth ? aws_cognito_user_pool.users[0].id : null
}

output "user_pool_endpoint" {
  value = var.enable_auth ? aws_cognito_user_pool.users[0].endpoint : null
}

output "client_id" {
  value = var.enable_auth ? aws_cognito_user_pool_client.web[0].id : null
}
