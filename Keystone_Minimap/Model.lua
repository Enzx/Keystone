-- Keystone minimap: the pure parts (shape, zoom, the cursor's place on the zone map, the north marker, places on the
-- map and how the things sharing one place line up, which minimap buttons belong to other addons, the button grid, the
-- drawer's side, the instance line), so the offline specs can cover them (Keystone/tests/specs/Minimap.lua).
local _, M = ...
local Model = {}
M.Model = Model

local floor, max, min, abs, sqrt, sin, cos = math.floor, math.max, math.min, math.abs, math.sqrt, math.sin, math.cos

-- Shape ---------------------------------------------------------------------------------------------------------
Model.SHAPES = { { value = "round", text = "Round" }, { value = "square", text = "Square" } }

-- Looks that draw only one shape: the game's minimap frame art is a ring.
Model.LOOK_SHAPE = { blizzard = "round" }

-- The shape drawn for a look (nil: Match theme) and the Shape setting.
function Model.Shape(look, shape)
  return Model.LOOK_SHAPE[look or ""] or (shape == "square" and "square" or "round")
end

-- What GetMinimapShape answers: LibDBIcon and HereBeDragons ask it to place buttons and pins on the edge.
function Model.ShapeName(shape) return shape == "square" and "SQUARE" or "ROUND" end

-- Size ----------------------------------------------------------------------------------------------------------
Model.SIZE_MIN, Model.SIZE_MAX = 100, 400

-- The map's size from the mover's grip: the panel is the map times its scale, kept square (the smaller side wins).
function Model.SizeFromGrip(w, h, scale)
  scale = (scale and scale > 0) and scale or 1
  local s = floor(min(w or 0, h or 0) / scale + 0.5)
  return max(Model.SIZE_MIN, min(Model.SIZE_MAX, s))
end

-- The border of the player's own ("Custom (from <look>)") ---------------------------------------------------------
-- Its settings' ranges (Minimap.lua: the Border section).
Model.BORDER = {
  thickness = { min = 1, max = 32, default = 4 },
  line = { min = 0, max = 6 },
  shadow = { min = 0, max = 24, default = 8 },
}
Model.SHADOW_STEPS = 6 -- the shadow fades out in this many bands (fewer when it is narrower in px)

local function width(v)
  v = tonumber(v) or 0
  return v > 0 and v or 0
end

-- Where each band of the border lies, outward from the map's edge, as each band's outer reach past it (px): the inner
-- line, the fill, the outer line, then the frame edge (a square map's only) and the shadow. b = { inner, thickness,
-- outer, edge, shadow }: each band's width. width: the whole border's, the shadow aside.
function Model.BorderBands(b, shape)
  b = b or {}
  local inner = width(b.inner)
  local fill = inner + width(b.thickness)
  local outer = fill + width(b.outer)
  local edge = outer + (shape == "square" and width(b.edge) or 0)
  return { inner = inner, fill = fill, outer = outer, edge = edge, width = edge, shadow = edge + width(b.shadow) }
end

-- The shadow: size px wide outward from the reach from, fading from alpha at its inner side to nothing, in steps bands
-- (at most one per px). Returns the bands, innermost first: { inner, outer, alpha }.
function Model.ShadowBands(from, size, alpha, steps)
  size, alpha = width(size), min(1, width(alpha))
  local n = min(floor(steps or Model.SHADOW_STEPS), floor(size))
  local bands = {}
  if n < 1 or alpha <= 0 then return bands end
  from = from or 0
  for j = 1, n do
    bands[j] = { inner = from + size * (j - 1) / n, outer = from + size * j / n, alpha = alpha * (n - j + 1) / n }
  end
  return bands
end

-- A round map draws bands as discs, each disc j reaching to band j's outer edge, behind the ones inside it: band j
-- shows discs j..n over each other. The opacity each disc needs for band j to show at alphas[j] (alphas falling
-- outward, under 1 past the first).
function Model.StackAlphas(alphas)
  local out, n = {}, #alphas
  for j = n, 1, -1 do
    local here, outside = alphas[j], alphas[j + 1] or 0
    out[j] = outside < 1 and 1 - (1 - here) / (1 - outside) or 0
  end
  return out
end

-- A square's outline around a square map side px wide: its outer edge reach px past the map's edge, size px wide.
-- Four strips that don't overlap (so a see-through line is even), each { x, y, w, h } from the map's top left (y down):
-- the top and bottom full width, the sides between them.
function Model.Outline(side, reach, size)
  local s = (side or 0) + 2 * (reach or 0)
  size = min(width(size), s / 2)
  local at = -(reach or 0)
  return {
    { x = at, y = at, w = s, h = size },
    { x = at, y = at + s - size, w = s, h = size },
    { x = at, y = at + size, w = size, h = s - 2 * size },
    { x = at + s - size, y = at + size, w = size, h = s - 2 * size },
  }
end

-- Zoom ----------------------------------------------------------------------------------------------------------
-- The zoom one wheel step away: delta > 0 in, < 0 out, kept within the client's levels (0 is the widest).
function Model.NextZoom(zoom, delta, levels)
  levels = max(1, floor(levels or 1))
  local step = (delta or 0) > 0 and 1 or ((delta or 0) < 0 and -1 or 0)
  return max(0, min(levels - 1, floor(zoom or 0) + step))
end

-- The map's width in yards at each zoom, indoors and out: the client's own steps (the same table HereBeDragons
-- places pins with on clients without C_Minimap.GetViewRadius).
Model.VIEW_YARDS = {
  indoor = { [0] = 300, 240, 180, 120, 80, 50 },
  outdoor = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 },
}

