-- Keystone status bar: the pure parts (layout of the cells, the order setting, latency tiers, gold scope), so the
-- offline specs can cover them (Keystone/tests/specs/StatusBar.lua).
local _, S = ...
local Pack = {}
S.Pack = Pack

Pack.XP_MIN = 80 -- an XP slot narrower than this is left out

-- Width of a group of cells with `gap` between them.
local function groupWidth(widths, gap)
  local w = 0
  for i, cw in ipairs(widths) do w = w + cw + (i > 1 and gap or 0) end
  return w
end

-- Places the first n cells of a group from x; returns the x of each cell.
local function place(widths, x, gap, out, n)
  for i = 1, n or #widths do
    local cw = widths[i]
    out[#out + 1] = { x = x, w = cw }
    x = x + cw + gap
  end
end

-- Lays out one row.
-- opts.left / opts.right: cell widths of the two groups (the order setting splits them at "|").
-- opts.gap, opts.pad: space between cells and at both ends.
-- opts.width: the bar's width (full width), or nil to size the bar to its content.
-- opts.xp: nil, or { place = "fill" | "start" | "end", width = n } for the embedded XP bar. "fill" takes the
--   space between the groups (at full width; otherwise opts.xp.width, between the groups).
-- Returns { width, left = { {x, w} }, right = { {x, w} }, xp = {x, w} or nil }. At full width, when the groups
-- don't fit side by side, cells are left out from the end of the order (the right group's last first, then the
-- left group's) until they do: a group's list then holds fewer slots than it has cells, and the rest get none.
function Pack.Layout(opts)
  local gap, pad = opts.gap or 8, opts.pad or 6
  local left, right = opts.left or {}, opts.right or {}
  local lw, rw = groupWidth(left, gap), groupWidth(right, gap)
  local xp = opts.xp
  local out = { left = {}, right = {} }

  if not opts.width then
    -- Content-sized: start XP, left group, fill XP, right group, end XP; one gap between parts.
    local parts = {}
    local function add(kind, w) if w > 0 then parts[#parts + 1] = { kind = kind, w = w } end end
    if xp and xp.place == "start" then add("xp", xp.width) end
    add("left", lw)
    if xp and xp.place ~= "start" and xp.place ~= "end" then add("xp", xp.width) end
    add("right", rw)
    if xp and xp.place == "end" then add("xp", xp.width) end
    local x = pad
    for i, part in ipairs(parts) do
      if i > 1 then x = x + gap end
      if part.kind == "xp" then out.xp = { x = x, w = part.w }
      else place(part.kind == "left" and left or right, x, gap, out[part.kind]) end
      x = x + part.w
    end
    out.width = x + pad
    return out
  end

  local width = opts.width
  local from, to = pad, width - pad -- free span for the groups
  if xp and xp.place == "start" then
    out.xp = { x = pad, w = xp.width }
    from = pad + xp.width + gap
  elseif xp and xp.place == "end" then
    out.xp = { x = width - pad - xp.width, w = xp.width }
    to = width - pad - xp.width - gap
  end
  local nl, nr = #left, #right
  while nl + nr > 0 and lw + rw + ((nl > 0 and nr > 0) and gap or 0) > to - from do
    if nr > 0 then
      rw = rw - right[nr] - (nr > 1 and gap or 0)
      nr = nr - 1
    else
      lw = lw - left[nl] - (nl > 1 and gap or 0)
      nl = nl - 1
    end
  end
  place(left, from, gap, out.left, nl)
  place(right, to - rw, gap, out.right, nr)
  if xp and xp.place ~= "start" and xp.place ~= "end" then
    local x1 = from + lw + (lw > 0 and gap or 0)
    local x2 = to - rw - (rw > 0 and gap or 0)
    out.xp = { x = x1, w = x2 - x1 }
  end
  if out.xp and out.xp.w < Pack.XP_MIN then out.xp = nil end
  out.width = width
  return out
end

-- "a, b | c" -> { "a", "b" }, { "c" }. Unknown ids are an error; known ids missing from the text are added
-- to the right group in `known` order, so a new item always shows up somewhere.
function Pack.ParseOrder(text, known)
  local isKnown = {}
  for _, id in ipairs(known) do isKnown[id] = true end
  text = tostring(text or "")
  local _, bars = text:gsub("|", "")
  if bars > 1 then return nil, "more than one '|'" end
  local leftText, rightText = text:match("^(.-)|(.*)$")
  if not leftText then leftText, rightText = text, "" end
  local left, right, seen = {}, {}, {}
  for _, side in ipairs({ { leftText, left }, { rightText, right } }) do
    for id in side[1]:gmatch("[^,%s]+") do
      if not isKnown[id] then return nil, "unknown item '" .. id .. "'" end
      if not seen[id] then
        seen[id] = true
        side[2][#side[2] + 1] = id
      end
    end
  end
  for _, id in ipairs(known) do
    if not seen[id] then right[#right + 1] = id end
  end
  return left, right
end

function Pack.ValidOrder(text, known)
  local ok, err = Pack.ParseOrder(text, known)
  if not ok then return false, err end
  return true
end

-- True when the visibility rules (Layout's "[cond, ...] action; ..." syntax) may hide the bar in combat: a
-- "hide" clause that can apply in combat comes before any clause that is sure to apply there.
function Pack.HidesInCombat(rules)
  for clause in tostring(rules or ""):gmatch("[^;]+") do
    local conds, action = clause:match("^%s*%[(.-)%]%s*(%a+)%s*$")
    if not conds then conds, action = "", clause:match("^%s*(%a+)%s*$") end
    action = action and action:lower()
    local possible, sure = true, true
    for c in conds:lower():gmatch("[^,%s]+") do
      if c == "nocombat" then possible = false end
      if c ~= "combat" then sure = false end
    end
    if possible and action == "hide" then return true end
    if possible and sure and action then return false end
  end
  return false
end

-- Latency color tier: "good" below 100 ms, "fair" below 250, else "poor".
function Pack.LatencyTier(ms)
  if ms >= 250 then return "poor" elseif ms >= 100 then return "fair" end
  return "good"
end

-- Gold records counted under a scope: "all", "faction" (same faction as me), "self".
function Pack.CountsGold(record, scope, me)
  if scope == "self" then return record.key == me.key end
  if scope == "faction" then return record.faction == nil or record.faction == me.faction end
  return true
end
