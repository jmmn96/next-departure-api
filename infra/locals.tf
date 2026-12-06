locals {
  workload                   = "nextdep"
  region                     = "uksouth"
  location                   = "UK South"
  name_suffix                = "${local.workload}-${local.region}"
  tfl_key_secret_name        = "tfl-app-key"
  tfl_key_secret_id          = "${azurerm_key_vault.main.vault_uri}secrets/${local.tfl_key_secret_name}"
  tfl_key_secret_resource_id = "${azurerm_key_vault.main.id}/secrets/${local.tfl_key_secret_name}"
}