-- Yards from the map's centre to its edge at a zoom; nil for a zoom the table doesn't know.
function Model.ViewRadius(zoom, indoors)
  local yards = Model.VIEW_YARDS[indoors and "indoor" or "outdoor"][floor(zoom or 0)]
  return yards and yards / 2 or nil
end

-- Coordinates ---------------------------------------------------------------------------------------------------
-- Coordinate decimals; the text itself is the host's (K.Format.Coords).
Model.DECIMALS = { { value = 0, text = "None (45, 67)" }, { value = 1, text = "One (45.2, 67.8)" }, { value = 2, text = "Two (45.21, 67.83)" } }

-- Whether a point (dx, dy from the centre) lies on a map of half-width half and shape.
function Model.Inside(dx, dy, half, shape)
  if not (dx and dy and half and half > 0) then return false end
  if shape == "square" then return abs(dx) <= half and abs(dy) <= half end
  return dx * dx + dy * dy <= half * half
end

-- The place on the zone map under the cursor. dx, dy: the cursor's offset from the map's centre in the map's own
-- pixels (y up); half: half the map's width in those pixels; radius: yards from the centre to the edge; facing: the
-- player's facing in radians while the map turns with them (0 north, growing towards west), nil while north is up;
-- px, py: the player's place on the zone map (0..1, y down); worldW, worldH: the zone map's size in yards. Returns x, y
-- (0..1), or nil off the zone map or without the figures.
function Model.CursorPosition(dx, dy, half, radius, facing, px, py, worldW, worldH)
  if not (dx and dy and half and half > 0 and radius and px and py and worldW and worldH) then return nil end
  if worldW <= 0 or worldH <= 0 then return nil end
  local east, north = dx / half * radius, dy / half * radius
  if facing then
    local c, s = cos(facing), sin(facing)
    east, north = east * c - north * s, east * s + north * c
  end
  local x, y = px + east / worldW, py - north / worldH
  if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
  return x, y
end

-- North on a map that turns with the player: a unit direction on the screen (x right, y up).
function Model.NorthDirection(facing) return sin(facing or 0), cos(facing or 0) end

