-- Keystone unit frames: keeping a frame up to date: health, power, colors, name and level, portrait, icons,
-- combo points, pet happiness, the damage trail, incoming heals and shields.
local _, U = ...
local Model, P = U.Model, U.Plugin
local isSecret = U.Shared.isSecret
local readable = U.Shared.readable
local truthy = U.Shared.truthy
local GRAY = U.Shared.GRAY
local hexRGB = U.Shared.hexRGB
local healthColor = U.Shared.healthColor
local healthPoints = U.Shared.healthPoints
local levelColor = U.Shared.levelColor
local setBar = U.Shared.setBar
local setValueText = U.Shared.setValueText
local scaleTo100 = U.Shared.scaleTo100
local CLASS_ICONS = U.Shared.CLASS_ICONS
local cropPortrait = U.Shared.cropPortrait

local SMOOTH = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut

-- Updates -------------------------------------------------------------------------------------------------------
-- Not b:IsShown(): the unit watch shows a frame a moment after the game reports a new unit (a first target
-- after none), and the update must not wait for it. The frame also refreshes itself when it appears.
local function active(b) return b and b.enabled and not b.preview and truthy(UnitExists(b.unit)) end

-- Which text rules a frame follows (Model.FramePreset).
local function frameKind(def)
  if def.big then return "big" end
  if def.mini then return "small" end
  return def.party and "party" or "small"
end

-- Dead, a ghost, or a player gone offline (readable flags only).
local function lifeless(unit)
  return truthy(UnitIsDeadOrGhost(unit)) or (truthy(UnitIsPlayer(unit)) and not truthy(UnitIsConnected(unit)))
end

function P:UpdateHealth(b)
  if not active(b) then return end
  local unit = b.unit
  local cur, maxV = UnitHealth(unit), UnitHealthMax(unit)
  setBar(b.health, cur, maxV)
  if b.hPoints then self:PaintHealth(b, cur, maxV) end
  self:UpdateTrail(b, cur, maxV)
  self:UpdateHeals(b)
  -- Death and coming back change more than the number: the gray, the power bar, the combat glow.
  local gone = lifeless(unit)
  if gone ~= b.lifeless then
    b.lifeless = gone
    self:UpdateColors(b)
    self:UpdatePower(b)
    self:UpdateCombat(b)
  end
  local word
  if truthy(UnitIsPlayer(unit)) and not truthy(UnitIsConnected(unit)) then word = "Offline"
  elseif truthy(UnitIsGhost(unit)) then word = "Ghost"
  elseif truthy(UnitIsDead(unit)) then word = "Dead" end
  if word then
    b.hp:SetText(word)
    b.pct:SetText("")
    return
  end
  self:SetHealthText(b, cur, maxV, function() return UnitHealthPercent(unit, false, scaleTo100()) end)
end

-- The health text in the frame's preset; with the percent in its own column (Tiles) the bar shows the rest of
-- the preset, and "Percent: off" leaves the percent out.
function P:SetHealthText(b, cur, maxV, pctFn)
  local def = b.def
  local preset = Model.FramePreset(self:Opt(def, "healthText"), frameKind(def))
  local percent = (b.pieces and b.pieces.tiles) and b.tilesPercent or self:Opt(def, "percent")
  if percent == "off" or (percent == "column" and b.pieces and b.pieces.tiles) then
    if preset == "curpct" then preset = percent == "column" and "both" or "current"
    elseif preset == "percent" then preset = "none" end
  end
  setValueText(b.hp, preset, cur, maxV, pctFn, self:Opt(def, "healthTemplate"))
  if b.pct:IsShown() then setValueText(b.pct, "percent", cur, maxV, pctFn) end
end

function P:UpdatePower(b)
  if not active(b) then return end
  local unit = b.unit
  local ptype = UnitPowerType(unit)
  local cur, maxV = UnitPower(unit, ptype), UnitPowerMax(unit, ptype)
  setBar(b.power, cur, maxV)
  self:PaintPower(b, unit, ptype, cur, maxV)
  local function pctFn() return UnitPowerPercent(unit, ptype, false, scaleTo100()) end
  if b.pp:IsShown() then setValueText(b.pp, self:Opt(b.def, "powerText"), cur, maxV, pctFn) end
  if b.ppct:IsShown() then setValueText(b.ppct, "percent", cur, maxV, pctFn) end
end

