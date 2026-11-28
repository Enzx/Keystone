-- Themes: frame styles, inheritance, user overrides, and media names that must exist.
-- Runs offline and in-game; swaps in a scratch profile so it never touches the real one.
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

KeystoneSpec("Themes: Modern Dark draws 1 px flat frames", function(T, ns)
  ensureMedia(ns)
  withUI(ns, { theme = "Modern Dark" }, function()
    local s = ns.Theme:FrameStyle("panel")
    T.eq({ s.pixel, s.tintBg, s.tintBorder, s.bgFile }, { true, true, true, ns.Media.WHITE })
    T.eq(ns.Theme:FrameInset("panel"), 1)
    T.ok(ns.Theme:Chrome("header") and ns.Theme:Chrome("gem"), "filled title bar with gem")
  end)
end)

KeystoneSpec("Themes: Blizzard uses the dialog art untinted", function(T, ns)
  ensureMedia(ns)
  withUI(ns, { theme = "Blizzard" }, function()
    local s = ns.Theme:FrameStyle("panel")
    T.eq(s.edgeFile, "Interface\\DialogFrame\\UI-DialogBox-Border")
    T.eq(s.bgFile, "Interface\\DialogFrame\\UI-DialogBox-Background")
    T.eq({ s.pixel, s.edgeSize, s.inset, s.tile, s.tintBg, s.tintBorder }, { false, 32, 11, true, false, false })
    T.eq(ns.Theme:FrameInset("panel"), 11)
    T.eq(ns.Theme:FrameStyle("small").pixel, true, "small controls inherit Modern Dark's 1 px frame")
    T.eq(ns.Theme:FrameStyle("flat").pixel, true, "flat is always 1 px")
    T.eq(ns.Theme:Chrome("header"), false)
    T.eq(ns.Theme:Hex("title"), "FFD100")
    T.eq(ns.Theme:Texture("statusbar"), "Interface\\TargetingFrame\\UI-StatusBar")
  end)
end)

KeystoneSpec("Themes: variants inherit what they don't define", function(T, ns)
  ensureMedia(ns)
  withUI(ns, { theme = "Blizzard Dark" }, function()
    T.eq(ns.Theme:FrameStyle("panel").bgFile, "Interface\\DialogFrame\\UI-DialogBox-Background-Dark")
    T.eq(ns.Theme:FrameStyle("toast").edgeFile, "Interface\\Tooltips\\UI-Tooltip-Border", "toast from Blizzard")
    T.eq(ns.Theme:Hex("title"), "FFD100")
  end)
  withUI(ns, { theme = "Tooltip" }, function()
    local s = ns.Theme:FrameStyle("panel")
    T.eq({ s.bgFile, s.tintBg, s.tintBorder }, { "Interface\\Tooltips\\UI-Tooltip-Background", true, false })
  end)
end)

KeystoneSpec("Themes: panel overrides replace the theme's art", function(T, ns)
  ensureMedia(ns)
  withUI(ns, { theme = "Modern Dark", panelBorder = "Blizzard Tooltip", panelBackground = "Blizzard Dialog Background" }, function()
    local s = ns.Theme:FrameStyle("panel")
    T.eq(s.edgeFile, "Interface\\Tooltips\\UI-Tooltip-Border")
    T.eq({ s.pixel, s.tintBorder, s.tintBg, s.tile }, { false, false, false, true }, "chosen art shows its own colors")
    T.ok(s.edgeSize >= 12, "room for a real border")
    T.eq(ns.Theme:FrameStyle("control").pixel, true, "controls keep the theme's style")
  end)
  withUI(ns, { theme = "Blizzard", panelBorder = "Not Installed", statusbar = "Not Installed" }, function()
    T.eq(ns.Theme:FrameStyle("panel").edgeFile, ns.Media.WHITE, "unknown names fall back safely")
    T.eq(ns.Theme:Texture("statusbar"), "Interface\\TargetingFrame\\UI-StatusBar", "unknown bar keeps the theme's")
  end)
end)

