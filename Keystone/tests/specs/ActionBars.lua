-- Action bars: the foundation's pure part (Keystone_ActionBars/Model.lua) and the plugin's option list (every file of
-- the plugin loaded offline with a stand-in K: no game API runs at load). Offline-only: the plugin loads on demand.
local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""

-- The plugin's own files in TOC order (the libraries left out).
local function tocFiles()
  local fh = assert(io.open(root .. "Keystone_ActionBars/Keystone_ActionBars.toc", "r"))
  local files = {}
  for line in fh:lines() do
    line = line:gsub("\r$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if line:match("%.lua$") and not line:match("^#") and not line:match("^Libs[/\\]") then
      files[#files + 1] = (line:gsub("\\", "/"))
    end
  end
  fh:close()
  return files
end

-- Loads every file of the plugin into a fresh namespace, with K standing in for the host (its option presets are the
-- real ones) and no LibActionButton. Returns the plugin table, the namespace and the files' environment.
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
  for _, f in ipairs(tocFiles()) do
    local chunk = assert(loadfile(root .. "Keystone_ActionBars/" .. f))
    setfenv(chunk, env)
    chunk("Keystone_ActionBars", AB)
  end
  return K.plugin, AB, env
end

local function walk(list, fn)
  for _, o in ipairs(list or {}) do
    if o.type == "group" then walk(o.children, fn) else fn(o) end
  end
end

-- A default place as a screen rect (l, b, r, t) on a W x H screen (UIParent units).
local function rect(p, W, H)
  local pt = p.point
  local ax = pt:find("LEFT") and 0 or (pt:find("RIGHT") and W or W / 2)
  local ay = pt:find("BOTTOM") and 0 or (pt:find("TOP") and H or H / 2)
  local px = pt:find("LEFT") and 0 or (pt:find("RIGHT") and p.w or p.w / 2)
  local py = pt:find("BOTTOM") and 0 or (pt:find("TOP") and p.h or p.h / 2)
  local l, b = ax + p.x - px, ay + p.y - py
  return l, b, l + p.w, b + p.h
end

KeystoneSpec("Action bars: the thirteen bars", function(T, ns)
  local M = ns.ActionBarsModel
  T.eq(#M.BARS, 13)
  local ids, pages = {}, {}
  for _, d in ipairs(M.BARS) do
    T.ok(not ids[d.id], "unique id " .. d.id)
    T.ok(not pages[d.page], "unique page " .. d.page)
    ids[d.id] = true
    pages[d.page] = true
    T.ok(d.id:match("^%w+$") ~= nil, "an id the setting keys can start with")
    T.ok(d.page >= 1 and d.page <= 15 and d.page ~= 11 and d.page ~= 12, "a page the game gives a bar")
    T.ok(M.Slot(d.page, 1) >= 1 and M.Slot(d.page, 12) <= 180, "slots 1-180")
    if d.binding then T.ok(d.binding:format(5):match("^[%u%d]+5$") ~= nil, "a binding name with the button") end
    T.ok(d.perRow >= 1 and d.perRow <= 12)
    T.ok(M.IsActionBar(d.id))
  end
  T.eq(M.Def("bar1").binding, "ACTIONBUTTON%d")
  T.eq(M.Def("page2").binding, nil, "no game name: bound with CLICK")
  T.eq(M.Def("bar1").on, true)
  T.eq(M.Def("bar4").perRow, 1, "the side bars stand up")
  T.eq(M.IsActionBar("pet"), false)
  T.ok(M.Def("pet") ~= nil and M.Def("queue") ~= nil, "the other bars are known")
  local slots = {}
  for _, d in ipairs(M.BARS) do
    for i = 1, 12 do
      local s = M.Slot(d.page, i)
      T.ok(not slots[s], "slot " .. s .. " is one button's")
      slots[s] = true
    end
  end
end)

KeystoneSpec("Action bars: names, keys, actions and bindings", function(T, ns)
  local M = ns.ActionBarsModel
  local bar2 = M.Def("bar2")
  T.eq(M.PanelId("bar2"), "bar.bar2")
  T.eq(M.HeaderName("bar2"), "KeystoneActionBar_bar2")
  T.eq(M.ButtonName(bar2, 5), "KeystoneActionButton65", "page 6, button 5")
  T.eq(M.Key("bar2", "size"), "bar2_size")
  T.eq({ M.SplitKey("bar2_visMacro") }, { "bar2", "visMacro" })
  T.eq({ M.SplitKey("pet_on") }, { "pet", "on" })
  T.eq(M.SplitKey("size"), nil)
  T.eq(M.SplitKey("nosuch_size"), nil, "not a bar")
  T.eq(M.Action(1, 1, 1), 1)
  T.eq(M.Action(6, 1, 12), 72)
  T.eq(M.Action(6, 4, 1), 64, "First button 4: the page's 4th action")
  T.eq(M.Action(1, 4, 10), 1, "past the 12th it wraps")
  T.eq(M.ActionIndex(99, 1), 12, "an offset past 12 is 12")
  T.eq(M.Binding(bar2, 5), "MULTIACTIONBAR1BUTTON5")
  T.eq(M.Binding(M.Def("class1"), 5), nil)
  T.eq(M.ClickBinding("KeystoneActionButton13"), "CLICK KeystoneActionButton13:Keybind")
end)

KeystoneSpec("Action bars: a bar's size and the grid its corner draws", function(T, ns)
  local M = ns.ActionBarsModel
  T.eq({ M.BarSize(12, 12, 36, 2) }, { 454, 36 })
  T.eq({ M.BarSize(12, 6, 36, 2) }, { 226, 74 })
  T.eq({ M.BarSize(4, 12, 36, 2) }, { 150, 36 }, "no wider than its buttons")
  T.eq({ M.BarSize(12, 1, 36, 2) }, { 36, 454 })
  T.eq({ M.BarSize(5, 2, 30, 0) }, { 60, 90 }, "a short last row still counts")
  for _, c in ipairs({ { 12, 12 }, { 12, 6 }, { 8, 4 }, { 12, 1 }, { 6, 3 }, { 1, 1 } }) do
    for _, sz in ipairs({ { 36, 2 }, { 20, 0 }, { 64, 20 }, { 45, 3 } }) do
      local w, h = M.BarSize(c[1], c[2], sz[1], sz[2])
      local perRow, rows, buttons = M.FitGrid(w, h, sz[1], sz[2])
      T.eq({ perRow, rows, buttons }, { c[2], math.ceil(c[1] / c[2]), c[2] * math.ceil(c[1] / c[2]) },
        "round trip " .. c[1] .. "/" .. c[2] .. " at " .. sz[1])
    end
  end
  T.eq({ M.FitGrid(1000, 1000, 36, 2) }, { 12, 12, 12 }, "at most 12 buttons")
  T.eq({ M.FitGrid(5, 5, 36, 2) }, { 1, 1, 1 }, "at least one row of one")
  T.eq({ M.FitGrid(230, 76, 36, 2) }, { 6, 2, 12 }, "a little over: the same grid")
  T.eq(select(3, M.FitGrid(196, 112, 36, 2)), 12, "5 by 3 is capped at 12")
end)

KeystoneSpec("Action bars: grid order and first row", function(T, ns)
  local M = ns.ActionBarsModel
  local g = M.Grid(4, 2, 10, 2, "ltr", "top")
  T.eq(g, { { x = 0, y = 0 }, { x = 12, y = 0 }, { x = 0, y = 12 }, { x = 12, y = 12 } })
  g = M.Grid(4, 2, 10, 2, "rtl", "top")
  T.eq(g, { { x = 12, y = 0 }, { x = 0, y = 0 }, { x = 12, y = 12 }, { x = 0, y = 12 } })
  g = M.Grid(4, 2, 10, 2, "ltr", "bottom")
  T.eq(g, { { x = 0, y = 12 }, { x = 12, y = 12 }, { x = 0, y = 0 }, { x = 12, y = 0 } }, "the first row at the bottom")
  g = M.Grid(4, 2, 10, 2, "rtl", "bottom")
  T.eq(g[1], { x = 12, y = 12 })
  g = M.Grid(3, 12, 10, 2, "ltr", "top")
  T.eq(g[3], { x = 24, y = 0 }, "one row")
end)

KeystoneSpec("Action bars: from the middle, a short last row centred", function(T, ns)
  local M = ns.ActionBarsModel
  local g = M.Grid(5, 3, 10, 2, "mid", "top")
  T.eq({ g[1].x, g[2].x, g[3].x }, { 0, 12, 24 }, "a full row as left to right")
  T.eq({ g[4], g[5] }, { { x = 6, y = 12 }, { x = 18, y = 12 } }, "two buttons in the middle of three")
  g = M.Grid(5, 3, 10, 2, "mid", "bottom")
  T.eq(g[4].y, 0, "the short row on top when the first row is at the bottom")
  g = M.Grid(5, 3, 10, 2, "rtl", "top")
  T.eq({ g[4].x, g[5].x }, { 24, 12 }, "right to left: a short row starts at the right")
end)

KeystoneSpec("Action bars: every arrangement keeps the bars on the screen, above the XP bar", function(T, ns)
  local M = ns.ActionBarsModel
  local all = {}
  for _, d in ipairs(M.BARS) do all[#all + 1] = d.id end
  for _, d in ipairs(M.EXTRA) do all[#all + 1] = d.id end
  local allOn = function(id) local w, h = M.DefaultDims(id) return w, h, true end
  for _, a in ipairs(M.ARRANGEMENTS) do
    for _, dims in ipairs({ M.DefaultDims, allOn }) do
      local places = M.DefaultPlaces(a.value, dims)
      for _, id in ipairs(all) do
        local p = places[id]
        T.ok(p ~= nil and p.rel == "UIParent", a.value .. ": " .. id .. " has a place")
        for _, screen in ipairs({ { 1024, 768 }, { 1365, 768 } }) do
          local l, b, r, t = rect(p, screen[1], screen[2])
          T.ok(l >= 0 and b >= 0 and r <= screen[1] and t <= screen[2],
            ("%s: %s on a %dx%d screen (%d %d %d %d)"):format(a.value, id, screen[1], screen[2], l, b, r, t))
        end
      end
      local _, b = rect(places.bar1, 1365, 768)
      T.ok(b >= 4 + 26, a.value .. ": Bar 1 above the XP bar's default place")
    end
    T.eq(M.DefaultPlace(a.value, "bar1").point, "BOTTOM")
  end
end)

KeystoneSpec("Action bars: the default places stack the bars that are on", function(T, ns)
  local M = ns.ActionBarsModel
  local places = M.DefaultPlaces("game")
  T.eq({ places.bar1.y, places.bar2.y, places.bar3.y }, { 36, 76, 116 }, "Bars 1-3 up from the bottom")
  T.eq(places.bar4.point, "RIGHT")
  T.ok(places.pet.y == 156 and places.stance.y == 156, "the pet and stance bars above the bars that are on")
  -- Bar 3 off: Bar 6 on takes its place, and the pet bar comes down.
  local dims = function(id)
    local w, h, on = M.DefaultDims(id)
    if id == "bar3" then on = false elseif id == "bar6" then on = true end
    return w, h, on
  end
  places = M.DefaultPlaces("game", dims)
  T.eq(places.bar6.y, 116)
  T.eq(places.pet.y, 156)
  T.ok(places.bar3.y > places.bar6.y, "a bar that is off waits above")
  -- Nothing that is on overlaps at the defaults (a 16:9 screen). Two bars wide fills the bottom edge: there the micro
  -- menu's corner meets Bar 2 on screens this narrow.
  for _, a in ipairs({ { value = "game" }, { value = "stacked" } }) do
    local ps = M.DefaultPlaces(a.value)
    local on = {}
    for id, p in pairs(ps) do
      local _, _, isOn = M.DefaultDims(id)
      if isOn then on[#on + 1] = { id = id, r = { rect(p, 1365, 768) } } end
    end
    for i = 1, #on do
      for j = i + 1, #on do
        local x, y = on[i].r, on[j].r
        local apart = x[3] <= y[1] or y[3] <= x[1] or x[4] <= y[2] or y[4] <= x[2]
        T.ok(apart, a.value .. ": " .. on[i].id .. " and " .. on[j].id .. " apart")
      end
    end
  end
  places = M.DefaultPlaces("wide")
  T.eq(places.bar1.y, places.bar2.y, "two bars wide: side by side")
  T.ok(places.bar1.x < 0 and places.bar2.x > 0)
  places = M.DefaultPlaces("stacked")
  T.eq(places.bar4.point, "BOTTOM", "three stacked: Bar 4 beside the stack")
end)

KeystoneSpec("Action bars: a visibility rule split into a driver and a fade", function(T, ns)
  local M = ns.ActionBarsModel
  local function split(rule, bake, prefix, macro)
    local d, h, f = M.SecureVisibility(rule, bake, prefix, macro, 0.3)
    return { d, h, f }
  end
  local normal = { idleAlpha = 0.3, delay = 4 }
  T.eq(split("show"), { "show", "show", normal })
  T.eq(split(""), { "show", "show", normal }, "empty is show")
  T.eq(split("[combat] show; hide"), { "[combat] show; hide", "[combat] show; show", normal })
  T.eq(split("[combat] hide; show"), { "[combat] hide; show", "[combat] show; show", normal })
  T.eq(split("[combat] show; fade"), { "[combat] show; show", "[combat] show; fade", normal })
  T.eq(split("[target] show; hide")[1], "[@target,exists] show; hide")
  T.eq(split("[notarget] hide; show")[1], "[@target,noexists] hide; show")
  T.eq(split("[noparty] hide; show")[1], "[nogroup] hide; [group:raid] hide; show", "two alternatives")
  T.eq(split("[party] show; hide")[1], "[group:party,nogroup:raid] show; hide")
  T.eq(split("[raid] show; hide")[1], "[group:raid] show; hide")
  T.eq(split("[mod:alt] show; [mounted] hide; show")[1], "[mod:alt] show; [mounted] hide; show")
  T.eq(split("[combat,target] show; hide")[1], "[@target,combat,exists] show; hide", "the unit first")
  T.eq(split("[combat] show")[1], "[combat] show; show", "nothing holds: shown, as the host does")
  T.eq(split("[nonsense"), { "show", "show", normal }, "a rule that can't be read shows")
end)

KeystoneSpec("Action bars: conditions macros don't have are read now", function(T, ns)
  local M = ns.ActionBarsModel
  local resting = function(c) return c == "resting" end
  local none = function() return false end
  T.eq((M.SecureVisibility("[resting] hide; show", resting)), "hide", "while resting")
  T.eq((M.SecureVisibility("[resting] hide; show", none)), "show", "otherwise")
  T.eq((M.SecureVisibility("[noresting] show; hide", resting)), "hide")
  T.eq((M.SecureVisibility("[noresting] show; hide", none)), "show")
  T.eq((M.SecureVisibility("[combat,resting] show; hide", resting)), "[combat] show; hide", "a true one drops out")
  T.eq((M.SecureVisibility("[combat,resting] show; hide", none)), "hide", "a false one drops its clause")
  local raid = function(c) return c == "instance:raid" end
  T.eq((M.SecureVisibility("[instance:raid] show; hide", raid)), "show")
  T.eq((M.SecureVisibility("[role:healer] show; hide", function(c) return c == "role:healer" end)), "show")
  local _, host = M.SecureVisibility("[resting] hide; show", resting)
  T.eq(host, "[resting] show; show", "the host keeps the rule, without hiding")
  T.ok(#M.BAKED == 8)
end)

KeystoneSpec("Action bars: mouse over it is a fade; prefixes and the macro come first", function(T, ns)
  local M = ns.ActionBarsModel
  local d, h, f = M.SecureVisibility("[mouseover] show; hide", nil, nil, nil, 0.3)
  T.eq({ d, h, f }, { "show", "[mouseover] show; fade", { idleAlpha = 0, delay = 0.5 } },
    "shown whenever it could be under the mouse, invisible until the mouse finds it")
  d, h = M.SecureVisibility("[combat] show; [mouseover] show; hide")
  T.eq({ d, h }, { "[combat] show; show", "[combat] show; [mouseover] show; fade" })
  d = M.SecureVisibility("[mouseover] hide; show")
  T.eq(d, "show", "a clause that hides under the mouse counts as false")
  d = M.SecureVisibility("[combat] show; hide", nil, "[nopet] hide")
  T.eq(d, "[nopet] hide; [combat] show; hide", "the prefix first")
  d = M.SecureVisibility("show", nil, "[possessbar] hide; [bonusbar:3] hide")
  T.eq(d, "[possessbar] hide; [bonusbar:3] hide; show", "the paging editor's hides first")
  d, h, f = M.SecureVisibility("[combat] show; hide", nil, "[nopet] hide", " [mod:alt] show; hide ", 0.5)
  T.eq({ d, h, f }, { "[nopet] hide; [mod:alt] show; hide", "show", { idleAlpha = 0.5, delay = 4 } },
    "the visibility macro replaces the rule")
  d = M.SecureVisibility("[combat] show; hide", nil, "", "")
  T.eq(d, "[combat] show; hide", "an empty macro and prefix change nothing")
end)

KeystoneSpec("Action bars: macro text", function(T, ns)
  local M = ns.ActionBarsModel
  T.ok(M.ValidMacro("[combat] show; hide"))
  T.ok(M.ValidMacro(""))
  T.ok(M.ValidMacro(nil))
  T.ok(M.ValidMacro("[mod:alt] 6; [bar:2] 2; 1"), "custom paging")
  T.ok(M.ValidMacro("[@target,exists][combat] show; hide"), "two groups: either")
  T.ok(M.ValidMacro("[nopet] hide; show;"), "a trailing ;")
  T.eq({ M.ValidMacro("[combat show; hide") }, { false, "a [ without its ]" })
  T.eq({ M.ValidMacro("combat] show") }, { false, "a ] without its [" })
  T.eq((M.ValidMacro("[[combat]] show")), false, "nested")
  T.eq((M.ValidMacro("[combat]")), false, "no word after the conditions")
  T.eq((M.ValidMacro("[combat] show hide")), false, "two words")
  T.eq((M.ValidMacro("show\nhide")), false, "one line")
  T.eq({ M.ValidMacro(("[combat] show; "):rep(40) .. "hide") }, { false, "at most 500 characters" })
  T.eq((M.ValidMacro(42)), false)
end)

KeystoneSpec("Action bars: LibActionButton's config from the settings", function(T, ns)
  local M = ns.ActionBarsModel
  T.eq(M.LabConfig({ range = "off" }).outOfRangeColoring, "none")
  T.eq(M.LabConfig({ range = "button" }).outOfRangeColoring, "button")
  T.eq(M.LabConfig({ range = "hotkey" }).outOfRangeColoring, "hotkey")
  T.eq(M.LabConfig({}).outOfRangeColoring, "hotkey", "the default (decision 6)")
  T.eq(M.LabConfig({ showTooltip = true, tooltipCombat = true }).tooltip, "enabled")
  T.eq(M.LabConfig({ showTooltip = true, tooltipCombat = false }).tooltip, "nocombat")
  T.eq(M.LabConfig({ showTooltip = false, tooltipCombat = true }).tooltip, "disabled")
  local c = M.LabConfig({ hotkeys = false, macros = true, equipped = false })
  T.eq(c.hideElements, { macro = false, hotkey = true, equipped = true, border = false, borderIfEmpty = false })
  T.eq(M.LabConfig({ cooldownNumbers = "game" }).cooldownCount, nil, "the game's setting")
  T.eq(M.LabConfig({ cooldownNumbers = "on" }).cooldownCount, true)
  T.eq(M.LabConfig({ cooldownNumbers = "off" }).cooldownCount, false)
  c = M.LabConfig({ rangeColor = "FF0000", powerColor = "#0000FF" })
  T.eq({ c.colors.range, c.colors.mana }, { { 1, 0, 0 }, { 0, 0, 1 } })
  c = M.LabConfig({ rangeColor = "nope" })
  T.ok(math.abs(c.colors.range[1] - 0.8) < 0.01, "a bad color falls back to the default")
  c = M.LabConfig({ grid = true, flyout = "LEFT", castAnim = false, keyBoundTarget = "ACTIONBUTTON3" })
  T.eq({ c.showGrid, c.flyoutDirection, c.spellCastVFX, c.keyBoundTarget, c.keyBoundClickButton, c.actionButtonUI },
    { true, "LEFT", false, "ACTIONBUTTON3", "Keybind", true })
  c = M.LabConfig({ flyout = "SIDEWAYS" })
  T.eq({ c.flyoutDirection, c.keyBoundTarget, c.spellCastVFX, c.showGrid }, { "UP", false, true, false })
  local text = { hotkey = {} }
  T.ok(M.LabConfig({ text = text }).text == text, "the text blocks' config is passed through")
end)

KeystoneSpec("Action bars: text style flags", function(T, ns)
  local M = ns.ActionBarsModel
  T.eq({ M.TextFlags("none") }, { "", false })
  T.eq({ M.TextFlags("outline") }, { "OUTLINE", false })
  T.eq({ M.TextFlags("thick") }, { "THICKOUTLINE", false })
  T.eq({ M.TextFlags("shadow") }, { "", true })
  T.eq({ M.TextFlags("outlineShadow") }, { "OUTLINE", true })
  T.eq(M.TextFlags("keystone"), nil, "the Appearance style: the theme's to say")
  T.eq(M.TextFlags(nil), nil)
  for _, s in ipairs(ns.Theme.TEXT_STYLE_LIST) do T.ok(M.TextFlags(s.value) ~= nil, "every host style: " .. s.value) end
end)

KeystoneSpec("Action bars: the option list", function(T, ns)
  local M = ns.ActionBarsModel
  local P, AB = loadPlugin(ns)
  T.eq(P.id, "action.bars")
  local seen, stored, routes = {}, 0, {}
  for _, r in ipairs(M.ROUTES) do routes[r] = true end
  walk(P.options, function(o)
    if o.key then
      T.ok(o.key:match("^[%a_][%w_]*$") ~= nil, "a key the import keeps: " .. o.key)
      T.ok(not seen[o.key], "one option per key: " .. o.key)
      seen[o.key] = true
      if o.type ~= "header" and o.type ~= "execute" then stored = stored + 1 end
    end
    if o.refresh ~= nil then T.ok(routes[o.refresh], (o.key or "?") .. " names a known route: " .. tostring(o.refresh)) end
  end)
  T.ok(stored <= 450, "stored settings under the import's cap: " .. stored)
  T.ok(stored >= 13 * 18, "every bar's settings are there: " .. stored)
  -- The house's section order, each section once.
  local order, at = {}, 0
  for i, p in ipairs(M.PARTS) do order[p.label] = i end
  for _, o in ipairs(P.options) do
    if o.type == "header" and not o.hidden then
      T.ok(order[o.label] ~= nil, "a known section: " .. tostring(o.label))
      T.ok(order[o.label] > at, "in the house's order: " .. o.label)
      at = order[o.label]
    end
  end
  T.eq(P.options[1].label, "Look")
  -- Each bar: its toggle, and its popover rows all exist and are hidden.
  local byKey = {}
  walk(P.options, function(o) if o.key then byKey[o.key] = o end end)
  for _, d in ipairs(M.BARS) do
    T.ok(byKey[d.id .. "_on"] and not byKey[d.id .. "_on"].hidden, d.id .. "_on on the page")
    for _, key in ipairs(AB.QUICK[d.id]) do
      T.ok(byKey[key] ~= nil and byKey[key].hidden, key .. " is a hidden option")
    end
    T.eq(#AB.QUICK[d.id], 23)
  end
  for _, d in ipairs(M.EXTRA) do T.ok(byKey[d.id .. "_on"] ~= nil, d.id .. "_on") end
  -- The routes: every known one declared, handed to the host as P.routes (one per AB.Routes entry), none left over.
  for _, r in ipairs(M.ROUTES) do
    T.ok(type(AB.Routes[r]) == "function", "route " .. r)
    T.ok(type(P.routes[r]) == "function", "P.routes." .. r)
  end
  for name in pairs(P.routes) do T.ok(routes[name], "a known route: " .. name) end
  T.eq(P.OnSettingChanged, nil, "the host dispatches: no dispatcher of the plugin's")
  local called
  AB.Routes.layout = function(ctx, key) called = { ctx, key } end
  P.routes.layout(P, "ctx", "bar2_size")
  T.eq(called, { "ctx", "bar2_size" }, "a route gets the ctx and the key")
  T.eq(byKey.bar2_size.inheritLabel, "from all bars")
  T.eq(byKey.bar2_visMacro.validate("[combat] show; hide"), true)
  T.eq(byKey.range.default, "hotkey")
  T.eq(byKey.focusCast.default, false)
  -- The game's settings are cvar options (the host restores them when the plugin turns off).
  T.eq({ byKey.lock.cvar, byKey.grid.cvar, byKey.keyDown.cvar },
    { "lockActionBars", "alwaysShowActionBars", "ActionButtonUseKeyDown" })
  for _, k in ipairs({ "lock", "grid", "keyDown" }) do T.eq(byKey[k].inherit, nil, k .. ": the host reads the game's value") end
  T.eq(byKey.tooltipCombat.requires, "showTooltip", "Tooltips in combat: the host's preset")
end)

KeystoneSpec("Action bars: a Look row per bar, Show muted by a Visibility macro", function(T, ns)
  local M = ns.ActionBarsModel
  local P, AB = loadPlugin(ns)
  -- The first group of Look: one Element row per bar with looks, in order: the action bars, then pet and stance.
  T.eq(P.options[1].label, "Look")
  local group = P.options[2]
  T.eq({ group.type, group.label }, { "group", "Bar looks" })
  local panels = {}
  for i, o in ipairs(group.children) do
    T.eq(o.type, "element", "an element row")
    panels[i] = o.panel
  end
  local want = {}
  for _, d in ipairs(M.BARS) do want[#want + 1] = M.PanelId(d.id) end
  want[#want + 1] = M.PanelId("pet")
  want[#want + 1] = M.PanelId("stance")
  T.eq(panels, want, "every bar with looks")
  T.eq(group.children[1].label, "Bar 1")
  -- Show is muted while the bar's Visibility macro is set, read through the page's values.
  local byKey = {}
  walk(P.options, function(o) if o.key then byKey[o.key] = o end end)
  for _, key in ipairs({ "bar2_visibility", "pet_visibility", "stance_visibility", "totem_visibility" }) do
    local id = key:match("^(.-)_")
    local o = byKey[key]
    local values = {}
    local function get(k) return values[k] end
    T.eq(o.disabled(nil, get), false, key .. ": no macro")
    values[id .. "_visMacro"] = "[combat] show; hide"
    local off, why = o.disabled(nil, get)
    T.eq({ off, why }, { true, "clear the Visibility macro first" }, key .. ": the macro is used instead")
  end
  T.ok(byKey.visibility.hint:find("Visibility macro", 1, true) ~= nil, "the all-bars Show says so")
  -- Opacity next to the layout in each bar's popover, not under Content.
  local q = AB.QUICK.bar2
  local at = {}
  for i, k in ipairs(q) do at[k] = i end
  T.ok(at.bar2_alpha < at.bar2_hContent, "a bar's Opacity sits with its layout")
  T.eq(at.bar2_visMacro, at.bar2_visibility + 1, "the Visibility macro right after the Show it replaces")
  for _, id in ipairs({ "pet", "stance", "totem" }) do
    local oq, oat = AB.Other.QUICK[id], {}
    for i, k in ipairs(oq) do oat[k] = i end
    T.eq(oat[id .. "_visMacro"], oat[id .. "_visibility"] + 1, id .. ": the Visibility macro right after Show")
  end
end)

KeystoneSpec("Action bars: hints, reasons and choices read the house's way", function(T, ns)
  local P = loadPlugin(ns)
  walk(P.options, function(o)
    local name = o.key or o.label or "?"
    for _, text in ipairs({ o.hint, type(o.requires) == "table" and o.requires.reason or nil }) do
      T.ok(not text:find("%. "), name .. ": no inner sentence: " .. text)
      T.ok(not text:find("%.$"), name .. ": no trailing period")
      T.ok(#text <= 110, name .. ": short (" .. #text .. ")")
    end
    if type(o.values) == "table" then
      for i, v in ipairs(o.values) do
        if v.value == "off" or v.text == "Off" then T.eq(i, #o.values, name .. ": Off is the last choice") end
      end
    end
    T.ok(not (o.label or ""):find("%(%%%)"), name .. ": no (%) in a label")
    T.ok(not (o.label or ""):find("Mouse%-over"), name .. ": mouseover is one word")
  end)
end)

KeystoneSpec("Action bars: the namespace contract", function(T, ns)
  local _, AB, env = loadPlugin(ns)
  -- Parts: added in place after a key, or at the end.
  local before = #AB.Parts.clicks
  AB:Add("clicks", { { key = "selfCastKey", type = "select" } }, "selfCast")
  local keys = {}
  for i, o in ipairs(AB.Parts.clicks) do keys[i] = o.key end
  T.eq(keys[1], "selfCast")
  T.eq(keys[2], "selfCastKey", "right after the key it names")
  AB:Add("clicks", { { key = "mouseoverKey", type = "select" } })
  T.eq(AB.Parts.clicks[#AB.Parts.clicks].key, "mouseoverKey", "or at the end")
  T.eq(#AB.Parts.clicks, before + 2)
  AB:Add("content", { { key = "inBars", type = "toggle" } }, "bar1_on")
  T.eq(AB.Parts.content[1].children[2].key, "inBars", "into a group")
  T.fails(function() AB:Add("nosuch", {}) end, "an unknown part")
  -- Areas: in order, replaced by name, run protected.
  local ran = {}
  AB.Areas = {}
  AB:Area("a", { Enable = function() ran[#ran + 1] = "a" end, Disable = function() ran[#ran + 1] = "-a" end })
  AB:Area("b", { Enable = function() error("boom") end })
  AB:Area("c", { Enable = function() ran[#ran + 1] = "c" end, Disable = function() ran[#ran + 1] = "-c" end })
  AB:Area("b", { Enable = function() ran[#ran + 1] = "b" end })
  AB:RunAreas("Enable", false)
  AB:RunAreas("Disable", true)
  T.eq(ran, { "a", "b", "c", "-c", "-a" })
  AB:Area("d", { Enable = function() error("boom") end })
  local reported
  env.geterrorhandler = function() return function(msg) reported = msg end end
  AB:RunAreas("Enable", false)
  T.ok(reported and reported:find("(d Enable)", 1, true), "an area's error is reported, the others run")
  -- Buttons: registered once, listed by bar in index order.
  local b1, b2, b3 = {}, {}, {}
  AB:RegisterButton(b2, { bar = "bar2", index = 2, label = "Bar 2, button 2" })
  AB:RegisterButton(b1, { bar = "bar2", index = 1, label = "Bar 2, button 1" })
  AB:RegisterButton(b3, { bar = "pet", index = 1, kind = "pet" })
  AB:RegisterButton(b1, { label = "Bar 2, button 1 again" })
  local list = AB:ButtonsOf("bar2")
  T.eq({ #list, list[1].button == b1, list[2].button == b2, list[1].label }, { 2, true, true, "Bar 2, button 1 again" })
  T.eq(AB.ButtonInfo[b3].kind, "pet")
  T.eq(#AB.Buttons, 3)
end)
