-- Keystone unit frames: the faction badge, the combat glow, the class and role icons, where every icon goes,
-- and the frame's tooltip.
--
-- Icons (class, faction, combat and resting, leader, raid marker, combo points) go to one of eight places around
-- the frame or the layout's own place; the cast bar sits on the name tile (hiding the name while casting), below
-- or above the frame, or in its own panel.
local _, U = ...
local Model, P = U.Model, U.Plugin
local isSecret = U.Shared.isSecret
local readable = U.Shared.readable
local truthy = U.Shared.truthy
local active = U.Shared.active
local petHappiness = U.Shared.petHappiness

-- Faction -----------------------------------------------------------------------------------------------------
-- Horde or Alliance on players: always, or only while flagged for PvP (then free-for-all shows its own icon).
-- A hidden PvP flag shows the icon through its alpha.
function P:UpdateFaction(b)
  local f = b and b.faction
  if not f or b.preview then return end
  self:UpdateFactionIcon(b)
  self:SyncSlotTiles(b)
end

-- The badge's file for each name, made once.
local FACTION_FILE = {}
for _, name in ipairs({ "FFA", "Horde", "Alliance" }) do FACTION_FILE[name] = Model.FACTION_TEXTURE .. name end

function P:UpdateFactionIcon(b)
  local f = b.faction
  local mode = self:Opt(b.def, "factionIcon")
  local unit = b.unit
  if mode == "off" or not active(b) or not truthy(UnitIsPlayer(unit)) then f:Hide() return end
  local name
  local ffa = UnitIsPVPFreeForAll and UnitIsPVPFreeForAll(unit)
  local faction = UnitFactionGroup(unit)
  if mode == "pvp" and truthy(ffa) then name = "FFA"
  elseif readable(faction) and (faction == "Horde" or faction == "Alliance") then name = faction end
  if not name then f:Hide() return end
  f:SetTexture(FACTION_FILE[name])
  f:SetAlpha(1)
  if mode == "pvp" and name ~= "FFA" then
    local flagged = UnitIsPVP(unit)
    if isSecret(flagged) then
      f:Show()
      if not pcall(f.SetAlphaFromBoolean, f, flagged, 1, 0) then f:Hide() end
      return
    end
    f:SetShown(flagged and true or false)
    return
  end
  f:Show()
end

-- Combat glow -------------------------------------------------------------------------------------------------
-- A red edge with a soft halo around the frame, breathing slowly while the unit is in combat. The holder takes
-- a hidden combat flag through its alpha; the glow inside it does the breathing. Two shapes ("Combat glow
-- shape"): square (straight edges with gradient strips outside them) and rounded (the game's round-cornered
-- tooltip border, once tight around the frame and once wider and fainter as the halo).
local ROUND_EDGE = "Interface\\Tooltips\\UI-Tooltip-Border"
-- Each round border: how far outside the frame it sits, its edge size and its opacity.
local ROUND_RINGS = { { out = 4, edge = 14, alpha = 0.95 }, { out = 8, edge = 20, alpha = 0.35 } }
local GLOW_EDGES = {
  { "TOPLEFT", "TOPRIGHT", nil, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 2 },
  { "TOPLEFT", "BOTTOMLEFT", 2, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 2, nil },
}
-- Halo strips outside each side: the two points they hang from, and whether they run across (height) or down.
local GLOW_HALOS = {
  TOP = { "BOTTOMLEFT", "TOPLEFT", "BOTTOMRIGHT", "TOPRIGHT", true },
  BOTTOM = { "TOPLEFT", "BOTTOMLEFT", "TOPRIGHT", "BOTTOMRIGHT", true },
  LEFT = { "TOPRIGHT", "TOPLEFT", "BOTTOMRIGHT", "BOTTOMLEFT", false },
  RIGHT = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT", false },
}

