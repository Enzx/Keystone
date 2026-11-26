KeystoneSpec("Reset everything", function(T, ns)
  local R, U = ns.Reset, ns.Util
  local defaults = {
    plugins = {}, settings = {}, layout = {}, layoutPresets = {}, elements = {}, data = {},
    ui = { theme = "Modern Dark", accentMode = "theme", accent = "5B8CFF", density = "comfortable", alpha = 0.94 },
  }
  local function profile()
    return {
      plugins = { ["xp.bar"] = false },
      settings = { ["xp.bar"] = { fontSize = 14, showTooltip = false }, ["status.bar"] = { visibility = "[combat] hide; show" } },
      layout = { ["xp.bar"] = { point = "TOP", x = 0, y = -4 }, ["keystone.manager"] = { point = "CENTER", x = 10, y = 0 } },
      layoutPresets = { Raid = { layout = {}, saved = 1 } },
      elements = { ["xp.bar"] = { look = "bronze" } },
      data = { ["xp.bar"] = { session = 5 } },
      ui = { theme = "Parchment", accentMode = "theme", accent = "5B8CFF", density = "compact", alpha = 0.94,
        sections = { ["xp.bar"] = { Look = false } } },
    }
  end
  local p, char = profile(), { ["unit.frames"] = { scale = 1.2 } }

  local c = R.Count(p, defaults, char)
  T.eq(c, { settings = 4, layout = 1, elements = 1, ui = 3, total = 9 },
    "settings of the profile and the character, panels but the window, styles, Appearance values off their default")
  T.eq(R.Describe(c), "4 settings, 1 panel place, 1 element style and 3 Appearance choices")
  T.eq(R.Describe({ settings = 1, layout = 0, elements = 0, ui = 0 }), "1 setting")
  T.eq(R.Describe({ settings = 0, layout = 2, elements = 0, ui = 1 }), "2 panel places and 1 Appearance choice")
  T.eq(R.Describe({}), "")

  local snap = R.Apply(p, defaults, char)
  T.eq(p.settings, {}, "plugin settings cleared")
  T.eq(p.elements, {}, "element styles cleared")
  T.eq(p.ui, defaults.ui, "theme and Appearance back to the defaults")
  T.ok(p.ui ~= defaults.ui, "as a copy, so the defaults stay as they are")
  T.eq(p.layout, { ["keystone.manager"] = { point = "CENTER", x = 10, y = 0 } }, "only the Keystone window keeps its place")
  T.eq(char, {}, "this character's own settings cleared, in place")
  T.eq(p.plugins, { ["xp.bar"] = false }, "which plugins are on stays")
  T.eq(p.layoutPresets, { Raid = { layout = {}, saved = 1 } }, "layout presets stay")
  T.eq(p.data, { ["xp.bar"] = { session = 5 } }, "plugin data stays")
  T.eq(R.Count(p, defaults, char).total, 0, "nothing left to reset")

  -- Undo: everything comes back, but the window keeps where it was moved since.
  p.layout["keystone.manager"] = { point = "CENTER", x = 99, y = 0 }
  R.Restore(p, char, snap)
  local want = profile()
  want.layout["keystone.manager"] = { point = "CENTER", x = 99, y = 0 }
  T.eq(p, want, "the profile as it was")
  T.eq(char, { ["unit.frames"] = { scale = 1.2 } }, "and the character's settings")

  -- A profile without a saved window place gets none.
  local q = { settings = {}, layout = { a = { x = 1 } }, elements = {}, ui = U.DeepCopy(defaults.ui) }
  R.Apply(q, defaults, nil)
  T.eq(q.layout, {})
end)
