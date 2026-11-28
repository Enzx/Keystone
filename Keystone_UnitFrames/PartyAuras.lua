-- Keystone unit frames: the party's debuff rows: a short row beside each party member (to its right when the members
-- are stacked, under it side by side), the debuffs you can remove first, then the rest (or only the first kind).
-- Built on the same containers and icons as the frames' rows (Auras.lua, AuraIcons.lua). The row sits in a frame
-- that clips it to one line, since a container's size turns secret once it lays out auras and nothing else can be
-- anchored to its end.
local _, U = ...
local Model = U.Model
local P = U.Plugin

local outOfSight, dispelColor = U.Shared.outOfSight, U.Shared.dispelColor
local iconStyle, initButton = U.Shared.iconStyle, U.Shared.initAuraButton
local aurasUnavailable = U.Shared.aurasUnavailable
local AURA, GAP = Model.AURA_ICON, Model.AURA_GAP
local CROP = 0.08

local PARTY_GROUPS = { "dispel", "other" }

-- The party follows the debuff settings for all frames: what they show, their size, stack count and time left.
function P:PartyDebuffsOn()
  local ctx = self.ctx
  return P:Get("showParty") and P:Get("auraParty") and P:Get("auraDebuffs") ~= "off" or false
end

-- Only the debuffs you can remove: the party's own setting, or Debuffs shown for all frames.
function P:PartyOnlyDispel()
  local ctx = self.ctx
  return P:Get("auraPartyDispel") or P:Get("auraDebuffs") == "dispel"
end

-- Out of combat (it creates frames on a secure button).
function P:BuildPartyDebuffs(b)
  if self.aurasUnsupported or self.partyAuras[b.def.id] then return end
  local clip = CreateFrame("Frame", nil, b)
  clip:SetClipsChildren(true)
  clip:SetFrameLevel(b:GetFrameLevel() + 6)
  -- Opaque through the member's range fade and the party's idle fade (FadeRows).
  clip:SetIgnoreParentAlpha(true)
  local a = { party = true, def = b.def, unit = b.unit, button = b, panel = clip, style = { debuffs = {} },
              outOfSight = false, count = { debuffs = Model.PARTY_DEBUFFS } }
  local ok, c = pcall(CreateFrame, "AuraContainer", nil, clip, "CustomAuraContainerTemplate, DisableUntrustedLayoutScriptsTemplate")
  if not ok or not c then return aurasUnavailable("party debuff rows couldn't be set up: " .. tostring(c)) end
  for i, group in ipairs(PARTY_GROUPS) do
    local style = { size = AURA }
    a.style.debuffs[group] = style
    local added, err = pcall(c.AddAuraGroup, c, group, "HARMFUL", {
      templateNames = { "KeystoneUnitAuraTemplate" },
      initializeFrame = function(button)
        local done, why = pcall(initButton, button, "debuffs", style, a)
        if not done and not a.initError then
          a.initError = tostring(why)
          P.ctx:Log("WARN", "aura icon setup failed (" .. b.def.id .. " debuffs): " .. a.initError)
        end
      end,
      layout = { elementSpacing = GAP, lineSpacing = GAP, layoutIndex = i },
    })
    if not added then return aurasUnavailable("party debuff rows couldn't be set up: " .. tostring(err)) end
  end
  c:SetEnabled(false)
  c:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, 0)
  a.debuffs = c

  -- Samples for the test party.
  a.samples = CreateFrame("Frame", nil, clip)
  a.samples:SetAllPoints()
  a.samples:Hide()
  a.samples.list = {}
  for i = 1, Model.PARTY_DEBUFFS do
    local s = a.samples:CreateTexture(nil, "ARTWORK")
    s:SetTexCoord(CROP, 1 - CROP, CROP, 1 - CROP)
    s.edge = a.samples:CreateTexture(nil, "BACKGROUND")
    s.edge:SetPoint("TOPLEFT", s, "TOPLEFT", -1, 1)
    s.edge:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", 1, -1)
    a.samples.list[i] = s
  end
  self.partyAuras[b.def.id] = a
end

-- Builds the rows when they're on and refreshes them all. Out of combat.
function P:ApplyPartyDebuffs()
  if self:PartyDebuffsOn() then
    for _, b in ipairs(self.partyList or {}) do self:BuildPartyDebuffs(b) end
  end
  for _, a in pairs(self.partyAuras) do
    self:ConfigurePartyDebuffs(a)
    self:PartyAuraUnit(a)
  end
