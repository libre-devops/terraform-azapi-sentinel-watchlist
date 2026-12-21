# Plan-time tests for the module. The azapi provider is mocked, so no credentials and no cloud
# calls are needed:
#   terraform init -backend=false && terraform test
#
# A mocked provider still runs azapi's own configuration validation (resource ids, and the embedded
# schema, since schema_validation_enabled is true by default), so every body below has passed
# azapi's schema for 2025-09-01. The items take their watchlist's id as parent_id, so the mocked id
# is watchlist-shaped. Watchlists have no location, and a mock would otherwise make one up, a
# different one at plan and at apply.

mock_provider "azapi" {
  override_during = plan

  mock_resource "azapi_resource" {
    defaults = {
      id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-001/providers/Microsoft.SecurityInsights/watchlists/wl-mock"
      location = ""
    }
  }
}

variables {
  workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-001"
}

# A CSV-driven watchlist: messy portal-style CSV (stray spaces in headers and values) imports
# cleanly, items get deterministic UUID names, and the display name defaults to the map key.
run "csv_watchlist" {
  command = apply

  variables {
    watchlists = {
      "wl-vip-users" = {
        item_search_key = "upn"
        description     = "High-value accounts."
        labels          = ["identity", "vip"]

        csv_content = <<-CSV
          upn , display_name , department
          alice@example.com , Alice Example , Finance
          bob@example.com , Bob Example , Legal
        CSV
      }
    }
  }

  assert {
    condition     = azapi_resource.watchlist["wl-vip-users"].body.properties.displayName == "wl-vip-users"
    error_message = "displayName should default to the map key."
  }

  assert {
    condition     = azapi_resource.watchlist["wl-vip-users"].body.properties.provider == "Microsoft"
    error_message = "provider should be Microsoft, the only value the API takes."
  }

  assert {
    condition     = azapi_resource.watchlist["wl-vip-users"].parent_id == var.workspace_id
    error_message = "The watchlist should be created in the workspace."
  }

  assert {
    condition     = azapi_resource.watchlist["wl-vip-users"].type == "Microsoft.SecurityInsights/watchlists@2025-09-01"
    error_message = "The watchlist should use the default api-version."
  }

  assert {
    condition     = length(azapi_resource.item) == 2
    error_message = "Both CSV rows should become items."
  }

  assert {
    condition = alltrue([
      for i in values(azapi_resource.item) :
      can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", i.name))
    ])
    error_message = "Item names should be deterministic UUIDs."
  }

  assert {
    condition = alltrue([
      for i in values(azapi_resource.item) : i.type == "Microsoft.SecurityInsights/watchlists/watchlistItems@2025-09-01"
    ])
    error_message = "The items should use the default api-version."
  }

  assert {
    condition = anytrue([
      for i in values(azapi_resource.item) :
      i.body.properties.itemsKeyValue["upn"] == "alice@example.com" && i.body.properties.itemsKeyValue["display_name"] == "Alice Example"
    ])
    error_message = "CSV keys and values should be trimmed of stray spaces."
  }

  assert {
    condition     = output.item_counts["wl-vip-users"] == 2
    error_message = "item_counts should report the deduplicated row count."
  }
}

# Native HCL items instead of CSV, plus every top-level watchlist attribute.
run "native_items_watchlist" {
  command = apply

  variables {
    watchlists = {
      "wl-blocked-ips" = {
        item_search_key  = "ip"
        display_name     = "Blocked IPs"
        default_duration = "P30D"
        description      = "Egress blocks."
        labels           = ["network"]
        source           = "blocked-ips.csv"

        items = [
          { ip = "203.0.113.1", reason = "scanner" },
          { ip = "203.0.113.2", reason = "bruteforce" },
        ]
      }
    }
  }

  assert {
    condition     = azapi_resource.watchlist["wl-blocked-ips"].body.properties.displayName == "Blocked IPs"
    error_message = "An explicit display_name should win over the map key."
  }

  assert {
    condition     = azapi_resource.watchlist["wl-blocked-ips"].body.properties.defaultDuration == "P30D"
    error_message = "default_duration should pass through."
  }

  assert {
    condition     = azapi_resource.watchlist["wl-blocked-ips"].body.properties.source == "blocked-ips.csv"
    error_message = "source should pass through."
  }

  assert {
    condition     = azapi_resource.watchlist["wl-blocked-ips"].body.properties.labels == tolist(["network"])
    error_message = "labels should pass through."
  }

  assert {
    condition     = length(azapi_resource.item) == 2
    error_message = "Both native rows should become items."
  }

  assert {
    condition     = output.watchlists["wl-blocked-ips"].display_name == "Blocked IPs" && output.watchlists["wl-blocked-ips"].item_search_key == "ip"
    error_message = "The watchlists output should carry azurerm_sentinel_watchlist's attribute names."
  }
}

