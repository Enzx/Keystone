-- Keystone: themes as plain data (design tokens) + live re-theming.
local _, ns = ...
local Util, Compat = ns.Util, ns.Compat
local Theme = {
  themes = {},
  bindings = {},                                   -- { ctx, frame, fn } from ctx:Themed
  styled = setmetatable({}, { __mode = "k" }),     -- widget -> restyle fn (weak)
}
ns.Theme = Theme

-- Modern Dark: the default theme ------------------------------------------------------------
Theme.themes["Modern Dark"] = {
  color = {
    surface0 = "0B0C10", surface1 = "111318", surface2 = "171A21", surface3 = "1F232C", surface4 = "282D38",
    borderSubtle = "2A2F3A", borderStrong = "3A4150",
    text = "E7E9EE", text2 = "A3A9B5", textMuted = "6E7583", textInverse = "0B0C10",
    accent = "5B8CFF", success = "3DDC97", warning = "FFB547", danger = "FF5C6A", info = "5CC8FF",
    shadow = "000000", title = "E7E9EE",
  },
  -- Frame styles by kind (panel, toast, control, small, bar). bg/border are LibSharedMedia names.
  -- pixel: 1 physical pixel edge. tintBg/tintBorder = false shows a texture's own colors (art) instead of
  -- multiplying it with the color tokens.
  frame = {
    panel = { bg = "Solid", border = "Solid", pixel = true },
    control = { bg = "Solid", border = "Solid", pixel = true },
    small = { bg = "Solid", border = "Solid", pixel = true },
  },
  -- Panel chrome: filled title bar with divider, accent gem, soft shadow.
  chrome = { header = true, gem = true, shadow = true },
  font = {
    title = { face = "Keystone Sans SemiBold", size = 14 },
    body = { face = "Keystone Sans", size = 12 },
    small = { face = "Keystone Sans", size = 10 },
    number = { face = "Keystone Mono", size = 12 },
    overlay = { face = "Keystone Sans SemiBold", size = 12, flags = "OUTLINE" },
  },
  texture = { statusbar = "Keystone Flat", background = "Keystone Solid" },
  metric = {
    comfortable = { radius = 4, border = 1, pad = 10, gap = 6, row = 24, titlebar = 26, icon = 16 },
    compact = { radius = 3, border = 1, pad = 6, gap = 4, row = 20, titlebar = 20, icon = 14 },
  },
  motion = { instant = 0.08, quick = 0.15, normal = 0.25, slow = 0.4 },
}

Theme.themes["High Contrast"] = {
  inherits = "Modern Dark",
  color = {
    surface1 = "000000", surface2 = "0E0F12", surface3 = "1A1D24", surface4 = "2A2F3A",
    borderSubtle = "6E7583", borderStrong = "A3A9B5", text = "FFFFFF", text2 = "E7E9EE", textMuted = "C3C8D2",
  },
}

Theme.themes["Graphite"] = {
  inherits = "Modern Dark",
  color = {
    surface0 = "0D0D0D", surface1 = "141414", surface2 = "1B1B1B", surface3 = "232323", surface4 = "2E2E2E",
    borderSubtle = "2C2C2C", borderStrong = "3D3D3D", accent = "E0A458",
  },
}

-- Blizzard looks, built only from textures the classic client ships (and other addons use on it).
local FRIZ = "Friz Quadrata TT"
Theme.themes["Blizzard"] = {
  inherits = "Modern Dark",
  controls = "blizzard", -- the options window's checkboxes, dropdowns, sliders and red buttons
  color = {
    surface0 = "000000", surface1 = "000000", surface2 = "1A1712", surface3 = "241F18", surface4 = "352D22",
    borderSubtle = "5C4D33", borderStrong = "8C7853",
    text = "FFFFFF", text2 = "E8DCC0", textMuted = "A09378", textInverse = "1A1205", title = "FFD100",
    accent = "FFD100", success = "1EFF00", warning = "FF8000", danger = "FF2020", info = "71D5FF",
  },
  font = {
    title = { face = FRIZ, size = 14 },
    body = { face = FRIZ, size = 12 },
    small = { face = FRIZ, size = 10 },
    number = { face = "Arial Narrow", size = 13 },
    overlay = { face = FRIZ, size = 12, flags = "OUTLINE" },
  },
  texture = { statusbar = "Blizzard" },
  frame = {
    panel = { bg = "Blizzard Dialog Background", border = "Blizzard Dialog", edge = 32, inset = 11, tile = true, tileSize = 32, tintBg = false, tintBorder = false },
    toast = { bg = "Blizzard Tooltip", border = "Blizzard Tooltip", edge = 16, inset = 4, tintBorder = false },
    control = { bg = "Solid", border = "Blizzard Tooltip", edge = 10, inset = 2 },
    bar = { bg = "Solid", border = "Blizzard Tooltip", edge = 8, inset = 2 },
  },
  chrome = { header = false, gem = false, shadow = false },
}

