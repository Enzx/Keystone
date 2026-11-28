-- Keystone Combat Log: the pure part (docs/COMBATLOG.md). No game calls here: what it needs from the game (the
-- secret test, a class lookup, the game's message formats) is handed in, so the offline specs cover all of it.
--
-- An event is a table the sources fill (Events.lua, or FromCombatLog / FromUnitCombat below):
--   kind      "dmg", "heal", "miss", "cast", "interrupt", "death", "kill", "xp", "loot", "money", "rep", "skill"
--   t         when (GetTime)
--   src, dst  units: { name, guid, me, pet, group, player, class, reaction = "hostile"|"neutral"|"friendly", secret }
--             (secret: the name is a secret value, shown but never compared); nil where the source gives none
--   spellId, spellName, school (the game's school mask), amount, secret (the amount is a secret value), crit,
--   absorbed, overkill, blocked, resisted, periodic, miss (the avoid word), extraId / extraName (an interrupted
--   spell), text (a loot link, a faction, a skill, a kill's name), n (loot count), copper (money), sample
-- The model keeps the history as lines: one or more events merged into one, with their direction, count, total and
-- crits. Secret amounts are never compared, added, merged or measured: they are shown, nothing else.
local _, C = ...
local M = {}
C.Model = M

local floor = math.floor

-- Schools ----------------------------------------------------------------------------------------------------------
-- The game's school bits, lowest first: a multi-school spell takes the color and icon of its lowest bit.
M.SCHOOL_BITS = { 1, 2, 4, 8, 16, 32, 64 }
M.SCHOOL_KEY = { [1] = "physical", [2] = "holy", [4] = "fire", [8] = "nature", [16] = "frost", [32] = "shadow", [64] = "arcane" }
M.SCHOOL_NAME = { physical = "Physical", holy = "Holy", fire = "Fire", nature = "Nature", frost = "Frost",
  shadow = "Shadow", arcane = "Arcane" }
-- The game's own school colors (Blizzard_CombatLog's defaults, as this client saves them): used when the game's
-- table isn't loaded.
M.SCHOOL_HEX = { physical = "FFFF00", holy = "FFE680", fire = "FF8000", nature = "4DFF4D", frost = "80FFFF",
  shadow = "8080FF", arcane = "FF80FF" }

-- Whether bit is set in a non-negative whole number (no bit library needed, so this stays pure).
local function has(flags, bit)
  return type(flags) == "number" and floor(flags / bit) % 2 == 1
end
M.Has = has

-- The school bit a mask is drawn with: its lowest set bit, or nil.
function M.SchoolBit(mask)
  if type(mask) ~= "number" or mask <= 0 then return nil end
  for _, bit in ipairs(M.SCHOOL_BITS) do
    if has(mask, bit) then return bit end
  end
  return nil
end

function M.SchoolKey(mask)
  local bit = M.SchoolBit(mask)
  return bit and M.SCHOOL_KEY[bit] or nil
end

-- Directions -------------------------------------------------------------------------------------------------------
-- Whose line it is, which decides the stripe and the filters: "out" (you or your pet did it), "in" (you took it),
-- "heal" (healing on you, or yours on others), "key" (interrupts, deaths, kills), "info" (after the fight: XP, loot,
-- money, reputation, skill), "target" (a hit on your target the game gives without its attacker), "other" (the
-- group's fights).
local KEY_KINDS = { interrupt = true, death = true, kill = true }
local INFO_KINDS = { xp = true, loot = true, money = true, rep = true, skill = true }

local function mine(u) return u ~= nil and (u.me or u.pet) and true or false end

function M.Direction(ev)
  local kind = ev.kind
  if KEY_KINDS[kind] then return "key" end
  if INFO_KINDS[kind] then return "info" end
  if kind == "cast" then return "out" end
  if kind == "heal" then
    if (ev.dst and ev.dst.me) or mine(ev.src) then return "heal" end
    return "other"
  end
  if ev.dst and ev.dst.me then return "in" end
  if mine(ev.src) then return "out" end
  if ev.src == nil and ev.dst and ev.dst.target then return "target" end
  return "other"
end

-- Which "What it shows" toggle a line belongs to (CombatLog.lua's Content group).
function M.Category(line)
  local ev, dir = line.ev, line.dir
  local kind = ev.kind
  if kind == "miss" then return "miss" end
  if kind == "cast" then return "casts" end
  if kind == "interrupt" then return "interrupts" end
  if kind == "death" then return "deaths" end
  if kind == "kill" or kind == "xp" then return "kills" end
  if kind == "loot" or kind == "money" then return "loot" end
  if kind == "rep" or kind == "skill" then return "rep" end
  if dir == "heal" then return "heal" end
  if dir == "in" then return "taken" end
  if dir == "out" or dir == "target" then return "done" end
  return "group"
end

-- The header's filter tabs. Key lines stay in Done and Taken: an interrupt or a death matters in both.
local FILTERS = {
  all = function() return true end,
  done = function(dir) return dir == "out" or dir == "target" or dir == "key" end,
  taken = function(dir) return dir == "in" or dir == "key" end,
  heal = function(dir) return dir == "heal" end,
  key = function(dir) return dir == "key" end,
}
M.FILTERS = { "all", "done", "taken", "heal", "key" }
M.FILTER_LABEL = { all = "All", done = "Done", taken = "Taken", heal = "Healing", key = "Key" }

-- Whether a line shows under a filter and the content toggles (show[category] false hides; nil shows). Fight
-- summaries show under every filter.
function M.Visible(line, filter, show)
  if line.fight then return show == nil or show.summary ~= false end
  if show and show[M.Category(line)] == false then return false end
  local f = FILTERS[filter or "all"] or FILTERS.all
  return f(line.dir)
end

-- Two columns: what you take on the right, everything else on the left.
function M.Column(line, two)
  if two and not line.fight and line.dir == "in" then return 2 end
  return 1
end

-- History ----------------------------------------------------------------------------------------------------------
-- state: { lines = { ... } oldest first, max, fight, recent (hits on you, for the death recap), serial }
function M.New(max)
  return { lines = {}, max = max or 500, fight = nil, recent = {}, serial = 0 }
end

-- The number of parts a merged line keeps for its tooltip's "Each" row.
M.PARTS_MAX = 12
M.MERGE_LOOKBACK = 3
M.BIG_FACTOR = 1.9
M.BIG_SAMPLES = 4
M.RECAP_WINDOW = 6
M.RECENT_MAX = 16

local function plainAmount(ev)
  return not ev.secret and type(ev.amount) == "number"
end

-- Units are the same when neither name is secret and they match by guid, else by name.
local function sameUnit(a, b)
  if a == b then return true end
  if a == nil or b == nil or a.secret or b.secret then return false end
  if a.guid and b.guid then return a.guid == b.guid end
  return a.name ~= nil and a.name == b.name
end

-- Whether ev can go into line: the same kind, caster, target, spell (or school), avoid word and periodic flag, and a
-- plain amount on both sides.
function M.SameLine(line, ev)
  local a = line.ev
  if line.fight or a.kind ~= ev.kind then return false end
  if not (ev.kind == "dmg" or ev.kind == "heal" or ev.kind == "miss") then return false end
  if ev.kind ~= "miss" and not (plainAmount(a) and plainAmount(ev)) then return false end
  if (a.periodic and true or false) ~= (ev.periodic and true or false) then return false end
  if a.miss ~= ev.miss then return false end
  if a.spellId ~= ev.spellId or a.spellName ~= ev.spellName then return false end
  if a.spellId == nil and a.spellName == nil and a.school ~= ev.school then return false end
  return sameUnit(a.src, ev.src) and sameUnit(a.dst, ev.dst)
end

-- opts: merge (merge repeats), fold (fold periodic ticks), window (seconds, default 2.5), foldWindow (default 4).
local function findMerge(state, ev, dir, opts)
  local periodic = ev.periodic and true or false
  if periodic and not opts.fold then return nil end
  if not periodic and not opts.merge then return nil end
  local window = periodic and (opts.foldWindow or 4) or (opts.window or 2.5)
  local lines, seen = state.lines, 0
  for i = #lines, 1, -1 do
    local line = lines[i]
    if not line.fight and line.dir == dir then
      seen = seen + 1
      if M.SameLine(line, ev) and ev.t - line.last < window then return line end
      if seen >= M.MERGE_LOOKBACK then return nil end
    end
  end
  return nil
end

-- A fight's running statistics, for big hits and amount bars: per direction the count and sum of plain amounts,
-- and the largest one.
local function measure(fight, ev, dir)
  if not fight or not plainAmount(ev) or not (ev.kind == "dmg" or ev.kind == "heal") then return false end
  local st = fight.stats[dir]
  if not st then
    st = { n = 0, sum = 0 }
    fight.stats[dir] = st
  end
  local big = st.n >= M.BIG_SAMPLES and ev.amount > M.BIG_FACTOR * (st.sum / st.n)
  st.n, st.sum = st.n + 1, st.sum + ev.amount
  if ev.amount > fight.max then fight.max = ev.amount end
  return big
end

-- The fight's totals, from plain amounts only. A total that a hidden amount belongs to can't be known: it is marked
-- hidden and left out of the summary, never shown short of what it is.
local function count(state, ev, dir)
  local fight = state.fight
  if ev.kind == "dmg" and ev.dst and ev.dst.me then
    local recent = state.recent
    recent[#recent + 1] = ev
    if #recent > M.RECENT_MAX then table.remove(recent, 1) end
  end
  if not fight then return end
  local hidden = ev.secret and true or false
  if not hidden and not plainAmount(ev) then return end
  local function add(key)
    if hidden then fight.hidden[key] = true else fight[key] = fight[key] + ev.amount end
  end
  if ev.kind == "dmg" then
    if dir == "out" then add("done") elseif dir == "in" then add("taken") end
  elseif ev.kind == "heal" then
    if ev.dst and ev.dst.me then add("healedOn") end
    if mine(ev.src) then add("healedBy") end
  end
end

-- Adds an event; returns the line it went into and whether it was merged into one already there (the line keeps its
-- first event and the parts' amounts only). Events are never reused: the death recap keeps them.
function M.Add(state, ev, opts)
  opts = opts or {}
  local dir = M.Direction(ev)
  local big = measure(state.fight, ev, dir)
  count(state, ev, dir)
  local line = (ev.kind == "dmg" or ev.kind == "heal" or ev.kind == "miss") and findMerge(state, ev, dir, opts) or nil
  if line then
    line.count = line.count + 1
    if plainAmount(ev) then line.total = line.total + ev.amount end
    if ev.crit then line.crits = line.crits + 1 end
    if big then line.big = true end
    line.last = ev.t
    if ev.overkill and type(ev.overkill) == "number" then line.overkill = (line.overkill or 0) + ev.overkill end
    if ev.absorbed and type(ev.absorbed) == "number" then line.absorbed = (line.absorbed or 0) + ev.absorbed end
    if #line.parts < M.PARTS_MAX and plainAmount(ev) then line.parts[#line.parts + 1] = ev.amount end
    line.version = line.version + 1
    return line, true
  end
  state.serial = state.serial + 1
  if state.fight then state.fight.lines = state.fight.lines + 1 end
  line = { ev = ev, dir = dir, count = 1, total = plainAmount(ev) and ev.amount or 0, crits = ev.crit and 1 or 0,
    big = big, first = ev.t, last = ev.t, parts = {}, id = state.serial, version = 1,
    overkill = type(ev.overkill) == "number" and ev.overkill or nil,
    absorbed = type(ev.absorbed) == "number" and ev.absorbed or nil,
    fightStart = state.fight and state.fight.start or nil }
  if plainAmount(ev) then line.parts[1] = ev.amount end
  local lines = state.lines
  lines[#lines + 1] = line
  M.Trim(state)
  return line, false
end

-- Drops the oldest lines beyond the history's size, a batch at a time so a long fight doesn't shift the list on
-- every event. Returns the lines dropped, or nil.
function M.Trim(state)
  local lines, max = state.lines, state.max
  if #lines <= max + 25 then return nil end
  local drop = #lines - max
  local gone, kept = {}, {}
  for i = 1, #lines do
    if i <= drop then gone[#gone + 1] = lines[i] else kept[#kept + 1] = lines[i] end
  end
  state.lines = kept
  state.dropped = (state.dropped or 0) + drop
  return gone
end

-- The share of the fight's biggest plain amount a line's total is (0..1), for its faint bar; nil when it has none.
function M.Share(line, fight)
  if line.fight or not fight or fight.max <= 0 then return nil end
  local ev = line.ev
  if not plainAmount(ev) or not (ev.kind == "dmg" or ev.kind == "heal") then return nil end
  return math.min(1, line.total / fight.max)
end

-- Fights -----------------------------------------------------------------------------------------------------------
function M.StartFight(state, now)
  state.fight = { start = now, done = 0, taken = 0, healedOn = 0, healedBy = 0, max = 0, stats = {}, lines = 0, hidden = {} }
  return state.fight
end

-- Ends the fight and adds its summary line: { fight = { length, done, taken, healedOn, healedBy, hidden } }. A total
-- is nil when it can't be known: done when the source can't tell what you did (Player events mode: the game gives
-- no attacker on your target's hits), any of them when the game hid an amount that belongs to it (hidden: true then).
-- Returns the line, or nil when no fight was running or it left no line (a fight the log showed nothing of).
function M.EndFight(state, now, knowDone)
  local f = state.fight
  if not f then return nil end
  state.fight = nil
  state.lastFight = f
  f.length = math.max(0, now - f.start)
  if f.lines == 0 then return nil end
  state.serial = state.serial + 1
  local h = f.hidden
  local line = { fight = { length = math.max(0, now - f.start), done = (knowDone and not h.done) and f.done or nil,
    taken = not h.taken and f.taken or nil, healedOn = not h.healedOn and f.healedOn or nil,
    healedBy = not h.healedBy and f.healedBy or nil, hidden = next(h) ~= nil, start = f.start },
    dir = "key", count = 1, first = now, last = now, id = state.serial, version = 1 }
  state.lines[#state.lines + 1] = line
  M.Trim(state)
  return line
end

-- The death recap: the hits on you within the last window seconds before now, oldest first, their plain total, the
-- time from the first to now, and how many amounts the game hid (listed, not added: the total is then unknown).
function M.Recap(state, now, window)
  window = window or M.RECAP_WINDOW
  local hits, total, hidden = {}, 0, 0
  for _, ev in ipairs(state.recent) do
    if ev.t <= now and now - ev.t <= window then
      hits[#hits + 1] = ev
      if plainAmount(ev) then total = total + ev.amount elseif ev.secret then hidden = hidden + 1 end
    end
  end
  local span = #hits > 0 and (now - hits[1].t) or 0
  return hits, total, span, hidden
end

-- Chat messages ----------------------------------------------------------------------------------------------------
-- The game's message formats are printf strings ("%s dies, you gain %d experience."); this turns one into a Lua
-- pattern with a capture per field, anchored at the start (the game adds rested-bonus text after some of them).
function M.Pattern(fmt, anchorEnd)
  if type(fmt) ~= "string" or fmt == "" then return nil end
  fmt = fmt:gsub("%%%d%$", "%%") -- positional fields (%1$s) read in order
  local out = fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
  out = out:gsub("%%s", "(.-)"):gsub("%%d", "(%%d+)")
  if anchorEnd then return "^" .. out .. "$" end
  -- An unanchored end makes the last (.-) match nothing: when the format ends with a text field, that field takes
  -- the rest of the line instead.
  out = out:gsub("%(%.%-%)$", "(.+)")
  return "^" .. out
end

-- English forms, for a client without the global strings (and for the offline specs).
M.FORMATS = {
  xp = "%s dies, you gain %d experience.",
  xpUnnamed = "You gain %d experience.",
  lootMultiple = "You receive loot: %sx%d.",
  loot = "You receive loot: %s.",
  money = "You loot %s",
  moneySplit = "Your share of the loot is %s.",
  rep = "Your %s reputation has increased by %d.",
  skill = "Your skill in %s has increased to %d.",
  gold = "%d Gold", silver = "%d Silver", copper = "%d Copper",
}

-- The patterns from the formats the game gives (missing ones fall back to English). Pure: formats is a table of
-- the same keys.
function M.Patterns(formats)
  formats = formats or {}
  local p = {}
  for key, english in pairs(M.FORMATS) do
    local fmt = formats[key]
    if type(fmt) ~= "string" or fmt == "" then fmt = english end
    p[key] = M.Pattern(fmt, key == "loot" or key == "lootMultiple" or key == "moneySplit")
  end
  return p
end

-- "You loot 3 Silver, 27 Copper" -> 327, from the game's coin words; nil when nothing matched.
function M.ParseMoney(text, patterns)
  if type(text) ~= "string" then return nil end
  local copper, found = 0, false
  for key, scale in pairs({ gold = 10000, silver = 100, copper = 1 }) do
    local pat = patterns[key] and patterns[key]:gsub("^%^", "")
    local n = pat and text:match(pat)
    if n then copper, found = copper + tonumber(n) * scale, true end
  end
  return found and copper or nil
end

-- One chat message into ev (kind and fields); returns ev, or nil when the message isn't one of yours the log shows.
-- event: the chat event's name.
function M.FromChat(ev, event, msg, patterns)
  if type(msg) ~= "string" then return nil end
  if event == "CHAT_MSG_COMBAT_XP_GAIN" then
    local name, xp = msg:match(patterns.xp)
    if name and xp then
      ev.kind, ev.text, ev.amount = "xp", name, tonumber(xp)
      return ev
    end
    xp = msg:match(patterns.xpUnnamed)
    if xp then
      ev.kind, ev.text, ev.amount = "xp", nil, tonumber(xp)
      return ev
    end
  elseif event == "CHAT_MSG_LOOT" then
    local link, n = msg:match(patterns.lootMultiple)
    if link and n then
      ev.kind, ev.text, ev.n = "loot", link, tonumber(n)
      return ev
    end
    link = msg:match(patterns.loot)
    if link then
      ev.kind, ev.text, ev.n = "loot", link, 1
      return ev
    end
  elseif event == "CHAT_MSG_MONEY" then
    local text = msg:match(patterns.moneySplit) or msg:match(patterns.money)
    local copper = text and M.ParseMoney(text, patterns)
    if copper then
      ev.kind, ev.copper = "money", copper
      return ev
    end
  elseif event == "CHAT_MSG_COMBAT_FACTION_CHANGE" then
    local faction, n = msg:match(patterns.rep)
    if faction and n then
      ev.kind, ev.text, ev.amount = "rep", faction, tonumber(n)
      return ev
    end
  elseif event == "CHAT_MSG_SKILL" then
    local skill, n = msg:match(patterns.skill)
    if skill and n then
      ev.kind, ev.text, ev.amount = "skill", skill, tonumber(n)
      return ev
    end
  end
  return nil
end

-- The combat log ---------------------------------------------------------------------------------------------------
-- The game's unit flags (COMBATLOG_OBJECT_*).
M.FLAG = {
  MINE = 0x1, PARTY = 0x2, RAID = 0x4,
  FRIENDLY = 0x10, NEUTRAL = 0x20, HOSTILE = 0x40,
  TYPE_PLAYER = 0x400, TYPE_NPC = 0x800, TYPE_PET = 0x1000, TYPE_GUARDIAN = 0x2000,
}

-- The avoid words, from the game's missType (the game's own strings are handed in where it has them).
M.MISS_WORD = { ABSORB = "Absorb", BLOCK = "Block", DEFLECT = "Deflect", DODGE = "Dodge", EVADE = "Evade",
  IMMUNE = "Immune", MISS = "Miss", PARRY = "Parry", REFLECT = "Reflect", RESIST = "Resist" }

-- A unit from the combat log's guid, name and flags, cached by guid (cache: a table the caller keeps and clears).
-- env: { playerGuid, classOf = function(guid) -> class file or nil }.
function M.LogUnit(cache, guid, name, flags, env)
  if type(guid) ~= "string" or guid == "" then return nil end
  local u = cache[guid]
  if u then return u end
  local F = M.FLAG
  u = { guid = guid, name = type(name) == "string" and name or nil }
  u.me = guid == env.playerGuid
  u.pet = not u.me and has(flags, F.MINE) and (has(flags, F.TYPE_PET) or has(flags, F.TYPE_GUARDIAN))
  u.group = u.me or has(flags, F.MINE) or has(flags, F.PARTY) or has(flags, F.RAID)
  u.player = has(flags, F.TYPE_PLAYER)
  if has(flags, F.HOSTILE) then u.reaction = "hostile"
  elseif has(flags, F.NEUTRAL) then u.reaction = "neutral"
  elseif has(flags, F.FRIENDLY) then u.reaction = "friendly" end
  if u.player and env.classOf then u.class = env.classOf(guid) end
  cache[guid] = u
  cache.size = (cache.size or 0) + 1
  return u
end

local SPELL_PREFIXES = { "SPELL_PERIODIC_", "SPELL_BUILDING_", "SPELL_", "RANGE_", "DAMAGE_" }

local function prefixOf(sub)
  if sub:sub(1, 6) == "SWING_" then return "SWING_", sub:sub(7) end
  if sub:sub(1, 14) == "ENVIRONMENTAL_" then return "ENVIRONMENTAL_", sub:sub(15) end
  for _, p in ipairs(SPELL_PREFIXES) do
    if sub:sub(1, #p) == p then return p, sub:sub(#p + 1) end
  end
  return nil, nil
end

-- The events the log shows from the combat log: the subevent's suffixes it reads.
M.LOG_SUFFIXES = { DAMAGE = true, MISSED = true, HEAL = true, INTERRUPT = true, SHIELD = true }

-- Fills ev from one combat log event's values (CombatLogGetCurrentEventInfo, in the game's order); returns ev, or
-- nil when the log doesn't show it (no one of yours or your group's in it, a subevent it doesn't read). cache and
-- env as for LogUnit; env.missWord (optional) maps a missType to the game's word. Callers check for secret values
-- before this (Sources.lua): everything here is plain.
function M.FromCombatLog(ev, cache, env, timestamp, sub, hide, srcGuid, srcName, srcFlags, srcRaid, dstGuid, dstName,
  dstFlags, dstRaid, ...)
  if type(sub) ~= "string" then return nil end
  local src = M.LogUnit(cache, srcGuid, srcName, srcFlags, env)
  local dst = M.LogUnit(cache, dstGuid, dstName, dstFlags, env)
  local involved = (src and src.group) or (dst and dst.group)
  if not involved then return nil end
  ev.src, ev.dst = src, dst

  if sub == "UNIT_DIED" then
    -- Your own death comes from PLAYER_DEAD (with the recap); the group's from here.
    if not (dst and dst.group and not dst.me) then return nil end
    ev.kind, ev.src = "death", nil
    return ev
  elseif sub == "PARTY_KILL" then
    ev.kind = "kill"
    return ev
  end

  local prefix, suffix = prefixOf(sub)
  if not prefix or not M.LOG_SUFFIXES[suffix] then return nil end
  ev.periodic = prefix == "SPELL_PERIODIC_"
  if prefix == "SWING_" then
    ev.school, ev.swing = 1, true
    return M.LogSuffix(ev, prefix, suffix, env, dst, ...)
  elseif prefix == "ENVIRONMENTAL_" then
    ev.spellName = ...
    return M.LogSuffix(ev, prefix, suffix, env, dst, select(2, ...))
  end
  ev.spellId, ev.spellName, ev.school = ...
  return M.LogSuffix(ev, prefix, suffix, env, dst, select(4, ...))
end

-- The values after a subevent's prefix ones (the spell, or the environment's kind), into ev.
function M.LogSuffix(ev, prefix, suffix, env, dst, ...)
  if suffix == "DAMAGE" or suffix == "SHIELD" then
    local amount, overkill, school, resisted, blocked, absorbed, critical = ...
    ev.kind = "dmg"
    ev.amount = type(amount) == "number" and amount or 0
    ev.overkill = type(overkill) == "number" and overkill > 0 and overkill or nil
    if prefix == "SWING_" or prefix == "ENVIRONMENTAL_" then ev.school = school end
    ev.resisted = type(resisted) == "number" and resisted > 0 and resisted or nil
    ev.blocked = type(blocked) == "number" and blocked > 0 and blocked or nil
    ev.absorbed = type(absorbed) == "number" and absorbed > 0 and absorbed or nil
    ev.crit = critical and true or false
    if ev.amount <= 0 and (ev.absorbed or ev.blocked or ev.resisted) then
      ev.kind = "miss"
      ev.miss = ev.absorbed and M.MISS_WORD.ABSORB or ev.blocked and M.MISS_WORD.BLOCK or M.MISS_WORD.RESIST
      ev.amount = nil
    end
  elseif suffix == "MISSED" then
    local missType = ...
    ev.kind = "miss"
    ev.miss = (env.missWord and env.missWord(missType)) or M.MISS_WORD[missType] or (type(missType) == "string" and missType) or "Miss"
  elseif suffix == "HEAL" then
    local amount, over, _, critical = ...
    ev.kind = "heal"
    ev.amount = type(amount) == "number" and amount or 0
    ev.overheal = type(over) == "number" and over > 0 and over or nil
    ev.crit = critical and true or false
    -- Healing on someone else that went entirely to waste says nothing worth a line.
    if ev.amount > 0 and ev.amount - (ev.overheal or 0) <= 0 and not (dst and dst.me) then return nil end
  elseif suffix == "INTERRUPT" then
    ev.kind = "interrupt"
    ev.extraId, ev.extraName = ...
  end
  return ev
end

-- UNIT_COMBAT ------------------------------------------------------------------------------------------------------
-- Fills ev from UNIT_COMBAT's values for one unit the log follows in Player events mode: who is { me } for hits on
-- you, or the target's unit table for hits on your target. action and flag must be plain (the caller checks);
-- amount may be secret (isSecret says), and is then only shown. Returns ev, or nil for what the log doesn't show
-- (power gains, healing on your target).
M.UNIT_COMBAT_MISSES = { DODGE = true, PARRY = true, MISS = true, BLOCK = true, RESIST = true, IMMUNE = true,
  EVADE = true, DEFLECT = true, ABSORB = true, REFLECT = true }
M.UNIT_COMBAT_STOPPED = { ABSORB = "ABSORB", BLOCK = "BLOCK", RESIST = "RESIST" }

function M.FromUnitCombat(ev, who, action, flag, amount, school, isSecret)
  if type(action) ~= "string" then return nil end
  ev.src, ev.dst = nil, who
  ev.school = type(school) == "number" and not isSecret(school) and school or nil
  local secret = isSecret(amount)
  if action == "WOUND" then
    ev.kind = "dmg"
    ev.crit = flag == "CRITICAL"
    if secret then
      ev.amount, ev.secret = amount, true
    else
      if type(amount) ~= "number" then return nil end
      ev.amount = amount
      -- A hit that did nothing, stopped whole by an absorb, block or resist: the word alone.
      if amount <= 0 and M.UNIT_COMBAT_STOPPED[flag] then
        ev.kind, ev.miss, ev.amount = "miss", M.MISS_WORD[flag], nil
      end
    end
    ev.stoppedBy = (not secret and ev.kind == "dmg" and M.UNIT_COMBAT_STOPPED[flag]) and M.MISS_WORD[flag] or nil
    return ev
  elseif action == "HEAL" then
    if not who.me then return nil end
    ev.kind = "heal"
    ev.crit = flag == "CRITICAL"
    if secret then ev.amount, ev.secret = amount, true
    elseif type(amount) == "number" then ev.amount = amount
    else return nil end
    return ev
  elseif M.UNIT_COMBAT_MISSES[action] then
    ev.kind, ev.miss = "miss", M.MISS_WORD[action]
    return ev
  end
  return nil
end

-- Plain text --------------------------------------------------------------------------------------------------------
-- A line as plain text, for a link to chat (no icons, no colors); secret parts are left out.
local function unitName(u)
  if u and not u.secret and type(u.name) == "string" then return u.name end
  return nil
end

function M.PlainText(line, F)
  if line.fight then
    local f = line.fight
    local parts = { "Fight " .. F.Countdown(f.length) }
    if f.done then parts[#parts + 1] = "done " .. F.Short(f.done) end
    if f.taken then parts[#parts + 1] = "taken " .. F.Short(f.taken) end
    if f.healedOn then parts[#parts + 1] = "healed " .. F.Short(f.healedOn) end
    return table.concat(parts, ", ")
  end
  local ev = line.ev
  local parts = {}
  local src, dst = unitName(ev.src), unitName(ev.dst)
  if ev.kind == "dmg" or ev.kind == "heal" or ev.kind == "miss" then
    if src and not ev.src.me then parts[#parts + 1] = src end
    parts[#parts + 1] = ev.spellName or (ev.swing and "Melee") or (ev.school and M.SCHOOL_NAME[M.SchoolKey(ev.school) or ""]) or (ev.kind == "heal" and "Healed") or "Hit"
    if line.count > 1 then parts[#parts + 1] = "x" .. line.count end
    if dst and not ev.dst.me then parts[#parts + 1] = "> " .. dst end
    if ev.kind == "miss" then
      parts[#parts + 1] = ev.miss or "Miss"
    elseif not ev.secret then
      local sign = ev.kind == "heal" and "+" or (ev.dst and ev.dst.me and "-" or "")
      parts[#parts + 1] = sign .. F.Number(line.total) .. (line.crits > 0 and " (crit)" or "")
    end
  elseif ev.kind == "cast" then
    parts[#parts + 1] = (ev.spellName or "Cast") .. " cast"
  elseif ev.kind == "interrupt" then
    if src then parts[#parts + 1] = src .. " interrupted" else parts[#parts + 1] = "Interrupted:" end
    if dst then parts[#parts + 1] = dst end
    if ev.extraName then parts[#parts + 1] = "- " .. ev.extraName end
  elseif ev.kind == "death" then
    parts[#parts + 1] = (ev.dst and ev.dst.me) and "You died" or ((dst or "?") .. " died")
  elseif ev.kind == "kill" then
    parts[#parts + 1] = "Killed " .. (dst or "?")
  elseif ev.kind == "xp" then
    parts[#parts + 1] = "+" .. F.Number(ev.amount or 0) .. " XP" .. (ev.text and (" (" .. ev.text .. ")") or "")
  elseif ev.kind == "loot" then
    parts[#parts + 1] = (ev.text or "") .. ((ev.n or 1) > 1 and (" x" .. ev.n) or "")
  elseif ev.kind == "money" then
    parts[#parts + 1] = "Money " .. F.Number(ev.copper or 0) .. "c"
  elseif ev.kind == "rep" then
    parts[#parts + 1] = (ev.text or "") .. " +" .. tostring(ev.amount or 0) .. " reputation"
  elseif ev.kind == "skill" then
    parts[#parts + 1] = (ev.text or "") .. " " .. tostring(ev.amount or 0)
  end
  return table.concat(parts, " ")
end
