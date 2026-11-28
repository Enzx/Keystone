-- Keystone raid frames: the pure parts, covered by the offline specs (Keystone/tests/specs/RaidFrames.lua). Sizes
-- and raid-size bands, the grid of groups, pets and cells, the panels per group and their chain, name shortening,
-- which status wins, health text, the attributes each way of grouping sets on a group header (and on the pets'
-- header), the role preset's defaults, the looks' data, where the icons go on a cell, the made-up raid of the test
-- mode (with its pets, debuffs and buffs) and how it is grouped, raid marker coordinates. Nothing here calls the
-- game.
local _, R = ...
local Model = {}
R.Model = Model
local floor, max, min = math.floor, math.max, math.min

Model.PANEL = "raid.frames"
Model.GROUPS = 8    -- raid groups, and slices of five when grouped by role or class
Model.PER_GROUP = 5 -- members per header: every way of grouping shows at most five, so five buttons suffice
Model.MAX = Model.GROUPS * Model.PER_GROUP
-- Raid pets: one more header after the last group, in up to PET_COLUMNS columns of five (rows when the groups are
-- stacked). Its buttons are made ahead like the groups' (a header can't make them in combat), so it shows at most
-- PET_MAX pets.
Model.PET_COLUMNS = 3
Model.PET_MAX = Model.PET_COLUMNS * Model.PER_GROUP
Model.PETS = "pets" -- the pets' key among the headers and the panels

-- Sizes ---------------------------------------------------------------------------------------------------------
-- The Cell size choice: the size of a cell (and its font) in a raid of up to 10.
Model.SIZES = {
  { value = "small", text = "Small", w = 72, h = 30, font = 10 },
  { value = "medium", text = "Medium", w = 84, h = 36, font = 11 },
  { value = "large", text = "Large", w = 100, h = 44, font = 12 },
}
local SIZE_BY = {}
for _, s in ipairs(Model.SIZES) do SIZE_BY[s.value] = s end
function Model.Size(value) return SIZE_BY[value] or SIZE_BY.medium end

-- Raid-size bands: up to 10, up to 25, up to 40 members. Bigger raids take a share of the size set for 10, so there
-- is one size to set, not three.
Model.BANDS = {
  { upTo = 10, w = 1, h = 1, font = 0 },
  { upTo = 25, w = 0.9, h = 0.85, font = 0 },
  { upTo = 40, w = 0.8, h = 0.7, font = -1 },
}
Model.MIN_W, Model.MIN_H, Model.MIN_FONT = 30, 14, 8

function Model.Band(n)
  n = tonumber(n) or 0
  for i, b in ipairs(Model.BANDS) do
    if n <= b.upTo then return i end
  end
  return #Model.BANDS
end

-- The cell's width, height and font size for a raid of n members; adapt false: always the size for 10.
function Model.CellSize(w, h, font, n, adapt)
  local b = Model.BANDS[adapt and Model.Band(n) or 1]
  return max(Model.MIN_W, floor(w * b.w + 0.5)), max(Model.MIN_H, floor(h * b.h + 0.5)),
    max(Model.MIN_FONT, font + b.font)
end

-- Grid ----------------------------------------------------------------------------------------------------------
-- Groups are a little further apart than the cells in them, so they read as groups.
function Model.GroupGap(spacing) return spacing + 4 end

