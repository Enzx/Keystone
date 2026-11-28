-- Settings blocks (ARCHITECTURE §7.9): the text, texture and border blocks' option generation, texture values (parsing,
-- encoding, the ratio, what each kind may hold), fit geometry and texture coordinates, border plans and insets, the
-- text size, the option checks and the import check. Pure; runs offline and in-game, on a scratch profile.
local function withUI(ns, ui, fn)
  local Storage = ns.Storage
  local saved = Storage.profile
  Storage.profile = { ui = ui }
  local ok, err = pcall(fn)
  Storage.profile = saved
  if not ok then error(err, 0) end
end

local function ensureMedia(ns)
  if not ns.Media:Fetch("border", "Blizzard Dialog") then ns.Media:Init() end
end

-- UI/Settings.lua is loaded in-game; offline it is loaded into a scratch table that reads the rest from ns (as the
-- design language specs do).
local function settings(ns)
  if ns.Settings then return ns.Settings end
  local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone_Dev.Specs.Blocks%.lua$") or ""
  local scratch = setmetatable({}, { __index = ns })
  assert(loadfile(root .. "Keystone/UI/Settings.lua"))("Keystone", scratch)
  return scratch.Settings
end

local function near(T, a, b, msg)
  T.ok(type(a) == "number" and math.abs(a - b) < 1e-6, (msg or "") .. " (" .. tostring(a) .. " vs " .. tostring(b) .. ")")
end

KeystoneSpec("Blocks: texture values are read", function(T, ns)
  local M = ns.Media
  T.eq(M.ParseTexture(nil), { source = "theme" })
  T.eq(M.ParseTexture(""), { source = "theme" })
  T.eq(M.ParseTexture(":none"), { source = "none" })
  T.eq(M.ParseTexture(":line"), { source = "line" })
  T.eq(M.ParseTexture("layout:Dialog"), { source = "layout", name = "Dialog" })
  T.eq(M.ParseTexture("layout:ButtonFrameTemplateNoPortrait"), nil, "the window stays the Window frame setting")
  T.eq(M.ParseTexture("Blizzard Dialog"), { source = "media", name = "Blizzard Dialog" })
  T.eq(M.ParseTexture("atlas:QuestLog-main-background;r=1.6"), { source = "atlas", atlas = "QuestLog-main-background", ratio = 1.6 })
  T.eq(M.ParseTexture("file:Interface\\QuestFrame\\QuestBG;c=0,0.75,0,0.5;r=1.5"),
    { source = "file", file = "Interface\\QuestFrame\\QuestBG", coords = { 0, 0, 0, 0.5, 0.75, 0, 0.75, 0.5 }, ratio = 1.5 },
    "l, r, t, b become the 8 coordinates")
  T.eq(M.ParseTexture("file:136235"), { source = "file", file = 136235 }, "a file id")
  T.eq(M.ParseTexture("file:Interface\\A;c=0,0,0,1,1,0,1,1").coords, { 0, 0, 0, 1, 1, 0, 1, 1 }, "8 coordinates as they are")
  for _, bad in ipairs({ ":foo", "file:C:\\evil.tga", "file:1.5", "atlas:", "atlas:x y", "atlas:a;r=0", "atlas:a;r=x",
    "file:Interface\\A;c=0,1,0", "file:Interface\\A;c=0,1,0,9", "atlas:a;c=0,1,0,1", "file:Interface\\A;q=1",
    "file:Interface\\A;r=1junk", "a|b", "atlas:a\n", 5, true, ("x"):rep(65) }) do
    T.eq(M.ParseTexture(bad), nil, "refused: " .. tostring(bad))
  end
end)

