################################################################################
# Loki and Tempo object storage on Azure Blob, accessed with workload identity.
# Same design as EKS (S3 + Pod Identity): no storage keys anywhere, each
# component's ServiceAccount is federated to its own managed identity, and each
# identity can only touch its own containers.
################################################################################

locals {
  observability_containers = {
    loki-chunks  = "loki"
    loki-ruler   = "loki"
    tempo-traces = "tempo"
  }
}

resource "azurerm_storage_account" "observability" {
  name                     = "st${local.compact_name}${var.storage_suffix}"
  location                 = azurerm_resource_group.this.location
  resource_group_name      = azurerm_resource_group.this.name
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = "ZRS" # survives a zone outage, like the cluster

  # Entra ID only: no account keys, no SAS tokens, no anonymous blobs
  shared_access_key_enabled        = false
  default_to_oauth_authentication  = true
  allow_nested_items_to_be_public  = false
  local_user_enabled               = false
  cross_tenant_replication_enabled = false
  min_tls_version                  = "TLS1_2"
  https_traffic_only_enabled       = true

  # Lab: reachable from the internet but only with valid Entra tokens. Production:
  # public access off + private endpoint in snet-private-endpoints.
  public_network_access_enabled = true

  blob_properties {
    # Undo accidental deletes (Loki/Tempo compactors delete on purpose; 7 days is cheap insurance)
    delete_retention_policy {
      days = 7
    }
    container_delete_retention_policy {
      days = 7
    }
  }

  tags = local.tags
}

# Created through ARM (storage_account_id), so Terraform needs no data-plane access
resource "azurerm_storage_container" "observability" {
  for_each = local.observability_containers

  name                  = each.key
  storage_account_id    = azurerm_storage_account.observability.id
  container_access_type = "private"
}

resource "azurerm_user_assigned_identity" "observability" {
  for_each = toset(["loki", "tempo"])

  name                = "id-${var.name}-${each.key}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags
}

# Least privilege: Blob Data Contributor scoped to the container, not the account
resource "azurerm_role_assignment" "observability_blob" {
  for_each = local.observability_containers

  scope                = azurerm_storage_container.observability[each.key].resource_manager_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.observability[each.value].principal_id
}

# Trust: tokens from this cluster's OIDC issuer for exactly monitoring/<component>
resource "azurerm_federated_identity_credential" "observability" {
  for_each = azurerm_user_assigned_identity.observability

  name                      = each.key
  user_assigned_identity_id = each.value.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = azurerm_kubernetes_cluster.this.oidc_issuer_url
  subject                   = "system:serviceaccount:monitoring:${each.key}"
}
