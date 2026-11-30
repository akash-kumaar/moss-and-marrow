# Mock provider: plan-only tests, no AWS calls or resource creation.
mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["ap-south-1a", "ap-south-1b"] }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "874940900689" }
  }
  mock_resource "aws_s3_bucket" {
    defaults = { id = "moss-marrow-mongodb-backups-874940900689-ap-south-1", arn = "arn:aws:s3:::moss-marrow-mongodb-backups-874940900689-ap-south-1" }
  }
}
override_resource {
  target          = aws_s3_bucket.mongodb_backups
  override_during = plan
  values = {
    id  = "moss-marrow-mongodb-backups-874940900689-ap-south-1"
    arn = "arn:aws:s3:::moss-marrow-mongodb-backups-874940900689-ap-south-1"
  }
}
run "backup_boundaries" {
  command = plan
  assert {
    condition     = aws_s3_bucket.mongodb_backups.bucket == "moss-marrow-mongodb-backups-874940900689-ap-south-1" && !aws_s3_bucket.mongodb_backups.force_destroy
    error_message = "Backup bucket must be distinct and must not permit forced destruction."
  }
  assert {
    condition     = aws_s3_bucket_public_access_block.mongodb_backups.block_public_acls && aws_s3_bucket_public_access_block.mongodb_backups.ignore_public_acls && aws_s3_bucket_public_access_block.mongodb_backups.block_public_policy && aws_s3_bucket_public_access_block.mongodb_backups.restrict_public_buckets
    error_message = "All public access blocks must be enabled."
  }
  assert {
    condition     = one(aws_s3_bucket_versioning.mongodb_backups.versioning_configuration).status == "Enabled"
    error_message = "Versioning is required."
  }
  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.mongodb_backups.rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    error_message = "SSE-S3 is required."
  }
  assert {
    condition     = jsondecode(aws_s3_bucket_policy.mongodb_backups.policy).Statement[0].Condition.Bool["aws:SecureTransport"] == "false" && jsondecode(aws_s3_bucket_policy.mongodb_backups.policy).Statement[1].Condition.StringNotEquals["s3:x-amz-server-side-encryption"] == "AES256"
    error_message = "Transport and explicit encryption enforcement are required."
  }
  assert {
    condition     = length(jsondecode(aws_iam_role_policy.mongodb_backups.policy).Statement) == 2 && jsondecode(aws_iam_role_policy.mongodb_backups.policy).Statement[1].Resource == "arn:aws:s3:::moss-marrow-mongodb-backups-874940900689-ap-south-1/backups/mongodb/*" && !contains(jsondecode(aws_iam_role_policy.mongodb_backups.policy).Statement[1].Action, "s3:DeleteObject")
    error_message = "Object operations must be prefix-limited and exclude deletion."
  }
  assert {
    condition     = alltrue([for r in aws_s3_bucket_lifecycle_configuration.mongodb_backups.rule : r.filter[0].prefix == "backups/mongodb/"]) && one([for r in aws_s3_bucket_lifecycle_configuration.mongodb_backups.rule : r.expiration[0].days if r.id == "expire-backups"]) == 30
    error_message = "Retention must target only backup objects and retain 30 days."
  }
}
