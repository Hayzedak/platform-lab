output "resource_group" {
  description = "Resource group of the cluster."
  value       = azurerm_resource_group.this.name
}

output "cluster_name" {
  description = "AKS cluster name."
  value       = azurerm_kubernetes_cluster.this.name
}

output "oidc_issuer_url" {
  description = "OIDC issuer for workload identity federation."
  value       = azurerm_kubernetes_cluster.this.oidc_issuer_url
}

output "configure_kubectl" {
  description = "Get credentials (Entra ID login via kubelogin; no local admin account)."
  value       = "az aks get-credentials -g ${azurerm_resource_group.this.name} -n ${azurerm_kubernetes_cluster.this.name} && kubelogin convert-kubeconfig -l azurecli"
}

output "key_vault_uri" {
  description = "Key Vault URI for the External Secrets ClusterSecretStore (vaultUrl)."
  value       = azurerm_key_vault.this.vault_uri
}

output "external_secrets_client_id" {
  description = "Annotate the external-secrets ServiceAccount with azure.workload.identity/client-id = this."
  value       = azurerm_user_assigned_identity.external_secrets.client_id
}

output "observability_storage_account" {
  description = "Storage account for Loki and Tempo (loki.storage.azure.accountName / tempo storage_account_name)."
  value       = azurerm_storage_account.observability.name
}

output "loki_client_id" {
  description = "Annotate the loki ServiceAccount with azure.workload.identity/client-id = this."
  value       = azurerm_user_assigned_identity.observability["loki"].client_id
}

output "tempo_client_id" {
  description = "Annotate the tempo ServiceAccount with azure.workload.identity/client-id = this."
  value       = azurerm_user_assigned_identity.observability["tempo"].client_id
}

output "alb_controller_client_id" {
  description = "albController.podIdentity.clientID for the ALB controller chart."
  value       = azurerm_user_assigned_identity.alb_controller.client_id
}

output "agc_id" {
  description = "Gateway annotation alb.networking.azure.io/alb-id."
  value       = azurerm_application_load_balancer.this.id
}

output "agc_subnet_cidr" {
  description = "AGC proxy subnet; must match the AKS ipBlock in gitops/workloads/demo-app/networkpolicy.yaml."
  value       = one(azurerm_subnet.agc.address_prefixes)
}

output "gateway_fqdn" {
  description = "Public hostname of the AKS Gateway (curl http://<this>/)."
  value       = azurerm_application_load_balancer_frontend.public.fully_qualified_domain_name
}
