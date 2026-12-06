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
