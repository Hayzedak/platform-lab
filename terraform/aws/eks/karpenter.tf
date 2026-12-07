################################################################################
# Karpenter: controller IAM (Pod Identity), node IAM role + access entry,
# and the SQS queue + EventBridge rules for spot interruption / rebalance events.
################################################################################

module "karpenter" {
  source  = "terraform-aws-modules/eks/aws//modules/karpenter"
  version = "~> 21.30"

  cluster_name = module.eks.cluster_name

  # Controller runs as kube-system/karpenter; credentials via EKS Pod Identity
  namespace                       = "kube-system"
  service_account                 = "karpenter"
  create_pod_identity_association = true

  # Fixed name so the EC2NodeClass in gitops/ can reference it
  node_iam_role_use_name_prefix = false
  node_iam_role_name            = "${var.name}-karpenter-node"

  node_iam_role_additional_policies = {
    # Session Manager shell access to nodes instead of SSH keys
    AmazonSSMManagedInstanceCore = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }
}
