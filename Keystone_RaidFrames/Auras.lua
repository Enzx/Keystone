-- Keystone raid frames: the centre debuff and your buffs on a cell, and their samples on the test raid's cells.
--
-- The game draws both: each is one of the client's aura containers on the cell's secure button, as the unit
-- frames' aura rows are. While combat hides auras from addons a container still shows them, with their icons,
-- swipes, stack counts and dispel colors. Keystone picks the filter (only those proven on this client: the
-- debuffs you can remove, "HARMFUL|RAID"; any debuff, "HARMFUL"; your own buffs, "HELPFUL|PLAYER"), the size and
-- the place, and builds an icon's parts when the container makes it.
--
-- The containers are protected: they are made, sized and placed out of combat only (ctx:Secure), from the cell's
-- own edges (never from its bars, which change in combat). Their unit, filter, count and on or off follow the cell
-- in combat too. Icons already made can't be restyled while auras are secret; a restyle then waits.
local _, R = ...
local Model, P = R.Model, R.Plugin
local K = LibStub("Keystone-1.0")

local AURA = Model.AURA_UNITS -- the template's size; a container is scaled to its icons' size
local CROP = 0.08
local EDGE = 2 -- the dark edge (the centre debuff's in its type's color) around an icon, in icon units
local SLACK = 0.5 -- a line's maximum size is a little over its icons', so a full line isn't wrapped by rounding
local GROUP = { centre = "centre", buffs = "mine" }
local FIELD = { centre = "centreAuras", buffs = "buffAuras" }
local KINDS = { "centre", "buffs" }

local function truthy(v)
  if K.IsSecret(v) then return false end
  return v and true or false
end

local function aurasSecret()
  if C_Secrets and C_Secrets.ShouldAurasBeSecret then return truthy(C_Secrets.ShouldAurasBeSecret()) end
  return false
end

local function dispelColor(kind)
  local c = DebuffTypeColor and DebuffTypeColor[kind]
  if c then return c.r, c.g, c.b end
  c = Model.DISPEL_COLORS[kind] or Model.DISPEL_COLORS.none
  return c[1], c[2], c[3]
end

-- Icons ---------------------------------------------------------------------------------------------------------
-- The swipe, from the setting. Only while auras aren't secret (P:RestyleAuras).
function P:StyleAuraIcon(button)
  local swipe = self.ctx:Get("auraSwipe") and true or false
  button.CooldownHolder:SetAlpha(swipe and 1 or 0)
  button.Cooldown:SetDrawSwipe(swipe)
end

-- Runs once per icon as the container makes it, before the game locks the icon away from addon code.
local function initIcon(button, kind)
  button:EnableMouse(false) -- clicks and the tooltip stay the cell's
  button.Edge = button:CreateTexture(nil, "BACKGROUND")
  button.Edge:SetAllPoints()
  button.Edge:SetColorTexture(0, 0, 0, 0.9)
  button.Icon = button:CreateTexture(nil, "ARTWORK")
  button.Icon:SetPoint("TOPLEFT", EDGE, -EDGE)
  button.Icon:SetPoint("BOTTOMRIGHT", -EDGE, EDGE)
  button.Icon:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP)
  if kind == "centre" then
    -- The game colors this edge by the debuff's type (magic, curse, disease, poison, or none).
    button.Dispel = button:CreateTexture(nil, "BORDER")
    button.Dispel:SetAllPoints()
    button.Dispel:SetTexture("Interface\\Buttons\\WHITE8X8")
    button.Dispel:Hide()
    button:AddDispelTypeTexture(button.Dispel, {
      showWhenHarmful = true,
      showWithoutDispelType = true,
      style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
    })
  end
  button.CooldownHolder = CreateFrame("Frame", nil, button)
  button.CooldownHolder:SetAllPoints(button.Icon)
  local cd = CreateFrame("Cooldown", nil, button.CooldownHolder, "CooldownFrameTemplate")
  cd:SetAllPoints()
  cd:SetReverse(true)
  cd:SetDrawEdge(false)
  cd:SetDrawBling(false)
  cd:SetHideCountdownNumbers(true)
  cd.noCooldownCount, cd.noOCC = true, true -- cooldown text addons: no numbers on a raid cell
  button.Cooldown = cd
  button:SetIcon(button.Icon)
  button:SetDurationCooldown(cd)
  if kind == "centre" then
    -- The stack count, set by the game; its font before the container sees it.
    local holder = CreateFrame("Frame", nil, button)
    holder:SetAllPoints()
    holder:SetFrameLevel(cd:GetFrameLevel() + 1)
    button.Count = holder:CreateFontString(nil, "OVERLAY")
    button.Count:SetPoint("BOTTOMRIGHT", -1, 2)
    button.Count:SetJustifyH("RIGHT")
    local path, _, flags = P.ctx:Theme():Font("number")
    button.Count:SetFont(path, 14, (flags and flags ~= "") and flags or "OUTLINE")
    button:SetApplicationCount(button.Count)
  end
  P:StyleAuraIcon(button)
