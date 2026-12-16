# The credential field names are the contract Costfluent validates against: the credential fields
# it requires of an Azure connection for each way it signs in. Renaming one here
# breaks every connection made with this module, and Costfluent's own build checks it.
locals {
  secret_credentials = {
    tenant   = data.azuread_client_config.current.tenant_id
    appId    = azuread_application.costfluent.client_id
    password = one(azuread_service_principal_password.costfluent[*].value)
  }

  federated_credentials = {
    tenant         = data.azuread_client_config.current.tenant_id
    appId          = azuread_application.costfluent.client_id
    authentication = "federated"
  }

  # Maps, because the two objects differ in their fields and a conditional must return one type.
  credentials = local.federated ? tomap(local.federated_credentials) : tomap(local.secret_credentials)
}

# The federated map names no attribute of the federated credential, so without depends_on a
# costfluent_provider reading it could be updated before the credential exists, and Costfluent's
# check of it would fail while the switch deletes the secret.
output "credentials" {
  description = "Credential fields for the Costfluent Azure connection."
  sensitive   = true
  value       = local.credentials
  depends_on  = [azuread_application_federated_identity_credential.costfluent]
}

output "credentials_json" {
  description = "The same credentials as a JSON object, ready to paste into Costfluent."
  sensitive   = true
  value       = jsonencode(local.credentials)
  depends_on  = [azuread_application_federated_identity_credential.costfluent]
}

output "tenant_id" {
  description = "Microsoft Entra tenant the application was registered in."
  value       = data.azuread_client_config.current.tenant_id
}

output "client_id" {
  description = "Application (client) ID of the registration Costfluent authenticates as."
  value       = azuread_application.costfluent.client_id
}

output "service_principal_object_id" {
  description = "Object ID of the service principal holding the role assignments."
  value       = azuread_service_principal.costfluent.object_id
}

output "subscription_id" {
  description = "Subscription the connection is anchored on."
  value       = var.subscription_id
}

output "subscription_display_name" {
  description = "Display name of that subscription, to confirm the right one was targeted."
  value       = data.azurerm_subscription.target.display_name
}

output "assigned_roles" {
  description = "Roles assigned to the service principal on every subscription and management group in assignment_scopes."
  value       = sort(keys(azurerm_role_assignment.costfluent))
}

output "assignment_scopes" {
  description = "Resource IDs of every subscription and management group the roles are assigned on, sorted."
  value = sort(concat(
    [data.azurerm_subscription.target.id],
    [for subscription in data.azurerm_subscription.additional : subscription.id],
    [for group in data.azurerm_management_group.scope : group.id],
  ))
}

output "secret_expires_at" {
  description = "RFC3339 instant the client secret stops working. The first apply at or after secret_rotates_at replaces it before this instant. Null when authentication is \"federated\", which creates no secret."
  value       = one(azuread_service_principal_password.costfluent[*].end_date)
}

output "secret_rotates_at" {
  description = "RFC3339 instant from which an apply replaces the client secret, secret_rotation_days_before_expiry days before secret_expires_at. An apply before it leaves the secret alone. Null when authentication is \"federated\"."
  value       = one(time_rotating.secret[*].rotation_rfc3339)
}
