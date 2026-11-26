-- Keystone unit frames: building a frame, the pieces each look draws (Bronze edges, Blizzard's art), and the
-- layout of the looks other than Tiles.
local _, U = ...
local Model, P = U.Model, U.Plugin
local hexRGB = U.Shared.hexRGB
local reactionColor = U.Shared.reactionColor

local STATE_ICON = "Interface\\CharacterFrame\\UI-StateIcon"
local LEADER_ICON = "Interface\\GroupFrame\\UI-Group-LeaderIcon"
local RAID_ICONS = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"
local HAPPINESS_ICON = "Interface\\PetPaperDollFrame\\UI-PetHappiness"
local CLASS_ICONS = "Interface\\TargetingFrame\\UI-Classes-Circles"
local CIRCLE_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Building ----------------------------------------------------------------------------------------------------
local function bar(parent, level)
  local b = CreateFrame("StatusBar", nil, parent)
  b:SetFrameLevel(parent:GetFrameLevel() + (level or 1))
  b:SetMinMaxValues(0, 1)
  b.track = b:CreateTexture(nil, "BACKGROUND")
  b.track:SetAllPoints()
  return b
end

local function icon(parent, path, size)
  local t = parent:CreateTexture(nil, "OVERLAY")
  t:SetTexture(path)
  t:SetSize(size, size)
  t:Hide()
  return t
end

-- What shows and hides a frame: the unit watch (shown while its unit exists), or for your own party slot a
-- driver that shows it while you're in a group. Both are secure, so they keep working in combat; set them up
-- and take them down only out of combat.
function P:Watch(b)
  if b.def.self then RegisterAttributeDriver(b, "state-visibility", Model.PARTY_SELF_DRIVER)
  else RegisterUnitWatch(b) end
end

function P:Unwatch(b)
  if b.def.self then UnregisterAttributeDriver(b, "state-visibility")
  else UnregisterUnitWatch(b) end
end

function P:BuildFrame(def, container, ctx)
  local W = ctx:UI()
  local b = CreateFrame("Button", "KeystoneUnitFrame_" .. def.id, container, "SecureUnitButtonTemplate,BackdropTemplate")
  b:SetAllPoints(container)
  b.def, b.unit, b.panelId = def, def.unit, Model.FramePanelId(def)
  b:SetAttribute("unit", def.unit)
  b:SetAttribute("*type1", "target")
  b:SetAttribute("*type2", "togglemenu")
  b:RegisterForClicks("AnyUp")
  W.Backdrop(b, "surface1", "borderSubtle", self:Opt(def, "bgAlpha"), "bar")

  -- The damage trail sits under the health bar and carries the track; the health bar draws only its fill, and
  -- incoming heals hang off the end of that fill (clipped to the bar).
  b.trail = bar(b, 1)
  b.health = bar(b, 2)
  b.health.track:Hide()
  b.health:SetClipsChildren(true)
  b.heals = { mine = self:HealSegment(b.health), others = self:HealSegment(b.health) }
  b.absorb = self:HealSegment(b.health)
  b.power = bar(b, 1)
  -- Your own power bar: the cost of the spell you're casting, as a shadow over the end of the fill.
  if def.id == "player" then self:BuildCostShadow(b) end
  if def.big then
    b.portrait = b:CreateTexture(nil, "ARTWORK")
    b.portraitBg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
  end

  -- Texts and icons sit above the bars.
  local over = CreateFrame("Frame", nil, b)
  over:SetAllPoints()
  over:SetFrameLevel(b:GetFrameLevel() + 4)
  b.over = over
  -- A light over the whole frame while the mouse is on it: above the bars, under the texts and icons. It fades
  -- from its strength at the frame's top to nothing at its bottom (P:LightHover colors it as the mouse arrives).
  b.hover = over:CreateTexture(nil, "BACKGROUND")
  b.hover:SetAllPoints(b)
  b.hover:SetTexture("Interface\\Buttons\\WHITE8X8")
  b.hover:SetBlendMode("ADD")
  b.hover:Hide()
  b.name = over:CreateFontString(nil, "OVERLAY")
  b.name:SetJustifyH("LEFT")
  b.name:SetWordWrap(false)
  b.hp = over:CreateFontString(nil, "OVERLAY")
  b.hp:SetJustifyH("RIGHT")
  b.tag = over:CreateFontString(nil, "OVERLAY")
  b.pp = over:CreateFontString(nil, "OVERLAY")
  b.pp:SetJustifyH("RIGHT")
  -- Tiles: the health and power percent in their own column.
  b.pct = over:CreateFontString(nil, "OVERLAY")
  b.pct:SetJustifyH("RIGHT")
  b.pct:Hide()
  b.ppct = over:CreateFontString(nil, "OVERLAY")
  b.ppct:SetJustifyH("RIGHT")
  b.ppct:Hide()
  if not def.mini then
    b.cls = over:CreateTexture(nil, "OVERLAY")
    b.cls:SetTexture(CLASS_ICONS)
    b.cls:Hide()
  end
  -- Shields bigger than the missing health: a bright edge at the end of the health bar.
  b.overAbsorb = over:CreateTexture(nil, "OVERLAY")
  b.overAbsorb:SetColorTexture(1, 1, 1, 0.9)
  b.overAbsorb:Hide()
  -- Party members get the level and the leader crown of the big frames, but no faction badge or combat glow
  -- (a party in a fight would glow all over).
  if (def.big or def.party) and not def.mini then
    b.level = over:CreateFontString(nil, "OVERLAY")
    b.leader = icon(over, LEADER_ICON, def.big and 14 or 12)
  end
  if def.big then
    b.faction = icon(over, nil, 24)
    b.faction:SetTexCoord(unpack(Model.FACTION_COORDS))
    self:BuildGlow(b)
  end
  b.raid = icon(over, RAID_ICONS, def.big and 18 or 14)
  -- The group role (tank, healer, damage): party members, and you.
  if (def.party and not def.mini) or def.id == "player" then
    b.role = over:CreateTexture(nil, "OVERLAY")
    b.role:Hide()
  end
  b.raid:SetPoint("CENTER", b, "TOP", 0, 0)
  if def.id == "player" then
    b.state = icon(over, STATE_ICON, 20)
  end
  if def.combo then
    b.pips = CreateFrame("Frame", nil, b)
    b.pips:SetHeight(5)
    b.pips:SetPoint("BOTTOM", b, "TOP", 0, 4)
    b.pips.list = {}
    for i = 1, 5 do b.pips.list[i] = b.pips:CreateTexture(nil, "ARTWORK") end
    b.pips:Hide()
  end
  if def.happiness then
    b.happy = icon(over, HAPPINESS_ICON, 16)
    b.happy:SetPoint("RIGHT", b, "RIGHT", -3, 0)
  end

  b:SetScript("OnEnter", function(self)
    ctx:WakePanel(self.panelId)
    P:LightHover(self)
    P:ShowTip(self)
  end)
  b:SetScript("OnLeave", function(self)
    self.hover:Hide()
    ctx:HideTooltip(self)
  end)
  -- A frame that hides under the mouse (its unit went away) gets no OnLeave.
  b:HookScript("OnHide", function(self) self.hover:Hide() end)
  ClickCastFrames = ClickCastFrames or {}
  ClickCastFrames[b] = true

  self.buttons[def.id] = b
  b.enabled = true
  b:HookScript("OnSizeChanged", function(self) P:LayoutFrame(self) end)
  b:HookScript("OnShow", function(self) P:UpdateFrame(self) end)
  self:ApplyLook(b)
  self:Watch(b)
  return b
end

-- Look and layout ---------------------------------------------------------------------------------------------
-- Atlases are looked up once: whether the client has them doesn't change in a session.
local atlasSeen = {}
local function atlasInfo(name)
  if not name then return nil end
  local info = atlasSeen[name]
  if info == nil then
    info = (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name)) or false
    atlasSeen[name] = info
  end
  return info or nil
