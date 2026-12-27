output "dashboard_name" {
  value = var.enable_dashboard ? aws_cloudwatch_dashboard.main[0].dashboard_name : null
}
