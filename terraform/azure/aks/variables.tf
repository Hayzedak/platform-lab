variable "location" {
  description = "Azure region."
  type        = string
  default     = "westeurope"
}

variable "name" {
  description = "Name prefix for all resources."
  type        = string
  default     = "platform-lab"
}

variable "environment" {
  description = "Environment tag."
  type        = string
  default     = "lab"
}

variable "kubernetes_version" {
  description = "AKS Kubernetes minor version. Patch upgrades are automatic (automatic_upgrade_channel = patch)."
  type        = string
  default     = "1.34"
}

variable "vnet_cidr" {
  description = "Address space of the VNet. Nodes get IPs from it; pods do not (CNI Overlay)."
  type        = string
  default     = "10.20.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vnet_cidr))
    error_message = "vnet_cidr must be a valid IPv4 CIDR block, e.g. 10.20.0.0/16."
  }
}

variable "pod_cidr" {
  description = "Overlay pod CIDR. Private to the cluster, so it can be reused across clusters but must not overlap the VNet or anything it peers with."
  type        = string
  default     = "192.168.0.0/16"
}

variable "service_cidr" {
  description = "Kubernetes Service CIDR (must not overlap the VNet or pod CIDR)."
  type        = string
  default     = "172.16.0.0/16"
}

variable "system_vm_size" {
  description = "VM size of the system node pool."
  type        = string
  default     = "Standard_D4ds_v5"
}

variable "user_vm_size" {
  description = "VM size of the autoscaling user node pool."
  type        = string
  default     = "Standard_D4ds_v5"
}

variable "user_pool_max_count" {
  description = "Upper bound for the cluster autoscaler on the user pool."
  type        = number
  default     = 5
}

variable "enable_spot_pool" {
  description = "Add an autoscaling Spot node pool (tainted, so only workloads that tolerate eviction land there)."
  type        = bool
  default     = false
}

variable "admin_group_object_ids" {
  description = "Entra ID group object IDs that get cluster-admin. Local accounts are disabled, so access is Entra-only."
  type        = list(string)
  default     = []
}

variable "api_allowed_cidrs" {
  description = "CIDRs allowed to reach the public API server. Empty = open to the internet (lab only)."
  type        = list(string)
  default     = []
}

variable "sku_tier" {
  description = "AKS tier: Free for labs, Standard for the uptime SLA."
  type        = string
  default     = "Free"

  validation {
    condition     = contains(["Free", "Standard", "Premium"], var.sku_tier)
    error_message = "sku_tier must be Free, Standard or Premium."
  }
}

variable "enable_container_insights" {
  description = "Create a Log Analytics workspace and turn on Container Insights (costs money per GB ingested)."
  type        = bool
  default     = false
}

variable "key_vault_suffix" {
  description = "Suffix that makes the Key Vault name globally unique (vault names are max 24 characters)."
  type        = string
  default     = "hayzedak"
}

variable "storage_suffix" {
  description = "Suffix that makes the storage account name globally unique (3-24 lowercase letters and digits)."
  type        = string
  default     = "hayzedak"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.storage_suffix)) && length("st${replace(var.name, "-", "")}${var.storage_suffix}") <= 24
    error_message = "storage_suffix must be lowercase letters/digits, and st<name><suffix> must be at most 24 characters."
  }
}
