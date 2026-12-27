data "aws_caller_identity" "current" {}

resource "random_id" "bucket_suffix" {
  byte_length = 4
}

locals {
  name_prefix          = "${var.project_name}-${var.environment}"
  account_id           = data.aws_caller_identity.current.account_id
  receipts_bucket_name = "${local.name_prefix}-receipts-${local.account_id}-${random_id.bucket_suffix.hex}"
  lambdas_root         = abspath("${path.module}/../lambdas")
}