-- Where each group and each cell goes, relative to the panel's top left (x to the right, y down). o: w, h (a cell),
-- spacing, direction ("columns": each group a column, the groups side by side; "rows": each group a row, the groups
-- stacked), groups, perGroup, pets (columns of pets after the last group: 0 or nil for none). Returns
-- { groups = { [i] = box }, cells = { [i] = { [j] = box } }, pets = box with .cells (or nil), width, height }, a box
-- being { x, y, w, h }. Each group's box (and the pets') is what a panel of its own holds (per-group panels). The
-- pets' cells are in the order their header fills them: down a column, then the next column (stacked: along a
-- row, then the next row).
function Model.Grid(o)
  local cols = o.direction ~= "rows"
  local per, sp = o.perGroup, o.spacing
  local gap = Model.GroupGap(sp)
  local groupW = cols and o.w or (per * o.w + (per - 1) * sp)
  local groupH = cols and (per * o.h + (per - 1) * sp) or o.h
  local g = { groups = {}, cells = {} }
  for i = 1, o.groups do
    local x = cols and (i - 1) * (groupW + gap) or 0
    local y = cols and 0 or (i - 1) * (groupH + gap)
    g.groups[i] = { x = x, y = y, w = groupW, h = groupH }
    local cells = {}
    for j = 1, per do
      cells[j] = { x = x + (cols and 0 or (j - 1) * (o.w + sp)), y = y + (cols and (j - 1) * (o.h + sp) or 0), w = o.w, h = o.h }
    end
    g.cells[i] = cells
  end
  g.width = cols and (o.groups * groupW + (o.groups - 1) * gap) or groupW
  g.height = cols and groupH or (o.groups * groupH + (o.groups - 1) * gap)
  local pc = o.pets or 0
  if pc > 0 then
    local box
    if cols then
      box = { x = g.width + gap, y = 0, w = pc * o.w + (pc - 1) * sp, h = groupH }
      g.width = box.x + box.w
    else
      box = { x = 0, y = g.height + gap, w = groupW, h = pc * o.h + (pc - 1) * sp }
      g.height = box.y + box.h
    end
    box.cells = {}
    for k = 1, pc * per do
      local line, at = floor((k - 1) / per), (k - 1) % per
      local x = cols and box.x + line * (o.w + sp) or box.x + at * (o.w + sp)
      local y = cols and box.y + at * (o.h + sp) or box.y + line * (o.h + sp)
      box.cells[k] = { x = x, y = y, w = o.w, h = o.h }
    end
    g.pets = box
  end
  return g
end