Theme.themes["Blizzard Dark"] = {
  inherits = "Blizzard",
  color = {
    surface2 = "16161A", surface3 = "202026", surface4 = "2C2C34",
    borderSubtle = "4A4A52", borderStrong = "7A7A84", text2 = "D0D0D6", textMuted = "8A8A94",
  },
  frame = {
    panel = { bg = "Blizzard Dialog Background Dark", border = "Blizzard Tooltip", edge = 16, inset = 4, tile = true, tileSize = 32, tintBg = false, tintBorder = false },
  },
}

-- GameTooltip: navy background (tinted), silver border.
Theme.themes["Tooltip"] = {
  inherits = "Blizzard",
  color = {
    surface0 = "05050D", surface1 = "171730", surface2 = "1C1C3A", surface3 = "242448", surface4 = "30305A",
    borderSubtle = "4A4A70", borderStrong = "8080A8", text2 = "D2D2E6", textMuted = "8C8CA8", title = "FFFFFF",
  },
  frame = {
    panel = { bg = "Blizzard Tooltip", border = "Blizzard Tooltip", edge = 16, inset = 5, tintBorder = false },
  },
}

-- Quest log: the dark paper of the modern quest log (an atlas this client has; OpenMap uses it too).
Theme.themes["Quest Log"] = {
  inherits = "Blizzard",
  color = {
    surface1 = "1C150E", surface2 = "241B12", surface3 = "2E2318", surface4 = "3B2E20",
    borderSubtle = "5A4630", borderStrong = "8A6E48", text2 = "E3D3B0", textMuted = "A8916C",
  },
  frame = {
    panel = { bg = "Solid", border = "Blizzard Dialog", edge = 32, inset = 11, tintBorder = false,
      art = { { atlas = "QuestLog-main-background" }, { file = "Interface\\FrameGeneral\\UI-Background-Rock" } },
      window = "ButtonFrameTemplateNoPortrait" },
  },
}

-- Professions: the modern profession window's backgrounds (picked in-game with /ks art on this client).
-- The first candidate the client has wins; the summary list is known to exist here.
Theme.themes["Professions"] = {
  inherits = "Quest Log",
  frame = {
    panel = { bg = "Solid", border = "Blizzard Dialog", edge = 32, inset = 11, tintBorder = false,
      art = { { atlas = "Professions-Background-Overview" }, { atlas = "Profession-Background-Overview" },
              { atlas = "Professions-background-summarylist" }, { atlas = "QuestLog-main-background" } },
      window = "ButtonFrameTemplateNoPortrait" },
  },
}

-- Parchment: light pages with ink text (spellbook / quest pages). Controls are leather-brown with light text.
-- Everything is light here (inputs and buttons too), so ink text reads on every surface.
Theme.themes["Parchment"] = {
  inherits = "Blizzard",
  tone = "light",
  controls = "keystone", -- Blizzard's controls are drawn for dark windows
  color = {
    surface0 = "BFA672", surface1 = "E8D9B5", surface2 = "DCC89E", surface3 = "F4E8CC", surface4 = "E6D2A6",
    borderSubtle = "9C7E4C", borderStrong = "6B4F2A",
    text = "2A1A0B", text2 = "4A3218", textMuted = "765C3A", title = "3D1F00",
    textInverse = "F5E6C4", accent = "8B1A1A", success = "1E7B1E", warning = "A65200", danger = "A01010", info = "1F4E8C",
  },
  font = {
    title = { face = "Morpheus", size = 17 },
  },
  frame = {
    panel = { bg = "Solid", border = "Blizzard Dialog", edge = 32, inset = 11, tintBorder = false,
      art = { { atlas = "questbg-parchment" }, { atlas = "QuestDetailsBackgrounds" },
              { file = "Interface\\QuestFrame\\QuestBG" }, { file = "Interface\\Spellbook\\Spellbook-Page-1" } },
      window = "ButtonFrameTemplateNoPortrait" },
    toast = { bg = "Solid", border = "Blizzard Tooltip", edge = 16, inset = 4, tintBorder = false },
  },
}

