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