end

-- The unit art is cut in three, which needs the atlas's place in its texture file.
local function sliceable(name)
  local info = atlasInfo(name)
  return info and info.leftTexCoord and info.rightTexCoord and info.topTexCoord and info.bottomTexCoord and true or false
end

local function hasBarArt(W)
  return atlasInfo(W.BAR_ART.frame) ~= nil and atlasInfo(W.BAR_ART.background) ~= nil
end

local function artOf(def) return Model.ART[Model.ART_FOR[def.id] or ""] end

-- The frame's look: its entry in the look table (Model.LOOK), with the drawing steps the files add to it.
function P:LookOf(def)
  return Model.Look(self:Opt(def, "look"))
end

-- What the frame's look draws now (Model.LookPieces), with the client's art checked.
function P:Pieces(b)
  local ctx = self.ctx
  local art = artOf(b.def)
  return Model.LookPieces(self:Opt(b.def, "look"), {
    big = b.def.big, portrait = self:Opt(b.def, "portrait") ~= "off",
    unitArt = art ~= nil and sliceable(art.atlas), barArt = hasBarArt(ctx:UI()),
  })
end

-- Bronze edges: solid fills stacked from the outside in (Model.BRONZE): black, bronze, the light bevel, the dark
-- bevel (shifted so only its bottom and right show), the track.
local BOX_RINGS = { { "outer", 0 }, { "edge", 1 }, { "light", 3 }, { "dark", 3, 1 }, { "track", 4 } }