KeystoneSpec("Blocks: texture values are written, with the ratio", function(T, ns)
  local M = ns.Media
  T.eq(M.EncodeTexture({ source = "theme" }), nil)
  T.eq(M.EncodeTexture({ source = "none" }), ":none")
  T.eq(M.EncodeTexture({ source = "line" }), ":line")
  T.eq(M.EncodeTexture({ source = "layout", name = "TooltipDefaultLayout" }), "layout:TooltipDefaultLayout")
  T.eq(M.EncodeTexture({ source = "layout", name = "Nope" }), nil)
  T.eq(M.EncodeTexture({ source = "media", name = "Solid" }), "Solid")
  T.eq(M.EncodeTexture({ atlas = "QuestLog-main-background", ratio = 1.6 }), "atlas:QuestLog-main-background;r=1.6", "a plain art spec")
  T.eq(M.EncodeTexture({ atlas = "a", ratio = 1 / 3 }), "atlas:a;r=0.3333", "4 decimals")
  T.eq(M.EncodeTexture({ file = "Interface\\A", coords = { 0, 0, 0, 1, 1, 0, 1, 1 } }), "file:Interface\\A", "the whole file has no coords")
  T.eq(M.EncodeTexture({ file = 99, coords = M.Rect8(0.1, 0.9, 0.2, 0.8), ratio = 2 }), "file:99;c=0.1,0.9,0.2,0.8;r=2", "an upright part: l,r,t,b")
  T.eq(M.EncodeTexture({ file = 99, coords = { 0, 0, 0.1, 1, 1, 0, 0.9, 1 } }), "file:99;c=0,0,0.1,1,1,0,0.9,1", "otherwise all 8")
  T.eq(M.EncodeTexture({ file = "C:\\evil.tga" }), nil, "nothing Parse would refuse")
  T.eq(M.EncodeTexture("Solid"), nil, "only tables")
  for _, v in ipairs({ ":none", ":line", "layout:Dialog", "Solid", "atlas:a;r=1.6", "file:Interface\\A;c=0.1,0.9,0.2,0.8;r=0.75" }) do
    T.eq(M.EncodeTexture(M.ParseTexture(v)), v, "round trip " .. v)
  end
  T.ok(M.SameTexture("atlas:a;r=1.6", "atlas:a"), "the ratio aside")
  T.ok(M.SameTexture(nil, ""), "both the theme's")
  T.ok(not M.SameTexture("file:9;c=0,0.5,0,1", "file:9"), "a part is another picture")
  T.ok(not M.SameTexture(":none", nil))
end)

KeystoneSpec("Blocks: what each kind of texture may hold", function(T, ns)
  local M = ns.Media
  local function check(v, kind, sources, none) return { M.CheckTexture(v, kind, sources, none) } end
  T.eq(check(nil, "statusbar"), { true }, "the theme's: stored as nothing")
  T.eq(check("Keystone Flat", "statusbar"), { true, "Keystone Flat" })
  T.eq(check("atlas:a", "statusbar"), { false, "not one of the choices" }, "a bar texture is the theme's or Media's")
  T.eq(check(":none", "statusbar"), { false, "not one of the choices" })
  T.eq(check("atlas:a;r=2", "art"), { true, "atlas:a;r=2" })
  T.eq(check("Solid", "art"), { false, "not one of the choices" }, "a picture is no media texture")
  T.eq(check(":none", "art"), { true, ":none" })
  T.eq(check(":none", "art", nil, false), { false, "not one of the choices" }, "none = false takes Off away")
  T.eq(check("layout:Dialog", "border"), { true, "layout:Dialog" })
  T.eq(check(":line", "border"), { true, ":line" })
  T.eq(check(":line", "background"), { false, "not one of the choices" })
  T.eq(check("layout:Dialog", "background"), { false, "not one of the choices" })
  T.eq(check("file:9", "background", { "theme", "media" }), { false, "not one of the choices" }, "fewer sources")
  T.eq(check("file:9", "background"), { true, "file:9" })
  T.eq(check("file:C:\\x", "background"), { false, "not a texture Keystone can read" })
end)