end

-- Size, place, flow and filters of one member's row. Out of combat (it rescales the container).
function P:ConfigurePartyDebuffs(a)
  if not a then return end
  local ctx, b, clip, c = self.ctx, a.button, a.panel, a.debuffs
  local on = self:PartyDebuffsOn() and b.enabled and not a.preview
  local size = P:Get("auraDebuffSize")
  local scale = size / AURA
  local width = Model.PartyDebuffWidth(Model.PARTY_DEBUFFS, size, GAP * scale)
  clip:ClearAllPoints()
  clip:SetSize(width, size)
  -- Next to the member's whole slot, so its target and pet frames stay clear.
  local cell = b.cell or b
  if P:Get("partyLayout") == "horizontal" then clip:SetPoint("TOPLEFT", cell, "BOTTOMLEFT", 0, -3)
  else clip:SetPoint("LEFT", cell, "RIGHT", 4, 0) end
  c:SetEnabled(on)
  if on then
    c:SetScale(scale)
    if AnchorUtil and AnchorUtil.FlowLayoutAxis then c:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Horizontal) end
    c:SetFlowLayoutAnchorPoint("TOPLEFT")
    local Flow = AnchorUtil and AnchorUtil.FlowDirection
    if Flow then c:SetFlowLayoutGrowthDirection(Flow.Right, Flow.Down) end
    c:SetFlowLayoutMaximumLineSize(width / scale)
  end
  local function read(key) return P:Get(key) end
  for _, style in pairs(a.style.debuffs) do iconStyle(style, read, false, self:Opt(a.def, "look")) end
  self:FadeRows("party")
  self:PartyDebuffFilters(a)
  self:RestyleAuras(a)
  if a.preview then self:FillPartyDebuffSamples(a) end
end

function P:PartyDebuffFilters(a)
  local groups = Model.PartyDebuffFilters(self:PartyOnlyDispel(), a.outOfSight, a.count.debuffs)
  for group, g in pairs(groups) do
    a.debuffs:SetAuraGroupFilterString(group, g.filter)
    a.debuffs:SetAuraGroupMaxFrameCount(group, g.count)
  end
end

-- Points the row at the member's unit and refreshes it (the unit behind party1..4 changes with the roster).
function P:PartyAuraUnit(a)
  if not a or a.preview or not a.button.enabled or not self:PartyDebuffsOn() then return end
  self:PartyAuraSight(a)
  a.debuffs:SetUnit(a.unit)
  a.debuffs:UpdateAllAuras()
end

-- Going in or out of sight has no event: checked on the frames' ticker.
function P:PartyAuraSight(a)
  if a.preview or not a.button.enabled or not self:PartyDebuffsOn() then return end
  local away = outOfSight(a.unit)
  if away ~= a.outOfSight then
    a.outOfSight = away
    self:PartyDebuffFilters(a)
  end
end

-- The test party's debuffs, with their dispel type's color on the edge ("Only dispellable" drops the untyped).
function P:FillPartyDebuffSamples(a)
  local ctx = self.ctx
  local m = self:TestMember(a.button)
  local only = self:PartyOnlyDispel()
  local size = P:Get("auraDebuffSize")
  for _, s in ipairs(a.samples.list) do
    s:Hide()
    s.edge:Hide()
  end
  local i = 0
  for _, d in ipairs(m and m.debuffs or {}) do
    local s = a.samples.list[i + 1]
    if not s then break end
    if not only or d.type ~= "none" then
      i = i + 1
      s:SetTexture(d.icon)
      s:ClearAllPoints()
      s:SetSize(size - 2, size - 2)
      s:SetPoint("TOPLEFT", a.panel, "TOPLEFT", (i - 1) * (size + GAP) + 1, -1)
      local r, g, bl = dispelColor(d.type)
      s.edge:SetColorTexture(r, g, bl, 1)
      s:Show()
      s.edge:Show()
    end
  end
end

function P:PartyDebuffPreview(on)
  for _, a in pairs(self.partyAuras) do
    if on and a.button.preview and self:PartyDebuffsOn() then
      a.preview = true
      a.debuffs:SetEnabled(false)
      self:FillPartyDebuffSamples(a)
      a.samples:Show()
    elseif a.preview then
      a.preview = nil
      a.samples:Hide()
      self:ConfigurePartyDebuffs(a)
      self:PartyAuraUnit(a)
    end
  end
end
