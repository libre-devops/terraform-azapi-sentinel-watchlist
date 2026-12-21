output "dropped_duplicate_rows" {
  description = "Deduplicated rows (empty: the example data is clean)."
  value       = module.sentinel_watchlist.dropped_duplicate_rows
}

output "item_counts" {
  description = "Items created per watchlist after deduplication."
  value       = module.sentinel_watchlist.item_counts
}

output "search_key_duplicates" {
  description = "Ambiguous search-key values (empty: the example data is clean)."
  value       = module.sentinel_watchlist.search_key_duplicates
}

output "watchlist_ids" {
  description = "Map of watchlist name to id."
  value       = module.sentinel_watchlist.watchlist_ids
}

output "watchlist_ids_zipmap" {
  description = "Map of watchlist name to { name, id }."
  value       = module.sentinel_watchlist.watchlist_ids_zipmap
}
