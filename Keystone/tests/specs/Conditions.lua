-- The host's conditions for rules (UI/Layout.lua: party, the kind of instance, the role you play), the picked role,
-- and data options (UI/Settings.lua, Core/Share.lua): the parts the unit frames' layouts stand on. Offline-only: the
-- game's functions are stubbed for each check and put back after it.
local function withGlobals(stubs, fn)
  local saved = {}
  for k, v in pairs(stubs) do saved[k] = { v = rawget(_G, k) } _G[k] = v end
  local ok, err = pcall(fn)
  for k, s in pairs(saved) do _G[k] = s.v end
  if not ok then error(err, 0) end
end

local function game(o)
  return {
    InCombatLockdown = function() return o.combat or false end,
    UnitAffectingCombat = function() return o.combat or false end,
    IsInGroup = function() return o.group or o.raid or false end,
    IsInRaid = function() return o.raid or false end,
    IsInInstance = function() return o.instance ~= nil, o.instance or "none" end,
    IsMounted = function() return o.mounted or false end,
    IsResting = function() return o.resting or false end,
    UnitGroupRolesAssigned = function() return o.assigned or "NONE" end,
    UnitExists = function() return false end,
  }
end

KeystoneSpec("Conditions: party, instances and roles", function(T, ns)
  local L = ns.Layout
  local char = ns.Storage.char
  ns.Storage.char = { role = "healer" }
  local ok, err = pcall(function()
    withGlobals(game({ group = true, instance = "party" }), function()
      T.ok(L.Condition("party"), "in a party")
      T.ok(not L.Condition("raid"))
      T.ok(L.Condition("instance:dungeon"), "a dungeon is the party instance type")
      T.ok(not L.Condition("instance:raid"))
      T.ok(L.Condition("noinstance:battleground"), "no before a condition negates it")
      T.ok(L.Condition("role:healer"), "no role from the group: the one picked for the character")
      T.eq({ L.PlayerRole() }, { "healer", "picked" })
      T.ok(not L.Condition("mouseover"), "a panel's condition is false here")
      T.ok(not L.Condition("arena"), "unknown: false")
      T.ok(not L.Condition(nil))
    end)
    withGlobals(game({ raid = true, instance = "pvp", assigned = "TANK" }), function()
      T.ok(L.Condition("raid") and not L.Condition("party"), "a raid is no party")
      T.ok(L.Condition("instance:battleground"), "pvp is a battleground")
      T.eq({ L.PlayerRole() }, { "tank", "group" }, "the group's role comes first")
      T.ok(L.Condition("role:tank") and not L.Condition("role:healer"))
    end)
    withGlobals(game({}), function()
      T.ok(L.Condition("nogroup") and L.Condition("noinstance"), "solo in the world")
      ns.Storage.char.role = "wizard"
      T.eq(L.PickedRole(), nil, "only the three roles")
      T.eq(L.PlayerRole(), nil)
    end)
  end)
  ns.Storage.char = char
  if not ok then error(err, 0) end

  -- The rule language and the picker know them.
  T.ok(L.ValidateVisibility("[instance:dungeon] show; [norole:healer] hide; [party] fade; show"))
  local keys = {}
  for _, c in ipairs(L.VISIBILITY_CONDITIONS) do keys[c.key] = true end
  for _, k in ipairs({ "party", "instance:dungeon", "instance:raid", "instance:battleground", "role:tank",
                       "role:healer", "role:damage" }) do
    T.ok(keys[k], "the picker offers " .. k)
  end
  T.eq(L.VisibilityRule({ mode = "only", conds = { combat = true, ["role:healer"] = true }, fade = false }),
    "[combat] show; [role:healer] show; hide", "in the picker's order")
  T.eq(L.VisibilityPick("[instance:raid] hide; show"), { mode = "except", conds = { ["instance:raid"] = true }, fade = false })
  T.ok(ns.Presets.VISIBILITY_HINT:find("role:healer", 1, true), "the custom rules hint lists them")
end)

-- UI/Settings.lua and UI/OptionsGen.lua into a scratch table (as the design language specs load them), with a stand-in
-- registry holding one plugin.
local function settingsWith(ns, options)
  local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone.tests.specs.Conditions%.lua$") or ""
  local scratch = setmetatable({ Registry = { plugins = { demo = { options = options } } } }, { __index = ns })
  for _, f in ipairs({ "Keystone/UI/Settings.lua", "Keystone/UI/OptionsGen.lua" }) do
    assert(loadfile(root .. f))("Keystone", scratch)
  end
  return scratch.Settings, scratch.OptionsGen
end

KeystoneSpec("Conditions: data options", function(T, ns)
  local seen
  local options = {
    { key = "size", type = "range", min = 1, max = 10, step = 1 },
    { key = "mode", type = "select", values = { "a", "b" } },
    { key = "go", type = "execute" },
    { key = "sets", type = "data", hidden = true, clean = function(v, check)
      seen = v
      local out = {}
      for k, x in pairs(v.values or {}) do
        local ok, clean = check(k, x)
        if ok then out[k] = clean end
      end
      return { values = out }
    end },
  }
  local Settings, OptionsGen = settingsWith(ns, options)
  local opt = options[4]
  T.eq({ Settings:Check(opt, "text", "demo") }, { false, "expected a set of values" })
  local ok, v = Settings:Check(opt, { values = { size = 40, mode = "b", go = true, sets = {}, nope = 1 } }, "demo")
  T.ok(ok)
  T.eq(v, { values = { size = 10, mode = "b" } }, "each value through its own option's check; others left out")
  T.ok(v ~= seen, "a new table")
  T.eq({ Settings:Check(options[1], { 1 }, "demo") }, { false, "expected a single value" }, "a table for a plain option")
  T.eq({ Settings:Check(options[2], { "a" }, "demo") }, { false, "expected a single value" })
  local broken = { key = "bad", type = "data", clean = function() error("boom") end }
  T.eq({ Settings:Check(broken, {}, "demo") }, { false, "unreadable values" })
  -- No row draws a data option, even on a list of hidden ones.
  local plan = OptionsGen.Plan(options, true)
  for _, e in ipairs(plan) do T.ok(not (e.opt and e.opt.type == "data"), "no row for data") end
  T.eq(#plan, 3)

  -- Import: a table of plain values passes the schema, one with anything else does not.
  local S = ns.Share
  local parts, warnings = S.Sanitize({ settings = { settings = { ["demo.plugin"] = {
    sets = { values = { size = 3 }, list = { { name = "A", when = { conds = { combat = true } } } } },
    evil = { f = print },
  } } } })
  T.eq(parts.settings.settings["demo.plugin"].sets, { values = { size = 3 }, list = { { name = "A", when = { conds = { combat = true } } } } })
  T.eq(parts.settings.settings["demo.plugin"].evil, nil)
  T.ok(table.concat(warnings, "\n"):find("evil", 1, true), "warned")
end)
