-- Keystone Combat Log: where the lines come from (docs/COMBATLOG.md §2).
--
-- The 12.x engine restricts the combat log for addons in many places, and C_CombatLog.IsCombatLogRestricted() says
-- whether it is right now. A probe asks at enable, on every zone change and when the client says its addon
-- restrictions changed, and picks a mode:
--   full    the combat log reaches addons here, readable: every actor, spell and amount
--   player  it doesn't: UNIT_COMBAT for you and your target (no attacker, no spell; your target's amounts may be
--           secret), your own casts, your target's interrupted casts
-- Both modes share your death, the fight's start and end, and the game's messages (XP, loot, money, reputation,
-- skill). Full mode is only tried where the client says the log isn't restricted (or can't say, having no such
-- call); a combat log event that still carries secret values switches back to Player events for this zone.
-- Nothing the client hides is guessed: no attacker from the target, no spell from timing, no killing blow from the
-- last hit.
local _, C = ...
local K = LibStub("Keystone-1.0")
local P, M = C.Plugin, C.Model
local isSecret, readable = K.IsSecret, K.Readable

-- Auto Attack, Auto Shot and a wand's Shoot repeat on their own: as cast lines they'd only be noise.
local REPEATING = { [6603] = true, [75] = true, [5019] = true }

local COMMON_CHAT = { "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "CHAT_MSG_COMBAT_FACTION_CHANGE",
  "CHAT_MSG_SKILL" }

-- The game's message formats (their English forms are the model's fallback).
local function formats()
  return {
    xp = COMBATLOG_XPGAIN_FIRSTPERSON, xpUnnamed = COMBATLOG_XPGAIN_FIRSTPERSON_UNNAMED,
    lootMultiple = LOOT_ITEM_SELF_MULTIPLE, loot = LOOT_ITEM_SELF,
    money = YOU_LOOT_MONEY, moneySplit = LOOT_MONEY_SPLIT,
    rep = FACTION_STANDING_INCREASED, skill = SKILL_RANK_UP,
    gold = GOLD_AMOUNT, silver = SILVER_AMOUNT, copper = COPPER_AMOUNT,
  }
end

-- The game's own avoid words where it has them (DODGE = "Dodge", ...).
local MISS_GLOBALS = { ABSORB = "ABSORB", BLOCK = "BLOCK", DEFLECT = "DEFLECT", DODGE = "DODGE", EVADE = "EVADE",
  IMMUNE = "IMMUNE", MISS = "MISS", PARRY = "PARRY", REFLECT = "REFLECT", RESIST = "RESIST" }
local function missWord(missType)
  local name = MISS_GLOBALS[missType]
  local word = name and _G[name]
  if type(word) == "string" and word ~= "" then return word end
  return nil
end

local function now() return GetTime() end
local function wall() return time() end

-- The probe -----------------------------------------------------------------------------------------------------
local function restricted()
  local CL = C_CombatLog
  if not (CL and CL.IsCombatLogRestricted) then return nil, "the client has no C_CombatLog.IsCombatLogRestricted" end
  local ok, v = pcall(CL.IsCombatLogRestricted)
  if not ok then return nil, "C_CombatLog.IsCombatLogRestricted refused" end
  if isSecret(v) then return nil, "its answer is secret" end
  return v and true or false, nil
end

local function logReader()
  return (C_CombatLog and C_CombatLog.GetCurrentEventInfo) or CombatLogGetCurrentEventInfo
end

