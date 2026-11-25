-- Keystone unit frames: fading frames out of range, and the range trace for /ks report.
local _, U = ...
local Model, P = U.Model, U.Plugin
local isSecret = U.Shared.isSecret
local truthy = U.Shared.truthy

-- Range ---------------------------------------------------------------------------------------------------------
-- Every frame but the player's fades out of range. The game keeps range hidden from addons, so a hidden answer
-- goes to the frame's alpha as it is.
local spellNames = {}
local function rangeSpells(hostile)
  local key = hostile and "enemy" or "friend"
  if not spellNames[key] then
    local list = {}
    local _, class = UnitClass("player")
    local ids = Model.RANGE_SPELLS[class] and Model.RANGE_SPELLS[class][key] or {}
    for _, id in ipairs(ids) do
      local name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)) or (GetSpellInfo and GetSpellInfo(id))
      if name and not isSecret(name) then list[#list + 1] = name end
    end
    spellNames[key] = list
  end
  return spellNames[key]
end

local function spellInRange(name, unit)
  if not name then return nil end
  local check = (C_Spell and C_Spell.IsSpellInRange) or IsSpellInRange
  if not check then return nil end
  local ok, v = pcall(check, name, unit)
  if ok then return v end
  return nil
end

-- c: the frame's own table for what the check saw (Model.InRange's), filled again on every poll.
local function inRange(unit, c)
  c.self = truthy(UnitIsUnit(unit, "player"))
  c.group, c.range, c.count, c.near = false, nil, nil, nil
  if c.self then return true end
  c.group = truthy(UnitIsUnit(unit, "pet")) or truthy(UnitInParty(unit)) or truthy(UnitInRaid(unit))
  if c.group then
    c.range = UnitInRange(unit)
  else
    local names = rangeSpells(truthy(UnitCanAttack("player", unit)))
    c.spells = c.spells or {}
    c.count = #names
    local any = false
    for i, name in ipairs(names) do
      local v = spellInRange(name, unit)
      c.spells[i] = v
      if isSecret(v) or v ~= nil then any = true end
    end
    -- The interact check is for out of combat only: in combat it may be blocked for addons.
    if not any and CheckInteractDistance and not InCombatLockdown() then
      local ok, v = pcall(CheckInteractDistance, unit, 4)
      if ok then c.near = v end
    end
  end
  return Model.InRange(c, isSecret), c
end

-- What the target's range check saw, logged when it changes (a few dozen lines a session at most), for /ks report.
local function shown(v)
  if isSecret(v) then return "hidden" end
  return tostring(v)
end

local RANGE_TRACE_MAX = 40

-- out: the out of range opacity; failed: why a hidden answer couldn't go to the alpha (nil when it went).
function P:TraceRange(b, c, r, out, failed)
  -- The text is built only while lines are still being recorded.
  if b.unit ~= "target" or (self.rangeLines or 0) >= RANGE_TRACE_MAX then return end
  local how
  if isSecret(r) then
    how = failed and ("alpha from hidden answer failed: " .. tostring(failed)) or "alpha from hidden answer"
  else
    how = "alpha " .. tostring(r and 1 or out)
  end
  local parts = { "range target:" }
  if c then
    if c.group then parts[#parts + 1] = "group=" .. shown(c.range) end
    local names = c.spells and rangeSpells(truthy(UnitCanAttack("player", b.unit))) or {}
    for i = 1, c.count or 0 do parts[#parts + 1] = (names[i] or "?") .. "=" .. shown(c.spells[i]) end
    if c.count == 0 then parts[#parts + 1] = "no spells" end
    if isSecret(c.near) or c.near ~= nil then parts[#parts + 1] = "near=" .. shown(c.near) end
  end
  parts[#parts + 1] = "result=" .. shown(r)
  parts[#parts + 1] = how
  local line = table.concat(parts, " ")
  if line == self.lastRangeLine then return end
  self.lastRangeLine = line
  self.rangeLines = (self.rangeLines or 0) + 1
  self.ctx:Log("INFO", line)
end

function P:UpdateRange(b)
  -- A preview sets its own opacity (the test party shows one member out of range).
  if not b or b.unit == "player" or b.preview then return end
  if not b.enabled or not self.ctx:Get("rangeFade") or not truthy(UnitExists(b.unit)) then
    b:SetAlpha(1)
    return
  end
  b.rangeSeen = b.rangeSeen or {}
  local r, c = inRange(b.unit, b.rangeSeen)
  local out = self.ctx:Get("rangeAlpha")
  local failed
  if isSecret(r) then
    local ok, err = pcall(b.SetAlphaFromBoolean, b, r, 1, out)
    if not ok then
      b:SetAlpha(1)
      failed = tostring(err)
    end
  else
    b:SetAlpha(r and 1 or out)
  end
  self:TraceRange(b, c, r, out, failed)
end

U.Shared.spellNames = spellNames