KeystoneSpec("Themes: every texture a theme names is registered", function(T, ns)
  ensureMedia(ns)
  local kinds = { background = "bg", border = "border" }
  for name, def in pairs(ns.Theme.themes) do
    for kind, style in pairs(def.frame or {}) do
      for mediatype, field in pairs(kinds) do
        local media = style[field]
        if media and not (mediatype == "border" and media == "Solid") then
          T.ok(ns.Media:Fetch(mediatype, media), name .. " frame." .. kind .. " " .. mediatype .. " '" .. media .. "' is not registered")
        end
      end
    end
    if def.texture and def.texture.statusbar then
      T.ok(ns.Media:Fetch("statusbar", def.texture.statusbar), name .. " statusbar '" .. def.texture.statusbar .. "'")
    end
  end
end)

KeystoneSpec("Themes: retail-only art is hidden on classic", function(T, ns)
  local ok = ns.Media.AvailableOn
  T.eq(ok("Interface\\Garrison\\GarrisonUIBackground", "classic"), false)
  T.eq(ok("Interface/AchievementFrame/UI-Achievement-WoodBorder", "classic"), false)
  T.eq(ok("Interface\\Garrison\\GarrisonUIBackground", "retail"), true)
  T.eq(ok("Interface\\DialogFrame\\UI-DialogBox-Border", "classic"), true)
end)

KeystoneSpec("Themes: panel art picks the user's choice, then the theme's first available", function(T, ns)
  local Th = ns.Theme
  local have = { ["a:questbg-parchment"] = false, ["a:QuestDetailsBackgrounds"] = true, ["a:Mine"] = true }
  local function available(spec) return have[ns.Media.ArtKey(spec)] == true end
  withUI(ns, { theme = "Parchment" }, function()
    T.eq(Th:PanelArt(available), { atlas = "QuestDetailsBackgrounds" }, "first candidate missing: next one")
    T.eq(Th:Tone(), "light")
  end)
  withUI(ns, { theme = "Parchment", panelArt = "atlas:Mine;r=1.5" }, function()
    T.eq(Th:PanelArt(available).atlas, "Mine")
  end)
  withUI(ns, { theme = "Parchment", panelArt = "atlas:Gone" }, function()
    T.eq(Th:PanelArt(available).atlas, "QuestDetailsBackgrounds", "unavailable choice falls back to the theme")
  end)
  withUI(ns, { theme = "Parchment", panelArt = ":none" }, function()
    T.eq(Th:PanelArt(available), nil, "Off means no art")
  end)
  withUI(ns, { theme = "Parchment", panelArt = { atlas = "Mine" } }, function()
    T.eq(Th:PanelArt(available).atlas, "QuestDetailsBackgrounds", "the old stored form resets to the theme's")
  end)
  withUI(ns, { theme = "Modern Dark" }, function()
    T.eq(Th:PanelArt(available), nil, "flat themes have none")
    T.eq(Th:Tone(), "dark")
  end)
  withUI(ns, { theme = "Quest Log" }, function()
    T.eq(Th:Tone(), "dark", "inherits Blizzard's tone")
  end)
end)

KeystoneSpec("Themes: art keys and saved art", function(T, ns)
  local key = ns.Media.ArtKey
  T.eq(key({ atlas = "x" }), "a:x")
  T.eq(key({ file = 123, coords = { 0, 0, 0, 1, 1, 0, 1, 1 } }), "f:123:0.000,0.000,0.000,1.000,1.000,0.000,1.000,1.000")
  local A = ns.ArtBrowser
  T.eq(A.Clean({ atlas = "x", source = "SpellBookFrame", w = 300, h = 400, tone = "light" }), { atlas = "x" })
  T.eq(A.Clean({ file = 5, coords = { 0.123456, 0, 0, 1, 1, 0, 1, 1 }, name = "n" }), { file = 5, coords = { 0.1235, 0, 0, 1, 1, 0, 1, 1 }, name = "n" })
  T.ok(A.SameArt({ atlas = "x", name = "a" }, { atlas = "x" }))
  T.ok(not A.SameArt({ atlas = "x" }, false))
  T.eq(A.LabelFor({ file = "Interface\\Spellbook\\Spellbook-Page-1" }), "Spellbook-Page-1")
end)

