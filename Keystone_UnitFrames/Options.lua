-- Keystone unit frames: the plugin object, the settings keys of each frame and cast bar, the options with
-- their dependencies, and the settings moved from older versions.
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
    list[#list + 1] = { key = SHOW_KEY[def.id], type = "toggle", label = def.title, default = true }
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

-- Dependencies a plain key test can't express: disabled(ctx, get, def) -> off, reason (see the fields below). get
-- reads a setting as the row's frame sees it, def is that frame; on the settings page and under "All frames"
-- there is neither, and get reads the setting for all frames.
local function reader(ctx, get) return get or function(key) return ctx:Get(key) end end

-- Off while the look (the frame's, or the one all frames use) has no tiles: the Tiles-only settings.
local function tilesOnly(ctx, get)
  local look = Model.Look(reader(ctx, get)("look"))
  if not Model.LookPieces(look.value).tiles then return true, look.text .. " has no tiles" end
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

-- Cast bar settings: off while no cast bar is on (for one frame: while its own is off; a frame without one is off).
local function noCastBar(ctx, get, def)
  local read = reader(ctx, get)
  if def then
    local key = CAST_KEY[def.id]
    if key and read(key) and read(SHOW_KEY[def.id]) then return false end
    return true, "turn on this frame's cast bar first"
  end
  for id, key in pairs(CAST_KEY) do
    if read(key) and read(SHOW_KEY[id]) then return false end
  end
  return true, "turn on a cast bar first"
end

-- Aura settings: off while auras are off (Show) or on no frame.
local AURAS_SHOWN = { key = "auraFilter", isNot = "off", reason = "Show is Off" }
local function noAuras(ctx, get)
  local read = reader(ctx, get)
  if read("auraFilter") == "off" then return true, AURAS_SHOWN.reason end
  for _, key in ipairs({ "auraPlayer", "auraTarget", "auraFocus", "auraParty" }) do
    if read(key) then return false end
  end
  return true, "turn on auras on a frame first"
end

-- Sections follow the design language: Look, Content, the frames' own (Frames, Party, Cast bars, Auras,
-- Indicators), Visibility, Advanced.
--
-- Per-frame fields, declared here once and read by Model.OptionFacts and Model.FrameTabs (the host ignores them;
-- sizes carry the same fields in Model.SIZE_OPTS):
--   own = true            a frame can have its own value: Style.lua makes a hidden "<scope>.<key>" copy, which
--                         "This frame" in the frame settings panel changes (P.OWN_KEYS)
--   restyle = true        a change re-applies the look to every frame (P:OnSettingChanged). An own option does so
--                         without saying; restyle = false would opt it out
--   tab = { icons = 5 }   the frame settings panel lists it on that tab (Model.FRAME_TABS), at that place;
--                         { look = "gallery" }: the tab draws it itself (the Look tab's gallery), not as a row
--   frames = { "big" }    only the panels of these frames list it: a kind (big, party, small), a frame ("player")
--                         or a flag the frame has (cast, combo). Unset: every frame
-- Options shared by the party only (partyLayout and the rest) are not own: the party has one panel and one value.
-- Dependencies use the host's requires and disabled (Keystone/UI/Settings.lua); disabled also gets get and def (see
-- reader above). A frame's own copy depends on the same frame's settings: Style.lua points a requires at an own
-- key to the frame's copy of it, and hands disabled the frame.
P.options = {
  K.Options.Header("Look"),
  { key = "look", type = "select", label = "Look", default = "tiles", values = Model.LOOKS,
    hint = "every frame, cast bar and aura edge; Tiles: separate boxes for name, bars, portrait and level. Blizzard art the game lacks falls back to the theme",
    own = true, tab = { look = "gallery" } },
  { key = "customize", type = "execute", label = "Each frame", buttonText = "Customize in the mover",
    hint = "sizes, layout, icons and cast bar for every frame, or one frame on its own: click a frame in the mover",
    func = function() P:OpenMover() end },
  { key = "portrait", type = "select", label = "Portrait", default = "2d",
    values = { { value = "2d", text = "Portrait" }, { value = "class", text = "Class icon" }, { value = "off", text = "None" } },
    hint = "player, target and focus",
    own = true, tab = { look = 1 }, frames = { "big" },
    disabled = noPortrait },
  { key = "portraitSide", type = "select", label = "Portrait side", default = "auto",
    values = { { value = "auto", text = "Automatic" }, { value = "left", text = "Left" }, { value = "right", text = "Right" } },
    hint = "automatic: the target's on the right, the others' on the left",
    own = true, tab = { layout = 1 }, frames = { "big" } },
  { key = "healthColor", type = "select", label = "Health color", default = "class", values = Model.HEALTH_COLORS,
    hint = "class: players in their class color, creatures by reaction (hostile red, neutral yellow, friendly green); health left: green when full, yellow at half, red when low",
    own = true, tab = { colors = 1 } },
  { key = "healthCustom", type = "color", label = "Custom health color", default = "3DB85C",
    own = true, tab = { colors = 2 },
    requires = { key = "healthColor", is = "custom", reason = "set Health color to Custom first" } },
  { key = "lowHealth", type = "toggle", label = "Low health color", default = false,
    hint = "below the threshold the health bar turns this color, whatever the health color",
    own = true, tab = { colors = 3 } },
  { key = "lowHealthAt", type = "range", label = "Low health below (%)", min = 5, max = 80, step = 5, default = 30,
    own = true, tab = { colors = 4 },
    requires = "lowHealth" },
  { key = "lowHealthColor", type = "color", label = "Low health color", default = "D92626",
    own = true, tab = { colors = 5 },
    requires = "lowHealth" },
  { key = "powerColor", type = "select", label = "Power color", default = "type", values = Model.POWER_COLOR_MODES,
    hint = "power type: mana blue, rage red, energy yellow; class: players in their class color",
    own = true, tab = { colors = 6 } },
  { key = "powerCustom", type = "color", label = "Custom power color", default = "3366E6",
    own = true, tab = { colors = 7 },
    requires = { key = "powerColor", is = "custom", reason = "set Power color to Custom first" } },
  { key = "lowPower", type = "toggle", label = "Low power color", default = false,
    hint = "below the threshold the power bar turns this color (out of mana soon)",
    own = true, tab = { colors = 8 } },
  { key = "lowPowerAt", type = "range", label = "Low power below (%)", min = 5, max = 80, step = 5, default = 20,
    own = true, tab = { colors = 9 },
    requires = "lowPower" },
  { key = "lowPowerColor", type = "color", label = "Low power color", default = "8C3FBF",
    own = true, tab = { colors = 10 },
    requires = "lowPower" },
  { key = "trail", type = "toggle", label = "Damage trail", default = true,
    hint = "a darker bar that follows lost health down; the health bar itself reacts at once",
    restyle = true },
  K.Options.BackgroundOpacity({ own = true, tab = { look = 2 } }),

  K.Options.Header("Content"),
  { key = "healthText", type = "select", label = "Health text", default = "curpct", values = Model.HEALTH_PRESETS,
    hint = "small frames show the percent; party members the percent instead of the two wide ones; Custom: your template under Advanced",
    own = true, tab = { text = 3 } },
  { key = "nameFormat", type = "select", label = "Name", default = "first", values = Model.NAME_FORMATS,
    hint = "WoW: Forever characters have a first name and a surname; creatures have one name",
    own = true, tab = { text = 1 } },
  { key = "textStyle", type = "select", label = "Text style", default = "keystone",
    values = function()
      local list = { { value = "keystone", text = "Keystone's (Appearance)" } }
      for _, it in ipairs(K:TextStyles()) do list[#list + 1] = it end
      return list
    end,
    hint = "outline, shadow or both on names, values and cast bars; Keystone's: the Text style on the Appearance tab",
    own = true, tab = { text = 2 } },
  { key = "percent", type = "select", label = "Percent", default = "column",
    values = { { value = "column", text = "Own column" }, { value = "inbar", text = "In the bar" }, { value = "off", text = "Off" } },
    hint = "Tiles: the health percent in a column beside the bars, or in the bar's text",
    own = true, tab = { layout = 4 } },
  { key = "powerText", type = "select", label = "Power text", default = "current", values = Model.POWER_PRESETS,
    own = true, tab = { text = 5 } },
  { key = "sideColumn", type = "toggle", label = "Side column", default = true,
    hint = "faction, level and class in square tiles beside the portrait. Off: the faction goes to the portrait's corner, the class into the name, the level onto the name",
    own = true, tab = { layout = 2 }, frames = { "big", "party" },
    disabled = tilesOnly },
  { key = "level", type = "select", label = "Level", default = "beside",
    values = { { value = "beside", text = "In the side column" }, { value = "name", text = "On the name" }, { value = "off", text = "Off" } },
    hint = "in its difficulty color; + elite, R rare. Only the level moves: faction and class keep their places",
    own = true, tab = { layout = 3 }, frames = { "big", "party" } },
  { key = "incomingHeals", type = "toggle", label = "Incoming heals", default = true,
    hint = "heals being cast on the unit, after its health: yours brighter, others' softer",
    restyle = true },
  { key = "costPreview", type = "toggle", label = "Cost of your cast", default = true,
    hint = "while you cast, a shadow on your power bar shows what the spell will cost; cancelled, it flashes and the power comes back (instant abilities have nothing to show)" },
  { key = "costColor", type = "color", label = "Cost shadow color", default = "000000",
    requires = "costPreview" },
  { key = "costAlpha", type = "range", label = "Cost shadow opacity", min = 0.2, max = 1, step = 0.05, default = 0.75,
    hint = "a thin bright line marks where your power will end",
    requires = "costPreview" },
  { key = "absorbs", type = "toggle", label = "Shields", default = true,
    hint = "damage absorbed by shields (Power Word: Shield, Ice Barrier) after the health; a bright edge when they're bigger than the missing health",
    restyle = true },
  { key = "tappedTag", type = "toggle", label = "Tapped tag", default = true,
    hint = "the word \"Tapped\" next to the gray, for a mob another player hit first",
    restyle = true },

  K.Options.Header("Frames"),
  { type = "group", label = "Shown frames", children = frameToggles() },

  K.Options.Header("Party"),
  { key = "showParty", type = "toggle", label = "Party frames", default = true,
    hint = "up to four group members, in one panel on the left; resize the panel in the mover for bigger frames" },
  { key = "partySelf", type = "toggle", label = "Show yourself", default = false, hint = "first, while you're in a group",
    tab = { layout = 7 }, frames = { "party" },
    requires = "showParty" },
  { key = "partyTargets", type = "toggle", label = "Their targets", default = false,
    hint = "a small frame to the right of each member with what they target",
    tab = { layout = 8 }, frames = { "party" },
    requires = "showParty" },
  { key = "partyPets", type = "toggle", label = "Their pets", default = false, hint = "a thin frame under each member with a pet",
    tab = { layout = 9 }, frames = { "party" },
    requires = "showParty" },
  { key = "partyHideRaid", type = "toggle", label = "Hide in raid", default = true, hint = "works in combat too",
    tab = { layout = 10 }, frames = { "party" },
    requires = "showParty" },
  { key = "partyLayout", type = "select", label = "Layout", default = "vertical", values = Model.PARTY_LAYOUTS,
    hint = "the members share the panel's size; debuffs sit to the right (vertical) or below (horizontal)",
    tab = { layout = 5 }, frames = { "party" },
    requires = "showParty" },
  { key = "partySpacing", type = "range", label = "Spacing", min = 0, max = 40, step = 1, default = 8,
    tab = { layout = 6 }, frames = { "party" },
    requires = "showParty" },
  { key = "partyTest", type = "execute", label = "Test party", buttonText = "Test party",
    hint = "shows a made-up party on the party frames; press again to stop (stops by itself in combat)",
    func = function() P:ToggleTestParty() end },

  K.Options.Header("Cast bars"),
  { key = "castPlayer", type = "toggle", label = "Player", default = true,
    requires = { key = SHOW_KEY.player, reason = "turn on the Player frame first" } },
  { key = "castTarget", type = "toggle", label = "Target", default = true,
    requires = { key = SHOW_KEY.target, reason = "turn on the Target frame first" } },
  { key = "castFocus", type = "toggle", label = "Focus", default = true,
    requires = { key = SHOW_KEY.focus, reason = "turn on the Focus frame first" } },
  { key = "castPos", type = "select", label = "Position", default = "name",
    values = { { value = "name", text = "On the name" }, { value = "below", text = "Below the frame" },
               { value = "above", text = "Above the frame" }, { value = "panel", text = "Own panel" } },
    hint = "on the name: while casting, the spell icon and bar take the name's place. Own panel: moved on its own in the mover",
    own = true, tab = { cast = 1 },
    disabled = noCastBar },
  { key = "castIcon", type = "toggle", label = "Spell icon", default = true,
    own = true, tab = { cast = 2 },
    disabled = noCastBar },
  { key = "castColor", type = "color", label = "Casting color", theme = "color.accent",
    own = true, tab = { cast = 5 },
    disabled = noCastBar },
  { key = "channelColor", type = "color", label = "Channelling color", theme = "color.info",
    own = true, tab = { cast = 6 },
    disabled = noCastBar },
  { key = "lockedColor", type = "color", label = "Can't be interrupted", theme = "color.textMuted",
    hint = "a cast you can't interrupt; a thin line along its bottom too",
    own = true, tab = { cast = 7 },
    disabled = noCastBar },
  { key = "castTime", type = "toggle", label = "Time left", default = true,
    own = true, tab = { cast = 3 },
    disabled = noCastBar },

  K.Options.Header("Auras"),
  { key = "auraFilter", type = "select", label = "Show", default = "all", values = Model.AURA_FILTERS,
    hint = "only yours: your buffs on friends and your debuffs on enemies, the other kind in full" },
  { type = "group", label = "On frames", children = {
    { key = "auraPlayer", type = "toggle", label = "Player", default = false, hint = "Blizzard's buff list shows yours already",
    requires = AURAS_SHOWN },
    { key = "auraTarget", type = "toggle", label = "Target", default = true,
    requires = AURAS_SHOWN },
    { key = "auraFocus", type = "toggle", label = "Focus", default = true,
    requires = AURAS_SHOWN },
    { key = "auraParty", type = "toggle", label = "Party", default = true,
      hint = "a short debuff row per member, the ones you can remove first",
    requires = AURAS_SHOWN },
  } },
  { key = "auraPartyDispel", type = "toggle", label = "Party: only dispellable", default = false,
    hint = "only debuffs you can remove",
    requires = "auraParty" },
  { key = "auraSize", type = "range", label = "Icon size", min = 14, max = 36, step = 1, default = 20,
    hint = "resize the aura panel in the mover for more or fewer icons",
    disabled = noAuras },
  { key = "auraBigMine", type = "toggle", label = "Yours bigger", default = true,
    disabled = noAuras },
  { key = "auraCountdown", type = "toggle", label = "Time left", default = true, hint = "in the last minute",
    disabled = noAuras },
  { key = "auraSwipe", type = "toggle", label = "Cooldown swipe", default = true,
    disabled = noAuras },

  K.Options.Header("Indicators"),
  { key = "classIcon", type = "toggle", label = "Class icon", default = true, hint = "on players: under the level, or in the name tile",
    own = true, tab = { icons = 1 } },
  { key = "posClass", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 2 },
    requires = "classIcon" },
  { key = "combatGlow", type = "toggle", label = "Combat glow", default = true,
    hint = "the frame's edge glows red while the unit is in combat (player, target, focus)",
    restyle = true },
  { key = "combatIcon", type = "toggle", label = "Combat and resting icons", default = true, hint = "on the player frame",
    own = true, tab = { icons = 5 }, frames = { "player" } },
  { key = "posState", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 6 }, frames = { "player" },
    requires = "combatIcon" },
  { key = "factionIcon", type = "select", label = "Faction icon", default = "always", values = Model.FACTION_MODES,
    hint = "Horde or Alliance, on players (player, target, focus)",
    own = true, tab = { icons = 3 }, frames = { "big" } },
  { key = "posFaction", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 4 }, frames = { "big" },
    requires = { key = "factionIcon", isNot = "off", reason = "set Faction icon to show first" } },
  { key = "roleIcon", type = "toggle", label = "Group role", default = true,
    hint = "tank, healer or damage, on party members and on you while in a group: in the name, at its right end",
    own = true, tab = { icons = 7 }, frames = { "party", "player" } },
  { key = "posRole", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 8 }, frames = { "party", "player" },
    requires = "roleIcon" },
  { key = "leaderIcon", type = "toggle", label = "Group leader", default = true,
    own = true, tab = { icons = 9 }, frames = { "big", "party" } },
  { key = "posLeader", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 10 }, frames = { "big", "party" },
    requires = "leaderIcon" },
  { key = "raidIcon", type = "toggle", label = "Raid marker", default = true,
    own = true, tab = { icons = 11 } },
  { key = "posRaid", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 12 },
    requires = "raidIcon" },
  { key = "comboPoints", type = "toggle", label = "Combo points", default = true, hint = "above the target frame",
    own = true, tab = { icons = 13 }, frames = { "combo" } },
  { key = "posCombo", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 14 }, frames = { "combo" },
    requires = "comboPoints" },
  { key = "petHappiness", type = "toggle", label = "Pet happiness", default = true, hint = "on the pet frame",
    restyle = true,
    requires = { key = SHOW_KEY.pet, reason = "turn on the Pet frame first" } },

  K.Options.Header("Visibility"),
  K.Options.Tooltip(),
  { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's frames", default = true,
    hint = "the ones Keystone shows, party frames included; they come back when turned off" },
  K.Options.Visibility("show", { hint = "in combat a hidden frame turns invisible and hides when combat ends" }),
  { key = "rangeFade", type = "toggle", label = "Fade out of range", default = true,
    hint = "target, focus, their targets, the pet and party members; about 40 yards for your group, 28 for everyone else" },
  K.Options.IdleOpacity(),
  K.Options.ResetPosition(unpack(panelIds())),

  K.Options.Header("Advanced"),
  { key = "tappedColor", type = "color", label = "Tapped color", default = "8C8C8C",
    restyle = true },
  { key = "tileBand", type = "toggle", label = "Tiles: light band", default = true, hint = "a soft light across the top of each tile",
    own = true, tab = { look = 3 },
    disabled = tilesOnly },
  { key = "tileEdge", type = "color", label = "Tiles: border color", default = "8A8A8A",
    own = true, tab = { look = 4 },
    disabled = tilesOnly },
  { key = "healthTemplate", type = "text", label = "Custom health text", default = Model.TEMPLATE_DEFAULT, mono = true,
    hint = "{cur} {max} {percent} {missing} and any text; {missing} shows a dash when the game hides the numbers",
    validate = function(v)
      local ok, msg = Model.ParseTemplate(v)
      return ok ~= nil, msg
    end,
    own = true, tab = { text = 4 },
    requires = { key = "healthText", is = "custom", reason = "set Health text to Custom first" } },
  { key = "rangeAlpha", type = "range", label = "Out of range opacity", min = 0.1, max = 0.9, step = 0.05, default = 0.45,
    requires = "rangeFade" },
  { key = "auraGrow", type = "select", label = "Aura rows grow", default = "up",
    values = { { value = "up", text = "Up" }, { value = "down", text = "Down" } },
    hint = "away from the frame: up when the auras sit above it, down when below",
    disabled = noAuras },
}

-- Settings replaced by newer ones: the two color toggles became one Health color setting, and "Smooth bars"
-- became the damage trail (the health bar itself always reacts at once). Moved once, on enable (ctx:MoveStored:
-- a key that has a value already keeps it).
local MOVED = {
  classColors = function(v, stored) return { healthColor = Model.MigrateHealthColor(v, stored("reactionColors")) } end,
  reactionColors = function(v, stored) return { healthColor = Model.MigrateHealthColor(stored("classColors"), v) } end,
  smooth = "trail",
  showLevel = function(v) if v == false then return { level = "off" } end end,
  -- The one font size became the name and value sizes of each kind of frame.
  fontSize = function(v)
    local f = tonumber(v)
    if not f then return nil end
    local sizes = {}
    for kind, d in pairs({ big = 0, party = 0, small = 1 }) do
      sizes[Model.KindKey(kind, "nameSize")] = f - d
      sizes[Model.KindKey(kind, "valueSize")] = f - 1 - d
    end
    return sizes
  end,
}

function P:MigrateSettings(ctx) ctx:MoveStored(MOVED) end

U.Shared.SHOW_KEY = SHOW_KEY
U.Shared.CAST_KEY = CAST_KEY
