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
  withUI(ns, { theme = "Parchment", panelArt = { atlas = "Mine" } }, function()
    T.eq(Th:PanelArt(available).atlas, "Mine")
  end)
  withUI(ns, { theme = "Parchment", panelArt = { atlas = "Gone" } }, function()
    T.eq(Th:PanelArt(available).atlas, "QuestDetailsBackgrounds", "unavailable choice falls back to the theme")
  end)
  withUI(ns, { theme = "Parchment", panelArt = false }, function()
    T.eq(Th:PanelArt(available), nil, "false means no art")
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
  local page = "Interface\\Spellbook\\Spellbook-Page-1"
  local parts, warnings = S.Sanitize({ appearance = { ui = { panelArt = { file = page, coords = { 0, 0, 0, 1, 1, 0, 1, 1 } } } } })
  T.eq(parts.appearance.ui.panelArt, { file = page, coords = { 0, 0, 0, 1, 1, 0, 1, 1 } })
  T.eq(#warnings, 0)
  T.eq(S.Sanitize({ appearance = { ui = { panelArt = false } } }).appearance.ui.panelArt, false)
  T.eq(S.Sanitize({ appearance = { ui = { panelArt = { atlas = "x y|z" } } } }).appearance.ui.panelArt, nil, "bad atlas dropped")
  T.eq(S.Sanitize({ appearance = { ui = { panelArt = { file = "C:\\evil.tga" } } } }).appearance.ui.panelArt, nil, "only Interface paths")
  T.eq(S.Sanitize({ appearance = { ui = { panelArt = { file = 1.5 } } } }).appearance.ui.panelArt, nil)
  T.eq(S.Sanitize({ appearance = { ui = { panelArt = { atlas = "a", coords = { 1 } } } } }).appearance.ui.panelArt, { atlas = "a" }, "coords only for files")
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
