################################################################################
# Application Gateway for Containers (AGC): Azure's managed Gateway API data plane.
# The AKS counterpart of the AWS Load Balancer Controller + ALB on EKS.
#
# "Bring your own" deployment: Terraform owns the AGC, its frontend and the subnet
# association; the ALB controller in the cluster only programs routes into it.
# Deleting a Gateway in Kubernetes therefore can't delete the load balancer or
# change its public hostname.
################################################################################

# AGC needs its own delegated subnet, /24 or larger. Proxies run here and connect
# to pod IPs (CNI Overlay is supported), so this range is what the demo-app
# NetworkPolicy allows in on AKS.
resource "azurerm_subnet" "agc" {
  name                 = "snet-agc"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [cidrsubnet(var.vnet_cidr, 8, 17)] # 10.20.17.0/24 by default

  delegation {
    name = "agc"
    service_delegation {
      name    = "Microsoft.ServiceNetworking/trafficControllers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_application_load_balancer" "this" {
  name                = "agc-${var.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags
}

resource "azurerm_application_load_balancer_subnet_association" "this" {
  name                         = "agc-${var.name}"
  application_load_balancer_id = azurerm_application_load_balancer.this.id
  subnet_id                    = azurerm_subnet.agc.id
  tags                         = local.tags
}

# One public entry point with a stable Azure-generated FQDN (CNAME your domain to it).
# The Gateway selects it by name (gitops/clusters/aks/manifests/gateway.yaml).
resource "azurerm_application_load_balancer_frontend" "public" {
  name                         = "fe-public"
  application_load_balancer_id = azurerm_application_load_balancer.this.id
  tags                         = local.tags
}

################################################################################
# ALB controller identity (workload identity, no secrets)
################################################################################

resource "azurerm_user_assigned_identity" "alb_controller" {
  name                = "id-${var.name}-alb-controller"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags
}

# Program the AGC: only trafficControllers actions, on the resource group that holds it
resource "azurerm_role_assignment" "alb_controller_config_manager" {
  scope                = azurerm_resource_group.this.id
  role_definition_name = "AppGw for Containers Configuration Manager"
  principal_id         = azurerm_user_assigned_identity.alb_controller.principal_id
}

# Read the node resource group (the controller looks up cluster networking there)
resource "azurerm_role_assignment" "alb_controller_node_rg_reader" {
  scope                = azurerm_kubernetes_cluster.this.node_resource_group_id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.alb_controller.principal_id
}

# Join the delegated subnet (subnets/join/action), on that one subnet only
resource "azurerm_role_assignment" "alb_controller_subnet" {
  scope                = azurerm_subnet.agc.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.alb_controller.principal_id
}

resource "azurerm_federated_identity_credential" "alb_controller" {
  name                      = "alb-controller"
  user_assigned_identity_id = azurerm_user_assigned_identity.alb_controller.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = azurerm_kubernetes_cluster.this.oidc_issuer_url
  subject                   = "system:serviceaccount:azure-alb-system:alb-controller-sa"
}
