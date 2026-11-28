-- Keystone plugin: raid frames. The raid in secure group headers, one per raid group (and one for the pets), inside
-- one panel placed in Keystone's mover, or one panel per group; cells drawn by Keystone in the theme's look; a test
-- raid for setting them up alone; Blizzard's raid frames hidden (docs/RAIDFRAMES.md).
--
-- The game may hand back unit data as secret values: those go straight to widgets and are never compared or used
-- in arithmetic. Secure frames (headers, their buttons, the panel) are changed only out of combat, through
-- ctx:Secure.
--
-- This file: the events, enable and disable, and setting changes (the routes, batched to the next frame); the
-- other parts are in the files listed in Keystone_RaidFrames.toc.
local _, R = ...
local Model, P = R.Model, R.Plugin
local K = LibStub("Keystone-1.0")

-- Events --------------------------------------------------------------------------------------------------------
-- Every token a header can give a button: you and your party (Show in a party), and the raid.
local TOKENS = { "player", "party1", "party2", "party3", "party4" }
for i = 1, Model.MAX do TOKENS[#TOKENS + 1] = "raid" .. i end
-- And every token the pets' header can give: yours, your party's and the raid's pets.
local PET_TOKENS = {}
for _, owner in ipairs(TOKENS) do PET_TOKENS[#PET_TOKENS + 1] = Model.PetToken(owner) end

-- Whether to register an event: the host's check, and where the client can't say, try (ctx:RegisterEvent refuses an
-- unknown one by itself).
local function eventValid(ev) return K.EventValid(ev) ~= false end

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

-- The power events only while a power bar can show (40 members' mana ticks are many events). Registered again
-- only when that changes: the Power bar setting, or Set up for (and the role it stands for) while Power bar
-- follows it.
function P:RegisterPowerEvents()
  local ctx = self.ctx
  local want = ctx:Get("power") ~= "off"
  if want == self.powerRegistered then return end
  for ev, fn in pairs(self.powerHandlers or {}) do ctx:UnregisterEvent(ev, fn) end
  self.powerHandlers = {}
  self.powerRegistered = want
  if not want then return end
  for _, ev in ipairs(POWER_EVENTS) do self.powerHandlers[ev] = onTokens(ctx, ev, "UpdatePower") end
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
  self.petHandlers, self.powerHandlers, self.powerRegistered = nil, nil, nil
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
    P:CheckRole()
    P:CheckBand()
    P:UpdateAll()
    P:CatchBlizzard()
  end, { coalesce = 0.1 })
  for _, ev in ipairs({ "PARTY_LEADER_CHANGED", "PLAYER_ROLES_ASSIGNED" }) do
    if eventValid(ev) then
      ctx:RegisterEvent(ev, function()
        P:CheckRole()
        P:EachLive(P.UpdateIcons)
        P:EachLive(P.UpdatePower)
      end, { coalesce = 0.2 })
    end
  end
  -- The role picked for this character (the unit frames' Your role, /ks role): Set up for: Your role follows it.
  ctx:Listen("KS_ROLE_CHANGED", function() P:CheckRole() end)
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
  self:Want("look") -- the panels' looks in the style popover follow the setting
end

function P:OnEnable(ctx)
  self.ctx = ctx
  self.enabled = true
  self.byToken = self.byToken or {}
  self.pending, self.flushTimer, self.previewLook = {}, nil, nil
  self.role = self:SetupRole()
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
  self.pending, self.flushTimer, self.previewLook = {}, nil, nil
  self:SetPreview(false)
  -- Queued from OnDisable, so in combat it is kept through teardown and runs when combat ends.
  ctx:Secure(function()
    P:HideHeaders()
    P:ApplyBlizzard()
  end)
end

-- Setting changes -------------------------------------------------------------------------------------------------
-- A route (P.routes, named by an option's refresh) marks what its setting's change needs (P.pending); the work runs
-- once on the next frame however many settings changed meanwhile (a slider dragged, a page reset, an import).
-- Secure parts go through ctx:Secure: now, or when combat ends.
local function flushSecure(w)
  if w.headers then P:ApplyHeaders() elseif w.places then P:PlaceAllAuras() end
  if w.blizzard then P:ApplyBlizzard() end
end

local function flush()
  P.flushTimer = nil
  local w = P.pending or {}
  P.pending = {}
  if not P.enabled then return end
  if w.petEvents then P:RegisterPetEvents() end
  if w.powerEvents then P:RegisterPowerEvents() end
  if w.look then P:SyncLooks() end
  if w.headers or w.places or w.blizzard then P.ctx:Secure(function() flushSecure(w) end) end
  if w.visibility then P:ApplyVisibility() end
  if w.restyle then P:RestyleAll() elseif w.preview then P:FillPreview() end
end

-- Marks work for the next frame (one timer, however many marks).
function P:Want(...)
  self.pending = self.pending or {}
  for i = 1, select("#", ...) do self.pending[select(i, ...)] = true end
  if not self.flushTimer and self.ctx then self.flushTimer = self.ctx:After(0, flush) end
end

-- Set up for, or the role it stands for, changed: what the preset reaches (the power bar's events only if whether
-- a power bar can show changed, P:RegisterPowerEvents).
local function roleChanged(self) self:Want("powerEvents", "headers", "places", "restyle") end

P.routes = {
  cells = function(self) self:Want("restyle") end,
  preview = function(self) self:Want("preview") end,
  -- The edge's width differs by look (Bronze's is wider): the aura icons' places follow.
  look = function(self) self:Want("look", "places", "restyle") end,
  role = function(self)
    self.role = self:SetupRole()
    roleChanged(self)
  end,
  layout = function(self) self:Want("headers", "restyle") end,
  pets = function(self) self:Want("petEvents", "headers", "restyle") end,
  places = function(self) self:Want("places", "restyle") end,
  -- The power bar's room at the bottom moves the icons placed there too.
  power = function(self) self:Want("powerEvents", "places", "restyle") end,
  visibility = function(self) self:Want("visibility") end,
  blizzard = function(self) self:Want("blizzard") end,
}

-- The role you play changed (the group's, or the one picked): with Set up for: Your role, what follows it.
function P:CheckRole()
  local role = self:SetupRole()
  if role == self.role then return end
  self.role = role
  roleChanged(self)
end

-- Looks: the style popover --------------------------------------------------------------------------------------
-- The look is the plugin's setting (look); the host's style popover on any raid panel offers Model.HOST_LOOKS
-- (Match theme is the host's own) and keeps a choice per panel. onLook writes the setting, and every panel's choice
-- follows the setting (P:SyncLooks), so the popover's cards and the page's Look row say what the cells wear. A look
-- hovered in the popover is drawn on every cell until the mouse leaves it (P.previewLook).
function P:LookValue() return self.previewLook or self.ctx:Get("look") end

function P:ApplyHostLook(look, preview)
  local want = preview and (look or "theme") or nil
  if want == self.previewLook then return end
  self.previewLook = want
  self:Want("restyle")
end

function P:PickLook(look) self.ctx:Set("look", look or "theme") end

function P:SyncLooks()
  local ctx = self.ctx
  local look = ctx:Get("look")
  local want = look ~= "theme" and look or nil
  local ids = { Model.PANEL }
  for id in pairs(self.groupPanels or {}) do ids[#ids + 1] = id end
  for _, id in ipairs(ids) do
    local entry = ctx:PanelStyle(id)
    if (entry and entry.look) ~= want then
      -- A copy: the host's stored entry stays as it was (it is the popover's Undo step).
      local copy = {}
      for k, v in pairs(entry or {}) do copy[k] = v end
      copy.look = want
      ctx:SetPanelStyle(id, copy)
    end
  end
end

-- The style fields every raid panel declares (a panel registered again takes all of them anew).
local QUICK = { "size", "healthColor", "healthCustom", "bgAlpha", "dispel" }
local function applyLook(_, look, _, preview) P:ApplyHostLook(look, preview) end
local function onLook(look) P:PickLook(look) end
function P:StyleSpec(spec)
  spec.looks, spec.quick, spec.applyLook, spec.onLook = Model.HOST_LOOKS, QUICK, applyLook, onLook
  return spec
end