local COLORBLIND = { success = "5CA8FF", warning = "FFD166", danger = "FF9F1C" }

function Theme:Register(name, def)
  self.themes[name] = def
  return def
end

function Theme:List() return Util.SortedKeys(self.themes) end

local function lookup(themeName, section, key, depth)
  local t = Theme.themes[themeName]
  if not t or (depth or 0) > 8 then return nil end
  local s = t[section]
  if s and s[key] ~= nil then return s[key] end
  if t.inherits then return lookup(t.inherits, section, key, (depth or 0) + 1) end
  return nil
end

function Theme:UI() return ns.Storage.profile and ns.Storage.profile.ui or ns.Storage.PROFILE_DEFAULTS.ui end
function Theme:Name()
  local name = self:UI().theme
  return self.themes[name] and name or "Modern Dark"
end
function Theme:Intensity() return self:UI().intensity or "normal" end
function Theme:ReducedMotion()
  local ui = self:UI()
  return ui.reducedMotion or ui.intensity == "off"
end

-- Hex for a color token (accent/colorblind resolved).
function Theme:Hex(token)
  local ui = self:UI()
  if token == "accent" then
    if ui.accentMode == "class" then return Util.RGBToHex(Compat.ClassColor()) end
    if ui.accentMode == "custom" and Util.IsHex(ui.accent) then return (ui.accent:gsub("#", "")) end
  end
  if ui.colorblind and COLORBLIND[token] then return COLORBLIND[token] end
  return lookup(self:Name(), "color", token) or "FF00FF"
end

-- r, g, b, a for a color token. alpha: number, or "panel" for the user's panel opacity.
function Theme:C(token, alpha)
  if token == "accentMuted" then
    local r, g, b = Util.HexToRGB(self:Hex("accent"))
    return r, g, b, 0.18
  elseif token == "accentHover" then
    local r, g, b = Util.HexToRGB(self:Hex("accent"))
    return r + (1 - r) * 0.15, g + (1 - g) * 0.15, b + (1 - b) * 0.15, 1
  elseif token == "transparent" then
    return 0, 0, 0, 0
  end
  local r, g, b, a = Util.HexToRGB(self:Hex(token))
  if alpha == "panel" then a = self:UI().alpha or 0.94 elseif alpha then a = alpha end
  return r, g, b, a
end

-- The user's font override (Appearance > Font) replaces every role's face except numbers.
local function faceFor(self, role, f)
  local override = self:UI().font
  if override and override ~= "" and role ~= "number" and ns.Media:Fetch("font", override) then return override end
  return f.face
end

function Theme:Font(role)
  local f = lookup(self:Name(), "font", role) or lookup("Modern Dark", "font", "body")
  local scale = self:UI().fontScale or 1
  local size = math.max(9, math.floor(f.size * scale + 0.5))
  return ns.Media:FontPath(faceFor(self, role, f), role == "number"), size, f.flags or ""
end

-- LibSharedMedia name and size of a role's font, for skinning addons that pick fonts by name.
-- Returns nil when that font isn't registered (font pack missing), so skins leave the target's font alone.
function Theme:FontFace(role)
  local f = lookup(self:Name(), "font", role) or lookup("Modern Dark", "font", "body")
  local face = faceFor(self, role, f)
  if not ns.Media:Fetch("font", face) then return nil end
  local scale = self:UI().fontScale or 1
  return face, math.max(9, math.floor(f.size * scale + 0.5))
end

-- Frame styles ------------------------------------------------------------------------------------------------
local FRAME_FALLBACK = { toast = "control", bar = "small", panel = "control", small = "control" }
local PIXEL = { bg = "Solid", border = "Solid", pixel = true }