KeystoneSpec("Blocks: names of texture values", function(T, ns)
  local L = ns.Media.TextureLabel
  T.eq(L(nil), "Theme default")
  T.eq(L(":none"), "Off")
  T.eq(L(":line"), "Thin line")
  T.eq(L("layout:Dialog"), "Dialog frame")
  T.eq(L("Solid"), "Solid")
  T.eq(L("atlas:QuestLog-main-background;r=1.6"), "Quest log (dark paper)", "Keystone's name for art it knows")
  T.eq(L("file:Interface\\Spellbook\\Spellbook-Page-1"), "Spellbook page 1")
  T.eq(L("file:Interface\\Spellbook\\Spellbook-Page-1;c=0,0.5,0,1"), "Spellbook-Page-1 (part)")
  T.eq(L("atlas:Other-Atlas"), "Other-Atlas")
  T.eq(L("file:123"), "file 123")
end)

KeystoneSpec("Blocks: fit geometry keeps a picture's shape", function(T, ns)
  local F = ns.Media.FitGeometry
  T.eq(F(200, 100, 1, "fit"), { x = 50, y = 0, w = 100, h = 100, l = 0, r = 1, t = 0, b = 1 }, "fit: centred, full height")
  T.eq(F(100, 200, 2, "fit"), { x = 0, y = 75, w = 100, h = 50, l = 0, r = 1, t = 0, b = 1 }, "fit: full width")
  T.eq(F(200, 100, 1, "cover"), { x = 0, y = 0, w = 200, h = 100, l = 0, r = 1, t = 0.25, b = 0.75 }, "cover: top and bottom cut")
  T.eq(F(100, 200, 1, "cover"), { x = 0, y = 0, w = 100, h = 200, l = 0.25, r = 0.75, t = 0, b = 1 }, "cover: the sides cut")
  T.eq(F(200, 100, 2, "cover"), { x = 0, y = 0, w = 200, h = 100, l = 0, r = 1, t = 0, b = 1 }, "the same shape: nothing cut")
  T.eq(F(200, 100, 1, "stretch"), { x = 0, y = 0, w = 200, h = 100, l = 0, r = 1, t = 0, b = 1 })
  T.eq(F(200, 100, nil, "fit"), { x = 0, y = 0, w = 200, h = 100, l = 0, r = 1, t = 0, b = 1 }, "an unknown ratio stretches")
  T.eq(F(0, 100, 1, "fit").w, 0, "no size yet")
end)

KeystoneSpec("Blocks: cropping maps through a picture's own coordinates", function(T, ns)
  local M = ns.Media
  T.eq(M.MapCoords(nil, 0, 1, 0, 1), { 0, 0, 0, 1, 1, 0, 1, 1 }, "the whole of the whole")
  T.eq(M.MapCoords(nil, 0, 1, 0.25, 0.75), { 0, 0.25, 0, 0.75, 1, 0.25, 1, 0.75 })
  local c = M.MapCoords(M.Rect8(0.5, 1, 0, 0.5), 0, 0.5, 0, 1)
  T.eq(c, { 0.5, 0, 0.5, 0.5, 0.75, 0, 0.75, 0.5 }, "half of a part")
  local turned = { 1, 0, 0, 0, 1, 1, 0, 1 } -- a picture drawn turned a quarter
  local half = M.MapCoords(turned, 0, 0.5, 0, 1)
  near(T, half[5], 1, "UR x") near(T, half[6], 0.5, "UR y")
  near(T, half[7], 0, "LR x") near(T, half[8], 0.5, "LR y")
end)