function P:Probe()
  local r = { at = wall(), zone = K.Str(K.SafeCall(GetRealZoneText)) }
  r.restricted, r.why = restricted()
  r.cleu = K.EventValid("COMBAT_LOG_EVENT_UNFILTERED")
  r.message = K.EventValid("COMBAT_LOG_MESSAGE")
  r.unitCombat = K.EventValid("UNIT_COMBAT")
  r.restrictionEvent = K.EventValid("ADDON_RESTRICTION_STATE_CHANGED")
  r.reader = logReader() ~= nil
  -- Full mode where the client says the log isn't restricted, or has no way to say (an older client); never where
  -- it says it is, or where its answer is hidden. A refusal seen in this zone stands until the zone changes.
  local open = r.restricted == false or (r.restricted == nil and r.why == "the client has no C_CombatLog.IsCombatLogRestricted")
  r.mode = (open and r.cleu ~= false and r.reader and not self.fullRefused) and "full" or "player"
  if self.fullRefused then r.refused = self.fullRefused end
  return r
end

-- Probes and switches the mode when it changed; the result is kept for /ks combat probe and /ks report.
function P:Reprobe()
  local r = self:Probe()
  self.probe = r
  local ctx = self.ctx
  if ctx and ctx.char then ctx.char.probe = { at = r.at, zone = r.zone, mode = r.mode, restricted = r.restricted, why = r.why,
    cleu = r.cleu, message = r.message, unitCombat = r.unitCombat, refused = r.refused, seen = self.seen } end
  self:SetMode(r.mode)
end

-- Registering ---------------------------------------------------------------------------------------------------
local handlers = {}

function P:SetMode(mode)
  if self.mode == mode and self.registered == mode then return end
  local ctx = self.ctx
  -- Take the other mode's events off.
  if self.registered == "full" then
    ctx:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED", handlers.log)
  elseif self.registered == "player" then
    ctx:UnregisterEvent("UNIT_COMBAT", handlers.unitCombat)
    ctx:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED", handlers.cast)
    ctx:UnregisterEvent("UNIT_SPELLCAST_INTERRUPTED", handlers.interrupted)
    ctx:UnregisterEvent("PLAYER_TARGET_CHANGED", handlers.target)
  end
  self.registered = nil
  local before = self.mode
  self.mode = mode
  if mode == "full" then
    local ok = ctx:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED", handlers.log, { probe = true })
    if not ok then
      -- The client refused it after all: Player events for this zone.
      self.fullRefused = "the client refused COMBAT_LOG_EVENT_UNFILTERED"
      self.mode = "player"
      return self:SetMode("player")
    end
  else
    ctx:RegisterUnitEvent("UNIT_COMBAT", { "player", "target" }, handlers.unitCombat)
    ctx:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player", handlers.cast)
    ctx:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "target", handlers.interrupted)
    ctx:RegisterEvent("PLAYER_TARGET_CHANGED", handlers.target)
    self:ReadTarget()
  end
  self.registered = mode
  self:ReadOptions()
  if before and before ~= mode then
    ctx:Log("INFO", "mode " .. mode .. (self.probe and self.probe.zone and (" in " .. self.probe.zone) or ""))
  end
  self:Restyle()
end

-- Turns Full mode off for this zone and says why once.
function P:FullRefused(why)
  if self.fullRefused then return end
  self.fullRefused = why
  self.ctx:Log("WARN", "combat log: " .. why .. "; Player events mode until the zone changes")
  if self.probe then self.probe.refused = why end
  self:SetMode("player")
end

-- Units ---------------------------------------------------------------------------------------------------------
local function classOf(guid)
  if not GetPlayerInfoByGUID then return nil end
  local _, class = K.SafeCall(GetPlayerInfoByGUID, guid)
  return K.Str(class)
end

function P:ReadMe()
  local guid = K.Str(K.SafeCall(UnitGUID, "player"))
  local _, class = K.SafeCall(UnitClass, "player")
  self.me = { me = true, group = true, player = true, guid = guid, name = K.Str(K.SafeCall(UnitName, "player")), class = K.Str(class) }
  self.env = { playerGuid = guid, classOf = classOf, missWord = missWord }
  -- The combat log builds its own units from its flags; yours is this one, with your class.
  self.units = { size = 0 }
  if guid then self.units[guid] = self.me end
end

local function plainBool(v) return v ~= nil and not isSecret(v) and v and true or false end