-- The point on the map's edge in direction (x, y), inset px inside it, from the centre: on the circle, or on the
-- square's side for a square map.
function Model.EdgePoint(x, y, half, shape, inset)
  local r = (half or 0) - (inset or 0)
  local len = sqrt((x or 0) ^ 2 + (y or 0) ^ 2)
  if len == 0 then return 0, r end
  x, y = x / len, y / len
  if shape == "square" then
    local m = max(abs(x), abs(y))
    return x / m * r, y / m * r
  end
  return x * r, y * r
end

-- Places on the map -------------------------------------------------------------------------------------------
-- Picked on the 3×3 place picker's outer cells (K.Spots(), Minimap.lua); the middle would cover the player's arrow.
-- Each place: the anchor point on the map, the inset's direction (sx right, sy up), and which way the things sharing
-- it line up: corners run along the top or bottom edge away from the corner (dx), the top and bottom middles are
-- centred side by side (centre = "x"), the left and right middles centred one above the other (centre = "y").
Model.SPOT = {
  tl = { point = "TOPLEFT", sx = 1, sy = -1, dx = 1 }, t = { point = "TOP", sx = 0, sy = -1, centre = "x" },
  tr = { point = "TOPRIGHT", sx = -1, sy = -1, dx = -1 },
  l = { point = "LEFT", sx = 1, sy = 0, centre = "y" }, r = { point = "RIGHT", sx = -1, sy = 0, centre = "y" },
  bl = { point = "BOTTOMLEFT", sx = 1, sy = 1, dx = 1 }, b = { point = "BOTTOM", sx = 0, sy = 1, centre = "x" },
  br = { point = "BOTTOMRIGHT", sx = -1, sy = 1, dx = -1 },
}

-- How far in from the map's edge things sit, by place (Model.EdgeInsets): side for the middles of the edges, corner
-- for the corners.
local function insetAt(def, inset)
  if type(inset) == "table" then return (def.dx and inset.corner or inset.side) or 0 end
  return inset or 0
end

-- Lines up the things sharing one place. items: { { w = , h = }, ... } in order; gap: px between them; inset: px in
-- from the map's edge (a number, or { side, corner } from Model.EdgeInsets). Returns, per item, { point, x, y }: the
-- item's point to the same point of the map.
function Model.Stack(spot, items, gap, inset)
  local def = Model.SPOT[spot] or Model.SPOT.b
  gap, inset = gap or 0, insetAt(def, inset)
  local out = {}
  local baseX, baseY = def.sx * inset, def.sy * inset
  if def.centre == "x" then
    local total = -gap
    for _, it in ipairs(items) do total = total + it.w + gap end
    local at = -total / 2
    for i, it in ipairs(items) do
      out[i] = { point = def.point, x = at + it.w / 2, y = baseY }
      at = at + it.w + gap
    end
  elseif def.centre == "y" then
    local total = -gap
    for _, it in ipairs(items) do total = total + it.h + gap end
    local at = total / 2
    for i, it in ipairs(items) do
      out[i] = { point = def.point, x = baseX, y = at - it.h / 2 }
      at = at - it.h - gap
    end
  else
    local at = 0
    for i, it in ipairs(items) do
      out[i] = { point = def.point, x = def.dx * (inset + at), y = baseY }
      at = at + it.w + gap
    end
  end
  return out
end

