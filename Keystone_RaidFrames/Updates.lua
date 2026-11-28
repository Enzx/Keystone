-- Keystone raid frames: keeping a real cell up to date from the unit its header gave it: name and color, health,
-- its text and the status word, incoming heals and shields, the power bar, icons, highlights, the units of the
-- debuff highlight, the centre debuff and your buffs, range and ready check. A pet's cell (f.pet) shows its name,
-- health, heals, the Dead word, aggro, your-target edge, raid marker and range; nothing of a member's role, rank,
-- power, ready check or auras.
--
-- The game may hand back unit data as secret values. Those go straight to widgets (bars, texts, alpha) and are
-- never compared, computed on or branched on: K.IsSecret and K.Readable are asked first, and a flag the game
-- hides counts as false.
local _, R = ...
local Model, P = R.Model, R.Plugin
local K = LibStub("Keystone-1.0")
local isSecret, readable = K.IsSecret, K.Readable

local function truthy(v)
  if isSecret(v) then return false end
  return v and true or false
end
R.Shared.truthy = truthy

-- A cell showing a unit: a real cell (not the test raid's) with a token, whose unit exists.
local function live(f)
  return f and f.token and not f.preview and truthy(UnitExists(f.token))
end

-- At once: a bar takes the game's values as they are; a readable empty maximum shows an empty bar.
local function setBar(b, value, maxV)
  if readable(maxV) and (not maxV or maxV <= 0) then
    b:SetMinMaxValues(0, 1)
    b:SetValue(0)
    return
  end
  b:SetMinMaxValues(0, maxV)
  b:SetValue(value)
end

-- The unit's class token when the game shows it.
local function classOf(unit)
  local _, class = UnitClass(unit)
  if readable(class) then return class end
end

-- The unit's assigned role (TANK, HEALER, DAMAGER, NONE), or nil when the game hides it.
local function roleOf(unit)
  if not UnitGroupRolesAssigned then return nil end
  local ok, role = pcall(UnitGroupRolesAssigned, unit)
  if ok and readable(role) then return role end
end

-- The token a header gave a cell (its "unit" attribute), kept as f.token: never f.unit, which the game's own
-- templates read. P.byToken finds the cell for a unit event.
function P:SetCellToken(f, token)
  if type(token) ~= "string" then token = nil end
  local old = f.token
  if old == token then return end
  if old and self.byToken[old] == f then self.byToken[old] = nil end
  f.token = token
  if token then self.byToken[token] = f end
  self:PointDispel(f)
  self:PointAuras(f)
  self:UpdateCell(f)
end

function P:UpdateName(f)
  if not live(f) then return end
  self:SetCellName(f, (UnitName(f.token)))
end

-- Feign death and a resurrection on its way, where the client has the calls (else never).
local function feigning(unit) return UnitIsFeignDeath and truthy(UnitIsFeignDeath(unit)) or false end
local function rezzing(unit) return UnitHasIncomingResurrection and truthy(UnitHasIncomingResurrection(unit)) or false end

-- The status word (Model.Status) and the health color: gray while offline, dead or a ghost. A pet is only ever
-- dead.
function P:UpdateColor(f)
  if not live(f) then return end
  local unit = f.token
  local word
  if f.pet then
    word = Model.Status(false, truthy(UnitIsDead(unit)))
  else
    local offline = not truthy(UnitIsConnected(unit))
    local dead, ghost = truthy(UnitIsDead(unit)), truthy(UnitIsGhost(unit))
    local afk = self.ctx:Get("afk") and UnitIsAFK and truthy(UnitIsAFK(unit))
    local feign = feigning(unit)
    f.feign = feign
    word = Model.Status(offline, dead, ghost, afk, feign, (dead or ghost) and rezzing(unit))
  end
  self:SetStatus(f, word)
  if Model.GRAYED[word or ""] then
    self:PaintGray(f)
  else
    self:PaintHealth(f, self:HealthRGB(classOf(unit)))
  end
end

function P:UpdateHealth(f)
  if not live(f) then return end
  local unit = f.token
  local cur, maxV = UnitHealth(unit), UnitHealthMax(unit)
  setBar(f.health, cur, maxV)
  self:UpdateColor(f)
  self:SetHealthText(f, cur, maxV, unit)
  self:UpdateHeals(f)
end

-- Feign death is an aura: on UNIT_AURA only the change of it redoes the word (RaidFrames.lua registers it only
-- where the client has UnitIsFeignDeath).
function P:UpdateFeign(f)
  if not live(f) or f.pet then return end
  if feigning(f.token) ~= (f.feign or false) then self:UpdateColor(f) end
end

-- Incoming heals and shields -------------------------------------------------------------------------------------
-- The host's heal prediction (K.HealPrediction: the game's calculator, which splits heals into yours and everyone
-- else's and keeps them within the missing health, and the shields; the plain totals without it). Its values may be
-- secret, so they go straight into the segments; a setting off puts its segments at 0, so the shields sit right
-- after the health. Without either call the segments stay off. A value is never tested for truth (a secret one
-- can't be): only its type is asked.
local function given(v, on)
  if not on or type(v) == "nil" then return 0 end
  return v
end
local function fillHeals(f, mine, others, absorb, maxV, heals, shields)
  f.mine:SetMinMaxValues(0, maxV)
  f.mine:SetValue(given(mine, heals))
  f.others:SetMinMaxValues(0, maxV)
  f.others:SetValue(given(others, heals))
  f.absorb:SetMinMaxValues(0, maxV)
  f.absorb:SetValue(given(absorb, shields))
end

function P:UpdateHeals(f)
  if not live(f) then return end
  local ctx = self.ctx
  local heals, shields = ctx:Get("incomingHeals") and true or false, ctx:Get("absorbs") and true or false
  local ok = false
  if heals or shields then
    local mine, others, absorb, maxV = K.HealPrediction(f.token)
    ok = type(maxV) ~= "nil" and pcall(fillHeals, f, mine, others, absorb, maxV, heals, shields) or false
  end
  f.mine:SetShown(ok and heals)
  f.others:SetShown(ok and heals)
  f.absorb:SetShown(ok and shields)
end

-- Power -------------------------------------------------------------------------------------------------------------
-- The power bar shows by the Power bar setting and the member's role; turning it on or off lays the cell out again
-- (its parts are not protected, so this works in combat too).
function P:UpdatePower(f)
  if not live(f) then return end
  local unit = f.token
  local mode = self.ctx:Get("power")
  local want = not f.pet and Model.PowerShown(mode, mode == "healers" and roleOf(unit) or nil)
  if want ~= f.powerOn then
    f.powerOn = want
    self:LayoutCell(f)
  end
  if not want then return end
  local ptype, token = UnitPowerType(unit)
  setBar(f.power, UnitPower(unit, ptype), UnitPowerMax(unit, ptype))
  self:PaintPower(f, readable(token) and token or nil)
end

-- Icons and highlights ------------------------------------------------------------------------------------------
function P:UpdateIcons(f)
  if not live(f) then return end
  local ctx, unit = self.ctx, f.token
  self:SetRole(f, ctx:Get("roleIcon") and not f.pet and roleOf(unit) or nil)
  local lead
  if ctx:Get("leaderIcon") and not f.pet and IsInGroup() then
    if truthy(UnitIsGroupLeader(unit)) then lead = "leader"
    elseif UnitIsGroupAssistant and truthy(UnitIsGroupAssistant(unit)) then lead = "assist" end
  end
  self:SetLeader(f, lead)
  local index
  if ctx:Get("raidMarker") then index = GetRaidTargetIndex(unit) end
  self:SetMarker(f, readable(index) and index or nil)
end

-- Aggro: the game's threat situation for one unit is readable on this client (X-Perl); 2 and up means enemies are
-- attacking it.
function P:UpdateAggro(f)
  if not live(f) then return end
  local on = false
  if self.ctx:Get("hlAggro") and UnitThreatSituation then
    local s = UnitThreatSituation(f.token)
    on = readable(s) and s ~= nil and s >= 2
  end
  self:SetAggro(f, on)
end

function P:UpdateTarget(f)
  if not live(f) then return end
  self:SetTargeted(f, self.ctx:Get("hlTarget") and truthy(UnitIsUnit(f.token, "target")))
end

-- Points the debuff highlight at the cell's unit with the setting's filter: "HARMFUL|RAID" is the game's own list
-- of debuffs you can remove; "any" takes every debuff with a type (the slot's candidate filter). The container
-- follows the unit's auras by itself; a cell without a unit, or the setting off, turns it off.
local function pointDispel(c, unit, on, filter)
  c:SetAuraSlotFilterString(R.Shared.DISPEL_SLOT, filter)
  c:SetUnit(unit or "none")
  c:SetEnabled(on)
  c:UpdateAllAuras()
end

function P:PointDispel(f)
  local c = f.dispel
  if not c then return end
  local mode = self.ctx:Get("dispel")
  local on = f.token ~= nil and mode ~= "off"
  local ok, err = pcall(pointDispel, c, on and f.token or nil, on, mode == "mine" and "HARMFUL|RAID" or "HARMFUL")
  if not ok and not self.dispelPointFailed then
    self.dispelPointFailed = true
    self.ctx:Log("WARN", "debuff highlight couldn't follow its unit: " .. tostring(err))
  end
end

-- Range: the game's group range check (about 40 yards) is hidden from addons on this client; a hidden answer goes
-- to the cell's alpha as it is. A readable answer the game says it didn't check counts as in range.
function P:UpdateRange(f)
  if not live(f) then return end
  local ctx, unit = self.ctx, f.token
  if not ctx:Get("rangeFade") or truthy(UnitIsUnit(unit, "player")) then
    f:SetAlpha(1)
    return
  end
  local inRange, checked = UnitInRange(unit)
  local out = ctx:Get("rangeAlpha")
  if isSecret(inRange) then
    if not pcall(f.SetAlphaFromBoolean, f, inRange, 1, out) then f:SetAlpha(1) end
  elseif readable(checked) and checked == false then
    f:SetAlpha(1)
  else
    f:SetAlpha(inRange and 1 or out)
  end
end

-- Ready check: P.readyCheck is "running" from READY_CHECK, "over" for a few seconds after it ends (the marks stay,
-- those still waiting shown as not ready), nil otherwise (RaidFrames.lua).
function P:UpdateReady(f)
  if not live(f) then return end
  local status
  if f.pet then
    status = nil
  elseif self.readyCheck == "running" and self.ctx:Get("readyIcon") and GetReadyCheckStatus then
    status = GetReadyCheckStatus(f.token)
    if not readable(status) then status = nil end
  elseif self.readyCheck == "over" then
    status = f.readyStatus == "waiting" and "notready" or f.readyStatus
  end
  self:SetReady(f, status)
end

-- Everything, after the unit behind the cell changed or the cell appeared.
function P:UpdateCell(f)
  if not live(f) then return end
  self:UpdateName(f)
  self:UpdateHealth(f)
  self:UpdatePower(f)
  self:UpdateIcons(f)
  self:UpdateAggro(f)
  self:UpdateTarget(f)
  self:UpdateReady(f)
  self:UpdateRange(f)
end

-- A unit's pet came, went or changed: the cell showing that pet's token (the header moves the cells by itself when
-- the pets come and go; the same token can mean a new pet).
function P:PetChanged(owner)
  local f = self.byToken[Model.PetToken(owner) or ""]
  if f then self:UpdateCell(f) end
end

-- Every real cell with a unit.
function P:EachLive(fn)
  for _, f in ipairs(self.cells or {}) do
    if live(f) then fn(self, f) end
  end
end

function P:UpdateAll() self:EachLive(self.UpdateCell) end

-- The cell's tooltip: the game's unit tooltip, then what clicking does (the host's builder applies Tooltip and
-- Tooltips in combat).
function P:ShowTip(f)
  if not live(f) then return end
  local tip = self.ctx:Tooltip(f, { unit = f.token })
  tip:Hint("LeftButton", nil, "Target")
  tip:Hint("RightButton", nil, "Open the unit menu")
  tip:Show()
end