-- How a header lines up its buttons for a direction: the point its first button hangs from and the offset from one
-- button to the next (the header's point, xOffset and yOffset attributes).
function Model.HeaderFlow(direction, spacing)
  if direction == "rows" then return "LEFT", spacing, 0 end
  return "TOP", 0, -spacing
end

-- Header attributes ---------------------------------------------------------------------------------------------
Model.GROUP_BY = {
  { value = "group", text = "Raid group" },
  { value = "role", text = "Role" },
  { value = "class", text = "Class" },
}
Model.ROLE_ORDER = "TANK,HEALER,DAMAGER,NONE"
-- Every class the game has: a header grouping by class shows only the classes named here.
Model.CLASS_ORDER = "WARRIOR,PALADIN,HUNTER,ROGUE,PRIEST,SHAMAN,MAGE,WARLOCK,DRUID,DEATHKNIGHT,MONK,DEMONHUNTER,EVOKER"

-- The attributes header i gets, in order, as { name, value } pairs (a nil value clears the attribute). groupBy: a
-- GROUP_BY value. o: party (also in a party: you and your party as group 1), byName (sorted by name), point,
-- xOffset, yOffset (Model.HeaderFlow). By raid group header i shows group i; by role or class every header sorts
-- the whole raid the same way and shows its own slice of five (startingIndex).
function Model.HeaderAttributes(i, groupBy, o)
  local party = o.party and true or false
  local list = {
    { "showRaid", true }, { "showParty", party }, { "showPlayer", party }, { "showSolo", false },
    { "unitsPerColumn", Model.PER_GROUP }, { "maxColumns", 1 },
    { "point", o.point }, { "xOffset", o.xOffset }, { "yOffset", o.yOffset },
    { "sortMethod", o.byName and "NAME" or "INDEX" },
    { "strictFiltering", nil },
  }
  local function add(name, value) list[#list + 1] = { name, value } end
  if groupBy == "role" or groupBy == "class" then
    add("groupFilter", nil)
    add("groupBy", groupBy == "role" and "ASSIGNEDROLE" or "CLASS")
    add("groupingOrder", groupBy == "role" and Model.ROLE_ORDER or Model.CLASS_ORDER)
    add("startingIndex", (i - 1) * Model.PER_GROUP + 1)
  else
    add("groupFilter", tostring(i))
    add("groupBy", nil)
    add("groupingOrder", nil)
    add("startingIndex", 1)
  end
  return list
end

-- The pets' header: every group's pets (filterOnPet, as X-Perl's raid pets on this client), in raid order or by
-- name, five to a column and up to PET_COLUMNS columns; stacked, five to a row and the rows below each other. o:
-- party, byName, direction, spacing.
function Model.PetHeaderAttributes(o)
  local party = o.party and true or false
  local point, xOffset, yOffset = Model.HeaderFlow(o.direction, o.spacing)
  return {
    { "showRaid", true }, { "showParty", party }, { "showPlayer", party }, { "showSolo", false },
    { "filterOnPet", true }, { "useOwnerUnit", false },
    { "groupFilter", "1,2,3,4,5,6,7,8" }, { "strictFiltering", nil }, { "groupBy", nil }, { "groupingOrder", nil },
    { "startingIndex", 1 },
    { "unitsPerColumn", Model.PER_GROUP }, { "maxColumns", Model.PET_COLUMNS },
    { "point", point }, { "xOffset", xOffset }, { "yOffset", yOffset },
    { "columnAnchorPoint", o.direction == "rows" and "TOP" or "LEFT" }, { "columnSpacing", o.spacing },
    { "sortMethod", o.byName and "NAME" or "INDEX" },
  }
end

-- The token of the pet of a unit (player, partyN, raidN), or nil.
function Model.PetToken(owner)
  if owner == "player" then return "pet" end
  if type(owner) ~= "string" then return nil end
  local n = owner:match("^party(%d+)$")
  if n then return "partypet" .. n end
  n = owner:match("^raid(%d+)$")
  if n then return "raidpet" .. n end
  return nil
end

-- Panels --------------------------------------------------------------------------------------------------------
-- "Panels": one for the raid, or one per group (and one for the pets), each placed in the mover on its own.
Model.PANEL_MODES = {
  { value = "one", text = "One for the raid" },
  { value = "group", text = "One per group" },
}
function Model.GroupPanel(key) return key == Model.PETS and "raid.pets" or ("raid.group" .. key) end

-- The keys of the headers in use, in order: 1 to GROUPS, then the pets' when they are on.
function Model.HeaderKeys(pets)
  local list = {}
  for i = 1, Model.GROUPS do list[i] = i end
  if pets then list[#list + 1] = Model.PETS end
  return list
end

-- Where a group's own panel goes while the player hasn't placed it: a chain, so the panels start where the one
-- panel was and stand as its groups did. Group 1 at the one panel's top left; each next one beside the one before
-- (side by side) or under it (stacked), a group gap away; the pets after group 8.
function Model.GroupPanelDefault(key, direction, spacing)
  if key == 1 then return { point = "TOPLEFT", rel = Model.PANEL, relPoint = "TOPLEFT", x = 0, y = 0 } end
  local prev = Model.GroupPanel(key == Model.PETS and Model.GROUPS or key - 1)
  local gap = Model.GroupGap(spacing)
  if direction == "rows" then
    return { point = "TOPLEFT", rel = prev, relPoint = "BOTTOMLEFT", x = 0, y = -gap }
  end
  return { point = "TOPLEFT", rel = prev, relPoint = "TOPRIGHT", x = gap, y = 0 }
end

-- Cell ----------------------------------------------------------------------------------------------------------
-- Where the bars go in a cell of w x h, inside inset pixels of edge; power: whether it has a power bar. Also the
-- size of its small icons and of the ready check mark.
function Model.CellParts(w, h, power, inset)
  inset = inset or 0
  local innerW, innerH = max(1, w - 2 * inset), max(1, h - 2 * inset)
  local ph = power and max(2, floor(innerH * 0.14 + 0.5)) or 0
  local hh = max(1, innerH - ph - (power and 1 or 0))
  return {
    health = { x = inset, y = inset, w = innerW, h = hh },
    power = power and { x = inset, y = inset + hh + 1, w = innerW, h = ph } or nil,
    icon = max(8, min(16, floor(h * 0.36 + 0.5))),
    ready = max(10, min(20, floor(h * 0.5 + 0.5))),
  }
end

-- How many characters of a name fit a cell w wide at this font size (about 0.6 of the size per character).
function Model.NameChars(w, font) return max(3, floor((w - 6) / (font * 0.6))) end

-- A name cut to chars characters (whole UTF-8 characters, so accented letters stay whole). Not a string: "".
local CHAR = "[%z\1-\127\194-\244][\128-\191]*"
function Model.ShortName(name, chars)
  if type(name) ~= "string" then return "" end
  local out, n = {}, 0
  for ch in name:gmatch(CHAR) do
    n = n + 1
    if n > chars then return table.concat(out) end
    out[n] = ch
  end
  return name
end

-- The word shown in place of health: offline over feign death over dead or a ghost (being resurrected over both)
-- over AFK; nil when none applies. Takes plain booleans (the plugin turns hidden flags into false first). A hunter
-- feigning death reads as dead to the game, so feign death comes first.
function Model.Status(offline, dead, ghost, afk, feign, res)
  if offline then return "Offline" end
  if feign then return "Feign Death" end
  if (dead or ghost) and res then return "Resurrecting" end
  if dead then return "Dead" end
  if ghost then return "Ghost" end
  if afk then return "AFK" end
  return nil
end
-- The words whose bar turns gray (an AFK member, or one feigning death, keeps the class color).
Model.GRAYED = { Offline = true, Dead = true, Ghost = true, Resurrecting = true }

-- Health text -----------------------------------------------------------------------------------------------------
Model.HEALTH_TEXTS = {
  { value = "percent", text = "Percent" },
  { value = "missing", text = "Missing" },
  { value = "current", text = "Current" },
  { value = "off", text = "Off" },
}
-- The text for readable health (hidden health goes through the game's own calls, Cell.lua): short(n) writes a
-- number short, minus is the minus sign. Missing is empty while the member is at full health.
function Model.HealthText(mode, cur, maxV, short, minus)
  if type(cur) ~= "number" or type(maxV) ~= "number" then return "" end
  if mode == "percent" then
    if maxV <= 0 then return "" end
    return floor(cur / maxV * 100 + 0.5) .. "%"
  elseif mode == "missing" then
    local m = maxV - cur
    if m <= 0 then return "" end
    return (minus or "-") .. short(m)
  elseif mode == "current" then
    return short(cur)
  end
  return ""
end

-- Places on a cell ------------------------------------------------------------------------------------------------
-- Picked on the 3x3 grid (widget "spots", the host's K.Spots(), Options.lua): the eight outer cells, and the middle
-- where it makes sense.

-- A spot's anchor point, and which way things at it line up: 1 to the right (left side), -1 to the left (right
-- side), 0 centred; v: 1 top, -1 bottom, 0 the middle line.
local SPOT_POINT = {
  tl = { "TOPLEFT", 1, 1 }, t = { "TOP", 0, 1 }, tr = { "TOPRIGHT", -1, 1 },
  l = { "LEFT", 1, 0 }, middle = { "CENTER", 0, 0 }, r = { "RIGHT", -1, 0 },
  bl = { "BOTTOMLEFT", 1, -1 }, b = { "BOTTOM", 0, -1 }, br = { "BOTTOMRIGHT", -1, -1 },
}
function Model.SpotPoint(spot)
  local p = SPOT_POINT[spot] or SPOT_POINT.middle
  return p[1], p[2], p[3]
end

-- Where each icon goes on a cell. items: in order, { id, place (a spot), w, h }; insets: { top, bottom, side }
-- (pixels kept clear inside the cell's edges); gap between icons at one spot. Icons at one spot line up in the
-- order given: from a left spot to the right, from a right spot to the left, centred at a middle one. Returns
-- { [id] = { point, x, y } }: the icon's point on the same point of the cell, offset x right and y up.
function Model.PlaceIcons(items, insets, gap)
  local at, out = {}, {}
  for _, it in ipairs(items) do
    local spot = SPOT_POINT[it.place] and it.place or "middle"
    at[spot] = at[spot] or {}
    local list = at[spot]
    list[#list + 1] = it
  end
  for spot, list in pairs(at) do
    local point, hdir, vdir = Model.SpotPoint(spot)
    local y = vdir == 1 and -insets.top or (vdir == -1 and insets.bottom or 0)
    local total = 0
    for i, it in ipairs(list) do total = total + it.w + (i > 1 and gap or 0) end
    local run = 0
    for _, it in ipairs(list) do
      local x
      if hdir == 1 then x = insets.side + run
      elseif hdir == -1 then x = -(insets.side + run)
      else x = -total / 2 + run + it.w / 2 end
      out[it.id] = { point = point, x = x, y = y }
      run = run + it.w + gap
    end
  end
  return out
end

-- The game's aura icons are made at AURA_UNITS (the template's size) and their container is scaled to the size
-- set. Your buffs on a cell: up to n icons of size in one line, BUFF_SPACING icon units apart (so the gap grows
-- with the icons); the line's width and height on screen.
Model.AURA_UNITS = 32
Model.BUFF_SPACING = 3
function Model.BuffGap(size) return Model.BUFF_SPACING * size / Model.AURA_UNITS end
function Model.BuffBox(n, size)
  n = max(1, n or 1)
  return n * size + (n - 1) * Model.BuffGap(size), size
end

-- The centre debuff's size on a cell h high: the size set, but never taller than the cell leaves room for.
function Model.CentreSize(size, h)
  return max(6, min(size, h - 4))
end

-- The centre debuff: Off, the debuffs you can remove (the game's "HARMFUL|RAID"), or any debuff ("HARMFUL"). Only
-- these two filters are proven on this client; retail's IMPORTANT and RAID_IN_COMBAT are not used.
Model.CENTRE_MODES = {
  { value = "mine", text = "Those you can remove" },
  { value = "any", text = "Any" },
  { value = "off", text = "Off" },
}
Model.CENTRE_FILTER = { mine = "HARMFUL|RAID", any = "HARMFUL" }
Model.BUFF_FILTER = "HELPFUL|PLAYER" -- your own buffs on the member (every one you cast)
-- Whether a made-up debuff d ({ type, mine }) shows in the centre with this mode.
function Model.CentreShown(mode, d)
  if not d or mode == "off" or not Model.CENTRE_FILTER[mode] then return false end
  return mode == "any" or d.mine == true
end

-- Raid marker index (1-8) to its square in the game's marker texture: left, right, top, bottom. nil otherwise.
function Model.MarkerCoords(index)
  if type(index) ~= "number" or index < 1 or index > 8 or index ~= floor(index) then return nil end
  local i = index - 1
  local col, row = i % 4, floor(i / 4)
  return col * 0.25, col * 0.25 + 0.25, row * 0.25, row * 0.25 + 0.25
end

-- Power bar ------------------------------------------------------------------------------------------------------
Model.POWER_MODES = {
  { value = "healers", text = "Healers only" },
  { value = "all", text = "Everyone" },
  { value = "off", text = "Off" },
}
-- Whether a member with this assigned role gets a power bar.
function Model.PowerShown(mode, role)
  if mode == "all" then return true end
  return mode == "healers" and role == "HEALER"
end

-- Role preset -------------------------------------------------------------------------------------------------------
-- "Set up for" changes what these settings default to while the player hasn't set them (their inherit()). "Your
-- role" is the role you play (the host's: the group's assigned role, else the one picked for this character).
Model.ROLES = {
  { value = "role", text = "Your role" },
  { value = "healer", text = "Healer" },
  { value = "tank", text = "Tank" },
  { value = "damage", text = "Damage" },
}
Model.ROLE_DEFAULTS = {
  healer = { size = "large", power = "healers", centre = "mine", buffs = true },
  tank = { size = "small", power = "off", centre = "any", buffs = false },
  damage = { size = "small", power = "off", centre = "off", buffs = false },
}
-- The role a "Set up for" value stands for: "role" takes the role you play (playerRole: "tank", "healer", "damage"
-- or nil), Damage when there is none.
function Model.ResolveRole(setupFor, playerRole)
  if setupFor == "role" then setupFor = playerRole end
  if Model.ROLE_DEFAULTS[setupFor] then return setupFor end
  return "damage"
end
function Model.RoleDefault(role, key)
  local d = Model.ROLE_DEFAULTS[role] or Model.ROLE_DEFAULTS.damage
  return d[key]
end

-- Looks -------------------------------------------------------------------------------------------------------------
-- Each look: outer (a 1 px edge's color: "border" the theme's subtle border, "black", or nil for none), bronze
-- (the host's bronze box with its bevel, W.BronzeBox, in place of the edge), bar ("theme": the theme's bar texture,
-- "blizzard": the game's status bar), track (the missing health's color: "theme", "dark", "bronze", "faint"), name
-- ("white", or nil for the theme's text color), hint (the style popover's card; Match theme is the host's). Cell.lua
-- reads these fields, never the look's name.
Model.BRONZE_EDGE = 4 -- the bronze box's rings: black line, bronze edge and the bevel (W.BRONZE_RINGS)
Model.LOOK_LIST = {
  { value = "theme", text = "Match theme", outer = "border", bar = "theme", track = "theme" },
  { value = "blizzard", text = "Blizzard", outer = "black", bar = "blizzard", track = "dark", name = "white",
    hint = "the game's bar texture, a black edge and white names" },
  { value = "bronze", text = "Bronze", bronze = true, bar = "theme", track = "bronze",
    hint = "the action bars' bronze edge and bevel around each cell" },
  { value = "minimal", text = "Minimal", bar = "theme", track = "faint", hint = "no edge, a faint track" },
}
Model.LOOKS = {}
local LOOK_BY = {}
for i, l in ipairs(Model.LOOK_LIST) do
  Model.LOOKS[i] = { value = l.value, text = l.text }
  LOOK_BY[l.value] = l
end
function Model.Look(value) return LOOK_BY[value] or LOOK_BY.theme end
-- How many 1 px lines of edge a look draws: the cell's parts sit inside them.
function Model.EdgeWidth(look)
  if look.bronze then return Model.BRONZE_EDGE end
  return look.outer and 1 or 0
end
-- The game's status bar texture (X-Perl's raid bars use it on this client): the Blizzard look's bars.
Model.BLIZZARD_BAR = "Interface\\TargetingFrame\\UI-StatusBar"
-- A bar's texture (P:StyleCell): the texture value picked for it (a LibSharedMedia name, Health bar texture and
-- Power bar texture), drawn when the client has it (resolve(value) -> file or nil), else the look's bar: the game's
-- status bar texture for "blizzard", else the theme's (themeTexture).
function Model.BarTexture(value, look, resolve, themeTexture)
  local file = value ~= nil and value ~= "" and resolve and resolve(value) or nil
  if file then return file end
  return (look and look.bar == "blizzard") and Model.BLIZZARD_BAR or themeTexture
end
-- The looks the host's style popover offers besides its own Match theme (the panels' looks field).
Model.HOST_LOOKS = {}
for _, l in ipairs(Model.LOOK_LIST) do
  if l.value ~= "theme" then Model.HOST_LOOKS[#Model.HOST_LOOKS + 1] = { key = l.value, label = l.text, hint = l.hint } end
end

-- Dispel type colors when the game's table is missing.
Model.DISPEL_COLORS = {
  Magic = { 0.2, 0.6, 1 }, Curse = { 0.6, 0, 1 }, Disease = { 0.6, 0.4, 0 }, Poison = { 0, 0.6, 0 },
  none = { 0.8, 0, 0 },
}

-- Test raid ---------------------------------------------------------------------------------------------------------
Model.TEST_SIZES = { { value = 10, text = "10" }, { value = 25, text = "25" }, { value = 40, text = "40" } }
local TEST_CLASSES = { "WARRIOR", "PRIEST", "MAGE", "ROGUE", "DRUID", "HUNTER", "WARLOCK", "PALADIN", "SHAMAN" }
local HEALER_CLASS = { PRIEST = true, DRUID = true, PALADIN = true, SHAMAN = true }
local TEST_NAMES = {
  "Thargan", "Liraelle", "Corwyn", "Vessk", "Bramblewood", "Kaelith", "Morvane", "Aldric", "Suvi", "Brenna",
  "Hadrik", "Ysolde", "Fennick", "Tamsin", "Grimbold", "Isolwen", "Drevan", "Maelis", "Orrin", "Selvara",
  "Thalorindel", "Wren", "Gorvash", "Elowen", "Rook", "Nimue", "Barathor", "Cressida", "Ulfric", "Ilsa",
  "Jorund", "Faelan", "Quill", "Hestia", "Varok", "Ardith", "Lysander", "Mirra", "Torvald", "Ondine",
}
local SET = function(list) local t = {} for _, v in ipairs(list) do t[v] = true end return t end
local DEAD, GHOST, OFFLINE, AFK = SET({ 4, 15 }), SET({ 22 }), SET({ 8, 29 }), SET({ 24 })
local FEIGN, RES = SET({ 33 }), SET({ 15 })
local FAR = SET({ 3, 12, 18, 27, 36 })
-- Ready check marks on a few members only: the mark sits over the name.
local READY, NOT_READY, WAITING = SET({ 1, 9, 16, 26 }), SET({ 5, 31 }), SET({ 14, 35 })
-- Debuffs: their type ("none": no type), whether the player could remove it (the debuff highlight's "Ones you can
-- remove" and the centre debuff's "Those you can remove"), and its icon (the centre debuff).
local DEBUFF_ICONS = {
  Magic = "Interface\\Icons\\Spell_Frost_FrostNova", Curse = "Interface\\Icons\\Spell_Shadow_CurseOfTounges",
  Disease = "Interface\\Icons\\Spell_Shadow_CallofBone", Poison = "Interface\\Icons\\Ability_Creature_Poison_02",
  none = "Interface\\Icons\\Ability_Warrior_Sunder",
}
local DEBUFFS = {
  [2] = { "Magic", true }, [3] = { "none", false }, [8] = { "Poison", false }, [13] = { "Curse", true },
  [17] = { "Disease", false }, [21] = { "Magic", true }, [31] = { "Poison", false }, [38] = { "Curse", true },
}
local MARKERS = { [1] = 8, [10] = 7, [19] = 1, [28] = 4 }
-- Your own buffs on members (a healer's heals over time, and Fortitude): how many each shows, and their icons.
Model.TEST_BUFF_ICONS = {
  "Interface\\Icons\\Spell_Nature_Rejuvenation", "Interface\\Icons\\Spell_Holy_Renew",
  "Interface\\Icons\\Spell_Holy_WordFortitude", "Interface\\Icons\\Spell_Nature_ResistNature",
}
local BUFFS = { [1] = 2, [2] = 1, [5] = 3, [6] = 1, [9] = 4, [11] = 2, [14] = 1, [19] = 3, [26] = 2, [30] = 1, [37] = 2 }

-- n made-up members (1 to 40), in raid order: name, class, role, group, health (a share) and maxHealth, and what
-- each shows: dead, ghost, offline, afk, feign, res (being resurrected), far (out of range), dispel (a debuff type
-- with a color) with mine (the player could remove it), debuff ({ type, mine, icon }: the centre debuff), buffs
-- (how many of your own buffs), heals ({ yours, others' } as shares), shield (a share), aggro, leader, assist,
-- marker, ready, target.
function Model.TestRaid(n)
  n = max(1, min(Model.MAX, floor(tonumber(n) or 10)))
  local list = {}
  for i = 1, n do
    local class = TEST_CLASSES[(i - 1) % #TEST_CLASSES + 1]
    local role = class == "WARRIOR" and "TANK" or (HEALER_CLASS[class] and "HEALER") or "DAMAGER"
    local m = {
      index = i, name = TEST_NAMES[i], class = class, role = role, group = floor((i - 1) / Model.PER_GROUP) + 1,
      health = ((i * 37) % 70 + 30) / 100, maxHealth = (role == "TANK" and 7000 or 3500) + (i * 113) % 900,
      dead = DEAD[i], ghost = GHOST[i], offline = OFFLINE[i], afk = AFK[i], feign = FEIGN[i], res = RES[i],
      far = FAR[i], buffs = BUFFS[i],
      leader = i == 1, assist = i == 2 or i == 6, marker = MARKERS[i], target = i == 5,
      ready = (NOT_READY[i] and "notready") or (WAITING[i] and "waiting") or (READY[i] and "ready") or nil,
    }
    if m.dead or m.ghost then m.health = 0 end
    local d = DEBUFFS[i]
    if d then
      m.debuff = { type = d[1], mine = d[2], icon = DEBUFF_ICONS[d[1]] }
      if d[1] ~= "none" then m.dispel, m.mine = d[1], d[2] end
    end
    if i % 6 == 2 then m.heals = { 0.12, 0.08 } end
    if i % 9 == 3 then m.shield = 0.1 end
    m.aggro = (role == "TANK" and not (m.dead or m.ghost or m.offline)) or i == 11
    list[i] = m
  end
  return list
end

-- The made-up raid's pets: one for each hunter and warlock who is online and alive (feigning counts as alive), in
-- raid order, at most PET_MAX: name, owner (the member's index), family, health, maxHealth, and far, dead, marker
-- on a few.
local PET_NAMES = {
  HUNTER = { "Fang", "Brutus", "Shadowpaw", "Grimtusk", "Ember" },
  WARLOCK = { "Zigrak", "Voidling", "Felkin", "Lashra", "Skorn" },
}
function Model.TestPets(raid)
  local pets, seen = {}, { HUNTER = 0, WARLOCK = 0 }
  for _, m in ipairs(raid or {}) do
    local names = PET_NAMES[m.class]
    if names and not (m.offline or m.dead or m.ghost) and #pets < Model.PET_MAX then
      seen[m.class] = seen[m.class] + 1
      local k = #pets + 1
      pets[k] = {
        index = k, owner = m.index, name = names[(seen[m.class] - 1) % #names + 1], class = m.class,
        health = ((m.index * 53) % 60 + 40) / 100, maxHealth = 2000 + (m.index * 71) % 600,
        far = m.far, dead = k == 4, marker = k == 2 and 3 or nil,
      }
      if pets[k].dead then pets[k].health = 0 end
    end
  end
  return pets
end

-- How the headers would group members: a list of up to GROUPS groups of up to PER_GROUP members each. By raid group:
-- group g holds the members of group g. By role or class: everyone sorted by role (Model.ROLE_ORDER) or class
-- (Model.CLASS_ORDER), then cut into slices of five. byName sorts by name within a group or a role or class.
local function orderOf(list)
  local t, i = {}, 0
  for token in list:gmatch("[^,]+") do
    i = i + 1
    t[token] = i
  end
  return t
end
local ROLE_RANK, CLASS_RANK = orderOf(Model.ROLE_ORDER), orderOf(Model.CLASS_ORDER)

function Model.Arrange(members, groupBy, byName)
  local out = {}
  for g = 1, Model.GROUPS do out[g] = {} end
  local function before(a, b)
    if byName and a.name ~= b.name then return a.name < b.name end
    return a.index < b.index
  end
  if groupBy == "role" or groupBy == "class" then
    local rank = groupBy == "role" and ROLE_RANK or CLASS_RANK
    local field = groupBy == "role" and "role" or "class"
    local sorted = {}
    for i, m in ipairs(members) do sorted[i] = m end
    table.sort(sorted, function(a, b)
      local ra, rb = rank[a[field]] or 99, rank[b[field]] or 99
      if ra ~= rb then return ra < rb end
      return before(a, b)
    end)
    for i, m in ipairs(sorted) do
      local g = floor((i - 1) / Model.PER_GROUP) + 1
      if g <= Model.GROUPS then out[g][#out[g] + 1] = m end
    end
    return out
  end
  for _, m in ipairs(members) do
    local list = out[m.group]
    if list and #list < Model.PER_GROUP then list[#list + 1] = m end
  end
  for g = 1, Model.GROUPS do table.sort(out[g], before) end
  return out
end

-- The pets in the order their header shows them: raid order, or by name; at most PET_MAX.
function Model.ArrangePets(pets, byName)
  local out = {}
  for i, p in ipairs(pets or {}) do out[i] = p end
  table.sort(out, function(a, b)
    if byName and a.name ~= b.name then return a.name < b.name end
    return a.index < b.index
  end)
  for i = #out, Model.PET_MAX + 1, -1 do out[i] = nil end
  return out
end

-- The test raid stays while the settings window or the mover is open, and ends when both are closed.
function Model.TestKept(settingsShown, moverOn)
  return (settingsShown or moverOn) and true or false
end
