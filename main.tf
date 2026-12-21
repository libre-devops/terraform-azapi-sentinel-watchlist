# Microsoft Sentinel watchlists keyed by alias, through azapi. The azapi sister of
# terraform-azurerm-sentinel-watchlist, with the same inputs and outputs, for one gap in azurerm: it
# gives up when Sentinel answers "does not exist" for a watchlist it has only just created, which
# Sentinel can do for minutes, and longer when the workspace was recently deleted and recreated.
# Here every request retries that answer (var.retry) until the operation's timeout, and azapi
# retries the read straight after a create on its own.
#
# One resource per row, as in the azurerm module: a row removed from the data is removed from the
# watchlist. Uploading the rows in the watchlist's own request (rawContent) only ever appends on an
# update, so a removed row would stay.
locals {
  # The workspace id, parsed back out of an onboarding (onboardingStates) id when given one. Taking
  # the sentinel module's onboarding_id makes the onboarding dependency explicit in composition.
  workspace_id = can(regex("(?i)/providers/Microsoft.SecurityInsights/onboardingStates/", var.workspace_id)) ? regex("(?i)^(.*)/providers/Microsoft\\.SecurityInsights/onboardingStates/[^/]*$", var.workspace_id)[0] : var.workspace_id

  # Rows per watchlist: CSV decoded with keys AND values trimmed (portal exports and hand-edited
  # files carry stray spaces that otherwise become invisible lookup failures), or the native items.
  raw_items = {
    for name, w in var.watchlists : name => [
      for item in(w.csv_content != null ? csvdecode(w.csv_content) : coalesce(w.items, [])) : {
        for k, v in item : trimspace(k) => trimspace(v)
      }
    ]
  }

  # Identical rows grouped by a content hash over sorted keys, so column order never matters.
  # The ellipsis groups; the first row of each group is the one that ships.
  grouped_items = {
    for name, rows in local.raw_items : name => {
      for row in rows : md5(jsonencode({ for k in sort(keys(row)) : k => row[k] })) => row...
    }
  }

  # One row per group: the deduplicated set each watchlist actually gets.
  deduped_rows = {
    for name, groups in local.grouped_items : name => { for hash, rows in groups : hash => rows[0] }
  }

  # Whole-row duplicates that were dropped, reported by the no_duplicates check.
  duplicate_rows = flatten([
    for name, groups in local.grouped_items : [
      for hash, rows in groups : {
        watchlist   = name
        occurrences = length(rows)
        row         = rows[0]
      } if length(rows) > 1
    ]
  ])

  # Distinct rows that share a search-key value: legal, but search-key lookups (and watchlist joins
  # in KQL) become ambiguous, so the unique_search_key_values check reports them.
  search_key_duplicates = flatten([
    for name, rows in local.deduped_rows : [
      for v, matched in { for hash, row in rows : row[var.watchlists[name].item_search_key] => row... } : {
        watchlist        = name
        search_key_value = v
        occurrences      = length(matched)
      } if length(matched) > 1
    ]
  ])

  # The flat item map the resource iterates: keyed watchlist|hash (plan-known as long as the item
  # source is), with a deterministic UUID name derived from the row content so unchanged rows never
  # churn across runs. The keys and names are the azurerm module's, so a move keeps every item.
  items = merge([
    for name, rows in local.deduped_rows : {
      for hash, row in rows : "${name}|${hash}" => {
        watchlist  = name
        item_name  = uuidv5("url", jsonencode({ for k in sort(keys(row)) : k => row[k] }))
        properties = row
      }
    }
  ]...)
}

resource "azapi_resource" "watchlist" {
  for_each = var.watchlists

  type      = "Microsoft.SecurityInsights/watchlists@${var.watchlist_api_version}"
  parent_id = local.workspace_id
  name      = each.key

  body = {
    properties = {
      displayName = coalesce(each.value.display_name, each.key)
      # The only provider the API takes.
      provider        = "Microsoft"
      itemsSearchKey  = each.value.item_search_key
      defaultDuration = each.value.default_duration
      description     = each.value.description
      labels          = each.value.labels
      source          = each.value.source
    }
  }

  ignore_null_property      = true
  schema_validation_enabled = var.schema_validation_enabled

  # Nothing is read back from the response.
  response_export_values = []

  # A new search key replaces the watchlist, as it does in azurerm; every other property updates in
  # place. Null in state, as straight after a move from azurerm, never replaces.
  replace_triggers_external_values = { item_search_key = each.value.item_search_key }

  retry = var.retry

  timeouts {
    create = each.value.timeouts.create
    read   = each.value.timeouts.read
    update = each.value.timeouts.update
    delete = each.value.timeouts.delete
  }
}

resource "azapi_resource" "item" {
  for_each = local.items

  type      = "Microsoft.SecurityInsights/watchlists/watchlistItems@${var.watchlist_item_api_version}"
  parent_id = azapi_resource.watchlist[each.value.watchlist].id
  name      = each.value.item_name

  body = {
    properties = {
      itemsKeyValue = each.value.properties
    }
  }

  ignore_null_property      = true
  schema_validation_enabled = var.schema_validation_enabled

  # Nothing is read back from the response.
  response_export_values = []

  # Replacing a watchlist deletes its items in Azure. The items carry the watchlist's own trigger,
  # so they are replaced with it, not left in state pointing at rows that no longer exist.
  replace_triggers_external_values = { item_search_key = var.watchlists[each.value.watchlist].item_search_key }

  retry = var.retry

  timeouts {
    create = var.watchlists[each.value.watchlist].timeouts.create
    read   = var.watchlists[each.value.watchlist].timeouts.read
    update = var.watchlists[each.value.watchlist].timeouts.update
    delete = var.watchlists[each.value.watchlist].timeouts.delete
  }
}