-- Resolved style for a frame kind: { bgFile, edgeFile, edgeSize, inset, tile, tileSize, tintBg, tintBorder, pixel }.
-- Panels and toasts take the user's background/border overrides (LibSharedMedia names).
function Theme:FrameStyle(kind)
  local s
  if kind ~= "flat" then
    local k, seen = kind or "control", 0
    while k and not s and seen < 4 do
      s = lookup(self:Name(), "frame", k)
      k, seen = FRAME_FALLBACK[k], seen + 1
    end
  end
  s = s or PIXEL
  local ui = self:UI()
  local bg, border = s.bg, s.border
  local overridden = false
  if kind == "panel" or kind == "toast" then
    if ui.panelBackground and ui.panelBackground ~= "" then bg, overridden = ui.panelBackground, true end
    if ui.panelBorder and ui.panelBorder ~= "" then border, overridden = ui.panelBorder, true end
  end
  local Media = ns.Media
  local bgFile = Media:Fetch("background", bg) or Media:Fetch("statusbar", bg) or Media.WHITE
  local edgeFile = Media:Fetch("border", border) or Media.WHITE
  local pixel = s.pixel == true and not overridden
  local edge = s.edge or 1
  if overridden and border ~= s.border then
    -- A chosen border texture needs room: thin styles get a standard 16 px edge, "Solid" stays 1 px.
    if edgeFile == Media.WHITE then edge, pixel = 1, true else edge = math.max(edge, 12) end
  end
  return {
    bgFile = bgFile, edgeFile = edgeFile, pixel = pixel, edgeSize = edge,
    inset = pixel and 1 or (s.inset or math.floor(edge / 3)),
    tile = s.tile or (overridden and bgFile ~= Media.WHITE) or false, tileSize = s.tileSize or 32,
    tintBg = s.tintBg ~= false and not (overridden and bg ~= s.bg and bgFile ~= Media.WHITE),
    tintBorder = s.tintBorder ~= false and not (overridden and border ~= s.border and edgeFile ~= Media.WHITE),
  }
end

-- Space a panel's frame art takes on each side (content starts inside it).
function Theme:FrameInset(kind)
  local s = self:FrameStyle(kind or "panel")
  return s.pixel and 1 or s.inset
end

function Theme:Chrome(key)
  local v = lookup(self:Name(), "chrome", key)
  return v == nil or v
end

-- Window chrome --------------------------------------------------------------------------------------------------
-- Titled panels can wear Blizzard's own window: the nine-slice layout ButtonFrameTemplateNoPortrait (metal frame
-- with a title bar; bronze on WoW: Forever) and UIPanelCloseButton, as OpenMap does on this client. Geometry is
-- that layout's: a 21 px title bar, content 6 px in from the left, 2 from the right, 3 from the bottom.
Theme.WINDOWS = {
  ButtonFrameTemplateNoPortrait = { l = 6, t = 21, r = 2, b = 3, closeX = 1, closeY = 0 },
}

-- Layout name for a panel kind, or nil. ui.window: nil = the theme's choice, "blizzard", "plain".
-- has(layout) checks the client (defaults to NineSliceUtil.GetLayout).
function Theme:WindowLayout(kind, has)
  if kind ~= "panel" then return nil end
  local choice, layout = self:UI().window, nil
  if choice == "plain" then return nil end
  if choice == "blizzard" then
    layout = "ButtonFrameTemplateNoPortrait"
  else
    local style = lookup(self:Name(), "frame", "panel")
    layout = style and style.window
  end
  if not layout or not Theme.WINDOWS[layout] then return nil end
  has = has or function(name)
    local util = NineSliceUtil
    return util ~= nil and util.GetLayout ~= nil and util.GetLayout(name) ~= nil
  end
  if not has(layout) then return nil end
  return layout
end

-- "light" for themes with light surfaces and dark text (Parchment); "dark" otherwise.
function Theme:Tone()
  local name, depth = self:Name(), 0
  while name and depth < 8 do
    local t = self.themes[name]
    if not t then break end
    if t.tone then return t.tone end
    name, depth = t.inherits, depth + 1
  end
  return "dark"
end

