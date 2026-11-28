-- Keystone unit frames: the pure parts, so the offline specs can cover them (Keystone/tests/specs/UnitFrames*.lua):
-- here the frames and where they start, range, text presets, level text, colors and their rules, names, the cost of
-- a cast, frame styles and sizes, and the per-frame facts read off the option declarations. The aura rows' parts
-- are in AuraModel.lua, the looks' and the Tiles geometry in LookModel.lua, the party's in PartyModel.lua, the
-- layouts' in LayoutModel.lua. Model.F is the shared format module (K.Format), set by the plugin.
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
  { value = "missing", text = "Missing" },
  { value = "custom", text = "Custom" },
  { value = "off", text = "Off" },
}
Model.POWER_PRESETS = {
  { value = "current", text = "Current" },
  { value = "percent", text = "Percent" },
  { value = "both", text = "Current / max" },
  { value = "off", text = "Off" },
}

-- What the column beside the bars shows (Tiles, "Percent: Own column"), for the health and the power row alike.
Model.COLUMN_TEXTS = {
  { value = "percent", text = "Percent" },
  { value = "current", text = "Current" },
  { value = "max", text = "Maximum" },
  { value = "missing", text = "Missing" },
}
-- The column's width in value text sizes: the percent's four characters, or a number's five.
Model.COLUMN_WIDTH = { percent = 3.3, wide = 4.2 }


-- The combat glow's shape around the frame.
Model.GLOW_SHAPES = {
  { value = "rounded", text = "Rounded" },
  { value = "square", text = "Square" },
}

