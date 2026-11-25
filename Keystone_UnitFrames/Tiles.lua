-- Keystone unit frames: the Tiles look and where every frame's icons and cast bar go (UNITFRAMES §7).
--
-- Tiles: a frame is a row of bordered tiles whose borders meet (Model.TilesGeometry): the name tile over the bars
-- tile, the portrait beside them, the level in its own tile outside, each with the tooltip border, a dark
-- background and a soft light band across its top. The frame's size comes from its style, so its panel is sized
-- by the plugin (the panel's size() and onSized()).
--
-- Icons (class, faction, combat and resting, leader, raid marker, combo points) go to one of eight places around
-- the frame or the layout's own place; the cast bar sits on the name tile (hiding the name while casting), below
-- or above the frame, or in its own panel.
local _, U = ...
local Model, P = U.Model, U.Plugin
local K = LibStub("Keystone-1.0")

local isSecret = issecretvalue or function() return false end
local TILE_EDGE = "Interface\\Tooltips\\UI-Tooltip-Border"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local TILE_KEYS = { "faction", "level", "class", "portrait", "name", "stats" }
-- Square class icons (the character creation ones), cropped inside their tile; the faction badge fills the top
-- left of its texture.
local CLASS_SQUARES = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
local NAME_PAD = 7

local function hexRGB(hex) return K:Internals().Util.HexToRGB(hex) end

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

-- The panel's size in the Tiles look (nil in the others: the panel's own size).
function P:FrameSize(def)
  local b = self.buttons[def.id]
  if not b or self:Opt(def, "look") ~= "tiles" then return nil end
  local g = self:TilesGeometry(b)
  return g.total.w, g.total.h
end

