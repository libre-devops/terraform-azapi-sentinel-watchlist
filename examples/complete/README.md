<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Every feature of the module on a fresh Log Analytics workspace onboarded to Sentinel:

- a CSV file watchlist with every attribute (display name, duration, description, labels, source and
  a longer create timeout);
- an inline CSV with stray spaces in its header and values, which land trimmed;
- a native-rows watchlist, for small or computed data.

The environment comes from the Terraform workspace (`terraform.workspace`), not a variable. Run it
with `just e2e complete`, which applies the stack then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.12.0, < 3.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

No providers.

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_log_analytics"></a> [log\_analytics](#module\_log\_analytics) | libre-devops/log-analytics-workspace/azurerm | ~> 5.0 |
| <a name="module_rg"></a> [rg](#module\_rg) | libre-devops/rg/azurerm | ~> 5.0 |
| <a name="module_sentinel"></a> [sentinel](#module\_sentinel) | libre-devops/sentinel/azurerm | ~> 5.0 |
| <a name="module_sentinel_watchlist"></a> [sentinel\_watchlist](#module\_sentinel\_watchlist) | ../../ | n/a |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/azurerm | ~> 4.0 |

## Resources

No resources.

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Azure region code used in resource names (for example uks). | `string` | `"uks"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to Azure region slugs. | `map(string)` | <pre>{<br/>  "eus": "eastus",<br/>  "euw": "westeurope",<br/>  "uks": "uksouth",<br/>  "ukw": "ukwest"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_dropped_duplicate_rows"></a> [dropped\_duplicate\_rows](#output\_dropped\_duplicate\_rows) | Deduplicated rows (empty: the example data is clean). |
| <a name="output_item_counts"></a> [item\_counts](#output\_item\_counts) | Items created per watchlist after deduplication. |
| <a name="output_search_key_duplicates"></a> [search\_key\_duplicates](#output\_search\_key\_duplicates) | Ambiguous search-key values (empty: the example data is clean). |
| <a name="output_watchlist_ids"></a> [watchlist\_ids](#output\_watchlist\_ids) | Map of watchlist name to id. |
| <a name="output_watchlist_ids_zipmap"></a> [watchlist\_ids\_zipmap](#output\_watchlist\_ids\_zipmap) | Map of watchlist name to { name, id }. |
<!-- END_TF_DOCS -->