local function bronzeBox(parent, layer)
  local box = {}
  for i = 1, #BOX_RINGS do
    box[i] = parent:CreateTexture(nil, layer, nil, i - 8)
    box[i]:Hide()
  end
  return box
end

-- Draws the box around region, grown outward by out pixels; the track at trackAlpha.
local function placeBox(box, region, out, trackAlpha)
  local B = Model.BRONZE
  for i, ring in ipairs(BOX_RINGS) do
    local t = box[i]
    local inset, shift = ring[2] - out, ring[3] or 0
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", region, "TOPLEFT", inset + shift, -(inset + shift))
    t:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", -inset, inset)
    local c = B[ring[1]]
    t:SetColorTexture(c[1], c[2], c[3], ring[1] == "track" and trackAlpha or 1)
    t:Show()
  end
end

local function hideBox(box)
  if not box then return end
  for _, t in ipairs(box) do t:Hide() end
end

-- The pieces only some looks draw, made the first time a frame is laid out. Big frames: Blizzard's art in three
-- slices (under the bars, over the portrait), the name plate, the elite dragon and the portrait's round mask.
-- Small frames: the status bar frame (over the bars, as the XP bar draws it) and its track.
function P:LookTextures(b)
  if b.lookArt then return b.lookArt end
  local L = { box = bronzeBox(b, "BACKGROUND") }
  if b.portrait then
    L.portraitBox = bronzeBox(b, "BORDER")
    L.slices = {}
    for i = 1, 3 do
      L.slices[i] = b:CreateTexture(nil, "ARTWORK", nil, 3)
      L.slices[i]:Hide()
    end
    L.plate = b:CreateTexture(nil, "ARTWORK", nil, 1)
    L.plate:Hide()
    L.boss = b:CreateTexture(nil, "OVERLAY")
    L.boss:Hide()
    L.mask = b:CreateMaskTexture()
    L.mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    L.mask:SetAllPoints(b.portrait)
  else
    L.barBg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    L.barBg:SetAllPoints()
    L.barBg:Hide()
    L.barFrame = b.over:CreateTexture(nil, "BACKGROUND")
    L.barFrame:SetAllPoints()
    L.barFrame:Hide()
  end
  b.lookArt = L
  return L
end

-- The round portrait of the Blizzard look (the ring art covers its edge); square in the others.
local function setRing(b, on)
  local L = b.lookArt
  if not L or not L.mask or (b.ringOn or false) == on then return end
  for _, t in ipairs({ b.portrait, b.portraitBg }) do
    if on then t:AddMaskTexture(L.mask) else t:RemoveMaskTexture(L.mask) end
  end
  b.ringOn = on
end

local function cropPortrait(b)
  if b.ringOn then b.portrait:SetTexCoord(0, 1, 0, 1) else b.portrait:SetTexCoord(0.12, 0.88, 0.12, 0.88) end
end

-- Atlas coordinates, mirrored when asked.
local function setAtlas(t, name, info, flip)
  t:SetAtlas(name)
  if flip then t:SetTexCoord(info.rightTexCoord, info.leftTexCoord, info.topTexCoord, info.bottomTexCoord) end
end

