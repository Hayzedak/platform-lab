################################################################################
# Loki object storage: two S3 buckets (chunks, ruler) + a Pod Identity role
################################################################################

locals {
  loki_buckets = {
    chunks = "${var.name}-loki-chunks-${var.bucket_suffix}"
    ruler  = "${var.name}-loki-ruler-${var.bucket_suffix}"
  }
}

module "loki_bucket" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "~> 5.18"

  for_each = local.loki_buckets

  bucket        = each.value
  force_destroy = true # lab: let `terraform destroy` remove log data

  # Private, owner-enforced, TLS-only, encrypted at rest
  block_public_acls                     = true
  block_public_policy                   = true
  ignore_public_acls                    = true
  restrict_public_buckets               = true
  control_object_ownership              = true
  object_ownership                      = "BucketOwnerEnforced"
  attach_deny_insecure_transport_policy = true

  server_side_encryption_configuration = {
    rule = {
      apply_server_side_encryption_by_default = {
        sse_algorithm = "AES256"
      }
    }
  }

  # Loki's compactor enforces retention; this is a backstop and a cost control
  lifecycle_rule = [
    {
      id      = "expire-old-logs"
      enabled = true
      filter  = {}
      expiration = {
        days = 90
      }
      abort_incomplete_multipart_upload_days = 7
    }
  ]
}

module "loki_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name = "${var.name}-loki"

  attach_custom_policy = true
  policy_statements = [
    {
      sid       = "LokiBucketList"
      actions   = ["s3:ListBucket"]
      resources = [for b in module.loki_bucket : b.s3_bucket_arn]
    },
    {
      sid       = "LokiObjects"
      actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
      resources = [for b in module.loki_bucket : "${b.s3_bucket_arn}/*"]
    },
  ]

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "monitoring"
      service_account = "loki"
    }
  }
}
