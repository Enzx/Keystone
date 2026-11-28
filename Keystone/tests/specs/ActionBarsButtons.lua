-- Action bars: looks, texts and keys (Keystone_ActionBars/ButtonModel.lua, docs/ACTIONBARS.md §4.4.2, §4.4.3, §4.7),
-- and the options and hooks Looks.lua and Keys.lua add (every file of the plugin loaded offline with a stand-in K).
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

KeystoneSpec("Action bar keys: a key press as a binding chord", function(T, ns)
  local B = ns.ActionBarsButtons
  T.eq(B.KeyChord("F"), "F")
  T.eq(B.KeyChord("F", true, true, true), "ALT-CTRL-SHIFT-F", "alt, ctrl, shift in that order")
  T.eq(B.KeyChord("Q", false, true, true), "CTRL-SHIFT-Q")
  T.eq(B.KeyChord("1", false, false, true), "SHIFT-1")
  T.eq(B.KeyChord("NUMPAD5", true), "ALT-NUMPAD5")
  for _, m in ipairs({ "LSHIFT", "RSHIFT", "LCTRL", "RCTRL", "LALT", "RALT", "SHIFT", "CTRL", "ALT" }) do
    T.eq(B.KeyChord(m, false, false, true), nil, "a modifier alone binds nothing: " .. m)
  end
  T.eq(B.KeyChord("UNKNOWN"), nil)
  T.eq(B.KeyChord("LeftButton"), nil, "the left button clicks the button")
  T.eq(B.KeyChord("RightButton", true), nil, "the right button too")
  T.eq(B.KeyChord("MiddleButton"), "BUTTON3", "the middle button")
  T.eq(B.KeyChord("Button4", false, false, true), "SHIFT-BUTTON4")
  T.eq(B.KeyChord("Button5", true), "ALT-BUTTON5")
  T.eq(B.KeyChord("MOUSEWHEELUP", false, false, true), "SHIFT-MOUSEWHEELUP", "the wheel")
  T.eq(B.KeyChord("MOUSEWHEELDOWN"), "MOUSEWHEELDOWN")
  T.eq(B.KeyChord("ESCAPE"), "ESCAPE", "Escape is a key (the mode reads it as clear)")
  T.eq(B.KeyChord(""), nil)
  T.eq(B.KeyChord(nil), nil)
  T.eq(B.KeyText("CTRL-SHIFT-Q"), "Ctrl-Shift-Q", "readable when the game's own text is missing")
end)

KeystoneSpec("Action bar keys: short key names", function(T, ns)
  local S = ns.ActionBarsButtons.ShortKey
  T.eq(S("SHIFT-1"), "s1")
  T.eq(S("CTRL-SHIFT-Q"), "csQ")
  T.eq(S("ALT-BUTTON3"), "aM3")
  T.eq(S("ALT-CTRL-SHIFT-F"), "acsF")
  T.eq(S("SHIFT-CTRL-ALT-F"), "acsF", "the letters in a, c, s order whatever the binding's")
  T.eq(S("BUTTON3"), "M3")
  T.eq(S("BUTTON4"), "M4")
  T.eq(S("BUTTON5"), "M5")
  T.eq(S("MOUSEWHEELUP"), "WU")
  T.eq(S("SHIFT-MOUSEWHEELDOWN"), "sWD")
  for n = 0, 9 do T.eq(S("NUMPAD" .. n), "N" .. n) end
  T.eq({ S("NUMPADPLUS"), S("NUMPADMINUS"), S("NUMPADMULTIPLY"), S("NUMPADDIVIDE"), S("NUMPADDECIMAL") },
    { "N+", "N-", "N*", "N/", "N." })
  local long = { SPACE = "Sp", BACKSPACE = "Bs", ENTER = "Ent", TAB = "Tab", ESCAPE = "Esc", INSERT = "Ins",
    DELETE = "Del", HOME = "Hm", END = "End", PAGEUP = "PU", PAGEDOWN = "PD", UP = "Up", DOWN = "Dn", LEFT = "Lt",
    RIGHT = "Rt", CAPSLOCK = "Cap" }
  for key, short in pairs(long) do T.eq(S(key), short, key) end
  T.eq(S("F12"), "F12", "anything else as the game names it")
  T.eq(S("Q"), "Q")
  T.eq(S("SHIFT--"), "s-", "a dash key keeps its dash")
  T.eq(S("-"), "-")
  T.eq(S(""), nil)
  T.eq(S(nil), nil)
end)

