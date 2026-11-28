-- Combat log: the pure parts (Keystone_CombatLog/Model.lua). Offline-only: the plugin loads on demand in-game.
local root = (arg and arg[0] and arg[0]:match("^(.*)Keystone[/\\]tests[/\\]run%.lua$")) or ""
local cl = {}
assert(loadfile(root .. "Keystone_CombatLog/Model.lua"))("Keystone_CombatLog", cl)
local M = cl.Model

-- A stand-in for a secret value: only this test says it is one.
local SECRET = setmetatable({}, { __tostring = function() return "secret" end })
local function isSecret(v) return v == SECRET end

local ME = { name = "Me", guid = "Player-1", me = true, group = true }
local PET = { name = "Wolf", guid = "Pet-1", pet = true, group = true }
local TANK = { name = "Thorgrim", guid = "Player-2", group = true, player = true, class = "WARRIOR" }
local MOB = { name = "Defias Pillager", guid = "Creature-1", reaction = "hostile" }
local MOB2 = { name = "Defias Pillager", guid = "Creature-2", reaction = "hostile" }

local function dmg(t, src, dst, spell, amount, extra)
  local ev = { kind = "dmg", t = t, src = src, dst = dst, spellId = spell and spell.id, spellName = spell and spell.name,
    school = spell and spell.school or 1, amount = amount }
  for k, v in pairs(extra or {}) do ev[k] = v end
  return ev
end
local FROSTBOLT = { id = 116, name = "Frostbolt", school = 16 }
local RENEW = { id = 139, name = "Renew", school = 2 }
local OPTS = { merge = true, fold = true }

KeystoneSpec("Combat log: schools, directions and filters", function(T)
  T.eq(M.SchoolKey(4), "fire")
  T.eq(M.SchoolKey(20), "fire", "a multi-school spell takes its lowest bit")
  T.eq(M.SchoolKey(0), nil)
  T.eq(M.SchoolKey("4"), nil)
  T.eq(M.Direction({ kind = "dmg", src = ME, dst = MOB }), "out")
  T.eq(M.Direction({ kind = "dmg", src = PET, dst = MOB }), "out", "your pet's damage is yours")
  T.eq(M.Direction({ kind = "dmg", src = MOB, dst = ME }), "in")
  T.eq(M.Direction({ kind = "dmg", src = MOB, dst = TANK }), "other")
  T.eq(M.Direction({ kind = "dmg", dst = { name = "x", target = true } }), "target", "a hit on your target with no attacker")
  T.eq(M.Direction({ kind = "heal", src = TANK, dst = ME }), "heal")
  T.eq(M.Direction({ kind = "heal", src = ME, dst = TANK }), "heal")
  T.eq(M.Direction({ kind = "heal", src = TANK, dst = TANK }), "other")
  T.eq(M.Direction({ kind = "interrupt" }), "key")
  T.eq(M.Direction({ kind = "loot" }), "info")
  T.eq(M.Direction({ kind = "cast", src = ME }), "out")

  local key = { dir = "key", ev = { kind = "interrupt" } }
  local out = { dir = "out", ev = { kind = "dmg" } }
  local inn = { dir = "in", ev = { kind = "dmg" } }
  T.ok(M.Visible(key, "done") and M.Visible(key, "taken"), "key lines stay under Done and Taken")
  T.ok(not M.Visible(out, "taken"))
  T.ok(M.Visible(inn, "taken"))
  T.ok(not M.Visible(key, "heal"))
  T.ok(not M.Visible(out, "all", { done = false }), "a content toggle hides its lines")
  T.ok(M.Visible({ fight = {} }, "key"), "a fight summary shows under every filter")
  T.ok(not M.Visible({ fight = {} }, "all", { summary = false }))
  T.eq(M.Column(inn, true), 2)
  T.eq(M.Column(out, true), 1)
  T.eq(M.Column(inn, false), 1)
end)

