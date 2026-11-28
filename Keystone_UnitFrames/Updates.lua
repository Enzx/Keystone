-- Keystone unit frames: keeping a frame up to date: health, power, colors, name and level, portrait, icons,
-- combo points, pet happiness, the damage trail, incoming heals and shields.
local _, U = ...
local Model, P = U.Model, U.Plugin
local K = LibStub("Keystone-1.0")
local isSecret = U.Shared.isSecret
local readable = U.Shared.readable
local truthy = U.Shared.truthy
local GRAY = U.Shared.GRAY
local hexRGB = U.Shared.hexRGB
local healthColor = U.Shared.healthColor
local healthPoints = U.Shared.healthPoints
local frameRule = U.Shared.frameRule
local levelColor = U.Shared.levelColor
local setBar = U.Shared.setBar
local setValueText = U.Shared.setValueText
local scaleTo100 = U.Shared.scaleTo100
local CLASS_ICONS = U.Shared.CLASS_ICONS
local cropPortrait = U.Shared.cropPortrait

local LEADER_ICON = "Interface\\GroupFrame\\UI-Group-LeaderIcon"
local ASSIST_ICON = "Interface\\GroupFrame\\UI-Group-AssistantIcon"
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

-- The game's own percent of a unit's health or power, for texts when the numbers are hidden (setValueText).
local function healthPercent(unit) return UnitHealthPercent(unit, false, scaleTo100()) end
local function powerPercent(unit, ptype) return UnitPowerPercent(unit, ptype, false, scaleTo100()) end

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
  self:SetHealthText(b, cur, maxV, healthPercent)
end

-- What the frame's column shows (Tiles, with the percent in its own column): a Model.COLUMN_TEXTS value; nil
-- when the frame has no column.
function P:ColumnText(b)
  local tiles = b.pieces and b.pieces.tiles
  if not tiles or b.tilesPercent ~= "column" then return nil end
  return self:Opt(b.def, "columnText")
end

-- The health text in the frame's preset; with the percent in its own column (Tiles) the bar shows the rest of
-- the preset, and "Percent: off" leaves the percent out. pctFn(unit): the game's percent, for hidden numbers.
function P:SetHealthText(b, cur, maxV, pctFn)
  local def = b.def
  local tiles = b.pieces and b.pieces.tiles
  local percent = tiles and b.tilesPercent or self:Opt(def, "percent")
  local column = self:ColumnText(b)
  local preset = Model.BarPreset(Model.FramePreset(self:Opt(def, "healthText"), frameKind(def)), percent, column)
  setValueText(b.hp, preset, cur, maxV, pctFn, self:Opt(def, "healthTemplate"), b.unit)
  if b.pct:IsShown() then setValueText(b.pct, column or "percent", cur, maxV, pctFn, nil, b.unit) end
end

function P:UpdatePower(b)
  if not active(b) then return end
  local unit = b.unit
  local ptype = UnitPowerType(unit)
  local cur, maxV = UnitPower(unit, ptype), UnitPowerMax(unit, ptype)
  setBar(b.power, cur, maxV)
  self:PaintPower(b, unit, ptype, cur, maxV)
  -- A unit without power (many creatures) shows no "0 / 0". Its maximum may be hidden in combat: then what was
  -- last seen holds, for as long as the frame shows the same unit.
  local guid = UnitGUID(unit)
  if readable(guid) and guid ~= b.powerGuid then b.powerGuid, b.noPower = guid, nil end
  if readable(maxV) then b.noPower = Model.NoPower(maxV) end
  if b.noPower then
    b.pp:SetText("")
    b.ppct:SetText("")
    return
  end
  if b.pp:IsShown() then setValueText(b.pp, self:Opt(b.def, "powerText"), cur, maxV, powerPercent, nil, unit, ptype) end
  if b.ppct:IsShown() then setValueText(b.ppct, self:ColumnText(b) or "percent", cur, maxV, powerPercent, nil, unit, ptype) end
end

-- A cast bar on the name tile covers the name and the tag (CoverName) until it hides, whatever the colors set.
local function keepCovered(self, b)
  local cb = self.casts[b.def.id]
  if cb and cb.attached == "name" and cb:IsShown() then self:CoverName(cb) end
end

-- A tapped mob: the name dimmed and the "Tapped" tag shown. A hidden tapped flag goes to their alphas as it is.
local function tappedFromBoolean(b, tapped)
  b.name:SetAlphaFromBoolean(tapped, 0.6, 1)
  b.tag:SetAlphaFromBoolean(tapped, 1, 0)
end

-- The name's and the tag's alpha for the tapped state UpdateColors found (b.tapped readable, b.hTapped hidden).
-- Also when a cast bar stops covering the name (CoverName).
function P:TappedAlpha(b)
  local tapped = b.hTapped
  if type(tapped) ~= "nil" and pcall(tappedFromBoolean, b, tapped) then return end
  b.name:SetAlpha(b.tapped and 0.6 or 1)
  b.tag:SetAlpha(b.tapped and 1 or 0)