KeystoneSpec("Action bar keys: the binding each button answers", function(T, ns)
  local B, M = ns.ActionBarsButtons, ns.ActionBarsModel
  local names = { bar1 = "ACTIONBUTTON", bar2 = "MULTIACTIONBAR1BUTTON", bar3 = "MULTIACTIONBAR2BUTTON",
    bar4 = "MULTIACTIONBAR3BUTTON", bar5 = "MULTIACTIONBAR4BUTTON", bar6 = "MULTIACTIONBAR5BUTTON",
    bar7 = "MULTIACTIONBAR6BUTTON", bar8 = "MULTIACTIONBAR7BUTTON" }
  for id, prefix in pairs(names) do
    for _, i in ipairs({ 1, 5, 12 }) do
      T.eq(B.BindingTarget(id, i, M.ButtonName(M.Def(id), i)), prefix .. i, "the game's name for " .. id)
    end
  end
  T.eq(B.BindingTarget("pet", 3, "KeystonePetButton3"), "BONUSACTIONBUTTON3")
  T.eq(B.BindingTarget("stance", 2, "KeystoneStanceButton2"), "SHAPESHIFTBUTTON2")
  T.eq(B.BindingTarget("page2", 1, M.ButtonName(M.Def("page2"), 1)), "CLICK KeystoneActionButton13:Keybind")
  for _, id in ipairs({ "class1", "class2", "class3", "class4" }) do
    local name = M.ButtonName(M.Def(id), 4)
    T.eq(B.BindingTarget(id, 4, name), "CLICK " .. name .. ":Keybind", id .. " has no game name")
  end
  T.eq(B.BindingTarget("totem", 2, "KeystoneTotemButton2"), "CLICK KeystoneTotemButton2:Keybind")
  T.eq(B.BindingTarget("totem", 2, nil), nil, "a CLICK binding needs the frame's name")
  T.eq({ B.ClickParts("CLICK KeystoneActionButton13:Keybind") }, { "KeystoneActionButton13", "Keybind" })
  T.eq(B.ClickParts("ACTIONBUTTON1"), nil)
  T.ok(B.IsClick("CLICK KeystonePetButton1:LeftButton"))
  T.ok(not B.IsClick("SHAPESHIFTBUTTON1"))
  -- Bars 1-8 agree with the foundation's binding names and the foundation's CLICK form.
  for _, d in ipairs(M.BARS) do
    local name = M.ButtonName(d, 7)
    T.eq(B.BindingTarget(d.id, 7, name), M.Binding(d, 7) or M.ClickBinding(name), d.id)
  end
end)