-- Shows the pieces of the frame's look and hides every other look's, so a switch leaves nothing behind.
function P:LayoutLook(b, g, p)
  local L = self:LookTextures(b)
  local W = self.ctx:UI()
  local alpha = self:Opt(b.def, "bgAlpha")
  if p.bevel then placeBox(L.box, b, 0, alpha) else hideBox(L.box) end
  if L.portraitBox then
    if p.bevel and g.portrait then placeBox(L.portraitBox, b.portrait, Model.BRONZE.pad, 1) else hideBox(L.portraitBox) end
  end
  if L.slices then
    local art = artOf(b.def)
    local info = p.art == "unit" and art and g.slices and atlasInfo(art.atlas)
    local artH = info and art.h * g.scale
    for i, t in ipairs(L.slices) do
      local sl = info and g.slices[i]
      if sl and sl.w >= 0.5 then
        local l, r = info.leftTexCoord, info.rightTexCoord
        t:SetAtlas(art.atlas)
        t:SetTexCoord(l + (r - l) * sl.u0, l + (r - l) * sl.u1, info.topTexCoord, info.bottomTexCoord)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", b, "TOPLEFT", sl.x, -g.top)
        t:SetSize(sl.w, artH)
        t:Show()
      else
        t:Hide()
      end
    end
    setRing(b, p.ring and g.portrait ~= nil)
    local plateInfo = info and art.plate and g.name and atlasInfo(art.plate)
    if plateInfo then
      setAtlas(L.plate, art.plate, plateInfo, g.mirrored)
      L.plate:ClearAllPoints()
      L.plate:SetPoint("TOPLEFT", b, "TOPLEFT", g.barX, -g.name.y)
      L.plate:SetSize(g.barW, g.name.h)
      L.plate:Show()
    else
      L.plate:Hide()
    end
  end
  if L.barFrame then
    local on = p.art == "bar"
    if on then
      L.barBg:SetAtlas(W.BAR_ART.background)
      L.barFrame:SetAtlas(W.BAR_ART.frame)
    end
    L.barBg:SetShown(on)
    L.barFrame:SetShown(on)
  end
end

-- The elite dragon (or rare mark) around the portrait in the Blizzard look; classification is a readable value
-- or nil.
function P:UpdateBoss(b, classification)
  local boss = b.lookArt and b.lookArt.boss
  if not boss then return end
  local p, g, art = b.pieces, b.geometry, artOf(b.def)
  local list = p and p.art == "unit" and p.ring and g and g.portrait and art and art.boss and classification
    and Model.BOSS_ART[classification]
  local name, info
  for _, n in ipairs(list or {}) do
    info = atlasInfo(n)
    if info and info.width and info.height then name = n break end
  end
  local box = name and Model.BossPlacement(g, art, self:Side(b.def), info.width, info.height)
  if not box then boss:Hide() return end
  setAtlas(boss, name, info, box.flip)
  boss:ClearAllPoints()
  boss:SetPoint("TOPLEFT", b, "TOPLEFT", box.x, -box.y)
  boss:SetSize(box.w, box.h)
  boss:Show()
end

-- The name plate of the Blizzard look, in the unit's reaction color (hidden when the game won't say).
function P:UpdatePlate(b, r, g, bl)
  local plate = b.lookArt and b.lookArt.plate
  if not plate or not plate:IsShown() then return end
  if not r then r, g, bl = reactionColor(b.unit) end
  if r then
    plate:SetVertexColor(r, g, bl)
    plate:SetAlpha(1)
  else
    plate:SetAlpha(0)
  end
end

function P:LayoutFrame(b)
  if not b then return end
  local def = b.def
  local w, h = b:GetWidth(), b:GetHeight()
  if not w or w <= 0 or not h or h <= 0 then return end
  local p = self:Pieces(b)
  b.pieces = p
  -- The look lays the frame out: Tiles its own way (Tiles.lua), the others with LayoutBars.
  Model.Look(p.look).layout(self, b, p)
  if def.cast then self:PlaceCast(def.id) end
  -- The aura rows follow the frame's size (and the cast bar placed just now); they are protected, so in combat
  -- they wait.
  local a = self.auras and self.auras[def.id]
  if a then self.ctx:Secure(function() P:ReconfigureAuras(a) end) end
end

