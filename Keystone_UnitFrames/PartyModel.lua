-- Keystone unit frames: the party's pure parts: the member frames, their pets and targets, the panel's default
-- place and slots, the visibility drivers, the text preset a member uses, the debuff rows' filters, the test
-- party and the party in the Tiles look. Covered by the offline specs (UnitFrames.lua, UnitFramesTiles.lua).
local _, U = ...
local Model = U.Model
local floor, max, min = math.floor, math.max, math.min


-- Party -------------------------------------------------------------------------------------------------------
-- Party members are fixed unit buttons in one panel: the game keeps party1..party4 packed, so the slots fill from
-- the top (or the left) without gaps. "Show yourself" puts you in the first slot. party: the member frames' rules
-- (small, with level and leader icon, no portrait); self: the player's own slot (shown only while in a group);
-- index: which test party member it shows.
Model.PARTY_PANEL = "unit.party"
Model.PARTY = {
  { id = "partyplayer", unit = "player", title = "You (party)", party = true, self = true },
  { id = "party1", unit = "party1", title = "Party member 1", party = true, index = 1 },
  { id = "party2", unit = "party2", title = "Party member 2", party = true, index = 2 },
  { id = "party3", unit = "party3", title = "Party member 3", party = true, index = 3 },
  { id = "party4", unit = "party4", title = "Party member 4", party = true, index = 4 },
}
Model.PARTY_BY_ID = {}
for _, f in ipairs(Model.PARTY) do Model.PARTY_BY_ID[f.id] = f end