-- Health color choices. class: players in their class color, everything else by reaction (the raid frames' words).
Model.HEALTH_COLORS = {
  { value = "class", text = "Class color" },
  { value = "reaction", text = "Reaction" },
  { value = "gradient", text = "Health left" },
  { value = "theme", text = "Theme color" },
  { value = "custom", text = "Custom" },
}

-- Power color choices. type: mana blue, rage red, energy yellow.
Model.POWER_COLOR_MODES = {
  { value = "type", text = "Power type" },
  { value = "class", text = "Class color" },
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
-- missing: empty while full.
function Model.ValueText(preset, cur, maxV)
  local F = Model.F
  if preset == "off" then return "" end
  if not maxV or maxV <= 0 then
    if preset == "current" then return F.Short(cur or 0) end
    return F.MISSING
  end
  local pct = F.Percent(cur / maxV * 100)
  if preset == "percent" then return pct
  elseif preset == "current" then return F.Short(cur)
  elseif preset == "max" then return F.Short(maxV)
  elseif preset == "both" then return F.Short(cur) .. " / " .. F.Short(maxV)
  elseif preset == "missing" then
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
  if preset == "missing" then return "missing" end
  return nil
end

-- The health text in the bar, given where the percent goes. percent: the frame's Percent ("column", "inbar",
-- "off"); column: what its column shows when it has one (a COLUMN_TEXTS value), nil without a column. With the
-- percent in the column or off, the bar leaves it out of its own text.
function Model.BarPreset(preset, percent, column)
  if percent == "off" or column == "percent" then
    if preset == "curpct" then return column and "both" or "current" end
    if preset == "percent" then return "off" end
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

-- Dispel type colors (the game's DebuffTypeColor when it has one).
Model.DISPEL_COLORS = {
  Magic = { 0.2, 0.6, 1 }, Curse = { 0.6, 0, 1 }, Disease = { 0.6, 0.4, 0 }, Poison = { 0, 0.6, 0 },
  none = { 0.8, 0, 0 },
}
-- Power colors when the game's table is missing.
Model.POWER_COLORS = { MANA = { 0, 0, 1 }, RAGE = { 1, 0, 0 }, ENERGY = { 1, 1, 0 }, FOCUS = { 1, 0.5, 0.25 } }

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
-- look; the frame editor lists each in its part, right after the setting its after field names (a text's size in
-- its text block, after the font). The texts' sizes are capped by the frame (the Tiles' boxes hold them), so their
-- range is their own, not the text block's.
-- The bar heights don't apply where Blizzard's art draws the frame: its art keeps its own proportions.
local function blizzardHeights(ctx, get)
  local look = (get and get("look")) or (ctx and ctx.Get and ctx:Get("look"))
  if look == "blizzard" then return true, "Blizzard's art sets its bar heights" end
  return false
end
Model.SIZE_OPTS = {
  { key = "width", part = "frame", after = "look", label = "Bars width", min = 70, max = 320, step = 1, hint = "or drag the frame's right edge in the frame editor",
    restyle = true },
  { key = "hpH", part = "health", after = "barTrackAlpha", label = "Health height", min = 6, max = 40, step = 1, restyle = true,
    disabled = blizzardHeights },
  { key = "ppH", part = "power", after = "barTrackAlpha", label = "Power height", min = 0, max = 20, step = 1, hint = "0 hides the power bar; 2 or 3: a thin line",
    restyle = true, disabled = blizzardHeights },
  { key = "nameSize", part = "name", after = "nameFont", label = "Name text size", min = 8, max = 18, step = 1, hint = "up to 18: the name's box holds no more",
    restyle = true },
  { key = "valueSize", part = { "health", "power" }, after = "valueFont", label = "Value text size", min = 8, max = 16, step = 1, hint = "up to 16: the bars hold no more",
    restyle = true },
  { key = "iconSize", part = "frame", after = "width", label = "Icon size", min = 10, max = 32, step = 1,
    hint = "the class, faction, role, leader and raid marker icons and the combat icon; combo points follow it",
    restyle = true },
  { key = "castH", part = "cast", after = "castPlace", label = "Cast bar height", min = 8, max = 26, step = 1, hint = "below or above the frame",
    restyle = true, frames = { "cast" } },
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
-- Each scope's name, as the editor's frame list and the settings' notes say it.
Model.SCOPE_TITLE = { player = "Player", target = "Target", focus = "Focus", targettarget = "Target of target",
  focustarget = "Focus target", pet = "Pet", party = "Party" }

-- The note under a setting for all frames that some frames have their own value for (DESIGN-LANGUAGE §9.2):
-- "Target has its own", "Target and Party have their own", "Player, Target and Party have their own". names: the
-- frames' names in order; nil when there are none.
function Model.OwnersText(names)
  local n = #names
  if n == 0 then return nil end
  if n == 1 then return names[1] .. " has its own" end
  return table.concat(names, ", ", 1, n - 1) .. " and " .. names[n] .. " have their own"
end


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
-- base option's fields. Other hidden options count: they are the ones only the frame editor shows.
local function eachOption(lists, fn)
  local function walk(list)
    for _, o in ipairs(list) do
      if o.type == "group" then walk(o.children) elseif o.key and not o.copy then fn(o) end
    end
  end
  for _, list in ipairs(lists) do walk(list) end
end

-- Whether a frames field lets a frame list an option in the editor: a kind (big, party, small), a frame ("player")
-- or a flag the frame has (cast, combo). nil: every frame. def: the frame (the party: a member), scope: its
-- settings scope.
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

-- What an option's refresh field may name: the plugin's routes (P.routes, UnitFrames.lua).
Model.REFRESH = { frames = true, auras = true, visibility = true, range = true, layouts = true }

-- Declaration mistakes the derivation can't see by itself: a refresh no route does, and an own option no frame
-- lists (its frames field rules every frame out). frames: { { def, scope }, ... }. Returns a list of messages,
-- empty when all is well. The editor's parts are checked by Model.PartProblems (LayoutModel.lua).
function Model.OptionProblems(lists, frames)
  local problems = {}
  eachOption(lists, function(o)
    if o.refresh and not Model.REFRESH[o.refresh] then
      problems[#problems + 1] = o.key .. ": no refresh " .. tostring(o.refresh)
    end
    if o.own then
      local listed = false
      for _, f in ipairs(frames) do
        if Model.ForFrame(o.frames, f[1], f[2]) then listed = true end
      end
      if not listed then problems[#problems + 1] = o.key .. ": own, but no frame lists it" end
    end
  end)
  return problems
end