# Unset optional properties are left out of the request, as azurerm leaves them out.
run "unset_properties_are_left_out" {
  command = apply

  variables {
    watchlists = {
      "wl-bare" = {
        item_search_key = "ip"
        items           = [{ ip = "203.0.113.1" }]
      }
    }
  }

  assert {
    condition     = azapi_resource.watchlist["wl-bare"].ignore_null_property
    error_message = "Null properties should be left out of the request."
  }

  assert {
    condition = (
      azapi_resource.watchlist["wl-bare"].body.properties.description == null &&
      azapi_resource.watchlist["wl-bare"].body.properties.labels == null &&
      azapi_resource.watchlist["wl-bare"].body.properties.defaultDuration == null &&
      azapi_resource.watchlist["wl-bare"].body.properties.source == null
    )
    error_message = "Unset description, labels, default_duration and source should be null in the body."
  }
}

# No retry of the module's own by default: azapi already retries the read straight after a create.
run "no_retry_by_default" {
  command = apply

  variables {
    watchlists = {
      "wl-retry" = {
        item_search_key = "ip"
        items           = [{ ip = "203.0.113.1" }]
      }
    }
  }

  assert {
    condition     = azapi_resource.watchlist["wl-retry"].retry == null
    error_message = "The watchlist should carry no retry of the module's own by default."
  }

  assert {
    condition     = alltrue([for i in values(azapi_resource.item) : i.retry == null])
    error_message = "The items should carry no retry of the module's own by default."
  }
}

# A retry of the caller's own reaches the watchlist and every item.
run "retry_passes_through" {
  command = apply

  variables {
    retry = {
      error_message_regex = ["ConflictingOperation"]
      interval_seconds    = 5
    }

    watchlists = {
      "wl-own-retry" = {
        item_search_key = "ip"
        items           = [{ ip = "203.0.113.1" }]
      }
    }
  }

  assert {
    condition     = azapi_resource.watchlist["wl-own-retry"].retry.error_message_regex == tolist(["ConflictingOperation"])
    error_message = "The caller's retry should reach the watchlist."
  }

  assert {
    condition     = alltrue([for i in values(azapi_resource.item) : i.retry.error_message_regex == tolist(["ConflictingOperation"]) && i.retry.interval_seconds == 5])
    error_message = "The caller's retry should reach every item."
  }
}

# A new search key replaces the watchlist and its items; the triggers carry it on both.
run "search_key_is_the_replace_trigger" {
  command = apply

  variables {
    watchlists = {
      "wl-trigger" = {
        item_search_key = "ip"
        items           = [{ ip = "203.0.113.1" }]
      }
    }
  }

  assert {
    condition     = azapi_resource.watchlist["wl-trigger"].replace_triggers_external_values.item_search_key == "ip"
    error_message = "The watchlist's replace trigger should be its search key."
  }

  assert {
    condition     = alltrue([for i in values(azapi_resource.item) : i.replace_triggers_external_values.item_search_key == "ip"])
    error_message = "The items should carry their watchlist's replace trigger."
  }
}

# api-versions and timeouts pass through, and the items take their watchlist's timeouts.
run "api_versions_and_timeouts_pass_through" {
  command = apply

  variables {
    watchlist_api_version      = "2025-07-01-preview"
    watchlist_item_api_version = "2025-07-01-preview"

    watchlists = {
      "wl-versions" = {
        item_search_key = "ip"
        items           = [{ ip = "203.0.113.1" }]
        timeouts        = { create = "45m", read = "10m" }
      }
    }
  }

  assert {
    condition     = azapi_resource.watchlist["wl-versions"].type == "Microsoft.SecurityInsights/watchlists@2025-07-01-preview"
    error_message = "watchlist_api_version should set the watchlist's api-version."
  }

  assert {
    condition     = alltrue([for i in values(azapi_resource.item) : i.type == "Microsoft.SecurityInsights/watchlists/watchlistItems@2025-07-01-preview"])
    error_message = "watchlist_item_api_version should set the items' api-version."
  }

  assert {
    condition     = azapi_resource.watchlist["wl-versions"].timeouts.create == "45m" && azapi_resource.watchlist["wl-versions"].timeouts.read == "10m"
    error_message = "The watchlist should take its timeouts."
  }

  assert {
    condition     = alltrue([for i in values(azapi_resource.item) : i.timeouts.create == "45m" && i.timeouts.read == "10m"])
    error_message = "The items should take their watchlist's timeouts."
  }
}

