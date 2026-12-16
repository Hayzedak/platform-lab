################################################################################
# OpenCost (optional): EC2 spot data feed + read-only Pod Identity role
#
# On-demand prices come from the public AWS pricing API and need no IAM.
# Spot prices change hourly; the spot data feed writes what you actually paid
# per instance-hour to S3, and OpenCost reads it. Only one feed per account.
################################################################################

module "spot_feed_bucket" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "~> 5.18"

  create_bucket = var.enable_spot_data_feed

  bucket        = "${var.name}-spot-feed-${var.bucket_suffix}"
  force_destroy = true

  block_public_acls                     = true
  block_public_policy                   = true
  ignore_public_acls                    = true
  restrict_public_buckets               = true
  attach_deny_insecure_transport_policy = true

  # The spot feed delivers objects through a bucket ACL grant to the AWS
  # "awsdatafeeds" account, so ACLs can't be fully disabled on this bucket.
  control_object_ownership = true
  object_ownership         = "BucketOwnerPreferred"

  server_side_encryption_configuration = {
    rule = {
      apply_server_side_encryption_by_default = {
        sse_algorithm = "AES256"
      }
    }
  }

  lifecycle_rule = [
    {
      id         = "expire-old-feed-files"
      enabled    = true
      filter     = {}
      expiration = { days = 90 }
    }
  ]
}

resource "aws_spot_datafeed_subscription" "this" {
  count = var.enable_spot_data_feed ? 1 : 0

  bucket = module.spot_feed_bucket.s3_bucket_id
  prefix = "spot-feed"
}

module "opencost_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  create = var.enable_spot_data_feed

  name = "${var.name}-opencost"

  attach_custom_policy = true
  policy_statements = [
    {
      sid       = "SpotFeedList"
      actions   = ["s3:ListBucket"]
      resources = [module.spot_feed_bucket.s3_bucket_arn]
    },
    {
      sid       = "SpotFeedRead"
      actions   = ["s3:GetObject"]
      resources = ["${module.spot_feed_bucket.s3_bucket_arn}/*"]
    },
  ]

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "opencost"
      service_account = "opencost"
    }
  }
}
