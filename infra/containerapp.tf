resource "azurerm_container_app_environment" "main" {
  name                       = "cae-${local.name_suffix}"
  location                   = azurerm_resource_group.main.location
  resource_group_name        = azurerm_resource_group.main.name
  logs_destination           = "log-analytics"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }
}

resource "azurerm_container_app" "api" {
  name                         = "ca-${local.name_suffix}"
  container_app_environment_id = azurerm_container_app_environment.main.id
  resource_group_name          = azurerm_resource_group.main.name
  revision_mode                = "Multiple"
  workload_profile_name        = "Consumption"
  max_inactive_revisions       = 5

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
      env {
        name  = "TIMEOUT"
        value = "10"
      }
      env {
        name  = "OVERGROUND_STATION_ID"
        value = "910GBLCHSRD"
      }
      env {
        name  = "TUBE_STATION_ID"
        value = "940GZZLUBLR"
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
