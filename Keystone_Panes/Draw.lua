-- Keystone_Panes: drawing a pane's layers, bottom to top. Each layer is a frame of its own on the pane's panel frame,
-- two frame levels above the one below it (its art, then its border): a background (a texture inside its border, at
-- its margin), a picture (a texture or a world map's tiles in its box, cut at the box's edges) or the corner pieces.
-- Textures and borders are the host's (Media:ApplyArt, Media:ApplyBorder), so every texture value the art browser
-- picks draws here as it does everywhere, a picture keeping its shape (Media.FitGeometry).
-- Nothing takes the mouse: a pane is a background, and the mover's box is the host's.
local _, N = ...
local Model = N.Model
local Draw = {}
N.Draw = Draw

-- A pane's drawing state, made once for its panel frame and kept on it (a pane deleted and drawn again reuses it).
function Draw.Make(frame)
  if frame._pane then return frame._pane end
  local o = { frame = frame, layers = {}, level = frame:GetFrameLevel() }
  frame._pane = o
  return o
end

-- Layer i's levels: the frame and its parts at the layer's, its border (Media:ApplyBorder's frame) one above.
local function levelOf(o, i, L)
  local level = o.level + Model.LayerLevel(i)
  L:SetFrameLevel(level)
  L.inner:SetFrameLevel(level)
  L.box:SetFrameLevel(level)
  L.canvas:SetFrameLevel(level)
  if L._ksBorder then L._ksBorder:SetFrameLevel(level + 1) end
end

-- Layer i's frames, made when first needed: the frame (at the layer's margin), its texture and the area inside its
-- border (a background), a picture's box with a canvas the box cuts, map tiles, and the two corner pieces.
local function layerFrame(o, i)
  local L = o.layers[i]
  if L then return L end
  L = CreateFrame("Frame", nil, o.frame)
  L.inner = CreateFrame("Frame", nil, L)
  L.tex = L:CreateTexture(nil, "BACKGROUND")
  L.box = CreateFrame("Frame", nil, L)
  if L.box.SetClipsChildren then L.box:SetClipsChildren(true) end
  L.canvas = CreateFrame("Frame", nil, L.box)
  L.canvas:SetAllPoints()
  L.pic = L.canvas:CreateTexture(nil, "ARTWORK")
  L.tiles = {}
  L.pieces = { L:CreateTexture(nil, "ARTWORK"), L:CreateTexture(nil, "ARTWORK") }
  o.layers[i] = L
  levelOf(o, i, L)
  return L
end

-- The pane's place in the stacking order (Model.Levels): its layers above it.
function Draw.SetLevel(o, level)
  o.level = level
  for i, L in ipairs(o.layers) do levelOf(o, i, L) end
end

local function inset(f, parent, l, t, r, b)
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", parent, "TOPLEFT", l, -t)
  f:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -r, b)
end

local function hideTiles(L, from)
  for i = from or 1, #L.tiles do L.tiles[i]:Hide() end
end

-- Takes a layer's border away (a picture or corners layer reusing a frame a background had).
local function noBorder(L, env)
  if L._ksBorder then env.media:ApplyBorder(L, ":none") end
end

