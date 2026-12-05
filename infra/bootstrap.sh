#!/usr/bin/env bash

set -euo pipefail
cd "$(dirname "$0")" # move to folder where script lives
: "${TFL_APP_KEY:?export TFL_APP_KEY before running}" # check whether TFL_APP_KEY is set OR empty. -u would catch an unset variable, not empty
gh auth status

# Need to create identities first and add tfl app key to key vault before we can deploy the container app
terraform apply \
  -target=azurerm_key_vault.main \
  -target=azurerm_role_assignment.kv_secrets_officer_deployer \
  -target=azurerm_role_assignment.kv_secrets_user_app

KV_NAME="$(terraform output -raw key_vault_name)"

attempt=0
until az keyvault secret show --vault-name "$KV_NAME" --name tfl-app-key --output none || az keyvault secret set --vault-name "$KV_NAME" --name tfl-app-key --value "$TFL_APP_KEY" --output none
do 
    attempt=$((attempt + 1))
    [ "$attempt" -lt 10 ] || { echo "Gave up after 10 attempts" >&2; exit 1; } 
    echo "RBAC roles not propagated yet, try $attempt/10"; sleep 30
done

terraform apply

gh secret set AZURE_CLIENT_ID       --body "$(terraform output -raw azure_client_id)"
gh secret set AZURE_TENANT_ID       --body "$(terraform output -raw azure_tenant_id)"
gh secret set AZURE_SUBSCRIPTION_ID --body "$(terraform output -raw azure_subscription_id)"
gh variable set RESOURCE_GROUP        --body "$(terraform output -raw resource_group_name)"
gh variable set CONTAINER_APP         --body "$(terraform output -raw container_app_name)"
gh variable set APP_FQDN              --body "$(terraform output -raw container_app_fqdn)"

az containerapp registry set \
  --name "$(terraform output -raw container_app_name)" \
  --resource-group "$(terraform output -raw resource_group_name)" \
  --server ghcr.io