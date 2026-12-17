# Optional Container Insights. Off by default: in-cluster Prometheus/Loki (the GitOps
# stack) already covers metrics and logs, and Log Analytics bills per GB ingested.
resource "azurerm_log_analytics_workspace" "this" {
  count = var.enable_container_insights ? 1 : 0

  name                = "log-${var.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  daily_quota_gb      = 1 # hard cap on spend
  tags                = local.tags
}
