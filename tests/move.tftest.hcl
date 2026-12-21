# The route from terraform-azurerm-sentinel-watchlist: the first run builds a watchlist and its item
# with the released azurerm module (mocked), the second plans this module against the same state.
# moved.tf must carry both across as in-place changes, never replacements: a replaced watchlist is
# empty in Sentinel until its items are written again, and every rule reading it sees nothing.
#
# The ids are not mocked for azapi here, so the ids asserted below can only have come from the
# azurerm state. Without moved.tf the second run fails: the azurerm resources would be destroyed
# and new ones created. Terraform test cannot assert plan actions; `terraform test -verbose` prints
# "will be updated in-place" with "(moved from azurerm_sentinel_watchlist.this[...])" and
# "(moved from azurerm_sentinel_watchlist_item.this[...])", and "0 to add, 2 to change, 0 to
# destroy".

mock_provider "azurerm" {
  mock_resource "azurerm_sentinel_watchlist" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-001/providers/Microsoft.SecurityInsights/watchlists/wl-blocked-ips"
    }
  }

  mock_resource "azurerm_sentinel_watchlist_item" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-001/providers/Microsoft.SecurityInsights/watchlists/wl-blocked-ips/watchlistItems/6d7a8b5e-0000-5000-8000-000000000001"
    }
  }
}

mock_provider "azapi" {
  override_during = plan
}

variables {
  workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-001"

  watchlists = {
    "wl-blocked-ips" = {
      item_search_key = "ip"
      display_name    = "Blocked IPs"
      items           = [{ ip = "203.0.113.1", reason = "scanner" }]
    }
  }
}

run "azurerm_module_watchlist" {
  state_key = "watchlist"

  module {
    source  = "libre-devops/sentinel-watchlist/azurerm"
    version = "5.0.1"
  }
}

run "moves_to_azapi_without_replacement" {
  command   = plan
  state_key = "watchlist"

  assert {
    condition     = azapi_resource.watchlist["wl-blocked-ips"].id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-001/providers/Microsoft.SecurityInsights/watchlists/wl-blocked-ips"
    error_message = "The watchlist should keep the azurerm module's id: it must move, not be created again."
  }

  assert {
    condition     = one(values(azapi_resource.item)).id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-001/providers/Microsoft.SecurityInsights/watchlists/wl-blocked-ips/watchlistItems/6d7a8b5e-0000-5000-8000-000000000001"
    error_message = "The item should keep the azurerm module's id: it must move, not be created again."
  }

  assert {
    condition     = one(values(azapi_resource.item)).body.properties.itemsKeyValue["reason"] == "scanner"
    error_message = "The moved item should carry the same row."
  }
}
