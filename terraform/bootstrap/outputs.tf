output "state_bucket_name" {
  description = "S3 bucket name to configure in terraform/backend.tf."
  value       = aws_s3_bucket.tfstate.id
}

output "state_bucket_arn" {
  description = "S3 bucket ARN storing Terraform state."
  value       = aws_s3_bucket.tfstate.arn
}

output "backend_config_snippet" {
  description = "Ready-to-use backend.tf block using native S3 state locking."
  value       = <<-EOT
    terraform {
      backend "s3" {
        bucket       = "${aws_s3_bucket.tfstate.id}"
        key          = "aws-serverless-ticket-booking/dev/terraform.tfstate"
        region       = "${var.aws_region}"
        encrypt      = true
        use_lockfile = true
      }
    }
  EOT
}
