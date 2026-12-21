# A caller moving from terraform-azurerm-sentinel-watchlist changes only the module source: these
# blocks move each watchlist and each item to azapi_resource, keeping their ids, so nothing is
# recreated and no rule reading the watchlist sees it empty. The item keys and names are the azurerm
# module's, so every item lines up. azapi converts the state itself (MoveState, azapi 2.1.0 and
# later; 2.12.0 fixed the resource identity it hands back). See the README's "Moving from
# terraform-azurerm-sentinel-watchlist".
moved {
  from = azurerm_sentinel_watchlist.this
  to   = azapi_resource.watchlist
}

moved {
  from = azurerm_sentinel_watchlist_item.this
  to   = azapi_resource.item
}
