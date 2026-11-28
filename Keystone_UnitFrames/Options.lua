-- Keystone unit frames: the plugin object, the settings keys of each frame and cast bar, and the options with
-- their dependencies.
local _, U = ...
local Model = U.Model
local K = LibStub("Keystone-1.0")
local F = K.Format
Model.F = F
local P = K:NewPlugin("unit.frames")
P.title = "Unit Frames"
U.Plugin = P -- Auras.lua adds the aura rows
U.Shared = {} -- helpers and tables more than one of the plugin's files uses

-- Settings keys of each frame and cast bar.
local SHOW_KEY = { player = "showPlayer", target = "showTarget", targettarget = "showTargetTarget", focus = "showFocus",
  focustarget = "showFocusTarget", pet = "showPet" }
local CAST_KEY = { player = "castPlayer", target = "castTarget", focus = "castFocus" }
P.SHOW_KEY = SHOW_KEY

local function frameToggles()
  local list = {}
  for _, def in ipairs(Model.FRAMES) do
    list[#list + 1] = { key = SHOW_KEY[def.id], type = "toggle", label = def.title .. " frame", default = true,
      refresh = "frames", part = "frame", lead = true, frames = { def.id } }
  end
  return list
end

local function panelIds()
  local ids = {}
  for _, def in ipairs(Model.FRAMES) do
    ids[#ids + 1] = Model.PanelId(def.id)
    if def.cast then ids[#ids + 1] = Model.CastPanelId(def.id) end
    if def.big then ids[#ids + 1] = Model.AuraPanelId(def.id) end
  end
  ids[#ids + 1] = Model.PARTY_PANEL
  return ids
end

-- The places around a frame for its icons, picked on the 3x3 grid (K.Spots); the middle cell is the layout's own
-- place. A text's place on an aura icon: the same grid, its middle "middle".
local iconSpots = K.Spots({ value = "default", text = "The layout's own place" })
local AURA_TEXT_SPOTS = K.Spots("middle")
U.Shared.ICON_SPOTS = iconSpots

-- Dependencies a plain key test can't express: disabled(ctx, get, def) -> off, reason. get reads a setting as the
-- row's page shows it (the settings, a layout's values in the editor, or one frame's own settings: Style.lua hands
-- a frame's copy the frame, def); with no frame it reads the setting for all frames.
local function reader(ctx, get) return get or function(key) return ctx:Get(key) end end

-- Off while the look (the frame's, or the one all frames use) has no tiles: the Tiles-only settings.
local function tilesOnly(ctx, get)
  local look = Model.Look(reader(ctx, get)("look"))
  if not Model.LookPieces(look.value).tiles then return true, "set Look to Tiles first" end
  return false
end

-- Off while the look draws no portrait at all (Minimal).
local function noPortrait(ctx, get)
  local look = Model.Look(reader(ctx, get)("look"))
  if not Model.LookPieces(look.value, { big = true, portrait = true }).portrait then
    return true, look.text .. " has no portrait"
  end
  return false
end

-- The big dragon's size and place: off while the elite mark is.
local function noElite(ctx, get)
  if not reader(ctx, get)("eliteMark") then return true, "turn on Elite and rare mark first" end
  return false
end

-- Cast bar settings: off while no cast bar is on (for one frame: while its own is off; a frame without one is off).
local function noCastBar(ctx, get, def)
  local read = reader(ctx, get)
  if def then
    local key = CAST_KEY[def.id]
    if key and read(key) and read(SHOW_KEY[def.id]) then return false end
    return true, "turn on " .. (def.title or "this frame's") .. " cast bar first"
  end
  for id, key in pairs(CAST_KEY) do
    if read(key) and read(SHOW_KEY[id]) then return false end
  end
  return true, "turn on a cast bar first"
end

-- Aura settings. What each kind shows ("Buffs shown", "Debuffs shown") takes "Auras shown" until set, so with
-- both kinds Off the reason names whichever the player set.
local AURA_FRAME_KEYS = { "auraPlayer", "auraTarget", "auraFocus", "auraParty" }
local AURA_TITLE = { player = "Player auras", target = "Target auras", focus = "Focus auras" }
local function bothOff(read)
  if read("auraBuffs") ~= "off" or read("auraDebuffs") ~= "off" then return false end
  if read("auraFilter") == "off" then return true, "turn on Auras shown first" end
  return true, "turn on Buffs shown or Debuffs shown first"
end

-- Off while auras are on no frame (for one frame: while its own are off; P.AURA_KEY comes from Auras.lua).
local function framesOff(read, def)
  if def then
    local key = P.AURA_KEY and P.AURA_KEY[def.id]
    if key and read(key) then return false end
    return true, "turn on " .. (AURA_TITLE[def.id] or "this frame's auras") .. " first"
  end
  for _, key in ipairs(AURA_FRAME_KEYS) do
    if read(key) then return false end
  end
  return true, "turn on auras on a frame first"
end

-- The frame toggles: off while neither kind is shown.
local function noAuraKinds(ctx, get)
  return bothOff(reader(ctx, get))
end

-- What each kind shows: off while the frame shows no auras.
local function noAuraFrames(ctx, get, def)
  return framesOff(reader(ctx, get), def)
end

-- Settings of both kinds: off while the frame shows no auras or both kinds are Off.
local function noAuras(ctx, get, def)
  local read = reader(ctx, get)
  local off, why = framesOff(read, def)
  if off then return true, why end
  return bothOff(read)
end

-- Settings of one kind: off while it is Off too.
local function kindOff(key, label)
  return function(ctx, get, def)
    local read = reader(ctx, get)
    local off, why = framesOff(read, def)
    if off then return true, why end
    if read(key) == "off" then return true, "turn on " .. label .. " first" end
    return false
  end
end
local noBuffs, noDebuffs = kindOff("auraBuffs", "Buffs shown"), kindOff("auraDebuffs", "Debuffs shown")

-- Rows grow: off while every row shown sits above or below the frame, which decides it.
local function noAuraGrow(ctx, get, def)
  local read = reader(ctx, get)
  local off, why = noAuras(ctx, get, def)
  if off then return true, why end
  for _, k in ipairs({ { "auraBuffs", "auraBuffPlace" }, { "auraDebuffs", "auraDebuffPlace" } }) do
    local side = Model.AuraSpot(read(k[2]))
    if read(k[1]) ~= "off" and side ~= "above" and side ~= "below" then return false end
  end
  return true, "set Buffs place or Debuffs place to a side or Own panel first"
end

-- Icons fill: off while every row shown starts at a corner of the frame, which decides it.
local function noAuraFill(ctx, get, def)
  local read = reader(ctx, get)
  local off, why = noAuras(ctx, get, def)
  if off then return true, why end
  for _, k in ipairs({ { "auraBuffs", "auraBuffPlace" }, { "auraDebuffs", "auraDebuffPlace" } }) do
    local _, from = Model.AuraSpot(read(k[2]))
    if read(k[1]) ~= "off" and from == nil then return false end
  end
  return true, "set Buffs place or Debuffs place to a side or Own panel first"
end

-- The time left's own settings: off while it isn't shown.
local timeShown = { key = "auraTimeShown", isNot = "off", reason = "turn on Time left shown first" }

-- A value the setting takes until it is set (the setting for both kinds).
local function inheritFrom(key) return function() return P.ctx and P.ctx:Get(key) end end

-- The color the frames write values in until a text's color is picked: the theme's.
local function hudValue() return P.ctx and P.ctx:Theme():HudHex("value") end
local THEME_COLOR = { inherit = hudValue, inheritLabel = "the theme's value color" }

-- A text on the frames (K.Options.Text, ARCHITECTURE §7.9) whose every field a frame can have its own value for, in
-- a flat list ("Name text font", "Time left place"). The color takes the theme's value color until picked.
local function frameText(prefix, opts)
  opts.flat = true
  opts.common = opts.common or {}
  opts.common.own = true
  opts.over = opts.over or {}
  for _, field in ipairs(opts.fields) do
    local over = opts.over[field] or {}
    if field == "color" then for k, v in pairs(THEME_COLOR) do if over[k] == nil then over[k] = v end end end
    opts.over[field] = over
  end
  return K.Options.Text(prefix, opts)
end

-- The option list from pieces: plain lists of options and the text blocks' lists, in order.
local function join(...)
  local out = {}
  for i = 1, select("#", ...) do
    for _, o in ipairs((select(i, ...))) do out[#out + 1] = o end
  end
  return out
end

-- Sections follow the design language (DESIGN-LANGUAGE §9.1): Look, Content, the frames' own (Frames, Party, Cast
-- bars, Auras, Aura text, Indicators, Highlights), Visibility, Advanced. The order of declaration is the order on
-- the page and in each part of the frame editor.
--
-- Per-frame fields, declared here once and read by Model.OptionFacts and Model.EditorParts (the host ignores them;
-- sizes carry the same fields in Model.SIZE_OPTS):
--   own = true            a frame can have its own value: Style.lua makes a hidden "<scope>.<key>" copy, which
--                         "This frame" in the frame editor changes (P.OWN_KEYS)
--   restyle = true        a change re-applies the look to the frames it concerns (UnitFrames.lua): every frame, or
--                         for a frame's own copy that frame. An own option does so without saying; restyle = false
--                         would opt it out
--   refresh = "frames"    the route a change takes (P.routes, UnitFrames.lua): "frames" turns the frames, cast bars
--                         and aura panels on and off again; "auras" the aura rows' size, filters and style;
--                         "visibility" the panels' visibility rules; "range" the range fade; "layouts" the layouts
--   part = "health"       the frame editor's part that lists it (Model.EDITOR_PARTS); every own option has one
--   lead = true           listed first in its part: the part's main switch ("Target frame")
--   geometry = true       it shapes the Tiles frame: a layout switch in combat holds it until combat ends
--   frames = { "big" }    only these frames list it in the editor: a kind (big, party, small), a frame ("player")
--                         or a flag the frame has (cast, combo). Unset: every frame
--   partFrames = { buffs = { "big" } }   the same for one of its parts, in place of frames there
-- A hidden header with a key and a part heads the rows after it in that editor part only (the page has its own
-- section headers): the editor's parts gather rows from several sections.
-- Options shared by the party only (partyLayout and the rest) are not own: the party has one value.
-- Dependencies use the host's requires and disabled (Keystone/UI/Settings.lua); disabled also gets def (see reader
-- above). A frame's own copy depends on the same frame's settings: Style.lua points a requires at an own key to the
-- frame's copy of it, and hands disabled the frame.
P.options = join({
  K.Options.Header("Look"),
  { key = "look", part = "frame", geometry = true, type = "select", label = "Look", default = "tiles", values = Model.LOOKS,
    hint = "Tiles: boxes for name, bars, portrait and level; Blizzard uses the theme's frame where the game lacks its art",
    own = true, refresh = "auras" },
  { key = "editor", type = "execute", label = "Frame editor", buttonText = "Open the frame editor",
    hint = "each frame's parts, for all frames or one; layouts that switch by themselves; also /ks frames edit",
    func = function() P:OpenEditor() end },
  { key = "portrait", part = "portrait", geometry = true, type = "select", label = "Portrait", default = "2d",
    values = { { value = "2d", text = "Portrait" }, { value = "3d", text = "3D portrait" }, { value = "class", text = "Class icon" },
      { value = "off", text = "Off" } },
    hint = "player, target and focus; 3D: the moving model (the Blizzard look's round portrait stays a picture)",
    own = true, frames = { "big" },
    disabled = noPortrait },
  { key = "portraitSide", part = "portrait", type = "select", label = "Portrait side", default = "auto",
    values = { { value = "auto", text = "Automatic" }, { value = "left", text = "Left" }, { value = "right", text = "Right" } },
    hint = "Automatic: the target's on the right, the others' on the left",
    own = true, frames = { "big" } },
  { key = "sideColumn", part = "frame", geometry = true, type = "toggle", label = "Side column", default = true,
    hint = "faction, level and class in square tiles beside the portrait; off: they move onto the portrait and the name",
    own = true, frames = { "big", "party" },
    disabled = tilesOnly },
  { type = "group", label = "Health bar", children = {
    { key = "healthColor", part = "health", type = "select", label = "Health color", default = "class", values = Model.HEALTH_COLORS,
      hint = "Class color: players in their class color, creatures by reaction; Health left: green when full, red when low",
      own = true },
    { key = "healthCustom", part = "health", type = "color", label = "Custom health color", default = "3DB85C",
      own = true,
      requires = { key = "healthColor", is = "custom", reason = "set Health color to Custom first" } },
    { key = "lowHealth", part = "health", type = "toggle", label = "Low health color", default = false,
      hint = "below the threshold the health bar takes this color, whatever the health color",
      own = true },
    { key = "lowHealthAt", part = "health", type = "range", label = "Low health below", min = 5, max = 80, step = 5, default = 30,
      percent = true, own = true,
      requires = "lowHealth" },
    { key = "lowHealthColor", part = "health", type = "color", label = "Health color when low", default = "D92626",
      own = true,
      requires = "lowHealth" },
    -- Bar textures (texture values of kind statusbar, ARCHITECTURE §7.9): unset, the look's (P:Paint, Model.BarTexture).
    { key = "healthTexture", part = "health", type = "texture", kind = "statusbar", label = "Health bar texture",
      hint = "the damage trail, incoming heals and shields too; Theme default: the theme's, in Blizzard the game's",
      own = true },
  } },
  { type = "group", label = "Power bar", children = {
    { key = "powerColor", part = "power", type = "select", label = "Power color", default = "type", values = Model.POWER_COLOR_MODES,
      hint = "Power type: mana blue, rage red, energy yellow; Class color: players in their class color",
      own = true },
    { key = "powerCustom", part = "power", type = "color", label = "Custom power color", default = "3366E6",
      own = true,
      requires = { key = "powerColor", is = "custom", reason = "set Power color to Custom first" } },
    { key = "lowPower", part = "power", type = "toggle", label = "Low power color", default = false,
      hint = "below the threshold the power bar takes this color: out of mana soon",
      own = true },
    { key = "lowPowerAt", part = "power", type = "range", label = "Low power below", min = 5, max = 80, step = 5, default = 20,
      percent = true, own = true,
      requires = "lowPower" },
    { key = "lowPowerColor", part = "power", type = "color", label = "Power color when low", default = "8C3FBF",
      own = true,
      requires = "lowPower" },
    { key = "powerTexture", part = "power", type = "texture", kind = "statusbar", label = "Power bar texture",
      hint = "Theme default: the theme's bar texture, in Blizzard the game's",
      own = true },
  } },
  -- Behind both bars: in the editor's Health and Power parts alike.
  { key = "barTrack", part = { "health", "power" }, type = "select", label = "Bar background", default = "dark", values = Model.BAR_TRACKS,
    hint = "behind the health and power bars; Bar texture, dimmed: each bar's own texture in its color, faint",
    own = true },
  { key = "barTrackAlpha", part = { "health", "power" }, type = "range", label = "Bar background opacity", min = 0.05, max = 0.6,
    step = 0.05, default = 0.25,
    hint = "how strongly the dimmed bar shows behind the fill",
    own = true,
    requires = { key = "barTrack", is = "dimmed", reason = "set Bar background to Bar texture, dimmed first" } },
  K.Options.BackgroundOpacity({ own = true, part = "frame" }),
  -- Names and levels are always there: their text sits in Look. Their size is the frames' (Model.SIZE_OPTS:
  -- nameSize; each kind of frame has its own).
}, frameText("name", { label = "Name text", fields = { "font", "style", "color" }, part = "name",
    hints = { font = "names and levels; Blizzard and Tiles: the game's font until you pick one",
      color = "Blizzard writes names in gold until you pick a color" } }), {

  K.Options.Header("Content"),
  -- In the editor's Health and Power parts the texts and what else is drawn on a bar come under headers of their
  -- own (hidden here), after the bar's look.
  { key = "barHeadText", part = { "health", "power" }, type = "header", label = "Text", hidden = true },
  { key = "healthText", part = "health", type = "select", label = "Health text", default = "curpct", values = Model.HEALTH_PRESETS,
    hint = "small frames show the percent; party members the percent for the two wide ones",
    own = true },
  { key = "healthTemplate", part = "health", type = "text", label = "Custom health text", default = Model.TEMPLATE_DEFAULT, mono = true,
    hint = "{cur} {max} {percent} {missing} and any text; {missing} is a dash while the game hides the numbers",
    validate = function(v)
      local ok, msg = Model.ParseTemplate(v)
      return ok ~= nil, msg
    end,
    own = true,
    requires = { key = "healthText", is = "custom", reason = "set Health text to Custom first" } },
  { key = "powerText", part = "power", type = "select", label = "Power text", default = "current", values = Model.POWER_PRESETS,
    own = true },
  -- The value text's block after both texts it writes (its size is the frames', Model.SIZE_OPTS: valueSize).
}, frameText("value", { label = "Value text", fields = { "font", "style", "color" }, part = { "health", "power" },
    hints = { font = "health and power figures, the percent and the tapped tag" } }), {
  { key = "percent", part = "health", geometry = true, type = "select", label = "Percent", default = "column",
    values = { { value = "column", text = "Own column" }, { value = "inbar", text = "In the bar" }, { value = "off", text = "Off" } },
    hint = "Tiles: the health percent in a column beside the bars, or in the bar's text",
    own = true },
  { key = "columnText", part = "health", geometry = true, type = "select", label = "Column shows", default = "percent", values = Model.COLUMN_TEXTS,
    hint = "for health and power; power's Missing is blank while the game hides the numbers",
    own = true,
    requires = { key = "percent", is = "column", reason = "set Percent to Own column first" }, disabled = tilesOnly },
  { key = "nameFormat", part = "name", type = "select", label = "Name", default = "first", values = Model.NAME_FORMATS,
    hint = "WoW: Forever characters have a first name and a surname; creatures have one name",
    own = true },
  { key = "level", part = "level", geometry = true, type = "select", label = "Level", default = "beside",
    values = { { value = "beside", text = "In the side column" }, { value = "name", text = "On the name" }, { value = "off", text = "Off" } },
    hint = "in its difficulty color; + elite, R rare; only the level moves, faction and class keep their places",
    own = true, frames = { "big", "party" } },
  { key = "healthHeadOn", part = "health", type = "header", label = "On the health bar", hidden = true },
  { type = "group", label = "On the health bar", children = {
    { key = "trail", part = "health", type = "toggle", label = "Damage trail", default = true,
      hint = "a darker bar that follows lost health down; the health bar itself reacts at once",
      restyle = true },
    { key = "incomingHeals", part = "health", type = "toggle", label = "Incoming heals", default = true,
      hint = "heals being cast on the unit after its health; yours brighter, others' softer",
      restyle = true },
    { key = "absorbs", part = "health", type = "toggle", label = "Shields", default = true,
      hint = "damage absorbed by shields, after the incoming heals; a bright edge when they're bigger than the missing health",
      restyle = true },
    { key = "tappedTag", part = "health", type = "toggle", label = "Tapped tag", default = true,
      hint = "the word \"Tapped\" beside the gray, for a mob another player hit first",
      restyle = true },
  } },
  { key = "powerHeadOn", part = "power", frames = { "player" }, type = "header", label = "On the power bar", hidden = true },
  { key = "costPreview", part = "power", frames = { "player" }, type = "toggle", label = "Cost of your cast", default = true,
    hint = "a shadow on your power bar while you cast: what the spell will cost; cancelled, it flashes and goes" },
  { key = "costColor", part = "power", frames = { "player" }, type = "color", label = "Cost shadow color", default = "000000",
    requires = "costPreview" },
  { key = "costAlpha", part = "power", frames = { "player" }, type = "range", label = "Cost shadow opacity", min = 0.2, max = 1, step = 0.05, default = 0.75,
    hint = "a thin bright line marks where your power will end",
    requires = "costPreview" },

  K.Options.Header("Frames"),
  { type = "group", label = "Shown frames", children = frameToggles() },

  K.Options.Header("Party"),
  { key = "showParty", part = "frame", lead = true, frames = { "party" }, type = "toggle", label = "Party frames", default = true,
    hint = "up to four group members in one panel on the left; resize the panel in the mover for bigger frames",
    refresh = "frames" },
  { key = "frameHeadParty", part = "frame", type = "header", label = "Party", hidden = true, frames = { "party" } },
  { key = "partySelf", part = "frame", type = "toggle", label = "Yourself first", default = false, hint = "while you're in a group",
    frames = { "party" }, refresh = "frames",
    requires = "showParty" },
  { key = "partyTargets", part = "frame", type = "toggle", label = "Their targets", default = false,
    hint = "a small frame to the right of each member with what they target",
    frames = { "party" }, refresh = "frames",
    requires = "showParty" },
  { key = "partyPets", part = "frame", type = "toggle", label = "Their pets", default = false, hint = "a thin frame under each member with a pet",
    frames = { "party" }, refresh = "frames",
    requires = "showParty" },
  { key = "partyHideRaid", part = "frame", type = "toggle", label = "Hide in raid", default = true, hint = "works in combat too",
    frames = { "party" }, refresh = "frames",
    requires = "showParty" },
  { key = "partyLayout", part = "frame", type = "select", label = "Party layout", default = "vertical", values = Model.PARTY_LAYOUTS,
    hint = "the members share the panel's size; debuffs to the right (Vertical) or below (Horizontal)",
    frames = { "party" }, refresh = "frames",
    requires = "showParty" },
  { key = "partySpacing", part = "frame", type = "range", label = "Spacing", min = 0, max = 40, step = 1, default = 8,
    frames = { "party" }, refresh = "frames",
    requires = "showParty" },
  { key = "partyTest", type = "execute", label = "Test party", buttonText = "Test party",
    hint = "a made-up party until the settings window and the mover are both closed, or combat starts",
    func = function() P:ToggleTestParty() end },

  -- Only the frames with a cast bar (frames = { "cast" }) list these in the editor.
  K.Options.Header("Cast bars"),
  { type = "group", label = "On frames", children = {
    { key = "castPlayer", part = "cast", frames = { "player" }, type = "toggle", label = "Player cast bar", default = true, refresh = "frames",
      requires = SHOW_KEY.player },
    { key = "castTarget", part = "cast", frames = { "target" }, type = "toggle", label = "Target cast bar", default = true, refresh = "frames",
      requires = SHOW_KEY.target },
    { key = "castFocus", part = "cast", frames = { "focus" }, type = "toggle", label = "Focus cast bar", default = true, refresh = "frames",
      requires = SHOW_KEY.focus },
  } },
  { key = "castPlace", part = "cast", frames = { "cast" }, type = "select", label = "Cast bar place", default = "name",
    values = { { value = "name", text = "On the name" }, { value = "below", text = "Below the frame" },
               { value = "above", text = "Above the frame" }, { value = "panel", text = "Own panel" } },
    hint = "On the name: the spell icon and bar take the name's place while casting; Own panel: moved in the mover",
    own = true, refresh = "frames",
    disabled = noCastBar },
  { key = "castIcon", part = "cast", frames = { "cast" }, type = "toggle", label = "Spell icon", default = true,
    own = true,
    disabled = noCastBar },
  { key = "castTime", part = "cast", frames = { "cast" }, type = "toggle", label = "Time left", default = true,
    own = true,
    disabled = noCastBar },
  { key = "castColor", part = "cast", frames = { "cast" }, type = "color", label = "Casting color", theme = "color.accent",
    inheritLabel = "the theme's accent color", own = true,
    disabled = noCastBar },
  { key = "channelColor", part = "cast", frames = { "cast" }, type = "color", label = "Channelling color", theme = "color.info",
    inheritLabel = "the theme's info color", own = true,
    disabled = noCastBar },
  { key = "lockedColor", part = "cast", frames = { "cast" }, type = "color", label = "Can't be interrupted", theme = "color.textMuted",
    hint = "a cast you can't interrupt; a thin line along its bottom too",
    inheritLabel = "the theme's muted text color", own = true,
    disabled = noCastBar },
  { key = "castTexture", part = "cast", frames = { "cast" }, type = "texture", kind = "statusbar", label = "Cast bar texture",
    hint = "the cast bar's fill; Theme default: the theme's bar texture, in Blizzard the game's",
    own = true,
    disabled = noCastBar },
  { key = "castFX", part = "cast", frames = { "cast" }, type = "select", label = "Cast effects", default = "auto",
    values = { { value = "auto", text = "Full on yours" }, { value = "full", text = "Full" },
               { value = "subtle", text = "Subtle" }, { value = "off", text = "Off" } },
    hint = "Subtle: a spark on the bar's edge; Full: also a burst when a cast lands, a red flash when cut; Animations off: Subtle",
    own = true,
    disabled = noCastBar },
}, K.Options.Border("cast", { label = "Cast bar border", flat = true, fields = { "texture", "color", "alpha", "size" },
    part = "cast", disabled = noCastBar, common = { own = true, frames = { "cast" } },
    hints = { texture = "around the cast bar, in place of the look's own frame (unset); Off: none" } }), frameText("castText", { label = "Cast bar text", fields = { "font", "size", "style", "color" }, percent = true,
    part = "cast", disabled = noCastBar, common = { frames = { "cast" } },
    hints = { font = "the spell's name and the time left", size = "of the value text's size; never taller than the bar" } }), {

  -- What a new player needs, in this order: which frames, what is shown, size, place. Buffs and debuffs apart, and
  -- each frame on its own, in the frame editor (the per-kind settings are hidden here).
  K.Options.Header("Auras"),
  { type = "group", label = "On frames", children = {
    { key = "auraPlayer", part = { "buffs", "debuffs" }, frames = { "player" }, type = "toggle", label = "Player auras", default = false,
      hint = "Blizzard's buff list shows yours already", refresh = "frames",
      disabled = noAuraKinds },
    { key = "auraTarget", part = { "buffs", "debuffs" }, frames = { "target" }, type = "toggle", label = "Target auras", default = true,
      refresh = "frames",
      disabled = noAuraKinds },
    { key = "auraFocus", part = { "buffs", "debuffs" }, frames = { "focus" }, type = "toggle", label = "Focus auras", default = true,
      refresh = "frames",
      disabled = noAuraKinds },
    { key = "auraParty", part = "debuffs", frames = { "party" }, type = "toggle", label = "Party debuffs", default = true,
      hint = "a short row per member, those you can remove first",
      refresh = "frames",
      disabled = function(ctx, get)
        local read = reader(ctx, get)
        if read("auraDebuffs") ~= "off" then return false end
        return true, read("auraFilter") == "off" and "turn on Auras shown first" or "turn on Debuffs shown first"
      end },
  } },
  -- The party has debuffs only: its Debuffs part lists this, no Buffs part.
  { key = "auraFilter", part = { "buffs", "debuffs" }, frames = { "big", "party" }, partFrames = { buffs = { "big" } },
    type = "select", label = "Auras shown", default = "all", values = Model.AURA_FILTERS,
    hint = "Only yours: your buffs on friends, your debuffs on enemies; buffs and debuffs apart in the frame editor",
    refresh = "frames" },
  { key = "auraPartyDispel", part = "debuffs", frames = { "party" }, type = "toggle", label = "Party: those you can remove", default = false,
    hint = "only the debuffs you can remove", refresh = "auras",
    requires = "auraParty" },
  { key = "auraSize", type = "range", label = "Aura icon size", min = 14, max = 36, step = 1, default = 20,
    hint = "buffs and debuffs; apart, or for one frame, in the frame editor", refresh = "auras",
    disabled = noAuras },
  { key = "auraPlace", type = "select", widget = "spots", label = "Auras place", default = "tl", values = Model.AURA_PLACES,
    hint = "a corner: above or below the frame from there; a side: beside it; the middle: a panel of their own",
    refresh = "frames",
    disabled = noAuras },
  { key = "auraPerRow", type = "range", label = "Auras per row", min = 0, max = Model.AURA_PER_ROW_MAX, step = 1, default = 0,
    hint = "0: as many as fit the frame's width, half as many beside it or sharing a line", refresh = "auras",
    disabled = noAuras },
  { key = "auraRows", type = "range", label = "Aura rows", min = 1, max = Model.AURA_ROWS_MAX, step = 1, default = 1,
    hint = "of buffs and of debuffs: your own and the others' each fill up to this many", refresh = "auras",
    disabled = noAuras },
  -- Each kind's own, in the frame editor's Buffs and Debuffs parts (hidden here). Sizes, places, icons per row and
  -- rows take the setting for both kinds until set, so the four above still change every row nobody set apart.
  { key = "auraBuffs", part = "buffs", type = "select", label = "Buffs shown", values = Model.AURA_SHOWN.buffs,
    default = "all", inherit = inheritFrom("auraFilter"), follows = "auraFilter", inheritLabel = "same as Auras shown",
    hint = "Only yours: on friends; an enemy's buffs stay in full",
    hidden = true, own = true, restyle = false, frames = { "big" }, refresh = "frames",
    disabled = noAuraFrames },
  { key = "auraBuffSize", part = "buffs", type = "range", label = "Buff icon size", min = 14, max = 36, step = 1,
    default = 20, inherit = inheritFrom("auraSize"), follows = "auraSize", inheritLabel = "same as Aura icon size",
    hidden = true, own = true, restyle = false, frames = { "big" }, refresh = "auras",
    disabled = noBuffs },
  { key = "auraBuffPlace", part = "buffs", type = "select", widget = "spots", label = "Buffs place", values = Model.AURA_PLACES,
    default = "tl", inherit = inheritFrom("auraPlace"), follows = "auraPlace", inheritLabel = "same as Auras place",
    hint = "at the debuffs' place the first row sits next to the frame (debuffs first on enemies)",
    hidden = true, own = true, restyle = false, frames = { "big" }, refresh = "frames",
    disabled = noBuffs },
  { key = "auraBuffPerRow", part = "buffs", type = "range", label = "Buffs per row", min = 0, max = Model.AURA_PER_ROW_MAX, step = 1,
    default = 0, inherit = inheritFrom("auraPerRow"), follows = "auraPerRow", inheritLabel = "same as Auras per row",
    hint = "0: as many as fit the frame's width, half as many beside it or sharing a line",
    hidden = true, own = true, restyle = false, frames = { "big" }, refresh = "auras",
    disabled = noBuffs },
  { key = "auraBuffRows", part = "buffs", type = "range", label = "Buff rows", min = 1, max = Model.AURA_ROWS_MAX, step = 1,
    default = 1, inherit = inheritFrom("auraRows"), follows = "auraRows", inheritLabel = "same as Aura rows",
    hint = "your own and the others' each fill up to this many",
    hidden = true, own = true, restyle = false, frames = { "big" }, refresh = "auras",
    disabled = noBuffs },
  { key = "auraDebuffs", part = "debuffs", type = "select", label = "Debuffs shown", values = Model.AURA_SHOWN.debuffs,
    default = "all", inherit = inheritFrom("auraFilter"), follows = "auraFilter", inheritLabel = "same as Auras shown",
    hint = "Only yours: on enemies; Those you can remove: on friends; the others' stay in full",
    hidden = true, own = true, restyle = false, frames = { "big" }, refresh = "frames",
    disabled = noAuraFrames },
  { key = "auraDebuffSize", part = "debuffs", type = "range", label = "Debuff icon size", min = 14, max = 36, step = 1,
    default = 20, inherit = inheritFrom("auraSize"), follows = "auraSize", inheritLabel = "same as Aura icon size",
    hint = "the party's debuffs take the size for all frames",
    hidden = true, own = true, restyle = false, frames = { "big" }, refresh = "auras",
    disabled = noDebuffs },
  { key = "auraDebuffPlace", part = "debuffs", type = "select", widget = "spots", label = "Debuffs place", values = Model.AURA_PLACES,
    default = "tl", inherit = inheritFrom("auraPlace"), follows = "auraPlace", inheritLabel = "same as Auras place",
    hidden = true, own = true, restyle = false, frames = { "big" }, refresh = "frames",
    disabled = noDebuffs },
  { key = "auraDebuffPerRow", part = "debuffs", type = "range", label = "Debuffs per row", min = 0, max = Model.AURA_PER_ROW_MAX, step = 1,
    default = 0, inherit = inheritFrom("auraPerRow"), follows = "auraPerRow", inheritLabel = "same as Auras per row",
    hint = "0: as many as fit the frame's width, half as many beside it or sharing a line",
    hidden = true, own = true, restyle = false, frames = { "big" }, refresh = "auras",
    disabled = noDebuffs },
  { key = "auraDebuffRows", part = "debuffs", type = "range", label = "Debuff rows", min = 1, max = Model.AURA_ROWS_MAX, step = 1,
    default = 1, inherit = inheritFrom("auraRows"), follows = "auraRows", inheritLabel = "same as Aura rows",
    hint = "your own and the others' each fill up to this many",
    hidden = true, own = true, restyle = false, frames = { "big" }, refresh = "auras",
    disabled = noDebuffs },

  -- The texts on an icon: the time left and the stack count, each a text block (font, size, style, color, place on
  -- the icon). The header with a key heads them in the editor's Buffs and Debuffs parts (hidden here, where the
  -- section's own header does).
  K.Options.Header("Aura text"),
  { key = "auraHeadText", part = { "buffs", "debuffs" }, type = "header", label = "Aura text", hidden = true, frames = { "big" } },
  { key = "auraTimeShown", part = { "buffs", "debuffs" }, type = "select", label = "Time left shown", default = "always", values = Model.AURA_TIME_SHOWN,
    hint = "on the icon: hours, minutes, then seconds, with tenths in the last one",
    own = true, restyle = false, frames = { "big" }, refresh = "auras",
    disabled = noAuras },
}, frameText("auraTime", { label = "Time left", fields = { "font", "size", "style", "color", "place" }, percent = true,
    places = AURA_TEXT_SPOTS, defaults = { color = "FFFFFF", place = "t" },
    part = { "buffs", "debuffs" }, refresh = "auras", requires = timeShown, disabled = noAuras,
    common = { restyle = false, frames = { "big" } }, over = { font = { inheritLabel = "the theme's number font" } },
    hints = { size = "of the usual size, which grows with the icon", place = "on the icon" } }), {
  { key = "auraTimeWarn", part = { "buffs", "debuffs" }, type = "toggle", label = "Time left turns red", default = false,
    hint = "in the last " .. Model.AURA_TIME_WARN .. " seconds",
    own = true, restyle = false, frames = { "big" }, refresh = "auras",
    requires = timeShown, disabled = noAuras },
  { key = "auraStacks", part = { "buffs", "debuffs" }, type = "toggle", label = "Stack count", default = true,
    hint = "how many times an aura is stacked, on its icon",
    own = true, restyle = false, frames = { "big" }, refresh = "auras",
    disabled = noAuras },
}, frameText("auraStack", { label = "Stack count", fields = { "font", "size", "style", "color", "place" }, percent = true,
    places = AURA_TEXT_SPOTS, defaults = { color = "FFFFFF", place = "br" },
    part = { "buffs", "debuffs" }, refresh = "auras", requires = "auraStacks", disabled = noAuras,
    common = { restyle = false, frames = { "big" } }, over = { font = { inheritLabel = "the theme's number font" } },
    hints = { size = "of the usual size, which grows with the icon", place = "on the icon" } }), {

  K.Options.Header("Indicators"),
  { key = "classIcon", part = "class", geometry = true, type = "toggle", label = "Class icon", default = true,
    hint = "on players: under the level, or in the name tile",
    own = true },
  { key = "classIconPlace", part = "class", geometry = true, type = "select", widget = "spots", label = "Class icon place",
    default = "default", values = iconSpots,
    own = true,
    requires = "classIcon" },
  { key = "factionIcon", part = "faction", geometry = true, type = "select", label = "Faction icon", default = "always", values = Model.FACTION_MODES,
    hint = "Horde or Alliance, on players (player, target, focus)",
    own = true, frames = { "big" } },
  { key = "factionIconPlace", part = "faction", geometry = true, type = "select", widget = "spots", label = "Faction icon place",
    default = "default", values = iconSpots,
    own = true, frames = { "big" },
    requires = { key = "factionIcon", isNot = "off", reason = "turn on Faction icon first" } },
  { key = "eliteMark", part = "portrait", type = "toggle", label = "Elite and rare mark", default = true,
    hint = "gold for elites and world bosses, silver for rares, on the portrait; the Blizzard look: the game's own dragon",
    own = true, frames = { "target", "focus" } },
  { key = "eliteStyle", part = "portrait", type = "select", label = "Elite style", default = "big",
    values = { { value = "big", text = "Big dragon" }, { value = "small", text = "Small dragon" } },
    hint = "Big: the game's dragon around the portrait (Small when the portrait is off); Small: an edge and a small dragon",
    own = true, frames = { "target", "focus" },
    requires = "eliteMark" },
  { key = "eliteSize", part = "portrait", type = "range", label = "Big dragon size", min = 50, max = 200, step = 5, default = 100,
    hint = "of the size that fits the portrait", percent = true, own = true, frames = { "target", "focus" },
    requires = { key = "eliteStyle", is = "big", reason = "set Elite style to Big dragon first" }, disabled = noElite },
  { key = "eliteX", part = "portrait", type = "range", label = "Big dragon outward", min = -40, max = 40, step = 1, default = 0,
    hint = "pixels away from the bars (less: toward them); mirrored frames move the same way", own = true,
    frames = { "target", "focus" },
    requires = { key = "eliteStyle", is = "big", reason = "set Elite style to Big dragon first" }, disabled = noElite },
  { key = "eliteY", part = "portrait", type = "range", label = "Big dragon up", min = -40, max = 40, step = 1, default = 0,
    hint = "pixels up (less: down)", own = true, frames = { "target", "focus" },
    requires = { key = "eliteStyle", is = "big", reason = "set Elite style to Big dragon first" }, disabled = noElite },
  { key = "combatIcon", part = "state", type = "toggle", label = "Combat and resting icons", default = true, hint = "on the player frame",
    own = true, frames = { "player" } },
  { key = "combatIconPlace", part = "state", type = "select", widget = "spots", label = "Combat and resting icons place",
    default = "default", values = iconSpots,
    own = true, frames = { "player" },
    requires = "combatIcon" },
  { key = "roleIcon", part = "role", type = "toggle", label = "Role icon", default = true,
    hint = "tank, healer or damage, on party members and on you while in a group",
    own = true, frames = { "party", "player" } },
  { key = "roleIconPlace", part = "role", type = "select", widget = "spots", label = "Role icon place",
    default = "default", values = iconSpots,
    own = true, frames = { "party", "player" },
    requires = "roleIcon" },
  { key = "leaderIcon", part = "leader", type = "toggle", label = "Leader and assist", default = true,
    hint = "the group leader's crown; in a raid the assistants' mark too",
    own = true, frames = { "big", "party" } },
  { key = "leaderIconPlace", part = "leader", type = "select", widget = "spots", label = "Leader and assist place",
    default = "default", values = iconSpots,
    own = true, frames = { "big", "party" },
    requires = "leaderIcon" },
  { key = "raidMarker", part = "raid", type = "toggle", label = "Raid marker", default = true,
    hint = "skull, cross and the others",
    own = true },
  { key = "raidMarkerPlace", part = "raid", type = "select", widget = "spots", label = "Raid marker place",
    default = "default", values = iconSpots,
    own = true,
    requires = "raidMarker" },
  { key = "comboPoints", part = "combo", geometry = true, type = "toggle", label = "Combo points", default = true, hint = "above the target frame",
    own = true, frames = { "combo" } },
  { key = "comboPointsPlace", part = "combo", geometry = true, type = "select", widget = "spots", label = "Combo points place",
    default = "default", values = iconSpots,
    own = true, frames = { "combo" },
    requires = "comboPoints" },
  { key = "petHappiness", part = "frame", frames = { "pet" }, type = "toggle", label = "Pet happiness", default = true,
    hint = "on the pet frame",
    restyle = true,
    requires = SHOW_KEY.pet },

  -- The editor's frame part gathers rows from several sections: these hidden headers head them there.
  { key = "frameHeadLight", part = "frame", type = "header", label = "Highlights", hidden = true },
  K.Options.Header("Highlights"),
  { key = "combatGlow", part = "frame", frames = { "big" }, type = "toggle", label = "Combat glow", default = true,
    hint = "the frame's edge glows red while the unit is in combat (player, target, focus)",
    restyle = true },
  { key = "combatGlowShape", part = "frame", frames = { "big" }, type = "select", label = "Combat glow shape", default = "rounded", values = Model.GLOW_SHAPES,
    restyle = true,
    requires = "combatGlow" },
}, K.Options.HoverLight("hover", { part = "frame" }), {

  { key = "frameHeadShow", part = "frame", type = "header", label = "Visibility", hidden = true },
  K.Options.Header("Visibility"),
  K.Options.Visibility("show", { hint = "in combat a hidden frame turns invisible, its aura rows too, and hides when combat ends",
    refresh = "visibility", part = "frame" }),
  K.Options.IdleOpacity({ hint = "aura rows on a frame stay opaque", refresh = "visibility", part = "frame" }),
  { key = "rangeFade", part = "frame", type = "toggle", label = "Fade out of range", default = true,
    hint = "all but the player frame; about 40 yards for your group, 28 for everyone else",
    refresh = "range" },
  { key = "rangeAlpha", part = "frame", type = "range", label = "Out of range opacity", min = 0.1, max = 0.9, step = 0.05, default = 0.4,
    hint = "aura rows on a frame stay opaque", refresh = "range",
    requires = "rangeFade" },
  K.Options.Tooltip({ part = "frame" }),
  K.Options.TooltipCombat({ part = "frame" }),
  { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's frames", default = true,
    hint = "the ones Keystone shows, party frames included; they come back when this is off",
    refresh = "frames" },
  K.Options.ResetPosition(unpack(panelIds())),

  K.Options.Header("Advanced"),
  { key = "tappedColor", part = "health", type = "color", label = "Tapped color", default = "8C8C8C",
    restyle = true },
  { key = "frameHeadMore", part = "frame", type = "header", label = "Advanced", hidden = true },
  { key = "tileBand", part = "frame", type = "toggle", label = "Tiles: light band", default = true, hint = "a soft light across the top of each tile",
    own = true,
    disabled = tilesOnly },
  { key = "tileEdge", part = "frame", type = "color", label = "Tiles: border color", default = "8A8A8A",
    own = true,
    disabled = tilesOnly },
  -- "Advanced" starts collapsed (the host's rule for that label): the editor's Buffs and Debuffs parts head these
  -- with a header of their own (hidden here).
  { key = "auraHeadMore", part = { "buffs", "debuffs" }, type = "header", label = "Advanced", hidden = true, frames = { "big" } },
  { key = "auraBigMine", part = { "buffs", "debuffs" }, type = "toggle", label = "Yours bigger", default = true, hint = "your own auras first and bigger",
    own = true, restyle = false, frames = { "big" }, refresh = "auras",
    disabled = noAuras },
  { key = "auraBigBy", part = { "buffs", "debuffs" }, type = "range", label = "Yours bigger by", min = 10, max = 100, step = 10, default = 50,
    percent = true, hidden = true, own = true, restyle = false, frames = { "big" }, refresh = "auras",
    requires = "auraBigMine", disabled = noAuras },
  { key = "auraFill", part = { "buffs", "debuffs" }, type = "select", label = "Icons fill", default = "auto", values = Model.AURA_FILL,
    hint = "rows beside the frame or in their own panel; Automatic: a row left of the frame from the right",
    own = true, restyle = false, frames = { "big" }, refresh = "auras",
    disabled = noAuraFill },
  { key = "auraGrow", part = { "buffs", "debuffs" }, type = "select", label = "Aura rows grow", default = "auto", values = Model.AURA_GROW,
    hint = "rows beside the frame or in their own panel; Away from the frame: down beside it, up in a panel",
    own = true, restyle = false, frames = { "big" }, refresh = "auras",
    disabled = noAuraGrow },
  { key = "auraSwipe", part = { "buffs", "debuffs" }, type = "toggle", label = "Cooldown swipe", default = true, hint = "the icon darkens as the aura runs out",
    own = true, restyle = false, frames = { "big" }, refresh = "auras",
    disabled = noAuras },

  -- The layouts (LayoutModel.lua, Layouts.lua): made and changed in the frame editor (Editor.lua), never on this
  -- page. Each holds only what it changes from Default, the settings above. A stored table, replaced on each
  -- change (the host's data option), so import, export, Reset and Undo carry it like any setting.
  { key = "layouts", type = "data", hidden = true, refresh = "layouts",
    clean = function(v, check) return Model.CleanLayouts(v, check) end },
})

-- Which frames have their own value for a setting for all frames, as a note under its row (DESIGN-LANGUAGE §9.2):
-- "Target and Party have their own". In the frame editor a layout's own values count too: its store answers
-- Model.LAYOUT_ID_KEY with the layout's id (Layouts.lua).
local function ownNote(key)
  return function(ctx, get)
    if not ctx then return nil end
    local id = get and get(Model.LAYOUT_ID_KEY)
    local over = id and P.LayoutValues and P:LayoutValues(id) or nil
    local names = {}
    for _, scope in ipairs(Model.SCOPES) do
      local k = Model.OwnKey(scope, key)
      if (over and over[k] ~= nil) or ctx:GetStored(k) ~= nil then names[#names + 1] = Model.SCOPE_TITLE[scope] end
    end
    return Model.OwnersText(names)
  end
end
P.OwnNote = ownNote
local function addNotes(list)
  for _, o in ipairs(list) do
    if o.type == "group" then addNotes(o.children)
    elseif o.own and o.key and o.note == nil then o.note = ownNote(o.key) end
  end
end
addNotes(P.options)

U.Shared.SHOW_KEY = SHOW_KEY
U.Shared.CAST_KEY = CAST_KEY
