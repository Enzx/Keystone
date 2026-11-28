-- Keystone Combat Log: a sample fight, so the look, colors and size can be judged without fighting (/ks combat test,
-- and when the mover opens on an empty log). Every line it makes is marked as a sample; a real fight stops it.
-- The people and spells are Classic-era ones; their icons come from the game by spell id like any line's.
local _, C = ...
local P, M = C.Plugin, C.Model

local ME_CLASS = "MAGE"
local PARTY = {
  { name = "Thorgrim", class = "WARRIOR" },
  { name = "Brannoc", class = "PALADIN" },
  { name = "Elyra", class = "PRIEST" },
}
local S = {
  frostbolt = { 116, "Frostbolt", 16, 520 }, fireball = { 133, "Fireball", 4, 610 }, fireBlast = { 2136, "Fire Blast", 4, 470 },
  missiles = { 7268, "Arcane Missiles", 64, 190, periodic = true }, counterspell = { 2139, "Counterspell", 64 },
  heroic = { 78, "Heroic Strike", 1, 330 }, rend = { 772, "Rend", 1, 75, periodic = true }, pummel = { 6552, "Pummel", 1 },
  judgement = { 20271, "Judgement", 2, 290 }, flash = { 2061, "Flash Heal", 2, 480, heal = true },
  renew = { 139, "Renew", 2, 110, heal = true, periodic = true }, smite = { 585, "Smite", 2, 300 },
  lightning = { 403, "Lightning Bolt", 8, 380 }, healingWave = { 331, "Healing Wave", 8 },
  shadowBolt = { 686, "Shadow Bolt", 32, 720 },
}

local function unit(name, class)
  return { name = name, guid = "Sample-" .. name, player = class ~= nil, group = class ~= nil, class = class,
    reaction = class == nil and "hostile" or nil }
end

local function random(a, b) return a + math.random() * (b - a) end
local function pick(list) return list[math.random(#list)] end

-- One step of the fight: someone does something.
local function step(run)
  local me, tank, pala, priest = run.me, run.party[1], run.party[2], run.party[3]
  local alive = {}
  for _, m in ipairs(run.mobs) do if m.hp > 0 then alive[#alive + 1] = m end end
  if #alive == 0 then return false end
  local target = alive[1]
  local t = GetTime()
  local function hit(src, dst, sp, mult)
    local crit = math.random() < 0.18
    local amount = math.floor((sp[4] or 100) * random(0.85, 1.15) * (crit and 1.5 or 1) * (mult or 1))
    local ev = { kind = sp.heal and "heal" or "dmg", t = t, wall = time(), src = src, dst = dst, spellId = sp[1],
      spellName = sp[2], school = sp[3], amount = amount, crit = crit, periodic = sp.periodic, sample = true }
    if not sp.heal and dst.hp then
      dst.hp = dst.hp - amount
      if dst.hp <= 0 then ev.overkill = math.min(amount, -dst.hp) end
    end
    P:Push(ev)
    if not sp.heal and dst.hp and dst.hp <= 0 then
      P:Push({ kind = "kill", t = t, wall = time(), src = src, dst = dst, sample = true })
      run.kills[#run.kills + 1] = dst
    end
  end
  local roll = math.random()
  if alive[2] and alive[2].healer and not run.interrupted and math.random() < 0.12 then
    run.interrupted = true
    local byMe = math.random() < 0.5
    P:Push({ kind = "interrupt", t = t, wall = time(), src = byMe and me or tank, dst = alive[2], extraId = S.healingWave[1],
      extraName = S.healingWave[2], sample = true })
  elseif roll < 0.3 then
    hit(me, target, pick({ S.frostbolt, S.frostbolt, S.fireball, S.fireBlast, S.missiles }))
  elseif roll < 0.5 then
    hit(tank, target, pick({ S.heroic, S.rend, S.rend }))
    if math.random() < 0.15 then P:Push({ kind = "miss", t = t, wall = time(), src = target, dst = tank, school = 1,
      swing = true, miss = pick({ "Dodge", "Parry", "Block" }), sample = true }) end
  elseif roll < 0.62 then
    hit(pala, target, S.judgement)
  elseif roll < 0.74 then
    hit(priest, math.random() < 0.5 and tank or me, pick({ S.flash, S.renew, S.renew }))
    if math.random() < 0.2 then hit(priest, target, S.smite) end
  else
    local mob = pick(alive)
    if mob.caster and math.random() < 0.6 then
      hit(mob, me, mob.caster)
    else
      local dst = math.random() < 0.8 and tank or me
      local amount = math.floor(140 * random(0.85, 1.2))
      local ev = { kind = "dmg", t = t, wall = time(), src = mob, dst = dst, school = 1, swing = true, amount = amount,
        crit = math.random() < 0.1, sample = true }
      if dst == me and math.random() < 0.3 then ev.absorbed = math.floor(amount * 0.4) ev.amount = amount - ev.absorbed end
      P:Push(ev)
    end
  end
  return true
end

function P:SampleStart()
  if self.sample or InCombatLockdown() or not self.state then return end
  local me = self.me and { me = true, group = true, player = true, name = self.me.name, class = self.me.class or ME_CLASS }
    or { me = true, group = true, player = true, name = "You", class = ME_CLASS }
  local run = { me = me, party = {}, kills = {}, steps = 0 }
  for i, p in ipairs(PARTY) do run.party[i] = unit(p.name, p.class) end
  local a, b = unit("Riverpaw Mystic"), unit("Defias Overseer")
  a.hp, a.caster, a.healer = 3600, S.lightning, true
  b.hp, b.caster = 5200, S.shadowBolt
  run.mobs = { b, a }
  self.sample = run
  M.StartFight(self.state, GetTime())
  self:FightChanged(true)
  run.ticker = self.ctx:Ticker(0.3, function()
    run.steps = run.steps + 1
    if run.steps > 120 or not step(run) then P:SampleEnd() end
  end)
end

-- The fight's end: its summary, then XP, loot and money as after a real one.
function P:SampleEnd()
  local run = self.sample
  if not run then return end
  self.sample = nil
  if run.ticker then self.ctx:CancelTimer(run.ticker) end
  M.EndFight(self.state, GetTime(), true)
  self:FightChanged(false)
  local t = GetTime()
  for _, mob in ipairs(run.kills) do
    self:Push({ kind = "xp", t = t, wall = time(), text = mob.name, amount = math.random(140, 220), sample = true })
  end
  self:Push({ kind = "loot", t = t, wall = time(), text = "|cff1eff00|Hitem:2580::::::::10:::::::|h[Feline Mantle]|h|r", n = 1, sample = true })
  self:Push({ kind = "money", t = t, wall = time(), copper = math.random(150, 420), sample = true })
end

-- Stops the sample where it is (a real fight began, or the plugin turned off).
function P:SampleStop()
  local run = self.sample
  if not run then return end
  self.sample = nil
  if run.ticker then self.ctx:CancelTimer(run.ticker) end
  if self.state and self.state.fight and not InCombatLockdown() then
    self.state.fight = nil
  end
end