-- Party pets and party targets: small frames inside each member's slot (not for your own slot: your pet and
-- target have frames of their own). mini: "pet" or "target"; owner: the member they belong to. The targets
-- have no events of their own and are polled, like target of target.
Model.PARTY_MINIS = {}
for i = 1, 4 do
  local pet = { id = "partypet" .. i, unit = "partypet" .. i, title = "Party pet " .. i, party = true, mini = "pet",
    owner = "party" .. i, index = i }
  local target = { id = "party" .. i .. "target", unit = "party" .. i .. "target", title = "Party target " .. i,
    party = true, mini = "target", owner = "party" .. i, index = i, polled = true }
  Model.PARTY_MINIS[#Model.PARTY_MINIS + 1] = pet
  Model.PARTY_MINIS[#Model.PARTY_MINIS + 1] = target
  Model.PARTY_BY_ID[pet.id], Model.PARTY_BY_ID[target.id] = pet, target
end

Model.PARTY_LAYOUTS = {
  { value = "vertical", text = "Vertical" },
  { value = "horizontal", text = "Horizontal" },
}
Model.PARTY_MEMBER = { w = 150, h = 36, hw = 120 } -- a member's default size (hw: its width side by side)
-- The member's target to its right and its pet below it, at their default sizes; gaps between them.
Model.PARTY_EXTRA = { tw = 90, tgap = 3, ph = 14, pgap = 2 }

-- The member frames in slot order, for the "Show yourself" setting.
function Model.PartyIds(showSelf)
  local ids = {}
  for _, f in ipairs(Model.PARTY) do
    if showSelf or not f.self then ids[#ids + 1] = f.id end
  end
  return ids
end

-- The panel's default place and size: on the left side of the screen, sized for every slot. Not docked to
-- anything, so it can't make a docking loop.
function Model.PartyDefault(layout, showSelf, spacing, pets, targets)
  local n = showSelf and 5 or 4
  local m, e, gap = Model.PARTY_MEMBER, Model.PARTY_EXTRA, spacing or 0
  local extraW = targets and (e.tgap + e.tw) or 0
  local slotH = m.h + (pets and (e.pgap + e.ph) or 0)
  if layout == "horizontal" then
    local sw = m.hw + extraW
    return { point = "LEFT", x = 24, y = 60, w = n * sw + (n - 1) * gap, h = slotH }
  end
  return { point = "LEFT", x = 24, y = 60, w = m.w + extraW, h = n * slotH + (n - 1) * gap }
end

-- Inside one slot (w x h): where the member, its target (right) and its pet (below the member) go, as offsets
-- from the slot's top left (y counts down). The parts keep the proportions of their default sizes, so a bigger
-- panel makes all of them bigger. targets / pets: whether those are on.
function Model.PartyCell(w, h, pets, targets)
  local m, e = Model.PARTY_MEMBER, Model.PARTY_EXTRA
  local mw, mh = w, h
  local cell = {}
  if targets then
    local share = e.tw / (m.w + e.tgap + e.tw)
    local tw = max(1, floor(w * share + 0.5))
    mw = max(1, w - tw - e.tgap)
    cell.target = { x = mw + e.tgap, y = 0, w = tw, h = 0 } -- height set below, as the member's
  end
  if pets then
    local share = e.ph / (m.h + e.pgap + e.ph)
    local ph = max(1, floor(h * share + 0.5))
    mh = max(1, h - ph - e.pgap)
    cell.pet = { x = 0, y = mh + e.pgap, w = mw, h = ph }
  end
  if cell.target then cell.target.h = mh end
  cell.member = { x = 0, y = 0, w = mw, h = mh }
  return cell
end

-- n slots across a w x h panel, one under the other (vertical) or side by side, spacing apart. Each slot gets
-- an equal share of the panel; offsets from its top left (y counts down).
function Model.PartySlots(w, h, n, layout, spacing)
  spacing = max(0, spacing or 0)
  n = max(1, n)
  local out = {}
  if layout == "horizontal" then
    local sw = max(1, floor((w - spacing * (n - 1)) / n))
    for i = 1, n do out[i] = { x = (i - 1) * (sw + spacing), y = 0, w = sw, h = max(1, h) } end
  else
    local sh = max(1, floor((h - spacing * (n - 1)) / n))
    for i = 1, n do out[i] = { x = 0, y = (i - 1) * (sh + spacing), w = max(1, w), h = sh } end
  end
  return out
end

-- Secure visibility drivers (macro conditions, so they work in combat). The panel's: hidden in a raid when
-- asked (nil: always shown). Your own slot: only while in a group.
function Model.PartyDriver(hideInRaid)
  if hideInRaid then return "[group:raid] hide; show" end
  return nil
end
Model.PARTY_SELF_DRIVER = "[group] show; hide"

-- The health text preset a frame uses. Big frames: the setting. Party members: the setting, but the two wide
-- ones (current and percent, current / max) become the percent. Other small frames: the percent.
function Model.FramePreset(preset, kind)
  if kind == "big" or preset == "off" then return preset end
  if kind == "party" then
    if preset == "curpct" or preset == "both" then return "percent" end
    -- A custom template is the user's own choice of width: party members follow it too.
    return preset
  end
  return "percent"
end

-- Debuffs on party members: one short row per member, debuffs you can remove first ("RAID" in the game's aura
-- filter means dispellable by you), then the rest. Out of sight the game can't tell, so one group of everything
-- (none with "Only dispellable").
Model.PARTY_DEBUFFS = 4

function Model.PartyDebuffFilters(onlyDispel, outOfSight, count)
  if outOfSight then
    return { dispel = { filter = "HARMFUL|RAID", count = 0 },
             other = { filter = "HARMFUL", count = onlyDispel and 0 or count } }
  end
  return { dispel = { filter = "HARMFUL|RAID", count = count },
           other = { filter = "HARMFUL|!RAID", count = onlyDispel and 0 or count } }
end

-- Width of a row of n icons of size with gaps.
function Model.PartyDebuffWidth(n, size, gap)
  return n * size + max(0, n - 1) * (gap or 0)
end

-- The test party (mover and "Test party"): party1..party4 in order. health and power are shares of the bar;
-- heals: { mine, others } shares; shield: a share; far: out of range; marker: a raid marker index.
Model.TEST_PARTY = {
  { name = "Thargan", surname = "Ironhide", class = "WARRIOR", role = "TANK", level = 60, health = 0.78, maxHealth = 4800, power = "RAGE", powerShare = 0.35,
    maxPower = 100, leader = true, trail = 0.9,
    debuffs = { { icon = "Interface\\Icons\\Spell_Nature_NullifyDisease", type = "Disease" } } },
  { name = "Liraelle", surname = "Dawnmere", class = "PRIEST", role = "HEALER", level = 59, health = 0.41, maxHealth = 2900, power = "MANA", powerShare = 0.62,
    maxPower = 3600, heals = { 0.14, 0.08 }, shield = 0.12, marker = 1,
    debuffs = { { icon = "Interface\\Icons\\Spell_Frost_FrostNova", type = "Magic" },
                { icon = "Interface\\Icons\\Spell_Shadow_CurseOfTounges", type = "Curse" },
                { icon = "Interface\\Icons\\Ability_Warrior_Sunder", type = "none" } } },
  { name = "Vessk", surname = "Thorne", class = "ROGUE", role = "DAMAGER", level = 60, health = 0, maxHealth = 3300, power = "ENERGY", powerShare = 1,
    maxPower = 100, dead = true, far = true,
    debuffs = { { icon = "Interface\\Icons\\Spell_Nature_NullifyPoison", type = "Poison" } } },
  { name = "Corwyn", surname = "Ashvale", class = "MAGE", role = "DAMAGER", level = 58, health = 0.66, maxHealth = 2600, power = "MANA", powerShare = 0,
    maxPower = 3900, offline = true, debuffs = {} },
}

-- Party slots in the Tiles look: each member at its own size, its target to the right and its pet under it.
-- member, target, pet: { w, h } (target / pet nil when off). Returns the slots ({ x, y, w, h, member, target, pet },
-- each part an offset from the panel's top left) and the panel's size.
function Model.PartyTiles(n, layout, spacing, member, target, pet)
  local gap = 4
  local sw = member[1] + (target and gap + target[1] or 0)
  local sh = member[2] + (pet and gap + pet[2] or 0)
  if target then sh = max(sh, target[2]) end
  local slots = {}
  for i = 1, n do
    local x, y = 0, 0
    if layout == "horizontal" then x = (i - 1) * (sw + spacing) else y = (i - 1) * (sh + spacing) end
    local s = { x = x, y = y, w = sw, h = sh, member = { x = x, y = y, w = member[1], h = member[2] } }
    if target then s.target = { x = x + member[1] + gap, y = y, w = target[1], h = target[2] } end
    if pet then s.pet = { x = x + member[1] - pet[1], y = y + member[2] + gap, w = pet[1], h = pet[2] } end
    slots[i] = s
  end
  local W = layout == "horizontal" and (n * sw + (n - 1) * spacing) or sw
  local H = layout == "horizontal" and sh or (n * sh + (n - 1) * spacing)
  return slots, W, H
end
