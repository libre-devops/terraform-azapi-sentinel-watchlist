# check blocks run after every plan and apply and warn (without blocking) on configuration that would
# quietly misbehave.

# Identical rows are deduplicated (first occurrence wins) rather than failing the run, but silent
# data loss is how watchlists rot: this check lists exactly what was dropped.
check "no_duplicates" {
  assert {
    condition     = length(local.duplicate_rows) == 0
    error_message = "Duplicate watchlist rows were deduplicated (first occurrence kept): ${jsonencode(local.duplicate_rows)}"
  }
}

# Distinct rows sharing a search-key value upload fine, but every lookup against the search key
# (including KQL watchlist joins) becomes ambiguous. Usually it means the wrong column was chosen
# as item_search_key or the data needs cleaning.
check "unique_search_key_values" {
  assert {
    condition     = length(local.search_key_duplicates) == 0
    error_message = "Rows share item_search_key values inside one watchlist: ${jsonencode(local.search_key_duplicates)}"
  }
}
