-- Keystone unit frames: the aura rows' pure parts (UNITFRAMES §7.1): places on the 3x3 grid, growth, corners,
-- icons per row, attachment, the aura panel's size and fit, the flow of the mover's samples, the time left's
-- formats and colors, and each row's filters. Covered by the offline specs (Keystone/tests/specs/UnitFrames.lua).
local _, U = ...
local Model = U.Model
local floor, max, min = math.floor, math.max, math.min

-- Auras --------------------------------------------------------------------------------------------------------
-- Buffs and debuffs of player, target and focus: a buff row and a debuff row, each attached to its frame (above,
-- below, left or right of it, the two kinds on the same side or on different ones) or in a panel of its own in the
-- mover. Each row has its icons per row and rows; a panel of its own is as big as its rows, and dragging its
-- corner in the mover changes them. Rows grow away from the frame.
Model.AURA_ICON = 32 -- icons are built at this size; the rows are scaled to the chosen size
Model.AURA_GAP = 2
Model.AURA_PER_ROW_MAX = 20 -- the settings' upper ends (Options.lua)
Model.AURA_ROWS_MAX = 6
Model.AURA_BIG = 1.5 -- your own auras, when drawn bigger and the setting is untouched (50% bigger)
Model.AURA_SAMPLES_MAX = 40 -- the mover shows at most this many sample icons per row

function Model.AuraPanelId(id) return "unit." .. id .. ".auras" end

function Model.AuraDefault(id)
  local f = Model.BY_ID[id]
  return { point = "BOTTOMLEFT", rel = Model.PanelId(id), relPoint = "TOPLEFT", x = 0, y = f.combo and 14 or 6,
           w = f.default.w, h = 44 }
end

Model.AURA_FILTERS = {
  { value = "all", text = "All" },
  { value = "mine", text = "Only yours" },
  { value = "off", text = "Off" },
}
-- What each kind of row shows. "dispel" (debuffs only) is the game's RAID filter: debuffs you can remove.
Model.AURA_SHOWN = {
  buffs = Model.AURA_FILTERS,
  debuffs = {
    { value = "all", text = "All" },
    { value = "mine", text = "Only yours" },
    { value = "dispel", text = "Only those you can remove" },
    { value = "off", text = "Off" },
  },
}

-- Where a row sits, picked on the 3x3 grid of places (the options' widget "spots", as the indicators' places are):
-- a corner puts the row above or below the frame, starting at that corner; l and r beside it; the middle cell is a
-- panel of its own in the mover. All but the panel are attached to the frame and follow it. The middle of the top
-- and bottom edges isn't offered: a row can't be centred, as its length is hidden once it shows auras.
Model.AURA_PLACES = {
  { value = "panel", text = "Own panel, placed in the mover" },
  { value = "tl", text = "Above the frame, from the left" },
  { value = "tr", text = "Above the frame, from the right" },
  { value = "l", text = "Left of the frame" },
  { value = "r", text = "Right of the frame" },
  { value = "bl", text = "Below the frame, from the left" },
  { value = "br", text = "Below the frame, from the right" },
}
-- A place's side of the frame ("above", "below", "left", "right" or "panel"), and for a corner whether the row
-- starts at the left (true) or the right (false); nil where "Icons fill" decides.
local AURA_SPOT = {
  tl = { "above", true }, tr = { "above", false }, bl = { "below", true }, br = { "below", false },
  l = { "left" }, r = { "right" }, panel = { "panel" },
}
function Model.AuraSpot(place)
  local s = AURA_SPOT[place] or AURA_SPOT.tl
  return s[1], s[2]
end
Model.AURA_GROW = {
  { value = "auto", text = "Away from the frame" },
  { value = "up", text = "Up" },
  { value = "down", text = "Down" },
}
Model.AURA_FILL = {
  { value = "auto", text = "Automatic" },
  { value = "left", text = "From the left" },
  { value = "right", text = "From the right" },
}
-- Where a text sits on an icon (the time left, the stack count), picked on the 3x3 grid with a middle cell "middle"
-- (K.Spots("middle"), Options.lua): the font string's point and offset (inside the icon's edge), and its
-- justification.
Model.AURA_TEXT_POINT = {
  tl = { point = "TOPLEFT", x = 2, y = -2, justify = "LEFT" },
  t = { point = "TOP", x = 0, y = -2, justify = "CENTER" },
  tr = { point = "TOPRIGHT", x = -1, y = -2, justify = "RIGHT" },
  l = { point = "LEFT", x = 2, y = 0, justify = "LEFT" },
  middle = { point = "CENTER", x = 0, y = 0, justify = "CENTER" },
  r = { point = "RIGHT", x = -1, y = 0, justify = "RIGHT" },
  bl = { point = "BOTTOMLEFT", x = 2, y = 2, justify = "LEFT" },
  b = { point = "BOTTOM", x = 0, y = 2, justify = "CENTER" },
  br = { point = "BOTTOMRIGHT", x = -1, y = 2, justify = "RIGHT" },
}
-- A text's point for a place, or for the fallback place when that one isn't known.
function Model.AuraTextPoint(spot, fallback)
  return Model.AURA_TEXT_POINT[spot] or Model.AURA_TEXT_POINT[fallback]