-- The mover's grip was let go: the new width becomes the frame's bars width (its own if it has one, else its
-- kind's, as "All frames" would).
function P:FrameSized(def, w)
  local b = self.buttons[def.id]
  if not b or self:Opt(def, "look") ~= "tiles" then return end
  local g = self:TilesGeometry(b)
  local width = math.max(70, math.min(320, math.floor(w - (g.total.w - g.name.w) + 0.5)))
  local scope, kind = Model.ScopeOf(def), Model.KindOf(def)
  local store = K:Internals().Storage:SettingsStore("unit.frames", "profile")
  local own = not def.party and Model.OwnKey(scope, "width")
  if own and store[own] ~= nil then self.ctx:Set(own, width) else self.ctx:Set(Model.KindKey(kind, "width"), width) end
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
      b.cls:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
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

-- Icons ----------------------------------------------------------------------------------------------------------
-- Each icon's region on the frame, its size for an icon size s, and its place setting.
local ICONS = {
  { key = "class", field = "cls", pos = "posClass", size = function(s) return s, s end },
  { key = "faction", field = "faction", pos = "posFaction", size = function(s) return s * 1.25, s * 1.25 end },
  { key = "state", field = "state", pos = "posState", size = function(s) return s, s end },
  { key = "leader", field = "leader", pos = "posLeader", size = function(s) return s * 0.75, s * 0.75 end },
  { key = "role", field = "role", pos = "posRole", size = function(s) return s * 0.8, s * 0.8 end },
  { key = "raid", field = "raid", pos = "posRaid", size = function(s) return s * 0.9, s * 0.9 end },
  { key = "combo", field = "pips", pos = "posCombo", size = function(s) return math.max(40, s * 3.4), math.max(4, s * 0.3) end },
}

-- Puts the frame's icons in their places. tiles: the Tiles geometry (every icon placed); otherwise only icons
-- moved to a chosen place move, the rest stay where the look puts them.
function P:PlaceIcons(b, g, tiles)
  local def = b.def
  local s = self:Opt(def, "iconSize")
  local groups, order = {}, {}
  b.clsInName, b.roleInName = nil, nil
  for _, ic in ipairs(ICONS) do
    local region = b[ic.field]
    if region then
      local spot = self:Opt(def, ic.pos) or "default"
      if spot == "default" then
        if tiles then spot = Model.DefaultSpot(ic.key, g)
        elseif ic.key == "class" then spot = "bl"
        elseif ic.key == "role" then spot = "tr" end
      end
      if spot then
        if not groups[spot] then groups[spot] = {} order[#order + 1] = spot end
        local list = groups[spot]
        list[#list + 1] = { ic = ic, region = region }
      end
    end
  end
  local function put(region, x, y, w, h)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", b, "TOPLEFT", x, -y)
    region:SetSize(math.max(1, w), math.max(1, h))
  end
  for _, spot in ipairs(order) do
    local list = groups[spot]
    if spot == "slot" then
      -- Inside its tile in the outer column, as large as the tile allows.
      for _, it in ipairs(list) do
        local r = g.slots[it.ic.key]
        local sz = math.max(4, math.min(r.w, r.h) - 8)
        put(it.region, r.x + (r.w - sz) / 2, r.y + (r.h - sz) / 2 - 1, sz, sz)
      end
    elseif spot == "nameRight" then
      -- In the name tile at its right end (before a level shown on the name there).
      local sz = math.min(s * 0.8, g.nameH - 8)
      local nr = g.name
      local right = nr.x + nr.w - 5
      if b.level and b.level:IsShown() and self:TilesLevel(def) == "name" and g.side ~= "RIGHT" then right = right - 30 end
      for _, it in ipairs(list) do put(it.region, right - sz, (nr.h - 2) / 2 - sz / 2, sz, sz) end
      b.roleInName = { x = right - sz - 4 }
    elseif spot == "inName" then
      local sz = math.min(s, g.nameH - 8)
      local nr = g.name
      for _, it in ipairs(list) do
        local x = g.side == "RIGHT" and (nr.x + nr.w - sz - 5) or (nr.x + 5)
        put(it.region, x, (nr.h - 2) / 2 - sz / 2, sz, sz)
      end
      b.clsInName = sz + 4
    else
      local sizes = {}
      for i, it in ipairs(list) do
        local w, h = it.ic.size(s)
        sizes[i] = { w, h }
      end
      local core = g.core or { x = 0, y = 0, w = b:GetWidth(), h = b:GetHeight() }
      local pts = Model.SpotLayout(spot, core, sizes)
      for i, it in ipairs(list) do put(it.region, pts[i].x, pts[i].y, sizes[i][1], sizes[i][2]) end
    end
  end
  if b.pips then self:LayoutPips(b) end
  self:PlaceName(b)
end

-- The five combo pips across the pips frame's width.
function P:LayoutPips(b)
  local width, h = b.pips:GetWidth(), b.pips:GetHeight()
  if not width or width <= 0 then return end
  for i, pip in ipairs(Model.Pips(5, width, 3)) do
    local t = b.pips.list[i]
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", b.pips, "TOPLEFT", pip.x, 0)
    t:SetSize(math.max(2, pip.w), math.max(2, h))
  end
end

-- A class's place in the class icon texture: the circles as they are; the squares cropped inside their frame.
function P:ClassCoords(b, class)
  local c = CLASS_ICON_TCOORDS and class and CLASS_ICON_TCOORDS[class]
  if not c then return nil end
  if not b.clsSquare then return c end
  local l, r, t, bo = c[1], c[2], c[3], c[4]
  local dx, dy = (r - l) * 0.08, (bo - t) * 0.08
  return { l + dx, r - dx, t + dy, bo - dy }
end

-- The class icon: players only.
function P:UpdateClassIcon(b)
  local t = b and b.cls
  if not t then return end
  if b.preview then
    local _, class = UnitClass("player")
    local coords = not isSecret(class) and self:ClassCoords(b, class)
    b.clsClass = coords and class or nil
    if coords and self:Opt(b.def, "classIcon") then t:SetTexCoord(unpack(coords)) t:Show() else t:Hide() end
    self:SyncSlotTiles(b)
    return
  end
  local unit = b.unit
  local isPlayer = UnitIsPlayer(unit)
  local _, class = UnitClass(unit)
  local coords = not isSecret(class) and self:ClassCoords(b, class)
  b.clsClass = coords and class or nil
  if self:Opt(b.def, "classIcon") and not isSecret(isPlayer) and isPlayer and coords then
    t:SetTexCoord(unpack(coords))
    t:Show()
  else
    t:Hide()
  end
  self:SyncSlotTiles(b)
end

-- Cost of your cast ------------------------------------------------------------------------------------------------
-- A second bar on your power bar, filling from the right end of the power fill leftward: as long as the cost
-- (same maximum as the power bar, so the game's hidden numbers still line up). On success it goes (the power drops
-- by itself); cancelled, interrupted or failed, it flashes and fades: the power is coming back.
function P:BuildCostShadow(b)
  local power = b.power
  local c = CreateFrame("StatusBar", nil, power)
  c:SetFrameLevel(power:GetFrameLevel() + 1)
  c:SetReverseFill(true)
  c:SetMinMaxValues(0, 1)
  c:SetValue(0)
  c:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
  -- Where the power will end: a thin bright line on the shadow's left edge.
  c.edge = c:CreateTexture(nil, "OVERLAY", nil, 1)
  c.edge:SetColorTexture(1, 1, 1, 0.9)
  c.edge:SetWidth(1)
  c.edge:SetPoint("TOPRIGHT", c:GetStatusBarTexture(), "TOPLEFT", 1, 0)
  c.edge:SetPoint("BOTTOMRIGHT", c:GetStatusBarTexture(), "BOTTOMLEFT", 1, 0)
  -- The flash on a cancel: the cost lights up, then everything fades out.
  c.flash = c:CreateTexture(nil, "OVERLAY")
  c.flash:SetAllPoints(c:GetStatusBarTexture())
  c.flash:SetColorTexture(1, 1, 1, 0.7)
  c.flash:SetBlendMode("ADD")
  c.flash:Hide()
  local fade = c:CreateAnimationGroup()
  local a = fade:CreateAnimation("Alpha")
  a:SetFromAlpha(1)
  a:SetToAlpha(0)
  a:SetDuration(0.35)
  a:SetSmoothing("OUT")
  fade:SetScript("OnFinished", function() c:Hide() c:SetAlpha(1) c.flash:Hide() end)
  c.fade = fade
  power:SetClipsChildren(true)
  c:Hide()
  b.costShadow = c
end

-- A few lines for /ks report about what the game hands over (readable or hidden), so a test shows why nothing
-- appears; at most a handful a session.
function P:CostTrace(line)
  self.costTraced = (self.costTraced or 0) + 1
  if self.costTraced <= 6 then self.ctx:Log("INFO", "cost " .. line) end
end

local function shown(v)
  if isSecret(v) then return "hidden" end
  return tostring(v)
end

function P:CostStart(guid, spellId)
  local b = self.buttons.player
  local c = b and b.costShadow
  if not c or not self.ctx:Get("costPreview") then return end
  if not b.power:IsShown() then self:CostTrace("skipped: the power bar is hidden") return end
  if isSecret(spellId) or not spellId then self:CostTrace("skipped: spell id " .. shown(spellId)) return end
  local lookup = (C_Spell and C_Spell.GetSpellPowerCost) or GetSpellPowerCost
  if not lookup then self:CostTrace("skipped: the client has no spell cost lookup") return end
  local ok, costs = pcall(lookup, spellId)
  if not ok or isSecret(costs) or type(costs) ~= "table" then
    self:CostTrace(("spell %d: cost list %s"):format(spellId, ok and shown(costs) or "error"))
    return
  end
  -- Only what the game lets addons read.
  local plain, hidden = {}, 0
  for _, entry in ipairs(costs) do
    if type(entry) == "table" and not isSecret(entry.type) and not isSecret(entry.cost) then
      plain[#plain + 1] = { type = entry.type, cost = entry.cost }
    else
      hidden = hidden + 1
    end
  end
  local ptype = UnitPowerType("player")
  if isSecret(ptype) then ptype = nil end
  local cost, ctype = Model.PowerCost(plain, ptype)
  self:CostTrace(("spell %d: %d costs (%d hidden), bar power %s -> %s"):format(spellId, #costs, hidden, shown(ptype),
    cost and (cost .. " of type " .. tostring(ctype)) or "nothing to show"))
  if not cost then return end
  c.fade:Stop()
  c:SetAlpha(1)
  c.flash:Hide()
  local r, g, bl = K:Internals().Util.HexToRGB(self.ctx:Get("costColor"))
  c:SetStatusBarColor(r, g, bl, self.ctx:Get("costAlpha"))
  -- Anchored to the fill as it is now (the bar's texture is set, and may change, after the frame is built).
  local fill = b.power:GetStatusBarTexture()
  c:ClearAllPoints()
  c:SetPoint("TOPRIGHT", fill, "TOPRIGHT")
  c:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
  local width = b.power:GetWidth()
  c:SetWidth(width > 0 and width or 1)
  c:SetMinMaxValues(0, UnitPowerMax("player", ctype)) -- hidden or not: the bar takes it as it is
  c:SetValue(cost)
  c.guid = guid
  c:Show()
end

-- The cast ended: succeeded (the power drops by itself), or not (flash and fade: the power is coming back).
-- A channel that ran its course stops without success: its cost was paid at the start.
function P:CostEnd(guid, succeeded, channelStop)
  local b = self.buttons.player
  local c = b and b.costShadow
  if not c or not c:IsShown() or c.fade:IsPlaying() then return end
  if c.guid and guid and not isSecret(guid) and guid ~= c.guid and not channelStop then return end
  c.guid = nil
  if succeeded or channelStop then
    c:Hide()
    return
  end
  c.flash:Show()
  c.fade:Play()
end

-- Names --------------------------------------------------------------------------------------------------------------
-- The unit's name in the frame's Name setting. A surname the game hides still reaches the text (as it is); only
-- the initial needs to read it, so a hidden one shows whole. Without regional unique names the second value is a
-- realm, not a surname: the first name only.
local uniqueNames
function P:SetName(b, name, surname)
  if uniqueNames == nil then uniqueNames = RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() or false end
  local format = self:Opt(b.def, "nameFormat")
  if format == "first" or not uniqueNames or surname == nil then
    b.name:SetText(name)
    return
  end
  if isSecret(name) or isSecret(surname) then
    b.name:SetFormattedText("%s %s", name, surname)
    return
  end
  b.name:SetText(Model.NameText(format, name, surname))
end

-- Group role --------------------------------------------------------------------------------------------------------
-- The game's role icons: the small ones of the group finder when the client has them, else the older role
-- texture. ROLE_ATLAS: first atlas the client has, per role.
local ROLE_ATLAS = {
  TANK = { "roleicon-tiny-tank", "groupfinder-icon-role-large-tank" },
  HEALER = { "roleicon-tiny-healer", "groupfinder-icon-role-large-heal" },
  DAMAGER = { "roleicon-tiny-dps", "groupfinder-icon-role-large-dps" },
}
local ROLE_TEXTURE = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
local roleArt = {}

-- Shows role (TANK, HEALER, DAMAGER) on the frame's role icon; anything else hides it. Returns whether it shows.
function P:SetRoleIcon(b, role)
  local t = b.role
  if not t then return false end
  local art = roleArt[role]
  if art == nil and ROLE_ATLAS[role] then
    art = false
    for _, name in ipairs(ROLE_ATLAS[role]) do
      if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) then art = { atlas = name } break end
    end
    if not art and GetTexCoordsForRoleSmallCircle then
      local ok, l, r, top, bottom = pcall(GetTexCoordsForRoleSmallCircle, role)
      if ok and l then art = { file = ROLE_TEXTURE, coords = { l, r, top, bottom } } end
    end
    roleArt[role] = art
  end
  if not art or not self:Opt(b.def, "roleIcon") then
    t:Hide()
    self:PlaceName(b)
    return false
  end
  if art.atlas then
    t:SetAtlas(art.atlas)
  else
    t:SetTexture(art.file)
    t:SetTexCoord(unpack(art.coords))
  end
  t:Show()
  self:PlaceName(b)
  return true
end

-- The unit's assigned role, while you're in a group (the game says NONE until a role is picked).
function P:UpdateRole(b)
  if not b or not b.role or b.preview then return end
  local role
  if IsInGroup() and UnitGroupRolesAssigned then
    local ok, r = pcall(UnitGroupRolesAssigned, b.unit)
    if ok and not isSecret(r) then role = r end
  end
  self:SetRoleIcon(b, role)
end

-- Cast bar placement ----------------------------------------------------------------------------------------------
-- On the name tile (while casting the name hides), below or above the frame, or in its own panel (as before).
function P:PlaceCast(id)
  local cb, b = self.casts[id], self.buttons[id]
  if not cb or not b then return end
  local def = b.def
  local pos = self:Opt(def, "castPos")
  local g = b.geometry
  local tiles = self:Opt(def, "look") == "tiles"
  if pos == "name" and not tiles then pos = "below" end -- the other looks keep the name on the health bar
  local panelId = Model.CastPanelId(id)
  local panel = self.ctx and K:Internals().Layout.panels[panelId]
  cb.attached = pos ~= "panel" and pos or nil
  if pos == "panel" then
    if panel then
      cb:SetParent(panel.frame)
      cb:ClearAllPoints()
      cb:SetAllPoints(panel.frame)
    end
  else
    cb:SetParent(b.over)
    cb:SetFrameLevel(b.over:GetFrameLevel() + 2)
    cb:ClearAllPoints()
    local core = (g and g.core) or { x = 0, y = 0, w = b:GetWidth(), h = b:GetHeight() }
    local total = (g and g.total) or core
    local h = self:Opt(def, "castH")
    if pos == "name" and g and g.name then
      local nr = g.name
      cb:SetPoint("TOPLEFT", b, "TOPLEFT", nr.x + 4, -(nr.y + 4))
      cb:SetSize(nr.w - 8, math.max(6, nr.h - 8))
    else
      -- Tiles: room for the tile's border around the bar.
      if tiles then h = h + 8 end
      if pos == "above" then
        cb:SetPoint("TOPLEFT", b, "TOPLEFT", core.x, h + 4)
      else
        cb:SetPoint("TOPLEFT", b, "TOPLEFT", core.x, -(total.h + 3))
      end
      cb:SetSize(core.w, h)
    end
  end
  if not cb.coverHooked then
    cb.coverHooked = true
    cb:HookScript("OnShow", function() P:CoverName(cb) end)
    cb:HookScript("OnHide", function() P:CoverName(cb) end)
  end
  self:LayoutCast(cb)
  self:CoverName(cb)
end

-- The cast bar's colors (casting, channelling, can't be interrupted): the frame's own or for all frames.
function P:CastColor(cb, key)
  local r, g, bl = hexRGB(self:Opt(cb.def, key))
  cb.holder:SetColor(r, g, bl)
end

-- Tiles: on the name tile the cast bar has no frame of its own (the tile is its border): the icon and a fill on a
-- dark track inside it. Below, above or in its own panel it is a tile like the others, with the icon and the fill
-- inside its border. Never the bar art some themes give bars (it can't fit a bar this small).
function P:CastTiles(cb, look, h, showIcon)
  local tiles = look == "tiles"
  if cb.tile then cb.tile:SetShown(tiles and cb.attached ~= "name") end
  if cb.track then cb.track:SetShown(tiles) end
  if not tiles then return end
  if not cb.track then
    cb.track = cb.holder:CreateTexture(nil, "BACKGROUND", nil, -2)
    cb.track:SetAllPoints(cb.holder)
  end
  cb.track:SetColorTexture(0.08, 0.08, 0.09, 0.9)
  cb.track:Show()
  local inset = 0
  if cb.attached ~= "name" then
    if not cb.tile then
      cb.tile = CreateFrame("Frame", nil, cb, "BackdropTemplate")
      cb.tile:SetFrameLevel(math.max(0, cb:GetFrameLevel() - 1))
      cb.tile.band = cb.tile:CreateTexture(nil, "BACKGROUND", nil, 7)
      cb.tile.band:SetTexture("Interface\\Buttons\\WHITE8X8")
    end
    local w = cb:GetWidth() or 0
    styleTile(cb.tile, { x = 0, y = 0, w = w, h = h }, cb.def)
    inset = math.max(3, math.floor(math.min(12, h / 2) / 4 + 0.5) + 2)
  end
  local inner = math.max(1, h - inset * 2)
  cb.icon:ClearAllPoints()
  cb.icon:SetPoint("LEFT", cb, "LEFT", inset, 0)
  cb.icon:SetSize(inner, inner)
  cb.holder:ClearAllPoints()
  cb.holder:SetPoint("TOPLEFT", cb, "TOPLEFT", inset + (showIcon and (inner + 2) or 0), -inset)
  cb.holder:SetPoint("BOTTOMRIGHT", cb, "BOTTOMRIGHT", -inset, inset)
end

-- While a cast covers the name tile, the name (and a level on it, and the tapped tag) step aside.
function P:CoverName(cb)
  local b = cb and self.buttons[cb.def.id]
  if not b then return end
  local covered = cb.attached == "name" and cb:IsShown()
  local a = covered and 0 or 1
  b.name:SetAlpha(a)
  b.tag:SetAlpha(a)
  if b.level and self:TilesLevel(b.def) == "name" then b.level:SetAlpha(a) end
end

-- Mover and sizes ------------------------------------------------------------------------------------------------
-- Every frame panel takes its size from the frame's style again (after a size or look change). Out of combat.
function P:RefitAll()
  local ctx = self.ctx
  ctx:Secure(function()
    for _, def in ipairs(Model.FRAMES) do
      if P.made[Model.PanelId(def.id)] then ctx:RefitPanel(Model.PanelId(def.id)) end
    end
    if P.made[Model.PARTY_PANEL] then
      ctx:RefitPanel(Model.PARTY_PANEL)
      P:LayoutParty()
    end
    for _, def in ipairs(Model.FRAMES) do
      if def.cast then P:PlaceCast(def.id) end
    end
  end)
end

-- Keystone's mover, from the settings page's button.
function P:OpenMover()
  local Layout = K:Internals().Layout
  if Layout and not Layout.moving then Layout:SetMoverMode(true) end
  self.ctx:Feedback("toast", { text = "Click a frame for its settings", sub = "Sizes, layout, icons and cast bar", kind = "info", priority = "low" })
end

-- Party in the Tiles look ----------------------------------------------------------------------------------------
-- Members at their style's size, their targets to the right and their pets under them (Model.PartyTiles); the
-- panel takes the size of them all.
function P:PartyTilesOn()
  return self:Opt(Model.PARTY_BY_ID.party1, "look") == "tiles"
end

local function totalOf(self, b)
  if not b then return nil end
  local g = self:TilesGeometry(b)
  return { g.total.w, g.total.h }
end

function P:PartyParts()
  local ctx = self.ctx
  local member = totalOf(self, self.buttons.party1)
  if not member then return nil end
  local target = ctx:Get("partyTargets") and totalOf(self, self.buttons.party1target) or nil
  local pet = ctx:Get("partyPets") and totalOf(self, self.buttons.partypet1) or nil
  local n = #Model.PartyIds(ctx:Get("partySelf"))
  local slots, W, H = Model.PartyTiles(n, ctx:Get("partyLayout"), ctx:Get("partySpacing"), member, target, pet)
  return slots, W, H, member, target
end

function P:PartySize()
  if not self.buttons or not self:PartyTilesOn() then return nil end
  local slots, W, H = self:PartyParts()
  if slots then return W, H end
end

function P:LayoutPartyTiles(ids)
  local slots = self:PartyParts()
  if not slots then return end
  local holder = self.partyHolder
  local function place(f, r)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", holder, "TOPLEFT", r.x, -r.y)
    f:SetSize(r.w, r.h)
  end
  for i, id in ipairs(ids) do
    local b, s = self.buttons[id], slots[i]
    if b and s then
      place(b, s.member)
      place(b.cell, s)
      if not b.def.self then
        local pet, target = self.buttons["partypet" .. b.def.index], self.buttons[id .. "target"]
        if pet and s.pet then place(pet, s.pet) end
        if target and s.target then place(target, s.target) end
      end
    end
  end
  for _, a in pairs(self.partyAuras) do self:ConfigurePartyDebuffs(a) end
end

-- The party panel's grip: the new width becomes the members' bars width.
function P:PartySized(w)
  if not self:PartyTilesOn() then return end
  local slots, _, _, member, target = self:PartyParts()
  local b = self.buttons.party1
  if not slots or not b then return end
  local ctx = self.ctx
  local n = #slots
  local slotW = w
  if ctx:Get("partyLayout") == "horizontal" then slotW = (w - (n - 1) * ctx:Get("partySpacing")) / n end
  local memberW = slotW - (target and (4 + target[1]) or 0)
  local g = self:TilesGeometry(b)
  local width = math.max(70, math.min(320, math.floor(memberW - (g.total.w - g.name.w) + 0.5)))
  ctx:Set(Model.KindKey("party", "width"), width)
end
