output "dropped_duplicate_rows" {
  description = "Whole-row duplicates that were deduplicated away (also surfaced as a check warning). Empty when the input data is clean."
  value       = local.duplicate_rows
}

output "item_counts" {
  description = "Map of watchlist name to the number of items created after deduplication."
  value       = { for name in keys(var.watchlists) : name => length(local.deduped_rows[name]) }
}

output "items" {
  description = "Map of item key (watchlist|content-hash) to the created item: watchlist, deterministic UUID name, id, and properties."
  value = {
    for k, i in azapi_resource.item : k => {
      watchlist  = local.items[k].watchlist
      name       = i.name
      id         = i.id
      properties = local.items[k].properties
    }
  }
}

output "search_key_duplicates" {
  description = "Distinct rows sharing an item_search_key value inside one watchlist (also surfaced as a check warning). Empty when the search key is unique."
  value       = local.search_key_duplicates
}

output "watchlist_ids" {
  description = "Map of watchlist name to its id."
  value       = { for k, w in azapi_resource.watchlist : k => w.id }
}

output "watchlist_ids_zipmap" {
  description = "Map of watchlist name to { name, id }, for easy composition with other modules."
  value       = { for k, w in azapi_resource.watchlist : k => { name = w.name, id = w.id } }
}

output "watchlists" {
  description = "Map of watchlist name to the watchlist, with the attribute names of azurerm_sentinel_watchlist: id, name, log_analytics_workspace_id, display_name, item_search_key, default_duration, description and labels."
  value = {
    for k, w in azapi_resource.watchlist : k => {
      id                         = w.id
      name                       = w.name
      log_analytics_workspace_id = local.workspace_id
      display_name               = coalesce(var.watchlists[k].display_name, k)
      item_search_key            = var.watchlists[k].item_search_key
      default_duration           = var.watchlists[k].default_duration
      description                = var.watchlists[k].description
      labels                     = var.watchlists[k].labels
    }
  }
}

output "workspace_id" {
  description = "The Log Analytics workspace id the watchlists landed in (parsed from an onboarding id when one was given)."
  value       = local.workspace_id
}
