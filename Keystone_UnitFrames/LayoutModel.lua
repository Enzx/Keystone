-- Keystone unit frames: layouts and the frame editor, the pure parts (UNITFRAMES §9), covered by the offline specs
-- (Keystone/tests/specs/UnitFramesLayouts.lua).
--
-- A layout is a named set of unit frame settings the player makes in the editor. "Default" is the plugin's
-- settings themselves; every other layout keeps only the values it changes from Default, so a change to Default
-- reaches every layout that doesn't change that setting. Layouts are tried in their order, and the first whose
-- condition holds is in use; when none holds, Default is. A condition is picked from chips (In combat, Healer,
-- Dungeon, Party, Mounted...): within a group of chips any one picked will do, and the groups must all hold, or
-- any one of them ("Match all" / "Match any").
--
-- The stored value (the hidden data option "layouts", Options.lua) is { n = <last id number>, list = { layout,
-- ... } }, a layout being { id = "L3", name = "Healer", when = { match = "all"|"any", conds = { [cond] = true } },
-- values = { [setting key] = value } }. It is never changed in place: each change makes a new table (the functions
-- below return one), so Undo and Reset keep the old.
local _, U = ...
local M = U.Model
local floor, max, min = math.floor, math.max, math.min

M.LAYOUT_DEFAULT = "default"
M.LAYOUT_MAX = 12
M.LAYOUT_NAME_MAX = 32
-- The key a layout's store answers with the layout's id (Layouts.lua: P:LayoutStore), so a row's dependency or note
-- that reads through the page's getter can tell which layout it is on. No option has it; the settings page and
-- Default's store answer nil.
M.LAYOUT_ID_KEY = "~layout"

-- The chips, by group. cond: the host's condition (ctx:Condition, the visibility rule language). This client has
-- no arenas, so there is no Arena chip; "Resting" is a city or an inn.
M.LAYOUT_CHIPS = {
  { key = "combat", label = "Combat", chips = {
    { cond = "combat", label = "In combat" }, { cond = "nocombat", label = "Out of combat" } } },
  { key = "role", label = "Role", chips = {
    { cond = "role:tank", label = "Tank" }, { cond = "role:healer", label = "Healer" },
    { cond = "role:damage", label = "Damage" } } },
  { key = "where", label = "Where", chips = {
    { cond = "noinstance", label = "World" }, { cond = "instance:dungeon", label = "Dungeon" },
    { cond = "instance:raid", label = "Raid" }, { cond = "instance:battleground", label = "Battleground" },
    { cond = "resting", label = "Resting" } } },
  { key = "group", label = "Group", chips = {
    { cond = "nogroup", label = "Solo" }, { cond = "party", label = "Party" }, { cond = "raid", label = "Raid" } } },
  { key = "mount", label = "Mount", chips = {
    { cond = "mounted", label = "Mounted" }, { cond = "nomounted", label = "Not mounted" } } },
}
-- cond -> { group = the group's key, label }
M.LAYOUT_CHIP = {}
for _, g in ipairs(M.LAYOUT_CHIPS) do
  for _, c in ipairs(g.chips) do M.LAYOUT_CHIP[c.cond] = { group = g.key, label = c.label } end
end

-- Whether a layout's condition holds. test(cond) answers one chip. No chip picked: never (such a layout is used
-- only while the player picks it with "Use this layout now").
function M.LayoutHolds(when, test)
  if type(when) ~= "table" or type(when.conds) ~= "table" then return false end
  local any = when.match == "any"
  local groups = 0
  for _, g in ipairs(M.LAYOUT_CHIPS) do
    local picked, ok = false, false
    for _, c in ipairs(g.chips) do
      if when.conds[c.cond] then
        picked = true
        if not ok and test(c.cond) then ok = true end
      end
    end
    if picked then
      groups = groups + 1
      if any and ok then return true end
      if not any and not ok then return false end
    end
  end
  if groups == 0 then return false end
  return not any
end

-- The layout in use: the one the editor shows (pinned), else the one the player picked with "Use this layout
-- now" (forced), else the first in the list whose condition holds, else Default. A pinned or forced id that is no
-- longer there doesn't count.
function M.ActiveLayout(data, test, forced, pinned)
  local list = type(data) == "table" and data.list or nil
  if type(list) ~= "table" then return M.LAYOUT_DEFAULT end
  for _, want in ipairs({ pinned or false, forced or false }) do
    if want == M.LAYOUT_DEFAULT then return want end
    if want then
      for _, l in ipairs(list) do if l.id == want then return want end end
    end
  end
  for _, l in ipairs(list) do
    if M.LayoutHolds(l.when, test) then return l.id end
  end
  return M.LAYOUT_DEFAULT