function P:BuildGlow(b)
  local holder = CreateFrame("Frame", nil, b)
  holder:SetPoint("TOPLEFT", b, "TOPLEFT", -6, 6)
  holder:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 6, -6)
  holder:SetFrameLevel(b:GetFrameLevel() + 5)
  holder:Hide()
  local glow = CreateFrame("Frame", nil, holder)
  glow:SetAllPoints()
  glow.edges, glow.halos = {}, {}
  for _, e in ipairs(GLOW_EDGES) do
    local t = glow:CreateTexture(nil, "OVERLAY")
    t:SetPoint(e[1], b, e[1])
    t:SetPoint(e[2], b, e[2])
    if e[3] then t:SetWidth(e[3]) end
    if e[4] then t:SetHeight(e[4]) end
    glow.edges[#glow.edges + 1] = t
  end
  for side, h in pairs(GLOW_HALOS) do
    local t = glow:CreateTexture(nil, "BACKGROUND")
    t:SetTexture("Interface\\Buttons\\WHITE8X8")
    t:SetPoint(h[1], b, h[2])
    t:SetPoint(h[3], b, h[4])
    if h[5] then t:SetHeight(6) else t:SetWidth(6) end
    t.side = side
    glow.halos[#glow.halos + 1] = t
  end
  glow.rings = {}
  for i, ring in ipairs(ROUND_RINGS) do
    local r = CreateFrame("Frame", nil, glow, "BackdropTemplate")
    r:SetPoint("TOPLEFT", b, "TOPLEFT", -ring.out, ring.out)
    r:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", ring.out, -ring.out)
    r:SetBackdrop({ edgeFile = ROUND_EDGE, edgeSize = ring.edge })
    r.alpha = ring.alpha
    glow.rings[i] = r
  end
  local breathe = glow:CreateAnimationGroup()
  breathe:SetLooping("BOUNCE")
  local a = breathe:CreateAnimation("Alpha")
  a:SetFromAlpha(0.35)
  a:SetToAlpha(1)
  a:SetDuration(0.9)
  a:SetSmoothing("IN_OUT")
  b.glowHolder, b.glow, b.glowAnim = holder, glow, breathe
end

function P:ColorGlow(b)
  local r, g, bl = self.ctx:Theme():C("danger")
  local round = self:Get("combatGlowShape") ~= "square"
  for _, ring in ipairs(b.glow.rings) do
    ring:SetBackdropBorderColor(r, g, bl, ring.alpha)
    ring:SetShown(round)
  end
  for _, t in ipairs(b.glow.edges) do
    t:SetColorTexture(r, g, bl, 0.9)
    t:SetShown(not round)
  end
  for _, t in ipairs(b.glow.halos) do t:SetShown(not round) end
  if not CreateColor then return end
  local on, off = CreateColor(r, g, bl, 0.45), CreateColor(r, g, bl, 0)
  for _, t in ipairs(b.glow.halos) do
    -- Strongest at the frame, fading outward (gradients run bottom to top and left to right).
    if t.side == "TOP" then t:SetGradient("VERTICAL", on, off)
    elseif t.side == "BOTTOM" then t:SetGradient("VERTICAL", off, on)
    elseif t.side == "LEFT" then t:SetGradient("HORIZONTAL", off, on)
    else t:SetGradient("HORIZONTAL", on, off) end
  end
end

local function stopGlow(b)
  b.glowAnim:Stop()
  b.glowHolder:Hide()
end

function P:UpdateCombat(b)
  local holder = b and b.glowHolder
  if not holder or b.preview then return end
  if not self:Get("combatGlow") or not active(b) then stopGlow(b) return end
  local flag = UnitAffectingCombat(b.unit)
  if isSecret(flag) then
    holder:Show()
    if not pcall(holder.SetAlphaFromBoolean, holder, flag, 1, 0) then stopGlow(b) return end
  elseif flag then
    holder:SetAlpha(1)
    holder:Show()
  else
    stopGlow(b)
    return
  end
  if self.ctx:Theme():ReducedMotion() then
    b.glowAnim:Stop()
    b.glow:SetAlpha(0.8)
  elseif not b.glowAnim:IsPlaying() then
    b.glowAnim:Play()
  end
end

-- Tooltip -------------------------------------------------------------------------------------------------------
-- The host's builder applies Tooltip and Tooltips in combat (Shift shows it anyway).
function P:ShowTip(b)
  if b.preview then return end
  local tip = self.ctx:Tooltip(b, { unit = b.unit })
  if b.tapped then tip:State("poor", "Tapped by another player: no XP, loot or quest credit for you") end
  if b.happy and b.happy:IsShown() then
    local happiness, damage = petHappiness()
    local h = readable(happiness) and happiness and Model.HAPPINESS[happiness]
    if h then tip:Row("Happiness", h.text, h.role) end
    if readable(damage) and damage then tip:Row("Damage", damage .. "%") end
  end
  tip:Hint("LeftButton", nil, "Target")
  tip:Hint("RightButton", nil, "Open the unit menu")
  tip:Show()
end

-- Icons ----------------------------------------------------------------------------------------------------------
-- Each icon's region on the frame, its size for an icon size s, and its place setting.
local ICONS = {
  { key = "class", field = "cls", pos = "classIconPlace", size = function(s) return s, s end },
  { key = "faction", field = "faction", pos = "factionIconPlace", size = function(s) return s * 1.25, s * 1.25 end },
  { key = "state", field = "state", pos = "combatIconPlace", size = function(s) return s, s end },
  { key = "leader", field = "leader", pos = "leaderIconPlace", size = function(s) return s * 0.75, s * 0.75 end },
  { key = "role", field = "role", pos = "roleIconPlace", size = function(s) return s * 0.8, s * 0.8 end },
  { key = "raid", field = "raid", pos = "raidMarkerPlace", size = function(s) return s * 0.9, s * 0.9 end },
  { key = "combo", field = "pips", pos = "comboPointsPlace", size = function(s) return math.max(40, s * 3.4), math.max(4, s * 0.3) end },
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
        elseif ic.key == "role" then spot = "tr"
        else
          -- Left where the look put it, only sized here (so a switch from Tiles doesn't keep a tile's size); the
          -- look sets the pips' width.
          spot = nil
          local w, h = ic.size(s)
          if ic.key == "combo" then region:SetHeight(math.max(1, h)) else region:SetSize(math.max(1, w), math.max(1, h)) end
        end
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