end

-- Containers ------------------------------------------------------------------------------------------------------
function P:AurasUnavailable(err)
  self.aurasUnsupported = true
  self.ctx:Log("WARN", "the centre debuff and your buffs aren't available on this client: " .. tostring(err))
end

-- The centre debuff's and your buffs' containers on a member cell (a header's button; pets get none). Out of
-- combat: they are protected. Both start off; P:PointAuras turns them on.
function P:BuildAuras(f)
  if self.aurasUnsupported then return end
  for _, kind in ipairs(KINDS) do
    local ok, c = pcall(CreateFrame, "AuraContainer", nil, f, "CustomAuraContainerTemplate, DisableUntrustedLayoutScriptsTemplate")
    if not ok or not c then return self:AurasUnavailable(c) end
    c:SetFrameLevel(f:GetFrameLevel() + 4) -- above the debuff highlight, under the texts and icons
    local added, err = pcall(c.AddAuraGroup, c, GROUP[kind], kind == "centre" and "HARMFUL" or Model.BUFF_FILTER, {
      templateNames = { "KeystoneRaidAuraTemplate" },
      initializeFrame = function(button)
        local done, why = pcall(initIcon, button, kind)
        if not done and not P.auraInitFailed then
          P.auraInitFailed = true
          P.ctx:Log("WARN", "aura icon setup failed (" .. kind .. "): " .. tostring(why))
        end
      end,
      layout = { elementSpacing = kind == "buffs" and Model.BUFF_SPACING or 0, lineSpacing = 0, layoutIndex = 1 },
    })
    if not added then return self:AurasUnavailable(err) end
    pcall(c.SetAuraGroupMaxFrameCount, c, GROUP[kind], 0)
    c:SetEnabled(false)
    f[FIELD[kind]] = c
  end
end

-- A container's flow: from corner, to the right or the left, in lines of at most maxLine (icon units).
local function flow(c, corner, right, maxLine)
  if AnchorUtil and AnchorUtil.FlowLayoutAxis then c:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Horizontal) end
  c:SetFlowLayoutAnchorPoint(corner)
  local Flow = AnchorUtil and AnchorUtil.FlowDirection
  if Flow then c:SetFlowLayoutGrowthDirection(right and Flow.Right or Flow.Left, Flow.Down) end
  c:SetFlowLayoutMaximumLineSize(maxLine)
end