KeystoneSpec("Share: panel art is checked like any other value", function(T, ns)
  local S = ns.Share
  local function art(v) return S.Sanitize({ appearance = { ui = { panelArt = v } } }) end
  local page = "file:Interface\\Spellbook\\Spellbook-Page-1"
  local parts, warnings = art(page)
  T.eq(parts.appearance.ui.panelArt, page, "a picture is a texture value")
  T.eq(#warnings, 0)
  T.eq(art("atlas:QuestDetailsBackgrounds;r=1.5").appearance.ui.panelArt, "atlas:QuestDetailsBackgrounds;r=1.5")
  T.eq(art(":none").appearance.ui.panelArt, ":none", "Off")
  T.eq(art("atlas:x y|z").appearance.ui.panelArt, nil, "bad atlas dropped")
  T.eq(art("file:C:\\evil.tga").appearance.ui.panelArt, nil, "only Interface paths")
  T.eq(art(":line").appearance.ui.panelArt, nil, "not one of the art kind's choices")
  T.eq(art("").appearance.ui.panelArt, nil, "empty: the theme's")
end)

KeystoneSpec("Themes: Professions falls back to the art this client has", function(T, ns)
  local have = { ["a:Professions-background-summarylist"] = true }
  withUI(ns, { theme = "Professions" }, function()
    T.eq(ns.Theme:PanelArt(function(s) return have[ns.Media.ArtKey(s)] == true end), { atlas = "Professions-background-summarylist" })
    T.eq(ns.Theme:Tone(), "dark")
  end)
end)

KeystoneSpec("Themes: Blizzard window frame by theme or by choice", function(T, ns)
  local Th = ns.Theme
  local function has() return true end
  local function hasNot() return false end
  withUI(ns, { theme = "Quest Log" }, function()
    T.eq(Th:WindowLayout("panel", has), "ButtonFrameTemplateNoPortrait", "theme default")
    T.eq(Th:WindowLayout("toast", has), nil, "only panels")
    T.eq(Th:WindowLayout("panel", hasNot), nil, "client without the layout: theme's own frame")
  end)
  withUI(ns, { theme = "Quest Log", window = "plain" }, function()
    T.eq(Th:WindowLayout("panel", has), nil)
  end)
  withUI(ns, { theme = "Modern Dark" }, function()
    T.eq(Th:WindowLayout("panel", has), nil, "Modern Dark keeps its own frame")
  end)
  withUI(ns, { theme = "Modern Dark", window = "blizzard" }, function()
    T.eq(Th:WindowLayout("panel", has), "ButtonFrameTemplateNoPortrait", "any theme can wear it")
  end)
  local g = Th.WINDOWS.ButtonFrameTemplateNoPortrait
  T.eq({ g.l, g.t, g.r, g.b }, { 6, 21, 2, 3 }, "geometry of the layout (as OpenMap measured it on this client)")
  T.eq(ns.Share.Sanitize({ appearance = { ui = { window = "fancy" } } }).appearance.ui.window, nil)
end)

KeystoneSpec("Themes: Blizzard controls by theme or choice, fixed for the session", function(T, ns)
  local Th = ns.Theme
  withUI(ns, { theme = "Blizzard" }, function() T.eq(Th:ControlsWanted(), "blizzard") end)
  withUI(ns, { theme = "Professions" }, function() T.eq(Th:ControlsWanted(), "blizzard", "inherited through Quest Log") end)
  withUI(ns, { theme = "Parchment" }, function() T.eq(Th:ControlsWanted(), "keystone", "Blizzard's controls are drawn for dark windows") end)
  withUI(ns, { theme = "Modern Dark" }, function() T.eq(Th:ControlsWanted(), "keystone") end)
  withUI(ns, { theme = "Modern Dark", controls = "blizzard" }, function() T.eq(Th:ControlsWanted(), "blizzard") end)
  withUI(ns, { theme = "Blizzard", controls = "keystone" }, function() T.eq(Th:ControlsWanted(), "keystone") end)
  local saved = Th.controlsLatched
  Th.controlsLatched = nil
  withUI(ns, { theme = "Blizzard" }, function()
    T.eq(Th:Controls(), "blizzard")
    Th:UI().controls = "keystone"
    T.eq(Th:Controls(), "blizzard", "unchanged until /reload")
  end)
  Th.controlsLatched = saved
  T.eq(ns.Share.Sanitize({ appearance = { ui = { controls = "fancy" } } }).appearance.ui.controls, nil)
end)

KeystoneSpec("Themes: gallery order and previews describe themes as they ship", function(T, ns)
  ensureMedia(ns)
  local Th = ns.Theme
  local g = Th:Gallery()
  T.eq({ g[1], g[4], g[#Th.ORDER] }, { "Modern Dark", "Blizzard", "Parchment" })
  T.eq(#g, #ns.Util.SortedKeys(Th.themes), "every registered theme appears once")
  for _, name in ipairs(g) do T.ok(Th.BLURBS[name], name .. " has a description") end

  local none = function() return false end
  withUI(ns, { theme = "Modern Dark", panelBorder = "Blizzard Tooltip", accent = "FF0000", accentMode = "custom" }, function()
    local d = Th:Describe("Blizzard", none, function() return true end)
    T.eq(d.frame.edgeFile, "Interface\\DialogFrame\\UI-DialogBox-Border", "the theme's frame, not the user's override")
    T.eq(d.hex("accent"), "FFD100", "the theme's accent, not the user's")
    T.eq(d.hex("title"), "FFD100")
    T.eq({ d.window, d.art, d.chrome.header }, { nil, nil, false })
    local q = Th:Describe("Quest Log", function(s) return s.atlas == "QuestLog-main-background" end, function() return true end)
    T.eq(q.window, "ButtonFrameTemplateNoPortrait")
    T.eq(q.art, { atlas = "QuestLog-main-background" })
    T.eq(Th:Describe("Quest Log", none, function() return false end).window, nil, "no layout on the client: no window")
    local m = Th:Describe("Modern Dark", none, none)
    T.eq({ m.frame.pixel, m.chrome.header, m.chrome.gem }, { true, true, true })
  end)
end)

KeystoneSpec("Themes: nine-slice layouts first, backdrop art only where it fits", function(T, ns)
  ensureMedia(ns)
  local Th = ns.Theme
  local yes, no = function() return true end, function() return false end
  withUI(ns, { theme = "Blizzard" }, function()
    T.eq(Th:FrameStyle("panel", nil, nil, yes).layout, "Dialog")
    T.eq(Th:FrameStyle("panel", nil, nil, no).layout, nil, "client without the layout: backdrop fallback")
    T.eq(Th:FrameStyle("toast", nil, nil, yes).layout, "TooltipDefaultLayout")
    T.eq(Th:FrameStyle("bar").pixel, true, "bars are too small for border art")
    T.eq(Th:FrameStyle("control").pixel, true)
    T.eq({ Th:PanelLayout("panel", true, yes) }, { "Dialog", Th.WINDOWS.Dialog })
    T.eq(Th:PanelLayout("control", true, yes), nil)
  end)
  withUI(ns, { theme = "Blizzard", panelBorder = "Blizzard Tooltip" }, function()
    T.eq(Th:FrameStyle("panel", nil, nil, yes).layout, nil, "a chosen border replaces the layout")
  end)
  withUI(ns, { theme = "Quest Log" }, function()
    T.eq(Th:PanelLayout("panel", true, yes), "ButtonFrameTemplateNoPortrait", "titled: the Blizzard window")
    T.eq(Th:PanelLayout("panel", false, yes), "Dialog", "untitled: the theme's layout")
    T.ok(Th.WINDOWS.ButtonFrameTemplateNoPortrait.titleBar and not Th.WINDOWS.Dialog.titleBar)
  end)
  withUI(ns, { theme = "Modern Dark" }, function()
    T.eq(Th:PanelLayout("panel", true, yes), nil, "flat themes draw their own 1 px frame")
  end)
end)

KeystoneSpec("Themes: border art falls back to 1 px on frames smaller than its corners", function(T, ns)
  local fit = ns.Widgets and ns.Widgets.FitStyle
  if not fit then return end -- Widgets only loads in-game
  local tooltip = { edgeSize = 16, inset = 4, edgeFile = "x", bgFile = "y", tintBorder = false }
  T.eq(fit(tooltip, 400, 26).pixel, true, "a 26 px tall bar can't hold two 16 px corners")
  T.eq(fit(tooltip, 400, 26).tintBorder, true, "the 1 px border takes the theme's border color")
  T.ok(fit(tooltip, 400, 40) == tooltip, "big enough: unchanged")
  T.ok(fit(tooltip, 0, 0) == tooltip, "not laid out yet: decided on the next size change")
end)

KeystoneSpec("Themes: nine-slice frames only where their corners fit", function(T, ns)
  local fits, WIN = ns.Theme.LayoutFits, ns.Theme.WINDOWS
  T.ok(not fits(WIN.Dialog, 720, 36), "the mover's hint bar is too short for the dialog border")
  T.ok(not fits(WIN.Dialog, 200, 56), "a two-row menu too")
  T.ok(fits(WIN.Dialog, 200, 80), "a three-row menu holds it")
  T.ok(fits(WIN.TooltipDefaultLayout, 300, 40), "the tooltip border has small corners")
  T.ok(not fits(WIN.ButtonFrameTemplateNoPortrait, 300, 100), "the window's corners are large")
  T.ok(fits(WIN.ButtonFrameTemplateNoPortrait, 860, 560))
  T.ok(fits(WIN.Dialog, 0, 0), "not sized yet: decided when it is")
  T.ok(not fits(nil, 500, 500), "no layout")
end)

KeystoneSpec("Themes: bars wear Blizzard's bar art on the classic themes", function(T, ns)
  ensureMedia(ns)
  for _, name in ipairs({ "Blizzard", "Blizzard Dark", "Tooltip", "Quest Log", "Professions", "Parchment" }) do
    withUI(ns, { theme = name }, function() T.eq(ns.Theme:FrameStyle("bar").look, "blizzard", name) end)
  end
  for _, name in ipairs({ "Modern Dark", "Graphite", "High Contrast" }) do
    withUI(ns, { theme = name }, function() T.eq(ns.Theme:FrameStyle("bar").look, nil, name) end)
  end
  T.eq(ns.Widgets.BAR_ART.frame, "UI-HUD-ExperienceBar-Frame")
end)

KeystoneSpec("Themes: text style for text over the game", function(T, ns)
  local Theme = ns.Theme
  -- A font string stand-in that records what was set.
  local function fs()
    local f = { shadow = "untouched" }
    function f:SetFont(path, size, flags) self.flags = flags return true end
    function f:SetShadowOffset(x, y) self.shadow = x .. "," .. y end
    function f:SetShadowColor() end
    return f
  end
  withUI(ns, {}, function()
    T.eq(Theme:TextStyle(nil), nil, "no style chosen: the theme's own")
    local f = fs()
    Theme:SetFont(f, "p", 12, "OUTLINE")
    T.eq(f.flags, "OUTLINE", "the role's flags")
    T.eq(f.shadow, "untouched", "and its shadow as it was")
    Theme:SetFont(f, "p", 12, "OUTLINE", "shadow")
    T.eq(f.flags, "", "an element's own style wins")
    T.eq(f.shadow, "1,-1")
  end)
  withUI(ns, { textStyle = "thick" }, function()
    local f = fs()
    Theme:SetFont(f, "p", 12, "OUTLINE")
    T.eq(f.flags, "THICKOUTLINE", "the Appearance setting for every element")
    T.eq(f.shadow, "0,0")
    Theme:SetFont(f, "p", 12, "OUTLINE", "outlineShadow")
    T.eq(f.flags, "OUTLINE", "overridden by the element")
    T.eq(f.shadow, "1,-1")
    Theme:SetFont(f, "p", 12, "OUTLINE", "keystone")
    T.eq(f.flags, "THICKOUTLINE", "an unknown style: the Appearance setting")
  end)
end)

KeystoneSpec("Themes: a failing restyle is logged once and the others still run", function(T, ns)
  local Theme, real = ns.Theme, ns.Telemetry
  local logged = {}
  ns.Telemetry = { Log = function(_, level, source, msg) logged[#logged + 1] = { level, source } end }
  local widget = {}
  local boom = function() error("boom") end
  local first = Theme:TryRestyle(widget, boom, widget)
  local again = Theme:TryRestyle(widget, boom, widget)
  local got
  local fine = Theme:TryRestyle({}, function(o) got = o end, 5)
  ns.Telemetry = real
  T.eq({ first, again, fine, got }, { false, false, true, 5 })
  T.eq(logged, { { "WARN", "core" } }, "one warning for the widget, not one per restyle")
end)