end

-- Which way a row's icons go: up (new rows above the first) and fromLeft (icons added left to right). A row above
-- the frame always grows up and one below it down, so it never runs into the frame; beside the frame and in its own
-- panel grow ("auto", "up", "down") decides, automatic being down beside the frame and up in a panel (as rows
-- always grew there). fill ("auto", "left", "right"): automatic fills a row left of the frame from the right, away
-- from it, and every other row from the left. place: the row's side (Model.AuraSpot); from: a corner's own start
-- (true: from the left), which then decides instead of fill.
function Model.AuraGrowth(place, grow, fill, from)
  local up
  if place == "above" then up = true
  elseif place == "below" then up = false
  elseif grow == "up" then up = true
  elseif grow == "down" then up = false
  else up = place ~= "left" and place ~= "right" end
  local fromLeft
  if from ~= nil then fromLeft = from
  elseif fill == "left" then fromLeft = true
  elseif fill == "right" then fromLeft = false
  else fromLeft = place ~= "left" end
  return up, fromLeft
end

-- The corner a row starts in: the flow layout's anchor point, and the point the row is placed by.
function Model.AuraCorner(up, fromLeft)
  return (up and "BOTTOM" or "TOP") .. (fromLeft and "LEFT" or "RIGHT")
end

-- A second row on the same side follows the first: its corner on the first's far edge (gap away, y up).
function Model.AuraStack(up, fromLeft)
  return Model.AuraCorner(up, fromLeft), Model.AuraCorner(not up, fromLeft)
end

-- Icons per row: the setting, or with 0 as many as fit the frame's width; half as many beside the frame, and
-- when the row shares its line with the other kind's (shared: one at each corner of the same edge). place: the
-- row's side; size and gap in the same units as frameW.
function Model.AuraPerRow(n, place, frameW, size, gap, shared)
  if n and n > 0 then return n end
  local fit = max(1, floor((frameW + gap) / (size + gap)))
  if place == "left" or place == "right" or shared then return max(1, floor(fit / 2)) end
  return fit
end

-- The length of a row of n icons with gaps: the container's maximum line size, in its own units.
function Model.AuraLineSize(n, icon, gap)
  return n * icon + max(0, n - 1) * gap
end

-- Where an attached row's corner (Model.AuraCorner) sits, as an offset from the frame's top left (y up). w, h:
-- the frame's size; o: up, fromLeft, width (the row's full length), top (space between the frame's top and a row
-- above it: the combo pips, a cast bar above), bottom (likewise below), side (beside it). Above or below, a row
-- filled from the right starts at the frame's right edge; beside the frame it starts level with its top, or its
-- bottom when it grows up.
function Model.AuraAttach(place, w, h, o)
  local corner = Model.AuraCorner(o.up, o.fromLeft)
  local x, y
  if place == "above" or place == "below" then
    x = o.fromLeft and 0 or w
    y = place == "above" and o.top or -(h + o.bottom)
  else
    if place == "left" then x = o.fromLeft and -(o.side + o.width) or -o.side
    else x = o.fromLeft and (w + o.side) or (w + o.side + o.width) end
    y = o.up and -h or 0
  end
  return corner, x, y
end