-- The light under the mouse, in the strength set ("Light strength"). The strength is the gradient's own top
-- alpha: a gradient sets the texture's corner colors, alpha included, so the texture's SetAlpha doesn't dim it.
-- Gradients run bottom to top. Colored again only when the strength or the color ("Light color") changed.
function P:LightHover(b)
  local ctx = self.ctx
  local on = not b.preview and ctx:Get("hoverLight")
  if on then
    local strength, color = Model.HoverAlpha(ctx:Get("hoverStrength")), ctx:Get("hoverColor")
    if b.hoverStrength ~= strength or b.hoverColor ~= color then
      b.hoverStrength, b.hoverColor = strength, color
      local r, g, bl = hexRGB(color)
      if CreateColor and b.hover.SetGradient then
        b.hover:SetGradient("VERTICAL", CreateColor(r, g, bl, 0), CreateColor(r, g, bl, strength))
      else
        b.hover:SetVertexColor(r, g, bl, strength / 2) -- no gradients: an even light of the same total
      end
    end
  end
  b.hover:SetShown(on and true or false)
end

-- A heal or shield segment, as wide as the health bar, starting where the bar before it (prev) ends its fill.
local function chainAfter(seg, prev, w)
  local fill = prev:GetStatusBarTexture()
  seg:ClearAllPoints()
  seg:SetPoint("TOPLEFT", fill, "TOPRIGHT")
  seg:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT")
  seg:SetWidth(w)
end

-- The bars, placed from the frame's top left by every look's layout (LayoutBars here, LayoutTiles in Tiles.lua):
-- health at (hx, hy), hw by hh, with the damage trail over it and your heals, the others' heals and the shields
-- after its fill; power at (px, py), pw by ph, hidden when ph is nil or 0.
function P:PlaceBars(b, hx, hy, hw, hh, px, py, pw, ph)
  b.health:ClearAllPoints()
  b.health:SetPoint("TOPLEFT", b, "TOPLEFT", hx, -hy)
  b.health:SetSize(hw, hh)
  b.trail:ClearAllPoints()
  b.trail:SetAllPoints(b.health)
  chainAfter(b.heals.mine, b.health, hw)
  chainAfter(b.heals.others, b.heals.mine, hw)
  chainAfter(b.absorb, b.heals.others, hw)
  b.overAbsorb:ClearAllPoints()
  b.overAbsorb:SetPoint("TOPRIGHT", b.health, "TOPRIGHT", 0, 0)
  b.overAbsorb:SetPoint("BOTTOMRIGHT", b.health, "BOTTOMRIGHT", 0, 0)
  b.overAbsorb:SetWidth(2)
  b.power:ClearAllPoints()
  if px then
    b.power:SetPoint("TOPLEFT", b, "TOPLEFT", px, -py)
    b.power:SetSize(pw, math.max(1, ph))
  end
  b.power:SetShown(ph ~= nil and ph > 0)
end

