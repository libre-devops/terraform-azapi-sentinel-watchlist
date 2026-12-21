output "item_counts" {
  description = "Items created per watchlist after deduplication."
  value       = module.sentinel_watchlist.item_counts
}

output "watchlist_ids" {
  description = "Map of watchlist name to id."
  value       = module.sentinel_watchlist.watchlist_ids
}