-- A cast bar on the name tile covers the name and the tag (CoverName) until it hides, whatever the colors set.
local function keepCovered(self, b)
  local cb = self.casts[b.def.id]
  if cb and cb.attached == "name" and cb:IsShown() then self:CoverName(cb) end
end

-- Health color: gray when dead or offline; class or reaction color; the tapped color for a mob another player
-- hit first (no XP, loot or quest credit). When the game hides the tapped flag, the gray goes through a color
-- curve and the tag through its alpha, so it still works in combat.
function P:UpdateColors(b)
  if not active(b) then return end
  local ctx, unit = self.ctx, b.unit
  local r, g, bl
  local points
  b.lifeless = lifeless(unit)
  if b.lifeless then
    r, g, bl = GRAY[1], GRAY[2], GRAY[3]
  else
    r, g, bl = healthColor(b.def, unit)
    points = healthPoints(b.def, r, g, bl)
    if not r then r, g, bl = Model.EvalPoints(Model.GRADIENT, 1) end
  end
  self:UpdatePlate(b)

  local tr, tg, tb = hexRGB(ctx:Get("tappedColor"))
  local tapped = UnitIsTapDenied and UnitIsTapDenied(unit)
  local tagOn = ctx:Get("tappedTag")
  b.hBase, b.hPoints, b.hTappedRGB = { r, g, bl }, points, { tr, tg, tb }
  if isSecret(tapped) then
    b.tapped = nil
    b.hTapped = tapped
    pcall(function()
      b.name:SetAlphaFromBoolean(tapped, 0.6, 1)
      b.tag:SetText(tagOn and "Tapped" or "")
      b.tag:SetAlphaFromBoolean(tapped, 1, 0)
    end)
    keepCovered(self, b)
    self:PaintHealth(b)
    return
  end
  b.hTapped = nil
  b.tapped = tapped and true or false
  if b.tapped then b.hBase, b.hPoints = { tr, tg, tb }, nil end
  self:PaintHealth(b)
  b.name:SetAlpha(b.tapped and 0.6 or 1)
  b.tag:SetAlpha(1)
  b.tag:SetText((b.tapped and tagOn) and "Tapped" or "")
  keepCovered(self, b)
end

function P:UpdateInfo(b)
  if not active(b) then return end
  local unit = b.unit
  self:SetName(b, UnitName(unit))
  local class = UnitClassification and UnitClassification(unit)
  if b.lookArt and b.lookArt.boss then
    b.classification = readable(class) and class or nil
    self:UpdateBoss(b, b.classification)
  end
  if b.level and b.level:IsShown() then
    local level = UnitLevel(unit)
    if readable(level, class) then
      b.level:SetText(Model.LevelText(level, class))
      if truthy(UnitIsUnit(unit, "player")) then b.level:SetTextColor(self.ctx:Theme():Hud("value"))
      else b.level:SetTextColor(levelColor(level)) end
    else
      b.level:SetText("")
    end
  end
end

function P:UpdatePortrait(b)
  if not active(b) or not b.portrait or not b.portrait:IsShown() then return end
  local unit = b.unit
  local _, class = UnitClass(unit)
  local coords = CLASS_ICON_TCOORDS and readable(class) and class and CLASS_ICON_TCOORDS[class]
  if self:Opt(b.def, "portrait") == "class" and truthy(UnitIsPlayer(unit)) and coords then
    b.portrait:SetTexture(CLASS_ICONS)
    b.portrait:SetTexCoord(coords[1] + 0.015, coords[2] - 0.015, coords[3] + 0.015, coords[4] - 0.015)
  else
    SetPortraitTexture(b.portrait, unit)
    cropPortrait(b)
  end
end

-- The raid marker of a readable index (1-8), or hidden.
local function setRaidIcon(t, index)
  if readable(index) and index and index > 0 then
    local i = index - 1
    local col, row = i % 4, math.floor(i / 4)
    t:SetTexCoord(col * 0.25, col * 0.25 + 0.25, row * 0.25, row * 0.25 + 0.25)
    t:Show()
  else
    t:Hide()
  end
end

function P:UpdateIcons(b)
  if not active(b) then return end
  local ctx, unit = self.ctx, b.unit
  if b.leader then
    b.leader:SetShown(self:Opt(b.def, "leaderIcon") and IsInGroup() and truthy(UnitIsGroupLeader(unit)))
  end
  local index
  if self:Opt(b.def, "raidIcon") then index = GetRaidTargetIndex(unit) end
  setRaidIcon(b.raid, index)
  self:UpdateFaction(b)
  self:UpdateCombat(b)
  self:UpdateClassIcon(b)
  self:UpdateRole(b)
  if b.state then
    local combat, resting = UnitAffectingCombat("player"), IsResting()
    if self:Opt(b.def, "combatIcon") and (combat or resting) then
      if combat then b.state:SetTexCoord(0.5, 1, 0, 0.49) else b.state:SetTexCoord(0, 0.5, 0, 0.421875) end
      b.state:Show()
    else
      b.state:Hide()
    end
  end