end

-- Fills a table kept on the frame (no new table per update).
local function fill3(t, r, g, bl)
  t = t or {}
  t[1], t[2], t[3] = r, g, bl
  return t
end

-- Health color: gray when dead or offline; class or reaction color; the tapped color for a mob another player
-- hit first (no XP, loot or quest credit). When the game hides the tapped flag, the gray goes through a color
-- curve and the tag through its alpha, so it still works in combat.
function P:UpdateColors(b)
  if not active(b) then return end
  local ctx, unit = self.ctx, b.unit
  local r, g, bl
  local rule
  b.lifeless = lifeless(unit)
  if b.lifeless then
    r, g, bl = GRAY[1], GRAY[2], GRAY[3]
  else
    r, g, bl = healthColor(b.def, unit)
    rule = frameRule(b, "healthRule", healthPoints, r, g, bl)
    if not r then r, g, bl = Model.EvalPoints(Model.GRADIENT, 1) end
  end
  self:UpdatePlate(b)

  local tr, tg, tb = hexRGB(P:Get("tappedColor"))
  local tapped = UnitIsTapDenied and UnitIsTapDenied(unit)
  local tagOn = P:Get("tappedTag")
  b.hBase, b.hTappedRGB = fill3(b.hBase, r, g, bl), fill3(b.hTappedRGB, tr, tg, tb)
  b.hRule, b.hPoints = rule, rule and rule.points
  if isSecret(tapped) then
    b.tapped = nil
    b.hTapped = tapped
    b.tag:SetText(tagOn and "Tapped" or "")
    self:TappedAlpha(b)
    keepCovered(self, b)
    self:PaintHealth(b)
    return
  end
  b.hTapped = nil
  b.tapped = tapped and true or false
  if b.tapped then
    fill3(b.hBase, tr, tg, tb)
    b.hRule, b.hPoints = nil, nil
  end
  self:PaintHealth(b)
  self:TappedAlpha(b)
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
  -- The elite mark in every look (Elite.lua): the classification as the game lets it be read.
  b.classification = readable(class) and class or nil
  self:UpdateElite(b)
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

