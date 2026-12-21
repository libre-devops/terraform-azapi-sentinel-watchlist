provider "azurerm" {
  features {
    # The example is applied and destroyed in one run: purge the workspace rather than leave it
    # soft-deleted for 14 days.
    log_analytics_workspace {
      permanently_delete_on_destroy = true
    }
  }

  # azurerm 5 registers no resource providers by default, so name the ones this example needs: the
  # Log Analytics workspace, its Sentinel onboarding, and the watchlists.
  resource_providers_to_register = [
    "Microsoft.OperationalInsights",
    "Microsoft.SecurityInsights",
  ]

  storage_use_azuread = true
  use_oidc            = true
}

# azapi creates the watchlists and their items. The azurerm provider block above registers
# Microsoft.SecurityInsights and creates the resource group, the workspace and its onboarding.
provider "azapi" {
  use_oidc = true
}
