resource "aws_dynamodb_table" "events" {
  name                        = "${var.name_prefix}-events"
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "event_id"
  deletion_protection_enabled = var.enable_deletion_protection

  attribute {
    name = "event_id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = var.enable_pitr
  }

  server_side_encryption {
    enabled = true
  }
}

resource "aws_dynamodb_table" "bookings" {
  name                        = "${var.name_prefix}-bookings"
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "booking_id"
  deletion_protection_enabled = var.enable_deletion_protection

  attribute {
    name = "booking_id"
    type = "S"
  }

  attribute {
    name = "user_email"
    type = "S"
  }

  global_secondary_index {
    name            = "user_email-index"
    hash_key        = "user_email"
    projection_type = "ALL"
  }

  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  point_in_time_recovery {
    enabled = var.enable_pitr
  }

  server_side_encryption {
    enabled = true
  }
}

locals {
  seed_items = var.seed_events ? {
    "bus-pune-mumbai" = {
      event_id        = { S = "bus-pune-mumbai" }
      title           = { S = "Pune → Mumbai (Shivneri AC Volvo · 06:30 AM)" }
      venue           = { S = "Swargate Bus Stand, Pune" }
      date            = { S = "2027-01-18" }
      price           = { N = "550" }
      total_seats     = { N = "40" }
      available_seats = { N = "40" }
    }
    "bus-pune-goa" = {
      event_id        = { S = "bus-pune-goa" }
      title           = { S = "Pune → Goa (Purple AC Sleeper · 09:00 PM)" }
      venue           = { S = "Wakad Highway Stop, Pune" }
      date            = { S = "2027-01-20" }
      price           = { N = "1250" }
      total_seats     = { N = "32" }
      available_seats = { N = "32" }
    }
    "bus-pune-bengaluru" = {
      event_id        = { S = "bus-pune-bengaluru" }
      title           = { S = "Pune → Bengaluru (VRL Multi-Axle Sleeper · 07:30 PM)" }
      venue           = { S = "Katraj Bus Stand, Pune" }
      date            = { S = "2027-01-22" }
      price           = { N = "1499" }
      total_seats     = { N = "36" }
      available_seats = { N = "36" }
    }
  } : {}
}

resource "aws_dynamodb_table_item" "seed_events" {
  for_each = local.seed_items

  table_name = aws_dynamodb_table.events.name
  hash_key   = aws_dynamodb_table.events.hash_key
  item       = jsonencode(each.value)

  lifecycle {
    # Prevent subsequent Terraform runs from resetting live available_seats counts
    ignore_changes = [item]
  }
}

resource "aws_s3_bucket" "receipts" {
  bucket        = var.receipts_bucket_name
  force_destroy = var.receipts_force_destroy
}

resource "aws_s3_bucket_ownership_controls" "receipts" {
  bucket = aws_s3_bucket.receipts.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "receipts" {
  bucket = aws_s3_bucket.receipts.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "receipts" {
  bucket = aws_s3_bucket.receipts.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "receipts" {
  bucket = aws_s3_bucket.receipts.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "receipts" {
  bucket = aws_s3_bucket.receipts.id

  rule {
    id     = "receipts-version-cleanup"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.receipts_retention_days
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "receipts_tls_only" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    resources = [
      aws_s3_bucket.receipts.arn,
      "${aws_s3_bucket.receipts.arn}/*",
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "receipts" {
  bucket = aws_s3_bucket.receipts.id
  policy = data.aws_iam_policy_document.receipts_tls_only.json

  depends_on = [aws_s3_bucket_public_access_block.receipts]
}
