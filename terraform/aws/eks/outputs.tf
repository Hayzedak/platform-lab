output "region" {
  description = "AWS region."
  value       = var.region
}

output "cluster_name" {
  description = "EKS cluster name."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS API server endpoint."
  value       = module.eks.cluster_endpoint
}

output "oidc_provider_arn" {
  description = "OIDC provider ARN, used for IRSA roles."
  value       = module.eks.oidc_provider_arn
}

output "vpc_id" {
  description = "VPC ID."
  value       = module.vpc.vpc_id
}

output "private_subnets" {
  description = "Private subnet IDs (nodes)."
  value       = module.vpc.private_subnets
}

output "public_subnet_cidrs" {
  description = "Public subnet CIDRs (ALB ENIs). The demo-app NetworkPolicy allows ingress from exactly these."
  value       = module.vpc.public_subnets_cidr_blocks
}

output "configure_kubectl" {
  description = "Command to point kubectl at the cluster."
  value       = "aws eks update-kubeconfig --name ${module.eks.cluster_name} --region ${var.region}"
}

output "aws_lb_controller_role_arn" {
  description = "IAM role used by the AWS Load Balancer Controller (via Pod Identity)."
  value       = module.aws_lb_controller_pod_identity.iam_role_arn
}

output "external_secrets_role_arn" {
  description = "IAM role used by External Secrets Operator (via Pod Identity)."
  value       = module.external_secrets_pod_identity.iam_role_arn
}

output "karpenter_interruption_queue" {
  description = "SQS queue Karpenter watches for spot interruptions and rebalance recommendations."
  value       = module.karpenter.queue_name
}

output "karpenter_node_role_name" {
  description = "IAM role name for Karpenter-launched nodes (referenced by the EC2NodeClass)."
  value       = module.karpenter.node_iam_role_name
}

output "loki_buckets" {
  description = "S3 buckets used by Loki (chunks, ruler)."
  value       = { for k, b in module.loki_bucket : k => b.s3_bucket_id }
}

output "tempo_bucket" {
  description = "S3 bucket used by Tempo."
  value       = module.tempo_bucket.s3_bucket_id
}

output "spot_feed" {
  description = "Values for gitops/examples/opencost-spot-feed-values.yaml (null unless enable_spot_data_feed = true)."
  value = var.enable_spot_data_feed ? {
    bucket     = module.spot_feed_bucket.s3_bucket_id
    region     = var.region
    prefix     = "spot-feed"
    account_id = data.aws_caller_identity.current.account_id
  } : null
}