-- The opacity of a row attached to a frame, from the opacity of the frame's panel (alpha) and the unit frames' idle
-- opacity (idle). The row stays opaque through the idle fade: at full opacity down to the idle opacity, then down to
-- 0 with the panel, which goes below it only while its visibility rules make it invisible (in combat, where it
-- can't be hidden). An idle opacity of 0 can't be told from that: the row then shows while the panel shows at all.
function Model.AuraRowAlpha(alpha, idle)
  alpha = alpha or 1
  if alpha >= 1 then return 1 end
  if not idle or idle <= 0 then return alpha > 0 and 1 or 0 end
  if alpha >= idle then return 1 end
  return alpha / idle
end

-- A frame's own aura panel. buffs, debuffs: { perRow, rows, size, gap } for each kind in the panel, nil for one
-- that isn't.
--
-- Its size, from the rows: as wide as the longer row, as high as both (a gap between the two kinds).
function Model.AuraPanelSize(buffs, debuffs)
  local w, h, between = 0, 0, 0
  for _, k in ipairs({ buffs or false, debuffs or false }) do
    if k then
      w = max(w, Model.AuraLineSize(k.perRow, k.size, k.gap))
      h = h + Model.AuraLineSize(k.rows, k.size, k.gap)
      between = max(between, k.gap)
    end
  end
  if buffs and debuffs then h = h + between end
  return w, h
end

-- The panel's corner dragged to w x h in the mover: the icons per row and rows that fit it, as { buffs = { perRow,
-- rows }, debuffs = ... }. A side that didn't change keeps its numbers (a taller panel doesn't change the icons
-- per row). A new height gives or takes whole rows, to the kind with fewer rows first (buffs when even) and from
-- the kind with more (debuffs when even), at least one each.
local function fitIn(len, size, gap) return max(1, floor((len + gap) / (size + gap))) end
function Model.AuraPanelFit(w, h, buffs, debuffs)
  local kinds = { buffs = buffs, debuffs = debuffs }
  local out = {}
  for kind, k in pairs(kinds) do out[kind] = { perRow = k.perRow, rows = k.rows, size = k.size, gap = k.gap } end
  if not next(out) then return out end
  local nowW, nowH = Model.AuraPanelSize(buffs, debuffs)
  if math.abs(w - nowW) >= 1 then
    for _, k in pairs(out) do k.perRow = min(Model.AURA_PER_ROW_MAX, fitIn(w, k.size, k.gap)) end
  end
  if math.abs(h - nowH) >= 1 then
    local function height() return select(2, Model.AuraPanelSize(out.buffs, out.debuffs)) end
    local function pick(order, better)
      local best
      for _, kind in ipairs(order) do
        local k = out[kind]
        if k and (not best or better(k.rows, best.rows)) then best = k end
      end
      return best
    end
    while height() > h + 0.5 do
      local k = pick({ "debuffs", "buffs" }, function(a, b) return a > b end)
      if k.rows <= 1 then break end
      k.rows = k.rows - 1
    end
    while true do
      local k = pick({ "buffs", "debuffs" }, function(a, b) return a < b end)
      if k.rows >= Model.AURA_ROWS_MAX then break end
      k.rows = k.rows + 1
      if height() > h + 0.5 then
        k.rows = k.rows - 1
        break
      end
    end
  end
  for _, k in pairs(out) do k.size, k.gap = nil, nil end
  return out
end

-- Icons laid out the way the game's flow layout does it, for the mover's samples: sizes in order, wrapped before an
-- icon that would run past lineSize, at most maxLines lines (the icons after them are left out). Returns each
-- icon's offset from the row's corner (x along the row, y across it, both away from the corner) and the extent.
function Model.AuraFlow(sizes, lineSize, gap, maxLines)
  local out, x, y, lineH, lines, w = {}, 0, 0, 0, 1, 0
  for i, s in ipairs(sizes) do
    if x > 0 and x + s > lineSize + 0.01 then
      if maxLines and lines >= maxLines then break end
      lines = lines + 1
      y, x, lineH = y + lineH + gap, 0, 0
    end
    out[i] = { x = x, y = y, size = s }
    x = x + s + gap
    lineH = max(lineH, s)
    w = max(w, x - gap)
  end
  return out, w, y + lineH
end

-- Time left on an icon. The game writes it, with a number format Keystone gives it (Model.AuraTimeRules): always,
-- or from a number of seconds before the aura ends.
Model.AURA_TIME_SHOWN = {
  { value = "always", text = "Always" },
  { value = "300", text = "In the last 5 minutes" },
  { value = "60", text = "In the last minute" },
  { value = "30", text = "In the last 30 seconds" },
  { value = "10", text = "In the last 10 seconds" },
  { value = "off", text = "Off" },
}
Model.AURA_TIME_WARN = 5 -- "Time left turns red": in the last seconds
Model.AURA_TIME_TEXT = 14 -- the texts' sizes on an icon of the built size (Model.AURA_ICON), before the settings
Model.AURA_STACK_TEXT = 13