local function placeAuras(f, ctx, places)
  local c = f.centreAuras
  if c then
    local size = Model.CentreSize(ctx:Get("centreSize"), f.ch)
    local s = size / AURA
    c:SetScale(s)
    c:ClearAllPoints()
    c:SetPoint("CENTER", f, "CENTER", 0, 0)
    c:SetSize(AURA, AURA)
    flow(c, "TOPLEFT", true, AURA + SLACK)
  end
  local b = f.buffAuras
  local at = places.buffs
  if b and at then
    local size = ctx:Get("buffSize")
    local s = size / AURA
    local w = Model.BuffBox(ctx:Get("buffCount"), size)
    local _, side = Model.SpotPoint(ctx:Get("buffPlace"))
    b:SetScale(s)
    b:ClearAllPoints()
    -- The line's box sits at its place; from a right-hand place the icons start at its right end.
    b:SetPoint(at.point, f, at.point, at.x / s, at.y / s)
    b:SetSize(w / s, AURA)
    flow(b, side == -1 and "TOPRIGHT" or "TOPLEFT", side ~= -1, w / s + SLACK)
  end
end

-- Size and place of a member cell's containers (P:IconPlaces). Out of combat only: callers go through ctx:Secure.
function P:PlaceAuras(f)
  if not (f.centreAuras or f.buffAuras) then return end
  local ok, err = pcall(placeAuras, f, self.ctx, self:IconPlaces(f))
  if not ok and not self.auraPlaceFailed then
    self.auraPlaceFailed = true
    self.ctx:Log("WARN", "the centre debuff or your buffs couldn't be placed: " .. tostring(err))
  end
end

-- Points the containers at the cell's unit with the settings' filters and counts, and refreshes them; a cell
-- without a unit, or a setting off, turns them off. In combat too (OnAttributeChanged); the containers follow the
-- unit's auras by themselves.
local function point(c, group, filter, count, unit)
  local on = unit ~= nil and count > 0
  c:SetAuraGroupFilterString(group, filter)
  c:SetAuraGroupMaxFrameCount(group, on and count or 0)
  c:SetUnit(on and unit or "none")
  c:SetEnabled(on)
  c:UpdateAllAuras()
end

function P:PointAuras(f)
  local ctx = self.ctx
  local unit = f.token
  local ok, err = pcall(function()
    if f.centreAuras then
      local filter = Model.CENTRE_FILTER[ctx:Get("centre")]
      point(f.centreAuras, GROUP.centre, filter or "HARMFUL", filter and 1 or 0, unit)
    end
    if f.buffAuras then
      point(f.buffAuras, GROUP.buffs, Model.BUFF_FILTER, ctx:Get("buffs") and ctx:Get("buffCount") or 0, unit)
    end
  end)
  if not ok and not self.auraPointFailed then
    self.auraPointFailed = true
    ctx:Log("WARN", "the centre debuff or your buffs couldn't follow their unit: " .. tostring(err))
  end
end

-- The swipe on every icon made so far; while auras are secret it waits (P.auraRestyleWaiting) for combat or the
-- restriction to end (RaidFrames.lua).
function P:RestyleAuras()
  if aurasSecret() then
    self.auraRestyleWaiting = true
    return
  end
  self.auraRestyleWaiting = nil
  for _, f in ipairs(self.cells or {}) do
    for _, kind in ipairs(KINDS) do
      local c = f[FIELD[kind]]
      if c then
        pcall(function()
          for i = 1, c:GetAuraGroupFrameCount(GROUP[kind]) do
            local button = c:GetAuraGroupFrame(GROUP[kind], i)
            if button and button.Cooldown then P:StyleAuraIcon(button) end
          end
        end)
      end
    end
  end
end

function P:RestyleAurasWaiting()
  if self.auraRestyleWaiting then self:RestyleAuras() end
end

