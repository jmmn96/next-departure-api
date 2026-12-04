resource "azurerm_container_app_environment" "main" {
  name                       = "cae-${local.name_suffix}"
  location                   = azurerm_resource_group.main.location
  resource_group_name        = azurerm_resource_group.main.name
  logs_destination           = "log-analytics"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
}

resource "azurerm_container_app" "api" {
  name                         = "ca-${local.name_suffix}"
  container_app_environment_id = azurerm_container_app_environment.main.id
  resource_group_name          = azurerm_resource_group.main.name
  revision_mode                = "Multiple"

  template {
    container {
      name   = "nextdep-api"
      image  = "mcr.microsoft.com/k8se/quickstart:latest"
      cpu    = 0.25
      memory = "0.5Gi"
      env {
        name        = "TFL_APP_KEY"
        secret_name = local.tfl_key_secret_name
      }
    }

  }

  secret {
    name                = local.tfl_key_secret_name
    identity            = azurerm_user_assigned_identity.app.id
    key_vault_secret_id = local.tfl_key_secret_id
  }

  identity {
    type = "UserAssigned"
    identity_ids = [
      azurerm_user_assigned_identity.app.id
    ]
  }

  ingress {
    external_enabled = true
    target_port      = 8000

    traffic_weight {
      percentage      = 100
      latest_revision = true
    }
  }

  lifecycle {
    ignore_changes = [
      template[0].container[0].image,
      ingress[0].traffic_weight
    ]
  }

  depends_on = [
    azurerm_role_assignment.kv_secrets_user_app
  ]
}

resource "azurerm_user_assigned_identity" "gh_action" {
    location = local.location
    name = "id-${local.workload}-gh_action-${local.region}"
    resource_group_name = azurerm_resource_group.main.name
}

resource "azurerm_role_assignment" "contributor" {
    principal_id = azurerm_user_assigned_identity.gh_action.object_id
    scope = azurerm_resource_group.main.id
    role_definition_name = "Contributor"
}

resource "azurerm_federated_identity_credential" "main" {
    name = "fed-id-${local.workload}-gh_action-${local.region}"
    audience = ["api://AzureADTokenExchange"]
    issuer = "https://token.actions.githubusercontent.com"
    subject = "repo:jmmn96@93673551/next-departure-api@1469135533:ref:refs/heads/main"
    user_assigned_identity_id = azurerm_user_assigned_identity.gh_action.id
}

