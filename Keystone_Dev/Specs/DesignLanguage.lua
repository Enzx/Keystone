-- The design language's shared parts (docs/DESIGN-LANGUAGE.md): formats, tooltip order and anchors, tooltip
-- colors in every theme, and the option presets. Runs offline and in-game.
local function withUI(ns, ui, fn)
  local Storage = ns.Storage
  local saved = Storage.profile
  Storage.profile = { ui = ui }
  local ok, err = pcall(fn)
  Storage.profile = saved
  if not ok then error(err, 0) end
end

-- Offline there is no BreakUpLargeNumbers; in-game the client's separators may differ, so compare digits.
local function digits(s) return (s:gsub("[^%d%-]", "")) end

KeystoneSpec("Design: numbers", function(T, ns)
  local F = ns.Format
  T.eq(digits(F.Number(1234567.4)), "1234567")
  T.eq(F.Short(987), "987")
  T.eq(F.Short(1000), "1K")
  T.eq(F.Short(1234), "1.23K")
  T.eq(F.Short(12345), "12.3K")
  T.eq(F.Short(100000), "100K", "whole hundreds keep their zeros")
  T.eq(F.Short(4560000), "4.56M")
  T.eq(F.Short(-2500), "-2.5K")
  T.eq(F.Percent(42.4), "42%")
  T.eq(F.Percent(9.46), "9.5%")
  T.eq(F.Percent(5), "5%")
  T.eq(F.Percent(99.7), "99%", "never 100% before full")
  T.eq(F.Percent(100), "100%")
  T.eq(F.Percent(42.37, 1), "42.3%", "fixed decimals, cut")
  T.eq(F.Percent(99.99, 1), "99.9%")
  T.eq(digits(F.Delta(1240)), "1240")
  T.ok(F.Delta(1240):sub(1, 1) == "+", "gains get a plus")
  T.ok(F.Delta(-20):find(F.MINUS, 1, true) == 1, "losses get a true minus")
  T.eq(F.Delta(5, "00ff00"), "|cff00ff00+5|r")
  T.eq(F.Approx(12), "~12")
end)

KeystoneSpec("Design: time and money", function(T, ns)
  local F = ns.Format
  T.eq(F.Duration(45), "45s")
  T.eq(F.Duration(720), "12m")
  T.eq(F.Duration(3900), "1h 05m")
  T.eq(F.Duration(2 * 86400 + 3 * 3600), "2d 3h")
  T.eq(F.Countdown(45), "0:45")
  T.eq(F.Countdown(3725), "1:02:05")
  T.eq(F.Clock(14, 5, true), "14:05")
  T.eq(F.Clock(0, 5, false, true), "12:05 AM")
  T.eq(F.Clock(14, 5, false, true), "2:05 PM")
  T.eq(F.Money(123456), "12|cffffd700g|r 34|cffc7c7cfs|r 56|cffeda55fc|r")
  T.eq(F.Money(123456, true), "12|cffffd700g|r 34|cffc7c7cfs|r")
  T.eq(F.Money(5), "5|cffeda55fc|r")
  local function plain(t) return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  T.eq(plain(F.Money(12345678)), "1,234g 56s 78c")
  T.eq(plain(F.Money(505)), "5s 05c")
  T.eq(plain(F.Money(-150)), "-1s 50c")
  T.eq(F.Countdown(125), "2:05")
end)

