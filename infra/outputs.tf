
output "key_vault_name" {
  value = azurerm_key_vault.main.name
}

output "next_dep_identity" {
  value = azurerm_user_assigned_identity.app.id
}
# --- Values the GitHub workflow needs (store as repo *variables*, not secrets: none are sensitive) ---

output "azure_client_id" {
  description = "Client ID of the deploy identity, for azure/login (AZURE_CLIENT_ID)"
  value       = azurerm_user_assigned_identity.deploy.client_id
}

output "azure_tenant_id" {
  description = "Entra tenant ID, for azure/login (AZURE_TENANT_ID)"
  value       = data.azurerm_client_config.current.tenant_id
}

output "azure_subscription_id" {
  description = "Subscription ID, for azure/login (AZURE_SUBSCRIPTION_ID)"
  value       = data.azurerm_client_config.current.subscription_id
}

output "resource_group_name" {
  description = "Resource group holding the container app"
  value       = azurerm_resource_group.main.name
}

output "container_app_name" {
  description = "Container app the pipeline deploys revisions to"
  value       = azurerm_container_app.api.name
}

output "container_app_fqdn" {
  description = "Public hostname of the app, for the smoke test"
  value       = azurerm_container_app.api.ingress[0].fqdn
}
