KeystoneSpec("Layout: visibility rules", function(T, ns)
  local L = ns.Layout
  T.eq(L.ParseVisibility("[combat] show; [mod:alt] show; fade"), {
    { conds = { "combat" }, action = "show" },
    { conds = { "mod:alt" }, action = "show" },
    { conds = {}, action = "fade" },
  })
  T.eq(L.ParseVisibility("[group, nocombat] hide; show"), {
    { conds = { "group", "nocombat" }, action = "hide" },
    { conds = {}, action = "show" },
  })
  T.eq(L.ParseVisibility(""), { { conds = {}, action = "show" } })
  T.eq((L.ParseVisibility("[combat] explode")), nil)
  T.ok(L.ValidateVisibility("[nocombat,mouseover] show; fade"))
  T.ok(not L.ValidateVisibility("[flying] show"))
  T.ok(L.IsDynamic(L.ParseVisibility("[mouseover] show; hide")))
  T.ok(not L.IsDynamic(L.ParseVisibility("[combat] show; hide")))
end)