end

local function comboPoints()
  if GetComboPoints then return GetComboPoints("player", "target") end
  local combo = Enum and Enum.PowerType and Enum.PowerType.ComboPoints
  return combo and UnitPower("player", combo) or 0
end

function P:UpdateCombo(b)
  if not b or not b.pips or b.preview then return end
  local n = 0
  if self:Opt(b.def, "comboPoints") and truthy(UnitExists("target")) then n = comboPoints() end
  if not readable(n) or not n or n <= 0 then b.pips:Hide() return end
  for i, t in ipairs(b.pips.list) do t:SetColorTexture(unpack(i <= n and b.pips.full or b.pips.empty)) end
  b.pips:Show()
end

local function petHappiness()
  local fn = (C_PetInfo and C_PetInfo.GetPetHappiness) or GetPetHappiness
  if not fn then return nil end
  return fn()
end

function P:UpdateHappiness(b)
  if not b or not b.happy or b.preview then return end
  local happiness
  if self.ctx:Get("petHappiness") and truthy(UnitExists("pet")) then happiness = petHappiness() end
  local h = readable(happiness) and happiness and Model.HAPPINESS[happiness]
  if h then
    b.happy:SetTexCoord(unpack(h.coords))
    b.happy:Show()
  else
    b.happy:Hide()
  end
end

-- Damage trail -----------------------------------------------------------------------------------------------
-- When health drops, the darker bar under it holds a moment and then slides down to the new value, so a hit is
-- easy to read while the health bar itself shows the truth at once. Gains move it straight along. Hidden
-- numbers can't be compared: there the trail uses the bar's own interpolation where the client has it.
local TRAIL_HOLD, TRAIL_TIME = 0.3, 0.5

function P:ResetTrail(b)
  local t = b and b.trail
  if not t then return end
  t:SetScript("OnUpdate", nil)
  t.anim, t.shown, t.max = nil, nil, nil
end

function P:UpdateTrail(b, cur, maxV)
  local t = b.trail
  if not self.ctx:Get("trail") then
    self:ResetTrail(b)
    t:SetMinMaxValues(0, 1)
    t:SetValue(0)
    return
  end
  if not readable(cur, maxV) then
    self:ResetTrail(b)
    t:SetMinMaxValues(0, maxV)
    if SMOOTH then t:SetValue(cur, SMOOTH) else t:SetValue(cur) end
    return
  end
  if not maxV or maxV <= 0 then
    self:ResetTrail(b)
    t:SetMinMaxValues(0, 1)
    t:SetValue(0)
    return
  end
  t:SetMinMaxValues(0, maxV)
  if not t.shown or t.max ~= maxV or cur >= t.shown or self.ctx:Theme():ReducedMotion() then
    self:ResetTrail(b)
    t.shown, t.max = cur, maxV
    t:SetValue(cur)
    return
  end
  t.goal = cur
  if t.anim then return end -- already sliding: it heads for the new value
  t.anim = true
  local from, elapsed = t.shown, 0
  t:SetScript("OnUpdate", function(self, dt)
    elapsed = elapsed + dt
    if elapsed < TRAIL_HOLD then return end
    local k = math.min(1, (elapsed - TRAIL_HOLD) / TRAIL_TIME)
    k = 1 - (1 - k) * (1 - k)
    self.shown = from + (self.goal - from) * k
    self:SetValue(self.shown)
    if k >= 1 then
      self:SetScript("OnUpdate", nil)
      self.anim = nil
    end
  end)
end

-- Incoming heals ----------------------------------------------------------------------------------------------
-- The game's heal prediction calculator splits heals into yours and everyone else's and keeps them within the
-- missing health; its values may be secret, so they go straight into the two segments. Clients without it:
-- the plain incoming heal totals, clipped by the health bar.
function P:HealSegment(parent)
  local seg = CreateFrame("StatusBar", nil, parent)
  seg:SetFrameLevel(parent:GetFrameLevel() + 1)
  seg:SetMinMaxValues(0, 1)
  seg:SetValue(0)
  seg:Hide()
  return seg
