variable "retry" {
  description = <<-EOT
    Errors to retry until the operation's timeout, on every request the module makes: reads,
    writes and deletes. Off (null) by default: azapi already retries throttling, server errors, and
    a read that finds nothing straight after a create. A pattern that matches a not-found answer is
    refused, because azapi retries it on reads and deletes too and, when the timeout comes, fails
    the request rather than treating the watchlist as gone. The intervals default to azapi's: a
    first wait of 10 seconds, growing to at most 180. azapi 2.14.0 takes multiplier and
    randomization_factor but does not use them.
  EOT
  type = object({
    error_message_regex  = list(string)
    interval_seconds     = optional(number)
    max_interval_seconds = optional(number)
    multiplier           = optional(number)
    randomization_factor = optional(number)
  })
  default = null

  validation {
    condition     = var.retry == null ? true : alltrue([for r in var.retry.error_message_regex : can(regexall(r, ""))])
    error_message = "Every retry.error_message_regex entry must be a valid regular expression."
  }

  # Sentinel's not-found answer as azapi sees it: the status line, the error code and the message.
  validation {
    condition = var.retry == null ? true : alltrue([
      for r in try(var.retry.error_message_regex, []) : length(try(regexall(r, "RESPONSE 404: 404 Not Found\nERROR CODE: NotFound\n{\"error\":{\"code\":\"404\",\"message\":\"Resource 'wl' does not exist. Watchlist 'wl' does not exist!\"}}"), [])) == 0
    ])
    error_message = "A retry.error_message_regex entry matches a not-found answer. azapi would retry it on reads and deletes as well, then fail when the timeout comes rather than treat the watchlist as gone, so a watchlist deleted outside Terraform would fail every plan."
  }
}

variable "schema_validation_enabled" {
  description = <<-EOT
    Validate each request against the schema embedded in the azapi provider at plan. On by default:
    that schema has the default api-versions. Turn it off only to use an api-version newer than the
    provider's schema.
  EOT
  type        = bool
  default     = true
  nullable    = false
}

variable "watchlist_api_version" {
  description = "api-version for Microsoft.SecurityInsights/watchlists. The default, 2025-09-01, is the newest stable version."
  type        = string
  default     = "2025-09-01"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.watchlist_api_version))
    error_message = "watchlist_api_version must be an Azure api-version such as 2025-09-01."
  }
}

variable "watchlist_item_api_version" {
  description = "api-version for Microsoft.SecurityInsights/watchlists/watchlistItems. The default, 2025-09-01, is the newest stable version."
  type        = string
  default     = "2025-09-01"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.watchlist_item_api_version))
    error_message = "watchlist_item_api_version must be an Azure api-version such as 2025-09-01."
  }
}

variable "watchlists" {
  description = <<-EOT
    Watchlists keyed by name (the Sentinel alias). Items come from ONE source per watchlist:

    - `csv_content`: a CSV string with a header row (pass a file with `file("./data.csv")`). Keys
      and values are trimmed, so portal-exported CSVs with stray spaces import cleanly.
    - `items`: native HCL rows as a list of string maps, when the data is small or computed.

    Each row is one item resource, so a row removed from the data is removed from the watchlist.
    Rows are deduplicated by full content (first occurrence wins) and the dropped duplicates are
    surfaced by the `no_duplicates` check as a warning; the `unique_search_key_values` check
    likewise warns when two different rows share the same `item_search_key` value. Item names are
    deterministic UUIDs derived from the row content, so re-running Terraform never churns unchanged
    items. Keep the item source plan-known (a literal, a file, or a var): content from resource
    attributes makes the item keys unknown at plan time and for_each rejects that.

    Changing `item_search_key` replaces the watchlist and its items; every other field updates in
    place. `source` is the file name the portal shows for the watchlist. `timeouts` apply to the
    watchlist and its items; a key left unset uses the provider's default (30 minutes to create,
    update and delete, 5 to read).
  EOT

  type = map(object({
    item_search_key = string

    display_name     = optional(string)
    default_duration = optional(string)
    description      = optional(string)
    labels           = optional(list(string))
    source           = optional(string)

    csv_content = optional(string)
    items       = optional(list(map(string)))

    timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for name in keys(var.watchlists) : can(regex("^[0-9a-zA-Z-_]{1,64}$", name))])
    error_message = "Each watchlist name (map key) must be 1 to 64 characters of letters, digits, dashes, and underscores."
  }

  validation {
    condition     = alltrue([for w in values(var.watchlists) : !(w.csv_content != null && w.items != null)])
    error_message = "A watchlist takes its items from csv_content or items, not both."
  }

  validation {
    condition     = alltrue([for w in values(var.watchlists) : w.csv_content == null ? true : can(csvdecode(w.csv_content))])
    error_message = "csv_content must be parseable CSV with a header row."
  }

  validation {
    condition = alltrue([
      for w in values(var.watchlists) : alltrue([
        for item in w.csv_content != null ? csvdecode(w.csv_content) : coalesce(w.items, []) :
        contains([for k in keys(item) : trimspace(k)], w.item_search_key)
      ])
    ])
    error_message = "Every item row must contain the item_search_key column (check the CSV header spelling; keys are compared after trimming)."
  }

  validation {
    condition     = alltrue([for w in values(var.watchlists) : w.default_duration == null ? true : can(regex("^-?P", w.default_duration))])
    error_message = "default_duration must be an ISO8601 duration (for example P30D or PT12H)."
  }
}

variable "workspace_id" {
  description = <<-EOT
    The workspace the watchlists land in. Accepts either the Log Analytics workspace id or, better,
    the sentinel module's onboarding_id (an onboardingStates id): the workspace id is parsed back
    out of it, and taking the onboarding id makes the Sentinel onboarding dependency explicit in
    composition.
  EOT

  type     = string
  nullable = false

  validation {
    condition     = can(regex("(?i)/providers/Microsoft.OperationalInsights/workspaces/[^/]+$", var.workspace_id)) || can(regex("(?i)/providers/Microsoft.OperationalInsights/workspaces/[^/]+/providers/Microsoft.SecurityInsights/onboardingStates/", var.workspace_id))
    error_message = "workspace_id must be a Log Analytics workspace id or a Sentinel onboarding (onboardingStates) id."
  }
}
