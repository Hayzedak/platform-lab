data "aws_availability_zones" "available" {
  # Skip Local Zones / Wavelength zones
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 3)

  tags = {
    Project     = "platform-lab"
    Environment = var.environment
    ManagedBy   = "terraform"
    Repository  = "github.com/Hayzedak/platform-lab"
  }
}

################################################################################
# VPC: 3 AZs, private subnets for nodes, public for load balancers,
# intra (no internet route) for the EKS control-plane ENIs.
################################################################################

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.9"

  name = var.name
  cidr = var.vpc_cidr
  azs  = local.azs

  private_subnets = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 4, i)]
  public_subnets  = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 8, i + 48)]
  intra_subnets   = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 8, i + 52)]

  enable_nat_gateway = true
  single_nat_gateway = var.single_nat_gateway

  # Tags the AWS Load Balancer Controller uses to discover subnets
  public_subnet_tags = {
    "kubernetes.io/role/elb" = 1
  }
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = 1
    # Karpenter (Phase 3) discovers subnets by this tag
    "karpenter.sh/discovery" = var.name
  }
}

################################################################################
# EKS
################################################################################

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.30"

  name               = var.name
  kubernetes_version = var.kubernetes_version

  # Public API endpoint for the lab, restricted by CIDR; private access for nodes
  endpoint_public_access       = true
  endpoint_public_access_cidrs = var.api_allowed_cidrs

  # Access entries (not the legacy aws-auth ConfigMap): the identity running
  # Terraform becomes cluster admin
  enable_cluster_creator_admin_permissions = true

  # IRSA for add-ons that still use it; EKS Pod Identity for new workloads
  enable_irsa = true

  addons = {
    coredns = {}
    eks-pod-identity-agent = {
      before_compute = true
    }
    kube-proxy = {}
    vpc-cni = {
      before_compute = true
      # Turns on the VPC CNI network policy agent (eBPF). Without it the API server
      # accepts NetworkPolicy objects but nothing enforces them.
      configuration_values = jsonencode({
        enableNetworkPolicy = "true"
      })
    }
    aws-ebs-csi-driver = {
      pod_identity_association = [{
        role_arn        = module.ebs_csi_pod_identity.iam_role_arn
        service_account = "ebs-csi-controller-sa"
      }]
    }
  }

  vpc_id                   = module.vpc.vpc_id
  subnet_ids               = module.vpc.private_subnets
  control_plane_subnet_ids = module.vpc.intra_subnets

  # Small, stable node group for system workloads (ArgoCD, CoreDNS, Karpenter).
  # Application capacity will come from Karpenter in Phase 3.
  eks_managed_node_groups = {
    system = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = var.node_instance_types
      capacity_type  = var.node_capacity_type

      min_size     = 2
      max_size     = 3
      desired_size = 2

      labels = {
        "platform-lab/pool" = "system"
      }
    }
  }

  node_security_group_tags = {
    "karpenter.sh/discovery" = var.name
  }
}
