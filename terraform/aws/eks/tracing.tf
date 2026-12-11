################################################################################
# Tempo object storage: one S3 bucket + a Pod Identity role
################################################################################

module "tempo_bucket" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "~> 5.18"

  bucket        = "${var.name}-tempo-traces-${var.bucket_suffix}"
  force_destroy = true # lab: let `terraform destroy` remove trace data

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

  # Tempo's compactor enforces retention (7d); this is a backstop
  lifecycle_rule = [
    {
      id                                     = "expire-old-traces"
      enabled                                = true
      filter                                 = {}
      expiration                             = { days = 30 }
      abort_incomplete_multipart_upload_days = 7
    }
  ]
}

module "tempo_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name = "${var.name}-tempo"

  attach_custom_policy = true
  policy_statements = [
    {
      sid       = "TempoBucketList"
      actions   = ["s3:ListBucket"]
      resources = [module.tempo_bucket.s3_bucket_arn]
    },
    {
      sid       = "TempoObjects"
      actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:GetObjectTagging", "s3:PutObjectTagging"]
      resources = ["${module.tempo_bucket.s3_bucket_arn}/*"]
    },
  ]

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "monitoring"
      service_account = "tempo"
    }
  }
}
