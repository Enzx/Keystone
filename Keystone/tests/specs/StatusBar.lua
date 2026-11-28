-- Status bar layout and text (Keystone_StatusBar/Pack.lua). Offline-only: the plugin loads on demand in-game.
local KNOWN = { "a", "b", "c", "d" }

KeystoneSpec("Status bar: the order splits at |, unknown items are refused", function(T, ns)
  local P = ns.StatusPack
  local l, r = P.ParseOrder("a, b | c", KNOWN)
  T.eq(table.concat(l, ","), "a,b")
  T.eq(table.concat(r, ","), "c,d", "items left out join the right group")
  l, r = P.ParseOrder("c b", KNOWN)
  T.eq(table.concat(l, ","), "c,b", "no |: all on the left, spaces separate too")
  T.eq(table.concat(r, ","), "a,d")
  l, r = P.ParseOrder("| a", KNOWN)
  T.eq(#l, 0)
  T.eq(r[1], "a")
  l = P.ParseOrder("a, a", KNOWN)
  T.eq(#l, 1, "duplicates once")
  T.eq(P.ValidOrder("a, zz", KNOWN), false)
  T.eq(select(2, P.ValidOrder("a, zz", KNOWN)), "unknown item 'zz'", "the message names the word")
  T.eq(P.ValidOrder("a | b | c", KNOWN), false)
  T.eq(P.ValidOrder("", KNOWN), true)
end)

KeystoneSpec("Status bar: content-sized row with the XP bar between the groups", function(T, ns)
  local P = ns.StatusPack
  local out = P.Layout({ left = { 10, 20 }, right = { 30 }, gap = 5, pad = 2 })
  T.eq(out.left[1].x, 2)
  T.eq(out.left[2].x, 17)
  T.eq(out.right[1].x, 42)
  T.eq(out.width, 74)
  out = P.Layout({ left = { 10 }, right = { 30 }, gap = 5, pad = 2, xp = { place = "fill", width = 100 } })
  T.eq(out.xp.x, 17)
  T.eq(out.xp.w, 100)
  T.eq(out.right[1].x, 122)
  T.eq(out.width, 154)
  out = P.Layout({ left = { 10 }, right = {}, gap = 5, pad = 2, xp = { place = "start", width = 100 } })
  T.eq(out.xp.x, 2)
  T.eq(out.left[1].x, 107)
end)

KeystoneSpec("Status bar: full width, groups at both ends, the XP bar fills the middle", function(T, ns)
  local P = ns.StatusPack
  local out = P.Layout({ left = { 10, 10 }, right = { 20 }, gap = 4, pad = 6, width = 400 })
  T.eq(out.left[1].x, 6)
  T.eq(out.right[1].x, 374, "right-aligned")
  T.eq(out.xp, nil)
  out = P.Layout({ left = { 10, 10 }, right = { 20 }, gap = 4, pad = 6, width = 400, xp = { place = "fill", width = 100 } })
  T.eq(out.xp.x, 34)
  T.eq(out.xp.w, 336)
  out = P.Layout({ left = { 10 }, right = { 20 }, gap = 4, pad = 6, width = 400, xp = { place = "end", width = 100 } })
  T.eq(out.xp.x, 294)
  T.eq(out.right[1].x, 270, "right group ends before the XP bar")
  out = P.Layout({ left = { 160 }, right = { 160 }, gap = 4, pad = 6, width = 400, xp = { place = "fill", width = 100 } })
  T.eq(out.xp, nil, "no room: the XP bar is left out")
end)

KeystoneSpec("Status bar: latency tiers", function(T, ns)
  local P = ns.StatusPack
  T.eq(P.LatencyTier(80), "good")
  T.eq(P.LatencyTier(180), "fair")
  T.eq(P.LatencyTier(300), "poor")
end)

KeystoneSpec("Status bar: gold scope", function(T, ns)
  local P = ns.StatusPack
  local me = { key = "Me", faction = "Horde" }
  T.eq(P.CountsGold({ key = "Alt", faction = "Alliance" }, "all", me), true)
  T.eq(P.CountsGold({ key = "Alt", faction = "Alliance" }, "faction", me), false)
  T.eq(P.CountsGold({ key = "Alt", faction = "Horde" }, "faction", me), true)
  T.eq(P.CountsGold({ key = "Alt", faction = "Horde" }, "self", me), false)
  T.eq(P.CountsGold({ key = "Me", faction = "Horde" }, "self", me), true)
end)

KeystoneSpec("Status bar: too narrow for both groups, cells drop from the end of the order", function(T, ns)
  local P = ns.StatusPack
  -- Free span 100 - 2 * 6 = 88.
  local out = P.Layout({ left = { 20, 20 }, right = { 20, 20 }, gap = 4, pad = 6, width = 100 })
  T.eq(#out.left, 2)
  T.eq(#out.right, 1, "the right group's last cell goes first")
  T.eq(out.right[1].x, 74, "the rest stays right-aligned")
  out = P.Layout({ left = { 30, 30 }, right = { 20 }, gap = 4, pad = 6, width = 70 })
  T.eq(#out.right, 0, "then the whole right group")
  T.eq(#out.left, 1, "then the left group from its end")
  T.eq(out.left[1].x, 6)
  out = P.Layout({ left = { 20, 20 }, right = { 20 }, gap = 4, pad = 6, width = 80 })
  T.eq(#out.left + #out.right, 3, "an exact fit keeps every cell")
end)

-- The secure buttons go away before combat when the rules may hide the bar then: the host's reading of the rules
-- (ctx:RulesMayHide(rule, "combat") is Layout.MayApply(rule, "hide", "combat")), which replaced the bar's own reader.
KeystoneSpec("Status bar: do the visibility rules hide the bar in combat", function(T, ns)
  local function hides(rule) return ns.Layout.MayApply(rule, "hide", "combat") end
  T.eq(hides("[combat] hide; show"), true)
  T.eq(hides("show"), false)
  T.eq(hides(""), false, "no rules: shown")
  T.eq(hides("[nocombat] hide; show"), false)
  T.eq(hides("[mod:alt] show; hide"), true, "hidden in combat unless alt is held")
  T.eq(hides("[combat] show; hide"), false, "a sure clause decides first")
  T.eq(hides("[combat, mounted] hide; fade"), true, "might apply in combat")
  T.eq(hides("fade; hide"), false, "an unconditional clause ends the rules")
  T.eq(ns.StatusPack.HidesInCombat, nil, "the bar has no reader of its own any more")
end)