KeystoneSpec("Design: tooltip hints come last, in a fixed order", function(T, ns)
  local tip = ns.Tooltip:New(nil)
  tip:Title("Experience")
  tip:Hint("RightButton", nil, "Settings")
  tip:Row("XP", "10 / 20")
  tip:Hint("LeftButton", "Ctrl", "Reset session")
  tip:Hint("Wheel", nil, "Volume")
  tip:Hint("LeftButton", nil, "Info line")
  tip:Gap()
  local kinds, texts = {}, {}
  for _, l in ipairs(tip:Lines()) do
    kinds[#kinds + 1] = l.kind
    if l.kind == "hint" then texts[#texts + 1] = l.text end
  end
  T.eq(kinds, { "title", "row", "gap", "hint", "hint", "hint", "hint" }, "one gap before the hints")
  T.eq(texts, { "Info line", "Reset session", "Volume", "Settings" })
  T.eq(ns.Tooltip:New(nil):Gap():Lines(), {}, "no leading or trailing gaps")
end)

KeystoneSpec("Design: hint text and tooltip sides", function(T, ns)
  local Tip = ns.Tooltip
  T.eq(Tip.HintText("LeftButton", "Ctrl", "Reset session", "[L]"), "Ctrl + [L]  Reset session")
  T.eq(Tip.HintText("RightButton", nil, "Settings"), "Right-click: Settings", "text when the icon is missing")
  T.eq(Tip.Side(500, 750, 1000, 800), "below", "top edge: below")
  T.eq(Tip.Side(500, 20, 1000, 800), "above", "bottom edge: above")
  T.eq(Tip.Side(30, 400, 1000, 800), "right", "left edge, middle band")
  T.eq(Tip.Side(980, 400, 1000, 800), "left")
end)

KeystoneSpec("Design: every theme has readable tooltip colors", function(T, ns)
  for name in pairs(ns.Theme.themes) do
    withUI(ns, { theme = name }, function()
      for _, role in ipairs(ns.Theme.HUD_ROLES) do
        T.ok(ns.Util.IsHex(ns.Theme:HudHex(role)), name .. " " .. role)
      end
    end)
  end
  withUI(ns, { theme = "Parchment" }, function()
    T.eq(ns.Theme:HudHex("label"), "FFD100", "light themes keep tooltip text for the dark tooltip")
  end)
  withUI(ns, { theme = "Modern Dark", colorblind = true }, function()
    T.ok(ns.Theme:HudHex("good") ~= "3DDC97", "colorblind swaps good")
  end)
end)

KeystoneSpec("Design: option presets", function(T, ns)
  local O = ns.Presets
  local v = O.Visibility("[combat] show; fade")
  T.eq({ v.key, v.type, v.widget, v.label, v.default }, { "visibility", "text", "visibility", "Show", "[combat] show; fade" },
    "stored as rule text, drawn as the visibility picker")
  T.ok(v.validate("show"), "valid rule")
  T.ok(not v.validate("[nonsense] show"), "invalid rule")
  local uf = O.Visibility("show", { hint = "frames", refresh = "visibility", requires = "on" })
  T.eq({ uf.widget, uf.hint, uf.refresh, uf.requires, uf.default }, { "visibility", "frames", "visibility", "on", "show" },
    "overrides still apply")
  T.eq(O.Visibility().default, "show")
  T.eq(O.Tooltip().key, "showTooltip")
  T.eq(O.ResetPosition("a", "b").type, "execute")
  local r = O.ResetPosition("a", "b", { requires = "x" })
  T.eq({ r.key, r.requires }, { "reset", "x" }, "a table after the ids is the overrides")
  local items = { { id = "Gold", label = "Gold", on = true }, { id = "Bags", label = "Bags" } }
  local list = O.ItemToggles(items, "show_", function(it) return it.on end, { requires = "shown" })
  T.eq(list, {
    { key = "show_Gold", type = "toggle", label = "Gold", default = true, requires = "shown" },
    { key = "show_Bags", type = "toggle", label = "Bags", default = false, requires = "shown" },
  }, "one toggle per item, off unless on() says true")
  T.eq(O.ItemToggles(items, "bar", function() return nil end)[1], { key = "barGold", type = "toggle", label = "Gold", default = false })
end)

KeystoneSpec("Design: colored text and secret values", function(T, ns)
  T.eq(ns.Format.Color("FF8800", "Zone"), "|cffFF8800Zone|r")
  T.eq(ns.Format.Delta(5, "00ff00"), ns.Format.Color("00ff00", "+5"), "deltas color the same way")
  local U = ns.Util
  -- Offline (and for every plain value in game) nothing is secret; the client's own values can't be made here.
  for _, v in ipairs({ 0, -1.5, "", "text", true, false, {} }) do T.ok(not U.IsSecret(v), "plain " .. type(v)) end
  T.ok(not U.IsSecret(nil), "nil is not secret")
  T.ok(U.Readable(), "nothing to read: readable")
  T.ok(U.Readable(1, "a", nil, false), "nil and false among them are readable")
end)

-- The settings page's logic. In-game it is loaded already; offline the runner loads neither UI/Settings.lua nor
-- UI/OptionsGen.lua, so they are loaded here into a scratch table that reads everything else from ns (ns itself
-- is left as it was for the specs after these).
-- Offline the scratch table also gets a registry of its own when ns has none, so a spec can put a plugin's options
-- where Settings finds them (the third value).
local function settingsCode(ns)
  if ns.Settings and ns.OptionsGen then return ns.Settings, ns.OptionsGen, ns.Registry end
  local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone_Dev.Specs.DesignLanguage%.lua$") or ""
  local scratch = setmetatable({ Registry = ns.Registry or { plugins = {} } }, { __index = ns })
  for _, f in ipairs({ "Keystone/UI/Settings.lua", "Keystone/UI/OptionsGen.lua" }) do
    assert(loadfile(root .. f))("Keystone", scratch)
  end
  return scratch.Settings, scratch.OptionsGen, scratch.Registry
end

-- The getter form (ARCHITECTURE §7.2): Settings.Disabled(opt, get, ctx) reads the values a page shows through get,
-- and finds the options a requires names among ctx.id's. The spec's options sit in the registry under an id of their
-- own for as long as it runs.
KeystoneSpec("Design: dependent options", function(T, ns)
  local Settings, _, Registry = settingsCode(ns)
  local D = Settings.Disabled
  local ID = "dev.spec.dependent"
  local values = { lowHealth = false, healthColor = "class" }
  local function get(k) return values[k] end
  local ctx = { id = ID, off = true }
  local plain = { off = false } -- no id: a requires finds no option, and nothing is logged
  local holder = { options = {
    { key = "lowHealth", type = "toggle", label = "Low health color" },
    { key = "healthColor", type = "select", label = "Health color" },
  } }
  local before = Registry.plugins[ID]
  Registry.plugins[ID] = holder
  local ok, err = pcall(function()
    T.eq({ D({ key = "plain" }, get, ctx) }, { false }, "no requires, no disabled: on")
    T.eq({ D({ requires = "lowHealth" }, get, ctx) }, { true, "turn on Low health color first" })
    T.eq({ D({ requires = "healthColor" }, get, ctx) }, { false }, "any truthy value allows it")
    T.eq({ D({ requires = { key = "healthColor", is = "custom" } }, get, ctx) }, { true }, "no reason unless given")
    T.eq({ D({ requires = { key = "healthColor", is = "custom", reason = "set Health color to Custom first" } }, get, ctx) },
      { true, "set Health color to Custom first" })
    T.eq({ D({ requires = { key = "healthColor", isNot = "class" } }, get, ctx) }, { true })
    T.eq({ D({ requires = { key = "lowHealth", is = false } }, get, ctx) }, { false }, "is = false matches off")
    values.lowHealth, values.healthColor = true, "custom"
    T.eq({ D({ requires = "lowHealth" }, get, ctx) }, { false })
    T.eq({ D({ requires = { key = "healthColor", is = "custom" } }, get, ctx) }, { false })
    T.eq({ D({ requires = { key = "healthColor", isNot = "class" } }, get, ctx) }, { false })

    T.eq({ D({ disabled = function(c) return c.off, "not in combat" end }, get, ctx) }, { true, "not in combat" })
    T.eq({ D({ disabled = function(_, g) return g("healthColor") ~= "class", "set Health color to Class first" end }, get, ctx) },
      { true, "set Health color to Class first" }, "disabled reads the page's values through get")
    T.eq({ D({ disabled = function() return true, 5 end }, get, ctx) }, { true }, "a reason must be a string")
    T.eq({ D({ disabled = function() return false, "ignored" end }, get, ctx) }, { false })
    T.eq({ D({ requires = "lowHealth", disabled = function() return true end }, get, ctx) }, { true }, "both must allow it")
    values.lowHealth = false
    T.eq({ D({ requires = "lowHealth", disabled = function() return false end }, get, ctx) },
      { true, "turn on Low health color first" })

    local off, reason, problem = D({ disabled = function() error("boom") end }, get, plain)
    T.eq({ off, reason }, { false }, "an error counts as on")
    T.ok(problem and problem:find("boom", 1, true), "and says what failed")
    off, reason, problem = D({ requires = "nope" }, get, plain)
    T.eq({ off, reason }, { false }, "requires naming no option: on")
    T.ok(problem and problem:find("nope", 1, true))
    off, reason, problem = D({ requires = { is = 1 } }, get, plain)
    T.ok(off == false and problem ~= nil, "requires without a key: on")
  end)
  Registry.plugins[ID] = before
  if not ok then error(err, 0) end
end)

KeystoneSpec("Design: settings sections and groups", function(T, ns)
  local _, OG = settingsCode(ns)
  local opts = {
    { key = "a", type = "toggle" },
    { type = "header", label = "Look" },
    { key = "b", type = "toggle" },
    { type = "group", label = "On frames", children = {
      { key = "c", type = "toggle" },
      { key = "d", type = "toggle", hidden = true },
    } },
    { key = "e", type = "range" },
    { type = "group", label = "Empty", children = { { key = "f", type = "toggle", hidden = true } } },
    { type = "header", label = "Advanced" },
    { key = "g", type = "text" },
    { type = "execute", label = "Run" },
    { type = "toggle", label = "no key: not a row" },
  }
  local function shape(plan)
    local out = {}
    for _, e in ipairs(plan) do
      out[#out + 1] = table.concat({ e.kind, e.opt and (e.opt.key or e.opt.label) or e.label,
        tostring(e.section), tostring(e.depth) }, ":")
    end
    return out
  end
  local plan = OG.Plan(opts, false)
  T.eq(shape(plan), { "row:a:nil:0", "header:Look:nil:nil", "row:b:2:0", "group:On frames:2:0", "row:c:2:1",
    "row:e:2:0", "header:Advanced:nil:nil", "row:g:7:0", "row:Run:7:0" }, "rows belong to the header above them")
  T.eq(plan[4].last, 5, "a group ends after its last shown child")
  local all = OG.Plan(opts, true)
  T.eq(shape(all)[6], "row:d:2:1", "hidden options shown when the list asks for them")
  T.eq({ all[4].last, all[8].kind, all[8].last }, { 6, "group", 9 })
  T.eq(shape(OG.Plan({ { key = "x", type = "toggle" }, { type = "group", label = "G", children = {
    { type = "group", label = "H", children = { { key = "y", type = "toggle" } } } } } }, true)),
    { "row:x:nil:0", "group:G:nil:0", "group:H:nil:1", "row:y:nil:2" }, "no headers: no sections")

  -- hidden as a function: kept on every page, asked when the page lays itself out (OG.Gone).
  local function no() return false end
  local function yes() return true end
  local dyn = OG.Plan({
    { type = "header", label = "Look" },
    { type = "group", label = "Panes", children = {
      { key = "p1", type = "toggle", hidden = no }, { key = "p2", type = "toggle", hidden = yes } } },
    { type = "header", label = "Gone", hidden = yes },
    { key = "q", type = "toggle" },
    { type = "header", label = "Empty" },
    { key = "r", type = "toggle", hidden = yes },
  }, false)
  T.eq(#dyn, 8, "function-hidden options stay in the plan")
  T.ok(dyn[3].hide == no and dyn[3].from.key == "p1", "with the function and the option")
  local ask = function(e) return e.hide() end
  local gone = OG.Gone(dyn, ask)
  T.eq({ gone[1], gone[2], gone[3], gone[4], gone[5], gone[6], gone[7], gone[8] },
    { nil, nil, nil, true, true, true, true, true }, "hidden rows, a hidden header's section, a header left empty")
  local all2 = OG.Gone(dyn, function(e) return e.from.key == "p1" or e.from.key == "p2" end)
  T.eq({ all2[2], all2[1] }, { true, true }, "a group, then its header, with no row left shown")
  T.eq(next(OG.Gone(plan, ask)), nil, "nothing to ask: nothing gone")

  local changed = { a = true, b = true, c = true, g = true }
  T.eq(OG.SectionChanges(plan, 2, changed), 2, "rows before the first header count for no section")
  T.eq(OG.SectionChanges(plan, 7, changed), 1, "an execute row has no value")
  T.eq(OG.SectionChanges(plan, 7, {}), 0)

  T.ok(OG.SectionOpen("Look", nil), "sections start open")
  T.ok(not OG.SectionOpen("Advanced", nil), "Advanced starts collapsed")
  T.ok(OG.SectionOpen("Advanced", { Advanced = true }))
  T.ok(not OG.SectionOpen("Look", { Look = false }))
  local stored = {}
  OG.RememberSection(stored, "Look", false)
  T.eq(stored, { Look = false })
  OG.RememberSection(stored, "Look", true)
  T.eq(stored, {}, "back to the default: nothing kept")
  OG.RememberSection(stored, "Advanced", true)
  T.eq(stored, { Advanced = true })
  OG.RememberSection(stored, "Advanced", false)
  T.eq(stored, {})

  -- A caller may say whether a section starts collapsed (the plugin pane's Details does).
  T.ok(not OG.SectionOpen("xp.bar", nil, true), "told it starts collapsed")
  T.ok(OG.SectionOpen("Advanced", nil, false), "told it starts open, whatever its label")
  T.ok(OG.SectionOpen("xp.bar", { ["xp.bar"] = true }, true), "the player's choice wins")
  OG.RememberSection(stored, "xp.bar", false, true)
  T.eq(stored, {}, "closed is its default: nothing kept")
  OG.RememberSection(stored, "xp.bar", true, true)
  T.eq(stored, { ["xp.bar"] = true })
end)

KeystoneSpec("Design: the 3x3 place picker's cells", function(T, ns)
  local _, OG = settingsCode(ns)
  local function values(cells)
    local out = {}
    for i, c in ipairs(cells) do out[i] = c and c.value or "-" end
    return table.concat(out, " ")
  end
  -- Around a frame: eight places and the frame's own in the middle.
  local spots = { { value = "default", text = "Own place" } }
  for _, k in ipairs({ "tl", "t", "tr", "l", "r", "bl", "b", "br" }) do spots[#spots + 1] = { value = k, text = k } end
  local cells = OG.SpotCells(spots)
  T.eq(values(cells), "tl t tr l default r bl b br", "the grid's order, the other value in the middle")
  T.eq(cells[5].text, "Own place")
  T.eq(cells[5].middle, true)
  T.eq(cells[1].middle, false)
  -- Fewer places: the cells without a value are empty.
  cells = OG.SpotCells({ { value = "panel", text = "Own panel" }, { value = "tl", text = "a" }, { value = "tr", text = "b" },
    { value = "l", text = "c" }, { value = "r", text = "d" }, { value = "bl", text = "e" }, { value = "br", text = "f" } })
  T.eq(values(cells), "tl - tr l panel r bl - br", "no place in the middle of the top and bottom edges")
  T.eq(cells[2], false)
  -- No value for the middle: it is empty too.
  T.eq(values(OG.SpotCells({ { value = "t", text = "Top" }, { value = "b", text = "Bottom" } })), "- t - - - - - b -")
end)

KeystoneSpec("Design: reset all settings of a plugin", function(T, ns)
  local Settings = settingsCode(ns)
  local opts = {
    { type = "header", label = "Look" },
    { key = "size", type = "range" },
    { key = "color", type = "color" },
    { type = "group", label = "Shows", children = { { key = "showA", type = "toggle" }, { key = "hiddenB", type = "toggle", hidden = true } } },
    { key = "perChar", type = "toggle", scope = "character" },
    { key = "everywhere", type = "toggle", scope = "global" },
    { type = "execute", label = "Run" },
  }
  local stores = {
    profile = { size = 14, showA = false, hiddenB = true, unknownKey = 1, perChar = true },
    character = { perChar = false },
    global = { everywhere = true },
  }
  local list = Settings.ResetList(opts, stores, Settings.RESET_SCOPES)
  local got = {}
  for _, e in ipairs(list) do got[#got + 1] = e.key .. "=" .. tostring(e.value) .. "@" .. e.scope end
  T.eq(got, { "hiddenB=true@profile", "perChar=false@character", "showA=false@profile", "size=14@profile" },
    "profile and this character's values, hidden and grouped ones too; each from its own scope")
  T.ok(not Settings.RESET_SCOPES.global, "values kept for all profiles are left alone")
  T.eq(Settings.ResetList(opts, { profile = {} }, Settings.RESET_SCOPES), {}, "nothing stored: nothing to reset")

  -- After a bulk change (import, Undo, Reset everything) plugins hear each key whose stored value changed.
  local changed = Settings.ChangedKeys(
    { a = { x = 1, y = 2 }, b = { z = true } },
    { a = { x = 1, y = 3, w = 4 }, c = { v = "s" } })
  local keys = {}
  for _, e in ipairs(changed) do keys[#keys + 1] = e.id .. "." .. e.key end
  table.sort(keys)
  T.eq(keys, { "a.w", "a.y", "b.z", "c.v" }, "changed, added and removed values, by plugin")
  T.eq(Settings.ChangedKeys({ a = { x = 1 } }, { a = { x = 1 } }), {}, "nothing changed")
end)

-- The settings window's pure parts (UI/Manager.lua). In-game the window is loaded already; offline it is loaded
-- into a scratch table like the settings code above.
local function managerCode(ns)
  if ns.Manager then return ns.Manager end
  local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone_Dev.Specs.DesignLanguage%.lua$") or ""
  local scratch = setmetatable({}, { __index = ns })
  assert(loadfile(root .. "Keystone/UI/Manager.lua"))("Keystone", scratch)
  return scratch.Manager
end

KeystoneSpec("Design: settings window summary and plugin problems", function(T, ns)
  local M = managerCode(ns)
  T.eq(M.SummaryLines({ active = 6, total = 9 }, "Default", "0.1.0"), { "6 of 9 running", "profile Default", "v0.1.0" })
  T.eq(M.DetailProblem("active", "anything", nil), nil, "running: nothing to act on")
  T.eq(M.DetailProblem("inactive", nil, nil), nil)
  T.eq(M.DetailProblem("blocked", "needs xp.display", "Enable or install a provider of xp.display"),
    "needs xp.display\nFix: Enable or install a provider of xp.display")
  T.eq(M.DetailProblem("suppressed", "another provider is selected", nil), "another provider is selected", "a conflict")
  T.eq(M.DetailProblem("failed", "", nil), nil, "no reason given: nothing to show")
end)
