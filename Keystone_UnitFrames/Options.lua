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
    list[#list + 1] = { key = SHOW_KEY[def.id], type = "toggle", label = def.title, default = true, refresh = "frames" }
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

-- Aura settings. What each kind shows ("Buffs shown", "Debuffs shown") takes "Auras shown" until set, so with
-- both kinds Off the reason names whichever the player set.
local AURA_FRAME_KEYS = { "auraPlayer", "auraTarget", "auraFocus", "auraParty" }
local function bothOff(read)
  if read("auraBuffs") ~= "off" or read("auraDebuffs") ~= "off" then return false end
  if read("auraFilter") == "off" then return true, "Auras shown is Off" end
  return true, "Buffs shown and Debuffs shown are Off"
end

-- Off while auras are on no frame (for one frame: while its own are off; P.AURA_KEY comes from Auras.lua).
local function framesOff(read, def)
  if def then
    local key = P.AURA_KEY and P.AURA_KEY[def.id]
    if key and read(key) then return false end
    return true, "turn on this frame under Auras on the settings page first"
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
    if read(key) == "off" then return true, label .. " shown is Off" end
    return false
  end
end
local noBuffs, noDebuffs = kindOff("auraBuffs", "Buffs"), kindOff("auraDebuffs", "Debuffs")

-- Rows grow: off while every row shown sits above or below the frame, which decides it.
local function noAuraGrow(ctx, get, def)
  local read = reader(ctx, get)
  local off, why = noAuras(ctx, get, def)
  if off then return true, why end
  for _, k in ipairs({ { "auraBuffs", "auraBuffPlace" }, { "auraDebuffs", "auraDebuffPlace" } }) do
    local side = Model.AuraSpot(read(k[2]))
    if read(k[1]) ~= "off" and side ~= "above" and side ~= "below" then return false end
  end
  return true, "rows above or below the frame grow away from it"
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
  return true, "rows above or below the frame start at the corner picked"
end

-- The time left's own settings: off while it isn't shown.
local timeShown = { key = "auraTimeShown", isNot = "off", reason = "Time left shown is Off" }

-- A value the setting takes until it is set (the setting for both kinds).
local function inheritFrom(key) return function() return P.ctx and P.ctx:Get(key) end end

-- Sections follow the design language: Look, Content, the frames' own (Frames, Party, Cast bars, Auras,
-- Indicators), Visibility, Advanced.
--
-- Per-frame fields, declared here once and read by Model.OptionFacts and Model.FrameTabs (the host ignores them;
-- sizes carry the same fields in Model.SIZE_OPTS):
--   own = true            a frame can have its own value: Style.lua makes a hidden "<scope>.<key>" copy, which
--                         "This frame" in the frame settings panel changes (P.OWN_KEYS)
--   restyle = true        a change re-applies the look to the frames it concerns (P:OnSettingChanged): every
--                         frame, or for a frame's own copy that frame. An own option does so without saying;
--                         restyle = false would opt it out
--   refresh = "frames"    what else a change refreshes (P:OnSettingChanged, Model.REFRESH): "frames" turns the
--                         frames, cast bars and aura panels on and off again; "auras" the aura rows' size, filters
--                         and style; "visibility" the panels' visibility rules; "range" the range fade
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
    own = true, tab = { look = "gallery" }, refresh = "auras" },
  { key = "customize", type = "execute", label = "Each frame", buttonText = "Customize in the mover",
    hint = "sizes, layout, icons, cast bar and auras for every frame, or one frame on its own: click a frame in the mover",
    func = function() P:OpenMover() end },
  { key = "portrait", type = "select", label = "Portrait", default = "2d",
    values = { { value = "2d", text = "Portrait" }, { value = "class", text = "Class icon" }, { value = "off", text = "Off" } },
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
  { key = "lowHealthColor", type = "color", label = "Health color when low", default = "D92626",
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
  { key = "lowPowerColor", type = "color", label = "Power color when low", default = "8C3FBF",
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
  { key = "columnText", type = "select", label = "Column shows", default = "percent", values = Model.COLUMN_TEXTS,
    hint = "for health and power: the percent, the current or the maximum amount, or what is missing (power's is blank while the game hides the numbers)",
    own = true, tab = { layout = 5 },
    requires = { key = "percent", is = "column", reason = "set Percent to Own column first" }, disabled = tilesOnly },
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
    hint = "up to four group members, in one panel on the left; resize the panel in the mover for bigger frames",
    refresh = "frames" },
  { key = "partySelf", type = "toggle", label = "Show yourself", default = false, hint = "first, while you're in a group",
    tab = { layout = 8 }, frames = { "party" }, refresh = "frames",
    requires = "showParty" },
  { key = "partyTargets", type = "toggle", label = "Their targets", default = false,
    hint = "a small frame to the right of each member with what they target",
    tab = { layout = 9 }, frames = { "party" }, refresh = "frames",
    requires = "showParty" },
  { key = "partyPets", type = "toggle", label = "Their pets", default = false, hint = "a thin frame under each member with a pet",
    tab = { layout = 10 }, frames = { "party" }, refresh = "frames",
    requires = "showParty" },
  { key = "partyHideRaid", type = "toggle", label = "Hide in raid", default = true, hint = "works in combat too",
    tab = { layout = 11 }, frames = { "party" }, refresh = "frames",
    requires = "showParty" },
  { key = "partyLayout", type = "select", label = "Layout", default = "vertical", values = Model.PARTY_LAYOUTS,
    hint = "the members share the panel's size; debuffs sit to the right (vertical) or below (horizontal)",
    tab = { layout = 6 }, frames = { "party" }, refresh = "frames",
    requires = "showParty" },
  { key = "partySpacing", type = "range", label = "Spacing", min = 0, max = 40, step = 1, default = 8,
    tab = { layout = 7 }, frames = { "party" }, refresh = "frames",
    requires = "showParty" },
  { key = "partyTest", type = "execute", label = "Test party", buttonText = "Test party",
    hint = "a made-up party on the party frames until the settings window and the mover are both closed, or combat starts; press again to end it sooner",
    func = function() P:ToggleTestParty() end },

  K.Options.Header("Cast bars"),
  { key = "castPlayer", type = "toggle", label = "Player", default = true, refresh = "frames",
    requires = { key = SHOW_KEY.player, reason = "turn on the Player frame first" } },
  { key = "castTarget", type = "toggle", label = "Target", default = true, refresh = "frames",
    requires = { key = SHOW_KEY.target, reason = "turn on the Target frame first" } },
  { key = "castFocus", type = "toggle", label = "Focus", default = true, refresh = "frames",
    requires = { key = SHOW_KEY.focus, reason = "turn on the Focus frame first" } },
  { key = "castPos", type = "select", label = "Cast bar place", default = "name",
    values = { { value = "name", text = "On the name" }, { value = "below", text = "Below the frame" },
               { value = "above", text = "Above the frame" }, { value = "panel", text = "Own panel" } },
    hint = "on the name: while casting, the spell icon and bar take the name's place. Own panel: moved on its own in the mover",
    own = true, tab = { cast = 1 }, refresh = "frames",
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

  -- What a new player needs, in this order: which frames, what is shown, size, place. The rest is under Advanced
  -- and in each frame's Auras tab (the frame settings panel), where buffs and debuffs have their own.
  K.Options.Header("Auras"),
  { type = "group", label = "On frames", children = {
    { key = "auraPlayer", type = "toggle", label = "Player", default = false, hint = "Blizzard's buff list shows yours already",
      refresh = "frames",
      disabled = noAuraKinds },
    { key = "auraTarget", type = "toggle", label = "Target", default = true, refresh = "frames",
      disabled = noAuraKinds },
    { key = "auraFocus", type = "toggle", label = "Focus", default = true, refresh = "frames",
      disabled = noAuraKinds },
    { key = "auraParty", type = "toggle", label = "Party", default = true,
      hint = "a short debuff row per member, the ones you can remove first",
      refresh = "frames",
      disabled = function(ctx, get)
        local read = reader(ctx, get)
        if read("auraDebuffs") ~= "off" then return false end
        return true, read("auraFilter") == "off" and "Auras shown is Off" or "Debuffs shown is Off"
      end },
  } },
  { key = "auraFilter", type = "select", label = "Auras shown", default = "all", values = Model.AURA_FILTERS,
    hint = "only yours: your buffs on friends and your debuffs on enemies, the other kind in full. buffs and debuffs apart: click a frame in the mover, Auras tab",
    refresh = "frames" },
  { key = "auraPartyDispel", type = "toggle", label = "Party: only dispellable", default = false,
    hint = "only debuffs you can remove", refresh = "auras",
    requires = "auraParty" },
  { key = "auraSize", type = "range", label = "Aura icon size", min = 14, max = 36, step = 1, default = 20,
    hint = "buffs and debuffs; apart, or for one frame: click a frame in the mover, Auras tab", refresh = "auras",
    disabled = noAuras },
  { key = "auraPlace", type = "select", widget = "spots", label = "Auras place", default = "tl", values = Model.AURA_PLACES,
    hint = "a corner: above or below the frame, starting there; the sides: beside it. The rows follow the frame. The middle: a panel of their own, moved in the mover, where dragging its corner changes the icons per row and the rows",
    refresh = "frames",
    disabled = noAuras },
  { key = "auraPerRow", type = "range", label = "Auras per row", min = 0, max = Model.AURA_PER_ROW_MAX, step = 1, default = 0,
hint = "0: as many as fit the frame's width (half as many beside it, or sharing a line with the other kind)", refresh = "auras",
    disabled = noAuras },
  { key = "auraRows", type = "range", label = "Aura rows", min = 1, max = Model.AURA_ROWS_MAX, step = 1, default = 1,
    hint = "of buffs and of debuffs: your own and the others' each fill up to this many", refresh = "auras",
    disabled = noAuras },

  -- The texts on an icon: the time left, the stack count, and the font and style of both. Here for all frames,
  -- and in a frame's Auras tab under the header auraHeadText (below), for all frames or that frame.
  K.Options.Header("Aura text"),
  { key = "auraTimeShown", type = "select", label = "Time left shown", default = "always", values = Model.AURA_TIME_SHOWN,
    hint = "on the icon: hours, minutes, then seconds, with tenths in the last one",
    own = true, restyle = false, tab = { auras = 14 }, frames = { "big" }, refresh = "auras",
    disabled = noAuras },
  { key = "auraTimeSize", type = "range", label = "Time left size (%)", min = 50, max = 200, step = 10, default = 100,
    hint = "of the usual size, which grows with the icon",
    own = true, restyle = false, tab = { auras = 15 }, frames = { "big" }, refresh = "auras",
    requires = timeShown, disabled = noAuras },
  { key = "auraTimePlace", type = "select", widget = "spots", label = "Time left place", default = "t", values = Model.AURA_TEXT_SPOTS,
    hint = "on the icon",
    own = true, restyle = false, tab = { auras = 16 }, frames = { "big" }, refresh = "auras",
    requires = timeShown, disabled = noAuras },
  { key = "auraTimeColor", type = "color", label = "Time left color", default = "FFFFFF",
    inherit = function() return P.ctx and P.ctx:Theme():HudHex("value") end, inheritLabel = "the theme's",
    own = true, restyle = false, tab = { auras = 17 }, frames = { "big" }, refresh = "auras",
    requires = timeShown, disabled = noAuras },
  { key = "auraTimeWarn", type = "toggle", label = "Time left turns red", default = false,
    hint = "in the last " .. Model.AURA_TIME_WARN .. " seconds",
    own = true, restyle = false, tab = { auras = 18 }, frames = { "big" }, refresh = "auras",
    requires = timeShown, disabled = noAuras },
  { key = "auraStacks", type = "toggle", label = "Stack count", default = true, hint = "how many times an aura is stacked, on its icon",
    own = true, restyle = false, tab = { auras = 19 }, frames = { "big" }, refresh = "auras",
    disabled = noAuras },
  { key = "auraStackSize", type = "range", label = "Stack count size (%)", min = 50, max = 200, step = 10, default = 100,
    hint = "of the usual size, which grows with the icon",
    own = true, restyle = false, tab = { auras = 20 }, frames = { "big" }, refresh = "auras",
    requires = "auraStacks", disabled = noAuras },
  { key = "auraStackPlace", type = "select", widget = "spots", label = "Stack count place", default = "br", values = Model.AURA_TEXT_SPOTS,
    hint = "on the icon",
    own = true, restyle = false, tab = { auras = 21 }, frames = { "big" }, refresh = "auras",
    requires = "auraStacks", disabled = noAuras },
  { key = "auraTextFont", type = "media", mediatype = "font", label = "Aura text font",
    inherit = function() return P.ctx and P.ctx:Theme():FontFace("number") end, inheritLabel = "the theme's number font",
    hint = "the time left and the stack count",
    own = true, restyle = false, tab = { auras = 22 }, frames = { "big" }, refresh = "auras",
    disabled = noAuras },
  { key = "auraTextStyle", type = "select", label = "Aura text style", default = "keystone",
    values = function()
      local list = { { value = "keystone", text = "Keystone's (Appearance)" } }
      for _, it in ipairs(K:TextStyles()) do list[#list + 1] = it end
      return list
    end,
    hint = "outline, shadow or both on the time left and the stack count; Keystone's: the Text style on the Appearance tab",
    own = true, restyle = false, tab = { auras = 23 }, frames = { "big" }, refresh = "auras",
    disabled = noAuras },

  K.Options.Header("Indicators"),
  { key = "classIcon", type = "toggle", label = "Class icon", default = true, hint = "on players: under the level, or in the name tile",
    own = true, tab = { icons = 1 } },
  { key = "posClass", type = "select", widget = "spots", label = "Class icon place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 2 },
    requires = "classIcon" },
  { key = "combatGlow", type = "toggle", label = "Combat glow", default = true,
    hint = "the frame's edge glows red while the unit is in combat (player, target, focus)",
    restyle = true },
  { key = "combatGlowShape", type = "select", label = "Combat glow shape", default = "rounded", values = Model.GLOW_SHAPES,
    restyle = true,
    requires = "combatGlow" },
  { key = "hoverLight", type = "toggle", label = "Light under the mouse", default = true,
    hint = "the frame the mouse is on is lit from its top, fading out towards its bottom" },
  { key = "hoverStrength", type = "range", label = "Light strength (%)", min = 5, max = 100, step = 5, default = Model.HOVER_STRENGTH,
    hint = "how bright the light is at the frame's top; 100 is the full color",
    requires = "hoverLight" },
  { key = "hoverColor", type = "color", label = "Light color", default = "FFFFFF",
    hint = "the light is added to what is under it: a bright color shows best, black not at all",
    requires = "hoverLight" },
  { key = "combatIcon", type = "toggle", label = "Combat and resting icons", default = true, hint = "on the player frame",
    own = true, tab = { icons = 5 }, frames = { "player" } },
  { key = "posState", type = "select", widget = "spots", label = "Combat icons place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 6 }, frames = { "player" },
    requires = "combatIcon" },
  { key = "factionIcon", type = "select", label = "Faction icon", default = "always", values = Model.FACTION_MODES,
    hint = "Horde or Alliance, on players (player, target, focus)",
    own = true, tab = { icons = 3 }, frames = { "big" } },
  { key = "posFaction", type = "select", widget = "spots", label = "Faction icon place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 4 }, frames = { "big" },
    requires = { key = "factionIcon", isNot = "off", reason = "set Faction icon to show first" } },
  { key = "roleIcon", type = "toggle", label = "Group role", default = true,
    hint = "tank, healer or damage, on party members and on you while in a group: in the name, at its right end",
    own = true, tab = { icons = 7 }, frames = { "party", "player" } },
  { key = "posRole", type = "select", widget = "spots", label = "Group role place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 8 }, frames = { "party", "player" },
    requires = "roleIcon" },
  { key = "leaderIcon", type = "toggle", label = "Group leader", default = true,
    own = true, tab = { icons = 9 }, frames = { "big", "party" } },
  { key = "posLeader", type = "select", widget = "spots", label = "Group leader place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 10 }, frames = { "big", "party" },
    requires = "leaderIcon" },
  { key = "raidIcon", type = "toggle", label = "Raid marker", default = true,
    own = true, tab = { icons = 11 } },
  { key = "posRaid", type = "select", widget = "spots", label = "Raid marker place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 12 },
    requires = "raidIcon" },
  { key = "comboPoints", type = "toggle", label = "Combo points", default = true, hint = "above the target frame",
    own = true, tab = { icons = 13 }, frames = { "combo" } },
  { key = "posCombo", type = "select", widget = "spots", label = "Combo points place", default = "default", values = Model.SPOTS,
    own = true, tab = { icons = 14 }, frames = { "combo" },
    requires = "comboPoints" },
  { key = "petHappiness", type = "toggle", label = "Pet happiness", default = true, hint = "on the pet frame",
    restyle = true,
    requires = { key = SHOW_KEY.pet, reason = "turn on the Pet frame first" } },

  K.Options.Header("Visibility"),
  K.Options.Tooltip(),
  { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's frames", default = true,
    hint = "the ones Keystone shows, party frames included; they come back when turned off",
    refresh = "frames" },
  K.Options.Visibility("show", { hint = "in combat a hidden frame turns invisible, its aura rows too, and hides when combat ends",
    refresh = "visibility" }),
  { key = "rangeFade", type = "toggle", label = "Fade out of range", default = true,
    hint = "target, focus, their targets, the pet and party members; about 40 yards for your group, 28 for everyone else",
    refresh = "range" },
  K.Options.IdleOpacity({ hint = "aura rows on a frame stay opaque", refresh = "visibility" }),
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
    hint = "aura rows on a frame stay opaque", refresh = "range",
    requires = "rangeFade" },
  { key = "auraBigMine", type = "toggle", label = "Yours bigger", default = true, hint = "your own auras first and bigger",
    own = true, restyle = false, tab = { auras = 26 }, frames = { "big" }, refresh = "auras",
    disabled = noAuras },
  { key = "auraFill", type = "select", label = "Icons fill", default = "auto", values = Model.AURA_FILL,
    hint = "for rows beside the frame or in their own panel. Automatic: a row left of the frame from the right, away from it; the others from the left",
    own = true, restyle = false, tab = { auras = 28 }, frames = { "big" }, refresh = "auras",
    disabled = noAuraFill },
  { key = "auraGrow", type = "select", label = "Aura rows grow", default = "auto", values = Model.AURA_GROW,
    hint = "for rows beside the frame or in their own panel: away from the frame is down beside it, up in a panel",
    own = true, restyle = false, tab = { auras = 29 }, frames = { "big" }, refresh = "auras",
    disabled = noAuraGrow },
  { key = "auraSwipe", type = "toggle", label = "Cooldown swipe", default = true, hint = "the icon darkens as the aura runs out",
    own = true, restyle = false, tab = { auras = 30 }, frames = { "big" }, refresh = "auras",
    disabled = noAuras },

  -- Only in the frame settings panel's Auras tab (hidden here): buffs and debuffs as two groups of the same
  -- controls in the same order, then the less common ones for both under Advanced, collapsed. The headers are
  -- options with keys so the panel's list can name them. Sizes, places, icons per row and rows take the
  -- setting for both kinds until set, so the page's Aura icon size, Auras place, Auras per row and Aura rows still
  -- change every row nobody set apart.
  { key = "auraHeadBuffs", type = "header", label = "Buffs", hidden = true, tab = { auras = 1 }, frames = { "big" } },
  { key = "auraBuffs", type = "select", label = "Buffs shown", values = Model.AURA_SHOWN.buffs,
    default = "all", inherit = inheritFrom("auraFilter"), inheritLabel = "same as Auras shown",
    hint = "only yours: on friends; an enemy's buffs stay in full",
    hidden = true, own = true, restyle = false, tab = { auras = 2 }, frames = { "big" }, refresh = "frames",
    disabled = noAuraFrames },
  { key = "auraBuffSize", type = "range", label = "Buff icon size", min = 14, max = 36, step = 1,
    default = 20, inherit = inheritFrom("auraSize"), inheritLabel = "same as Aura icon size",
    hidden = true, own = true, restyle = false, tab = { auras = 3 }, frames = { "big" }, refresh = "auras",
    disabled = noBuffs },
  { key = "auraBuffPlace", type = "select", widget = "spots", label = "Buffs place", values = Model.AURA_PLACES,
    default = "tl", inherit = inheritFrom("auraPlace"), inheritLabel = "same as Auras place",
    hint = "at the same place as the debuffs, the first row sits next to the frame (debuffs first on enemies); at the two corners of one edge they share the line",
    hidden = true, own = true, restyle = false, tab = { auras = 4 }, frames = { "big" }, refresh = "frames",
    disabled = noBuffs },
  { key = "auraBuffPerRow", type = "range", label = "Buffs per row", min = 0, max = Model.AURA_PER_ROW_MAX, step = 1,
    default = 0, inherit = inheritFrom("auraPerRow"), inheritLabel = "same as Auras per row",
hint = "0: as many as fit the frame's width (half as many beside it, or sharing a line with the other kind)",
    hidden = true, own = true, restyle = false, tab = { auras = 5 }, frames = { "big" }, refresh = "auras",
    disabled = noBuffs },
  { key = "auraBuffRows", type = "range", label = "Buff rows", min = 1, max = Model.AURA_ROWS_MAX, step = 1,
    default = 1, inherit = inheritFrom("auraRows"), inheritLabel = "same as Aura rows",
    hint = "your own and the others' each fill up to this many",
    hidden = true, own = true, restyle = false, tab = { auras = 6 }, frames = { "big" }, refresh = "auras",
    disabled = noBuffs },
  { key = "auraHeadDebuffs", type = "header", label = "Debuffs", hidden = true, tab = { auras = 7 }, frames = { "big" } },
  { key = "auraDebuffs", type = "select", label = "Debuffs shown", values = Model.AURA_SHOWN.debuffs,
    default = "all", inherit = inheritFrom("auraFilter"), inheritLabel = "same as Auras shown",
    hint = "only yours: on enemies; a friend's debuffs stay in full. Only those you can remove: on friends",
    hidden = true, own = true, restyle = false, tab = { auras = 8 }, frames = { "big" }, refresh = "frames",
    disabled = noAuraFrames },
  { key = "auraDebuffSize", type = "range", label = "Debuff icon size", min = 14, max = 36, step = 1,
    default = 20, inherit = inheritFrom("auraSize"), inheritLabel = "same as Aura icon size",
    hint = "the party's debuffs take the size for all frames",
    hidden = true, own = true, restyle = false, tab = { auras = 9 }, frames = { "big" }, refresh = "auras",
    disabled = noDebuffs },
  { key = "auraDebuffPlace", type = "select", widget = "spots", label = "Debuffs place", values = Model.AURA_PLACES,
    default = "tl", inherit = inheritFrom("auraPlace"), inheritLabel = "same as Auras place",
    hidden = true, own = true, restyle = false, tab = { auras = 10 }, frames = { "big" }, refresh = "frames",
    disabled = noDebuffs },
  { key = "auraDebuffPerRow", type = "range", label = "Debuffs per row", min = 0, max = Model.AURA_PER_ROW_MAX, step = 1,
    default = 0, inherit = inheritFrom("auraPerRow"), inheritLabel = "same as Auras per row",
hint = "0: as many as fit the frame's width (half as many beside it, or sharing a line with the other kind)",
    hidden = true, own = true, restyle = false, tab = { auras = 11 }, frames = { "big" }, refresh = "auras",
    disabled = noDebuffs },
  { key = "auraDebuffRows", type = "range", label = "Debuff rows", min = 1, max = Model.AURA_ROWS_MAX, step = 1,
    default = 1, inherit = inheritFrom("auraRows"), inheritLabel = "same as Aura rows",
    hint = "your own and the others' each fill up to this many",
    hidden = true, own = true, restyle = false, tab = { auras = 12 }, frames = { "big" }, refresh = "auras",
    disabled = noDebuffs },
  -- The Auras tab's header over the texts on an icon (the options themselves are the page's "Aura text" section).
  { key = "auraHeadText", type = "header", label = "Aura text", hidden = true, tab = { auras = 13 }, frames = { "big" } },
  -- "Advanced" starts collapsed (the host's rule for that label).
  { key = "auraHeadMore", type = "header", label = "Advanced", hidden = true, tab = { auras = 25 }, frames = { "big" } },
  { key = "auraBigBy", type = "range", label = "Yours bigger by (%)", min = 10, max = 100, step = 10, default = 50,
    hidden = true, own = true, restyle = false, tab = { auras = 27 }, frames = { "big" }, refresh = "auras",
    requires = "auraBigMine", disabled = noAuras },
}

U.Shared.SHOW_KEY = SHOW_KEY
U.Shared.CAST_KEY = CAST_KEY