-- The 3D portrait: a model over the portrait's square, made the first time it is wanted. It takes the portrait's
-- parent (the frame, or the portrait's tile in Tiles), one level up, so it sits in the same place in every look.
local function portraitModel(b)
  local m = b.model
  if not m then
    m = CreateFrame("PlayerModel", nil, b)
    b.model = m
  end
  local parent = b.portrait:GetParent()
  if m:GetParent() ~= parent then m:SetParent(parent) end
  m:SetFrameLevel(parent:GetFrameLevel() + 1)
  m:ClearAllPoints()
  m:SetAllPoints(b.portrait)
  return m
end

-- False only when the game says no, readably: a hidden answer (in combat) still tries the model.
local function notNo(v) return not (readable(v) and not v) end

local function hideModel(b)
  if b.model then
    b.model:Hide()
    b.model.guid = nil
  end
  if b.portrait then b.portrait:SetAlpha(1) end
end

-- Draws a frame's portrait for unit (P:UpdatePortrait, and the samples with "player"). Portrait 3D shows the unit's
-- model, facing the camera, head and shoulders; the round portrait of the Blizzard look (a model can't be cut round)
-- and a unit too far away to have a model show the picture instead. The picture's texture stays shown, at no
-- opacity, under a model, so the frame keeps its portrait slot. The model is loaded again only for another unit
-- or when forced (the game says the model or portrait changed): a refresh leaves its idle animation running.
function P:DrawPortrait(b, unit, force)
  if not b.portrait or not b.portrait:IsShown() then return hideModel(b) end
  local mode = self:Opt(b.def, "portrait")
  if mode == "3d" and not b.ringOn and notNo(UnitIsVisible(unit)) and notNo(UnitIsConnected(unit)) then
    local m = portraitModel(b)
    local guid = UnitGUID(unit)
    local same = readable(guid) and guid ~= nil and guid == m.guid
    if force or not same or not m:IsShown() then
      m.guid = readable(guid) and guid or nil
      m:SetUnit(unit)
      m:SetPortraitZoom(1)
      m:SetCamDistanceScale(1)
      m:SetPosition(0, 0, 0)
    end
    m:Show()
    b.portrait:SetAlpha(0)
    return
  end
  hideModel(b)
  local _, class = UnitClass(unit)
  local coords = CLASS_ICON_TCOORDS and readable(class) and class and CLASS_ICON_TCOORDS[class]
  if mode == "class" and truthy(UnitIsPlayer(unit)) and coords then
    b.portrait:SetTexture(CLASS_ICONS)
    b.portrait:SetTexCoord(coords[1] + 0.015, coords[2] - 0.015, coords[3] + 0.015, coords[4] - 0.015)
  else
    SetPortraitTexture(b.portrait, unit)
    cropPortrait(b)
  end
end

function P:UpdatePortrait(b, force)
  if not active(b) then return end
  self:DrawPortrait(b, b.unit, force)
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
  local unit = b.unit
  if b.leader then
    -- The leader's crown; in a raid an assistant's mark (the raid frames' "Leader and assist" too).
    local kind
    if self:Opt(b.def, "leaderIcon") and IsInGroup() then
      if truthy(UnitIsGroupLeader(unit)) then kind = LEADER_ICON
      elseif IsInRaid() and UnitIsGroupAssistant and truthy(UnitIsGroupAssistant(unit)) then kind = ASSIST_ICON end
    end
    if kind then b.leader:SetTexture(kind) end
    b.leader:SetShown(kind ~= nil)
  end
  local index
  if self:Opt(b.def, "raidMarker") then index = GetRaidTargetIndex(unit) end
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
  if self:Get("petHappiness") and truthy(UnitExists("pet")) then happiness = petHappiness() end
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

-- The slide, as the trail's OnUpdate: from t.from to t.goal, after holding TRAIL_HOLD seconds.
local function trailStep(t, dt)
  t.elapsed = t.elapsed + dt
  if t.elapsed < TRAIL_HOLD then return end
  local k = math.min(1, (t.elapsed - TRAIL_HOLD) / TRAIL_TIME)
  k = 1 - (1 - k) * (1 - k)
  t.shown = t.from + (t.goal - t.from) * k
  t:SetValue(t.shown)
  if k >= 1 then
    t:SetScript("OnUpdate", nil)
    t.anim = nil
  end
end

function P:UpdateTrail(b, cur, maxV)
  local t = b.trail
  if not self:Get("trail") then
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
  t.from, t.elapsed = t.shown, 0
  t:SetScript("OnUpdate", trailStep)
end

-- Incoming heals ----------------------------------------------------------------------------------------------
-- The host's heal prediction (K.HealPrediction: the game's calculator splits heals into yours and everyone else's
-- and keeps them within the missing health; without it the plain totals, clipped by the health bar). Its values may
-- be secret, so they go straight into the segments; nil where the client has neither.
function P:HealSegment(parent)
  local seg = CreateFrame("StatusBar", nil, parent)
  seg:SetFrameLevel(parent:GetFrameLevel() + 1)
  seg:SetMinMaxValues(0, 1)
  seg:SetValue(0)
  seg:Hide()
  return seg
end

-- A segment at the game's values as they come (they may be secret: straight to the bar; pcall, as it may refuse).
local function setSegment(seg, value, maxV)
  seg:SetMinMaxValues(0, maxV)
  seg:SetValue(value)
end
local function setHeals(h, mine, others, maxV)
  setSegment(h.mine, mine, maxV)
  setSegment(h.others, others, maxV)
end

function P:UpdateHeals(b)
  local h = b and b.heals
  if not h or b.preview then return end
  self:UpdateAbsorbs(b)
  if not self:Get("incomingHeals") or not active(b) then
    -- Zero, not only hidden: the shield segment hangs off the end of these.
    h.mine:SetValue(0)
    h.others:SetValue(0)
    h.mine:Hide()
    h.others:Hide()
    return
  end
  local mine, others, _, maxV = K.HealPrediction(b.unit)
  local ok = type(maxV) ~= "nil" and pcall(setHeals, h, mine, others, maxV)
  h.mine:SetShown(ok and true or false)
  h.others:SetShown(ok and true or false)
end

-- Shields: damage absorbs from the same prediction (or the plain total), after the incoming heals and clipped by
-- the health bar; the bright edge says the shields are bigger than the missing health. Values may be secret.
function P:UpdateAbsorbs(b)
  local seg, edge = b.absorb, b.overAbsorb
  if not seg or b.preview then return end
  if not self:Get("absorbs") or not active(b) then
    seg:Hide()
    edge:Hide()
    return
  end
  local _, _, absorb, maxV, over = K.HealPrediction(b.unit)
  local ok = type(maxV) ~= "nil" and pcall(setSegment, seg, absorb, maxV)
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

-- A polled frame on the frames' ticker (a unit with no events of its own: target of target, focus target, party
-- targets): its health and power, which change without an event, and the whole frame only when the unit behind it
-- is someone else (Model.PolledUnitChanged; its GUID may be hidden). The ticker does the range fade itself.
function P:PollFrame(b)
  if not b then return end
  if not active(b) then
    b.polledGuid = nil
    return
  end
  local guid = UnitGUID(b.unit)
  local changed
  changed, b.polledGuid = Model.PolledUnitChanged(b.polledGuid, guid, isSecret(guid))
  if changed then
    self:UpdateFrame(b)
    return
  end
  self:UpdateHealth(b)
  self:UpdatePower(b)
end

function P:UpdateAll()
  for _, b in pairs(self.buttons) do self:UpdateFrame(b) end
end

U.Shared.active = active
U.Shared.setRaidIcon = setRaidIcon
U.Shared.petHappiness = petHappiness