KeystoneSpec("Action bar keys: override bindings and the toast", function(T, ns)
  local B = ns.ActionBarsButtons
  local plan, sig = B.OverridePlan({
    { name = "KeystoneActionButton2", click = "Keybind", keys = { "2", "SHIFT-2" } },
    { name = "KeystoneActionButton1", click = "Keybind", keys = { "1" } },
    { name = "KeystonePetButton1", keys = { "CTRL-1" } },
    { name = "KeystoneActionButton61", click = "Keybind", keys = {} },
    { name = "KeystoneActionButton62", click = "Keybind", keys = { "1" } },
    { keys = { "F" } },
  })
  T.eq(#plan, 4, "every key once; a button without a name is skipped")
  T.eq(plan[1], { key = "1", name = "KeystoneActionButton1", click = "Keybind" }, "by key; the first one asking wins")
  T.eq(plan[3], { key = "CTRL-1", name = "KeystonePetButton1" }, "the left button for the game's templates")
  local _, again = B.OverridePlan({
    { name = "KeystonePetButton1", keys = { "CTRL-1" } },
    { name = "KeystoneActionButton1", click = "Keybind", keys = { "1" } },
    { name = "KeystoneActionButton2", click = "Keybind", keys = { "SHIFT-2", "2" } },
  })
  T.eq(again, sig, "the same bindings: the same signature (nothing set again)")
  local _, changed = B.OverridePlan({ { name = "KeystoneActionButton1", click = "Keybind", keys = { "3" } } })
  T.ok(changed ~= sig)
  T.eq({ B.OverridePlan({}) }, { {}, "" })
  T.eq(B.BindToast("F", "Bar 2, button 5", "Target nearest enemy"), "F: Bar 2, button 5 (was Target nearest enemy)")
  T.eq(B.BindToast("Shift-F", "Bar 2, button 5", nil), "Shift-F: Bar 2, button 5")
  T.eq(B.BindToast("F", "Bar 2, button 5", ""), "F: Bar 2, button 5")
end)

KeystoneSpec("Action bar looks: what each look draws", function(T, ns)
  local B = ns.ActionBarsButtons
  local plain = { hasArt = true }
  local theme = B.LookParts(nil, plain)
  T.eq({ theme.look, theme.game, theme.crop, theme.mask, theme.edge, theme.inset, theme.slot, theme.states },
    { "theme", false, 0.08, false, "theme", 1, "theme", "accent" }, "Match theme: cropped, a 1 px edge, the accent")
  local onBlizzard = B.LookParts(nil, { hasArt = true, themeBlizzard = true })
  T.eq({ onBlizzard.look, onBlizzard.game, onBlizzard.mask, onBlizzard.states }, { "theme", true, true, "game" },
    "Match theme on the Blizzard themes wears the game's art")
  T.eq(B.LookParts(nil, { themeBlizzard = true }).game, false, "unless the client lacks it")
  local bliz = B.LookParts("blizzard", plain)
  T.eq({ bliz.look, bliz.game, bliz.crop, bliz.mask, bliz.edge, bliz.slot, bliz.states },
    { "blizzard", true, 0, true, nil, "game", "game" }, "Blizzard: the template's own art")
  T.eq(B.LookParts("blizzard", {}).look, "theme", "Blizzard without the art: Match theme")
  local bronze = B.LookParts("bronze", plain)
  T.eq({ bronze.game, bronze.crop, bronze.edge, bronze.inset, bronze.slot, bronze.states },
    { false, 0.08, "bronze", 4, "bronze", "accent" }, "Bronze: the rings, the icon inside them")
  T.eq(B.LookParts("bronze", { themeBlizzard = true, hasArt = true }).edge, "bronze", "on every theme")
  local minimal = B.LookParts("minimal", plain)
  T.eq({ minimal.game, minimal.crop, minimal.edge, minimal.inset, minimal.slot }, { false, 0.08, nil, 0, "none" },
    "Minimal: the icon alone, empty slots invisible")
  T.eq(B.LookParts("minimal", { grid = true }).slot, "faint", "empty slots faint with the grid")
  local masque = B.LookParts("masque", { masque = true })
  T.eq({ masque.look, masque.masque, masque.game }, { "masque", true, false }, "Masque skins, Keystone draws nothing")
  T.eq(B.LookParts("masque", {}).look, "theme", "without Masque: Match theme")
  T.eq(B.LookParts("nosuch", plain).look, "theme", "an unknown look: Match theme")
  T.eq(B.LookParts(nil).look, "theme")
  -- The bronze rings are the bar kit's (W.BRONZE_RINGS): the icon sits at the track's inset.
  local rings = ns.Widgets.BRONZE_RINGS
  T.eq({ rings[1][1], rings[#rings][1], rings[#rings][2] }, { "outer", "track", bronze.inset })
end)

KeystoneSpec("Action bar texts: LibActionButton's text config", function(T, ns)
  local B = ns.ActionBarsButtons
  local values = {}
  for _, s in ipairs(ns.Util.Spots("c")) do values[#values + 1] = s.value end
  T.eq(#values, 9, "the 3x3 place picker (K.Spots), with the button's middle")
  for _, v in ipairs(values) do
    local point = ns.Presets.SpotPoint(v)
    T.ok(point ~= nil, v)
    if v == "c" then T.eq(point, "CENTER", "the middle cell") end
  end
  T.eq({ B.TextOffset("TOPRIGHT") }, { -2, -3 }, "a corner text steps inside the frame")
  T.eq({ B.TextOffset("BOTTOMLEFT") }, { 2, 3 })
  T.eq({ B.TextOffset("BOTTOM") }, { 0, 3 })
  T.eq({ B.TextOffset("CENTER") }, { 0, 0 })
  local c = B.TextConfig({ size = 14, point = "TOPRIGHT", justify = "RIGHT" }, "Fonts\\ARIALN.TTF", "OUTLINE",
    { 0.75, 0.75, 0.75 })
  T.eq(c, { font = { font = "Fonts\\ARIALN.TTF", size = 14, flags = "OUTLINE" }, color = { 0.75, 0.75, 0.75 },
    position = { anchor = "TOPRIGHT", relAnchor = "TOPRIGHT", offsetX = -2, offsetY = -3 }, justifyH = "RIGHT" })
  c = B.TextConfig({}, nil, nil, nil)
  T.eq({ c.font.font, c.font.size, c.font.flags, c.position.anchor, c.justifyH, c.color },
    { false, 12, "", "CENTER", "CENTER", { 1, 1, 1 } }, "the library's own font when none is given")
end)

KeystoneSpec("Action bar looks and keys: options and hooks", function(T, ns)
  local P, AB = loadPlugin(ns)
  local byKey, order = {}, {}
  local function walk(list)
    for _, o in ipairs(list) do
      if o.key then byKey[o.key] = o order[#order + 1] = o.key end
      if o.type == "group" then walk(o.children or {}) end
    end
  end
  walk(P.options)
  local function at(key) for i, k in ipairs(order) do if k == key then return i end end end
  -- The three text blocks (§4.12): Hotkey text right after Hotkeys, Macro name text right after Macro names (each
  -- before the next toggle), Count text, always shown, in Look after Opacity.
  local blocks = { hotkey = { 14, "BFBFBF", "tr", "RIGHT" }, count = { 16, nil, "br", "RIGHT" },
    macro = { 10, nil, "b", "CENTER" } }
  local after = { hotkey = { "hotkeys", "macros" }, macro = { "macros", "equipped" }, count = { "alpha", "arrangement" } }
  for prefix, d in pairs(blocks) do
    for _, f in ipairs({ "Font", "Size", "Style", "Color", "Place", "Justify" }) do
      local o = byKey[prefix .. f]
      T.ok(o ~= nil and o.refresh == "texts", prefix .. f .. " (route texts)")
      local from, to = after[prefix][1], after[prefix][2]
      T.ok(at(prefix .. f) > at(from) and at(prefix .. f) < at(to), prefix .. f .. " in its place")
    end
    T.eq({ byKey[prefix .. "Size"].default, byKey[prefix .. "Color"].default, byKey[prefix .. "Place"].default,
      byKey[prefix .. "Justify"].default }, d, prefix .. " defaults")
    T.eq({ byKey[prefix .. "Size"].min, byKey[prefix .. "Size"].max }, { 6, 32 }, "the text block's own range")
  end
  T.eq(byKey.countColor.theme, "color.text", "the count's color is the theme's text color")
  -- Cast on key press right after Lock buttons, Start binding right after it (under Buttons).
  T.eq(at("keyDown"), at("lock") + 1)
  T.eq(at("bindKeys"), at("keyDown") + 1)
  T.eq({ byKey.keyDown.refresh, byKey.keyDown.type, byKey.keyDown.cvar }, { nil, "toggle", "ActionButtonUseKeyDown" },
    "the game's setting: the host shows, writes and restores it")
  T.eq(byKey.keyDown.inherit, nil)
  T.eq({ byKey.bindKeys.type, byKey.bindKeys.buttonText }, { "execute", "Start binding" })
  -- Hooks the foundation calls.
  T.ok(type(AB.Text) == "function" and type(AB.Routes.texts) == "function")
  T.eq(AB.Routes.cvar, nil, "no route of its own for the game's settings")
  T.ok(type(AB.Look.Apply) == "function" and type(AB.Look.Refresh) == "function")
  local keys = {}
  for i, l in ipairs(AB.Look.LOOKS) do keys[i] = l.key end
  T.eq(keys, { "blizzard", "bronze", "minimal", "masque" })
  T.ok(type(AB.Look.LOOKS[1].available) == "function" and type(AB.Look.LOOKS[4].available) == "function",
    "Blizzard and Masque are offered only where the client has them")
  T.ok(type(AB.Keys.Reassign) == "function" and type(AB.Keys.Start) == "function" and type(AB.Keys.Stop) == "function")
  T.ok(type(AB.Commands.lock) == "function" and type(AB.Commands.keys) == "function", "/ks bars lock, /ks bars keys")
  T.ok(P.commands == AB.Commands, "handed to the host as P.commands")
  local areas = {}
  for _, a in ipairs(AB.Areas) do areas[a.name] = true end
  T.ok(areas.looks and areas.keys, "the looks' and keys' areas")
  -- Offline, without a ctx, the hooks do nothing.
  local config = {}
  AB.Text("bar1", config)
  T.eq(config.text, nil)
  AB.Keys.Reassign()
  AB.Keys.Start("bar1")
  T.ok(not AB.Keys.Active())
end)
