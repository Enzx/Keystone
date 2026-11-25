-- Element looks and style (UI/Elements.lua), the bar kit's look modes, the "Element styles" import/export part
-- and the first-run prompt's timing. Pure, runs offline and in game.
local LOOKS = {
  { key = "blizzard", label = "Blizzard", hint = "the game's own bar art" },
  { key = "bronze", label = "Bronze" },
  { key = "minimal", label = "Minimal" },
}

KeystoneSpec("Elements: Match theme comes first, then the looks the client can draw", function(T, ns)
  local E = ns.Elements
  local offered = E.Offered(LOOKS, function() return true end)
  T.eq(#offered, 4)
  T.eq(offered[1], { key = "theme", label = "Match theme" })
  T.eq(offered[2], { key = "blizzard", label = "Blizzard", hint = "the game's own bar art" })
  T.eq(offered[4].key, "minimal")
  -- A look whose art is missing is left out.
  offered = E.Offered(LOOKS, function(l) return l.key ~= "blizzard" end)
  T.eq(#offered, 3)
  T.eq(offered[2].key, "bronze")
  -- No looks: Match theme alone. Bad entries, repeats and a declared "theme" are skipped.
  T.eq(E.Offered(nil), { { key = "theme", label = "Match theme" } })
  offered = E.Offered({ { key = "theme", label = "Mine" }, "bronze", { label = "no key" }, { key = "" },
    { key = "minimal" }, { key = "minimal", label = "Again" } })
  T.eq(offered, { { key = "theme", label = "Match theme" }, { key = "minimal", label = "minimal" } })
end)

KeystoneSpec("Elements: the stored look is drawn only while it is offered", function(T, ns)
  local E = ns.Elements
  local all = E.Offered(LOOKS, function() return true end)
  local noArt = E.Offered(LOOKS, function(l) return l.key ~= "blizzard" end)
  T.eq(E.Effective(all, "bronze"), "bronze")
  T.eq(E.Effective(all, "blizzard"), "blizzard")
  T.eq(E.Effective(noArt, "blizzard"), nil, "missing art: Match theme")
  T.eq(E.Effective(all, "gold"), nil, "a look the element doesn't have")
  T.eq(E.Effective(all, "theme"), nil)
  T.eq(E.Effective(all, nil), nil)
  T.eq(E.Effective(all, 5), nil)
end)

KeystoneSpec("Elements: entries keep only real choices", function(T, ns)
  local E = ns.Elements
  T.eq(E.Clean(nil), nil)
  T.eq(E.Clean({}), nil)
  T.eq(E.Clean({ look = "theme" }), nil, "Match theme is stored as nothing")
  T.eq(E.Clean({ look = "", advanced = { font = "", statusbar = false } }), nil)
  T.eq(E.Clean({ look = "bronze", advanced = { font = "Friz", glow = "x", border = "" } }),
    { look = "bronze", advanced = { font = "Friz" } })
  -- With: one change, the entry passed in untouched.
  local entry = { look = "bronze", advanced = { font = "Friz" } }
  T.eq(E.With(entry, "look", "minimal"), { look = "minimal", advanced = { font = "Friz" } })
  T.eq(E.With(entry, "look", "theme"), { advanced = { font = "Friz" } })
  T.eq(E.With(entry, "font", nil), { look = "bronze" })
  T.eq(E.With(entry, "statusbar", "Flat"), { look = "bronze", advanced = { font = "Friz", statusbar = "Flat" } })
  T.eq(E.With(entry, "nonsense", "x"), entry)
  T.eq(entry, { look = "bronze", advanced = { font = "Friz" } }, "unchanged")
  T.eq(E.With(nil, "look", "bronze"), { look = "bronze" })
  T.eq(E.With({ look = "bronze" }, "look", nil), nil)
  -- Count: the look and the advanced fields asked about.
  T.eq(E.Count(nil), 0)
  T.eq(E.Count({ look = "bronze", advanced = { font = "Friz", border = "Gold" } }), 3)
  T.eq(E.Count({ look = "bronze", advanced = { font = "Friz", border = "Gold" } }, { "font" }), 2)
end)

KeystoneSpec("Elements: bar looks draw in the right mode on this client", function(T, ns)
  local W = ns.Widgets
  T.eq(W.BarMode(nil, false, true), "theme")
  T.eq(W.BarMode(nil, true, true), "blizzard", "a Blizzard theme's bars wear the art")
  T.eq(W.BarMode(nil, true, false), "theme", "no art on the client")
  T.eq(W.BarMode("blizzard", false, true), "blizzard", "the Blizzard look whatever the theme")
  T.eq(W.BarMode("blizzard", false, false), "theme", "missing art falls back")
  T.eq(W.BarMode("bronze", true, true), "bronze")
  T.eq(W.BarMode("minimal", true, false), "minimal")
  T.eq(W.BarMode("gold", false, true), "theme")
end)

KeystoneSpec("Elements: the Element styles part is checked on import", function(T, ns)
  local S = ns.Share
  T.ok(S.PART_BY_ID.elements ~= nil, "a part of its own")
  local parts, warnings = S.Sanitize({ elements = { elements = {
    ["xp.bar"] = { look = "bronze", advanced = { font = "Friz Quadrata TT", statusbar = "Keystone Flat" } },
    ["status.bar"] = { look = "bad look!", advanced = { glow = "x", border = "a|cffff0000b" } },
    ["bad|id"] = { look = "minimal" },
    ["xp.info"] = "minimal",
  } } })
  T.eq(parts.elements.elements, {
    ["xp.bar"] = { look = "bronze", advanced = { font = "Friz Quadrata TT", statusbar = "Keystone Flat" } },
    ["status.bar"] = { advanced = {} },
  })
  local text = table.concat(warnings, "\n")
  for _, needle in ipairs({ "status.bar.look", "status.bar.advanced.glow", "status.bar.advanced.border", "bad|id", "xp.info" }) do
    T.ok(text:find(needle, 1, true), "warns about " .. needle)
  end
  -- Export and import round trip; Apply replaces the part, Restore puts it back.
  local profile = { elements = { ["xp.bar"] = { look = "minimal" } } }
  local payload = S.Collect(profile, { elements = true }, {})
  local read = assert(S.Read(assert(S.Encode(payload))))
  T.eq(read.present, { "elements" })
  T.eq(read.parts.elements.elements, { ["xp.bar"] = { look = "minimal" } })
  local target = { elements = { ["status.bar"] = { look = "minimal" } } }
  local changes = S.Diff(target, read.parts, { elements = true }, { elements = {} })
  T.eq(#changes, 2)
  local snap = S.Apply(target, read.parts, { elements = true }, { elements = {} })
  T.eq(target.elements, { ["xp.bar"] = { look = "minimal" } })
  S.Restore(target, snap)
  T.eq(target.elements, { ["status.bar"] = { look = "minimal" } })
end)

KeystoneSpec("Elements: the first-run prompt waits for the world", function(T, ns)
  local Welcome = ns.Welcome
  T.eq(Welcome.CanShow(true, false, false), true)
  T.eq(Welcome.CanShow(true, true, false), false, "not over combat")
  T.eq(Welcome.CanShow(true, false, true), false, "not over a loading screen")
  T.eq(Welcome.CanShow(false, false, false), false, "decided already")
  T.eq(Welcome.CanShow(nil, false, false), false)
  T.eq(#Welcome.THEMES, 4)
end)
