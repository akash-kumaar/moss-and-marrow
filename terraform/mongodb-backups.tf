# Isolated backup addition. Does not depend on or alter the managed EC2 resource.
data "aws_iam_role" "mongodb_backup_host" {
  name = "moss-marrow-ec2-instance-role"
}

locals {
  mongodb_backup_bucket = "moss-marrow-mongodb-backups-${data.aws_caller_identity.current.account_id}-ap-south-1"
  mongodb_backup_prefix = "backups/mongodb/"
}

resource "aws_s3_bucket" "mongodb_backups" {
  bucket        = local.mongodb_backup_bucket
  force_destroy = false
  tags          = { Purpose = "MongoDB backups" }
  lifecycle {
    prevent_destroy = true
    precondition {
      condition     = var.aws_region == "ap-south-1"
      error_message = "Production MongoDB backups must remain in ap-south-1."
    }
  }
}

resource "aws_s3_bucket_public_access_block" "mongodb_backups" {
  bucket                  = aws_s3_bucket.mongodb_backups.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "mongodb_backups" {
  bucket = aws_s3_bucket.mongodb_backups.id
  rule { object_ownership = "BucketOwnerEnforced" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "mongodb_backups" {
  bucket = aws_s3_bucket.mongodb_backups.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_s3_bucket_versioning" "mongodb_backups" {
  bucket = aws_s3_bucket.mongodb_backups.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_lifecycle_configuration" "mongodb_backups" {
  bucket     = aws_s3_bucket.mongodb_backups.id
  depends_on = [aws_s3_bucket_versioning.mongodb_backups]
  rule {
    id     = "expire-backups"
    status = "Enabled"
    filter { prefix = local.mongodb_backup_prefix }
    expiration { days = 30 }
    noncurrent_version_expiration { noncurrent_days = 7 }
    abort_incomplete_multipart_upload { days_after_initiation = 1 }
  }
  rule {
    id     = "remove-expired-markers"
    status = "Enabled"
    filter { prefix = local.mongodb_backup_prefix }
    expiration { expired_object_delete_marker = true }
  }
}

resource "aws_s3_bucket_policy" "mongodb_backups" {
  bucket = aws_s3_bucket.mongodb_backups.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyNonTLS"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.mongodb_backups.arn, "${aws_s3_bucket.mongodb_backups.arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
      {
        Sid       = "RequireExplicitAES256"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.mongodb_backups.arn}/*"
        Condition = { StringNotEquals = { "s3:x-amz-server-side-encryption" = "AES256" } }
      }
    ]
  })
}

resource "aws_iam_role_policy" "mongodb_backups" {
  name = "moss-marrow-mongodb-backups"
  role = data.aws_iam_role.mongodb_backup_host.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListBackupPrefix"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.mongodb_backups.arn
        Condition = {
          StringLike = { "s3:prefix" = [local.mongodb_backup_prefix, "${local.mongodb_backup_prefix}*"] }
        }
      },
      {
        Sid      = "UploadAndRestoreBackups"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject", "s3:AbortMultipartUpload", "s3:ListMultipartUploadParts"]
        Resource = "${aws_s3_bucket.mongodb_backups.arn}/${local.mongodb_backup_prefix}*"
      }
    ]
  })
}

output "mongodb_backup_bucket_name" {
  value = aws_s3_bucket.mongodb_backups.id
}
output "mongodb_backup_prefix" {
  value = local.mongodb_backup_prefix
}