-- The looks other than Tiles: the bars inside the look's frame or art (Model.LookGeometry), texts on the bars,
-- icons where the look puts them.
function P:LayoutBars(b, p)
  local Theme = self.ctx:Theme()
  local def = b.def
  local w, h = b:GetWidth(), b:GetHeight()
  local look = Model.Look(p.look)
  self:HideTiles(b)
  b.pct:Hide()
  b.ppct:Hide()
  b.nameArea = nil
  b.name:SetJustifyH("LEFT")
  b.hp:SetJustifyH("RIGHT")
  local side = self:Side(def)
  local g = Model.LookGeometry(p, w, h, { side = side, themePad = Theme:FrameInset("bar") + 1, art = artOf(def) })
  b.geometry = g
  local portrait = g.portrait

  if b.portrait then
    b.portrait:SetShown(portrait ~= nil)
    b.portraitBg:SetShown(portrait ~= nil)
    if portrait then
      b.portrait:ClearAllPoints()
      b.portrait:SetPoint("TOPLEFT", b, "TOPLEFT", portrait.x, -portrait.y)
      b.portrait:SetSize(portrait.size, portrait.size)
      b.portraitBg:SetAllPoints(b.portrait)
    end
  end
  self:PlaceBars(b, g.barX, g.healthY, g.barW, g.healthH, g.barX, g.powerY, g.barW, g.powerH)

  -- Name on the left of the health bar (after the level), health text on the right, the tapped tag between.
  -- The Blizzard art has a band above the health bar for the name, as the game's own frames do.
  local level = b.level and self:Opt(def, "level") ~= "off"
  local band = p.nameAbove and g.name
  local bandY = band and -(band.y + band.h / 2)
  if b.level then
    b.level:ClearAllPoints()
    if band then b.level:SetPoint("LEFT", b, "TOPLEFT", g.barX + 4, bandY)
    else b.level:SetPoint("LEFT", b.health, "LEFT", 4, 0) end
    b.level:SetShown(level)
  end
  b.hp:ClearAllPoints()
  b.hp:SetPoint("RIGHT", b.health, "RIGHT", -4, 0)
  b.tag:ClearAllPoints()
  b.tag:SetPoint("RIGHT", b.hp, "LEFT", -5, 0)
  b.name:ClearAllPoints()
  if level then b.name:SetPoint("LEFT", b.level, "RIGHT", 4, 0)
  elseif band then b.name:SetPoint("LEFT", b, "TOPLEFT", g.barX + 4, bandY)
  else b.name:SetPoint("LEFT", b.health, "LEFT", 4, 0) end
  if band then b.name:SetPoint("RIGHT", b, "TOPLEFT", g.barX + g.barW - 4, bandY)
  else b.name:SetPoint("RIGHT", b.tag, "LEFT", -4, 0) end
  b.pp:ClearAllPoints()
  b.pp:SetPoint("RIGHT", b.power, "RIGHT", -3, 0)
  b.pp:SetShown(g.powerH >= 9 and self:Opt(def, "powerText") ~= "none")

  -- Faction on the outer top corner (the portrait's side), the leader crown at the start of the health bar. On
  -- Blizzard's ring they sit where the game puts them: the badge low on the ring's outer side, crown and marker on
  -- top of it.
  local ring = p.ring and portrait
  if b.faction then
    b.faction:ClearAllPoints()
    if ring then
      local x = side == "RIGHT" and (portrait.x + portrait.size) or portrait.x
      b.faction:SetPoint("CENTER", b, "TOPLEFT", x, -(portrait.y + portrait.size * 0.75))
    elseif side == "RIGHT" then b.faction:SetPoint("CENTER", b, "TOPRIGHT", -3, -3)
    else b.faction:SetPoint("CENTER", b, "TOPLEFT", 3, -3) end
  end
  if b.leader then
    b.leader:ClearAllPoints()
    if ring then
      local x = portrait.x + portrait.size * (side == "RIGHT" and 0.2 or 0.8)
      b.leader:SetPoint("CENTER", b, "TOPLEFT", x, -(portrait.y + 2))
    elseif band then b.leader:SetPoint("CENTER", b, "TOPLEFT", g.barX + g.barW - 8, -band.y)
    else b.leader:SetPoint("CENTER", b.health, "TOPLEFT", 12, 1) end
  end
  b.raid:ClearAllPoints()
  if ring then b.raid:SetPoint("CENTER", b, "TOPLEFT", portrait.x + portrait.size / 2, -portrait.y)
  else b.raid:SetPoint("CENTER", b, "TOP", 0, 0) end
  if b.state then
    b.state:ClearAllPoints()
    if portrait and side == "LEFT" then
      b.state:SetPoint("CENTER", b, "BOTTOMLEFT", portrait.x + 4, h - portrait.y - portrait.size - g.pad + 4)
    else
      b.state:SetPoint("CENTER", b, "BOTTOMLEFT", 6, 4)
    end
  end
  if b.pips then
    local width = math.max(40, math.floor(g.barW * 0.5))
    b.pips:SetWidth(width)
    b.pips:ClearAllPoints()
    -- Over the frame (Match theme), or over the bars, clear of a portrait's ring and the elite dragon.
    if look.pipsOverFrame then b.pips:SetPoint("BOTTOM", b, "TOP", 0, 4)
    else b.pips:SetPoint("BOTTOM", b, "TOPLEFT", g.barX + g.barW / 2, 4) end
    for i, pip in ipairs(Model.Pips(5, width, 3)) do
      local t = b.pips.list[i]
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", b.pips, "TOPLEFT", pip.x, 0)
      t:SetSize(math.max(2, pip.w), 5)
    end
  end
  self:LayoutLook(b, g, p)
  self:UpdateBoss(b, b.classification)
  -- Icons moved to a place of their own (the rest stay where the look puts them).
  self:PlaceIcons(b, { side = side, core = { x = 0, y = 0, w = w, h = h } }, false)
end
Model.LOOK_BASE.layout = P.LayoutBars

-- Track behind the bars (Model.TRACKS): the theme's, Bronze's dark one, a dark one inside Blizzard's art, a faint
-- one in Minimal.
local function trackColor(Theme, track)
  local t = Model.TRACKS[track] or Model.TRACKS.theme
  if t.role then
    local r, g, b = Theme:C(t.role)
    return r, g, b, t.alpha
  end
  return t[1], t[2], t[3], t[4]
end

function P:ApplyLook(b)
  local ctx = self.ctx
  local Theme, W = ctx:Theme(), ctx:UI()
  local p = self:Pieces(b)
  local look = Model.Look(p.look)
  -- Only Match theme (or Blizzard where its art is missing) keeps the theme's frame; the others draw their own.
  if p.backdrop then W.Backdrop(b, "surface1", "borderSubtle", self:Opt(b.def, "bgAlpha"), "bar")
  else W.Backdrop(b, "transparent", nil, nil, "bar") end
  local texture = p.blizzardBars and Model.BLIZZARD_BAR_TEXTURE or Theme:Texture("statusbar")
  local tr, tg, tb, ta = trackColor(Theme, p.track)
  for _, sb in ipairs({ b.trail, b.health, b.power, b.heals.mine, b.heals.others, b.absorb }) do
    sb:SetStatusBarTexture(texture)
    if sb.track then sb.track:SetColorTexture(tr, tg, tb, ta) end
  end
  -- Heal segments above the health fill: yours brighter, others' softer.
  local hr, hg, hb = Theme:C("success")
  b.heals.mine:SetStatusBarColor(hr + (1 - hr) * 0.35, hg + (1 - hg) * 0.35, hb + (1 - hb) * 0.35, 0.75)
  b.heals.others:SetStatusBarColor(hr, hg, hb, 0.45)
  b.absorb:SetStatusBarColor(0.85, 0.92, 1, 0.55)
  if b.glow then self:ColorGlow(b) end
  if b.portraitBg then
    local sr, sg, sb = Theme:C("surface0")
    b.portraitBg:SetColorTexture(sr, sg, sb, 1)
  end

  -- Text on a bar fill: the overlay role (outlined); numbers in the number face. Blizzard and Tiles: names in the
  -- game's own font (Blizzard's in gold).
  local nameSize, valueSize = self:Opt(b.def, "nameSize"), self:Opt(b.def, "valueSize")
  local powerSize = math.max(8, valueSize - 1)
  local levelSize = look.levelAtNameSize and nameSize or math.max(8, nameSize - 1)
  local nameFont = look.gameFont and STANDARD_TEXT_FONT or nil
  local style = self:TextStyleOf(b.def)
  Theme:ApplyFont("overlay", nameSize, nameFont, true, style, b.name)
  Theme:ApplyFont("overlay", levelSize, nameFont, true, style, b.level)
  Theme:ApplyFont("overlay", powerSize, nil, true, style, b.tag)
  Theme:ApplyFont("number", valueSize, nil, true, style, b.hp, b.pct)
  Theme:ApplyFont("number", powerSize, nil, true, style, b.pp)
  Theme:ApplyFont("number", math.max(8, valueSize - 2), nil, true, style, b.ppct)
  local vr, vg, vb = Theme:Hud("value")
  for _, fs in ipairs({ b.name, b.hp, b.pp, b.pct }) do fs:SetTextColor(vr, vg, vb) end
  b.ppct:SetTextColor(vr * 0.8, vg * 0.8, vb * 0.85)
  if look.nameColor then b.name:SetTextColor(unpack(look.nameColor)) end
  b.tag:SetTextColor(hexRGB(ctx:Get("tappedColor")))

  if b.pips then
    local er, eg, eb = Theme:C("surface0")
    local fr, fg, fb = Theme:C("warning")
    if look.pips then
      local e, f = look.pips.empty, look.pips.full
      er, eg, eb = e[1], e[2], e[3]
      fr, fg, fb = f[1], f[2], f[3]
    end
    b.pips.empty, b.pips.full = { er, eg, eb, 0.9 }, { fr, fg, fb, 1 }
  end
  self:LayoutFrame(b)
  self:UpdateFrame(b)
end

U.Shared.CLASS_ICONS = CLASS_ICONS
U.Shared.hasBarArt = hasBarArt
U.Shared.bronzeBox = bronzeBox
U.Shared.placeBox = placeBox
U.Shared.hideBox = hideBox
U.Shared.cropPortrait = cropPortrait
