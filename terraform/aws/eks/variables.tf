variable "region" {
  description = "AWS region to deploy into."
  type        = string
  default     = "eu-west-1"
}

variable "name" {
  description = "Name prefix for the VPC and EKS cluster."
  type        = string
  default     = "platform-lab"
}

variable "environment" {
  description = "Environment label added to every resource as a tag."
  type        = string
  default     = "dev"
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version. Keep within EKS standard support to avoid extended-support fees."
  type        = string
  default     = "1.35"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block, e.g. 10.0.0.0/16."
  }
}

variable "single_nat_gateway" {
  description = "One shared NAT gateway (cheap, lab) instead of one per AZ (highly available, prod)."
  type        = bool
  default     = true
}

variable "node_instance_types" {
  description = "Instance types for the system managed node group."
  type        = list(string)
  default     = ["t3.large"]
}

variable "node_capacity_type" {
  description = "ON_DEMAND or SPOT for the system node group."
  type        = string
  default     = "ON_DEMAND"

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.node_capacity_type)
    error_message = "node_capacity_type must be ON_DEMAND or SPOT."
  }
}

variable "api_allowed_cidrs" {
  description = "CIDRs allowed to reach the public EKS API endpoint. Narrow this to your own IP."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "bucket_suffix" {
  description = "Suffix that makes S3 bucket names globally unique. Must match the bucket names in gitops/apps/loki.yaml."
  type        = string
  default     = "hayzedak"

  validation {
    condition     = can(regex("^[a-z0-9-]{3,20}$", var.bucket_suffix))
    error_message = "bucket_suffix must be 3-20 lowercase letters, digits or hyphens."
  }
}

variable "enable_spot_data_feed" {
  description = "Create the EC2 spot data feed bucket and an OpenCost Pod Identity role, so OpenCost prices spot nodes from real billing data instead of estimates."
  type        = bool
  default     = false
}
