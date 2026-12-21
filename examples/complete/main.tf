# Every feature of the module: a CSV-file watchlist exercising the full attribute surface, an
# inline-CSV watchlist proving the trim pipeline on messy data, and a native-items watchlist, all
# hanging off the sentinel module's onboarding_id. Applied then destroyed in one CI run.
locals {
  location = lookup(var.regions, var.loc, "uksouth")
  rg_name  = "rg-${var.short}-${var.loc}-${terraform.workspace}-002"
  law_name = "log-${var.short}-${var.loc}-${terraform.workspace}-002"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
  additional_tags = { Application = "terraform-azapi-sentinel-watchlist" }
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
    # A CSV file, the shape watchlists usually take: full attribute surface (display name,
    # duration, description, labels, source) and a search key validated against the header row.
    "wl-vip-users" = {
      item_search_key  = "upn"
      display_name     = "VIP users"
      default_duration = "P90D"
      description      = "High-value accounts referenced by analytics rules."
      labels           = ["identity", "vip"]
      source           = "vip-users.csv"

      csv_content = file("${path.module}/data/vip-users.csv")

      timeouts = { create = "45m" }
    }

    # Inline CSV with deliberately messy spacing: the module trims keys and values, so the rows
    # land clean (the same forgiving import the portal does, minus the manual upload).
    "wl-crown-jewels" = {
      item_search_key = "hostname"
      display_name    = "Crown jewel hosts"
      description     = "Servers whose alerts always escalate."

      csv_content = <<-CSV
        hostname , environment , owner
        sql-prd-001 , production , dba@example.com
        dc-prd-001 , production , identity@example.com
      CSV
    }

    # Native HCL rows for small or computed datasets: no CSV file to maintain.
    "wl-blocked-ips" = {
      item_search_key = "ip"
      display_name    = "Blocked egress IPs"
      labels          = ["network"]

      items = [
        { ip = "203.0.113.1", reason = "scanner", added_by = "platform@example.com" },
        { ip = "203.0.113.2", reason = "bruteforce", added_by = "platform@example.com" },
        { ip = "198.51.100.7", reason = "c2", added_by = "platform@example.com" },
      ]
    }
  }
}