-- Your target as a unit for the lines of Player events mode, read when it changes. Its name may be secret: then it
-- is shown and never compared. Yourself as the target is left out (your own hits come as yours).
function P:ReadTarget()
  local exists = K.SafeCall(UnitExists, "target")
  if not plainBool(exists) or plainBool(K.SafeCall(UnitIsUnit, "target", "player")) then
    self.target = nil
    return
  end
  local name = K.SafeCall(UnitName, "target")
  local u = { target = true, name = name, secret = isSecret(name) or nil }
  if plainBool(K.SafeCall(UnitIsPlayer, "target")) then
    u.player = true
    local _, class = K.SafeCall(UnitClass, "target")
    u.class = K.Str(class)
  end
  local reaction = K.Num(K.SafeCall(UnitReaction, "target", "player"))
  if reaction then u.reaction = reaction <= 3 and "hostile" or reaction == 4 and "neutral" or "friendly" end
  self.target = u
end

-- What the probe saw arrive this session, for /ks combat probe.
local function seen(key, sub)
  local s = P.seen
  if not s then return end
  if sub then
    s[key] = s[key] or {}
    s[key][sub] = (s[key][sub] or 0) + 1
  else
    s[key] = (s[key] or 0) + 1
  end
end

-- Handlers ------------------------------------------------------------------------------------------------------
local function onLogValues(ok, ...)
  if not ok then return end
  seen("log")
  if not readable(...) then
    seen("logSecret")
    P:FullRefused("the combat log's values are secret here")
    return
  end
  local ev = M.FromCombatLog({ t = now(), wall = wall() }, P.units, P.env, ...)
  if ev then P:Push(ev) end
end

handlers.log = function()
  local read = logReader()
  if read then onLogValues(pcall(read)) end
end

handlers.unitCombat = function(_, unit, action, flag, amount, school)
  if not readable(unit, action, flag) then
    seen("unitCombatUnreadable")
    return
  end
  local who = unit == "player" and P.me or unit == "target" and P.target or nil
  if not who then return end
  seen("unitCombat", unit .. (isSecret(amount) and ":secret" or ":plain"))
  local ev = M.FromUnitCombat({ t = now(), wall = wall() }, who, action, flag, amount, school, isSecret)
  if ev then P:Push(ev) end
end

local function spellName(id)
  local name
  if C_Spell and C_Spell.GetSpellName then name = K.SafeCall(C_Spell.GetSpellName, id)
  elseif GetSpellInfo then name = K.SafeCall(GetSpellInfo, id) end
  return K.Str(name)
end
C.SpellName = spellName

handlers.cast = function(_, _, _, spellId)
  spellId = K.Num(spellId)
  if not spellId or REPEATING[spellId] then return end
  local name = spellName(spellId)
  if not name then return end
  seen("casts")
  P:Push({ kind = "cast", t = now(), wall = wall(), src = P.me, spellId = spellId, spellName = name })
end

handlers.interrupted = function(_, _, castGuid, spellId)
  if not P.target then return end
  -- The game may send it twice for one cast.
  local id = K.Str(castGuid)
  local t = now()
  if id and id == P.lastInterrupt then return end
  if not id and P.lastInterruptAt and t - P.lastInterruptAt < 0.3 then return end
  P.lastInterrupt, P.lastInterruptAt = id, t
  seen("interrupts")
  spellId = K.Num(spellId)
  P:Push({ kind = "interrupt", t = t, wall = wall(), dst = P.target, extraId = spellId, extraName = spellId and spellName(spellId) })
end

handlers.target = function() P:ReadTarget() end

handlers.chat = function(event, msg)
  msg = K.Str(msg)
  if not msg then return end
  local ev = M.FromChat({ t = now(), wall = wall() }, event, msg, P.patterns)
  if ev then P:Push(ev) end
end

handlers.combatStart = function()
  P:SampleStop()
  M.StartFight(P.state, now())
  P:FightChanged(true)