-- From how many seconds before the end the time shows (an AURA_TIME_SHOWN value): math.huge for Always, nil for
-- Off.
function Model.AuraTimeFrom(shown)
  if shown == "off" or shown == false then return nil end
  if shown == "always" or shown == nil then return math.huge end
  return tonumber(shown) or math.huge
end

-- The number format's rules, as the client's rule formatter takes them (each from its threshold in seconds up):
-- tenths in the last second, whole seconds in the last minute, and with long, whole minutes and whole hours
-- above that (a rule's component divides the seconds first). down: the rounding to give every step (the
-- client's Enum.NumericRuleFormatRounding.Down). Without long, seconds all the way.
function Model.AuraTimeRules(long, down)
  local rules = {
    { threshold = 0, format = "%.1f", step = 0.1, rounding = down },
    { threshold = 1, format = "%d", step = 1, rounding = down },
  }
  if long then
    rules[3] = { threshold = 60, format = "%dm", components = { { div = 60, step = 1, rounding = down } } }
    rules[4] = { threshold = 3600, format = "%dh", components = { { div = 3600, step = 1, rounding = down } } }
  end
  return rules
end

-- The text those rules give for a number of seconds: what the mover's samples show.
function Model.AuraTimeText(seconds, long)
  if long and seconds >= 3600 then return ("%dh"):format(floor(seconds / 3600)) end
  if long and seconds >= 60 then return ("%dm"):format(floor(seconds / 60)) end
  if seconds >= 1 then return ("%d"):format(floor(seconds)) end
  return ("%.1f"):format(floor(seconds * 10) / 10)
end

-- The steps of the time's color by the seconds left, for a step curve (each color holds until the next point):
-- { at, color } with color "warn" (the last seconds, when warn is on), "normal", or "hidden" (from `from` up;
-- none when the time always shows).
function Model.AuraTimeSteps(from, warn)
  local steps = {}
  if warn and from > Model.AURA_TIME_WARN then
    steps[1] = { at = 0, color = "warn" }
    steps[2] = { at = Model.AURA_TIME_WARN, color = "normal" }
  else
    steps[1] = { at = 0, color = warn and "warn" or "normal" }
  end
  if from < math.huge then steps[#steps + 1] = { at = from, color = "hidden" } end
  return steps
end

-- The mover's sample icon i: the seconds it shows, nil for an icon without a time. Every other icon has one, the
-- first of them inside the last seconds (red when that is on), then longer ones, none past `from`.
local TIME_SAMPLES = { 3, 16, 45, 120, 600, 3600 }
function Model.AuraTimeSample(i, from)
  if not from or i % 2 ~= 0 then return nil end
  return min(from, TIME_SAMPLES[(i / 2 - 1) % #TIME_SAMPLES + 1])
end

-- The two groups of a row: your own auras first, then everybody else's. kind: "buffs" or "debuffs";
-- mode: an AURA_SHOWN value; count: the row's icon budget (each group's: the game counts them apart, and how
-- many each holds is hidden). "Only yours" keeps your buffs on friends and your debuffs on enemies, and the other
-- kind in full. "dispel" keeps the debuffs you can remove on friends (the game's RAID filter); enemies' debuffs
-- stay in full. A unit out of sight can't tell whose an aura is or whether you can remove it (the game then matches
-- every aura as yours), so it gets one group of everything, or nothing with "dispel".
function Model.AuraFilters(kind, mode, hostile, outOfSight, count)
  local base = kind == "buffs" and "HELPFUL" or "HARMFUL"
  if mode == "off" then
    return { mine = { filter = base .. "|PLAYER", count = 0 }, other = { filter = base, count = 0 } }
  end
  local dispel = mode == "dispel" and kind == "debuffs" and not hostile
  local ownOnly = mode == "mine" and ((kind == "buffs") ~= (hostile and true or false))
  if outOfSight then
    return { mine = { filter = base .. "|PLAYER", count = 0 },
             other = { filter = base, count = (ownOnly or dispel) and 0 or count } }
  end
  local suffix = dispel and "|RAID" or ""
  return { mine = { filter = base .. "|PLAYER" .. suffix, count = count },
           other = { filter = base .. "|!PLAYER" .. suffix, count = ownOnly and 0 or count } }
end
