mock_provider "azuread" {
  mock_data "azuread_client_config" {
    defaults = {
      object_id = "00000000-0000-0000-0000-0000000000a1"
      tenant_id = "00000000-0000-0000-0000-0000000000d1"
    }
  }

  mock_resource "azuread_application" {
    defaults = {
      id        = "/applications/00000000-0000-0000-0000-0000000000b1"
      client_id = "00000000-0000-0000-0000-0000000000c1"
    }
  }

  mock_resource "azuread_service_principal" {
    defaults = {
      id        = "/servicePrincipals/00000000-0000-0000-0000-0000000000e1"
      object_id = "00000000-0000-0000-0000-0000000000e1"
    }
  }
}

mock_provider "azurerm" {
  mock_data "azurerm_subscription" {
    defaults = {
      id        = "/subscriptions/00000000-0000-0000-0000-000000000001"
      tenant_id = "00000000-0000-0000-0000-0000000000d1"
    }
  }
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000001"
}

# The default stays the client secret, so a caller from before the authentication input keeps it.
run "a_secret_connection_creates_and_hands_over_the_secret" {
  command = apply

  assert {
    condition     = length(azuread_service_principal_password.costfluent) == 1 && length(time_rotating.secret) == 1
    error_message = "The default authentication must create the client secret and its timer."
  }

  assert {
    condition     = length(azuread_application_federated_identity_credential.costfluent) == 0
    error_message = "A secret connection must add no federated credential."
  }

  assert {
    condition     = sort(keys(nonsensitive(output.credentials))) == tolist(["appId", "password", "tenant"])
    error_message = "A secret connection's credentials must be the tenant, the app and the password."
  }

  assert {
    condition     = output.secret_expires_at != null && output.secret_rotates_at != null
    error_message = "A secret connection must say when its secret expires and rotates."
  }
}

# The switch from the secret state above replaces neither the application nor its service principal:
# their ids stay the ones Costfluent's connection and every role assignment already name. A replaced
# resource's id is unknown in the plan, which fails these assertions.
run "switching_a_secret_connection_to_federated_keeps_the_application_and_its_principal" {
  command = plan

  variables {
    authentication      = "federated"
    federation_issuer   = "https://accounts.google.com"
    federation_subject  = "104729000000000001"
    federation_audience = "api://AzureADTokenExchange"
    # OpenTofu 1.12 resolves a run's output only in a variables block, never in an assert condition.
    secret_connection_client_id = run.a_secret_connection_creates_and_hands_over_the_secret.client_id
  }

  assert {
    condition = (
      azuread_application.costfluent.id == "/applications/00000000-0000-0000-0000-0000000000b1"
      && output.client_id == var.secret_connection_client_id
    )
    error_message = "Switching to the federated credential must keep the application and its client id."
  }

  assert {
    condition     = azuread_service_principal.costfluent.object_id == "00000000-0000-0000-0000-0000000000e1"
    error_message = "Switching to the federated credential must keep the service principal every role assignment names."
  }
}

# A module applied with the secret and then switched keeps nothing to rotate and hands Costfluent a
# map without a secret, which Costfluent checks before it replaces the stored one.
run "a_federated_connection_trusts_costfluent_and_holds_no_secret" {
  command = apply

  variables {
    authentication      = "federated"
    federation_issuer   = "https://accounts.google.com"
    federation_subject  = "104729000000000001"
    federation_audience = "api://AzureADTokenExchange"
  }

  assert {
    condition     = length(azuread_service_principal_password.costfluent) == 0 && length(time_rotating.secret) == 0
    error_message = "A federated connection must create no client secret and no timer."
  }

  assert {
    condition = (
      azuread_application_federated_identity_credential.costfluent[0].application_id == azuread_application.costfluent.id
      && azuread_application_federated_identity_credential.costfluent[0].issuer == "https://accounts.google.com"
      && azuread_application_federated_identity_credential.costfluent[0].subject == "104729000000000001"
      && azuread_application_federated_identity_credential.costfluent[0].audiences == tolist(["api://AzureADTokenExchange"])
    )
    error_message = "The federated credential must trust exactly the issuer, subject and audience given, on the module's application."
  }

  assert {
    condition = output.credentials == tomap({
      tenant         = "00000000-0000-0000-0000-0000000000d1"
      appId          = "00000000-0000-0000-0000-0000000000c1"
      authentication = "federated"
    })
    error_message = "A federated connection's credentials must be the tenant, the app and the method, with no password."
  }

  assert {
    condition = nonsensitive(jsondecode(output.credentials_json) == {
      tenant         = "00000000-0000-0000-0000-0000000000d1"
      appId          = "00000000-0000-0000-0000-0000000000c1"
      authentication = "federated"
    })
    error_message = "credentials_json must hold the same map as credentials."
  }

  assert {
    condition     = output.secret_expires_at == null && output.secret_rotates_at == null
    error_message = "A federated connection has no secret to expire or rotate."
  }
}

run "a_federated_connection_without_its_subject_is_refused" {
  command = plan

  variables {
    authentication      = "federated"
    federation_issuer   = "https://accounts.google.com"
    federation_audience = "api://AzureADTokenExchange"
  }

  expect_failures = [var.federation_subject]
}

run "an_unknown_method_is_refused" {
  command = plan

  variables {
    authentication = "certificate"
  }

  expect_failures = [var.authentication]
}
