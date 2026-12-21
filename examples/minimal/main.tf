# Minimal call: a fresh workspace onboarded to Sentinel and one watchlist with a couple of native
# rows. The watchlist module takes the sentinel module's onboarding_id, which makes the onboarding
# dependency explicit. Applied then destroyed in one CI run.
locals {
  location = lookup(var.regions, var.loc, "uksouth")
  rg_name  = "rg-${var.short}-${var.loc}-${terraform.workspace}-001"
  law_name = "log-${var.short}-${var.loc}-${terraform.workspace}-001"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 5.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

module "log_analytics" {
  source  = "libre-devops/log-analytics-workspace/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  log_analytics_workspaces = { (local.law_name) = {} }
}

module "sentinel" {
  source  = "libre-devops/sentinel/azurerm"
  version = "~> 5.0"

  workspace_id = module.log_analytics.workspace_ids[local.law_name]
}

module "sentinel_watchlist" {
  source = "../../"

  workspace_id = module.sentinel.onboarding_id

  watchlists = {
    "wl-blocked-ips" = {
      item_search_key = "ip"

      items = [
        { ip = "203.0.113.1", reason = "scanner" },
        { ip = "203.0.113.2", reason = "bruteforce" },
      ]
    }
  }
}