end

local calculator
local function healCalculator()
  if calculator == nil then
    calculator = false
    if CreateUnitHealPredictionCalculator and UnitGetDetailedHealPrediction then
      local ok, c = pcall(CreateUnitHealPredictionCalculator)
      if ok and c then
        pcall(function() c:SetIncomingHealClampMode(Enum.UnitIncomingHealClampMode.MissingHealth) end)
        calculator = c
      end
    end
  end
  return calculator or nil
end

function P:UpdateHeals(b)
  local h = b and b.heals
  if not h or b.preview then return end
  self:UpdateAbsorbs(b)
  if not self.ctx:Get("incomingHeals") or not active(b) then
    -- Zero, not only hidden: the shield segment hangs off the end of these.
    h.mine:SetValue(0)
    h.others:SetValue(0)
    h.mine:Hide()
    h.others:Hide()
    return
  end
  local unit = b.unit
  local c = healCalculator()
  local ok = c and pcall(function()
    UnitGetDetailedHealPrediction(unit, "player", c)
    local maxV = c:GetMaximumHealth()
    local _, mine, others = c:GetIncomingHeals()
    h.mine:SetMinMaxValues(0, maxV)
    h.mine:SetValue(mine)
    h.others:SetMinMaxValues(0, maxV)
    h.others:SetValue(others)
  end)
  if not ok and UnitGetIncomingHeals then
    ok = pcall(function()
      local maxV = UnitHealthMax(unit)
      local all, mine = UnitGetIncomingHeals(unit), UnitGetIncomingHeals(unit, "player")
      h.mine:SetMinMaxValues(0, maxV)
      h.others:SetMinMaxValues(0, maxV)
      if readable(all, mine) then
        all, mine = all or 0, mine or 0
        h.mine:SetValue(mine)
        h.others:SetValue(math.max(0, all - mine))
      else
        h.mine:SetValue(0)
        h.others:SetValue(all)
      end
    end)
  end
  h.mine:SetShown(ok and true or false)
  h.others:SetShown(ok and true or false)
end

-- Shields: damage absorbs from the same calculator (or the plain total), after the incoming heals and clipped by
-- the health bar; the bright edge says the shields are bigger than the missing health. Values may be secret.
function P:UpdateAbsorbs(b)
  local seg, edge = b.absorb, b.overAbsorb
  if not seg or b.preview then return end
  if not self.ctx:Get("absorbs") or not active(b) then
    seg:Hide()
    edge:Hide()
    return
  end
  local unit = b.unit
  local c = healCalculator()
  local over
  local ok = c and pcall(function()
    UnitGetDetailedHealPrediction(unit, "player", c)
    local maxV = c:GetMaximumHealth()
    local amount, more = c:GetDamageAbsorbs()
    seg:SetMinMaxValues(0, maxV)
    if type(amount) == "nil" then amount = 0 end
    seg:SetValue(amount)
    over = more
  end)
  if not ok and UnitGetTotalAbsorbs then
    ok = pcall(function()
      seg:SetMinMaxValues(0, UnitHealthMax(unit))
      local total = UnitGetTotalAbsorbs(unit)
      if type(total) == "nil" then total = 0 end
      seg:SetValue(total)
    end)
  end
  seg:SetShown(ok and true or false)
  if ok and type(over) ~= "nil" then
    edge:Show()
    if isSecret(over) then edge:SetAlphaFromBoolean(over, 1, 0) else edge:SetAlpha(over and 1 or 0) end
  else
    edge:Hide()
  end
end

-- keepTrail: a refresh of the same unit (polled frames); otherwise the unit may have changed and the damage
-- trail starts from the new value instead of sliding from the old unit's.
function P:UpdateFrame(b, keepTrail)
  if not active(b) then return end
  if not keepTrail then self:ResetTrail(b) end
  self:UpdateInfo(b)
  self:UpdateColors(b)
  self:UpdateHealth(b)
  self:UpdatePower(b)
  self:UpdatePortrait(b)
  self:UpdateIcons(b)
  self:UpdateCombo(b)
  self:UpdateHappiness(b)
  self:UpdateRange(b)
end

function P:UpdateUnit(id, keepTrail) self:UpdateFrame(self.buttons[id], keepTrail) end

function P:UpdateAll()
  for _, b in pairs(self.buttons) do self:UpdateFrame(b) end
end

U.Shared.active = active
U.Shared.setRaidIcon = setRaidIcon
U.Shared.petHappiness = petHappiness
