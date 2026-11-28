-- Keystone: media registry on top of LibSharedMedia-3.0 (shared both ways with Prat, Bartender4, ...).
-- Fonts are probed before registration: a missing .ttf falls back instead of rendering nothing.
local _, ns = ...
local LSM = LibStub and LibStub("LibSharedMedia-3.0", true) -- nil offline (specs)
local Media = { local_ = {}, missing = {}, works = {} }
ns.Media = Media

Media.WHITE = "Interface\\Buttons\\WHITE8X8"
Media.CIRCLE_MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
Media.ICON_OK = "Interface\\RAIDFRAME\\ReadyCheck-Ready"
Media.ICON_NO = "Interface\\RAIDFRAME\\ReadyCheck-NotReady"
Media.ARROW = "Interface\\ChatFrame\\ChatFrameExpandArrow"

local LOCALIZED_FONT_LOCALES = { koKR = true, zhCN = true, zhTW = true, ruRU = true }

function Media:FallbackFont(mono)
  if LOCALIZED_FONT_LOCALES[GetLocale()] then return STANDARD_TEXT_FONT end
  return "Fonts\\ARIALN.TTF"
end

local probe
function Media:FontWorks(path)
  if self.works[path] ~= nil then return self.works[path] end
  if not probe then
    probe = UIParent:CreateFontString(nil, "BACKGROUND")
    probe:Hide()
  end
  probe:SetFont(self:FallbackFont(), 12, "")
  -- Protected: WoW: Forever raises an error for a missing file (logged against Keystone at every login when the
  -- optional fonts aren't installed) where other clients return false.
  local called, ok = pcall(probe.SetFont, probe, path, 12, "")
  if not called then ok = false end
  local got = probe:GetFont()
  local norm = function(s) return s and s:lower():gsub("/", "\\") end
  local works = ok == true or (got ~= nil and norm(got) == norm(path))
  self.works[path] = works
  return works
end

-- Register media. Returns false (and records it) when a font file cannot be loaded.
function Media:Register(mediatype, name, path)
  if mediatype == "font" and not self:FontWorks(path) then
    self.missing[name] = path
    return false
  end
  self.local_[mediatype .. ":" .. name] = path
  if LSM then LSM:Register(mediatype, name, path) end
  return true
end

function Media:Fetch(mediatype, name)
  local p = self.local_[mediatype .. ":" .. name]
  if p then return p end
  if LSM then
    p = LSM:Fetch(mediatype, name, true)
    if p then return p end
  end
  return nil
end

function Media:FontPath(name, mono)
  return self:Fetch("font", name) or self:FallbackFont(mono)
end

-- LibSharedMedia lists Blizzard art from every expansion; these folders don't exist on classic clients,
-- so their entries would draw nothing (or a green square).
local RETAIL_ONLY = { "\\garrison\\", "\\collections\\", "\\achievementframe\\" }

function Media.AvailableOn(path, flavor)
  if flavor == "retail" or type(path) ~= "string" then return true end
  local p = path:lower():gsub("/", "\\")
  for _, folder in ipairs(RETAIL_ONLY) do
    if p:find(folder, 1, true) then return false end
  end
  return true
end

function Media:List(mediatype)
  local out = {}
  if LSM then
    for _, name in ipairs(LSM:List(mediatype)) do
      if Media.AvailableOn(LSM:Fetch(mediatype, name, true), ns.Compat.flavor) then out[#out + 1] = name end
    end
    return out
  end
  for key in pairs(self.local_) do
    local t, n = key:match("^(%w+):(.+)$")
    if t == mediatype then out[#out + 1] = n end
  end
  table.sort(out)
  return out
end

-- Panel art --------------------------------------------------------------------------------------------------------
-- A picture stretched over a panel (not tiled): { atlas = name } or { file = path or fileID, coords = { 8 tex coords } }.
-- Whether the client has it is checked at runtime: atlases through C_Texture.GetAtlasInfo, files by
-- SetTexture returning false when the file is missing (both as OpenMap does on this client).
Media.KNOWN_ART = {
  { name = "Quest log (dark paper)", atlas = "QuestLog-main-background", tone = "dark" },
  { name = "Professions overview", atlas = "Professions-Background-Overview", tone = "dark" },
  { name = "Professions summary list", atlas = "Professions-background-summarylist", tone = "dark" },
  { name = "Quest parchment", atlas = "questbg-parchment", tone = "light" },
  { name = "Quest details", atlas = "QuestDetailsBackgrounds", tone = "light" },
  { name = "Quest page (classic)", file = "Interface\\QuestFrame\\QuestBG", tone = "light" },
  { name = "Spellbook page 1", file = "Interface\\Spellbook\\Spellbook-Page-1", tone = "light" },
  { name = "Spellbook page 2", file = "Interface\\Spellbook\\Spellbook-Page-2", tone = "light" },
  { name = "Letter", file = "Interface\\Stationery\\StationeryTest1", tone = "light" },
  { name = "Common dropdown", atlas = "common-dropdown-bg", tone = "dark" },
  { name = "Rock", file = "Interface\\FrameGeneral\\UI-Background-Rock", tone = "dark" },
  { name = "Marble", file = "Interface\\FrameGeneral\\UI-Background-Marble", tone = "dark" },
}

-- Cosmetic art: pictures meant to sit on something rather than fill it (the panes' art layer). pair: a left and a
-- right piece drawn at the two bottom corners, as the action bar's gryphons are. Atlases this client has (other
-- addons here draw the action bar ends with them); each is checked with ArtAvailable before use.
Media.COSMETIC_ART = {
  { key = "gryphons", name = "Gryphons", pair = { { atlas = "ui-hud-actionbar-gryphon-left" }, { atlas = "ui-hud-actionbar-gryphon-right" } } },
  { key = "wyverns", name = "Wyverns", pair = { { atlas = "ui-hud-actionbar-wyvern-left" }, { atlas = "ui-hud-actionbar-wyvern-right" } } },
}

-- World map art: a map's picture is a grid of tiles (row-major file ids, as the client's map draws it; OpenMap reads
-- them the same way on this client). Returns { files, width, height, tileWidth, tileHeight } or nil when the client
-- doesn't give them. Cached per map.
local mapArt = {}
function Media:MapArt(mapID)
  if type(mapID) ~= "number" then return nil end
  if mapArt[mapID] ~= nil then return mapArt[mapID] or nil end
  local M = C_Map
  local info = false
  if M and M.GetMapArtLayers and M.GetMapArtLayerTextures then
    local okL, layers = pcall(M.GetMapArtLayers, mapID)
    local layer = okL and type(layers) == "table" and layers[1]
    local okT, files = pcall(M.GetMapArtLayerTextures, mapID, 1)
    if layer and okT and type(files) == "table" and #files > 0 and (layer.layerWidth or 0) > 0 and (layer.tileWidth or 0) > 0 then
      info = { files = files, width = layer.layerWidth, height = layer.layerHeight,
        tileWidth = layer.tileWidth, tileHeight = layer.tileHeight }
    end
  end
  mapArt[mapID] = info
  return info or nil
end

local artWorks = {}
local artProbe
function Media:ArtAvailable(spec)
  if type(spec) ~= "table" then return false end
  local key = spec.atlas and ("a:" .. spec.atlas) or ("f:" .. tostring(spec.file))
  if artWorks[key] ~= nil then return artWorks[key] end
  local ok = false
  if spec.atlas then
    ok = C_Texture ~= nil and C_Texture.GetAtlasInfo ~= nil and C_Texture.GetAtlasInfo(spec.atlas) ~= nil
  elseif spec.file then
    artProbe = artProbe or UIParent:CreateTexture(nil, "BACKGROUND")
    artProbe:Hide()
    ok = artProbe:SetTexture(spec.file) ~= false
  end
  artWorks[key] = ok
  return ok
end

-- Texture values (the texture and border blocks, ARCHITECTURE §7.9) ---------------------------------------------------
-- What a texture option (type = "texture") stores: text, so it goes through /ks set, import, Undo and the element
-- styles like any other setting.
--   nil                                        the theme's (unset; the picker's "Theme default")
--   ":none"                                    nothing drawn ("Off")
--   ":line"                                    a border: a thin line
--   "layout:<name>"                            a border: one of the game's own frames (Media.BORDER_LAYOUTS)
--   "atlas:<name>[;r=<ratio>]"                 a picture: an atlas
--   "file:<path or id>[;c=<coords>][;r=<ratio>]"   a picture: a file (an Interface\ path or a file id), or the part
--                                              of it the coords give (l,r,t,b, or the 8 of SetTexCoord)
--   "<name>"                                   a LibSharedMedia entry of the kind's media type (as "media" options
--                                              store it; a name can't start with ":" or with atlas:, file:, layout:)
-- ratio is the picture's width / height (the atlas's, or the picked region's size on the screen when it was picked),
-- so drawing code can keep its shape (Media.FitGeometry). ParseTexture reads a value into { source = "theme", "none",
-- "line", "layout", "atlas", "file" or "media", name, atlas, file, coords (8), ratio }; one with atlas or file is also
-- an art spec for ApplyArt. Pure, with specs (Keystone_Dev/Specs/Blocks.lua).

-- The kinds of texture a picker offers, and where its choices come from: theme (Theme default, and Off or Thin line
-- where the kind has them), media (LibSharedMedia's list of the kind's type), game (pictures Keystone knows, KNOWN_ART),
-- window (pictures picked from an open game window, Media:Harvest) and frames (the game's frames, borders only).
Media.TEXTURE_KINDS = {
  statusbar = { mediatype = "statusbar", sources = { "theme", "media" }, label = "Bar texture" },
  background = { mediatype = "background", sources = { "theme", "media", "game", "window" }, none = true, label = "Background" },
  art = { mediatype = "background", sources = { "theme", "game", "window" }, none = true, label = "Picture" },
  border = { mediatype = "border", sources = { "theme", "media", "frames" }, none = true, line = true, label = "Border" },
}

-- The game's frames a border can be: nine-slice layouts the host draws its panels with (Theme.WINDOWS has their
-- geometry). The window with a title bar stays the Appearance page's "Window frame".
Media.BORDER_LAYOUTS = {
  { name = "Dialog", text = "Dialog frame" },
  { name = "TooltipDefaultLayout", text = "Tooltip border" },
}
local BORDER_LAYOUT = {}
for _, l in ipairs(Media.BORDER_LAYOUTS) do BORDER_LAYOUT[l.name] = l.text end
Media.BORDER_LAYOUT = BORDER_LAYOUT

local ATLAS_NAME = "^[%w_%-%.!:]+$"
local INTERFACE_PATH = "^[Ii][Nn][Tt][Ee][Rr][Ff][Aa][Cc][Ee][\\/][%w_%-\\/%.]+$"
local FULL = { 0, 0, 0, 1, 1, 0, 1, 1 }
Media.FULL_COORDS = FULL

local function validFile(f)
  if type(f) == "number" then return f >= 1 and f == math.floor(f) end
  return type(f) == "string" and #f <= 200 and f:find(INTERFACE_PATH) ~= nil
end

-- A number as short text: 4 decimals at most, no trailing zeros.
local function num(n)
  local s = ("%.4f"):format(n):gsub("0+$", ""):gsub("%.$", "")
  if s == "-0" then s = "0" end
  return s
end

-- 8 texture coordinates (UL, LL, UR, LR) from l, r, t, b.
local function rect8(l, r, t, b) return { l, t, l, b, r, t, r, b } end
Media.Rect8 = rect8

-- l, r, t, b when 8 coordinates are an upright rectangle, else nil.
local function asRect(c)
  if c[1] == c[3] and c[5] == c[7] and c[2] == c[6] and c[4] == c[8] then return c[1], c[5], c[2], c[4] end
  return nil
end

local function isFull(c)
  for i = 1, 8 do if c[i] ~= FULL[i] then return false end end
  return true
end

function Media.ParseTexture(value)
  if value == nil or value == "" then return { source = "theme" } end
  if type(value) ~= "string" or #value > 256 or value:find("[%c|]") then return nil end
  if value == ":none" then return { source = "none" } end
  if value == ":line" then return { source = "line" } end
  if value:sub(1, 1) == ":" then return nil end
  local tag, rest = value:match("^(%a+):(.*)$")
  if tag == "layout" then
    if BORDER_LAYOUT[rest] then return { source = "layout", name = rest } end
    return nil
  elseif tag == "atlas" or tag == "file" then
    local head, fields = rest:match("^([^;]*)(.*)$")
    local out = { source = tag }
    if tag == "atlas" then
      if #head == 0 or #head > 128 or not head:find(ATLAS_NAME) then return nil end
      out.atlas = head
    else
      local f = head:find("^%d+$") and tonumber(head) or head
      if not validFile(f) then return nil end
      out.file = f
    end
    if fields:gsub(";%a=[^;]*", "") ~= "" then return nil end
    for k, v in fields:gmatch(";(%a)=([^;]*)") do
      if k == "r" then
        local r = tonumber(v)
        if not r or r <= 0 or r > 100 then return nil end
        out.ratio = r
      elseif k == "c" and tag == "file" then
        local c = {}
        for x in v:gmatch("[^,]+") do
          local n = tonumber(x)
          if not n or n < -1 or n > 2 then return nil end
          c[#c + 1] = n
        end
        if #c == 4 then c = rect8(c[1], c[2], c[3], c[4]) end
        if #c ~= 8 then return nil end
        out.coords = c
      else
        return nil
      end
    end
    return out
  end
  if #value > 64 then return nil end
  return { source = "media", name = value }
end

-- The value for a parsed texture, or for a plain art spec ({ atlas } or { file, coords }, as the art browser and
-- Theme:PanelArt keep them, with ratio when known). nil for the theme's, and for anything ParseTexture would refuse.
function Media.EncodeTexture(p)
  if type(p) ~= "table" then return nil end
  local s = p.source
  if s == nil then s = (p.atlas and "atlas") or (p.file ~= nil and "file") or nil end
  local text
  if s == "none" then return ":none"
  elseif s == "line" then return ":line"
  elseif s == "layout" then text = "layout:" .. tostring(p.name)
  elseif s == "media" then text = type(p.name) == "string" and p.name or nil
  elseif s == "atlas" then text = "atlas:" .. tostring(p.atlas)
  elseif s == "file" then
    text = "file:" .. tostring(p.file)
    local c = p.coords
    if type(c) == "table" and #c == 8 and not isFull(c) then
      local l, r, t, b = asRect(c)
      local list = l and { l, r, t, b } or c
      local parts = {}
      for i, v in ipairs(list) do parts[i] = num(v) end
      text = text .. ";c=" .. table.concat(parts, ",")
    end
  end
  if not text then return nil end
  if (s == "atlas" or s == "file") and type(p.ratio) == "number" and p.ratio > 0 then text = text .. ";r=" .. num(p.ratio) end
  local back = Media.ParseTexture(text)
  if not back or back.source ~= s then return nil end
  return text
end

-- Whether two values pick the same texture (the ratio aside; nil and "" are the theme's).
function Media.SameTexture(a, b)
  local pa, pb = Media.ParseTexture(a), Media.ParseTexture(b)
  if not pa or not pb then return false end
  if pa.ratio or pb.ratio then
    pa = { source = pa.source, name = pa.name, atlas = pa.atlas, file = pa.file, coords = pa.coords }
    pb = { source = pb.source, name = pb.name, atlas = pb.atlas, file = pb.file, coords = pb.coords }
  end
  return Media.EncodeTexture(pa) == Media.EncodeTexture(pb)
end

-- Whether a kind of texture may hold a parsed value. sources: the option's (default the kind's); none = false takes
-- Off away.
function Media.TextureAllowed(p, kind, sources, none)
  local k = Media.TEXTURE_KINDS[kind or "background"]
  if not k or type(p) ~= "table" then return false end
  local set = {}
  for _, s in ipairs(sources or k.sources) do set[s] = true end
  local s = p.source
  if s == "theme" then return true end
  if s == "none" then return k.none == true and none ~= false end
  if s == "line" then return k.line == true end
  if s == "layout" then return set.frames == true end
  if s == "media" then return set.media == true end
  if s == "atlas" or s == "file" then return set.game == true or set.window == true end
  return false
end

-- An option's check: ok and the value as stored (nil for the theme's), or false and why.
function Media.CheckTexture(value, kind, sources, none)
  local p = Media.ParseTexture(value)
  if not p then return false, "not a texture Keystone can read" end
  if not Media.TextureAllowed(p, kind, sources, none) then return false, "not one of the choices" end
  if p.source == "theme" then return true, nil end
  return true, Media.EncodeTexture(p)
end

local function shortFile(file)
  if type(file) == "number" then return "file " .. file end
  return (tostring(file):match("([^\\/]+)$")) or tostring(file)
end

-- The art Keystone knows by name (KNOWN_ART) for a parsed picture, or nil.
function Media.KnownArt(p)
  if type(p) ~= "table" then return nil end
  for _, k in ipairs(Media.KNOWN_ART) do
    if (p.atlas and k.atlas == p.atlas) or (p.file ~= nil and k.file ~= nil and tostring(k.file):lower() == tostring(p.file):lower()) then
      return k
    end
  end
  return nil
end

-- A value's name for the picker and its row: "Theme default", "Off", "Thin line", a frame's, a picture's or a
-- media name.
function Media.TextureLabel(value)
  local p = Media.ParseTexture(value)
  if not p then return "unreadable texture" end
  local s = p.source
  if s == "theme" then return "Theme default" end
  if s == "none" then return "Off" end
  if s == "line" then return "Thin line" end
  if s == "layout" then return BORDER_LAYOUT[p.name] end
  if s == "media" then return p.name end
  local known = Media.KnownArt(p)
  if known and not p.coords then return known.name end
  return p.atlas or (shortFile(p.file) .. (p.coords and " (part)" or ""))
end

-- Drawing a picture in an area, keeping its shape. Pure: aw, ah the area's size, ratio the picture's width / height,
-- mode "fit" (all of it, centred, the area's rest left empty), "cover" (the area filled, the picture's overflow cut off
-- through its texture coordinates) or "stretch" (the area filled, shape lost). Returns { x, y, w, h } (the picture's
-- place from the area's top left, y down) and { l, r, t, b } (the part of the picture shown, 0..1). An unknown ratio
-- stretches.
function Media.FitGeometry(aw, ah, ratio, mode)
  local g = { x = 0, y = 0, w = aw or 0, h = ah or 0, l = 0, r = 1, t = 0, b = 1 }
  if not aw or not ah or aw <= 0 or ah <= 0 or type(ratio) ~= "number" or ratio <= 0 then return g end
  local area = aw / ah
  if mode == "fit" then
    if area > ratio then g.w, g.h = ah * ratio, ah else g.w, g.h = aw, aw / ratio end
    g.x, g.y = (aw - g.w) / 2, (ah - g.h) / 2
  elseif mode == "cover" then
    if area > ratio then
      local keep = ratio / area
      g.t, g.b = (1 - keep) / 2, 1 - (1 - keep) / 2
    else
      local keep = area / ratio
      g.l, g.r = (1 - keep) / 2, 1 - (1 - keep) / 2
    end
  end
  return g
end

-- The 8 texture coordinates of the part l, r, t, b (0..1) of a picture whose own coordinates are base (8; nil: the
-- whole file): a part of a part, so a picked region or an atlas can be cropped too. Pure.
function Media.MapCoords(base, l, r, t, b)
  local c = base or FULL
  local function at(u, v)
    local x = c[1] * (1 - u) * (1 - v) + c[5] * u * (1 - v) + c[3] * (1 - u) * v + c[7] * u * v
    local y = c[2] * (1 - u) * (1 - v) + c[6] * u * (1 - v) + c[4] * (1 - u) * v + c[8] * u * v
    return x, y
  end
  local ulx, uly = at(l, t)
  local llx, lly = at(l, b)
  local urx, ury = at(r, t)
  local lrx, lry = at(r, b)
  return { ulx, uly, llx, lly, urx, ury, lrx, lry }
end

-- How a border value is drawn on a frame of w x h, and the room it takes inside the frame. Pure: opts.style is the
-- theme's frame style for the theme's border (Theme:FrameStyle), opts.windows the layouts' geometry (Theme.WINDOWS),
-- opts.has(layout) whether the client has a layout, opts.fetch(name) a border's file, opts.size the edge size of a
-- media border (default 16). Returns { mode = "none", "line", "layout" or "edge", layout, file, edge, tint (the
-- theme's border is tinted with its colors), theme (it is the theme's), l, t, r, b }. A frame too small for a
-- layout's corners or an edge's two corners gets the thin line; a layout the client lacks too.
function Media.BorderPlan(value, w, h, opts)
  opts = opts or {}
  local p = type(value) == "table" and value or Media.ParseTexture(value) or { source = "theme" }
  local windows = opts.windows or {}
  local known = w and h and w > 0 and h > 0
  local line = { mode = "line", edge = 1, l = 1, t = 1, r = 1, b = 1 }
  local function layout(name)
    local g = windows[name]
    if not g or (opts.has and not opts.has(name)) then return nil end
    local need = 2 * (g.corner or 0) + 2
    if known and (w < need or h < need) then return nil end
    return { mode = "layout", layout = name, l = g.l, t = g.t, r = g.r, b = g.b }
  end
  local function edge(file, size, inset)
    if known and (w < 2 * size + 2 or h < 2 * size + 2) then return line end
    local i = inset or math.floor(size / 3)
    return { mode = "edge", file = file, edge = size, l = i, t = i, r = i, b = i }
  end
  local s = p.source
  if s == "none" then return { mode = "none", l = 0, t = 0, r = 0, b = 0 } end
  if s == "line" then return line end
  if s == "layout" then return layout(p.name) or line end
  if s == "media" then
    local file = opts.fetch and opts.fetch(p.name)
    if file then return edge(file, opts.size or 16) end
  end
  -- The theme's (also for a media name that isn't installed).
  local st = opts.style
  local plan
  if st and st.layout then plan = layout(st.layout) end
  if not plan and st and not st.pixel and st.edgeFile then plan = edge(st.edgeFile, st.edgeSize or 16, st.inset) end
  plan = plan or { mode = "line", edge = 1, l = 1, t = 1, r = 1, b = 1 }
  plan.theme, plan.tint = true, not st or st.tintBorder ~= false
  return plan
end

-- In game: drawing texture values -------------------------------------------------------------------------------------
-- The art spec ({ atlas } or { file, coords }) or parsed value ApplyArt was given, as a parsed value.
local function asParsed(spec)
  if type(spec) ~= "table" then return Media.ParseTexture(spec) end
  if spec.source then return spec end
  if spec.atlas then return { source = "atlas", atlas = spec.atlas, ratio = spec.ratio } end
  if spec.file ~= nil then return { source = "file", file = spec.file, coords = spec.coords, ratio = spec.ratio } end
  return nil
end

-- Whether a value can be drawn here: the theme's, Off and Thin line always; a frame the client has; a media entry
-- that is installed; a picture the client has.
function Media:TextureUsable(value, kind)
  local p = Media.ParseTexture(value)
  if not p then return false end
  local s = p.source
  if s == "theme" or s == "none" or s == "line" then return true end
  if s == "layout" then return NineSliceUtil ~= nil and NineSliceUtil.GetLayout ~= nil and NineSliceUtil.GetLayout(p.name) ~= nil end
  if s == "media" then
    local k = Media.TEXTURE_KINDS[kind or "background"]
    return self:Fetch(k and k.mediatype or "background", p.name) ~= nil
  end
  return self:ArtAvailable(p)
end

-- The file of a value that is one (the theme's for the kind, a media entry, a file picture), for SetStatusBarTexture,
-- a backdrop or SetTexture; nil for an atlas, Off, a frame or what isn't installed.
function Media:TexturePath(value, kind)
  local p = Media.ParseTexture(value)
  if not p then return nil end
  kind = kind or "background"
  local k = Media.TEXTURE_KINDS[kind]
  if p.source == "theme" then
    if kind == "statusbar" then return ns.Theme:Texture("statusbar") end
    if kind == "border" then return ns.Theme:FrameStyle("panel").edgeFile end
    if kind == "background" then return ns.Theme:FrameStyle("panel").bgFile end
    return nil
  end
  if p.source == "media" then return self:Fetch(k and k.mediatype or "background", p.name) end
  if p.source == "file" and self:ArtAvailable(p) then return p.file end
  return nil
end

-- The picture's width / height: the value's own ratio, else the atlas's size; nil when unknown.
function Media:TextureRatio(value)
  local p = asParsed(value)
  if not p then return nil end
  if p.ratio then return p.ratio end
  if p.atlas and C_Texture and C_Texture.GetAtlasInfo then
    local info = C_Texture.GetAtlasInfo(p.atlas)
    if info and (info.width or 0) > 0 and (info.height or 0) > 0 then return info.width / info.height end
  end
  return nil
end

-- Textures placed by fit mode, and the areas whose size changes place them again.
local fitted = setmetatable({}, { __mode = "k" })
local areas = setmetatable({}, { __mode = "k" })

local function place(tex, st)
  local within = st.within
  local g = Media.FitGeometry(within:GetWidth(), within:GetHeight(), st.ratio, st.mode)
  tex:ClearAllPoints()
  if st.mode == "fit" and st.ratio then
    tex:SetPoint("TOPLEFT", within, "TOPLEFT", g.x, -g.y)
    tex:SetSize(math.max(0.01, g.w), math.max(0.01, g.h))
  else
    tex:SetAllPoints(within)
  end
  if st.base then tex:SetTexCoord(unpack(Media.MapCoords(st.base, g.l, g.r, g.t, g.b))) end
end

-- Draws a picture (an art spec or a texture value) on a texture region. Returns false when it can't (nothing to draw,
-- not on this client); the region is then left as it was, so the caller hides it or draws its own.
--   Media:ApplyArt(tex, spec)            stretched over the region as it is placed (the panel art, the browser's tiles)
--   Media:ApplyArt(tex, value, opts)     opts: kind (what nil means: "art" the theme's panel art, "background" the
--                                        theme's panel background, "statusbar" its bar texture), fit ("fit", "cover",
--                                        "stretch") and within (the frame the picture is placed in, default the
--                                        region's parent: placed again when its size changes), color (hex tint; nil:
--                                        its own colors, the theme's for its panel background), alpha, tile (a media
--                                        texture repeats), ownTheme (nil means the theme's own, without the player's
--                                        Appearance choices: the Appearance page's own rows)
function Media:ApplyArt(tex, spec, opts)
  local p = asParsed(spec)
  if not p then return false end
  local s = p.source
  if s == "none" or s == "line" or s == "layout" then fitted[tex] = nil return false end
  local kind = opts and opts.kind or "art"
  local Theme = ns.Theme
  local themeTint, trusted
  local own = opts and opts.ownTheme
  if s == "theme" then
    if kind == "statusbar" or kind == "background" then
      local style = Theme:FrameStyle("panel", nil, own and false or nil)
      local path = kind == "statusbar" and Theme:Texture("statusbar", own) or style.bgFile
      p, trusted = { source = "file", file = path }, true
      if kind == "background" and style.tintBg then themeTint = true end
    elseif kind == "border" then
      fitted[tex] = nil
      return false -- a border is drawn with ApplyBorder
    else
      local art = own and Theme:ThemeArt() or (not own and Theme:PanelArt())
      if not art then fitted[tex] = nil return false end
      p = asParsed(art)
    end
    s = p.source
  elseif s == "media" then
    local k = Media.TEXTURE_KINDS[kind]
    local path = self:Fetch(k and k.mediatype or "background", p.name)
    if not path then fitted[tex] = nil return false end
    p, s, trusted = { source = "file", file = path }, "file", true
  end
  -- A theme's or media path is registered, so it is drawn as it is; a picture is checked against the client.
  if not trusted and not self:ArtAvailable(p) then fitted[tex] = nil return false end
  local base
  if s == "atlas" then
    tex:SetAtlas(p.atlas)
    if opts and opts.fit and opts.fit ~= "stretch" then
      local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(p.atlas)
      if info and info.leftTexCoord then
        base = rect8(info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord)
      else
        base = { tex:GetTexCoord() }
        if #base ~= 8 then base = nil end
      end
    end
  else
    if opts and opts.tile then
      tex:SetTexture(p.file, "REPEAT", "REPEAT")
      tex:SetHorizTile(true)
      tex:SetVertTile(true)
    else
      tex:SetTexture(p.file)
      if opts and tex.SetHorizTile then tex:SetHorizTile(false) tex:SetVertTile(false) end
    end
    base = (type(p.coords) == "table" and #p.coords == 8) and p.coords or nil
    if base then tex:SetTexCoord(unpack(base)) else tex:SetTexCoord(0, 1, 0, 1) end
    base = base or FULL
  end
  if not opts then return true end
  if opts.color then
    local r, g, b = ns.Util.HexToRGB(opts.color)
    tex:SetVertexColor(r, g, b)
  elseif themeTint then
    local r, g, b = Theme:C("surface1")
    tex:SetVertexColor(r, g, b)
  else
    tex:SetVertexColor(1, 1, 1)
  end
  if opts.alpha then tex:SetAlpha(opts.alpha) end
  if opts.fit then
    local within = opts.within or tex:GetParent()
    local st = { within = within, mode = opts.fit, ratio = self:TextureRatio(p), base = base }
    fitted[tex] = st
    if not areas[within] then
      areas[within] = true
      within:HookScript("OnSizeChanged", function(f)
        for t, state in pairs(fitted) do if state.within == f then place(t, state) end end
      end)
    end
    place(tex, st)
  else
    fitted[tex] = nil
  end
  return true
end

-- Draws a border value on a frame, in a child frame of its own above the frame's textures (made once, drawn again
-- when the frame's size changes, as the game's frames need room for their corners). opts: color (hex; nil: the
-- art's own colors, the theme's border color for the thin line and the theme's tinted border), alpha, size (a media
-- border's edge size, default 16), themeKind (whose frame style the theme's border is, default "panel"), ownTheme
-- (the theme's own border, without the Appearance choice), level (frame levels above the frame, default 1).
-- Returns the room it takes inside the frame: l, t, r, b.
local function hasLayout(name) return NineSliceUtil ~= nil and NineSliceUtil.GetLayout ~= nil and NineSliceUtil.GetLayout(name) ~= nil end

function Media:ApplyBorder(frame, value, opts)
  opts = opts or {}
  local Theme = ns.Theme
  local holder = frame._ksBorder
  if not holder then
    holder = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    holder:SetAllPoints()
    frame._ksBorder = holder
    frame:HookScript("OnSizeChanged", function(f)
      local a = f._ksBorderArgs
      if a then Media:ApplyBorder(f, a.value, a.opts) end
    end)
  end
  frame._ksBorderArgs = { value = value, opts = opts }
  holder:SetFrameLevel(frame:GetFrameLevel() + (opts.level or 1))
  local style = Theme:FrameStyle(opts.themeKind or "panel", nil, opts.ownTheme and false or nil)
  local plan = Media.BorderPlan(value, frame:GetWidth(), frame:GetHeight(), {
    style = style, windows = Theme.WINDOWS, has = hasLayout, size = opts.size,
    fetch = function(name) return self:Fetch("border", name) end,
  })
  local r, g, b = 1, 1, 1
  if opts.color then r, g, b = ns.Util.HexToRGB(opts.color)
  elseif plan.theme then
    if plan.tint then r, g, b = Theme:C("borderSubtle") end -- as the theme's panels; art in its own colors
  elseif plan.mode == "line" then r, g, b = Theme:C("borderStrong") end
  if plan.mode == "layout" then
    if not holder.nine then
      local ok, nine = pcall(CreateFrame, "Frame", nil, holder, "NineSlicePanelTemplate")
      if ok and nine then
        nine:SetAllPoints()
        holder.nine = nine
      end
    end
    local nine = holder.nine
    if nine and (holder.nineLayout == plan.layout or pcall(NineSliceUtil.ApplyLayoutByName, nine, plan.layout)) then
      holder.nineLayout = plan.layout
      if nine.Center then nine.Center:Hide() end
      for _, region in ipairs({ nine:GetRegions() }) do
        if region.SetVertexColor then region:SetVertexColor(r, g, b) end
      end
      nine:Show()
      holder:SetBackdrop(nil)
    else
      plan = { mode = "line", edge = 1, l = 1, t = 1, r = 1, b = 1 }
      r, g, b = Theme:C("borderStrong")
      if opts.color then r, g, b = ns.Util.HexToRGB(opts.color) end
    end
  end
  if plan.mode ~= "layout" and holder.nine then holder.nine:Hide() end
  if plan.mode == "line" then
    local px = ns.Widgets and ns.Widgets.Px(holder, 1) or 1
    holder:SetBackdrop({ edgeFile = Media.WHITE, edgeSize = px })
    holder:SetBackdropBorderColor(r, g, b, 1)
  elseif plan.mode == "edge" then
    holder:SetBackdrop({ edgeFile = plan.file, edgeSize = plan.edge })
    holder:SetBackdropBorderColor(r, g, b, 1)
  elseif plan.mode == "none" then
    holder:SetBackdrop(nil)
  end
  holder:SetShown(plan.mode ~= "none")
  holder:SetAlpha(opts.alpha or 1)
  return plan.l, plan.t, plan.r, plan.b
end

-- Collects the large textures of Blizzard windows that are open now (spellbook, professions, ...), to offer
-- their backgrounds as panel art. Returns a list of art specs with a source label.
local HARVEST_FRAMES = {
  "SpellBookFrame", "PlayerSpellsFrame", "ProfessionsFrame", "TradeSkillFrame", "CraftFrame", "ClassTrainerFrame",
  "QuestFrame", "QuestLogFrame", "QuestMapFrame", "CharacterFrame", "TalentFrame", "PlayerTalentFrame",
  "GossipFrame", "MerchantFrame", "MailFrame", "OpenMailFrame", "ItemTextFrame", "FriendsFrame", "WorldMapFrame",
}

function Media.ArtKey(spec)
  if spec.atlas then return "a:" .. spec.atlas end
  local c = spec.coords or {}
  local parts = {}
  for i = 1, #c do parts[i] = string.format("%.3f", c[i]) end
  return "f:" .. tostring(spec.file) .. ":" .. table.concat(parts, ",")
end

function Media:Harvest(minSize)
  minSize = minSize or 96
  local found, seen = {}, {}
  -- Read-only, and careful about it: asking a region for its size makes the client resolve its layout
  -- right then. Windows built from ScrollBox and layout frames (the modern profession window) lay out
  -- lazily, and forcing it early breaks them. So only regions whose rect is already valid are measured.
  local function settled(region)
    return not region.IsRectValid or region:IsRectValid()
  end
  local function addTexture(region, source)
    if not region:IsShown() or not settled(region) then return end
    local w, h = region:GetWidth(), region:GetHeight()
    if not w or w < minSize or h < minSize then return end
    local spec
    local atlas = region.GetAtlas and region:GetAtlas()
    if atlas and atlas ~= "" then
      spec = { atlas = atlas }
    else
      local file = region:GetTexture()
      if type(file) ~= "number" and type(file) ~= "string" then return end
      if type(file) == "string" and file:lower():find("white8x8") then return end
      spec = { file = file, coords = { region:GetTexCoord() } }
    end
    spec.source, spec.w, spec.h = source, math.floor(w), math.floor(h)
    local key = Media.ArtKey(spec)
    if not seen[key] then
      seen[key] = true
      found[#found + 1] = spec
    end
  end
  local function walk(frame, source, depth)
    if depth > 7 or not frame or not frame.GetRegions then return end
    -- Skip scroll lists entirely (pooled rows, lazy layout); backgrounds sit outside them anyway. Skip map canvases
    -- too (the world map's scroll container, the minimap): their tiles are pieces of a map, not pictures.
    if frame.ScrollTarget or frame.GetDataProvider or (frame.IsRectValid and not frame:IsRectValid()) then return end
    if frame.GetCanvas or frame.GetMapID or frame == rawget(_G, "Minimap") then return end
    for _, region in ipairs({ frame:GetRegions() }) do
      if region.GetObjectType and region:GetObjectType() == "Texture" then addTexture(region, source) end
    end
    for _, child in ipairs({ frame:GetChildren() }) do
      if child:IsShown() then walk(child, source, depth + 1) end
    end
  end
  local names = {}
  for _, n in ipairs(HARVEST_FRAMES) do names[n] = true end
  for n in pairs(UIPanelWindows or {}) do names[n] = true end
  for n in pairs(names) do
    local f = _G[n]
    if type(f) == "table" and f.IsShown and f:IsShown() and not f:IsForbidden() then walk(f, n, 0) end
  end
  table.sort(found, function(a, b) return a.w * a.h > b.w * b.h end)
  return found
end

-- Sounds come from the client (SOUNDKIT), played on the SFX channel.
local SOUNDS = {
  click = { "U_CHAT_SCROLL_BUTTON", "IG_MAINMENU_OPTION" },
  confirm = { "IG_MAINMENU_OPTION_CHECKBOX_ON", "IG_MAINMENU_OPTION" },
  alert = { "UI_BNET_TOAST", "TELL_MESSAGE", "RAID_WARNING" },
}
function Media:Play(kind)
  if not SOUNDKIT then return end
  for _, key in ipairs(SOUNDS[kind] or {}) do
    if SOUNDKIT[key] then
      PlaySound(SOUNDKIT[key], "SFX")
      return
    end
  end
end

-- The files in Keystone\Media\Bars (keep in step with Keystone/tools/bars.py).
Media.BAR_TEXTURES = { "Soft", "Satin", "Gloss", "Bevel", "Tube", "Inset", "Lined", "Brushed", "Ticks", "Stripes" }

function Media:Init()
  self:Register("statusbar", "Keystone Flat", self.WHITE)
  -- Keystone's own bar textures (grey, tinted by the bar's color), drawn by Keystone/tools/bars.py.
  for _, name in ipairs(Media.BAR_TEXTURES) do
    self:Register("statusbar", "Keystone " .. name, "Interface\\AddOns\\Keystone\\Media\\Bars\\" .. name .. ".tga")
  end
  self:Register("background", "Keystone Solid", self.WHITE)
  self:Register("border", "Keystone 1px", self.WHITE)
  -- Built-in art the themes use, under the names LibSharedMedia gives them. Registered here too so the
  -- themes still work if another addon ships an older LibSharedMedia without these entries.
  self:Register("background", "Solid", self.WHITE)
  self:Register("background", "Blizzard Dialog Background", "Interface\\DialogFrame\\UI-DialogBox-Background")
  self:Register("background", "Blizzard Dialog Background Dark", "Interface\\DialogFrame\\UI-DialogBox-Background-Dark")
  self:Register("background", "Blizzard Tooltip", "Interface\\Tooltips\\UI-Tooltip-Background")
  self:Register("border", "Blizzard Dialog", "Interface\\DialogFrame\\UI-DialogBox-Border")
  self:Register("border", "Blizzard Tooltip", "Interface\\Tooltips\\UI-Tooltip-Border")
  self:Register("statusbar", "Blizzard", "Interface\\TargetingFrame\\UI-StatusBar")
end