# Duplicate rows are deduplicated, reported by the check, and exported.
run "flags_duplicate_rows" {
  command = apply

  variables {
    watchlists = {
      "wl-dupes" = {
        item_search_key = "upn"
        items = [
          { upn = "alice@example.com", dept = "Finance" },
          { upn = "alice@example.com", dept = "Finance" },
          { upn = "bob@example.com", dept = "Legal" },
        ]
      }
    }
  }

  expect_failures = [check.no_duplicates]

  assert {
    condition     = length(azapi_resource.item) == 2
    error_message = "The duplicate row should be dropped (first occurrence wins)."
  }

  assert {
    condition     = length(output.dropped_duplicate_rows) == 1 && output.dropped_duplicate_rows[0].occurrences == 2
    error_message = "The dropped duplicate should be exported with its occurrence count."
  }
}

# Distinct rows sharing a search-key value are flagged (but still uploaded).
run "flags_search_key_duplicates" {
  command = apply

  variables {
    watchlists = {
      "wl-ambiguous" = {
        item_search_key = "upn"
        items = [
          { upn = "alice@example.com", dept = "Finance" },
          { upn = "alice@example.com", dept = "Legal" },
        ]
      }
    }
  }

  expect_failures = [check.unique_search_key_values]

  assert {
    condition     = length(azapi_resource.item) == 2
    error_message = "Distinct rows sharing a search-key value should still upload."
  }

  assert {
    condition     = length(output.search_key_duplicates) == 1 && output.search_key_duplicates[0].search_key_value == "alice@example.com"
    error_message = "The ambiguous search-key value should be exported."
  }
}

# An onboarding (onboardingStates) id is accepted and parsed back to the workspace id.
run "parses_onboarding_id" {
  command = apply

  variables {
    workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-001/providers/Microsoft.SecurityInsights/onboardingStates/default"

    watchlists = {
      "wl-onboarded" = {
        item_search_key = "ip"
        items           = [{ ip = "203.0.113.9" }]
      }
    }
  }

  assert {
    condition     = azapi_resource.watchlist["wl-onboarded"].parent_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-001"
    error_message = "The workspace id should be parsed out of the onboarding id."
  }

  assert {
    condition     = output.workspace_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-001"
    error_message = "The workspace_id output should be the parsed workspace id."
  }
}

# Both csv_content and items on one watchlist is rejected.
run "rejects_both_sources" {
  command = plan

  variables {
    watchlists = {
      bad = {
        item_search_key = "ip"
        csv_content     = "ip\n203.0.113.1\n"
        items           = [{ ip = "203.0.113.2" }]
      }
    }
  }

  expect_failures = [var.watchlists]
}

# A CSV without the search-key column is rejected.
run "rejects_missing_search_key_column" {
  command = plan

  variables {
    watchlists = {
      bad = {
        item_search_key = "upn"
        csv_content     = "ip,reason\n203.0.113.1,scanner\n"
      }
    }
  }

  expect_failures = [var.watchlists]
}

# A malformed default_duration is rejected.
run "rejects_bad_duration" {
  command = plan

  variables {
    watchlists = {
      bad = {
        item_search_key  = "ip"
        default_duration = "30 days"
        items            = [{ ip = "203.0.113.1" }]
      }
    }
  }

  expect_failures = [var.watchlists]
}

# A workspace_id that is neither a workspace nor an onboarding id is rejected.
run "rejects_wrong_workspace_id" {
  command = plan

  variables {
    workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-x/providers/Microsoft.KeyVault/vaults/kv-x"

    watchlists = {}
  }

  expect_failures = [var.workspace_id]
}

# An api-version that is not one is rejected.
run "rejects_bad_api_version" {
  command = plan

  variables {
    watchlist_api_version = "latest"
    watchlists            = {}
  }

  expect_failures = [var.watchlist_api_version]
}

# A retry pattern that is not a regular expression is rejected at plan, not at the first retry.
run "rejects_bad_retry_regex" {
  command = plan

  variables {
    retry      = { error_message_regex = ["(unclosed"] }
    watchlists = {}
  }

  expect_failures = [var.retry]
}

# 5.0.0's default retried Sentinel's not-found answer, which made a destroy of a watchlist already
# gone fail at the delete timeout. Such a pattern is now refused at plan.
run "rejects_not_found_retry" {
  command = plan

  variables {
    retry      = { error_message_regex = ["Resource '[^']+' does not exist"] }
    watchlists = {}
  }

  expect_failures = [var.retry]
}

# A broader pattern that would catch the 404 is refused as well.
run "rejects_status_code_retry" {
  command = plan

  variables {
    retry      = { error_message_regex = ["ConflictingOperation", "404"] }
    watchlists = {}
  }

  expect_failures = [var.retry]
}