KeystoneSpec("Blocks: border plans and the room they take", function(T, ns)
  local M, Th = ns.Media, ns.Theme
  local yes, no = function() return true end, function() return false end
  local function plan(v, w, h, extra)
    local o = { windows = Th.WINDOWS, has = yes, fetch = function(n) return n == "Edge" and "Interface\\Edge" or nil end }
    for k, x in pairs(extra or {}) do o[k] = x end
    local p = M.BorderPlan(v, w, h, o)
    return { p.mode, p.l, p.t, p.r, p.b }
  end
  T.eq(plan(":none", 100, 100), { "none", 0, 0, 0, 0 })
  T.eq(plan(":line", 100, 100), { "line", 1, 1, 1, 1 })
  T.eq(plan("layout:Dialog", 200, 200), { "layout", 11, 11, 11, 11 })
  T.eq(plan("layout:TooltipDefaultLayout", 200, 200), { "layout", 4, 4, 4, 4 })
  T.eq(plan("layout:Dialog", 60, 200), { "line", 1, 1, 1, 1 }, "too small for the corners: a thin line")
  T.eq(plan("layout:Dialog", 200, 200, { has = no }), { "line", 1, 1, 1, 1 }, "not on this client")
  T.eq(plan("layout:Dialog", 0, 0), { "layout", 11, 11, 11, 11 }, "a size not known yet counts as fitting")
  T.eq(plan("Edge", 200, 200), { "edge", 5, 5, 5, 5 }, "a media edge: a third of its size")
  T.eq(plan("Edge", 200, 200, { size = 9 }), { "edge", 3, 3, 3, 3 })
  T.eq(plan("Edge", 20, 200), { "line", 1, 1, 1, 1 }, "too small for its corners")
  local dialog = { layout = "Dialog", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 32, inset = 11, tintBorder = false }
  local p = M.BorderPlan(nil, 200, 200, { windows = Th.WINDOWS, has = yes, style = dialog })
  T.eq({ p.mode, p.layout, p.theme, p.tint }, { "layout", "Dialog", true, false }, "the theme's frame")
  p = M.BorderPlan(nil, 200, 200, { windows = Th.WINDOWS, has = no, style = dialog })
  T.eq({ p.mode, p.edge, p.l }, { "edge", 32, 11 }, "without the layout: the theme's backdrop edge")
  p = M.BorderPlan("Missing", 200, 200, { windows = Th.WINDOWS, style = { pixel = true, tintBorder = true } })
  T.eq({ p.mode, p.theme, p.tint, p.l }, { "line", true, true, 1 }, "a media name not installed: the theme's")
end)

KeystoneSpec("Blocks: frame styles take texture values", function(T, ns)
  ensureMedia(ns)
  local Th = ns.Theme
  local yes, no = function() return true end, function() return false end
  withUI(ns, { theme = "Blizzard", panelBorder = ":line" }, function()
    local s = Th:FrameStyle("panel", nil, nil, yes)
    T.eq({ s.layout, s.pixel, s.edgeSize }, { nil, true, 1 }, "a thin line in place of the dialog frame")
  end)
  withUI(ns, { theme = "Modern Dark", panelBorder = ":none", panelBackground = "Blizzard Dialog Background" }, function()
    local s = Th:FrameStyle("panel")
    T.eq({ s.noBorder, s.bgFile }, { true, "Interface\\DialogFrame\\UI-DialogBox-Background" })
  end)
  withUI(ns, { theme = "Modern Dark", panelBorder = "layout:Dialog" }, function()
    T.eq(Th:FrameStyle("panel", nil, nil, yes).layout, "Dialog", "the game's frame as the border")
    T.eq(Th:FrameStyle("panel", nil, nil, no).pixel, true, "a client without it: a thin line")
    T.eq(Th:FrameStyle("control", nil, nil, yes).layout, nil, "only panels and toasts take it")
  end)
  withUI(ns, { theme = "Modern Dark", panelBackground = ":none" }, function()
    T.eq(Th:FrameStyle("panel").noBg, true)
  end)
  withUI(ns, { theme = "Modern Dark", panelBackground = "atlas:QuestLog-main-background" }, function()
    local s = Th:FrameStyle("panel")
    T.eq({ s.picture and s.picture.atlas, s.bgFile }, { "QuestLog-main-background", ns.Media.WHITE }, "a picture: the panel's art draws it")
  end)
  withUI(ns, { theme = "Blizzard", statusbar = "Keystone Flat" }, function()
    T.eq(Th:Texture("statusbar"), ns.Media.WHITE, "the player's bar texture")
    T.eq(Th:Texture("statusbar", true), "Interface\\TargetingFrame\\UI-StatusBar", "own: the theme's")
  end)
end)

