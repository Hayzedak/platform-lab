################################################################################
# IAM for cluster add-ons via EKS Pod Identity
# Each add-on gets its own least-privilege role, bound to one service account.
################################################################################

module "aws_lb_controller_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name = "${var.name}-aws-lbc"

  attach_aws_lb_controller_policy = true

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "kube-system"
      service_account = "aws-load-balancer-controller"
    }
  }
}

data "aws_caller_identity" "current" {}

# External Secrets Operator: read-only access to secrets under the "platform-lab/"
# prefix in Secrets Manager, nothing else. Secrets use the AWS-managed KMS key,
# so no kms:Decrypt grant is needed.
module "external_secrets_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name = "${var.name}-external-secrets"

  attach_external_secrets_policy        = true
  external_secrets_secrets_manager_arns = ["arn:aws:secretsmanager:${var.region}:${data.aws_caller_identity.current.account_id}:secret:${var.name}/*"]
  external_secrets_kms_decrypt_all_keys = false
  external_secrets_create_permission    = false

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "external-secrets"
      service_account = "external-secrets"
    }
  }
}

# EBS CSI driver: needed for PersistentVolumes (Prometheus, Alertmanager, Grafana).
# The association itself is created by the EKS add-on (see main.tf).
module "ebs_csi_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name = "${var.name}-ebs-csi"

  attach_aws_ebs_csi_policy = true
}
