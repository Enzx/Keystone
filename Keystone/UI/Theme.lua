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
    shadow = "000000",
  },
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

function Theme:Font(role)
  local f = lookup(self:Name(), "font", role) or lookup("Modern Dark", "font", "body")
  local scale = self:UI().fontScale or 1
  local size = math.max(9, math.floor(f.size * scale + 0.5))
  return ns.Media:FontPath(f.face, role == "number"), size, f.flags or ""
end

-- LibSharedMedia name and size of a role's font, for skinning addons that pick fonts by name.
-- Returns nil when that font isn't registered (font pack missing), so skins leave the target's font alone.
function Theme:FontFace(role)
  local f = lookup(self:Name(), "font", role) or lookup("Modern Dark", "font", "body")
  if not ns.Media:Fetch("font", f.face) then return nil end
  local scale = self:UI().fontScale or 1
  return f.face, math.max(9, math.floor(f.size * scale + 0.5))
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
  return ns.Media:Fetch("statusbar", lookup(self:Name(), "texture", key) or "Keystone Flat")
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
