-- Keystone_Panes: the pure part (no frames, no game calls), so the specs can cover it offline: the list of panes and
-- their stacking order, drawn rects and duplicates, a pane's layers (the list, its edits, its check), the looks as
-- layer presets, and the layers' geometry (margins, a picture's box in its fit mode, map tiles, corner pieces).
local _, N = ...
local Model = {}
N.Model = Model

Model.MAX = 32         -- panes per profile (each has its own settings, made when the plugin loads)
Model.MAX_LAYERS = 8   -- layers per pane
Model.BASE = 2         -- frame level of the bottom pane
Model.STEP = 2 * Model.MAX_LAYERS + 2 -- frame levels per pane: two per layer (its art, its border), and spares
Model.MIN_AREA = 8     -- a layer whose margin leaves less than this either way is left out

function Model.Id(n) return "panes." .. n end
function Model.Key(n, field) return "p" .. n .. "_" .. field end
function Model.Prefix(n) return "p" .. n .. "_" end

-- "p3_layers" -> 3, "layers"; nil for a key that isn't a pane's.
function Model.SplitKey(key)
  local n, field = tostring(key):match("^p(%d+)_(.+)$")
  return tonumber(n), field
end

-- The list of panes ------------------------------------------------------------------------------------------------
-- Stored as one hidden setting, the pane numbers bottom to top ("1 4 2"): which panes there are and how they stack.
function Model.ParseList(text, max)
  max = max or Model.MAX
  local out, seen = {}, {}
  for word in tostring(text or ""):gmatch("%S+") do
    local n = tonumber(word)
    if n and n == math.floor(n) and n >= 1 and n <= max and not seen[n] then
      seen[n] = true
      out[#out + 1] = n
    end
  end
  return out
end

function Model.ValidList(text, max)
  max = max or Model.MAX
  local seen = {}
  for word in tostring(text or ""):gmatch("%S+") do
    local n = tonumber(word)
    if not n or n ~= math.floor(n) or n < 1 or n > max then return false, "'" .. word .. "' is not a pane number" end
    if seen[n] then return false, "pane " .. n .. " is listed twice" end
    seen[n] = true
  end
  return true
end

function Model.FormatList(list) return table.concat(list, " ") end

function Model.IndexOf(list, n)
  for i, v in ipairs(list) do if v == n then return i end end
  return nil
end

-- The lowest pane number not in use, or nil when all are.
function Model.FreeSlot(list, max)
  max = max or Model.MAX
  local used = {}
  for _, n in ipairs(list) do used[n] = true end
  for n = 1, max do if not used[n] then return n end end
  return nil
end

local function copy(list)
  local out = {}
  for i, v in ipairs(list) do out[i] = v end
  return out
end

-- A new pane goes on top; at: the place it had (Undo of a delete puts it back there).
function Model.With(list, n, at)
  local out = Model.Without(list, n)
  at = at and math.max(1, math.min(at, #out + 1)) or #out + 1
  table.insert(out, at, n)
  return out
end

function Model.Without(list, n)
  local out = {}
  for _, v in ipairs(list) do if v ~= n then out[#out + 1] = v end end
  return out
end

-- dir 1 brings a pane forward (drawn over the next one up), -1 sends it back. A new list; unchanged at the ends.
function Model.Move(list, n, dir)
  local out = copy(list)
  local i = Model.IndexOf(out, n)
  local j = i and i + dir
  if not i or j < 1 or j > #out then return out end
  out[i], out[j] = out[j], out[i]
  return out
end

function Model.CanMove(list, n, dir)
  local i = Model.IndexOf(list, n)
  return i ~= nil and i + dir >= 1 and i + dir <= #list
end

-- Frame level of each pane, bottom to top: { [n] = level }.
function Model.Levels(list, base, step)
  base, step = base or Model.BASE, step or Model.STEP
  local out = {}
  for i, n in ipairs(list) do out[n] = base + (i - 1) * step end
  return out
end

-- The frame level of a pane's layer i (bottom 1) above the pane's own; its border takes the next one.
function Model.LayerLevel(i) return 2 * (i - 1) + 1 end

-- Rects ------------------------------------------------------------------------------------------------------------
-- A rect is { l, r, t, b } in UIParent units, y up. A pane keeps where it was drawn as text, "left,bottom,width,height"
-- in whole units: its default place (right-click in the mover goes back there).
function Model.EncodeRect(r)
  local function i(v) return math.floor(v + 0.5) end
  return ("%d,%d,%d,%d"):format(i(r.l), i(r.b), i(r.r - r.l), i(r.t - r.b))
end

function Model.DecodeRect(text)
  local l, b, w, h = tostring(text or ""):match("^%s*(%-?%d+),(%-?%d+),(%d+),(%d+)%s*$")
  l, b, w, h = tonumber(l), tonumber(b), tonumber(w), tonumber(h)
  if not l or w < 1 or h < 1 then return nil end
  return { l = l, b = b, r = l + w, t = b + h }
end

function Model.ValidRect(text)
  if text == nil or text == "" or Model.DecodeRect(text) then return true end
  return false, "expected left,bottom,width,height"
end

-- The panel default for a rect (nil: none, the plugin's own default stands).
function Model.Default(r)
  if not r then return nil end
  return { point = "BOTTOMLEFT", rel = "UIParent", relPoint = "BOTTOMLEFT", x = r.l, y = r.b, w = r.r - r.l, h = r.t - r.b }
end

-- Where a duplicate goes: offset right and down, or the other way along an axis where it would leave the screen
-- (sw x sh), and kept on it.
function Model.DuplicateRect(r, sw, sh, offset)
  offset = offset or 24
  local w, h = r.r - r.l, r.t - r.b
  local l, b = r.l + offset, r.b - offset
  if l + w > sw then l = r.l - offset end
  if b < 0 then b = r.b + offset end
  l = math.max(0, math.min(l, sw - w))
  b = math.max(0, math.min(b, sh - h))
  return { l = l, r = l + w, b = b, t = b + h }
end

-- A centred rect of w x h on a screen sw x sh (a strip's place when it is set free again).
function Model.Centered(sw, sh, w, h)
  local l, b = math.floor((sw - w) / 2), math.floor((sh - h) / 2)
  return { l = l, r = l + w, b = b, t = b + h }
end

-- Edges ------------------------------------------------------------------------------------------------------------
-- "Screen edge": a strip along one, or Off (where it was drawn), last as every Off is.
Model.EDGES = {
  { value = "TOP", text = "Top" },
  { value = "BOTTOM", text = "Bottom" },
  { value = "LEFT", text = "Left" },
  { value = "RIGHT", text = "Right" },
  { value = "free", text = "Off" },
}
-- How thick a new strip is along each edge.
Model.STRIP = { TOP = 96, BOTTOM = 96, LEFT = 220, RIGHT = 220 }

-- Layers -----------------------------------------------------------------------------------------------------------
-- A pane is a stack of layers, bottom to top, kept in one setting as a list of tables: { kind = "bg" | "pic" |
-- "corners", hide = true (left out of the drawing), and the layer's values by the keys of the plugin's hidden layer
-- options }, so each value is checked as that option checks it. A value left out is the option's default.
--   bg       a background: a texture (theme, Media, game art, a picture from a window, Off) with its tint and
--            opacity, a border (theme edge, Media, the game's frames, a thin line, Off) with its color and
--            opacity, at a margin from the pane's edge (0 fills it; about 12 sits inside a frame). Several nest.
--   pic      a picture: a world map (or the zone you're in) or a texture; fit, cover or stretch; the whole area or
--            a spot on the 3x3 grid at a share of it; a margin; an opacity.
--   corners  the action bar's gryphons or wyverns at the bottom corners, inside the pane or over its corners.
Model.KINDS = {
  { value = "bg", text = "Background", hint = "a texture and a border, at a margin from the pane's edge; several can nest" },
  { value = "pic", text = "Picture", hint = "a world map or a picture, kept in shape" },
  { value = "corners", text = "Corners", hint = "gryphons or wyverns at the bottom corners, as the action bar has" },
}
local KIND = {}
for _, k in ipairs(Model.KINDS) do KIND[k.value] = k end
Model.KIND = KIND

-- Each kind's values, by option key, in the order its settings show them: what it draws first, its opacity right
-- after (as a background's follows its tint), then its fit, place, size and margin (settings review 2026-11-28).
Model.FIELDS = {
  bg = { "bgTexture", "bgColor", "bgAlpha", "bgBorder", "bgBorderColor", "bgBorderAlpha", "bgBorderSize", "bgMargin" },
  pic = { "picShows", "picTexture", "picAlpha", "picFit", "picPlace", "picSize", "picMargin" },
  corners = { "cnPair", "cnPlace", "cnSize", "cnAlpha" },
}

-- What a value left out is (the options' defaults are these). Textures, tints and colors have none: nil is the
-- theme's (a tint: the art's own colors). A picture's fit has none either: Cover for a picture, Fit for a map.
Model.DEFAULTS = {
  bgAlpha = 1, bgBorderAlpha = 1, bgBorderSize = 16, bgMargin = 0,
  picShows = "947", picPlace = "fill", picSize = 40, picMargin = 0, picAlpha = 1,
  cnPair = "gryphons", cnPlace = "inside", cnSize = 96, cnAlpha = 1,
}

-- What a picture layer shows: a texture ("art") or a world map (ids as this client's map uses them; "zone" follows
-- the player). The plugin adds the zones of the two continents when the client lists them.
Model.MAPS = {
  { value = "zone", text = "Map: the zone you're in" },
  { value = "947", text = "Map: Azeroth" },
  { value = "1414", text = "Map: Kalimdor" },
  { value = "1415", text = "Map: Eastern Kingdoms" },
}
Model.ART = "art"

-- Where a picture goes: the 3x3 grid of the host's place pickers (K.Spots, Panes.lua), the middle (FILL) being the
-- whole area.
Model.FILL = "fill"
local SPOTS = { tl = true, t = true, tr = true, l = true, r = true, bl = true, b = true, br = true }
Model.SPOTS = SPOTS

Model.PAIRS = {
  { value = "gryphons", text = "Gryphons" },
  { value = "wyverns", text = "Wyverns" },
}
-- "Corners place": inside the pane's bottom corners, or over them as the action bar's gryphons sit.
Model.CORNER_PLACES = {
  { value = "inside", text = "Inside the bottom corners" },
  { value = "outside", text = "Over the bottom corners" },
}

-- A layer's value as drawn: its own, else the default.
function Model.Value(layer, key)
  local v = layer and layer[key]
  if v == nil then v = Model.DEFAULTS[key] end
  return v
end

function Model.IsMap(layer) return Model.Value(layer, "picShows") ~= Model.ART end

-- A picture's fit: its own, else Cover for a picture and Fit for a map (a map shows all of itself).
function Model.PictureFit(layer)
  local v = layer and layer.picFit
  if v == "fit" or v == "cover" or v == "stretch" then return v end
  return Model.IsMap(layer) and "fit" or "cover"
end

local function copyLayer(layer)
  local out = {}
  for k, v in pairs(layer) do out[k] = v end
  return out
end

function Model.CopyLayers(list)
  local out = {}
  for i, layer in ipairs(type(list) == "table" and list or {}) do out[i] = copyLayer(layer) end
  return out
end

-- A clean copy of a stored or imported list: known kinds only, at most MAX_LAYERS, each value one of its kind's and
-- passing check(key, value) -> ok, value as stored (the host's check against that option; nil: taken as it is).
function Model.CleanLayers(v, check)
  local out = {}
  if type(v) ~= "table" then return out end
  for _, layer in ipairs(v) do
    if #out >= Model.MAX_LAYERS then break end
    local fields = type(layer) == "table" and Model.FIELDS[layer.kind]
    if fields then
      local l = { kind = layer.kind }
      if layer.hide == true then l.hide = true end
      for _, key in ipairs(fields) do
        local x = layer[key]
        if x ~= nil and type(x) ~= "table" then
          local ok, clean = true, x
          if check then ok, clean = check(key, x) end
          if ok and clean ~= nil then l[key] = clean end
        end
      end
      out[#out + 1] = l
    end
  end
  return out
end

-- Edits: each returns a new list (the stored one is never changed in place) and the index of the layer it touched.
-- A new layer of a kind, above layer at (nil: on top). Nil when the pane has MAX_LAYERS already or the kind is
-- unknown.
function Model.AddLayer(list, kind, at)
  if not KIND[kind] then return nil end
  local out = Model.CopyLayers(list)
  if #out >= Model.MAX_LAYERS then return nil end
  local i = at and math.max(1, math.min(at + 1, #out + 1)) or #out + 1
  table.insert(out, i, { kind = kind })
  return out, i
end

function Model.RemoveLayer(list, i)
  local out = Model.CopyLayers(list)
  if not out[i] then return out, nil end
  table.remove(out, i)
  return out, math.max(1, math.min(i, #out))
end

-- dir 1 moves a layer up (drawn over the next one), -1 down. Unchanged at the ends.
function Model.MoveLayer(list, i, dir)
  local out = Model.CopyLayers(list)
  local j = i + dir
  if not out[i] or j < 1 or j > #out then return out, i end
  out[i], out[j] = out[j], out[i]
  return out, j
end

function Model.CanMoveLayer(list, i, dir)
  local n = type(list) == "table" and #list or 0
  return i ~= nil and i >= 1 and i <= n and i + dir >= 1 and i + dir <= n
end

function Model.SetHidden(list, i, hide)
  local out = Model.CopyLayers(list)
  if out[i] then out[i].hide = hide and true or nil end
  return out, i
end

-- One value of layer i (nil: back to the default).
function Model.SetField(list, i, key, value)
  local out = Model.CopyLayers(list)
  if out[i] then out[i][key] = value end
  return out, i
end

-- Looks -------------------------------------------------------------------------------------------------------------
-- A look is a preset: the layers it puts on a pane. A value given as a list is a choice of candidates, the first the
-- client has is used; a look none of whose candidates for a value are there isn't offered. Texture values are the
-- host's (Media.ParseTexture: a LibSharedMedia name, "atlas:<name>", "file:<path>", "layout:<name>", ":line",
-- ":none"). Match theme (no look) is THEME_LAYERS: the theme's background and edge.
Model.THEME_LAYERS = { { kind = "bg" } }

local PARCHMENT = { "atlas:questbg-parchment", "file:Interface\\QuestFrame\\QuestBG" }
local PROFESSIONS = { "atlas:Professions-Background-Overview", "atlas:Professions-background-summarylist" }

-- The shared family first (Blizzard, then Minimal; Match theme is the host's), then the panes' own.
Model.LOOKS = {
  { key = "dialog", label = "Blizzard", hint = "the game's dialog: dark marble in its gold-trimmed frame",
    layers = { { kind = "bg", bgTexture = "Blizzard Dialog Background", bgBorder = "layout:Dialog" } } },
  { key = "minimal", label = "Minimal", hint = "a faint dark fill, no edge",
    layers = { { kind = "bg", bgTexture = "Solid", bgColor = "000000", bgAlpha = 0.35, bgBorder = ":none" } } },
  { key = "parchment", label = "Parchment", hint = "a quest page in the dialog frame",
    layers = { { kind = "bg", bgTexture = PARCHMENT, bgBorder = "layout:Dialog" } } },
  { key = "questlog", label = "Quest log", hint = "the quest log's dark paper in the dialog frame",
    layers = { { kind = "bg", bgTexture = { "atlas:QuestLog-main-background" }, bgBorder = "layout:Dialog" } } },
  { key = "professions", label = "Professions", hint = "the profession window's art in a frame, with a dark inner pane",
    layers = {
      { kind = "bg", bgTexture = PROFESSIONS, bgBorder = "layout:Dialog" },
      { kind = "bg", bgTexture = "Solid", bgColor = "000000", bgAlpha = 0.45, bgBorder = "layout:TooltipDefaultLayout", bgMargin = 12 },
    } },
  { key = "glass", label = "Dark glass", hint = "a see-through dark pane with a thin edge",
    layers = { { kind = "bg", bgTexture = "Solid", bgColor = "000000", bgAlpha = 0.55, bgBorder = ":line" } } },
  { key = "map", label = "Map", hint = "the world map in a frame on dark marble",
    layers = {
      { kind = "bg", bgTexture = "Blizzard Dialog Background Dark", bgBorder = "layout:Dialog" },
      { kind = "bg", bgTexture = "Solid", bgColor = "000000", bgBorder = ":line", bgMargin = 12 },
      { kind = "pic", picShows = { "947" }, picMargin = 13 },
    } },
  { key = "gryphons", label = "Gryphons", hint = "dark marble with the action bar's gryphons over its bottom corners",
    layers = {
      { kind = "bg", bgTexture = "Blizzard Dialog Background Dark", bgBorder = "layout:Dialog" },
      { kind = "corners", cnPair = { "gryphons" }, cnPlace = "outside" },
    } },
}
local LOOK = {}
for _, l in ipairs(Model.LOOKS) do LOOK[l.key] = l end
Model.LOOK = LOOK

-- Whether the client can draw a look: has(key, value) -> bool says whether it has one candidate.
function Model.LookAvailable(look, has)
  local l = type(look) == "table" and look or LOOK[look or ""]
  if not l then return true end
  for _, layer in ipairs(l.layers) do
    for key, v in pairs(layer) do
      if type(v) == "table" then
        local any = false
        for _, c in ipairs(v) do if not has or has(key, c) then any = true break end end
        if not any then return false end
      end
    end
  end
  return true
end

-- The layers a look puts on a pane (nil or unknown: Match theme's), each candidate list resolved to the first the
-- client has (has nil: the first). A new list.
function Model.LookLayers(look, has)
  local l = LOOK[look or ""]
  local out = {}
  for i, layer in ipairs(l and l.layers or Model.THEME_LAYERS) do
    local x = {}
    for key, v in pairs(layer) do
      if type(v) == "table" then
        local pick = v[1]
        if has then
          for _, c in ipairs(v) do if has(key, c) then pick = c break end end
        end
        x[key] = pick
      else
        x[key] = v
      end
    end
    out[i] = x
  end
  return out
end

-- Geometry -----------------------------------------------------------------------------------------------------------
-- The area a layer takes inside a pane pw x ph at a margin from its edges: { x, y, w, h } from the pane's top left
-- (y down); nil when less than MIN_AREA is left either way.
function Model.Inset(pw, ph, margin)
  margin = math.max(0, margin or 0)
  local w, h = (pw or 0) - 2 * margin, (ph or 0) - 2 * margin
  if w < Model.MIN_AREA or h < Model.MIN_AREA then return nil end
  return { x = margin, y = margin, w = w, h = h }
end

-- The box a picture is drawn in, in an area aw x ah: { x, y, w, h } from the area's top left (y down). place: a spot
-- of the 3x3 grid, else the whole area; pct: the box's share of the area each way at a spot. With Fit and a known
-- ratio (the picture's width over height) the box at a spot takes the picture's shape, so it sits flush there.
function Model.PictureBox(aw, ah, place, pct, ratio, mode)
  if not aw or not ah or aw <= 0 or ah <= 0 then return nil end
  if not SPOTS[place] then return { x = 0, y = 0, w = aw, h = ah } end
  local share = math.max(1, math.min(100, pct or 40)) / 100
  local w, h = aw * share, ah * share
  if mode == "fit" and type(ratio) == "number" and ratio > 0 then
    if w / h > ratio then w = h * ratio else h = w / ratio end
  end
  local v, hz = place:sub(1, 1), place:sub(-1)
  local x = (hz == "l" and 0) or (hz == "r" and aw - w) or (aw - w) / 2
  local y = (v == "t" and 0) or (v == "b" and ah - h) or (ah - h) / 2
  return { x = x, y = y, w = w, h = h }
end

-- The whole picture's rect for a fit result g (Media.FitGeometry: the part shown, l, r, t, b, at x, y, w, h): with
-- Cover it reaches past the box, where the box cuts it (a map's tiles are cut by their frame, not their coords).
function Model.FullRect(g)
  local fw = g.w / math.max(1e-6, g.r - g.l)
  local fh = g.h / math.max(1e-6, g.b - g.t)
  return { x = g.x - g.l * fw, y = g.y - g.t * fh, w = fw, h = fh }
end

-- A map's tiles in a box (x, y, w, h; the box has the map's shape): { { index, x, y, w, h, u, v } } with u, v the share
-- of the tile file that is drawn (the last column and row are cut where the map's art ends). map: { width, height,
-- tileWidth, tileHeight } of its art; index: the file's place in the client's row-major list.
function Model.MapTiles(map, x, y, w, h)
  local tw, th = map.tileWidth, map.tileHeight
  local cols, rows = math.ceil(map.width / tw), math.ceil(map.height / th)
  local sx, sy = w / map.width, h / map.height
  local out = {}
  for j = 1, rows do
    local ph = math.min(th, map.height - (j - 1) * th)
    for k = 1, cols do
      local pw = math.min(tw, map.width - (k - 1) * tw)
      if pw > 0 and ph > 0 then
        out[#out + 1] = { index = (j - 1) * cols + k, x = x + (k - 1) * tw * sx, y = y + (j - 1) * th * sy,
          w = pw * sx, h = ph * sy, u = pw / tw, v = ph / th }
      end
    end
  end
  return out
end

-- How much of a corner piece's width sits over the pane when it is over the corners (as the action bar's gryphons).
Model.OVERHANG = 0.3

-- The two corner pieces on a pane pw x ph: size their height, aspectL and aspectR their width over height. Inside:
-- at the two bottom corners, shrunk (keeping their shape) to fit the pane side by side and in height. Outside: beside
-- the bottom corners, OVERHANG of each over the pane. Two boxes { x, y, w, h } from the pane's top left, y down.
function Model.CornerBoxes(pw, ph, size, aspectL, aspectR, where)
  local h = math.max(1, size or 96)
  local wl, wr = h * (aspectL or 1), h * (aspectR or 1)
  if where == "outside" then
    return { x = -wl * (1 - Model.OVERHANG), y = ph - h, w = wl, h = h },
      { x = pw - wr * Model.OVERHANG, y = ph - h, w = wr, h = h }
  end
  local k = math.min(1, ph / h, (wl + wr) > 0 and pw / (wl + wr) or 1)
  wl, wr, h = wl * k, wr * k, h * k
  return { x = 0, y = ph - h, w = wl, h = h }, { x = pw - wr, y = ph - h, w = wr, h = h }
end

-- A layer's name in the list ("Background", "Picture", "Corners") and a short line on what it holds; name(key,
-- value) names a value (a texture's label, a map's), nil leaves it out.
function Model.Describe(layer, name)
  local k = KIND[layer and layer.kind or ""]
  local title = k and k.text or "?"
  local function n(key) return name and name(key, layer[key]) end
  local parts = {}
  local function add(s) if s and s ~= "" then parts[#parts + 1] = s end end
  if layer.kind == "bg" then
    add(n("bgTexture"))
    add(n("bgBorder"))
    local m = Model.Value(layer, "bgMargin")
    if m > 0 then add("margin " .. m) end
  elseif layer.kind == "pic" then
    add(Model.IsMap(layer) and n("picShows") or n("picTexture"))
  elseif layer.kind == "corners" then
    add(n("cnPair"))
  end
  return title, table.concat(parts, ", ")
end