-- Backgrounds --------------------------------------------------------------------------------------------------------
-- A background's texture in the area inside its border: the theme's panel background (its art, else its tiled or
-- tinted texture, as the host's panels draw it), a Media texture (tiled, as backgrounds are made to be), or a picture
-- covering the area in its own shape. False when there is nothing to draw (Off, or art this client lacks: nothing
-- is drawn in its place).
function Draw.Background(tex, value, color, alpha, area, env)
  local media = env.media
  local p = media.ParseTexture(value)
  if not p or p.source == "none" then return false end
  tex:ClearAllPoints()
  tex:SetAllPoints(area)
  if p.source == "theme" then
    local art = env.theme:PanelArt()
    if art and media:ApplyArt(tex, art, { color = color, alpha = alpha, fit = "cover", within = area }) then return true end
    local style = env.theme:FrameStyle("panel")
    return media:ApplyArt(tex, nil, { kind = "background", color = color, alpha = alpha, tile = style.tile and true or nil })
  end
  if p.source == "media" then
    return media:ApplyArt(tex, value, { kind = "background", color = color, alpha = alpha, tile = true })
  end
  return media:ApplyArt(tex, value, { kind = "background", color = color, alpha = alpha, fit = "cover", within = area })
end

function Draw.bg(L, layer, w, h, env, f)
  local V = function(k) return Model.Value(layer, k) end
  L.box:Hide()
  L.pieces[1]:Hide()
  L.pieces[2]:Hide()
  local m = V("bgMargin")
  if not Model.Inset(w, h, m) then return false end
  inset(L, f, m, m, m, m)
  local l, t, r, b = env.media:ApplyBorder(L, layer.bgBorder, { color = layer.bgBorderColor, alpha = V("bgBorderAlpha"),
    size = V("bgBorderSize") })
  inset(L.inner, L, l, t, r, b)
  L.tex:SetShown(Draw.Background(L.tex, layer.bgTexture, layer.bgColor, V("bgAlpha"), L.inner, env) and true or false)
  return true
end

-- Pictures ------------------------------------------------------------------------------------------------------------
local function tile(L, i)
  local t = L.tiles[i]
  if not t then
    t = L.canvas:CreateTexture(nil, "ARTWORK")
    L.tiles[i] = t
  end
  return t
end

-- A world map's tiles over the whole map's rect in the box (Model.FullRect): with Cover it runs past the box, which
-- cuts it.
local function drawMap(L, map, box, mode, env)
  local g = env.media.FitGeometry(box.w, box.h, map.width / map.height, mode)
  local full = Model.FullRect(g)
  local used = 0
  for _, piece in ipairs(Model.MapTiles(map, full.x, full.y, full.w, full.h)) do
    local file = map.files[piece.index]
    if file then
      used = used + 1
      local t = tile(L, used)
      t:SetTexture(file)
      t:SetTexCoord(0, piece.u, 0, piece.v)
      t:SetVertexColor(1, 1, 1, 1)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", L.canvas, "TOPLEFT", piece.x, -piece.y)
      t:SetSize(math.max(1, piece.w), math.max(1, piece.h))
      t:Show()
    end
  end
  hideTiles(L, used + 1)
  return used > 0
end

function Draw.pic(L, layer, w, h, env, f)
  local V = function(k) return Model.Value(layer, k) end
  noBorder(L, env)
  L.tex:Hide()
  L.pieces[1]:Hide()
  L.pieces[2]:Hide()
  local m = V("picMargin")
  local area = Model.Inset(w, h, m)
  if not area then return false end
  inset(L, f, m, m, m, m)
  local mode = Model.PictureFit(layer)
  local media = env.media
  local map, value, ratio
  if Model.IsMap(layer) then
    local shows = V("picShows")
    local id = shows == "zone" and env.zoneMap() or tonumber(shows)
    map = id and media:MapArt(id)
    if not map then return false end
    ratio = map.width / map.height
  else
    value = layer.picTexture
    if not value then return false end
    ratio = media:TextureRatio(value)
  end
  local box = Model.PictureBox(area.w, area.h, V("picPlace"), V("picSize"), ratio, mode)
  L.box:ClearAllPoints()
  L.box:SetPoint("TOPLEFT", L, "TOPLEFT", box.x, -box.y)
  L.box:SetSize(math.max(1, box.w), math.max(1, box.h))
  L.box:SetAlpha(math.max(0, math.min(1, V("picAlpha"))))
  L.box:Show()
  if map then
    L.pic:Hide()
    return drawMap(L, map, box, mode, env)
  end
  hideTiles(L)
  local ok = media:ApplyArt(L.pic, value, { kind = "background", alpha = 1, fit = mode, within = L.canvas })
  L.pic:SetShown(ok and true or false)
  return ok
end

-- Corners --------------------------------------------------------------------------------------------------------------
function Draw.corners(L, layer, w, h, env, f)
  local V = function(k) return Model.Value(layer, k) end
  noBorder(L, env)
  L.tex:Hide()
  L.box:Hide()
  L:ClearAllPoints()
  L:SetAllPoints(f)
  local media = env.media
  local pair
  for _, c in ipairs(media.COSMETIC_ART or {}) do if c.key == V("cnPair") then pair = c.pair end end
  local left, right = pair and pair[1], pair and pair[2]
  if not (left and right and media:ArtAvailable(left) and media:ArtAvailable(right)) then
    L.pieces[1]:Hide()
    L.pieces[2]:Hide()
    return false
  end
  local bl, br = Model.CornerBoxes(w, h, V("cnSize"), media:TextureRatio(left), media:TextureRatio(right), V("cnPlace"))
  local alpha = math.max(0, math.min(1, V("cnAlpha")))
  for i, spec in ipairs({ left, right }) do
    local t, b = L.pieces[i], i == 1 and bl or br
    media:ApplyArt(t, spec, { alpha = alpha })
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", f, "TOPLEFT", b.x, -b.y)
    t:SetSize(math.max(1, b.w), math.max(1, b.h))
    t:Show()
  end
  return true
end

-- The pane ---------------------------------------------------------------------------------------------------------
-- layers: the pane's list, bottom to top. env: theme, media, zoneMap() -> map id. A hidden layer, or one its margin
-- leaves no room for, is left out.
function Draw.Pane(o, layers, env)
  local f = o.frame
  local w, h = f:GetWidth(), f:GetHeight()
  if not w or w <= 0 or not h or h <= 0 then return end
  for i, layer in ipairs(layers) do
    local L = layerFrame(o, i)
    local drawn = false
    local fn = not layer.hide and Draw[layer.kind]
    if fn then drawn = fn(L, layer, w, h, env, f) end
    L:SetShown(drawn and true or false)
  end
  for i = #layers + 1, #o.layers do o.layers[i]:Hide() end
end
