
output "key_vault_name" {
  value = azurerm_key_vault.main.name
}

output "next_dep_identity" {
  value = azurerm_user_assigned_identity.app.id
}