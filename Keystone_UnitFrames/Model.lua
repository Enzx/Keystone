-- Keystone unit frames: the pure parts (which frames exist and where they start, text presets, level text,
-- the inside layout of a frame, combo pips), so the offline specs can cover them
-- (Keystone/tests/specs/UnitFrames.lua). Model.F is the shared format module (K.Format), set by the plugin.
local _, U = ...
local Model = {}
U.Model = Model

local floor, max, min = math.floor, math.max, math.min

-- The single-unit frames, in settings order. big: portrait, level, cast bar and the full text presets.
-- portrait: which side it sits on. default: where the frame starts (rel: another frame's panel id).
Model.FRAMES = {
  { id = "player", unit = "player", title = "Player", big = true, portrait = "LEFT", cast = true,
    default = { point = "CENTER", x = -290, y = -170, w = 236, h = 52 } },
  { id = "target", unit = "target", title = "Target", big = true, portrait = "RIGHT", cast = true, combo = true,
    default = { point = "CENTER", x = 290, y = -170, w = 236, h = 52 } },
  { id = "targettarget", unit = "targettarget", title = "Target of target", polled = true,
    default = { point = "TOPLEFT", rel = "unit.target", relPoint = "BOTTOMRIGHT", x = -120, y = -26, w = 120, h = 24 } },
  { id = "focus", unit = "focus", title = "Focus", big = true, portrait = "LEFT", cast = true,
    default = { point = "CENTER", x = -470, y = 40, w = 190, h = 44 } },
  { id = "focustarget", unit = "focustarget", title = "Focus target", polled = true,
    default = { point = "TOPLEFT", rel = "unit.focus", relPoint = "BOTTOMRIGHT", x = -110, y = -26, w = 110, h = 22 } },
  { id = "pet", unit = "pet", title = "Pet", happiness = true,
    default = { point = "TOPLEFT", rel = "unit.player", relPoint = "BOTTOMLEFT", x = 0, y = -6, w = 120, h = 24 } },
}

Model.BY_ID = {}
for _, f in ipairs(Model.FRAMES) do Model.BY_ID[f.id] = f end

function Model.PanelId(id) return "unit." .. id end
function Model.CastPanelId(id) return "unit." .. id .. ".cast" end

-- The panel a frame sits in (party members share one).
function Model.FramePanelId(def)
  if def.party then return Model.PARTY_PANEL end
  return Model.PanelId(def.id)
end

-- Cast bars: the player's sits above the action bars; the others hang under their frame.
function Model.CastDefault(id)
  if id == "player" then return { point = "BOTTOM", x = 0, y = 190, w = 220, h = 18 } end
  local f = Model.BY_ID[id]
  return { point = "TOP", rel = Model.PanelId(id), relPoint = "BOTTOM", x = 0, y = -6, w = f.default.w, h = 16 }
end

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
-- Where a text sits on an icon (the time left, the stack count), picked on the same 3x3 grid: the font string's
-- point and offset (inside the icon's edge), and its justification.
Model.AURA_TEXT_SPOTS = {
  { value = "middle", text = "Middle" },
  { value = "tl", text = "Top left" }, { value = "t", text = "Top" }, { value = "tr", text = "Top right" },
  { value = "l", text = "Left" }, { value = "r", text = "Right" },
  { value = "bl", text = "Bottom left" }, { value = "b", text = "Bottom" }, { value = "br", text = "Bottom right" },
}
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

-- A text size on an icon: the base size at the icon's scale, times the setting's percent; never below 4.
function Model.AuraTextSize(base, percent, scale)
  return max(4, floor(base * scale * (percent or 100) / 100 + 0.5))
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

-- Range. c: { self (the unit is you), group (in your group, or your pet), range (the group answer, UnitInRange),
-- spells (your spells in range of the unit, in order: true/false, 1/0, nil when it can't tell; any yes is in
-- range), near (the 28 yard check, out of combat only) }. The group answer is only for group members: for anyone else the game says
-- "out of range" without having checked. Hidden answers pass through as they are (isSecret tells them apart);
-- with nothing to go by the frame counts as in range.
local function answer(v, isSecret)
  if isSecret(v) then return v end
  return (v == true or v == 1) and true or false
end

function Model.InRange(c, isSecret)
  isSecret = isSecret or function() return false end
  if c.self then return true end
  if c.group then return answer(c.range, isSecret) end
  local hidden, told = nil, false
  for i = 1, c.count or 0 do
    local v = c.spells[i]
    if isSecret(v) then
      hidden = hidden or v
    elseif v ~= nil then
      told = true
      if answer(v, isSecret) then return true end
    end
  end
  if hidden ~= nil then return hidden end -- the first hidden answer, when no readable one said yes
  if told then return false end
  if isSecret(c.near) or c.near ~= nil then return answer(c.near, isSecret) end
  return true
end

-- Spells of each class to measure range with: { enemy = {...}, friend = {...} } (first ranks; the game checks
-- the rank you know by name). Melee classes add a melee attack, since their long-range spells have a minimum
-- range. Classes without a friendly spell use the 28 yard check on friends out of combat.
Model.RANGE_SPELLS = {
  MAGE = { enemy = { 133 }, friend = { 1459 } },       -- Fireball; Arcane Intellect
  WARLOCK = { enemy = { 686 }, friend = { 5697 } },    -- Shadow Bolt; Unending Breath
  PRIEST = { enemy = { 585 }, friend = { 2050 } },     -- Smite; Lesser Heal
  DRUID = { enemy = { 5176 }, friend = { 5185 } },     -- Wrath; Healing Touch
  SHAMAN = { enemy = { 403 }, friend = { 331 } },      -- Lightning Bolt; Healing Wave
  PALADIN = { enemy = { 20271 }, friend = { 635 } },   -- Judgement; Holy Light
  HUNTER = { enemy = { 75, 2973 }, friend = {} },      -- Auto Shot, Raptor Strike
  ROGUE = { enemy = { 2764, 1752 }, friend = {} },     -- Throw, Sinister Strike
  WARRIOR = { enemy = { 100, 78 }, friend = {} },      -- Charge, Heroic Strike
}

-- Text presets -------------------------------------------------------------------------------------------------
Model.HEALTH_PRESETS = {
  { value = "curpct", text = "Current and percent" },
  { value = "percent", text = "Percent" },
  { value = "current", text = "Current" },
  { value = "both", text = "Current / max" },
  { value = "deficit", text = "Missing (healer)" },
  { value = "custom", text = "Custom (Advanced)" },
  { value = "none", text = "Off" },
}
Model.POWER_PRESETS = {
  { value = "current", text = "Current" },
  { value = "percent", text = "Percent" },
  { value = "both", text = "Current / max" },
  { value = "none", text = "Off" },
}

-- What the column beside the bars shows (Tiles, "Percent: Own column"), for the health and the power row alike.
Model.COLUMN_TEXTS = {
  { value = "percent", text = "Percent" },
  { value = "current", text = "Current" },
  { value = "max", text = "Maximum" },
  { value = "deficit", text = "Missing" },
}
-- The column's width in value text sizes: the percent's four characters, or a number's five.
Model.COLUMN_WIDTH = { percent = 3.3, wide = 4.2 }

-- The light under the mouse: its alpha at the frame's top for a "Light strength (%)" (it is added to what is
-- under it, so a full 100 is white).
Model.HOVER_STRENGTH = 25
function Model.HoverAlpha(percent)
  return max(0, min(1, (percent or Model.HOVER_STRENGTH) / 100))
end

-- The combat glow's shape around the frame.
Model.GLOW_SHAPES = {
  { value = "rounded", text = "Rounded" },
  { value = "square", text = "Square" },
}

-- Health color choices. class: players in their class color, everything else by reaction.
Model.HEALTH_COLORS = {
  { value = "class", text = "Class and reaction" },
  { value = "reaction", text = "Reaction" },
  { value = "gradient", text = "Health left (green to red)" },
  { value = "theme", text = "Theme color" },
  { value = "custom", text = "Custom" },
}

-- Power color choices. type: mana blue, rage red, energy yellow.
Model.POWER_COLOR_MODES = {
  { value = "type", text = "Power type" },
  { value = "class", text = "Class" },
  { value = "theme", text = "Theme color" },
  { value = "custom", text = "Custom" },
}

-- Color rules -----------------------------------------------------------------------------------------------------
-- A bar's color as points along its fill (0 empty, 1 full): { x, r, g, b }, colors linear between them. Readable
-- values are worked out with EvalPoints; hidden ones go through a color curve made from the same points.
Model.GRADIENT = { { 0, 0.85, 0.15, 0.15 }, { 0.5, 0.95, 0.8, 0.1 }, { 1, 0.2, 0.75, 0.3 } }
local STEP = 0.0005 -- a "below" threshold as a steep slope (curves are linear)

function Model.EvalPoints(points, x)
  if x ~= x then x = 0 end
  x = math.max(0, math.min(1, x))
  local prev = points[1]
  if x <= prev[1] then return prev[2], prev[3], prev[4] end
  for i = 2, #points do
    local p = points[i]
    if x <= p[1] then
      local span = p[1] - prev[1]
      local t = span > 0 and (x - prev[1]) / span or 1
      return prev[2] + (p[2] - prev[2]) * t, prev[3] + (p[3] - prev[3]) * t, prev[4] + (p[4] - prev[4]) * t
    end
    prev = p
  end
  return prev[2], prev[3], prev[4]
end

-- The points for a bar: base { r, g, b } (nil: the health-left gradient), and below lowAt (0..1; nil: no
-- threshold) the low color. nil when the color never changes (a plain color).
function Model.ColorPoints(base, lowAt, low)
  local points
  if base then
    points = { { 0, base[1], base[2], base[3] }, { 1, base[1], base[2], base[3] } }
  else
    points = {}
    for i, p in ipairs(Model.GRADIENT) do points[i] = { p[1], p[2], p[3], p[4] } end
  end
  if lowAt and low and lowAt > 0 and lowAt < 1 then
    local r, g, b = Model.EvalPoints(points, lowAt)
    local out = { { 0, low[1], low[2], low[3] }, { lowAt - STEP, low[1], low[2], low[3] }, { lowAt, r, g, b } }
    for _, p in ipairs(points) do
      if p[1] > lowAt then out[#out + 1] = p end
    end
    return out
  end
  if base then return nil end
  return points
end

-- A key for the points (one curve per distinct rule).
function Model.PointsKey(points)
  local parts = {}
  for i, p in ipairs(points) do parts[i] = string.format("%.4f:%.3f,%.3f,%.3f", p[1], p[2], p[3], p[4]) end
  return table.concat(parts, ";")
end

-- Faction icon: the game's PvP badges (the badge fills the top left of the texture).
Model.FACTION_MODES = {
  { value = "always", text = "Always" },
  { value = "pvp", text = "When flagged for PvP" },
  { value = "off", text = "Off" },
}
Model.FACTION_TEXTURE = "Interface\\TargetingFrame\\UI-PVP-"
Model.FACTION_COORDS = { 0, 0.625, 0, 0.625 }

-- Text for readable values (the frame hands hidden ones straight to the font string instead).
-- deficit: empty while full.
function Model.ValueText(preset, cur, maxV)
  local F = Model.F
  if preset == "none" then return "" end
  if not maxV or maxV <= 0 then
    if preset == "current" then return F.Short(cur or 0) end
    return F.MISSING
  end
  local pct = F.Percent(cur / maxV * 100)
  if preset == "percent" then return pct
  elseif preset == "current" then return F.Short(cur)
  elseif preset == "max" then return F.Short(maxV)
  elseif preset == "both" then return F.Short(cur) .. " / " .. F.Short(maxV)
  elseif preset == "deficit" then
    if cur >= maxV then return "" end
    return F.MINUS .. F.Short(maxV - cur)
  end
  return F.Short(cur) .. "  " .. pct -- curpct
end

-- The short text template (Advanced): a few tokens in any text, e.g. "{cur} / {max}  {percent}".
Model.TEMPLATE_TOKENS = { cur = true, max = true, percent = true, missing = true }
Model.TEMPLATE_DEFAULT = "{cur}  {percent}"
Model.TEMPLATE_MAX = 40

-- The template as a list of parts: plain text and tokens. nil and a message when it isn't valid.
function Model.ParseTemplate(text)
  if type(text) ~= "string" then return nil, "expected text" end
  if #text > Model.TEMPLATE_MAX then return nil, ("at most %d characters"):format(Model.TEMPLATE_MAX) end
  local parts, pos = {}, 1
  while pos <= #text do
    local a, b, name = text:find("{(%w*)}", pos)
    local lit = text:sub(pos, (a or #text + 1) - 1)
    if lit:find("[{}]") then return nil, "a { without its }" end
    if lit ~= "" then parts[#parts + 1] = { text = lit } end
    if not a then break end
    if not Model.TEMPLATE_TOKENS[name] then
      return nil, ("unknown {%s}: use {cur}, {max}, {percent} or {missing}"):format(name)
    end
    parts[#parts + 1] = { token = name }
    pos = b + 1
  end
  return parts
end

-- The template with readable numbers. missing: empty while full, like the healer preset.
function Model.TemplateText(parts, cur, maxV)
  local F = Model.F
  local out = {}
  for _, part in ipairs(parts) do
    local t = part.text
    if part.token == "cur" then t = F.Short(cur or 0)
    elseif part.token == "max" then t = maxV and F.Short(maxV) or F.MISSING
    elseif part.token == "percent" then t = (maxV and maxV > 0) and F.Percent(cur / maxV * 100) or F.MISSING
    elseif part.token == "missing" then
      t = (maxV and cur and cur < maxV) and (F.MINUS .. F.Short(maxV - cur)) or ""
    end
    out[#out + 1] = t
  end
  return table.concat(out)
end

-- The template for hidden numbers: a format string and which value each placeholder takes ("cur", "max",
-- "percent"). {missing} needs arithmetic, so it becomes a dash.
function Model.TemplateFormat(parts)
  local F = Model.F
  local fmt, args = {}, {}
  for _, part in ipairs(parts) do
    if part.text then fmt[#fmt + 1] = part.text:gsub("%%", "%%%%")
    elseif part.token == "percent" then fmt[#fmt + 1] = "%.0f%%" args[#args + 1] = "percent"
    elseif part.token == "missing" then fmt[#fmt + 1] = F.MISSING
    else fmt[#fmt + 1] = "%s" args[#args + 1] = part.token end
  end
  return table.concat(fmt), args
end

-- What a preset needs when the game hides the numbers: "raw" (hand the numbers over as they are),
-- "percent" (the game's own percent), "missing" (the game's own missing amount, which it has for health only), or
-- nil (can't be shown).
function Model.HiddenPath(preset)
  if preset == "current" or preset == "both" or preset == "max" then return "raw" end
  if preset == "percent" or preset == "curpct" then return "percent" end
  if preset == "deficit" then return "missing" end
  return nil
end

-- The health text in the bar, given where the percent goes. percent: the frame's Percent ("column", "inbar",
-- "off"); column: what its column shows when it has one (a COLUMN_TEXTS value), nil without a column. With the
-- percent in the column or off, the bar leaves it out of its own text.
function Model.BarPreset(preset, percent, column)
  if percent == "off" or column == "percent" then
    if preset == "curpct" then return column and "both" or "current" end
    if preset == "percent" then return "none" end
  end
  return preset
end

-- Whether a unit has no power to show (many creatures): its maximum is zero. maxV: readable.
function Model.NoPower(maxV)
  return not maxV or maxV <= 0
end

-- "60", "60+" elite, "60R" rare, "60R+" rare elite, "??" for skull levels, "B" for bosses.
local CLASS_MARK = { elite = "+", rare = "R", rareelite = "R+" }
function Model.LevelText(level, classification)
  if classification == "worldboss" then return "B" end
  if not level or level <= 0 then return "??" end
  return tostring(level) .. (CLASS_MARK[classification] or "")
end

-- Reaction colors when the game's table is missing: hostile red, neutral yellow, friendly green.
Model.REACTION = {
  [1] = { 0.87, 0.23, 0.2 }, [2] = { 0.87, 0.23, 0.2 }, [3] = { 0.9, 0.45, 0.2 }, [4] = { 0.95, 0.82, 0.25 },
  [5] = { 0.3, 0.8, 0.35 }, [6] = { 0.3, 0.8, 0.35 }, [7] = { 0.3, 0.8, 0.35 }, [8] = { 0.3, 0.8, 0.35 },
}

-- Layout -----------------------------------------------------------------------------------------------------
-- The inside of a w x h frame. opts.portrait: "LEFT", "RIGHT" or nil; opts.power: draw a power bar;
-- opts.pad: inset from the frame edge; opts.gap: between portrait and bars (2); opts.powerH: a fixed power bar
-- height instead of a share. Returns offsets and sizes from the frame's top left (y counts down).
function Model.Geometry(w, h, opts)
  opts = opts or {}
  local pad = opts.pad or 2
  local gap = opts.gap or 2
  local inner = max(2, h - pad * 2)
  local g = { pad = pad }
  local x0, x1 = pad, w - pad
  if opts.portrait then
    local size = inner
    if opts.portrait == "LEFT" then
      g.portrait = { x = pad, y = pad, size = size }
      x0 = pad + size + gap
    else
      g.portrait = { x = w - pad - size, y = pad, size = size }
      x1 = w - pad - size - gap
    end
  end
  g.barX, g.barW = x0, max(4, x1 - x0)
  if opts.power then
    local share = h >= 32 and 0.3 or 0.22
    g.powerH = opts.powerH or max(3, floor(inner * share + 0.5))
    g.healthH = max(4, inner - g.powerH - 1)
  else
    g.powerH = 0
    g.healthH = inner
  end
  g.healthY = pad
  g.powerY = pad + g.healthH + 1
  return g
end

-- Looks ------------------------------------------------------------------------------------------------------
-- The same named looks as every Keystone element (DESIGN-LANGUAGE §8, UNITFRAMES §3.5), each one entry of
-- Model.LOOK (below, after the data its entries use).

-- An unknown or missing look is Tiles, the default.
function Model.LookKey(look) return Model.LOOK[look] and look or "tiles" end

-- Bronze: the WoW: Forever action-bar style, drawn from color textures (no art to go missing). Edge rings from the
-- outside in: a black line, two pixels of bronze, a one pixel bevel (light top and left, dark bottom and right),
-- then the dark track. pad: how far the contents sit inside the frame.
Model.BRONZE = {
  outer = { 0, 0, 0 }, edge = { 0.66, 0.49, 0.28 }, light = { 0.93, 0.78, 0.5 }, dark = { 0.24, 0.16, 0.08 },
  track = { 0.06, 0.05, 0.04 }, pad = 4,
}

-- Minimal: the power bar as a thin line under the health.
function Model.MinimalPowerH(h) return h >= 32 and 3 or 2 end

-- Blizzard: the game's bar texture, and its unit frame art for the big frames. The art is cut in three: the cap with
-- the portrait ring keeps its shape (scaled with the frame's height), the middle with the bar slots stretches to
-- the frame's width, the far cap keeps its shape. Without a portrait the far cap, mirrored, closes the near end.
-- Numbers are in the art's pixels (w x h); side: where its portrait ring is; bars: the bar slots' x range;
-- capPortrait / capFar: the two caps' widths; boss: where the elite dragon's outer top corner sits, outward and up
-- from the portrait's outer top corner. Each atlas is checked on the client before it is used.
Model.BLIZZARD_BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
Model.ART = {
  player = { atlas = "UI-HUD-UnitFrame-Player-PortraitOn", side = "LEFT", w = 198, h = 71,
    portrait = { x = 4, y = 4, size = 60 }, bars = { 65, 189 }, health = { y = 25, h = 20 }, power = { y = 46, h = 10 },
    name = { y = 8, h = 16 }, capPortrait = 64, capFar = 9 },
  target = { atlas = "UI-HUD-UnitFrame-Target-PortraitOn", side = "RIGHT", w = 192, h = 67,
    portrait = { x = 129, y = 4, size = 58 }, bars = { 4, 128 }, health = { y = 25, h = 20 }, power = { y = 46, h = 10 },
    name = { y = 7, h = 18 }, capPortrait = 64, capFar = 4,
    plate = "UI-HUD-UnitFrame-Target-PortraitOn-Type", boss = { dx = 15, dy = 11 } },
}
-- Which art each big frame wears (focus: the target's, mirrored to put its portrait on the left).
Model.ART_FOR = { player = "player", target = "target", focus = "target" }
-- The elite dragon and rare marks, first one the client has.
Model.BOSS_ART = {
  elite = { "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged", "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold" },
  worldboss = { "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged", "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold" },
  rareelite = { "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Silver", "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged" },
  rare = { "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Star", "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare" },
}
-- Small frames in the Blizzard look wear the game's status bar frame (the XP bar's): bars between its rails
-- (a fifth of the height each) and 3 px in from its pointed ends.
Model.BAR_ART = { ends = 3, rail = 0.2 }
local ART_MIN_MIDDLE = 8

-- The game's gold for unit names (the Blizzard look's names and combo pips).
Model.BLIZZARD_GOLD = { 1, 0.82, 0 }

-- Every look is one entry of Model.LOOK, and nothing outside these entries asks for a look by its name: the code
-- reads the frame's entry (Model.Look) for a value, or calls its step. A look leaves out what it does as most
-- looks do (LOOK_BASE). Data, here:
--   value, text         the setting's value and the gallery's name
--   pieces              what it draws on a frame (Model.LookPieces): a table of pieces, or function(p, o) when they
--                       depend on the frame and the client's art
--   geometry(w, h, side, o)  the inside of a frame without the game's art (Model.LookGeometry)
--   gameFont            names and the level in the game's font, not the theme's overlay face
--   nameColor           { r, g, b } for names (nil: the theme's value color)
--   levelAtNameSize     the level as big as the name (else one size smaller)
--   pipsOverFrame       combo pips centered over the frame (else over the bars, clear of a portrait ring)
--   pips                { empty = rgb, full = rgb } for combo pips (nil: the theme's surface and warning)
--   castWithoutArt      the cast bar wears the status bar art; without it on the client, this look's cast bar
--   castBarArt          the bar kit draws the game's bar art: true, false or "theme" (as the theme says)
--   castFrame           { background, border, alpha } of the cast bar's frame (W.Backdrop)
--   castInset           how far the fill and the icon sit inside the cast bar's frame (nil: the fill where the bar
--                       kit puts it, the icon at 0)
--   castOnName          the cast bar may take the name's place (else "on the name" puts it below the frame)
--   castPad             extra cast bar height for the look's border around it
--   auraEdge            { r, g, b, a }: the edge around aura icons
-- Steps, added by the drawing files (UnitFrames.lua, Tiles.lua); self is the plugin:
--   layout(self, b, p)                   places the frame's bars, texts and icons
--   drawCast(self, cb, h, showIcon, inset)  the look's own cast bar pieces (every look's come off first)
--   frameSize(self, b) -> w, h           the panel's size when the look sizes the frame (else the panel's own)
--   frameSized(self, b, w)               the mover's grip was let go
--   partyLayout(self, ids), partySize(self) -> w, h, partySized(self, w)   the same for the party panel
Model.LOOK_BASE = {
  pieces = {},
  geometry = function(w, h, side, o)
    return Model.Geometry(w, h, { portrait = side, power = true, pad = o.themePad or 2 })
  end,
  gameFont = false, levelAtNameSize = false, pipsOverFrame = false,
  castBarArt = false, castFrame = { "surface0", "borderSubtle" }, castOnName = false, castPad = 0,
  auraEdge = { 0, 0, 0, 0.9 },
}
local BRONZE = Model.BRONZE
local LOOK_LIST = {
  -- Tiles: separate bordered boxes for name, bars, portrait and level (Tiles.lua).
  { value = "tiles", text = "Tiles", pieces = { tiles = true, track = "tiles" },
    gameFont = true, levelAtNameSize = true,
    castFrame = { "transparent" }, castInset = 0, castOnName = true, castPad = 8 },
  -- Match theme: the theme's bar frame around the whole frame.
  { value = "theme", text = "Match theme", pieces = { backdrop = true }, pipsOverFrame = true, castBarArt = "theme" },
  -- Blizzard: the game's bars, and its unit frame art where the client has it (else the theme's frame).
  { value = "blizzard", text = "Blizzard",
    pieces = function(p, o)
      p.blizzardBars, p.track = true, "dark"
      if o.big and o.unitArt then
        p.art, p.nameAbove, p.ring = "unit", true, p.portrait
      elseif not o.big and o.barArt then
        p.art = "bar"
      else
        p.backdrop = true
      end
    end,
    gameFont = true, nameColor = Model.BLIZZARD_GOLD, pips = { empty = { 0, 0, 0 }, full = Model.BLIZZARD_GOLD },
    castWithoutArt = "theme", castBarArt = true },
  -- Bronze: its own edges and bevels (Model.BRONZE).
  { value = "bronze", text = "Bronze", pieces = { bevel = true, track = "bronze" },
    geometry = function(w, h, side)
      -- One pixel of track between the portrait's bronze edge and the bars.
      return Model.Geometry(w, h, { portrait = side, power = true, pad = BRONZE.pad, gap = BRONZE.pad + 1 })
    end,
    pips = { empty = BRONZE.track, full = BRONZE.light },
    castFrame = { "transparent" }, castInset = BRONZE.pad,
    auraEdge = { BRONZE.edge[1], BRONZE.edge[2], BRONZE.edge[3], 1 } },
  -- Minimal: bars only, a thin power line.
  { value = "minimal", text = "Minimal", pieces = { portrait = false, track = "faint" },
    geometry = function(w, h)
      return Model.Geometry(w, h, { power = true, pad = 0, powerH = Model.MinimalPowerH(h) })
    end,
    castFrame = { "surface0", nil, 0.5 }, castInset = 0, auraEdge = { 0, 0, 0, 0.6 } },
}
Model.LOOK = {}
Model.LOOKS = {}
for _, look in ipairs(LOOK_LIST) do
  Model.LOOK[look.value] = setmetatable(look, { __index = Model.LOOK_BASE })
  Model.LOOKS[#Model.LOOKS + 1] = { value = look.value, text = look.text } -- the Look setting's choices, in order
end

-- A look's entry (an unknown or missing look: the default's).
function Model.Look(look) return Model.LOOK[Model.LookKey(look)] end

-- The track behind the bars, by the pieces' track: r, g, b, a, or a theme color (role) at an alpha.
Model.TRACKS = {
  bronze = { BRONZE.track[1], BRONZE.track[2], BRONZE.track[3], 0.95 },
  dark = { 0, 0, 0, 0.55 },
  tiles = { 0.08, 0.08, 0.09, 0.9 },
  faint = { role = "surface0", alpha = 0.5 },
  theme = { role = "surface0", alpha = 0.75 },
}

-- What a look draws on one frame. o: big (a frame with a portrait slot), portrait (the Portrait setting allows
-- one), unitArt (the client has this frame's Blizzard art), barArt (it has the status bar art). A missing piece of
-- art falls back to the Match theme frame.
function Model.LookPieces(look, o)
  o = o or {}
  look = Model.LookKey(look)
  local p = { look = look, backdrop = false, bevel = false, art = nil, portrait = (o.big and o.portrait) and true or false,
              blizzardBars = false, nameAbove = false, ring = false, track = "theme" }
  local pieces = Model.LOOK[look].pieces
  if type(pieces) == "function" then
    pieces(p, o)
  else
    for k, v in pairs(pieces) do p[k] = v end
  end
  return p
end

-- The art cut to a w x h frame (see Model.ART). side: where the frame wants its portrait; portrait: draw the ring.
-- Returns Geometry's fields plus scale, name (the band above the health bar), slices ({ x, w, u0, u1 }: u is the
-- share of the art's width, u0 > u1 draws it mirrored) and mirrored (the art is drawn flipped).
function Model.ArtGeometry(w, h, art, side, portrait)
  local aw, ah = art.w, art.h
  local flipArt = art.side == "RIGHT"
  -- Worked out as if the art's portrait were on the left, then turned around.
  local function nx(x) return flipArt and (aw - x) or x end
  local capNear = portrait and art.capPortrait or art.capFar
  local capFar = art.capFar
  local s = h / ah
  if (capNear + capFar) * s > w - ART_MIN_MIDDLE then s = max(0.05, (w - ART_MIN_MIDDLE) / (capNear + capFar)) end
  local oy = (h - ah * s) / 2
  local near, far = capNear * s, capFar * s
  local b0, b1 = nx(art.bars[1]), nx(art.bars[2])
  if b0 > b1 then b0, b1 = b1, b0 end
  local farGap = (aw - b1) * s
  local x0 = portrait and (near + (b0 - capNear) * s) or farGap
  local x1 = w - farGap
  local g = { pad = 0, scale = s, top = oy, barX = x0, barW = max(4, x1 - x0),
              healthY = oy + art.health.y * s, healthH = max(2, art.health.h * s),
              powerY = oy + art.power.y * s, powerH = max(1, art.power.h * s) }
  if art.name then g.name = { y = oy + art.name.y * s, h = art.name.h * s } end
  if portrait then
    local px = flipArt and (aw - art.portrait.x - art.portrait.size) or art.portrait.x
    g.portrait = { x = px * s, y = oy + art.portrait.y * s, size = art.portrait.size * s }
  end
  local cn, cf = art.capPortrait / aw, (aw - capFar) / aw
  g.slices = {
    { x = 0, w = near, u0 = portrait and 0 or 1, u1 = portrait and cn or cf },
    { x = near, w = max(0, w - near - far), u0 = cn, u1 = cf },
    { x = w - far, w = far, u0 = cf, u1 = 1 },
  }
  for _, sl in ipairs(g.slices) do
    if flipArt then sl.u0, sl.u1 = 1 - sl.u0, 1 - sl.u1 end
  end
  if side == "RIGHT" then
    for _, sl in ipairs(g.slices) do
      sl.x = w - sl.x - sl.w
      sl.u0, sl.u1 = sl.u1, sl.u0
    end
    g.barX = w - g.barX - g.barW
    if g.portrait then g.portrait.x = w - g.portrait.x - g.portrait.size end
  end
  g.mirrored = (side == "RIGHT") ~= flipArt
  return g
end

-- The elite dragon around the portrait: its box (x, y from the frame's top left, y down) for an atlas of bw x bh
-- art pixels, and whether it is drawn flipped (it is the art's, so it turns with it). nil without a portrait.
function Model.BossPlacement(g, art, side, bw, bh)
  local p = g.portrait
  if not p or not art.boss then return nil end
  local s = g.scale or 1
  local w, h = bw * s, bh * s
  local y = p.y - art.boss.dy * s
  local x
  if side == "RIGHT" then x = p.x + p.size + art.boss.dx * s - w else x = p.x - art.boss.dx * s end
  return { x = x, y = y, w = w, h = h, flip = side ~= art.side }
end

-- Small frames in the Blizzard look: the bars inside the status bar frame's rails and ends.
function Model.BarArtGeometry(w, h)
  local ends, rail = Model.BAR_ART.ends, floor(h * Model.BAR_ART.rail + 0.5)
  local inner = max(3, h - rail * 2)
  local g = { pad = rail, barX = ends, barW = max(4, w - ends * 2), healthY = rail }
  g.powerH = max(1, floor(inner * 0.22 + 0.5))
  g.healthH = max(2, inner - g.powerH - 1)
  g.powerY = rail + g.healthH + 1
  return g
end

-- The inside of a frame for its look's pieces (Model.LookPieces). o: side (the frame's portrait side), themePad
-- (Match theme: inside the theme's bar frame), art (the frame's Model.ART entry).
function Model.LookGeometry(p, w, h, o)
  o = o or {}
  local side = p.portrait and o.side or nil
  if p.art == "unit" and o.art then return Model.ArtGeometry(w, h, o.art, o.side or "LEFT", side ~= nil) end
  if p.art == "bar" then return Model.BarArtGeometry(w, h) end
  return Model.Look(p.look).geometry(w, h, side, o)
end

-- Cast bars: the status bar art in the Blizzard look when the client has it, else the theme's bar (the look's
-- castWithoutArt).
function Model.CastLook(look, barArt)
  look = Model.LookKey(look)
  local fallback = Model.LOOK[look].castWithoutArt
  if fallback and not barArt then return fallback end
  return look
end

-- The edge around aura icons (debuffs draw their dispel color over it): r, g, b, a.
function Model.AuraEdge(look)
  local c = Model.Look(look).auraEdge
  return c[1], c[2], c[3], c[4]
end

-- Combo points: n pips across width with gaps; returns the x and width of each.
function Model.Pips(n, width, gap)
  gap = gap or 3
  local w = (width - gap * (n - 1)) / n
  local out = {}
  for i = 1, n do out[i] = { x = floor((i - 1) * (w + gap) + 0.5), w = floor(w + 0.5) } end
  return out
end

-- Pet happiness (1 unhappy, 2 content, 3 happy): texture coordinates in the game's happiness icon, and words.
Model.HAPPINESS = {
  [1] = { coords = { 0.375, 0.5625, 0, 0.359375 }, text = "Unhappy", role = "poor" },
  [2] = { coords = { 0.1875, 0.375, 0, 0.359375 }, text = "Content", role = "fair" },
  [3] = { coords = { 0, 0.1875, 0, 0.359375 }, text = "Happy", role = "good" },
}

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
  if kind == "big" or preset == "none" then return preset end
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

-- Dispel type colors (the game's DebuffTypeColor when it has one).
Model.DISPEL_COLORS = {
  Magic = { 0.2, 0.6, 1 }, Curse = { 0.6, 0, 1 }, Disease = { 0.6, 0.4, 0 }, Poison = { 0, 0.6, 0 },
  none = { 0.8, 0, 0 },
}
-- Power colors when the game's table is missing.
Model.POWER_COLORS = { MANA = { 0, 0, 1 }, RAGE = { 1, 0, 0 }, ENERGY = { 1, 1, 0 }, FOCUS = { 1, 0.5, 0.25 } }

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

-- Font size of each text role, from the frame's one font size setting (DESIGN-LANGUAGE §4).
function Model.FontSizes(size, big)
  local base = big and size or size - 1
  return { name = max(8, base), value = max(8, base - 1), power = max(8, base - 2), level = max(8, base - 1) }
end

-- Clamp a remaining cast time for display: 1.2 below 10 s, whole seconds above.
function Model.CastTime(seconds)
  seconds = max(0, seconds or 0)
  if seconds < 10 then return ("%.1f"):format(floor(seconds * 10 + 0.5) / 10) end
  return tostring(min(999, floor(seconds + 0.5)))
end

-- Which text CastTime shows for seconds, as a number (equal numbers, equal texts): tenths below 10 s, whole
-- seconds above. The cast bar formats its time only when this changes, not on every frame.
function Model.CastTimeKey(seconds)
  seconds = max(0, seconds or 0)
  if seconds < 10 then return floor(seconds * 10 + 0.5) end
  return 1000 + min(999, floor(seconds + 0.5))
end

-- Names ----------------------------------------------------------------------------------------------------------
-- WoW: Forever has regional unique names: a character has a first name and a surname (UnitName's second value;
-- elsewhere that value is the realm, and only the first name is shown).
Model.NAME_FORMATS = {
  { value = "first", text = "First name" },
  { value = "full", text = "First and last name" },
  { value = "initial", text = "First name and initial" },
}

-- The name as shown, for readable values. surname: nil or "" when there is none.
function Model.NameText(format, name, surname)
  name = name or ""
  if format == "first" or not surname or surname == "" then return name end
  if format == "initial" then
    -- The first letter, whole even when it is more than one byte (accented letters).
    local first = surname:match("^[%z\1-\127\194-\244][\128-\191]*") or surname:sub(1, 1)
    return name .. " " .. first .. "."
  end
  return name .. " " .. surname
end

-- Power cost of a cast -------------------------------------------------------------------------------------------
-- What a spell costs of the power the bar shows. costs: the game's list ({ type, cost } each); ptype: the bar's
-- power type, or nil when the game hides it (then the first cost above 0). nil when it costs none of it.
function Model.PowerCost(costs, ptype)
  if type(costs) ~= "table" then return nil end
  for _, c in ipairs(costs) do
    if type(c) == "table" and type(c.cost) == "number" and c.cost > 0 and (ptype == nil or c.type == ptype) then
      return c.cost, c.type
    end
  end
  return nil
end

-- Tiles and frame styles ------------------------------------------------------------------------------------------
-- The Tiles look (UNITFRAMES §7): a frame is a row of bordered tiles whose borders meet: the name tile over the
-- bars tile, the portrait beside them, the level in its own small tile outside. Its size comes from the frame's
-- style (bars width and heights, text sizes), not from the panel.
--
-- Styles: every frame has a kind (big: player, target, focus; party: the members; small: target of target,
-- focus target, pet, party pets and targets) with its own default sizes. "All frames" changes a kind's sizes
-- and every frame's other settings; a frame's own choices (and the party's) override those.
Model.STYLE = {
  big = { width = 160, hpH = 20, ppH = 10, nameSize = 12, valueSize = 11, iconSize = 20, castH = 14 },
  party = { width = 142, hpH = 18, ppH = 8, nameSize = 12, valueSize = 11, iconSize = 18, castH = 12 },
  small = { width = 110, hpH = 12, ppH = 3, nameSize = 11, valueSize = 10, iconSize = 16, castH = 10 },
}
-- The sizes, with the same per-frame fields as the plugin's options (see P.options): every size re-applies the
-- look, and the Size tab lists them (the cast bar's height on the Cast bar tab too).
Model.SIZE_OPTS = {
  { key = "width", label = "Bars width", min = 70, max = 320, step = 1, hint = "or drag the frame's corner in the mover",
    restyle = true, tab = { size = 1 } },
  { key = "hpH", label = "Health height", min = 6, max = 40, step = 1, restyle = true, tab = { size = 2 } },
  { key = "ppH", label = "Power height", min = 0, max = 20, step = 1, hint = "0 hides the power bar",
    restyle = true, tab = { size = 3 } },
  { key = "nameSize", label = "Name text", min = 8, max = 18, step = 1, restyle = true, tab = { size = 4 } },
  { key = "valueSize", label = "Value text", min = 8, max = 16, step = 1, restyle = true, tab = { size = 5 } },
  { key = "iconSize", label = "Icon size", min = 10, max = 32, step = 1, restyle = true, tab = { size = 6 } },
  { key = "castH", label = "Cast bar height", min = 8, max = 26, step = 1, hint = "below or above the frame",
    restyle = true, tab = { size = 7, cast = 4 }, frames = { "cast" } },
}
Model.SIZE_KEY = {}
for _, o in ipairs(Model.SIZE_OPTS) do Model.SIZE_KEY[o.key] = true end

-- Which kind a frame is.
function Model.KindOf(def)
  if def.big then return "big" end
  if def.party and not def.mini then return "party" end
  return "small"
end

-- Whose own settings a frame follows: its own, or the party's (members, their pets and targets).
function Model.ScopeOf(def)
  if def.party then return "party" end
  return def.id
end
Model.SCOPES = { "player", "target", "focus", "targettarget", "focustarget", "pet", "party" }

-- Settings keys: a frame's own choice ("player.look"), a kind's size ("all-big.width").
function Model.OwnKey(scope, key) return scope .. "." .. key end
function Model.KindKey(kind, key) return "all-" .. kind .. "." .. key end

-- A setting for one frame: its own choice, else (sizes) its kind's, else the default; (others) the setting for all
-- frames. get(key) reads a stored value (nil: not set); all(key) the setting for all frames.
function Model.Resolve(def, key, get, all)
  local scope, kind = Model.ScopeOf(def), Model.KindOf(def)
  local ownSize = not def.party -- the party's sizes are its kind's
  if not Model.SIZE_KEY[key] or ownSize then
    local v = get(Model.OwnKey(scope, key))
    if v ~= nil then return v end
  end
  if Model.SIZE_KEY[key] then
    local v = get(Model.KindKey(kind, key))
    if v ~= nil then return v end
    return Model.STYLE[kind][key]
  end
  return all(key)
end

-- Which frames a setting's change concerns. A frame's own key names its scope ("player.look": the player frame;
-- "party.look": the party's members, pets and targets), a kind's size its kind ("all-big.width": the big frames),
-- and a setting for all frames every frame. Returns the setting the key stands for, then the scope or the kind
-- (both nil: every frame).
function Model.KeyScope(key)
  local prefix, base = key:match("^([%w%-]+)%.(.+)$")
  if not prefix then return key, nil, nil end
  local kind = prefix:match("^all%-(%a+)$")
  if kind then return base, nil, kind end
  return base, prefix, nil
end

-- Whether a change with this scope or kind (Model.KeyScope) reaches the frame def.
function Model.Concerns(def, scope, kind)
  if scope then return Model.ScopeOf(def) == scope end
  if kind then return Model.KindOf(def) == kind end
  return true
end

-- A polled frame's unit (no events of its own: target of target, focus target, party targets) by its GUID: whether
-- it is someone else than at the last poll, and the GUID to keep for the next. A hidden GUID can't be compared: it
-- counts as the same unit (the events that change these units, UNIT_TARGET and the target and focus changes,
-- refresh them in full) and is not kept, so the next readable one refreshes the frame in full once.
function Model.PolledUnitChanged(last, guid, hidden)
  if hidden then return false, nil end
  return guid ~= last, guid
end

-- The test party ("Test party") stays while the settings window or the mover is open, and ends when both are closed.
function Model.TestPartyKept(settingsShown, moverOn)
  return (settingsShown or moverOn) and true or false
end

-- Per-frame facts, read off the option declarations (the fields are described above P.options). lists: option
-- lists (the plugin's options, Model.SIZE_OPTS). Style.lua's copies (copy = true) are skipped: they carry their
-- base option's fields. Other hidden options count: they are the ones only the frame settings panel shows.
local function eachOption(lists, fn)
  local function walk(list)
    for _, o in ipairs(list) do
      if o.type == "group" then walk(o.children) elseif o.key and not o.copy then fn(o) end
    end
  end
  for _, list in ipairs(lists) do walk(list) end
end

-- The frame panel's tabs, in order. frames: which frames have the tab (as an option's frames field).
Model.FRAME_TABS = {
  { key = "look", text = "Look" },
  { key = "colors", text = "Colors" },
  { key = "layout", text = "Layout" },
  { key = "size", text = "Size" },
  { key = "icons", text = "Icons" },
  { key = "cast", text = "Cast bar", frames = { "cast" } },
  { key = "auras", text = "Auras", frames = { "big" } },
  { key = "text", text = "Text" },
}

-- Whether a frames field lets a frame's panel list it: a kind (big, party, small), a frame ("player") or a flag the
-- frame has (cast, combo). nil: every frame. def: the frame (the party: a member), scope: its settings scope.
function Model.ForFrame(frames, def, scope)
  if not frames then return true end
  local kind = Model.KindOf(def)
  for _, f in ipairs(frames) do
    if f == kind or f == scope or def[f] == true then return true end
  end
  return false
end

-- own: the keys a frame can have its own value for, in declaration order; restyle: the keys (a set) whose change
-- re-applies the look to the frames it concerns (Model.KeyScope). An own option restyles unless it says
-- restyle = false: a frame's own values are read while its look is applied. refresh: key -> what else its change
-- refreshes (the option's refresh field: "frames", "auras", "visibility" or "range"; see P:OnSettingChanged).
function Model.OptionFacts(lists)
  local own, restyle, refresh = {}, {}, {}
  eachOption(lists, function(o)
    if o.own then own[#own + 1] = o.key end
    if o.restyle or (o.own and o.restyle ~= false) then restyle[o.key] = true end
    if o.refresh then refresh[o.key] = o.refresh end
  end)
  return { own = own, restyle = restyle, refresh = refresh }
end

-- The frame panel's tabs for one frame: { key, text, keys } in FRAME_TABS order, each tab's keys by their place
-- in it (an option's tab = { <tab> = place }); a tab with nothing to list is left out. A place that isn't a number
-- names something the panel draws itself (the look's gallery), so the key is not a row.
function Model.FrameTabs(lists, def, scope)
  local tabs = {}
  for _, t in ipairs(Model.FRAME_TABS) do
    if Model.ForFrame(t.frames, def, scope) then
      local placed = {}
      eachOption(lists, function(o)
        local at = o.tab and o.tab[t.key]
        if type(at) == "number" and Model.ForFrame(o.frames, def, scope) then
          placed[#placed + 1] = { at = at, key = o.key }
        end
      end)
      table.sort(placed, function(a, b) return a.at < b.at end)
      local keys = {}
      for i, e in ipairs(placed) do keys[i] = e.key end
      if #keys > 0 then tabs[#tabs + 1] = { key = t.key, text = t.text, keys = keys } end
    end
  end
  return tabs
end

-- What an option's refresh field may name (P:OnSettingChanged does each).
Model.REFRESH = { frames = true, auras = true, visibility = true, range = true }

-- Declaration mistakes the derivation can't see by itself: an own option in no tab or in more than one (where
-- would "This frame" edit it?), one that no frame's panel lists, a tab no FRAME_TABS entry names, two options
-- at one place in a tab (their order would be left to chance), and a refresh nothing does. frames:
-- { { def, scope }, ... }. Returns a list of messages, empty when all is well.
function Model.OptionProblems(lists, frames)
  local problems, known, seen = {}, {}, {}
  for _, t in ipairs(Model.FRAME_TABS) do known[t.key] = t end
  eachOption(lists, function(o)
    if o.refresh and not Model.REFRESH[o.refresh] then
      problems[#problems + 1] = o.key .. ": no refresh " .. tostring(o.refresh)
    end
    local n, listed = 0, false
    for tab, at in pairs(o.tab or {}) do
      n = n + 1
      local t = known[tab]
      if not t then problems[#problems + 1] = o.key .. ": no tab " .. tostring(tab) end
      local place = tostring(tab) .. "#" .. tostring(at)
      if seen[place] then problems[#problems + 1] = o.key .. " and " .. seen[place] .. " share " .. place end
      seen[place] = o.key
      for _, f in ipairs(frames) do
        if t and Model.ForFrame(t.frames, f[1], f[2]) and Model.ForFrame(o.frames, f[1], f[2]) then listed = true end
      end
    end
    if o.own then
      if n ~= 1 then problems[#problems + 1] = o.key .. ": own, in " .. n .. " tabs" end
      if not listed then problems[#problems + 1] = o.key .. ": own, but no frame lists it" end
    end
  end)
  return problems
end

-- Places around a frame for its icons (the middle cell of the picker: the layout's own place).
Model.SPOTS = {
  { value = "default", text = "The layout's own place" }, { value = "tl", text = "Top left" }, { value = "t", text = "Top" },
  { value = "tr", text = "Top right" }, { value = "l", text = "Left" }, { value = "r", text = "Right" },
  { value = "bl", text = "Bottom left" }, { value = "b", text = "Bottom" }, { value = "br", text = "Bottom right" },
}

-- The tiles of a frame (offsets from its top left, y down). s: width, hpH, ppH, nameSize, valueSize; o: small,
-- portrait (a portrait tile), beside (the level in its own tile), slots (the outer column, top to bottom: any of
-- "faction", "level", "class"; beside alone means { "level" }), side ("LEFT": portrait and the column on the
-- left), column (the percent in its own column), columnWide (the column shows a number, not the percent).
Model.SIDE_SLOTS = { "faction", "level", "class" }
function Model.TilesGeometry(s, o)
  o = o or {}
  local small = o.small
  local nameH = max(small and 16 or 18, s.nameSize + (small and 8 or 12))
  local ip = small and 3 or 4                  -- the bars sit this far inside the bars tile's border
  local statsH = 4 + ip * 2 + s.hpH + (s.ppH > 0 and s.ppH + 2 or 0)
  local g = { nameH = nameH, statsH = statsH, ip = ip }
  local x = 0
  local slots = o.slots or (o.beside and { "level" }) or nil
  if slots and #slots > 0 and not small then
    -- The outer column: faction, level, class, each a tile as wide as the level's. One tile keeps the name's
    -- height at the top; more share the frame's height, overlapping by their border.
    local lw = max(27, floor(s.nameSize * 2.3 + 0.5))
    local H = nameH + statsH - 2
    local n = #slots
    local th = n == 1 and nameH or (H + 2 * (n - 1)) / n
    g.slots = {}
    for i, key in ipairs(slots) do
      g.slots[key] = { x = 0, y = (i - 1) * (th - 2), w = lw, h = th }
    end
    g.level = g.slots.level
    x = lw - 3                                   -- tiles overlap by their border, so the lines meet
  end
  if o.portrait and not small then
    local ph = nameH + statsH - 2
    g.portrait = { x = x, y = 0, w = ph - 2, h = ph }
    x = x + ph - 2 - 3
  end
  g.name = { x = x, y = 0, w = s.width, h = nameH }
  g.stats = { x = x, y = nameH - 2, w = s.width, h = statsH }
  g.total = { x = 0, y = 0, w = x + s.width, h = nameH + statsH - 2 }
  local cx = g.portrait and g.portrait.x or g.name.x
  g.core = { x = cx, y = 0, w = g.total.w - cx, h = g.total.h }
  -- The bars inside the bars tile; the percent column on their far side.
  local colW = o.column and floor(s.valueSize * (o.columnWide and Model.COLUMN_WIDTH.wide or Model.COLUMN_WIDTH.percent) + 0.5) or 0
  local bw = max(4, s.width - ip * 2 - 4 - colW)
  g.health = { x = g.stats.x + 2 + ip, y = g.stats.y + 2 + ip, w = bw, h = s.hpH }
  if s.ppH > 0 then g.power = { x = g.health.x, y = g.health.y + s.hpH + 2, w = bw, h = s.ppH } end
  if colW > 0 then g.column = { x = g.health.x + bw, y = g.health.y, w = colW, h = s.hpH } end
  -- Mirrored: portrait and level on the right, the percent column on the left of the bars.
  if o.side == "RIGHT" then
    local W = g.total.w
    for _, k in ipairs({ "portrait", "name", "stats", "core" }) do
      local r = g[k]
      if r then r.x = W - r.x - r.w end
    end
    for _, r in pairs(g.slots or {}) do r.x = W - r.x - r.w end
    local x0 = g.stats.x + 2 + ip
    if g.column then
      g.column.x = x0
      x0 = x0 + colW
    end
    g.health.x = x0
    if g.power then g.power.x = x0 end
  end
  g.side = o.side or "LEFT"
  return g
end

-- Where icons go: their own place in the layout for "default" (key: class, faction, state, leader, raid, combo),
-- given the frame's geometry (g.slots, g.portrait, g.side). "slot": its tile in the outer column.
function Model.DefaultSpot(key, g)
  local L = g.side ~= "RIGHT"
  if g.slots and g.slots[key] then return "slot" end
  if key == "class" then return "inName" end
  if key == "role" then return "nameRight" end
  if key == "faction" then
    if g.portrait then return L and "tl" or "tr" end
    return L and "tr" or "tl"
  end
  if key == "state" then return L and "tr" or "tl" end
  if key == "leader" then return L and "tl" or "tr" end
  return "t"
end

-- The top left of each icon in one spot around the core rect c (offsets, y down): sizes { { w, h }, ... } sit
-- side by side, straddling the edge they are on. Returns the list and how far they stick out (top, bottom).
function Model.SpotLayout(spot, c, sizes)
  local total, gap = 0, 3
  for i, z in ipairs(sizes) do total = total + z[1] + (i > 1 and gap or 0) end
  local first, last = spot:sub(1, 1), spot:sub(-1)
  local row = first == "t" and "top" or first == "b" and "bottom" or "mid"
  local x
  if spot == "l" then x = c.x - total * 0.6
  elseif spot == "r" then x = c.x + c.w - total * 0.4
  elseif spot == "t" or spot == "b" then x = c.x + c.w / 2 - total / 2
  elseif last == "l" then x = c.x + 4
  else x = c.x + c.w - total - 4 end
  local out, up, down = {}, 0, 0
  for i, z in ipairs(sizes) do
    local w, h = z[1], z[2]
    local y
    if row == "top" then
      y = c.y - h * 0.55
      up = max(up, h * 0.55)
    elseif row == "bottom" then
      y = c.y + c.h - h * 0.45
      down = max(down, h * 0.55)
    else
      y = c.y + c.h / 2 - h / 2
    end
    out[i] = { x = x, y = y }
    x = x + w + gap
  end
  return out, up, down
end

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
