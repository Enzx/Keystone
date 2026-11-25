-- Keystone unit frames: the Tiles look (UNITFRAMES §7).
--
-- Tiles: a frame is a row of bordered tiles whose borders meet (Model.TilesGeometry): the name tile over the bars
-- tile, the portrait beside them, the level in its own tile outside, each with the tooltip border, a dark
-- background and a soft light band across its top. The frame's size comes from its style, so its panel is sized
-- by the plugin (the panel's size() and onSized()).
local _, U = ...
local Model, P = U.Model, U.Plugin
local K = LibStub("Keystone-1.0")
local CLASS_ICONS = U.Shared.CLASS_ICONS -- the round class icons (Frames.lua)

local TILE_EDGE = "Interface\\Tooltips\\UI-Tooltip-Border"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local TILE_KEYS = { "faction", "level", "class", "portrait", "name", "stats" }
-- Square class icons (the character creation ones), cropped inside their tile; the faction badge fills the top
-- left of its texture.
local CLASS_SQUARES = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
local NAME_PAD = 7

local function hexRGB(hex) return K.HexToRGB(hex) end

-- The tiles of one frame, made the first time it wears them. They sit at the button's own level, under its bars;
-- the portrait moves into its tile while the look is on.
function P:TileFrames(b)
  if b.tileFrames then return b.tileFrames end
  local T = {}
  for _, k in ipairs(TILE_KEYS) do
    local t = CreateFrame("Frame", nil, b, "BackdropTemplate")
    t:SetFrameLevel(b:GetFrameLevel())
    t.band = t:CreateTexture(nil, "BACKGROUND", nil, 7)
    t.band:SetTexture(WHITE)
    t:Hide()
    T[k] = t
  end
  b.tileFrames = T
  return T
end

function P:HideTiles(b)
  if not b.tileFrames then return end
  for _, t in pairs(b.tileFrames) do t:Hide() end
  if b.portrait and b.portrait:GetParent() ~= b then
    b.portrait:SetParent(b)
    b.portraitBg:SetParent(b)
    b.portraitBg:SetDrawLayer("BACKGROUND", 1)
  end
end

-- One tile: the tooltip border (smaller on short tiles, so the corners always fit), the background, the band.
local function styleTile(t, r, def)
  t:ClearAllPoints()
  t:SetPoint("TOPLEFT", t:GetParent(), "TOPLEFT", r.x, -r.y)
  t:SetSize(r.w, r.h)
  local edge = math.max(6, math.min(12, math.floor(math.min(r.w, r.h) / 2)))
  local inset = math.floor(edge / 4 + 0.5)
  t:SetBackdrop({ bgFile = WHITE, edgeFile = TILE_EDGE, edgeSize = edge, insets = { left = inset, right = inset, top = inset, bottom = inset } })
  t:SetBackdropColor(0.015, 0.015, 0.025, P:Opt(def, "bgAlpha"))
  t:SetBackdropBorderColor(hexRGB(P:Opt(def, "tileEdge")))
  local band = t.band
  if P:Opt(def, "tileBand") then
    band:ClearAllPoints()
    band:SetPoint("TOPLEFT", t, "TOPLEFT", inset, -inset)
    band:SetPoint("TOPRIGHT", t, "TOPRIGHT", -inset, -inset)
    band:SetHeight(math.max(2, (r.h - inset * 2) * 0.6))
    if band.SetGradient and CreateColor then
      band:SetGradient("VERTICAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 0.16))
    else
      band:SetVertexColor(1, 1, 1, 0.08)
    end
    band:Show()
  else
    band:Hide()
  end
  t:Show()
end

-- The Tiles geometry of a frame, from its style.
function P:TilesGeometry(b)
  local def = b.def
  local kind = Model.KindOf(def)
  local percent = self:Opt(def, "percent")
  if kind == "small" and percent == "column" then percent = "inbar" end
  local p = b.pieces or self:Pieces(b)
  return Model.TilesGeometry(self:Sizes(def), {
    small = kind == "small", portrait = p.portrait and b.portrait ~= nil,
    slots = self:SideSlots(b), side = self:Side(def), column = percent == "column",
    columnWide = self:Opt(def, "columnText") ~= "percent",
  }), percent
end

-- The side column's tiles, top to bottom: faction, level, class, while the Side column setting is on. Each joins
-- while it is shown and in the layout's own place (the level: "In the side column"), so changing the level only
-- adds or drops its own tile. Reserved by the settings, not by the unit, so the frame doesn't change shape when
-- the target does (an empty tile hides). nil: no column.
function P:SideSlots(b)
  local def = b.def
  if Model.KindOf(def) == "small" or not self:Opt(def, "sideColumn") then return nil end
  local slots = {}
  if b.faction and self:Opt(def, "factionIcon") ~= "off" and (self:Opt(def, "posFaction") or "default") == "default" then
    slots[#slots + 1] = "faction"
  end
  if b.level and self:Opt(def, "level") == "beside" then slots[#slots + 1] = "level" end
  if b.cls and self:Opt(def, "classIcon") and (self:Opt(def, "posClass") or "default") == "default" then
    slots[#slots + 1] = "class"
  end
  if #slots == 0 then return nil end
  return slots
end

-- Where the level goes in Tiles: "In the side column" needs the column; without it, the level goes on the name.
function P:TilesLevel(def)
  local level = self:Opt(def, "level")
  if level == "beside" and not self:Opt(def, "sideColumn") then return "name" end
  return level
end

-- An outer column tile shows only while its icon does.
function P:SyncSlotTiles(b)
  local T, g = b.tileFrames, b.geometry
  if not T or not g or not g.slots or not (b.pieces and b.pieces.tiles) then return end
  if g.slots.faction then T.faction:SetShown(b.faction:IsShown()) end
  if g.slots.class then T.class:SetShown(b.cls:IsShown()) end
end

-- The panel's size when the frame's look sizes the frame (Tiles); nil in the others: the panel's own size.
function P:FrameSize(def)
  local b = self.buttons[def.id]
  if not b then return nil end
  local size = self:LookOf(def).frameSize
  if not size then return nil end
  return size(self, b)
end

Model.LOOK.tiles.frameSize = function(self, b)
  local g = self:TilesGeometry(b)
  return g.total.w, g.total.h
end

-- The mover's grip was let go: the look takes the new width (in the looks that size the frame).
function P:FrameSized(def, w)
  local b = self.buttons[def.id]
  if not b then return end
  local sized = self:LookOf(def).frameSized
  if sized then sized(self, b, w) end
end

-- Tiles: the new width becomes the frame's bars width (its own if it has one, else its kind's, as "All frames"
-- would).
Model.LOOK.tiles.frameSized = function(self, b, w)
  local def = b.def
  local g = self:TilesGeometry(b)
  local width = math.max(70, math.min(320, math.floor(w - (g.total.w - g.name.w) + 0.5)))
  local scope, kind = Model.ScopeOf(def), Model.KindOf(def)
  local own = not def.party and Model.OwnKey(scope, "width")
  if own and self.ctx:GetStored(own) ~= nil then self.ctx:Set(own, width) else self.ctx:Set(Model.KindKey(kind, "width"), width) end
end

function P:LayoutTiles(b, p)
  local def = b.def
  -- The other looks' pieces go first (the round portrait mask comes off before the portrait moves).
  self:LayoutLook(b, {}, p)
  local g, percent = self:TilesGeometry(b)
  b.geometry = g
  local T = self:TileFrames(b)
  for _, k in ipairs(TILE_KEYS) do
    local r = g[k] or (g.slots and g.slots[k])
    if r then styleTile(T[k], r, def) else T[k]:Hide() end
  end
  -- The class icon: square in its tile, round elsewhere.
  if b.cls then
    if g.slots and g.slots.class then
      b.cls:SetTexture(CLASS_SQUARES)
      b.clsSquare = true
    else
      b.cls:SetTexture(CLASS_ICONS)
      b.clsSquare = false
    end
    -- The other texture lays classes out differently: re-apply the class shown now.
    local coords = b.clsClass and self:ClassCoords(b, b.clsClass)
    if coords then b.cls:SetTexCoord(unpack(coords)) end
  end
  local function at(region, point, x, y) region:SetPoint(point, b, "TOPLEFT", x, -y) end

  -- Portrait inside its tile.
  if b.portrait then
    local pr = g.portrait
    b.portrait:SetShown(pr ~= nil)
    b.portraitBg:SetShown(pr ~= nil)
    if pr then
      b.portrait:SetParent(T.portrait)
      b.portraitBg:SetParent(T.portrait)
      b.portraitBg:SetDrawLayer("BACKGROUND", 6)
      b.portrait:SetDrawLayer("ARTWORK")
      local inset = 4
      b.portrait:ClearAllPoints()
      at(b.portrait, "TOPLEFT", pr.x + inset, pr.y + inset)
      b.portrait:SetSize(pr.w - inset * 2, pr.h - inset * 2)
      b.portraitBg:ClearAllPoints()
      b.portraitBg:SetAllPoints(b.portrait)
    end
  end

  -- Bars.
  local hr = g.health
  b.health:ClearAllPoints()
  at(b.health, "TOPLEFT", hr.x, hr.y)
  b.health:SetSize(hr.w, hr.h)
  b.trail:ClearAllPoints()
  b.trail:SetAllPoints(b.health)
  for _, seg in ipairs({ b.heals.mine, b.heals.others, b.absorb }) do seg:SetWidth(hr.w) end
  local mine, others = b.heals.mine, b.heals.others
  mine:ClearAllPoints()
  mine:SetPoint("TOPLEFT", b.health:GetStatusBarTexture(), "TOPRIGHT")
  mine:SetPoint("BOTTOMLEFT", b.health:GetStatusBarTexture(), "BOTTOMRIGHT")
  others:ClearAllPoints()
  others:SetPoint("TOPLEFT", mine:GetStatusBarTexture(), "TOPRIGHT")
  others:SetPoint("BOTTOMLEFT", mine:GetStatusBarTexture(), "BOTTOMRIGHT")
  b.absorb:ClearAllPoints()
  b.absorb:SetPoint("TOPLEFT", others:GetStatusBarTexture(), "TOPRIGHT")
  b.absorb:SetPoint("BOTTOMLEFT", others:GetStatusBarTexture(), "BOTTOMRIGHT")
  b.overAbsorb:ClearAllPoints()
  b.overAbsorb:SetPoint("TOPRIGHT", b.health, "TOPRIGHT", 0, 0)
  b.overAbsorb:SetPoint("BOTTOMRIGHT", b.health, "BOTTOMRIGHT", 0, 0)
  b.overAbsorb:SetWidth(2)
  local pw = g.power
  b.power:ClearAllPoints()
  if pw then
    at(b.power, "TOPLEFT", pw.x, pw.y)
    b.power:SetSize(pw.w, pw.h)
  end
  b.power:SetShown(pw ~= nil)

  -- Texts: the name in its tile, the value in the middle of its bar, the percent in its column.
  local side = g.side
  local nr = g.name
  local midY = nr.y + (nr.h - 2) / 2
  local level = b.level and self:TilesLevel(def) or "off"
  local nameL, nameR = nr.x + NAME_PAD, nr.x + nr.w - NAME_PAD
  if b.level then
    b.level:ClearAllPoints()
    if level == "beside" and g.level then
      at(b.level, "CENTER", g.level.x + g.level.w / 2, g.level.y + (g.level.h - 2) / 2)
    elseif level == "name" then
      if side == "RIGHT" then
        at(b.level, "LEFT", nameL, midY)
        nameL = nameL + 30
      else
        at(b.level, "RIGHT", nameR, midY)
        nameR = nameR - 30
      end
    end
    b.level:SetShown(level ~= "off")
  end
  b.tag:ClearAllPoints()
  if side == "RIGHT" then at(b.tag, "LEFT", nameL, midY) else at(b.tag, "RIGHT", nameR, midY) end
  b.name:ClearAllPoints()
  b.name:SetJustifyH(side == "RIGHT" and "RIGHT" or "LEFT")
  b.nameArea = { l = nameL, r = nameR, y = midY, side = side }
  self:PlaceName(b)
  b.hp:ClearAllPoints()
  b.hp:SetPoint("CENTER", b.health, "CENTER", 0, 0)
  b.hp:SetJustifyH("CENTER")
  b.pct:ClearAllPoints()
  b.ppct:ClearAllPoints()
  local col = g.column
  if col then
    at(b.pct, "RIGHT", col.x + col.w - 2, col.y + col.h / 2)
    if pw and pw.h >= 8 then at(b.ppct, "RIGHT", col.x + col.w - 2, pw.y + pw.h / 2) end
  end
  b.pct:SetShown(col ~= nil and self:Opt(def, "healthText") ~= "none")
  b.ppct:SetShown(col ~= nil and pw ~= nil and pw.h >= 8)
  b.pp:ClearAllPoints()
  if pw then b.pp:SetPoint("CENTER", b.power, "CENTER", 0, 0) end
  b.pp:SetShown(pw ~= nil and pw.h >= 9 and self:Opt(def, "powerText") ~= "none")
  b.tilesPercent = percent

  self:PlaceIcons(b, g, true)
  self:SyncSlotTiles(b)
end
Model.LOOK.tiles.layout = P.LayoutTiles

-- The name between its tile's ends (after the class icon when that sits in the name tile).
function P:PlaceName(b)
  local a = b.nameArea
  if not a then return end
  local l, r = a.l, a.r
  if b.clsInName then
    if a.side == "RIGHT" then r = r - b.clsInName else l = l + b.clsInName end
  end
  -- A role icon at the name tile's right end: the name stops short of it (only while it shows).
  if b.roleInName and b.role and b.role:IsShown() then r = math.min(r, b.roleInName.x) end
  b.name:ClearAllPoints()
  b.name:SetPoint("LEFT", b, "TOPLEFT", l, -a.y)
  b.name:SetPoint("RIGHT", b, "TOPLEFT", r, -a.y)
end

U.Shared.styleTile = styleTile
