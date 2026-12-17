data "azurerm_client_config" "current" {}

locals {
  tags = {
    project     = var.name
    environment = var.environment
    managed-by  = "terraform"
  }
  # Names without dashes for resources that don't allow them
  compact_name = replace(var.name, "-", "")
}

resource "azurerm_resource_group" "this" {
  name     = "rg-${var.name}"
  location = var.location
  tags     = local.tags
}

################################################################################
# Network: with CNI Overlay only nodes take VNet IPs, so the VNet can stay small
################################################################################

resource "azurerm_virtual_network" "this" {
  name                = "vnet-${var.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  address_space       = [var.vnet_cidr]
  tags                = local.tags
}

resource "azurerm_subnet" "nodes" {
  name                 = "snet-nodes"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [cidrsubnet(var.vnet_cidr, 4, 0)] # /20 = ~4k nodes
}

# Reserved for private endpoints (Key Vault, ACR, storage) when the lab goes private
resource "azurerm_subnet" "private_endpoints" {
  name                 = "snet-private-endpoints"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [cidrsubnet(var.vnet_cidr, 8, 16)]
}

################################################################################
# AKS
################################################################################

resource "azurerm_user_assigned_identity" "aks" {
  name                = "id-${var.name}-aks"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags
}

# The control plane identity manages the node subnet (load balancers, IPs)
resource "azurerm_role_assignment" "aks_network" {
  scope                = azurerm_virtual_network.this.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

resource "azurerm_kubernetes_cluster" "this" {
  name                = "aks-${var.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  dns_prefix          = var.name
  kubernetes_version  = var.kubernetes_version
  sku_tier            = var.sku_tier
  node_resource_group = "rg-${var.name}-nodes"

  # Upgrades: patch versions and node images roll automatically inside the window
  automatic_upgrade_channel = "patch"
  node_os_upgrade_channel   = "NodeImage"

  # Identity: Entra ID only. No static admin kubeconfig that never expires.
  local_account_disabled            = true
  role_based_access_control_enabled = true
  azure_active_directory_role_based_access_control {
    tenant_id              = data.azurerm_client_config.current.tenant_id
    admin_group_object_ids = var.admin_group_object_ids
    azure_rbac_enabled     = true
  }

  # Workload identity: pods exchange their ServiceAccount token (signed by this
  # OIDC issuer) for an Entra token. Same idea as EKS Pod Identity / IRSA.
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  image_cleaner_enabled        = true
  image_cleaner_interval_hours = 168

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  dynamic "api_server_access_profile" {
    for_each = length(var.api_allowed_cidrs) > 0 ? [1] : []
    content {
      authorized_ip_ranges = var.api_allowed_cidrs
    }
  }

  network_profile {
    # Azure CNI Overlay: pods get IPs from a private overlay range, not the VNet
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    pod_cidr            = var.pod_cidr
    service_cidr        = var.service_cidr
    dns_service_ip      = cidrhost(var.service_cidr, 10)
    # Cilium (eBPF) data plane: replaces kube-proxy and enforces NetworkPolicy
    network_data_plane = "cilium"
    network_policy     = "cilium"
    load_balancer_sku  = "standard"
    outbound_type      = "loadBalancer"
  }

  # System pool: CoreDNS, metrics-server, konnectivity etc. Tainted CriticalAddonsOnly
  # so app pods go to the user pool, like the EKS system node group.
  default_node_pool {
    name                         = "system"
    vm_size                      = var.system_vm_size
    vnet_subnet_id               = azurerm_subnet.nodes.id
    zones                        = ["1", "2", "3"]
    auto_scaling_enabled         = true
    min_count                    = 2
    max_count                    = 3
    only_critical_addons_enabled = true
    os_sku                       = "AzureLinux"
    os_disk_type                 = "Ephemeral"
    temporary_name_for_rotation  = "systemtmp"
    node_labels = {
      "platform-lab/pool" = "system"
    }
    upgrade_settings {
      max_surge = "33%"
    }
  }

  maintenance_window_auto_upgrade {
    frequency   = "Weekly"
    interval    = 1
    day_of_week = "Sunday"
    duration    = 4
    start_time  = "02:00"
    utc_offset  = "+00:00"
  }

  dynamic "oms_agent" {
    for_each = var.enable_container_insights ? [1] : []
    content {
      log_analytics_workspace_id      = azurerm_log_analytics_workspace.this[0].id
      msi_auth_for_monitoring_enabled = true
    }
  }

  tags = local.tags

  depends_on = [azurerm_role_assignment.aks_network]

  lifecycle {
    # The cluster autoscaler owns the node count
    ignore_changes = [default_node_pool[0].node_count]
  }
}

# App workloads: autoscaling, spread over three zones, scale to a minimum of one node
resource "azurerm_kubernetes_cluster_node_pool" "user" {
  name                  = "user"
  kubernetes_cluster_id = azurerm_kubernetes_cluster.this.id
  mode                  = "User"
  vm_size               = var.user_vm_size
  vnet_subnet_id        = azurerm_subnet.nodes.id
  zones                 = ["1", "2", "3"]
  auto_scaling_enabled  = true
  min_count             = 1
  max_count             = var.user_pool_max_count
  os_sku                = "AzureLinux"
  os_disk_type          = "Ephemeral"
  node_labels = {
    "platform-lab/pool" = "workloads"
  }
  upgrade_settings {
    max_surge = "33%"
  }
  tags = local.tags

  lifecycle {
    ignore_changes = [node_count]
  }
}

# Optional Spot pool: up to ~90% cheaper, can be evicted with 30s notice
resource "azurerm_kubernetes_cluster_node_pool" "spot" {
  count = var.enable_spot_pool ? 1 : 0

  name                  = "spot"
  kubernetes_cluster_id = azurerm_kubernetes_cluster.this.id
  mode                  = "User"
  vm_size               = var.user_vm_size
  vnet_subnet_id        = azurerm_subnet.nodes.id
  zones                 = ["1", "2", "3"]
  priority              = "Spot"
  eviction_policy       = "Delete"
  spot_max_price        = -1 # pay up to the on-demand price, never evicted for price
  auto_scaling_enabled  = true
  min_count             = 0
  max_count             = var.user_pool_max_count
  os_sku                = "AzureLinux"
  node_labels = {
    "platform-lab/pool"                     = "workloads"
    "kubernetes.azure.com/scalesetpriority" = "spot"
  }
  # AKS adds this taint to Spot pools anyway; declaring it avoids a perpetual diff
  node_taints = ["kubernetes.azure.com/scalesetpriority=spot:NoSchedule"]
  tags        = local.tags

  lifecycle {
    ignore_changes = [node_count]
  }
}

# Whoever runs Terraform can use kubectl (Entra RBAC, no local admin account)
resource "azurerm_role_assignment" "runner_cluster_admin" {
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = data.azurerm_client_config.current.object_id
}