KeystoneSpec("Combat log: repeats merge, only plain ones, within the window", function(T)
  local s = M.New()
  local a = M.Add(s, dmg(10, ME, MOB, FROSTBOLT, 500), OPTS)
  local b, merged = M.Add(s, dmg(11, ME, MOB, FROSTBOLT, 520, { crit = true }), OPTS)
  T.eq(merged, true)
  T.eq(b, a)
  T.eq(a.count, 2)
  T.eq(a.total, 1020)
  T.eq(a.crits, 1)
  T.eq(#a.parts, 2)
  local _, m2 = M.Add(s, dmg(11.5, ME, MOB2, FROSTBOLT, 500), OPTS)
  T.eq(m2, false, "another target is another line")
  local _, m3 = M.Add(s, dmg(20, ME, MOB2, FROSTBOLT, 500), OPTS)
  T.eq(m3, false, "outside the window")
  local _, m4 = M.Add(s, dmg(20.5, ME, MOB2, FROSTBOLT, 500), { merge = false, fold = true })
  T.eq(m4, false, "Merge repeats off")

  -- Beyond the last three lines of that direction: no merge.
  s = M.New()
  M.Add(s, dmg(1, ME, MOB, FROSTBOLT, 500), OPTS)
  M.Add(s, dmg(1.1, ME, MOB, { id = 1, name = "A", school = 4 }, 1), OPTS)
  M.Add(s, dmg(1.2, ME, MOB, { id = 2, name = "B", school = 4 }, 1), OPTS)
  M.Add(s, dmg(1.3, ME, MOB, { id = 3, name = "C", school = 4 }, 1), OPTS)
  local _, far = M.Add(s, dmg(1.4, ME, MOB, FROSTBOLT, 500), OPTS)
  T.eq(far, false, "only the last three lines are looked at")
  -- Lines of another direction don't count against the three.
  s = M.New()
  M.Add(s, dmg(1, ME, MOB, FROSTBOLT, 500), OPTS)
  for i = 1, 5 do M.Add(s, dmg(1 + i / 10, MOB, ME, nil, 10 * i), OPTS) end
  local _, near = M.Add(s, dmg(2, ME, MOB, FROSTBOLT, 500), OPTS)
  T.eq(near, true)

  -- Secret amounts never merge, and never count.
  s = M.New()
  M.StartFight(s, 0)
  M.Add(s, dmg(1, MOB, ME, nil, SECRET, { secret = true }), OPTS)
  local _, sm = M.Add(s, dmg(1.2, MOB, ME, nil, SECRET, { secret = true }), OPTS)
  T.eq(sm, false, "a secret amount is never merged")
  T.eq(s.fight.taken, 0, "nor added")
  T.eq(s.fight.max, 0, "nor measured")
  -- A secret name isn't compared either.
  M.Add(s, dmg(2, ME, { name = SECRET, secret = true }, FROSTBOLT, 100), OPTS)
  local _, sn = M.Add(s, dmg(2.1, ME, { name = SECRET, secret = true }, FROSTBOLT, 100), OPTS)
  T.eq(sn, false, "two units with secret names are never compared")
  local hidden = { name = SECRET, secret = true }
  M.Add(s, dmg(3, ME, hidden, FROSTBOLT, 100), OPTS)
  local _, same = M.Add(s, dmg(3.1, ME, hidden, FROSTBOLT, 100), OPTS)
  T.eq(same, true, "the same unit (your target since you picked it) needs no comparison")
end)

KeystoneSpec("Combat log: periodic ticks fold, misses merge by their word", function(T)
  local s = M.New()
  local tick = function(t) return { kind = "heal", t = t, src = TANK, dst = ME, spellId = 139, spellName = "Renew", school = 2,
    amount = 100, periodic = true } end
  local line = M.Add(s, tick(1), { merge = false, fold = true })
  M.Add(s, tick(4), { merge = false, fold = true })
  M.Add(s, tick(7), { merge = false, fold = true })
  T.eq(line.count, 3, "ticks fold within four seconds of the last, with Merge repeats off")
  local _, folded = M.Add(s, tick(12), { merge = true, fold = false })
  T.eq(folded, false, "Fold periodic ticks off")
  T.eq(M.SameLine(line, { kind = "heal", t = 8, src = TANK, dst = ME, spellId = 139, spellName = "Renew", amount = 5 }), false,
    "a direct heal of the same spell isn't a tick")

  s = M.New()
  local dodge = function(t, w) return { kind = "miss", t = t, src = MOB, dst = ME, spellName = "Melee", school = 1, miss = w } end
  local m = M.Add(s, dodge(1, "Dodge"), OPTS)
  M.Add(s, dodge(1.5, "Dodge"), OPTS)
  local _, parry = M.Add(s, dodge(2, "Parry"), OPTS)
  T.eq(m.count, 2)
  T.eq(parry, false)
end)

KeystoneSpec("Combat log: big hits, amount bars and fight totals", function(T)
  local s = M.New()
  M.StartFight(s, 100)
  for i = 1, 4 do M.Add(s, dmg(100 + i, ME, MOB, { id = i, name = "S" .. i, school = 1 }, 100), OPTS) end
  local big = M.Add(s, dmg(106, ME, MOB, { id = 9, name = "Big", school = 4 }, 400), OPTS)
  T.eq(big.big, true, "more than 1.9 times the fight's average")
  local small = M.Add(s, dmg(107, ME, MOB, { id = 10, name = "Small", school = 4 }, 150), OPTS)
  T.ok(not small.big)
  T.eq(M.Share(big, s.fight), 1)
  T.eq(M.Share(small, s.fight), 150 / 400)
  M.Add(s, dmg(108, MOB, ME, nil, 300), OPTS)
  M.Add(s, { kind = "heal", t = 109, src = TANK, dst = ME, spellName = "Flash Heal", amount = 250 }, OPTS)
  M.Add(s, { kind = "heal", t = 109.5, src = ME, dst = TANK, spellName = "Flash Heal", amount = 80 }, OPTS)
  M.Add(s, dmg(110, PET, MOB, { id = 17253, name = "Bite", school = 1 }, 50), OPTS)
  local summary = M.EndFight(s, 130, true)
  T.eq(summary.fight.length, 30)
  T.eq(summary.fight.done, 4 * 100 + 400 + 150 + 50, "yours and your pet's")
  T.eq(summary.fight.taken, 300)
  T.eq(summary.fight.healedOn, 250)
  T.eq(summary.fight.healedBy, 80)
  T.eq(s.fight, nil)
  T.eq(M.EndFight(s, 131, true), nil, "no fight running")
  M.StartFight(s, 150)
  T.eq(M.EndFight(s, 160, true), nil, "a fight the log showed nothing of leaves no summary")
  M.StartFight(s, 200)
  M.Add(s, dmg(201, MOB, ME, nil, 10), OPTS)
  local unknown = M.EndFight(s, 210, false)
  T.eq(unknown.fight.done, nil, "Player events mode: what you did is unknown")
  T.eq(unknown.fight.taken, 10)
  T.eq(unknown.fight.hidden, false)
  -- A total with a hidden amount in it can't be known: left out, not shown short.
  M.StartFight(s, 300)
  M.Add(s, dmg(301, MOB, ME, nil, 100), OPTS)
  M.Add(s, dmg(302, MOB, ME, nil, SECRET, { secret = true }), OPTS)
  M.Add(s, { kind = "heal", t = 303, dst = ME, amount = 50 }, OPTS)
  local partly = M.EndFight(s, 310, false)
  T.eq(partly.fight.taken, nil, "taken had a hidden amount")
  T.eq(partly.fight.healedOn, 50, "healing on you was all plain")
  T.eq(partly.fight.hidden, true)
  T.eq(M.Share(summary, s.fight), nil)
end)

KeystoneSpec("Combat log: the death recap and the history's size", function(T)
  local s = M.New()
  M.Add(s, dmg(1, MOB, ME, nil, 100), OPTS)
  M.Add(s, dmg(5, MOB, ME, { id = 1, name = "Shadow Bolt", school = 32 }, 700), OPTS)
  M.Add(s, dmg(6, MOB, ME, nil, SECRET, { secret = true }), OPTS)
  M.Add(s, dmg(8, MOB, ME, nil, 200), OPTS)
  local hits, total, span, hidden = M.Recap(s, 9)
  T.eq(#hits, 3, "the last six seconds")
  T.eq(hits[1].t, 5, "oldest first")
  T.eq(total, 900, "secret amounts listed, not added")
  T.eq(hidden, 1, "and counted as hidden, so the caller knows the total is short")
  T.eq(span, 4)
  T.eq(#M.Recap(s, 5.5), 2, "the hits at 1 and 5, nothing after the moment asked for")

  s = M.New(10)
  for i = 1, 40 do M.Add(s, { kind = "xp", t = i, amount = i }, OPTS) end
  T.ok(#s.lines <= 10 + 25, "trimmed in batches")
  T.eq(s.lines[#s.lines].ev.amount, 40, "the newest stays")
end)

KeystoneSpec("Combat log: the game's messages", function(T)
  local p = M.Patterns({})
  local ev = M.FromChat({}, "CHAT_MSG_COMBAT_XP_GAIN", "Defias Pillager dies, you gain 165 experience.", p)
  T.eq(ev.kind, "xp")
  T.eq(ev.text, "Defias Pillager")
  T.eq(ev.amount, 165)
  ev = M.FromChat({}, "CHAT_MSG_COMBAT_XP_GAIN", "Defias Pillager dies, you gain 330 experience. (+165 exp Rested bonus)", p)
  T.eq(ev.amount, 330, "rested bonus text after it")
  ev = M.FromChat({}, "CHAT_MSG_COMBAT_XP_GAIN", "You gain 1200 experience.", p)
  T.eq(ev.amount, 1200)
  T.eq(ev.text, nil)
  local link = "|cff1eff00|Hitem:2580::::::::10:::::::|h[Feline Mantle]|h|r"
  ev = M.FromChat({}, "CHAT_MSG_LOOT", "You receive loot: " .. link .. "x2.", p)
  T.eq(ev.text, link)
  T.eq(ev.n, 2)
  ev = M.FromChat({}, "CHAT_MSG_LOOT", "You receive loot: " .. link .. ".", p)
  T.eq(ev.n, 1)
  T.eq(M.FromChat({}, "CHAT_MSG_LOOT", "Thorgrim receives loot: " .. link .. ".", p), nil, "others' loot isn't shown")
  ev = M.FromChat({}, "CHAT_MSG_MONEY", "You loot 3 Silver, 27 Copper", p)
  T.eq(ev.copper, 327)
  ev = M.FromChat({}, "CHAT_MSG_MONEY", "Your share of the loot is 1 Gold, 5 Copper.", p)
  T.eq(ev.copper, 10005)
  ev = M.FromChat({}, "CHAT_MSG_COMBAT_FACTION_CHANGE", "Your Stormwind reputation has increased by 5.", p)
  T.eq(ev.text, "Stormwind")
  T.eq(ev.amount, 5)
  ev = M.FromChat({}, "CHAT_MSG_SKILL", "Your skill in Defense has increased to 42.", p)
  T.eq(ev.text, "Defense")
  T.eq(ev.amount, 42)
  T.eq(M.FromChat({}, "CHAT_MSG_SKILL", "Something else.", p), nil)
  T.eq(M.FromChat({}, "CHAT_MSG_LOOT", SECRET, p), nil, "only text")
  -- The game's own formats, positional fields too.
  local q = M.Patterns({ xp = "%1$s dies, you gain %2$d experience." })
  T.eq(M.FromChat({}, "CHAT_MSG_COMBAT_XP_GAIN", "Wolf dies, you gain 10 experience.", q).amount, 10)
end)

KeystoneSpec("Combat log: the game's combat log events", function(T)
  local cache = {}
  local env = { playerGuid = "Player-1", classOf = function(guid) return guid == "Player-2" and "WARRIOR" or nil end }
  local F = M.FLAG
  local MEF, PARTYF, MOBF = F.MINE + F.FRIENDLY + F.TYPE_PLAYER, F.PARTY + F.FRIENDLY + F.TYPE_PLAYER, F.HOSTILE + F.TYPE_NPC
  local OUTSIDER = 0x8 + F.FRIENDLY + F.TYPE_PLAYER
  local function log(sub, src, dst, ...)
    local s = src == "me" and { "Player-1", "Me", MEF } or src == "tank" and { "Player-2", "Thorgrim", PARTYF }
      or src == "mob" and { "Creature-1", "Defias Pillager", MOBF } or src == "stranger" and { "Player-9", "Someone", OUTSIDER }
      or { nil, nil, 0 }
    local d = dst == "me" and { "Player-1", "Me", MEF } or dst == "tank" and { "Player-2", "Thorgrim", PARTYF }
      or dst == "mob" and { "Creature-1", "Defias Pillager", MOBF } or dst == "stranger" and { "Player-9", "Someone", OUTSIDER }
      or { nil, nil, 0 }
    return M.FromCombatLog({ t = 1 }, cache, env, 0, sub, false, s[1], s[2], s[3], 0, d[1], d[2], d[3], 0, ...)
  end
  local ev = log("SPELL_DAMAGE", "me", "mob", 116, "Frostbolt", 16, 537, 0, 16, 0, 0, 0, true)
  T.eq(ev.kind, "dmg")
  T.eq(ev.spellName, "Frostbolt")
  T.eq(ev.amount, 537)
  T.eq(ev.crit, true)
  T.eq(ev.src.me, true)
  T.eq(ev.dst.reaction, "hostile")
  T.eq(M.Direction(ev), "out")
  ev = log("SWING_DAMAGE", "mob", "me", 120, 0, 1, 0, 0, 30, false)
  T.eq(ev.school, 1)
  T.eq(ev.swing, true)
  T.eq(ev.absorbed, 30)
  T.eq(M.Direction(ev), "in")
  ev = log("SWING_DAMAGE", "mob", "me", 0, 0, 1, 0, 0, 150, false)
  T.eq(ev.kind, "miss", "absorbed whole: the word alone")
  T.eq(ev.miss, "Absorb")
  ev = log("SPELL_PERIODIC_DAMAGE", "tank", "mob", 772, "Rend", 1, 75, 0, 1, 0, 0, 0, false)
  T.eq(ev.periodic, true)
  T.eq(ev.src.class, "WARRIOR")
  T.eq(M.Direction(ev), "other")
  ev = log("SWING_MISSED", "mob", "tank", "PARRY", false)
  T.eq(ev.miss, "Parry")
  ev = log("SPELL_MISSED", "me", "mob", 116, "Frostbolt", 16, "RESIST", false)
  T.eq(ev.kind, "miss")
  T.eq(ev.miss, "Resist")
  T.eq(ev.spellName, "Frostbolt")
  ev = log("SPELL_HEAL", "tank", "me", 2061, "Flash Heal", 2, 480, 0, 0, false)
  T.eq(ev.kind, "heal")
  T.eq(ev.amount, 480)
  T.eq(log("SPELL_HEAL", "tank", "tank", 2061, "Flash Heal", 2, 480, 480, 0, false), nil, "all overhealing on another")
  ev = log("SPELL_INTERRUPT", "me", "mob", 2139, "Counterspell", 64, 547, "Healing Wave", 8)
  T.eq(ev.kind, "interrupt")
  T.eq(ev.extraName, "Healing Wave")
  ev = log("PARTY_KILL", "me", "mob")
  T.eq(ev.kind, "kill")
  ev = log("UNIT_DIED", nil, "tank")
  T.eq(ev.kind, "death")
  T.eq(ev.src, nil)
  T.eq(log("UNIT_DIED", nil, "me"), nil, "your own death comes from PLAYER_DEAD")
  T.eq(log("UNIT_DIED", nil, "mob"), nil, "a creature's death is the kill line's")
  T.eq(log("SPELL_DAMAGE", "stranger", "mob", 1, "X", 1, 10, 0, 1, 0, 0, 0, false), nil, "no one of your group in it")
  T.eq(log("SPELL_AURA_APPLIED", "me", "mob", 1, "X", 1, "DEBUFF"), nil, "a subevent it doesn't read")
  ev = log("ENVIRONMENTAL_DAMAGE", nil, "me", "Falling", 310, 0, 1, 0, 0, 0, false)
  T.eq(ev.amount, 310)
  T.eq(ev.spellName, "Falling")
  T.eq(cache["Player-1"], ev.dst, "units are cached by guid")
end)

KeystoneSpec("Combat log: UNIT_COMBAT for you and your target", function(T)
  local me, target = { me = true }, { name = "Defias Pillager", target = true }
  local ev = M.FromUnitCombat({ t = 1 }, me, "WOUND", "CRITICAL", 312, 4, isSecret)
  T.eq(ev.kind, "dmg")
  T.eq(ev.crit, true)
  T.eq(ev.src, nil, "no attacker")
  T.eq(M.Direction(ev), "in")
  ev = M.FromUnitCombat({ t = 1 }, me, "WOUND", "ABSORB", 0, 1, isSecret)
  T.eq(ev.kind, "miss")
  T.eq(ev.miss, "Absorb")
  ev = M.FromUnitCombat({ t = 1 }, me, "WOUND", "BLOCK", 40, 1, isSecret)
  T.eq(ev.stoppedBy, "Block", "partly blocked")
  ev = M.FromUnitCombat({ t = 1 }, target, "WOUND", "", SECRET, 16, isSecret)
  T.eq(ev.secret, true)
  T.eq(ev.amount, SECRET, "kept for the widget")
  T.eq(M.Direction(ev), "target")
  ev = M.FromUnitCombat({ t = 1 }, me, "DODGE", "", 0, 1, isSecret)
  T.eq(ev.miss, "Dodge")
  ev = M.FromUnitCombat({ t = 1 }, me, "HEAL", "", 250, 2, isSecret)
  T.eq(ev.kind, "heal")
  T.eq(M.FromUnitCombat({ t = 1 }, target, "HEAL", "", 250, 2, isSecret), nil, "healing on your target isn't shown")
  T.eq(M.FromUnitCombat({ t = 1 }, me, "ENERGIZE", "", 30, 0, isSecret), nil)
  T.eq(M.FromUnitCombat({ t = 1 }, me, SECRET, "", 30, 0, isSecret), nil, "an unreadable action")
end)

KeystoneSpec("Combat log: a line as plain text", function(T)
  local F = { Number = function(n) return tostring(n) end, Short = function(n) return tostring(n) end,
    Countdown = function(s) return "0:" .. s end }
  local s = M.New()
  local line = M.Add(s, dmg(1, ME, MOB, FROSTBOLT, 500), OPTS)
  M.Add(s, dmg(2, ME, MOB, FROSTBOLT, 520, { crit = true }), OPTS)
  T.eq(M.PlainText(line, F), "Frostbolt x2 > Defias Pillager 1020 (crit)")
  local hit = M.Add(s, dmg(3, MOB, ME, nil, 312), OPTS)
  T.eq(M.PlainText(hit, F), "Defias Pillager Physical -312")
  local hidden = M.Add(s, dmg(4, nil, { name = SECRET, secret = true, target = true }, nil, SECRET, { secret = true, school = 4 }), OPTS)
  T.eq(M.PlainText(hidden, F), "Fire", "secret parts left out")
end)
