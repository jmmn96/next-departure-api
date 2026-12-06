
resource "azurerm_user_assigned_identity" "deploy" {
  location            = azurerm_resource_group.main.location
  name                = "id-${local.workload}-deploy-${local.region}"
  resource_group_name = azurerm_resource_group.main.name
}

resource "azurerm_role_assignment" "deploy_contributor" {
  principal_id         = azurerm_user_assigned_identity.deploy.principal_id
  scope                = azurerm_container_app.api.id
  role_definition_name = "Contributor"
}

resource "azurerm_federated_identity_credential" "deploy" {
  name                      = "fed-id-${local.workload}-deploy-${local.region}"
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = "https://token.actions.githubusercontent.com"
  subject                   = "repo:jmmn96@93673551/next-departure-api@1469135533:ref:refs/heads/main"
  user_assigned_identity_id = azurerm_user_assigned_identity.deploy.id
}

resource "azurerm_role_assignment" "kv_secrets_officer_deployer" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_user_assigned_identity" "app" {
  name                = "id-${local.workload}-app-${local.region}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
}

resource "azurerm_role_assignment" "kv_secrets_user_app" {
  # Scoped to the one secret the app needs, not the whole vault
  scope                = local.tfl_key_secret_resource_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.app.principal_id

  # Changing the scope replaces the assignment: create the new one first, so the app never loses access
  lifecycle {
    create_before_destroy = true
  }
}