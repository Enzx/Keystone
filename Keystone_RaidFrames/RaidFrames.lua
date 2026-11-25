-- Keystone plugin: raid frames. The raid in secure group headers, one per raid group (and one for the pets), inside
-- one panel placed in Keystone's mover, or one panel per group; cells drawn by Keystone in the theme's look; a test
-- raid for setting them up alone; Blizzard's raid frames hidden (docs/RAIDFRAMES.md).
--
-- The game may hand back unit data as secret values: those go straight to widgets and are never compared or used
-- in arithmetic. Secure frames (headers, their buttons, the panel) are changed only out of combat, through
-- ctx:Secure.
--
-- This file: the events, enable and disable, and setting changes; the other parts are in the files listed in
-- Keystone_RaidFrames.toc.
local _, R = ...
local Model, P = R.Model, R.Plugin

-- Events --------------------------------------------------------------------------------------------------------
-- Every token a header can give a button: you and your party (Show in a party), and the raid.
local TOKENS = { "player", "party1", "party2", "party3", "party4" }
for i = 1, Model.MAX do TOKENS[#TOKENS + 1] = "raid" .. i end
-- And every token the pets' header can give: yours, your party's and the raid's pets.
local PET_TOKENS = {}
for _, owner in ipairs(TOKENS) do PET_TOKENS[#PET_TOKENS + 1] = Model.PetToken(owner) end

local function eventValid(ev)
  if C_EventUtils and C_EventUtils.IsEventValid then return C_EventUtils.IsEventValid(ev) end
  return true
end

-- A unit event for every token, two tokens per registration (as X-Perl registers them on this client), handed to
-- the cell showing the token (P.byToken). Registered once, on enable: nothing is registered while the roster
-- changes, which is when this client may drop a registration made during the event being dispatched. tokens:
-- TOKENS unless given. Returns the handler, by which ctx:UnregisterEvent finds these registrations alone.
local function onTokens(ctx, event, method, tokens)
  if not eventValid(event) then return end
  tokens = tokens or TOKENS
  local function fire(_, unit)
    local f = P.byToken[unit]
    if f then P[method](P, f) end
  end
  for i = 1, #tokens, 2 do
    local second = tokens[i + 1]
    ctx:RegisterUnitEvent(event, second and { tokens[i], second } or tokens[i], fire)
  end
  return fire
end

local UNIT_EVENTS = {
  UNIT_HEALTH = "UpdateHealth", UNIT_MAXHEALTH = "UpdateHealth",
  UNIT_CONNECTION = "UpdateColor", UNIT_FLAGS = "UpdateColor",
  UNIT_NAME_UPDATE = "UpdateCell",
  UNIT_HEAL_PREDICTION = "UpdateHeals", UNIT_ABSORB_AMOUNT_CHANGED = "UpdateHeals",
  UNIT_THREAT_SITUATION_UPDATE = "UpdateAggro",
}
local POWER_EVENTS = { "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER" }

-- The power events only while a power bar can show (40 members' mana ticks are many events).
function P:RegisterPowerEvents()
  local ctx = self.ctx
  for _, ev in ipairs(POWER_EVENTS) do ctx:UnregisterEvent(ev) end
  if ctx:Get("power") == "off" then return end
  for _, ev in ipairs(POWER_EVENTS) do onTokens(ctx, ev, "UpdatePower") end
end

-- The pets' events only while the pets show: their health, heals and aggro for every pet token, and UNIT_PET (a
-- unit's pet came, went or changed: the header moves the cells by itself, the cell showing that token refreshes).
local PET_EVENTS = {
  UNIT_HEALTH = "UpdateHealth", UNIT_MAXHEALTH = "UpdateHealth", UNIT_NAME_UPDATE = "UpdateCell",
  UNIT_HEAL_PREDICTION = "UpdateHeals", UNIT_ABSORB_AMOUNT_CHANGED = "UpdateHeals",
  UNIT_THREAT_SITUATION_UPDATE = "UpdateAggro",
}
local function petChanged(_, owner) if type(owner) == "string" then P:PetChanged(owner) end end
function P:RegisterPetEvents()
  local ctx = self.ctx
  for ev, fn in pairs(self.petHandlers or {}) do ctx:UnregisterEvent(ev, fn) end
  self.petHandlers = {}
  ctx:UnregisterEvent("UNIT_PET", petChanged)
  if not ctx:Get("pets") then return end
  for ev, method in pairs(PET_EVENTS) do self.petHandlers[ev] = onTokens(ctx, ev, method, PET_TOKENS) end
  ctx:RegisterEvent("UNIT_PET", petChanged)
end

-- An event whose first argument is a unit: the cell showing it, if any.
local function forUnit(method)
  return function(_, unit)
    local f = type(unit) == "string" and P.byToken[unit]
    if f then P[method](P, f) end
  end
end

-- Ready check: the marks while it runs, and for a few seconds after it ends (see P:UpdateReady).
local READY_KEPT = 6
function P:ReadyCheck(state)
  local ctx = self.ctx
  self.readyCheck = state
  if self.readyTimer then
    ctx:CancelTimer(self.readyTimer)
    self.readyTimer = nil
  end
  self:EachLive(self.UpdateReady)
  if state == "over" then
    self.readyTimer = ctx:After(READY_KEPT, function()
      P.readyTimer, P.readyCheck = nil, nil
      P:EachLive(P.UpdateReady)
    end)
  end
end

function P:RegisterEvents(ctx)
  for ev, method in pairs(UNIT_EVENTS) do onTokens(ctx, ev, method) end
  -- Feign death is an aura: where the client can tell it, each aura change checks it (P:UpdateFeign).
  if UnitIsFeignDeath then onTokens(ctx, "UNIT_AURA", "UpdateFeign") end
  self.petHandlers = nil
  self:RegisterPowerEvents()
  self:RegisterPetEvents()
  ctx:RegisterEvent("PLAYER_FLAGS_CHANGED", forUnit("UpdateColor")) -- AFK
  -- A resurrection cast on a dead member, or no longer: the word Resurrecting (where the client has the call).
  if UnitHasIncomingResurrection and eventValid("INCOMING_RESURRECT_CHANGED") then
    ctx:RegisterEvent("INCOMING_RESURRECT_CHANGED", forUnit("UpdateColor"))
  end
  -- Icons made while auras were secret take the swipe setting once they aren't.
  ctx:RegisterEvent("PLAYER_REGEN_ENABLED", function() P:RestyleAurasWaiting() end)
  if eventValid("ADDON_RESTRICTION_STATE_CHANGED") then
    ctx:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED", function() P:RestyleAurasWaiting() end)
  end
  -- Members joining, leaving or moving: the headers move the units by themselves (in combat too); the cells refresh,
  -- and the cell size follows the raid's size.
  ctx:RegisterEvent("GROUP_ROSTER_UPDATE", function()
    P:CheckBand()
    P:UpdateAll()
    P:CatchBlizzard()
  end, { coalesce = 0.1 })
  for _, ev in ipairs({ "PARTY_LEADER_CHANGED", "PLAYER_ROLES_ASSIGNED" }) do
    if eventValid(ev) then
      ctx:RegisterEvent(ev, function()
        P:EachLive(P.UpdateIcons)
        P:EachLive(P.UpdatePower)
      end, { coalesce = 0.2 })
    end
  end
  ctx:RegisterEvent("RAID_TARGET_UPDATE", function() P:EachLive(P.UpdateIcons) end)
  ctx:RegisterEvent("PLAYER_TARGET_CHANGED", function() P:EachLive(P.UpdateTarget) end)
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    P:CheckBand()
    P:UpdateAll()
  end)
  ctx:RegisterEvent("READY_CHECK", function() P:ReadyCheck("running") end)
  ctx:RegisterEvent("READY_CHECK_CONFIRM", forUnit("UpdateReady"))
  ctx:RegisterEvent("READY_CHECK_FINISHED", function() P:ReadyCheck("over") end)
  -- One shared ticker for the range fade of every cell.
  ctx:Ticker(0.2, function() P:EachLive(P.UpdateRange) end)

  -- The test raid is for setting up, not for a fight: it ends as combat starts, and when the player is done, that
  -- is when neither the settings window nor the mover is open any more (Model.TestKept).
  ctx:RegisterEvent("PLAYER_REGEN_DISABLED", function() if P.testOn then P:EndTest() end end)
  ctx:Listen("KS_MOVER_MODE", function(_, on)
    P.moverOn = on and true or false
    if P.testOn and not Model.TestKept(P.settingsShown, P.moverOn) then P.testOn = false end
    P:SyncPreview()
  end)
  ctx:Listen("KS_SETTINGS_WINDOW", function(_, shown)
    P.settingsShown = shown and true or false
    if P.testOn and not Model.TestKept(P.settingsShown, ctx:InMoverMode()) then P:EndTest() end
  end)
end

-- Lifecycle -------------------------------------------------------------------------------------------------------
-- The role preset's inherited defaults (Options.lua) read the settings through ctx from here on.
function P:OnInitialize(ctx)
  self.ctx = ctx
end

-- Every cell's look and contents again (the aura icons' units, filters and swipe too), and the test raid.
function P:RestyleAll()
  for _, f in ipairs(self.cells or {}) do
    self:StyleCell(f)
    self:PointDispel(f)
    self:PointAuras(f)
  end
  self:RestyleAuras()
  self:UpdateAll()
  self:FillPreview()
end

-- The aura icons' sizes and places on every real cell. Out of combat (ctx:Secure).
function P:PlaceAllAuras()
  for _, f in ipairs(self.cells or {}) do self:PlaceAuras(f) end
end

-- The panels, the headers, Blizzard's frames, the cells. Out of combat (ctx:Secure).
function P:ApplyAll()
  self:MakePanels()
  self:ApplyHeaders()
  self:ApplyBlizzard()
  self:RestyleAll()
  self:SyncPreview()
end

function P:OnEnable(ctx)
  self.ctx = ctx
  self.enabled = true
  self.byToken = self.byToken or {}
  self.moverOn = ctx:InMoverMode() and true or false
  self:RegisterEvents(ctx)
  ctx:Themed(nil, function() P:RestyleAll() end)
  -- Secure frames are made and changed only out of combat; enabled in combat, the raid frames appear when it ends.
  ctx:Secure(function() P:ApplyAll() end)
end

function P:OnDisable(ctx)
  self.enabled = false
  self.testOn = false
  self.readyCheck = nil
  self:SetPreview(false)
  -- Queued from OnDisable, so in combat it is kept through teardown and runs when combat ends.
  ctx:Secure(function()
    P:HideHeaders()
    P:ApplyBlizzard()
  end)
end

-- Setting changes -------------------------------------------------------------------------------------------------
-- What each option's change redoes, from its refresh field (Options.lua).
local REFRESH = {}
local function collect(list)
  for _, o in ipairs(list) do
    if o.type == "group" then collect(o.children) elseif o.key then REFRESH[o.key] = o.refresh end
  end
end
collect(P.options)

function P:OnSettingChanged(ctx, key)
  local what = REFRESH[key]
  if what == "visibility" then
    self:ApplyVisibility()
    return
  end
  if what == "blizzard" then
    ctx:Secure(function() P:ApplyBlizzard() end)
    return
  end
  if what == "pets" then
    self:RegisterPetEvents()
    what = "layout"
  end
  if what == "layout" or what == "power" then self:RegisterPowerEvents() end
  if what == "layout" then ctx:Secure(function() P:ApplyHeaders() end) end
  -- The power bar's room at the bottom moves the icons placed there too.
  if what == "places" or what == "power" then ctx:Secure(function() P:PlaceAllAuras() end) end
  self:RestyleAll()
end
