<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>


# Terraform Azure Sentinel Watchlist (azapi)

CSV-driven Microsoft Sentinel watchlists through azapi: they import cleanly, deduplicate loudly,
never churn, and update in place.

[![CI](https://github.com/libre-devops/terraform-azapi-sentinel-watchlist/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azapi-sentinel-watchlist/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azapi-sentinel-watchlist?sort=semver&label=release)](https://github.com/libre-devops/terraform-azapi-sentinel-watchlist/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azapi-sentinel-watchlist)](./LICENSE)

---

## Overview

The azapi sister of
[terraform-azurerm-sentinel-watchlist](https://github.com/libre-devops/terraform-azurerm-sentinel-watchlist),
with the same inputs, outputs and checks, so a caller switches by changing only the module source.
It differs where azurerm falls short:

- **Changes update in place.** azurerm replaces a watchlist, and so every row in it, on any change.
  Here only a new search key replaces it; a new display name, description, labels or duration is
  an update.
- **The read after a create waits.** Straight after creating a watchlist, Sentinel can say it does
  not exist. azurerm fails the apply on that ("Root object was present, but now absent"); azapi
  retries the read until the create timeout.
- **The api-versions are inputs**, 2025-09-01 by default, where azurerm 5.16.0 uses 2022-11-01.

**A workspace rebuilt under the same name.** When a workspace is deleted and created again under
its old name, Sentinel can go on resolving the name to the deleted workspace for well over an hour:
it answers `does not exist` for watchlists at random, and tries to run analytics rule queries
against the old workspace. No retry cures that. Rebuild under a new name, or wait.

The rest is as in the azurerm module:

- **CSV in, watchlist out.** `csv_content = file("./data.csv")`, or native HCL rows through `items`.
  Keys and values are trimmed, so portal exports and hand-edited files import cleanly.
- **One resource per row.** A row removed from the data is removed from the watchlist. Item names
  are UUIDs derived from the row content, so unchanged rows never churn.
- **Duplicates are handled, not hidden.** Identical rows are deduplicated (first wins) and listed by
  a `check` warning; a second check flags distinct rows sharing an `item_search_key` value.
- **Validation before Azure sees it.** The search key must be a column, the CSV must parse,
  `default_duration` must be an ISO8601 duration, and a watchlist takes one item source.
- **Explicit onboarding.** `workspace_id` takes the sentinel module's `onboarding_id` (or a plain
  workspace id), so the onboarding ordering is visible in composition.

Sentinel can also take a watchlist's rows in the request that creates it (`rawContent`), but a later
upload only appends, so a row removed from the file would stay in the watchlist. That is why this
module keeps one resource per row.

## Usage

```hcl
module "sentinel" {
  source  = "libre-devops/sentinel/azurerm"
  version = "~> 5.0"

  workspace_id = module.log_analytics.workspace_ids["log-ldo-uks-prd-001"]
}

module "sentinel_watchlist" {
  source  = "libre-devops/sentinel-watchlist/azapi"
  version = "~> 5.0"

  workspace_id = module.sentinel.onboarding_id

  watchlists = {
    "wl-vip-users" = {
      item_search_key  = "upn"
      display_name     = "VIP users"
      default_duration = "P90D"
      labels           = ["identity", "vip"]

      csv_content = file("${path.module}/data/vip-users.csv")
    }

    "wl-blocked-ips" = {
      item_search_key = "ip"

      items = [
        { ip = "203.0.113.1", reason = "scanner" },
        { ip = "203.0.113.2", reason = "bruteforce" },
      ]
    }
  }
}
```

The calling stack needs `provider "azapi" {}`. Keep the item source plan-known (a literal, a
`file()`, or a variable): content read from resource attributes makes the item keys unknown at plan
time and `for_each` rejects that.

## Same interface as the azurerm module

Every input, output and check of terraform-azurerm-sentinel-watchlist (5.0.1) is here with the same
name: `workspace_id`, `watchlists` (with `item_search_key`, `display_name`, `default_duration`,
`description`, `labels`, `csv_content` and `items`), the `dropped_duplicate_rows`, `item_counts`,
`items`, `search_key_duplicates`, `watchlist_ids`, `watchlist_ids_zipmap`, `watchlists` and
`workspace_id` outputs, and the `no_duplicates` and `unique_search_key_values` checks.

Added:

| Name | Kind | Default | Purpose |
|------|------|---------|---------|
| `retry` | input | `null` | errors every request retries until its timeout; a pattern that matches a not-found answer is refused |
| `watchlists[*].source` | input | unset | the file name the portal shows for the watchlist |
| `watchlists[*].timeouts` | input | `{}` | create, read, update and delete, for the watchlist and its items; unset keys are azapi's defaults |
| `watchlist_api_version`, `watchlist_item_api_version` | input | `2025-09-01` | the api-versions, bumpable without a module release |
| `schema_validation_enabled` | input | `true` | azapi's embedded schema check at plan; turn it off only for an api-version newer than the provider's schema |

Different:

- **Updates in place.** azurerm replaces a watchlist (and so empties it) on any change. Here only a
  new `item_search_key` replaces it, with its items; a new display name, description, label,
  duration or source is one PUT of the watchlist.
- **The `watchlists` output** carries the attribute names of `azurerm_sentinel_watchlist` (`id`,
  `name`, `log_analytics_workspace_id`, `display_name`, `item_search_key`, `default_duration`,
  `description` and `labels`), not the azapi resource.

## Retries

azapi retries throttling, server errors, and a read that finds nothing straight after a create, on
its own. `retry` adds errors of your own, retried on every request the module makes until the
operation's timeout (30 minutes to create, update or delete, 5 to read). It is off by default.

A pattern that matches a not-found answer is refused at plan. azapi would retry that answer on
reads and deletes as well, and when the timeout came it would fail the request rather than treat
the watchlist as gone: a watchlist deleted outside Terraform would fail every plan, and a destroy
of one already gone would fail. 5.0.0 retried Sentinel's `does not exist` by default and did both.
Upgrading from 5.0.0 needs no change, unless you set such a pattern yourself: then remove it. azapi
keeps a resource's retry in state and refreshes with that, so a watchlist 5.0.0 made keeps the old
retry until the next apply writes the new one. If one goes missing before then, its refresh fails
whatever the configuration says: `terraform state rm` it, then plan again.

## ARM calls

The module makes the calls azurerm 5.16.0 makes for `azurerm_sentinel_watchlist` and
`azurerm_sentinel_watchlist_item`:

| azurerm | This module |
|---------|-------------|
| PUT the watchlist at 2022-11-01 with its display name, provider `Microsoft`, search key, and the description, labels and duration when set | `azapi_resource.watchlist` at `watchlist_api_version`, the same body (unset values left out) plus `source` when set |
| PUT each item with its row as `itemsKeyValue` | `azapi_resource.item` at `watchlist_item_api_version`, the same body |
| ForceNew on every watchlist argument | a replacement on a new search key; every other change is a PUT |
| GET on read, DELETE on destroy | the same |

## Moving from terraform-azurerm-sentinel-watchlist

A move should not recreate a watchlist: while it is recreated, it is empty, and every analytics rule
reading it sees nothing. This module carries `moved` blocks (`moved.tf`) from
`azurerm_sentinel_watchlist.this` to `azapi_resource.watchlist` and from
`azurerm_sentinel_watchlist_item.this` to `azapi_resource.item`, with the azurerm module's item keys
and names. Terraform 1.8 and later support a `moved` block across resource types when the target
provider implements state moves; azapi does from 2.1.0, and 2.12.0 fixed the resource identity it
hands back, hence `>= 2.12.0`.

1. Plan the azurerm module call first: it should show no changes, so the state matches Azure.
2. Change only the source (and version) to this module. Keep the module call's name and the
   `watchlists` keys, so the addresses line up.
3. Make sure `workspace_id` matches the workspace segment of the watchlists' ids **exactly, casing
   included**. azapi compares `parent_id` and `name` with case, and a difference forces a
   replacement.
4. Add `provider "azapi" {}` to the calling stack and run `terraform init -upgrade`.
5. Plan. Expect each watchlist and item to be `updated in-place (moved from ...)`, and **0 to add,
   0 to destroy**. Stop if the plan shows any replacement or destroy.
6. Apply. Each in-place update is one PUT of the same body.

[`tests/move.tftest.hcl`](./tests/move.tftest.hcl) builds a watchlist and its item with the released
azurerm module (mocked) and plans this module against the same state: both keep their ids, and
`terraform test -verbose` shows "updated in-place (moved from ...)" and "0 to add, 2 to change, 0 to
destroy". Without `moved.tf` the test fails.

## Examples

- [`examples/minimal`](./examples/minimal) - a workspace onboarded to Sentinel and one watchlist
  with two native rows.
- [`examples/complete`](./examples/complete) - a CSV file watchlist with every attribute, an inline
  CSV with messy spacing, and a native-rows watchlist.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, and `just docs` (the
plan/apply/destroy recipes mirror the action, including the storage firewall dance; `just e2e`
applies an example then always destroys it, defaulting to `minimal`, so nothing is left running).
Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in a table
here so the reason is auditable.

There are currently **no exceptions**: the module and its examples scan clean.

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here recording the reason. Both the file and
the table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.12.0, < 3.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azapi"></a> [azapi](#provider\_azapi) | >= 2.12.0, < 3.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azapi_resource.item](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource.watchlist](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_retry"></a> [retry](#input\_retry) | Errors to retry until the operation's timeout, on every request the module makes: reads,<br/>writes and deletes. Off (null) by default: azapi already retries throttling, server errors, and<br/>a read that finds nothing straight after a create. A pattern that matches a not-found answer is<br/>refused, because azapi retries it on reads and deletes too and, when the timeout comes, fails<br/>the request rather than treating the watchlist as gone. The intervals default to azapi's: a<br/>first wait of 10 seconds, growing to at most 180. azapi 2.14.0 takes multiplier and<br/>randomization\_factor but does not use them. | <pre>object({<br/>    error_message_regex  = list(string)<br/>    interval_seconds     = optional(number)<br/>    max_interval_seconds = optional(number)<br/>    multiplier           = optional(number)<br/>    randomization_factor = optional(number)<br/>  })</pre> | `null` | no |
| <a name="input_schema_validation_enabled"></a> [schema\_validation\_enabled](#input\_schema\_validation\_enabled) | Validate each request against the schema embedded in the azapi provider at plan. On by default:<br/>that schema has the default api-versions. Turn it off only to use an api-version newer than the<br/>provider's schema. | `bool` | `true` | no |
| <a name="input_watchlist_api_version"></a> [watchlist\_api\_version](#input\_watchlist\_api\_version) | api-version for Microsoft.SecurityInsights/watchlists. The default, 2025-09-01, is the newest stable version. | `string` | `"2025-09-01"` | no |
| <a name="input_watchlist_item_api_version"></a> [watchlist\_item\_api\_version](#input\_watchlist\_item\_api\_version) | api-version for Microsoft.SecurityInsights/watchlists/watchlistItems. The default, 2025-09-01, is the newest stable version. | `string` | `"2025-09-01"` | no |
| <a name="input_watchlists"></a> [watchlists](#input\_watchlists) | Watchlists keyed by name (the Sentinel alias). Items come from ONE source per watchlist:<br/><br/>- `csv_content`: a CSV string with a header row (pass a file with `file("./data.csv")`). Keys<br/>  and values are trimmed, so portal-exported CSVs with stray spaces import cleanly.<br/>- `items`: native HCL rows as a list of string maps, when the data is small or computed.<br/><br/>Each row is one item resource, so a row removed from the data is removed from the watchlist.<br/>Rows are deduplicated by full content (first occurrence wins) and the dropped duplicates are<br/>surfaced by the `no_duplicates` check as a warning; the `unique_search_key_values` check<br/>likewise warns when two different rows share the same `item_search_key` value. Item names are<br/>deterministic UUIDs derived from the row content, so re-running Terraform never churns unchanged<br/>items. Keep the item source plan-known (a literal, a file, or a var): content from resource<br/>attributes makes the item keys unknown at plan time and for\_each rejects that.<br/><br/>Changing `item_search_key` replaces the watchlist and its items; every other field updates in<br/>place. `source` is the file name the portal shows for the watchlist. `timeouts` apply to the<br/>watchlist and its items; a key left unset uses the provider's default (30 minutes to create,<br/>update and delete, 5 to read). | <pre>map(object({<br/>    item_search_key = string<br/><br/>    display_name     = optional(string)<br/>    default_duration = optional(string)<br/>    description      = optional(string)<br/>    labels           = optional(list(string))<br/>    source           = optional(string)<br/><br/>    csv_content = optional(string)<br/>    items       = optional(list(map(string)))<br/><br/>    timeouts = optional(object({<br/>      create = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_workspace_id"></a> [workspace\_id](#input\_workspace\_id) | The workspace the watchlists land in. Accepts either the Log Analytics workspace id or, better,<br/>the sentinel module's onboarding\_id (an onboardingStates id): the workspace id is parsed back<br/>out of it, and taking the onboarding id makes the Sentinel onboarding dependency explicit in<br/>composition. | `string` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_dropped_duplicate_rows"></a> [dropped\_duplicate\_rows](#output\_dropped\_duplicate\_rows) | Whole-row duplicates that were deduplicated away (also surfaced as a check warning). Empty when the input data is clean. |
| <a name="output_item_counts"></a> [item\_counts](#output\_item\_counts) | Map of watchlist name to the number of items created after deduplication. |
| <a name="output_items"></a> [items](#output\_items) | Map of item key (watchlist\|content-hash) to the created item: watchlist, deterministic UUID name, id, and properties. |
| <a name="output_search_key_duplicates"></a> [search\_key\_duplicates](#output\_search\_key\_duplicates) | Distinct rows sharing an item\_search\_key value inside one watchlist (also surfaced as a check warning). Empty when the search key is unique. |
| <a name="output_watchlist_ids"></a> [watchlist\_ids](#output\_watchlist\_ids) | Map of watchlist name to its id. |
| <a name="output_watchlist_ids_zipmap"></a> [watchlist\_ids\_zipmap](#output\_watchlist\_ids\_zipmap) | Map of watchlist name to { name, id }, for easy composition with other modules. |
| <a name="output_watchlists"></a> [watchlists](#output\_watchlists) | Map of watchlist name to the watchlist, with the attribute names of azurerm\_sentinel\_watchlist: id, name, log\_analytics\_workspace\_id, display\_name, item\_search\_key, default\_duration, description and labels. |
| <a name="output_workspace_id"></a> [workspace\_id](#output\_workspace\_id) | The Log Analytics workspace id the watchlists landed in (parsed from an onboarding id when one was given). |
<!-- END_TF_DOCS -->
