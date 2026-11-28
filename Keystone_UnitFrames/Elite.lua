-- Keystone unit frames: the elite and rare mark, in every look (Indicators: Elite and rare mark).
--
-- The Blizzard look on its unit frame art has the game's dragon around the portrait ring (Frames.lua: UpdateBoss).
-- Every other look, and Blizzard where that dragon can't be drawn, marks the portrait as Elite style says:
--   Big    the same big dragon (or rare mark), around the portrait, sized to it and turned to its side
--   Small  a gold edge (elite, world boss) or a silver one (rare, rare elite) just inside the portrait, and the
--          game's small elite dragon (the nameplates') on its top, where nothing else sits
-- With the portrait off (or a client without the big art) it is Small, the small dragon on the frame's top, on the
-- portrait's side. The classification is used only when the game lets it be read (a hidden one draws no mark).
local _, U = ...
local Model, P = U.Model, U.Plugin
local K = LibStub("Keystone-1.0")

-- Pure: which mark a classification gets, its colors and its dragons (first one the client has).
local MARK = { elite = "gold", worldboss = "gold", rareelite = "silver", rare = "silver" }
Model.ELITE_COLOR = { gold = { 1, 0.78, 0.18 }, silver = { 0.78, 0.82, 0.9 } }
Model.ELITE_ICON = { gold = { "nameplates-icon-elite-gold" }, silver = { "nameplates-icon-elite-silver" } }
function Model.EliteMark(classification) return MARK[classification] end

local function firstAtlas(list)
  for _, name in ipairs(list or {}) do
    if K.HasAtlas(name) then return name end
  end
end

local function build(b)
  local m = { edges = {} }
  m.icon = b.over:CreateTexture(nil, "OVERLAY", nil, 3)
  m.icon:Hide()
  m.big = b.over:CreateTexture(nil, "OVERLAY", nil, 1)
  m.big:Hide()
  for i = 1, 4 do
    local e = b.over:CreateTexture(nil, "OVERLAY", nil, 2)
    e:SetTexture("Interface\\Buttons\\WHITE8X8")
    e:Hide()
    m.edges[i] = e
  end
  b.eliteMark = m
  return m
end

local function hide(m)
  if not m then return end
  m.icon:Hide()
  m.big:Hide()
  for _, e in ipairs(m.edges) do e:Hide() end
end

-- The big dragon around a portrait (any shape), as the Blizzard look places it on its ring (Model.BossPlacement):
-- at the target art's scale for this portrait's height, its outer top corner out and up from the portrait's,
-- mirrored on the left; then Big dragon size (a share of that, kept anchored at the same corner) and Big dragon
-- outward and up (pixels: outward is away from the bars, so a mirrored frame moves the same way). Returns whether
-- it could be drawn.
local function bigDragon(self, b, m, kind, portrait)
  local name, info
  for _, n in ipairs(Model.BOSS_ART[b.classification] or {}) do
    info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(n)
    if info and info.width and info.height then name = n break end
  end
  local art = Model.ART.target
  local ph = portrait:GetHeight()
  if not name or not art or not art.boss or K.IsSecret(ph) or not ph or ph <= 0 then return false end
  local fit = ph / art.portrait.size
  local s = fit * (tonumber(self:Opt(b.def, "eliteSize")) or 100) / 100
  local ox, oy = tonumber(self:Opt(b.def, "eliteX")) or 0, tonumber(self:Opt(b.def, "eliteY")) or 0
  local side = self:Side(b.def)
  m.big:SetAtlas(name)
  if side ~= art.side then
    m.big:SetTexCoord(info.rightTexCoord, info.leftTexCoord, info.topTexCoord, info.bottomTexCoord)
  end
  m.big:SetSize(info.width * s, info.height * s)
  m.big:ClearAllPoints()
  if side == "RIGHT" then
    m.big:SetPoint("TOPRIGHT", portrait, "TOPRIGHT", art.boss.dx * s + ox, art.boss.dy * s + oy)
  else
    m.big:SetPoint("TOPLEFT", portrait, "TOPLEFT", -art.boss.dx * s - ox, art.boss.dy * s + oy)
  end
  m.big:Show()
  return true
end

-- Draws or clears the mark (after a layout, and when the unit's classification is read: UpdateInfo).
function P:UpdateElite(b)
  if not b or not b.def or not b.def.big or not b.over then return end
  local kind = self:Opt(b.def, "eliteMark") and Model.EliteMark(b.classification)
  local L = b.lookArt
  local dragon = L and L.boss and L.boss:IsShown()
  if not kind or dragon then hide(b.eliteMark) return end
  local m = b.eliteMark or build(b)
  local c = Model.ELITE_COLOR[kind]
  local portrait = b.portrait and b.portrait:IsShown() and b.geometry and b.geometry.portrait and b.portrait or nil

  -- Big: the dragon around the portrait, and nothing else.
  if portrait and self:Opt(b.def, "eliteStyle") ~= "small" and bigDragon(self, b, m, kind, portrait) then
    m.icon:Hide()
    for _, e in ipairs(m.edges) do e:Hide() end
    return
  end
  m.big:Hide()

  -- The edge, inside a square portrait (Blizzard's round one has its ring for an edge).
  local px = math.max(1, math.floor(((portrait and portrait:GetHeight()) or 40) / 24 + 0.5))
  if K.IsSecret(px) then px = 2 end
  local edged = portrait and not b.ringOn
  for i, e in ipairs(m.edges) do
    e:ClearAllPoints()
    if edged then
      e:SetVertexColor(c[1], c[2], c[3], 1)
      if i == 1 then
        e:SetPoint("TOPLEFT", portrait, "TOPLEFT", 0, 0)
        e:SetPoint("TOPRIGHT", portrait, "TOPRIGHT", 0, 0)
        e:SetHeight(px)
      elseif i == 2 then
        e:SetPoint("BOTTOMLEFT", portrait, "BOTTOMLEFT", 0, 0)
        e:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", 0, 0)
        e:SetHeight(px)
      elseif i == 3 then
        e:SetPoint("TOPLEFT", portrait, "TOPLEFT", 0, 0)
        e:SetPoint("BOTTOMLEFT", portrait, "BOTTOMLEFT", 0, 0)
        e:SetWidth(px)
      else
        e:SetPoint("TOPRIGHT", portrait, "TOPRIGHT", 0, 0)
        e:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", 0, 0)
        e:SetWidth(px)
      end
      e:Show()
    else
      e:Hide()
    end
  end

  -- The dragon, on the portrait's top (or the frame's, on the portrait's side).
  local name = firstAtlas(Model.ELITE_ICON[kind])
  if not name then m.icon:Hide() return end
  local size = math.max(12, math.min(24, math.floor((portrait and portrait:GetHeight() or 32) * 0.42 + 0.5)))
  if K.IsSecret(size) then size = 16 end
  m.icon:SetAtlas(name)
  m.icon:SetSize(size, size)
  m.icon:ClearAllPoints()
  if portrait then
    m.icon:SetPoint("CENTER", portrait, "TOP", 0, 0)
  else
    local side = self:Side(b.def)
    if side == "RIGHT" then m.icon:SetPoint("CENTER", b, "TOPRIGHT", -size * 0.6, 0)
    else m.icon:SetPoint("CENTER", b, "TOPLEFT", size * 0.6, 0) end
  end
  m.icon:Show()
end