end

-- A layout's condition in words, for its row in the editor: "Healer and (Dungeon or Raid)". "" when none is picked.
function M.LayoutWhenText(when)
  if type(when) ~= "table" or type(when.conds) ~= "table" then return "" end
  local parts = {}
  for _, g in ipairs(M.LAYOUT_CHIPS) do
    local names = {}
    for _, c in ipairs(g.chips) do
      if when.conds[c.cond] then names[#names + 1] = c.label end
    end
    if #names == 1 then parts[#parts + 1] = names[1]
    elseif #names > 1 then parts[#parts + 1] = "(" .. table.concat(names, " or ") .. ")" end
  end
  if #parts == 1 then return (parts[1]:gsub("^%((.*)%)$", "%1")) end
  return table.concat(parts, when.match == "any" and " or " or " and ")
end

-- Whether any layout uses a chip of a group (the plugin checks the mount often only when one does).
function M.LayoutsUse(data, group)
  for _, l in ipairs(type(data) == "table" and data.list or {}) do
    for cond in pairs(l.when and l.when.conds or {}) do
      local chip = M.LAYOUT_CHIP[cond]
      if chip and chip.group == group then return true end
    end
  end
  return false
end

-- Setting keys a layout never holds: the layouts themselves.
M.LAYOUT_SKIP = { layouts = true }

local function trimName(name)
  if type(name) ~= "string" then return nil end
  name = name:gsub("[%c|]", ""):match("^%s*(.-)%s*$")
  if name == "" then return nil end
  if #name > M.LAYOUT_NAME_MAX then name = name:sub(1, M.LAYOUT_NAME_MAX) end
  return name
end

-- A clean copy of a stored or imported value: known layouts only (at most LAYOUT_MAX, ids "L<number>", each once),
-- names cut to LAYOUT_NAME_MAX, known chips only, and each value passed through check(key, value) -> ok, value
-- (the option's own check; an unknown key or a bad value is left out).
function M.CleanLayouts(v, check)
  local out = { n = 0, list = {} }
  if type(v) ~= "table" then return out end
  local n = tonumber(v.n)
  out.n = n and max(0, min(9999, floor(n))) or 0
  local seen = {}
  for _, l in ipairs(type(v.list) == "table" and v.list or {}) do
    local id = type(l) == "table" and type(l.id) == "string" and l.id:match("^L(%d+)$") and l.id or nil
    if id and not seen[id] and #out.list < M.LAYOUT_MAX then
      seen[id] = true
      out.n = max(out.n, tonumber(id:sub(2)) or 0)
      local when = { match = "all", conds = {} }
      if type(l.when) == "table" then
        if l.when.match == "any" then when.match = "any" end
        for cond, on in pairs(type(l.when.conds) == "table" and l.when.conds or {}) do
          if on == true and M.LAYOUT_CHIP[cond] then when.conds[cond] = true end
        end
      end
      local values = {}
      for key, value in pairs(type(l.values) == "table" and l.values or {}) do
        if type(key) == "string" and not M.LAYOUT_SKIP[key] and value ~= nil then
          local ok, clean = check(key, value)
          if ok and clean ~= nil then values[key] = clean end
        end
      end
      out.list[#out.list + 1] = { id = id, name = trimName(l.name) or ("Layout " .. id:sub(2)), when = when, values = values }
    end
  end
  return out
end

-- Copy-on-write helpers: each returns a new top table, sharing what didn't change.
local function copyLayout(l)
  local when = { match = l.when and l.when.match or "all", conds = {} }
  for k, v in pairs(l.when and l.when.conds or {}) do when.conds[k] = v end
  local values = {}
  for k, v in pairs(l.values or {}) do values[k] = v end
  return { id = l.id, name = l.name, when = when, values = values }
end

local function copyData(data)
  local out = { n = type(data) == "table" and tonumber(data.n) or 0, list = {} }
  for i, l in ipairs(type(data) == "table" and data.list or {}) do out.list[i] = l end
  return out
end

-- The layout with this id and where it is in the list.
function M.LayoutFind(data, id)
  for i, l in ipairs(type(data) == "table" and data.list or {}) do
    if l.id == id then return l, i end
  end
  return nil
end

-- A name no layout has yet: base, else "base 2", "base 3"...
function M.LayoutFreeName(data, base)
  base = trimName(base) or "Layout"
  local taken = { default = true }
  for _, l in ipairs(type(data) == "table" and data.list or {}) do taken[l.name:lower()] = true end
  if not taken[base:lower()] then return base end
  for i = 2, 99 do
    local name = (base:sub(1, M.LAYOUT_NAME_MAX - 3)) .. " " .. i
    if not taken[name:lower()] then return name end
  end
  return base
end

-- A new layout at the end of the list: empty, or a copy of from (a layout) with its values and condition. Returns
-- the new data and the new id, or nil when the list is full.
function M.LayoutAdd(data, name, from)
  local out = copyData(data)
  if #out.list >= M.LAYOUT_MAX then return nil end
  out.n = (out.n or 0) + 1
  local l = from and copyLayout(from) or { when = { match = "all", conds = {} }, values = {} }
  l.id = "L" .. out.n
  l.name = M.LayoutFreeName(data, name or (from and from.name) or "Layout")
  out.list[#out.list + 1] = l
  return out, l.id
end

-- The same data with one layout changed by fn(copy of it); nil when there is no such layout.
local function withLayout(data, id, fn)
  local _, at = M.LayoutFind(data, id)
  if not at then return nil end
  local out = copyData(data)
  local l = copyLayout(out.list[at])
  fn(l)
  out.list[at] = l
  return out
end

function M.LayoutRename(data, id, name)
  name = trimName(name)
  if not name then return nil end
  return withLayout(data, id, function(l) l.name = name end)
end

function M.LayoutDelete(data, id)
  local _, at = M.LayoutFind(data, id)
  if not at then return nil end
  local out = copyData(data)
  table.remove(out.list, at)
  return out
end

-- Moves a layout by delta places (-1: up, earlier, tried first), kept inside the list.
function M.LayoutMove(data, id, delta)
  local _, at = M.LayoutFind(data, id)
  if not at then return nil end
  local out = copyData(data)
  local to = max(1, min(#out.list, at + delta))
  if to == at then return out end
  local l = table.remove(out.list, at)
  table.insert(out.list, to, l)
  return out
end

-- One value of a layout (nil: back to Default's).
function M.LayoutSetValue(data, id, key, value)
  return withLayout(data, id, function(l) l.values[key] = value end)
end

-- One chip on or off.
function M.LayoutSetCond(data, id, cond, on)
  if not M.LAYOUT_CHIP[cond] then return nil end
  return withLayout(data, id, function(l) l.when.conds[cond] = on and true or nil end)
end

function M.LayoutSetMatch(data, id, match)
  return withLayout(data, id, function(l) l.when.match = match == "any" and "any" or "all" end)
end

-- A setting's value as a layout sees it: the layout's own value, else what Default stores, else (for a setting
-- that takes another one's value while unset, follows[key]) that one's value as the layout sees it, else
-- base(key): Default's value with its default, theme or inheritance (ctx:Get). over: the layout's values (nil:
-- Default itself), stored(key): Default's stored value or nil.
function M.LayerGet(key, over, stored, follows, base)
  local k = key
  for _ = 1, 8 do
    if over then
      local v = over[k]
      if v ~= nil then return v end
    end
    local s = stored(k)
    if s ~= nil then return s end
    local f = over and follows[k]
    if not f then return base(k) end
    k = f
  end
  return base(k)
end

-- In combat some settings can't change: what sizes a secure frame, places a protected aura row, or turns frames
-- on and off. held: the settings (a set of keys) that stay as the layout in use before combat had them until it
-- ends: every size, the options marked geometry (what shapes the Tiles frame: look, portrait, side column, level,
-- percent column, the side column's icons, combo pips), and those whose change turns frames or aura rows on, off
-- or around (refresh "frames" or "auras"). lists: the option lists (P.options, Model.SIZE_OPTS).
function M.HeldKeys(lists)
  local held = {}
  local function walk(list)
    for _, o in ipairs(list) do
      if o.type == "group" then walk(o.children)
      elseif o.key and not o.copy and (M.SIZE_KEY[o.key] or o.geometry or o.refresh == "frames" or o.refresh == "auras") then
        held[o.key] = true
      end
    end
  end
  for _, list in ipairs(lists) do walk(list) end
  return held
end

-- Which layout a key is read from: the one in use, or for a held key the one whose sizes and places the frames have
-- (they differ only between a switch in combat and its end). key may be a frame's or a kind's copy ("target.look",
-- "all-big.width").
function M.LayerFor(key, held, active, applied)
  local base = M.KeyScope(key)
  if held[base] then return applied end
  return active
end

-- Editor geometry ---------------------------------------------------------------------------------------------
-- Rects are { l, r, t, b } in screen units, y up.

-- The cell of the 3x3 grid over a frame a point falls in: "tl", "t", "tr", "l", "r", "bl", "b", "br", or nil for
-- the middle. Points outside the frame take the nearest edge's cells.
function M.SpotAt(x, y, r)
  local w, h = r.r - r.l, r.t - r.b
  local col = (x < r.l + w / 3 and "l") or (x > r.r - w / 3 and "r") or "m"
  local row = (y > r.t - h / 3 and "t") or (y < r.b + h / 3 and "b") or "m"
  if row == "m" then
    if col == "m" then return nil end
    return col
  end
  if col == "m" then return row end
  return row .. col
end

-- Where an aura row dropped at a point goes (Model.AURA_PLACES): a corner above or below, a side, or "panel" (its
-- own panel) for the middle and for points well away from the frame. The middle of the top and bottom edges isn't
-- a place (a row can't be centred), so it takes the nearer corner.
M.AURA_DROP_FAR = 48
function M.AuraSpotAt(x, y, r)
  local far = M.AURA_DROP_FAR
  if x < r.l - far or x > r.r + far or y > r.t + far or y < r.b - far then return "panel" end
  local spot = M.SpotAt(x, y, r)
  if spot == nil then return "panel" end
  if spot == "t" or spot == "b" then return spot .. (x < (r.l + r.r) / 2 and "l" or "r") end
  return spot
end

-- Where a cast bar dropped at a point goes (castPlace): "above" or "below" the frame, "name" on the name tile (name:
-- its rect, nil for looks without one), or "panel" (its own panel) well away from the frame.
M.CAST_DROP_FAR = 60
function M.CastDropAt(x, y, frame, name)
  local far = M.CAST_DROP_FAR
  if x < frame.l - far or x > frame.r + far or y > frame.t + far or y < frame.b - far then return "panel" end
  if y > frame.t then return "above" end
  if y < frame.b then return "below" end
  if name and x >= name.l and x <= name.r and y >= name.b and y <= name.t then return "name" end
  return y > (frame.t + frame.b) / 2 and "above" or "below"
end

local function clamp(v, lo, hi) return max(lo, min(hi, v)) end

-- Dragging the line between the health and power bars by dy (down positive): health grows by what power gives,
-- each kept in its range (lim: { min, max }). Returns the new health and power heights.
function M.SplitBars(hp, pp, dy, hpLim, ppLim)
  local want = dy >= 0 and floor(dy + 0.5) or -floor(-dy + 0.5)
  local newHp = clamp(hp + want, hpLim[1], hpLim[2])
  local newPp = clamp(pp - (newHp - hp), ppLim[1], ppLim[2])
  newHp = clamp(hp + (pp - newPp), hpLim[1], hpLim[2])
  return newHp, newPp
end

-- A size dragged by d, rounded and kept in its range.
function M.DragSize(v, d, lo, hi)
  return clamp(floor(v + d + 0.5), lo, hi)
end

-- The parts of a frame the editor selects, in the order its part list shows them. region: the frame's field the
-- click area covers; spot: the place setting an icon is dragged to.
M.EDITOR_PARTS = {
  { key = "frame", label = "Frame" },
  { key = "health", label = "Health bar", region = "health" },
  { key = "power", label = "Power bar", region = "power" },
  { key = "name", label = "Name", region = "name" },
  { key = "level", label = "Level", region = "level" },
  { key = "portrait", label = "Portrait", region = "portrait" },
  { key = "class", label = "Class icon", region = "cls", spot = "classIconPlace" },
  { key = "faction", label = "Faction icon", region = "faction", spot = "factionIconPlace" },
  { key = "role", label = "Role icon", region = "role", spot = "roleIconPlace" },
  { key = "leader", label = "Leader and assist", region = "leader", spot = "leaderIconPlace" },
  { key = "raid", label = "Raid marker", region = "raid", spot = "raidMarkerPlace" },
  { key = "state", label = "Combat and resting", region = "state", spot = "combatIconPlace" },
  { key = "combo", label = "Combo points", region = "pips", spot = "comboPointsPlace" },
  { key = "cast", label = "Cast bar" },
  { key = "buffs", label = "Buffs" },
  { key = "debuffs", label = "Debuffs" },
}
M.EDITOR_PART = {}
for _, p in ipairs(M.EDITOR_PARTS) do M.EDITOR_PART[p.key] = p end

local function inPart(field, part)
  if type(field) == "string" then return field == part end
  if type(field) == "table" then
    for _, p in ipairs(field) do if p == part then return true end end
  end
  return false
end

-- The settings a part lists for a frame, in declaration order: the options whose part field names it (a part, or a
-- list of them) and whose frames field lets the frame list it (Model.ForFrame; partFrames[part], when given, in
-- place of frames for that part). Three fields move a setting from its place in the declaration: lead = true puts
-- it first (the part's main switch, "Target frame"), after = "<key>" right after that setting when the part lists
-- it (the sizes, Model.SIZE_OPTS, which are declared apart: "Value text size" after "Value text font"), else at
-- the end. A header (type "header": a hidden one with a key heads its rows in the editor only) with no row after
-- it before the next header is left out. Also returns the headers' keys, as a set.
function M.EditorPartKeys(lists, part, def, scope)
  local keys, lead, later, heads = {}, {}, {}, {}
  local function walk(list)
    for _, o in ipairs(list) do
      if o.type == "group" then walk(o.children)
      elseif o.key and not o.copy and inPart(o.part, part)
          and M.ForFrame(o.partFrames and o.partFrames[part] or o.frames, def, scope) then
        if o.type == "header" then heads[o.key] = true end
        if o.lead then lead[#lead + 1] = o.key
        elseif o.after then later[#later + 1] = o
        else keys[#keys + 1] = o.key end
      end
    end
  end
  for _, list in ipairs(lists) do walk(list) end
  for _, o in ipairs(later) do
    local at
    for i, k in ipairs(keys) do if k == o.after then at = i end end
    if at then table.insert(keys, at + 1, o.key) else keys[#keys + 1] = o.key end
  end
  for i = #lead, 1, -1 do table.insert(keys, 1, lead[i]) end
  local out = {}
  for i, k in ipairs(keys) do
    if not heads[k] or (keys[i + 1] and not heads[keys[i + 1]]) then out[#out + 1] = k end
  end
  return out, heads
end

-- A frame's parts with their settings: { key, label, region, spot, keys }, leaving out parts with nothing to set
-- (a header alone is nothing) and those has(part) says the frame lacks (the frame part is always there).
function M.EditorParts(lists, def, scope, has)
  local out = {}
  for _, p in ipairs(M.EDITOR_PARTS) do
    if p.key == "frame" or not has or has(p) then
      local keys, heads = M.EditorPartKeys(lists, p.key, def, scope)
      local rows = 0
      for _, k in ipairs(keys) do if not heads[k] then rows = rows + 1 end end
      if rows > 0 then
        out[#out + 1] = { key = p.key, label = p.label, region = p.region, spot = p.spot, keys = keys }
      end
    end
  end
  return out
end

-- Part fields a declaration may name: every editor part; an after field names another option. Model.OptionProblems
-- also wants a part for every own option, so the editor reaches all of them.
function M.PartProblems(lists)
  local problems, known = {}, {}
  local function check(o)
    local field = o.part
    if field == nil then
      if o.own then problems[#problems + 1] = o.key .. ": own, but in no editor part" end
      return
    end
    local list = type(field) == "table" and field or { field }
    for _, p in ipairs(list) do
      if not M.EDITOR_PART[p] then problems[#problems + 1] = o.key .. ": no editor part " .. tostring(p) end
    end
    if o.after ~= nil and not known[o.after] then
      problems[#problems + 1] = o.key .. ": after " .. tostring(o.after) .. ", which no option is"
    end
  end
  local function walk(list, fn)
    for _, o in ipairs(list) do
      if o.type == "group" then walk(o.children, fn) elseif o.key and not o.copy then fn(o) end
    end
  end
  for _, list in ipairs(lists) do walk(list, function(o) known[o.key] = true end) end
  for _, list in ipairs(lists) do walk(list, check) end
  return problems
end