-- Test raid samples ---------------------------------------------------------------------------------------------
-- An icon drawn by hand: a dark (or colored) edge, the icon, and, with Cooldown swipe on, a dark part as the swipe
-- would show it.
local function sampleIcon(parent)
  local s = CreateFrame("Frame", nil, parent)
  s.edge = s:CreateTexture(nil, "BACKGROUND")
  s.edge:SetAllPoints()
  s.edge:SetColorTexture(0, 0, 0, 0.9)
  s.icon = s:CreateTexture(nil, "ARTWORK")
  s.icon:SetPoint("TOPLEFT", 1, -1)
  s.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  s.icon:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP)
  s.swipe = s:CreateTexture(nil, "OVERLAY")
  s.swipe:SetColorTexture(0, 0, 0, 0.55)
  s.swipe:SetPoint("BOTTOMLEFT", s.icon, "BOTTOMLEFT")
  s.swipe:SetPoint("BOTTOMRIGHT", s.icon, "BOTTOMRIGHT")
  s:Hide()
  return s
end

-- The samples on a test raid cell (made with the cell, Preview.lua).
function P:BuildAuraSamples(f)
  local layer = CreateFrame("Frame", nil, f)
  layer:SetAllPoints()
  layer:SetFrameLevel(f:GetFrameLevel() + 4)
  f.centreSample = sampleIcon(layer)
  f.buffBox = CreateFrame("Frame", nil, layer)
  f.buffSamples = {}
  for i = 1, 4 do f.buffSamples[i] = sampleIcon(f.buffBox) end
end

-- Where the samples go: the centre debuff in the middle, your buffs' line at its place (P:LayoutCell).
function P:PlaceAuraSamples(f, places)
  if not f.centreSample then return end
  local ctx = self.ctx
  local size = Model.CentreSize(ctx:Get("centreSize"), f.ch)
  f.centreSample:SetSize(size, size)
  f.centreSample:ClearAllPoints()
  f.centreSample:SetPoint("CENTER", f, "CENTER", 0, 0)
  local at = places.buffs
  f.buffBox:SetShown(at ~= nil)
  if not at then return end
  local bs, n = ctx:Get("buffSize"), ctx:Get("buffCount")
  local w, h = Model.BuffBox(n, bs)
  f.buffBox:ClearAllPoints()
  f.buffBox:SetPoint(at.point, f, at.point, at.x, at.y)
  f.buffBox:SetSize(w, h)
  local _, side = Model.SpotPoint(ctx:Get("buffPlace"))
  local gap = Model.BuffGap(bs)
  for i, s in ipairs(f.buffSamples) do
    s:SetSize(bs, bs)
    s:ClearAllPoints()
    local x = (i - 1) * (bs + gap)
    if side == -1 then s:SetPoint("TOPRIGHT", f.buffBox, "TOPRIGHT", -x, 0)
    else s:SetPoint("TOPLEFT", f.buffBox, "TOPLEFT", x, 0) end
  end
end

-- One made-up member's centre debuff and buffs (Model.TestRaid), by the settings.
function P:FillAuraSamples(f, m)
  if not f.centreSample then return end
  local ctx = self.ctx
  local swipe = ctx:Get("auraSwipe")
  local d = m and m.debuff
  local c = f.centreSample
  if d and Model.CentreShown(ctx:Get("centre"), d) then
    c.icon:SetTexture(d.icon)
    c.edge:SetColorTexture(dispelColor(d.type))
    c.swipe:SetHeight(math.max(1, (Model.CentreSize(ctx:Get("centreSize"), f.ch) - 2) * 0.4))
    c.swipe:SetShown(swipe and true or false)
    c:Show()
  else
    c:Hide()
  end
  local n = (ctx:Get("buffs") and m and m.buffs) and math.min(m.buffs, ctx:Get("buffCount")) or 0
  for i, s in ipairs(f.buffSamples) do
    if i <= n then
      s.icon:SetTexture(Model.TEST_BUFF_ICONS[(i - 1) % #Model.TEST_BUFF_ICONS + 1])
      s.swipe:SetHeight(math.max(1, (ctx:Get("buffSize") - 2) * (0.2 + 0.2 * i)))
      s.swipe:SetShown(swipe and true or false)
      s:Show()
    else
      s:Hide()
    end
  end
end