end

handlers.combatEnd = function()
  M.EndFight(P.state, now(), P.mode == "full")
  P:FightChanged(false)
end

handlers.dead = function()
  -- The recap is taken now and kept on the death line, so it opens later as it was.
  local recap = P:TakeRecap(now())
  P.lastRecap = recap
  P:Push({ kind = "death", t = now(), wall = wall(), dst = P.me, recap = recap })
  if P.opts.recap then P:ShowRecap(recap) end
end

handlers.zone = function()
  P.fullRefused = nil
  P.units = { size = 0 }
  if P.me and P.me.guid then P.units[P.me.guid] = P.me end
  P:Reprobe()
end

-- Adding a line ---------------------------------------------------------------------------------------------------
function P:Push(ev)
  local line, merged = M.Add(self.state, ev, self.opts)
  -- A long session meets many units in the combat log; start the cache over now and then.
  local units = self.units
  if units and (units.size or 0) > 400 then
    self.units = { size = 0 }
    if self.me and self.me.guid then self.units[self.me.guid] = self.me end
  end
  self:LineAdded(line, merged)
end

-- Enable and disable --------------------------------------------------------------------------------------------
function P:SourcesEnable(ctx)
  self.seen = self.seen or {}
  -- The last session's findings, until this one has its own (P:AmountsHidden).
  local saved = ctx.char and ctx.char.probe
  if saved and saved.seen ~= self.seen then self.lastSeen = saved.seen end
  self.fullRefused = nil
  self.registered, self.mode = nil, nil
  self.patterns = M.Patterns(formats())
  self:ReadMe()
  for _, ev in ipairs(COMMON_CHAT) do ctx:RegisterEvent(ev, handlers.chat, { probe = true }) end
  ctx:RegisterEvent("PLAYER_REGEN_DISABLED", handlers.combatStart)
  ctx:RegisterEvent("PLAYER_REGEN_ENABLED", handlers.combatEnd)
  ctx:RegisterEvent("PLAYER_DEAD", handlers.dead)
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", handlers.zone)
  ctx:RegisterEvent("ZONE_CHANGED_NEW_AREA", handlers.zone)
  if K.EventValid("ADDON_RESTRICTION_STATE_CHANGED") ~= false then
    ctx:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED", function() P.fullRefused = nil P:Reprobe() end, { probe = true })
  end
  if InCombatLockdown() then M.StartFight(self.state, now()) end
  self:Reprobe()
end

function P:SourcesDisable()
  -- Teardown takes every registration off.
  self.registered = nil
end

-- /ks combat probe ----------------------------------------------------------------------------------------------
local function yesNo(v) return v == nil and "unknown" or v and "yes" or "no" end

function P:PrintProbe()
  local r = self.probe
  if not r then
    self:Print("not probed yet (the plugin isn't running)")
    return
  end
  self:Print(("mode: %s%s"):format(r.mode == "full" and "Full (the combat log)" or "Player events",
    r.zone and (" in " .. r.zone) or ""))
  self:Print(("log restricted here: %s%s; COMBAT_LOG_EVENT_UNFILTERED known: %s; COMBAT_LOG_MESSAGE known: %s"):format(
    yesNo(r.restricted), r.why and (" (" .. r.why .. ")") or "", yesNo(r.cleu), yesNo(r.message)))
  if r.refused then self:Print("Full mode refused: " .. r.refused) end
  local s = self.seen or {}
  local uc = {}
  for k, n in pairs(s.unitCombat or {}) do uc[#uc + 1] = k .. " " .. n end
  table.sort(uc)
  self:Print(("seen this session: combat log %d (secret %d), UNIT_COMBAT %s, unreadable %d, casts %d, interrupts %d"):format(
    s.log or 0, s.logSecret or 0, #uc > 0 and table.concat(uc, ", ") or "none", s.unitCombatUnreadable or 0, s.casts or 0,
    s.interrupts or 0))
end