KeystoneSpec("Blocks: the text block", function(T, ns)
  local O = ns.Presets
  T.eq(O.Key("name", "Font"), "nameFont")
  T.eq(O.Key("", "Font"), "font")
  T.eq(O.Key(nil, "BorderColor"), "borderColor")
  T.eq(O.Keys("text", "aura"), { font = "auraFont", size = "auraSize", style = "auraStyle", color = "auraColor", place = "auraPlace", justify = "auraJustify" })
  local g = O.Text("name", { label = "Name text", refresh = "fonts", requires = "showName" })
  T.eq({ g.type, g.label, #g.children }, { "group", "Name text", 4 })
  local keys, types = {}, {}
  for i, o in ipairs(g.children) do keys[i], types[i] = o.key, o.type end
  T.eq(keys, { "nameFont", "nameSize", "nameStyle", "nameColor" })
  T.eq(types, { "media", "range", "select", "color" })
  local font, size, style, color = g.children[1], g.children[2], g.children[3], g.children[4]
  T.eq({ font.mediatype, font.default, font.label }, { "font", nil, "Font" })
  T.eq({ size.min, size.max, size.default, size.percent }, { 6, 32, 12, nil })
  T.eq({ style.default, style.values()[1].value, style.values()[2].value }, { "keystone", "keystone", "none" }, "Keystone's first")
  T.eq({ color.theme, color.default }, { "color.text", nil }, "the theme's text color")
  for _, o in ipairs(g.children) do T.eq({ o.refresh, o.requires }, { "fonts", "showName" }, "passed to " .. o.key) end
  local flat = O.Text("aura", { label = "Aura text", flat = true, percent = true, fields = { "size", "color", "place" },
    places = { { value = "br", text = "Bottom right" } }, defaults = { size = 90, color = "FFFFFF", place = "br" },
    hints = { size = "of the icon's" }, over = { color = { own = true } } })
  T.eq(#flat, 3)
  T.eq({ flat[1].label, flat[1].min, flat[1].max, flat[1].step, flat[1].default, flat[1].percent, flat[1].hint },
    { "Aura text size (%)", 50, 200, 5, 90, true, "of the icon's" })
  T.eq({ flat[2].label, flat[2].default, flat[2].theme, flat[2].own }, { "Aura text color", "FFFFFF", nil, true })
  T.eq({ flat[3].key, flat[3].label, flat[3].widget, flat[3].default }, { "auraPlace", "Aura text place", "spots", "br" })
  T.eq(O.Text("x", { fields = { "place" }, places = {} }).children[1].label, "Text place", "a place names its thing in a group too")
  T.fails(function() O.Text("x", { fields = { "place" } }) end, "a place needs its places")
  T.fails(function() O.Text("x", { fields = { "nope" } }) end, "an unknown field")
  T.eq(O.Text("x", { fields = { "justify" } }).children[1].default, "CENTER")
  T.eq(O.SpotPoint("tl"), "TOPLEFT")
  T.eq(O.SpotPoint("own"), "CENTER", "the middle cell")
  T.eq(ns.Theme.TextSize(14), 14)
  T.eq(ns.Theme.TextSize(150, true, 12), 18)
  T.eq(ns.Theme.TextSize(10, true, 12), 6, "never under 6")
  T.eq(ns.Theme.TextSize(nil, true, 12), 12, "no share: the usual size")
end)

KeystoneSpec("Blocks: the texture and border blocks", function(T, ns)
  local O = ns.Presets
  local bar = O.Texture("bar", { kind = "statusbar" })
  T.eq({ bar.label, #bar.children, bar.children[1].key, bar.children[1].type, bar.children[1].kind },
    { "Bar texture", 1, "barTexture", "texture", "statusbar" }, "a bar texture is the picker alone")
  local fill = O.Texture("fill", { kind = "art", fit = "cover", sources = { "game" }, none = false, refresh = "draw",
    disabled = function(ctx) return ctx.off, "off" end })
  local keys = {}
  for i, o in ipairs(fill.children) do keys[i] = o.key end
  T.eq(keys, { "fillTexture", "fillColor", "fillAlpha", "fillFit" })
  local pic, tint, alpha, fit = fill.children[1], fill.children[2], fill.children[3], fill.children[4]
  T.eq({ pic.label, pic.kind, pic.sources, pic.none }, { "Picture", "art", { "game" }, false })
  T.eq({ tint.type, tint.default, tint.inheritLabel }, { "color", nil, "its own colors" })
  T.eq({ alpha.min, alpha.max, alpha.default }, { 0, 1, 1 })
  T.eq({ fit.default, #fit.values, fit.refresh }, { "cover", 3, "draw" })
  local function ctx(value, off) return { off = off, Get = function(_, k) return k == "fillTexture" and value or nil end } end
  T.eq({ fit.disabled(ctx("atlas:a")) }, { false }, "a picture can be fitted")
  T.eq({ fit.disabled(ctx("Solid")) }, { true, "pick a picture first" })
  T.eq({ fit.disabled(ctx("atlas:a", true)) }, { true, "off" }, "the caller's dependency too")
  T.eq({ tint.disabled(ctx(nil, true)) }, { true, "off" })
  T.eq(O.Texture("bg", { flat = true })[2].label, "Background tint", "flat: labels start with the block's")
  T.eq(#O.Texture("bg", { fit = true }).children, 4)
  T.eq(O.Texture("bg", { fit = true }).children[4].default, "fit")
  local b = O.Border("pane", { fields = { "texture", "color", "alpha", "size" } })
  keys = {}
  for i, o in ipairs(b.children) do keys[i] = o.key end
  T.eq(keys, { "paneBorder", "paneBorderColor", "paneBorderAlpha", "paneBorderSize" })
  T.eq({ b.label, b.children[1].kind, b.children[4].default }, { "Border", "border", 16 })
  local size = b.children[4]
  local function bctx(v) return { Get = function(_, k) return k == "paneBorder" and v or nil end } end
  T.eq({ size.disabled(bctx("Blizzard Dialog")) }, { false }, "a Media border has an edge size")
  T.eq({ size.disabled(bctx("layout:Dialog")) }, { true, "pick a border from the Media tab first" })
  T.eq(O.Keys("border", ""), { texture = "border", color = "borderColor", alpha = "borderAlpha", size = "borderSize" })
end)

KeystoneSpec("Blocks: texture and font options are checked", function(T, ns)
  local S = settings(ns)
  local border = { key = "b", type = "texture", kind = "border" }
  T.eq({ S:Check(border, ":line") }, { true, ":line" })
  T.eq({ S:Check(border, "") }, { true }, "Theme default is stored as nothing")
  T.eq({ S:Check(border, "atlas:a") }, { false, "not one of the choices" })
  T.eq({ S:Check(border, { "x" }) }, { false, "expected a single value" })
  local art = { key = "a", type = "texture", kind = "art", sources = { "window" } }
  T.eq({ S:Check(art, "file:9;r=2") }, { true, "file:9;r=2" })
  local font = { key = "f", type = "media", mediatype = "font" }
  T.eq({ S:Check(font, "") }, { true }, "a media option's Theme default")
  T.eq(S:Values(font)[1], { value = "", text = "Theme default" }, "offered first while there is no default")
  local themeDefault = false
  for _, v in ipairs(S:Values({ type = "media", mediatype = "font", default = "X" })) do
    if v.value == "" then themeDefault = true end
  end
  T.eq(themeDefault, false, "an option with a default doesn't offer Theme default (the fonts installed are the list)")
end)

KeystoneSpec("Blocks: imports check texture values", function(T, ns)
  local S = ns.Share
  local ui = S.Sanitize({ appearance = { ui = { panelBorder = "layout:Dialog", statusbar = "atlas:a", panelBackground = "file:9" } } }).appearance.ui
  T.eq({ ui.panelBorder, ui.statusbar, ui.panelBackground }, { "layout:Dialog", nil, nil }, "each as its row allows")
  T.eq(S.Sanitize({ appearance = { ui = { panelBorder = "Blizzard Tooltip" } } }).appearance.ui.panelBorder, "Blizzard Tooltip", "media names as before")
  local e = S.Sanitize({ elements = { elements = { ["xp.bar"] = { advanced = { border = ":line", background = "atlas:a;r=2", statusbar = ":none" } } } } })
  local adv = e.elements.elements["xp.bar"].advanced
  T.eq({ adv.border, adv.background, adv.statusbar }, { ":line", "atlas:a;r=2", nil })
end)

KeystoneSpec("Blocks: the style popover's Advanced rows and the browser's tabs", function(T, ns)
  local E, A = ns.Elements, ns.ArtBrowser
  local legacy = E.AdvancedOptions({ "statusbar", "font", "border" })
  T.eq({ legacy[1].type, legacy[1].kind, legacy[2].type, legacy[2].mediatype, legacy[3].kind, legacy[3].sources, legacy[3].none },
    { "texture", "statusbar", "media", "font", "border", { "theme", "media" }, false }, "names only, as plugins draw them")
  local full = E.AdvancedOptions({ "background" }, true)
  T.eq({ full[1].label, full[1].sources, full[1].none }, { "Background", nil, nil }, "advancedArt: every source")
  local function tabs(kind, sources)
    local out = {}
    for i, t in ipairs(A.Tabs(kind, sources)) do out[i] = t.value end
    return out
  end
  T.eq(tabs("border"), { "theme", "media", "frames" })
  T.eq(tabs("background"), { "theme", "media", "game", "window" })
  T.eq(tabs("art", { "window" }), { "theme", "window" })
  T.eq(tabs("statusbar", { "theme", "media", "game" }), { "theme", "media" }, "never a source the kind lacks")
  T.eq(A.TabOf(nil), "theme")
  T.eq(A.TabOf(":line"), "theme")
  T.eq(A.TabOf("Solid"), "media")
  T.eq(A.TabOf("layout:Dialog"), "frames")
  T.eq(A.TabOf("atlas:QuestLog-main-background"), "game")
  T.eq(A.TabOf("atlas:Other"), "window")
  T.eq(A.Value({ atlas = "a" }, function() return 2 end), "atlas:a;r=2", "the atlas's proportions")
  T.eq(A.Value({ file = 9, coords = { 0, 0, 0, 1, 1, 0, 1, 1 }, w = 300, h = 200 }), "file:9;r=1.5", "the picked region's size")
  T.eq(A.Value({ file = 9 }), "file:9", "no size known: no ratio")
  T.eq(#A.ThemeEntries("border"), 3)
  T.eq(#A.ThemeEntries("statusbar"), 1)
  T.eq(#A.ThemeEntries("art", false), 1, "none = false: no Off")
  -- Panel art is stored as a texture value like every other texture; the theme draws it from its art spec.
  local spec = ns.Theme.PanelArtSpec
  T.eq(spec("atlas:QuestLog-main-background;r=1.6"), { atlas = "QuestLog-main-background" })
  T.eq(spec("file:9;c=0,0.5,0,1"), { file = 9, coords = { 0, 0, 0, 1, 0.5, 0, 0.5, 1 } })
  T.eq(spec(":none"), false)
  T.eq(spec("Solid"), nil, "not a picture: the theme's")
  T.eq(spec({ atlas = "QuestLog-main-background" }), nil, "the old stored form: the theme's")
end)