-- Controls: "blizzard" builds checkboxes, dropdowns, sliders, buttons and inputs from the game's own
-- templates (the options window's look); "keystone" draws Keystone's. ui.controls overrides the theme.
function Theme:ControlsWanted()
  local choice = self:UI().controls
  if choice == "blizzard" or choice == "keystone" then return choice end
  local name, depth = self:Name(), 0
  while name and depth < 8 do
    local t = self.themes[name]
    if not t then break end
    if t.controls then return t.controls end
    name, depth = t.inherits, depth + 1
  end
  return "keystone"
end

-- Widgets are built once, so the choice made when the first one is built holds until /reload.
function Theme:Controls()
  if not self.controlsLatched then self.controlsLatched = self:ControlsWanted() end
  return self.controlsLatched
end

-- Picture for panel backgrounds: the user's choice (Appearance > Panel art) if the client has it, else the
-- theme's first available candidate, else nil (plain backdrop). available(spec) defaults to Media:ArtAvailable.
function Theme:PanelArt(available)
  available = available or function(spec) return ns.Media:ArtAvailable(spec) end
  local ui = self:UI()
  if ui.panelArt == false then return nil end -- explicitly "none"
  if type(ui.panelArt) == "table" and available(ui.panelArt) then return ui.panelArt end
  local style = lookup(self:Name(), "frame", "panel")
  for _, spec in ipairs(style and style.art or {}) do
    if available(spec) then return spec end
  end
  return nil
end

function Theme:M(key)
  local density = self:UI().density == "compact" and "compact" or "comfortable"
  local m = lookup(self:Name(), "metric", density)
  return m and m[key] or 0
end

function Theme:Motion(key)
  if self:ReducedMotion() then return 0 end
  local scale = self:Intensity() == "expressive" and 1.4 or 1
  return (lookup(self:Name(), "motion", key) or 0.15) * scale
end

function Theme:Texture(key)
  local name = lookup(self:Name(), "texture", key) or "Keystone Flat"
  local override = key == "statusbar" and self:UI().statusbar
  if override and override ~= "" and ns.Media:Fetch("statusbar", override) then name = override end
  return ns.Media:Fetch("statusbar", name) or ns.Media.WHITE
end

-- Value of a theme-bound option default: "accent" / "color.accent" -> hex, "font.body.size" -> number.
function Theme:TokenValue(path)
  local section, key, field = path:match("^(%w+)%.(%w+)%.?(%w*)$")
  if not section then return self:Hex(path) end
  if section == "color" then return self:Hex(key) end
  if section == "font" then
    local f = lookup(self:Name(), "font", key)
    return f and (field ~= "" and f[field] or f.size)
  end
  if section == "metric" then return self:M(key) end
  return nil
end

-- Bindings & restyling ------------------------------------------------------------------------
-- Widgets may register several restyle functions; all run (in order) on theme change.
function Theme:Style(obj, fn)
  local list = self.styled[obj]
  if not list then list = {} self.styled[obj] = list end
  list[#list + 1] = fn
  fn(obj)
  return obj
end

function Theme:Bind(ctx, frame, fn)
  self.bindings[#self.bindings + 1] = { ctx = ctx, frame = frame, fn = fn }
  if ctx then ns.Guard:Try(ctx, "theme", fn, self, frame) else fn(self, frame) end
end

function Theme:Unbind(ctx)
  for i = #self.bindings, 1, -1 do
    if self.bindings[i].ctx == ctx then table.remove(self.bindings, i) end
  end
end

function Theme:CountBindings(ctx)
  local n = 0
  for _, b in ipairs(self.bindings) do if b.ctx == ctx then n = n + 1 end end
  return n
end

function Theme:Changed()
  for obj, list in pairs(self.styled) do
    for i = 1, #list do pcall(list[i], obj) end
  end
  for _, b in ipairs(self.bindings) do
    if not b.ctx then pcall(b.fn, self, b.frame)
    elseif b.ctx.active then ns.Guard:Try(b.ctx, "theme", b.fn, self, b.frame) end
  end
  ns.Bus:Send("KS_THEME_CHANGED")
end

function Theme:SetUI(key, value)
  self:UI()[key] = value
  self:Changed()
end