-- Every shown item's place: items = { { key, spot, w, h }, ... } in the order they line up in. Returns
-- { [key] = { point, x, y } }.
function Model.Places(items, gap, inset)
  local bySpot, order = {}, {}
  for _, it in ipairs(items) do
    local spot = Model.SPOT[it.spot] and it.spot or "b"
    if not bySpot[spot] then bySpot[spot] = {} order[#order + 1] = spot end
    local list = bySpot[spot]
    list[#list + 1] = it
  end
  local out = {}
  for _, spot in ipairs(order) do
    local list = bySpot[spot]
    for i, place in ipairs(Model.Stack(spot, list, gap, inset)) do out[list[i].key] = place end
  end
  return out
end

-- The insets things sit at (Model.Places): inset px in from the map's edge, but on a round map with a border width
-- px wide (the Custom look's) the corners sit past it, in the corners of the square around the bordered disc, as
-- they sit in the map's own corners without one. The middles of the edges are on the map, so the border is behind
-- nothing there; a square map's border is all outside it.
function Model.EdgeInsets(shape, inset, width)
  inset = inset or 0
  local corner = inset
  if shape ~= "square" then corner = inset - max(0, width or 0) end
  return { side = inset, corner = corner }
end

-- A text's width for lining up: grows at once, shrinks only by more than two steps, so a ticking figure doesn't make
-- its neighbours twitch.
function Model.StepWidth(old, new, step)
  step = step or 4
  new = math.ceil((new or 0) / step) * step
  if not old or new > old or new < old - 2 * step then return new end
  return old
end

-- What lines up where, in this order: the texts first, then the game's buttons, then the drawer's button.
Model.ITEMS = { "zone", "instance", "resting", "coords", "ping", "clock", "diel", "tracking", "calendar", "mail",
  "compartment", "drawer" }

-- The game's buttons ------------------------------------------------------------------------------------------
-- When one shows: always, only while the mouse is over the map, or never (a timing choice: DESIGN-LANGUAGE §9).
Model.PIECE_MODES = {
  { value = "always", text = "Always" }, { value = "mouseover", text = "On mouseover" }, { value = "off", text = "Never" },
}

-- The game's own buttons on the minimap, as this client names them (docs/MINIMAP.md §1.2): id, label, when they show
-- and where by default, and a hint.
Model.PIECES = {
  { id = "tracking", label = "Tracking", mode = "mouseover", spot = "tl",
    hint = "the game's tracking button: herbs, minerals, beasts and more" },
  { id = "mail", label = "Mail", mode = "always", spot = "tr", hint = "the game's mail icon, while you have mail" },
  { id = "calendar", label = "Calendar", mode = "mouseover", spot = "tl", hint = "the game's calendar button" },
  { id = "compartment", label = "Addon menu", mode = "mouseover", spot = "bl", collectable = true,
    hint = "the game's list of addons with a menu; with the addon buttons while they are collected" },
  { id = "diel", label = "Day and night", mode = "always", spot = "tl", own = true, hint = "WoW: Forever's time of day" },
}
Model.PIECE = {} -- by id
for _, piece in ipairs(Model.PIECES) do Model.PIECE[piece.id] = piece end
Model.OWN_SIZE = { min = 12, max = 64, default = 22 } -- a piece with its own size (own = true)
Model.NUDGE = 40 -- how far a piece with its own size can be nudged from its place, either way

-- A button's opacity: always 1, on mouseover 1 only while hovered, never 0 (it is put away, too).
function Model.PieceAlpha(mode, hovered)
  if mode == "always" then return 1 end
  if mode == "mouseover" then return hovered and 1 or 0 end
  return 0
end

-- Addon buttons -------------------------------------------------------------------------------------------------
Model.LDB_PREFIX = "LibDBIcon10_"
Model.BUTTON_MIN, Model.BUTTON_MAX = 16, 48

-- The game's own frames on and around the minimap: never collected as addon buttons.
Model.BLIZZARD_BUTTONS = {}
for _, name in ipairs({ "Minimap", "MinimapCluster", "MinimapBackdrop", "MinimapZoneTextButton", "MinimapZoomIn",
  "MinimapZoomOut", "MiniMapTracking", "MiniMapTrackingButton", "MiniMapTrackingFrame", "MiniMapMailFrame",
  "MiniMapWorldMapButton", "MinimapToggleButton", "MiniMapPing", "MiniMapBattlefieldFrame", "MiniMapLFGFrame",
  "MiniMapMeetingStoneFrame", "MiniMapVoiceChatFrame", "MiniMapInstanceDifficulty", "GuildInstanceDifficulty",
  "GameTimeFrame", "TimeManagerClockButton", "AddonCompartmentFrame", "ExpansionLandingPageMinimapButton",
  "QueueStatusButton", "QueueStatusMinimapButton", "FeedbackUIButton" }) do
  Model.BLIZZARD_BUTTONS[name] = true
end

-- Whether a frame on the minimap is an addon's button to collect: "ldb" for LibDBIcon's (by name), "loose" for a named
-- button of about button size whose name says minimap button (OpenMapMinimapButton, XPerl_MinimapButton_Frame), nil
-- for anything else: the game's frames, map pins (Questie's, GatherMate's: no such name), names left out.
-- w, h: its size (nil when unreadable); skip: names never collected.
function Model.ButtonKind(name, w, h, skip)
  if type(name) ~= "string" or name == "" then return nil end
  if Model.BLIZZARD_BUTTONS[name] or (skip and skip[name]) then return nil end
  if name:sub(1, #Model.LDB_PREFIX) == Model.LDB_PREFIX then return "ldb" end
  if type(w) ~= "number" or type(h) ~= "number" then return nil end
  if w < Model.BUTTON_MIN or w > Model.BUTTON_MAX or h < Model.BUTTON_MIN or h > Model.BUTTON_MAX or abs(w - h) > 4 then
    return nil
  end
  local lower = name:lower()
  if lower:find("minimap", 1, true) and (lower:find("button", 1, true) or lower:find("icon", 1, true)) then return "loose" end
  return nil
end

-- "A, b c" -> { A = true, b = true, c = true }; commas or spaces between. Names are frame names: letters, digits,
-- and _ . - only.
function Model.ParseNames(text)
  local set, list = {}, {}
  for word in tostring(text or ""):gmatch("[^,%s]+") do
    if not set[word] then set[word] = true list[#list + 1] = word end
  end
  return set, list
end

function Model.ValidNames(text)
  local _, list = Model.ParseNames(text)
  for _, word in ipairs(list) do
    if not word:match("^[%w_%.%-]+$") then return false, ("'%s' isn't a frame name"):format(word) end
  end
  return true
end

-- The collected buttons in rows: n buttons of size px, perRow to a row, gap apart, pad from the edge. Returns each
-- button's centre from the top left (x right, y down) and the grid's width and height.
function Model.Grid(n, perRow, size, gap, pad)
  perRow = max(1, floor(perRow or 1))
  gap, pad = gap or 0, pad or 0
  local cells = {}
  for i = 1, n do
    local col, row = (i - 1) % perRow, floor((i - 1) / perRow)
    cells[i] = { x = pad + col * (size + gap) + size / 2, y = pad + row * (size + gap) + size / 2 }
  end
  local cols, rows = min(n, perRow), math.ceil(n / perRow)
  local w = n > 0 and (2 * pad + cols * size + (cols - 1) * gap) or 0
  local h = n > 0 and (2 * pad + rows * size + (rows - 1) * gap) or 0
  return cells, w, h
end

-- The side of the map the drawer opens on, away from the screen edge the map is near: left of a map in the right
-- third, right of one in the left third, below a map in the middle top half and above it in the bottom half.
function Model.DrawerSide(cx, cy, sw, sh)
  if not (cx and cy and sw and sh) then return "LEFT" end
  if cx > sw * 2 / 3 then return "LEFT" end
  if cx < sw / 3 then return "RIGHT" end
  return cy > sh / 2 and "BOTTOM" or "TOP"
end

-- Instance line -------------------------------------------------------------------------------------------------
-- What GetInstanceInfo's type, difficulty name and size say on the map: "Dungeon", "Raid 40", "Battleground",
-- "Arena"; a difficulty other than Normal follows in brackets. nil outside instances.
local KINDS = { party = "Dungeon", raid = "Raid", pvp = "Battleground", arena = "Arena", scenario = "Scenario" }
function Model.InstanceText(kind, difficulty, maxPlayers)
  local text = KINDS[kind or ""]
  if not text then return nil end
  if kind == "raid" and type(maxPlayers) == "number" and maxPlayers > 0 then text = text .. " " .. maxPlayers end
  if type(difficulty) == "string" and difficulty ~= "" and difficulty ~= "Normal" then
    text = text .. " (" .. difficulty .. ")"
  end
  return text
end
