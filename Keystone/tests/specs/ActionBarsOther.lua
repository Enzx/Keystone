-- Action bars: the other bars (Keystone_ActionBars/OtherModel.lua, docs/ACTIONBARS.md §4.8, §5.4): the micro menu's
-- buttons, the bag bar's order, rows of buttons of different sizes, the totem bar's slots, cells and page; and the
-- settings the other bars' files declare (every file of the plugin loaded offline with a stand-in K).
-- Offline-only: the plugin loads on demand.
local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""

local function loadPlugin(ns)
  local K = { Options = ns.Presets, Format = ns.Format, Spots = ns.Util.Spots, ParseVisibility = ns.Layout.ParseVisibility }
  function K:NewPlugin(id)
    self.plugin = { id = id }
    return self.plugin
  end
  local env = setmetatable({}, { __index = _G })
  env._G = env
  env.LibStub = setmetatable({}, { __call = function(_, name) if name == "Keystone-1.0" then return K end end })
  local AB = {}
  local fh = assert(io.open(root .. "Keystone_ActionBars/Keystone_ActionBars.toc", "r"))
  for line in fh:lines() do
    line = line:gsub("\r$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if line:match("%.lua$") and not line:match("^#") and not line:match("^Libs[/\\]") then
      local chunk = assert(loadfile(root .. "Keystone_ActionBars/" .. line:gsub("\\", "/")))
      setfenv(chunk, env)
      chunk("Keystone_ActionBars", AB)
    end
  end
  fh:close()
  return K.plugin, AB
end

local function set(list)
  local out = {}
  for _, v in ipairs(list) do out[v] = true end
  return out
end

KeystoneSpec("Action bars, other bars: the micro menu's buttons", function(T, ns)
  local M = ns.ActionBarsOther
  local cells, shared = M.MicroButtons()
  T.eq(cells, { "CharacterMicroButton", "ProfessionMicroButton", "SpellbookMicroButton", "TalentMicroButton",
    "LegacyMicroButton", "QuestLogMicroButton", "GuildMicroButton", "LFDMicroButton", "CollectionsMicroButton",
    "StoreMicroButton", "MainMenuMicroButton" }, "Forever's order, Help on Store's cell")
  T.eq(shared, { HelpMicroButton = "StoreMicroButton" })
  local missing = set({ "ProfessionMicroButton", "LegacyMicroButton" })
  cells = M.MicroButtons(function(n) return not missing[n] end)
  T.eq(#cells, 9, "missing buttons skipped")
  T.eq(cells[2], "SpellbookMicroButton")
  -- Only one of Help and Store: it keeps its own cell, nothing shared.
  cells, shared = M.MicroButtons(function(n) return n ~= "StoreMicroButton" end)
  T.eq(cells[10], "HelpMicroButton")
  T.eq(next(shared), nil)
  cells, shared = M.MicroButtons(function(n) return n ~= "HelpMicroButton" end)
  T.eq({ cells[10], next(shared) }, { "StoreMicroButton", nil })
  T.eq(#M.MicroButtons(function() return false end), 0, "a client with none")
end)

KeystoneSpec("Action bars, other bars: the bag bar's order", function(T, ns)
  local M = ns.ActionBarsOther
  local all = { "KeyRingButton", "CharacterReagentBag0Slot", "CharacterBag3Slot", "CharacterBag2Slot",
    "CharacterBag1Slot", "CharacterBag0Slot", "MainMenuBarBackpackButton" }
  T.eq(M.BagOrder({}), all, "the game's order, everything on")
  T.eq(M.BagOrder({ keyring = false, reagent = false }), { "CharacterBag3Slot", "CharacterBag2Slot",
    "CharacterBag1Slot", "CharacterBag0Slot", "MainMenuBarBackpackButton" })
  T.eq(M.BagOrder({ oneBag = true }), { "KeyRingButton", "CharacterReagentBag0Slot", "MainMenuBarBackpackButton" },
    "one bag: the backpack, the keyring and the reagent bag as their own settings say")
  T.eq(M.BagOrder({ oneBag = true, keyring = false, reagent = false }), { "MainMenuBarBackpackButton" })
  local without = set({ "KeyRingButton", "CharacterReagentBag0Slot" })
  local has = function(n) return not without[n] end
  T.eq(#M.BagOrder({ keyring = true, reagent = true }, has), 5, "a client without keyring or reagent bag")
  T.eq(M.BagOrder({}, has)[1], "CharacterBag3Slot")
  T.eq(M.BagOrder({}, function() return false end), {}, "nothing there")
  local every = set(M.AllBags())
  for _, n in ipairs(all) do T.ok(every[n], "given back when off: " .. n) end
end)

KeystoneSpec("Action bars, other bars: rows of buttons of different sizes", function(T, ns)
  local M = ns.ActionBarsOther
  local sizes = { { 30, 30 }, { 30, 30 }, { 40, 40 } }
  local cells, w, h = M.Flow(sizes, 6, 2, "top")
  T.eq({ w, h }, { 104, 40 })
  T.eq(cells, { { x = 0, y = 0 }, { x = 32, y = 0 }, { x = 64, y = 0 } })
  cells = M.Flow(sizes, 6, 2, "middle")
  T.eq({ cells[1].y, cells[3].y }, { 5, 0 }, "the smaller ones in the middle of the row")
  cells = M.Flow(sizes, 6, 2, "bottom")
  T.eq(cells[2].y, 10)
  cells, w, h = M.Flow(sizes, 2, 2, "top")
  T.eq({ w, h, cells[3].x, cells[3].y }, { 62, 72, 0, 32 }, "two per row: the third starts the second row")
  cells, w, h = M.Flow({}, 6, 2, "top")
  T.eq({ #cells, w, h }, { 0, 0, 0 })
  T.eq(M.FitRow(100, 32, 1, 11), 3)
  T.eq(M.FitRow(10, 32, 1, 11), 1, "at least one")
  T.eq(M.FitRow(5000, 32, 1, 11), 11, "no more than there are")
end)

KeystoneSpec("Action bars, other bars: totem slots and their actions", function(T, ns)
  local M = ns.ActionBarsOther
  T.eq(M.TotemSlots(11, 1), { 121, 122, 123, 124 }, "page 1 of the multi-cast bar")
  T.eq(M.TotemSlots(11, 2), { 125, 126, 127, 128 })
  T.eq(M.TotemSlots(11, 3), { 129, 130, 131, 132 }, "the third page ends the bar's twelve")
  T.eq(M.TotemAction(13, 1, 4), 148)
  local seen = {}
  for page = 1, M.TOTEM_PAGES do
    for slot, action in pairs(M.TotemSlots(11, page)) do
      T.ok(not seen[action], "one action per slot and page")
      seen[action] = true
      T.ok(slot >= 1 and slot <= 4)
    end
  end
  T.eq(M.SLOT_NAMES[M.SLOT_ORDER[1]], "Earth", "the game shows earth first")
end)

KeystoneSpec("Action bars, other bars: the totem bar's six cells", function(T, ns)
  local M = ns.ActionBarsOther
  local all = { summon = true, recall = true, true, true, true, true }
  local keys, cells, n = M.TotemLayout(all)
  T.eq(keys, { "summon", 2, 1, 3, 4, "recall" }, "summon, earth, fire, water, air, recall")
  T.eq({ cells.summon, cells[2], cells[1], cells[3], cells[4], cells.recall, n }, { 1, 2, 3, 4, 5, 6, 6 })
  -- Only fire and water known, no summon: they take the first cells; the bar stays six wide.
  keys, cells, n = M.TotemLayout({ [1] = true, [3] = true, recall = true })
  T.eq(#keys, 6, "every button has a place in the order")
  T.eq({ cells[1], cells[3], cells.recall, cells.summon, cells[2], n }, { 1, 2, 3, nil, nil, 3 })
  keys, cells, n = M.TotemLayout({})
  T.eq({ n, next(cells) }, { 0, nil }, "nothing known")
  T.eq({ M.TotemSize(30, 4) }, { 200, 30 }, "six cells whatever is shown")
  keys = M.TotemLayout(all, { 1, 2, 3, 4 })
  T.eq(keys[2], 1, "the client's own order when it has one")
end)

KeystoneSpec("Action bars, other bars: the totem page", function(T, ns)
  local M = ns.ActionBarsOther
  local only = function(p) return function(x) return x == p end end
  T.eq(M.TotemPage(2, function() return true end), 2, "the page picked")
  T.eq(M.TotemPage(2, only(1)), 1, "the picked page's summon spell unknown: the first known")
  T.eq(M.TotemPage(1, only(3)), 3)
  T.eq(M.TotemPage(3, function() return false end), 1, "none known")
  T.eq(M.TotemPage(9, only(2)), 2, "out of range: page 1, then the first known")
  T.eq(M.TotemPage(nil), 1)
end)

KeystoneSpec("Action bars, other bars: their settings and routes", function(T, ns)
  local P, AB = loadPlugin(ns)
  local byKey = {}
  local function walk(list)
    for _, o in ipairs(list or {}) do
      if o.type == "group" then walk(o.children) elseif o.key then byKey[o.key] = o end
    end
  end
  walk(P.options)
  local M = ns.ActionBarsModel
  for _, d in ipairs(M.EXTRA) do
    local quick = AB.Other.QUICK[d.id]
    T.ok(type(quick) == "table" and #quick > 0, d.id .. ": its popover rows")
    for _, key in ipairs(quick) do
      local o = byKey[key]
      T.ok(o ~= nil and o.hidden, key .. " is a hidden option")
      T.ok(key:sub(1, #d.id + 1) == d.id .. "_", key .. " is the bar's")
      if o and o.type ~= "header" then T.eq(o.refresh, d.id, key .. " goes to the bar's route") end
    end
    T.ok(type(AB.Routes[d.id]) == "function", "route " .. d.id)
    T.ok(type(byKey[d.id .. "_on"].disabled) == "function", d.id .. "_on is muted where the bar can't be")
  end
  -- §4.13's keys and defaults.
  for key, default in pairs({ pet_perRow = 10, pet_size = 30, pet_hotkeys = false, stance_size = 30,
    stance_hotkeys = false, totem_size = 30, totem_spacing = 4, totem_hotkeys = false, bags_perRow = 6,
    bags_scale = 100, bags_spacing = 0, bags_oneBag = false, bags_keyring = true, bags_reagent = true,
    bags_valign = "middle", micro_perRow = 13, micro_scale = 100, micro_spacing = 1, queue_scale = 100 }) do
    T.ok(byKey[key] ~= nil, key)
    if byKey[key] then T.eq(byKey[key].default, default, key .. " default") end
  end
  for _, key in ipairs({ "pet_spacing", "pet_grid", "pet_alpha", "pet_visibility", "stance_spacing", "stance_alpha",
    "stance_visibility", "totem_alpha", "totem_visibility", "bags_alpha", "bags_visibility", "micro_alpha",
    "micro_visibility", "queue_visibility" }) do
    T.ok(byKey[key] and byKey[key].inheritLabel == "from all bars", key .. " inherits the setting for all bars")
  end
  for _, key in ipairs({ "pet_visMacro", "stance_visMacro", "totem_visMacro" }) do
    T.eq(byKey[key].validate("[combat] show; hide"), true, key .. " checks its macro")
    T.eq((byKey[key].validate("[combat show")), false)
  end
  T.eq(byKey.queue_alpha, nil, "the eye has no opacity of its own")
  T.eq(AB.Other.Defs.pet.visPrefix, "[nopet] hide", "the pet bar hides without a pet")
end)
