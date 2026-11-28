-- Keystone: themes as plain data (design tokens) + live re-theming.
local _, ns = ...
local Util, Compat = ns.Util, ns.Compat
local Theme = {
  themes = {},
  bindings = {},                                   -- { ctx, frame, fn } from ctx:Themed
  styled = setmetatable({}, { __mode = "k" }),     -- widget -> restyle fn (weak)
  failed = setmetatable({}, { __mode = "k" }),     -- widget or binding -> true once its restyle failure is logged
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
  -- Tooltip text (docs/DESIGN-LANGUAGE.md §3). Tooltips draw on the game's dark tooltip whatever the theme,
  -- so these stay readable there; light themes inherit them from Blizzard.
  hud = {
    title = "FFFFFF", value = "FFFFFF", label = "A3A9B5", hint = "8C92A0",
    good = "3DDC97", fair = "FFB547", poor = "FF5C6A", info = "5CC8FF",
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
  hud = {
    title = "FFFFFF", value = "FFFFFF", label = "FFD100", hint = "9D9D9D",
    good = "1EFF00", fair = "FFD24D", poor = "FF4040", info = "71D5FF",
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
    -- layout: the game's nine-slice layout (drawn as the game draws it); the backdrop fields are the
    -- fallback for clients without it. Controls and bars are too small for border art: 1 px borders.
    panel = { layout = "Dialog", bg = "Blizzard Dialog Background", border = "Blizzard Dialog", edge = 32, inset = 11, tile = true, tileSize = 32, tintBg = false, tintBorder = false },
    toast = { layout = "TooltipDefaultLayout", bg = "Blizzard Tooltip", border = "Blizzard Tooltip", edge = 16, inset = 4, tintBorder = false },
    control = { bg = "Solid", border = "Solid", pixel = true },
    -- look: bars draw the game's own status bar art (UI-HUD-ExperienceBar-*) instead of a border.
    bar = { bg = "Solid", border = "Solid", pixel = true, look = "blizzard" },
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
    panel = { layout = "TooltipDefaultLayout", bg = "Blizzard Dialog Background Dark", border = "Blizzard Tooltip", edge = 16, inset = 4, tile = true, tileSize = 32, tintBg = false, tintBorder = false },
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
    panel = { layout = "TooltipDefaultLayout", bg = "Blizzard Tooltip", border = "Blizzard Tooltip", edge = 16, inset = 5, tintBorder = false },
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
    panel = { layout = "Dialog", bg = "Solid", border = "Blizzard Dialog", edge = 32, inset = 11, tintBorder = false,
      art = { { atlas = "QuestLog-main-background" }, { file = "Interface\\FrameGeneral\\UI-Background-Rock" } },
      window = "ButtonFrameTemplateNoPortrait" },
  },
}

-- Professions: the modern profession window's backgrounds (picked in-game with /ks art on this client).
-- The first candidate the client has wins; the summary list is known to exist here.
Theme.themes["Professions"] = {
  inherits = "Quest Log",
  frame = {
    panel = { layout = "Dialog", bg = "Solid", border = "Blizzard Dialog", edge = 32, inset = 11, tintBorder = false,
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
    panel = { layout = "Dialog", bg = "Solid", border = "Blizzard Dialog", edge = 32, inset = 11, tintBorder = false,
      art = { { atlas = "questbg-parchment" }, { atlas = "QuestDetailsBackgrounds" },
              { file = "Interface\\QuestFrame\\QuestBG" }, { file = "Interface\\Spellbook\\Spellbook-Page-1" } },
      window = "ButtonFrameTemplateNoPortrait" },
    toast = { layout = "TooltipDefaultLayout", bg = "Solid", border = "Blizzard Tooltip", edge = 16, inset = 4, tintBorder = false },
  },
}

-- Gallery: order and one-line descriptions. Themes registered later (plugins) follow alphabetically.
Theme.ORDER = { "Modern Dark", "Graphite", "High Contrast", "Blizzard", "Blizzard Dark", "Tooltip", "Quest Log", "Professions", "Parchment" }
Theme.BLURBS = {
  ["Modern Dark"] = "Flat and dark, blue accent",
  ["Graphite"] = "Neutral greys, amber accent",
  ["High Contrast"] = "Strongest text and borders",
  ["Blizzard"] = "Dialog border, gold titles",
  ["Blizzard Dark"] = "Dark dialog, silver border",
  ["Tooltip"] = "The game's tooltip look",
  ["Quest Log"] = "Quest log paper, Blizzard window",
  ["Professions"] = "Profession window art",
  ["Parchment"] = "Light pages, ink text",
}

local COLORBLIND = { success = "5CA8FF", warning = "FFD166", danger = "FF9F1C" }

function Theme:Register(name, def)
  self.themes[name] = def
  return def
end

function Theme:List() return Util.SortedKeys(self.themes) end

-- Themes in gallery order: the built-in order first, then any others alphabetically.
function Theme:Gallery()
  local out, seen = {}, {}
  for _, name in ipairs(self.ORDER) do
    if self.themes[name] then out[#out + 1], seen[name] = name, true end
  end
  for _, name in ipairs(Util.SortedKeys(self.themes)) do
    if not seen[name] then out[#out + 1] = name end
  end
  return out
end

local function lookup(themeName, section, key, depth)
  local t = Theme.themes[themeName]
  if not t or (depth or 0) > 8 then return nil end
  local s = t[section]
  if s and s[key] ~= nil then return s[key] end
  if t.inherits then return lookup(t.inherits, section, key, (depth or 0) + 1) end
  return nil
end

-- Whether the client has a nine-slice layout (the game's own frames: Dialog, tooltip border, window).
local function clientHasLayout(name)
  local util = NineSliceUtil
  return util ~= nil and util.GetLayout ~= nil and util.GetLayout(name) ~= nil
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

-- Tooltip text colors by role (title, value, label, hint, good, fair, poor, info); colorblind-safe when asked.
local HUD_COLORBLIND = { good = COLORBLIND.success, fair = COLORBLIND.warning, poor = COLORBLIND.danger }
Theme.HUD_ROLES = { "title", "value", "label", "hint", "good", "fair", "poor", "info" }

-- The color of a status tier on an element (a reading's good, fair or poor: latency, durability, a timer running
-- out), from the theme's semantic tokens (success, warning, danger), colorblind-safe when asked. Tooltips use the
-- tooltip roles of the same names (Theme:HudHex). Anything else: the theme's text color.
Theme.STATUS_TOKENS = { good = "success", fair = "warning", poor = "danger" }
function Theme:StatusHex(tier)
  return self:Hex(Theme.STATUS_TOKENS[tier] or "text")
end

function Theme:HudHex(role)
  if self:UI().colorblind and HUD_COLORBLIND[role] then return HUD_COLORBLIND[role] end
  return lookup(self:Name(), "hud", role) or lookup("Modern Dark", "hud", role) or "FFFFFF"
end

function Theme:Hud(role)
  local r, g, b = Util.HexToRGB(self:HudHex(role))
  return r, g, b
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

-- Text styles for text drawn over the game (frames, bars, timers): the outline the game draws and whether a drop
-- shadow goes with it. The Appearance setting (ui.textStyle) applies to all of Keystone's elements; nil keeps the
-- theme's own (each role's flags). An element may override it with a style of its own.
Theme.TEXT_STYLES = {
  none = { flags = "", shadow = false },
  outline = { flags = "OUTLINE", shadow = false },
  thick = { flags = "THICKOUTLINE", shadow = false },
  shadow = { flags = "", shadow = true },
  outlineShadow = { flags = "OUTLINE", shadow = true },
}
Theme.TEXT_STYLE_LIST = {
  { value = "none", text = "None" }, { value = "outline", text = "Outline" }, { value = "thick", text = "Thick outline" },
  { value = "shadow", text = "Drop shadow" }, { value = "outlineShadow", text = "Outline and shadow" },
}

-- The style in effect: the element's own (style), else the Appearance setting; nil: the theme's own flags.
function Theme:TextStyle(style)
  local st = style and self.TEXT_STYLES[style]
  if st then return st end
  return self.TEXT_STYLES[self:UI().textStyle or ""]
end

-- Sets a font string's font in the text style in effect. flags: the role's own, used when no style is chosen.
function Theme:SetFont(fs, path, size, flags, style)
  local st = self:TextStyle(style)
  fs:SetFont(path, size, st and st.flags or flags or "")
  if st and st.shadow then
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.9)
  elseif st then
    fs:SetShadowOffset(0, 0)
  end
end

-- Element fonts: the one way a plugin resolves the font of its texts and applies it.
-- The file and flags of an element's text in a role. file: a font file of the element's own in place of the role's
-- face (K:FontPath of its Advanced font or of a font setting; nil keeps the role's); over: text drawn over the game
-- or on a bar fill, which takes the overlay role's outline whatever its role (OUTLINE when the theme gives none), so
-- figures in the number face are outlined like the names beside them.
function Theme:ElementFont(role, file, over)
  local path, _, flags = self:Font(role)
  if over then
    local _, _, outline = self:Font("overlay")
    flags = outline ~= "" and outline or "OUTLINE"
  end
  return file or path, flags
end

-- Sets the font strings after style (nil ones are skipped) to ElementFont(role, file, over) at size, in a text
-- style (style: the element's own, nil for the Appearance setting; see SetFont).
--   Theme:ApplyFont("number", 12, nil, true, nil, bar.time)
--   Theme:ApplyFont("body", size, K:FontPath(advanced.font), false, nil, cell.text, cell.label)
function Theme:ApplyFont(role, size, file, over, style, ...)
  local path, flags = self:ElementFont(role, file, over)
  for i = 1, select("#", ...) do
    local fs = select(i, ...)
    if fs then self:SetFont(fs, path, size, flags, style) end
  end
end

-- The text block (K.Options.Text, ARCHITECTURE §7.9) ---------------------------------------------------------------
-- A text block's size in points: size itself, or with percent the share of base (the element's usual size for that
-- text), never under 6. Pure.
function Theme.TextSize(size, percent, base)
  if percent then return math.max(6, math.floor((base or 12) * (tonumber(size) or 100) / 100 + 0.5)) end
  return tonumber(size) or base or 12
end

-- Applies a text block's values to font strings (nil ones are skipped), through ApplyFont. t: font (a media name; nil
-- or "": the role's), size (points, or with percent a share of base), style (a TEXT_STYLES key; "keystone" or nil:
-- the Appearance text style), color (hex; nil leaves each string's color), justify ("LEFT", "CENTER", "RIGHT"; nil
-- leaves it), role (default "body"), over (text over the game or a bar fill: outlined, see ElementFont). ctx:ApplyText
-- reads the values from a plugin's settings.
function Theme:ApplyText(t, ...)
  t = t or {}
  local file = type(t.font) == "string" and t.font ~= "" and ns.Media:Fetch("font", t.font) or nil
  local size = Theme.TextSize(t.size, t.percent, t.base)
  local style = self.TEXT_STYLES[t.style or ""] and t.style or nil
  self:ApplyFont(t.role or "body", size, file, t.over, style, ...)
  local r, g, b
  if type(t.color) == "string" and Util.IsHex(t.color) then r, g, b = Util.HexToRGB(t.color) end
  for i = 1, select("#", ...) do
    local fs = select(i, ...)
    if fs then
      if r then fs:SetTextColor(r, g, b) end
      if t.justify then fs:SetJustifyH(t.justify) end
    end
  end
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

-- Resolved style for a frame kind: { bgFile, edgeFile, edgeSize, inset, tile, tileSize, tintBg, tintBorder, pixel,
-- layout, look, noBg, noBorder, picture }.
-- Panels and toasts take the user's background/border overrides: texture values (Media.ParseTexture), so a
-- LibSharedMedia name as before, and for the border also ":line" (a thin line), ":none" (noBorder) and "layout:<name>"
-- (one of the game's frames), for the background ":none" (noBg) and a picture (picture: the parsed value, which the
-- panel draws as its art; bgFile is then plain). A value that can't be read counts as none given.
-- themeName: resolve for another theme (previews); ui = false: ignore the user's overrides.
-- has(layout) checks the client for nine-slice layouts (defaults to NineSliceUtil).
function Theme:FrameStyle(kind, themeName, ui, has)
  local s
  if kind ~= "flat" then
    local k, seen = kind or "control", 0
    while k and not s and seen < 4 do
      s = lookup(themeName or self:Name(), "frame", k)
      k, seen = FRAME_FALLBACK[k], seen + 1
    end
  end
  s = s or PIXEL
  if ui == nil then ui = self:UI() end
  local Media = ns.Media
  local bg, border = s.bg, s.border
  local overridden = false
  local noBg, noBorder, picture, line, chosenLayout
  if ui and (kind == "panel" or kind == "toast") then
    local pb = ui.panelBackground and ui.panelBackground ~= "" and Media.ParseTexture(ui.panelBackground)
    if pb and pb.source ~= "theme" then
      overridden = true
      if pb.source == "media" then bg = pb.name
      elseif pb.source == "none" then noBg = true
      elseif pb.source == "atlas" or pb.source == "file" then picture = pb end
    end
    local pr = ui.panelBorder and ui.panelBorder ~= "" and Media.ParseTexture(ui.panelBorder)
    if pr and pr.source ~= "theme" then
      overridden = true
      if pr.source == "media" then border = pr.name
      elseif pr.source == "none" then noBorder = true
      elseif pr.source == "line" then line = true
      elseif pr.source == "layout" then chosenLayout = pr.name end
    end
  end
  local bgFile = (not picture and (Media:Fetch("background", bg) or Media:Fetch("statusbar", bg))) or Media.WHITE
  local edgeFile = Media:Fetch("border", border) or Media.WHITE
  local pixel = s.pixel == true and not overridden
  local edge = s.edge or 1
  if overridden and border ~= s.border then
    -- A chosen border texture needs room: thin styles get a standard 16 px edge, "Solid" stays 1 px.
    if edgeFile == Media.WHITE then edge, pixel = 1, true else edge = math.max(edge, 12) end
  end
  if line or noBorder then edge, pixel, edgeFile = 1, true, Media.WHITE end
  -- The game's layout when the client has it and the user didn't choose their own background or border; or the
  -- frame the user chose as the border (where the client lacks it, a thin line).
  local layout = s.layout
  if overridden or not (layout and Theme.WINDOWS[layout] and (has or clientHasLayout)(layout)) then layout = nil end
  if chosenLayout then
    if Theme.WINDOWS[chosenLayout] and (has or clientHasLayout)(chosenLayout) then layout = chosenLayout
    else edge, pixel, edgeFile = 1, true, Media.WHITE end
  end
  return {
    layout = layout, look = s.look,
    bgFile = bgFile, edgeFile = edgeFile, pixel = pixel, edgeSize = edge,
    inset = pixel and 1 or (s.inset or math.floor(edge / 3)),
    tile = s.tile or (overridden and bgFile ~= Media.WHITE) or false, tileSize = s.tileSize or 32,
    tintBg = s.tintBg ~= false and not (overridden and bg ~= s.bg and bgFile ~= Media.WHITE),
    tintBorder = s.tintBorder ~= false and not (overridden and border ~= s.border and edgeFile ~= Media.WHITE),
    noBg = noBg, noBorder = noBorder, picture = picture,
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
-- Nine-slice layouts Keystone draws with, and where content goes inside each (insets as the addons on this
-- client use them: OpenMap for the window, Chattynator for Dialog, Mappy for the tooltip border).
-- titleBar: the layout has its own title bar (title centered in it, Blizzard close button).
-- corner: how far a corner piece reaches (the edge size the backdrop version of the same art uses: 32 for the
-- dialog border, 16 for the tooltip border; the metal window's corners are larger still).
Theme.WINDOWS = {
  ButtonFrameTemplateNoPortrait = { l = 6, t = 21, r = 2, b = 3, closeX = 1, closeY = 0, titleBar = true, corner = 64 },
  Dialog = { l = 11, t = 11, r = 11, b = 11, corner = 32 },
  TooltipDefaultLayout = { l = 4, t = 4, r = 4, b = 4, corner = 16 },
}

-- Whether a nine-slice layout fits a frame of this size: two corners and a sliver of edge each way. Smaller
-- frames (the mover's hint bar, a one-row menu) would have their corners overlap; they take the plain frame
-- style instead, as W.FitStyle does for backdrop art. A size not known yet (0) counts as fitting until the
-- frame is sized. Pure, for the specs.
function Theme.LayoutFits(geom, w, h)
  if not geom then return false end
  if not w or not h or w <= 0 or h <= 0 then return true end
  local need = 2 * (geom.corner or 0) + 2
  return w >= need and h >= need
end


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
  if not (has or clientHasLayout)(layout) then return nil end
  return layout
end

-- The nine-slice layout a panel wears and its geometry, or nil for a backdrop frame. Titled panels may wear
-- the Blizzard window (title bar); any panel or toast may wear its theme's layout (Dialog, tooltip border).
function Theme:PanelLayout(kind, titled, has)
  if titled then
    local w = self:WindowLayout(kind, has)
    if w then return w, self.WINDOWS[w] end
  end
  if kind ~= "panel" and kind ~= "toast" then return nil end
  local layout = self:FrameStyle(kind, nil, nil, has).layout
  if layout then return layout, self.WINDOWS[layout] end
  return nil
end

-- Everything a preview card needs to draw a theme as it ships (the user's overrides left out).
-- available(artSpec) and hasLayout(name) default to the client checks; specs pass their own.
function Theme:Describe(name, available, hasLayout)
  available = available or function(spec) return ns.Media:ArtAvailable(spec) end
  hasLayout = hasLayout or clientHasLayout
  local function hex(token) return lookup(name, "color", token) or lookup("Modern Dark", "color", token) or "FF00FF" end
  local panel = lookup(name, "frame", "panel")
  local art
  for _, spec in ipairs(panel and panel.art or {}) do
    if available(spec) then art = spec break end
  end
  local window = panel and panel.window
  if window and not (self.WINDOWS[window] and hasLayout(window)) then window = nil end
  local title = lookup(name, "font", "title") or lookup("Modern Dark", "font", "title")
  local body = lookup(name, "font", "body") or lookup("Modern Dark", "font", "body")
  local Media = ns.Media
  return {
    name = name, blurb = self.BLURBS[name] or "",
    hex = hex,
    frame = self:FrameStyle("panel", name, false, hasLayout),
    window = window, art = art,
    titleFace = title.face, titleSize = title.size, bodyFace = body.face,
    statusbar = Media:Fetch("statusbar", lookup(name, "texture", "statusbar") or "Keystone Flat") or Media.WHITE,
    chrome = { header = lookup(name, "chrome", "header") ~= false, gem = lookup(name, "chrome", "gem") ~= false },
  }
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

-- The art spec ({ atlas } or { file, coords }) of a panel art value (a texture value of kind "art", as every texture
-- is stored: "atlas:...", "file:...", ":none"): false for Off, nil for the theme's and for anything that isn't a
-- picture (an old stored form included: it resets to the theme's).
function Theme.PanelArtSpec(value)
  if type(value) ~= "string" then return nil end
  local p = ns.Media.ParseTexture(value)
  if not p then return nil end
  if p.source == "none" then return false end
  if p.source ~= "atlas" and p.source ~= "file" then return nil end
  return { atlas = p.atlas, file = p.file, coords = p.coords }
end

-- Picture for panel backgrounds: the user's choice (Appearance > Panel art, ui.panelArt) if the client has it, else
-- the theme's first available candidate, else nil (plain backdrop). available(spec) defaults to Media:ArtAvailable.
function Theme:PanelArt(available)
  available = available or function(spec) return ns.Media:ArtAvailable(spec) end
  local spec = Theme.PanelArtSpec(self:UI().panelArt)
  if spec == false then return nil end -- explicitly "none"
  if spec and available(spec) then return spec end
  return self:ThemeArt(available)
end

-- The theme's own panel art (its first candidate the client has), whatever the player picked; nil when it has none.
function Theme:ThemeArt(available)
  available = available or function(spec) return ns.Media:ArtAvailable(spec) end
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

-- own: the theme's own texture, without the player's Appearance choice.
function Theme:Texture(key, own)
  local name = lookup(self:Name(), "texture", key) or "Keystone Flat"
  local override = not own and key == "statusbar" and self:UI().statusbar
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

-- Runs an object's style functions again (after a flag they read changed).
function Theme:Restyle(obj)
  for _, fn in ipairs(self.styled[obj] or {}) do fn(obj) end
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

-- Runs one restyle step. A failure doesn't stop the others; the first one per widget or binding is logged.
function Theme:TryRestyle(key, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok and not self.failed[key] then
    self.failed[key] = true
    if ns.Telemetry then ns.Telemetry:Log("WARN", "core", "restyle failed: " .. tostring(err)) end
  end
  return ok
end

function Theme:Changed()
  for obj, list in pairs(self.styled) do
    for i = 1, #list do self:TryRestyle(obj, list[i], obj) end
  end
  for _, b in ipairs(self.bindings) do
    if not b.ctx then self:TryRestyle(b, b.fn, self, b.frame)
    elseif b.ctx.active then ns.Guard:Try(b.ctx, "theme", b.fn, self, b.frame) end
  end
  ns.Bus:Send("KS_THEME_CHANGED")
end

function Theme:SetUI(key, value)
  self:UI()[key] = value
  self:Changed()
end

-- The Appearance choices (the profile's ui table), declared once as options: the Appearance page draws them with
-- the option page (OptionsGen), /ks theme, accent, density and feedback check their values with them, and the
-- import check and Reset can read their ranges and choices here. A value equal to the profile's default
-- (Storage.PROFILE_DEFAULTS.ui) counts as unset. Kept out of the page: theme (the gallery picks it).
local function textStyleValues()
  local list = { { value = "", text = "Theme default" } }
  for _, it in ipairs(Theme.TEXT_STYLE_LIST) do list[#list + 1] = it end
  return list
end
Theme.UI_OPTIONS = {
  { key = "theme", type = "select", label = "Theme", hidden = true,
    values = function() return Theme:List() end },
  { key = "accentMode", type = "select", widget = "segmented", label = "Accent",
    values = { { value = "theme", text = "Theme" }, { value = "class", text = "Class color" }, { value = "custom", text = "Custom" } } },
  { key = "accent", type = "color", label = "Accent color",
    requires = { key = "accentMode", is = "custom", reason = "set Accent to Custom first" } },
  { key = "density", type = "select", widget = "segmented", label = "Density",
    values = { { value = "comfortable", text = "Comfortable" }, { value = "compact", text = "Compact" } } },
  { key = "fontScale", type = "range", label = "Font scale", min = 0.8, max = 1.4, step = 0.05, percent = "fraction" },
  { key = "intensity", type = "select", widget = "segmented", label = "Feedback",
    values = { { value = "off", text = "Off" }, { value = "subtle", text = "Subtle" }, { value = "normal", text = "Normal" },
               { value = "expressive", text = "Expressive" } },
    hint = "toasts, sounds and the attention pulse" },
  { key = "reducedMotion", type = "toggle", label = "Reduced motion", hint = "no fades, slides or pulses: things change at once" },
  { key = "sound", type = "toggle", label = "Sounds", hint = "on the SFX channel; muted in combat" },
  { key = "colorblind", type = "toggle", label = "Colorblind-safe status colors",
    hint = "good and poor in blue and orange instead of green and red" },
  { key = "controls", type = "select", widget = "segmented", label = "Controls",
    values = { { value = "", text = "Theme default" }, { value = "blizzard", text = "Blizzard" }, { value = "keystone", text = "Keystone" } },
    hint = "checkboxes, dropdowns and sliders; changes after a reload" },
  { key = "window", type = "select", widget = "segmented", label = "Window frame",
    values = { { value = "", text = "Theme default" }, { value = "blizzard", text = "Blizzard window" }, { value = "plain", text = "Plain" } },
    hint = "Blizzard window: the game's own frame with its title bar; Plain: the theme's own border" },
  { key = "alpha", type = "range", label = "Panel opacity", min = 0.5, max = 1, step = 0.01 },
  { key = "panelArt", type = "texture", kind = "art", label = "Panel art", ownTheme = true,
    hint = "a picture stretched over every panel; open a game window first to pick from it" },
  { key = "panelBackground", type = "texture", kind = "background", sources = { "theme", "media" }, none = false, ownTheme = true,
    label = "Panel background" },
  { key = "panelBorder", type = "texture", kind = "border", ownTheme = true, label = "Panel border" },
  { key = "statusbar", type = "texture", kind = "statusbar", ownTheme = true, label = "Bar texture" },
  { key = "font", type = "media", mediatype = "font", label = "Font", hint = "every text but figures, which keep the number font" },
  { key = "minimapButton", type = "toggle", label = "Minimap button",
    hint = "Keystone's button on the map's edge: left-click the Keystone window, right-click the mover; drag it to move it" },
  { key = "textStyle", type = "select", label = "Text style", values = textStyleValues,
    hint = "text over the game in every element (an element can have its own); not this window" },
}
local UI_OPTION = {}
for _, opt in ipairs(Theme.UI_OPTIONS) do UI_OPTION[opt.key] = opt end
function Theme.UIOption(key) return UI_OPTION[key] end
