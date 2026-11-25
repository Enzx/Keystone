-- Keystone plugin: unit frames for single units (player, target, target of target, focus, focus target, pet),
-- built on the design language (docs/DESIGN-LANGUAGE.md) and the proposal in docs/UNITFRAMES.md.
--
-- Each frame is a secure unit button inside a Keystone panel, so it is placed, resized and docked in the
-- mover (/ks move), where it shows sample values. The game may hand back health, power and other unit data
-- as "secret" values: those go straight to the widgets (bars, font strings, colors) and are never compared or
-- used in arithmetic here; texts that would need arithmetic fall back to the game's own percent or a dash.
local _, U = ...
local Model = U.Model
local K = LibStub("Keystone-1.0")
local F = K.Format
Model.F = F
local P = K:NewPlugin("unit.frames")
P.title = "Unit Frames"
U.Plugin = P -- Auras.lua adds the aura rows

local isSecret = issecretvalue or function() return false end
local function readable(...)
  for i = 1, select("#", ...) do
    if isSecret((select(i, ...))) then return false end
  end
  return true
end
-- A flag the game may hide: hidden counts as false (callers that care use the secret path themselves).
local function truthy(v)
  if isSecret(v) then return false end
  return v and true or false
end

local SMOOTH = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
local STATE_ICON = "Interface\\CharacterFrame\\UI-StateIcon"
local LEADER_ICON = "Interface\\GroupFrame\\UI-Group-LeaderIcon"
local RAID_ICONS = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"
local HAPPINESS_ICON = "Interface\\PetPaperDollFrame\\UI-PetHappiness"
local CLASS_ICONS = "Interface\\TargetingFrame\\UI-Classes-Circles"
local CIRCLE_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local GRAY = { 0.5, 0.5, 0.5 }
local BLIZZARD_NAME = { 1, 0.82, 0 } -- the game's gold for unit names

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

-- Sections follow the design language: Look, Content, the frames' own (Frames, Party, Cast bars, Auras,
-- Indicators), Visibility, Advanced.
P.options = {
  K.Options.Header("Look"),
  { key = "look", type = "select", label = "Look", default = "tiles", values = Model.LOOKS,
    hint = "every frame, cast bar and aura edge; Tiles: separate boxes for name, bars, portrait and level. Blizzard art the game lacks falls back to the theme" },
  { key = "customize", type = "execute", label = "Each frame", buttonText = "Customize in the mover",
    hint = "sizes, layout, icons and cast bar for every frame, or one frame on its own: click a frame in the mover",
    func = function() P:OpenMover() end },
  { key = "portrait", type = "select", label = "Portrait", default = "2d",
    values = { { value = "2d", text = "Portrait" }, { value = "class", text = "Class icon" }, { value = "off", text = "None" } },
    hint = "player, target and focus" },
  { key = "portraitSide", type = "select", label = "Portrait side", default = "auto",
    values = { { value = "auto", text = "Automatic" }, { value = "left", text = "Left" }, { value = "right", text = "Right" } },
    hint = "automatic: the target's on the right, the others' on the left" },
  { key = "healthColor", type = "select", label = "Health color", default = "class", values = Model.HEALTH_COLORS,
    hint = "class: players in their class color, creatures by reaction (hostile red, neutral yellow, friendly green); health left: green when full, yellow at half, red when low" },
  { key = "healthCustom", type = "color", label = "Custom health color", default = "3DB85C", hint = "used when the health color is custom" },
  { key = "lowHealth", type = "toggle", label = "Low health color", default = false,
    hint = "below the threshold the health bar turns this color, whatever the health color" },
  { key = "lowHealthAt", type = "range", label = "Low health below (%)", min = 5, max = 80, step = 5, default = 30 },
  { key = "lowHealthColor", type = "color", label = "Low health color", default = "D92626" },
  { key = "powerColor", type = "select", label = "Power color", default = "type", values = Model.POWER_COLOR_MODES,
    hint = "power type: mana blue, rage red, energy yellow; class: players in their class color" },
  { key = "powerCustom", type = "color", label = "Custom power color", default = "3366E6", hint = "used when the power color is custom" },
  { key = "lowPower", type = "toggle", label = "Low power color", default = false,
    hint = "below the threshold the power bar turns this color (out of mana soon)" },
  { key = "lowPowerAt", type = "range", label = "Low power below (%)", min = 5, max = 80, step = 5, default = 20 },
  { key = "lowPowerColor", type = "color", label = "Low power color", default = "8C3FBF" },
  { key = "trail", type = "toggle", label = "Damage trail", default = true,
    hint = "a darker bar that follows lost health down; the health bar itself reacts at once" },
  K.Options.BackgroundOpacity(),

  K.Options.Header("Content"),
  { key = "healthText", type = "select", label = "Health text", default = "curpct", values = Model.HEALTH_PRESETS,
    hint = "small frames show the percent; party members the percent instead of the two wide ones; Custom: your template under Advanced" },
  { key = "nameFormat", type = "select", label = "Name", default = "first", values = Model.NAME_FORMATS,
    hint = "WoW: Forever characters have a first name and a surname; creatures have one name" },
  { key = "textStyle", type = "select", label = "Text style", default = "keystone",
    values = function()
      local list = { { value = "keystone", text = "Keystone's (Appearance)" } }
      for _, it in ipairs(K:Internals().Theme.TEXT_STYLE_LIST) do list[#list + 1] = it end
      return list
    end,
    hint = "outline, shadow or both on names, values and cast bars; Keystone's: the Text style on the Appearance tab" },
  { key = "percent", type = "select", label = "Percent", default = "column",
    values = { { value = "column", text = "Own column" }, { value = "inbar", text = "In the bar" }, { value = "off", text = "Off" } },
    hint = "Tiles: the health percent in a column beside the bars, or in the bar's text" },
  { key = "powerText", type = "select", label = "Power text", default = "current", values = Model.POWER_PRESETS },
  { key = "sideColumn", type = "toggle", label = "Side column", default = true,
    hint = "Tiles: faction, level and class in square tiles beside the portrait. Off: the faction goes to the portrait's corner, the class into the name, the level onto the name" },
  { key = "level", type = "select", label = "Level", default = "beside",
    values = { { value = "beside", text = "In the side column" }, { value = "name", text = "On the name" }, { value = "off", text = "Off" } },
    hint = "in its difficulty color; + elite, R rare. Only the level moves: faction and class keep their places" },
  { key = "incomingHeals", type = "toggle", label = "Incoming heals", default = true,
    hint = "heals being cast on the unit, after its health: yours brighter, others' softer" },
  { key = "costPreview", type = "toggle", label = "Cost of your cast", default = true,
    hint = "while you cast, a shadow on your power bar shows what the spell will cost; cancelled, it flashes and the power comes back (instant abilities have nothing to show)" },
  { key = "costColor", type = "color", label = "Cost shadow color", default = "000000" },
  { key = "costAlpha", type = "range", label = "Cost shadow opacity", min = 0.2, max = 1, step = 0.05, default = 0.75,
    hint = "a thin bright line marks where your power will end" },
  { key = "absorbs", type = "toggle", label = "Shields", default = true,
    hint = "damage absorbed by shields (Power Word: Shield, Ice Barrier) after the health; a bright edge when they're bigger than the missing health" },
  { key = "tappedTag", type = "toggle", label = "Tapped tag", default = true,
    hint = "the word \"Tapped\" next to the gray, for a mob another player hit first" },

  K.Options.Header("Frames"),
  { type = "group", label = "Shown frames", children = frameToggles() },

  K.Options.Header("Party"),
  { key = "showParty", type = "toggle", label = "Party frames", default = true,
    hint = "up to four group members, in one panel on the left; resize the panel in the mover for bigger frames" },
  { key = "partySelf", type = "toggle", label = "Show yourself", default = false, hint = "first, while you're in a group" },
  { key = "partyTargets", type = "toggle", label = "Their targets", default = false,
    hint = "a small frame to the right of each member with what they target" },
  { key = "partyPets", type = "toggle", label = "Their pets", default = false, hint = "a thin frame under each member with a pet" },
  { key = "partyHideRaid", type = "toggle", label = "Hide in raid", default = true, hint = "works in combat too" },
  { key = "partyLayout", type = "select", label = "Layout", default = "vertical", values = Model.PARTY_LAYOUTS,
    hint = "the members share the panel's size; debuffs sit to the right (vertical) or below (horizontal)" },
  { key = "partySpacing", type = "range", label = "Spacing", min = 0, max = 40, step = 1, default = 8 },
  { key = "partyTest", type = "execute", label = "Test party", buttonText = "Test party",
    hint = "shows a made-up party on the party frames; press again to stop (stops by itself in combat)",
    func = function() P:ToggleTestParty() end },

  K.Options.Header("Cast bars"),
  { key = "castPlayer", type = "toggle", label = "Player", default = true },
  { key = "castTarget", type = "toggle", label = "Target", default = true },
  { key = "castFocus", type = "toggle", label = "Focus", default = true },
  { key = "castPos", type = "select", label = "Position", default = "name",
    values = { { value = "name", text = "On the name" }, { value = "below", text = "Below the frame" },
               { value = "above", text = "Above the frame" }, { value = "panel", text = "Own panel" } },
    hint = "on the name: while casting, the spell icon and bar take the name's place. Own panel: moved on its own in the mover" },
  { key = "castIcon", type = "toggle", label = "Spell icon", default = true },
  { key = "castColor", type = "color", label = "Casting color", theme = "color.accent" },
  { key = "channelColor", type = "color", label = "Channelling color", theme = "color.info" },
  { key = "lockedColor", type = "color", label = "Can't be interrupted", theme = "color.textMuted",
    hint = "a cast you can't interrupt; a thin line along its bottom too" },
  { key = "castTime", type = "toggle", label = "Time left", default = true },

  K.Options.Header("Auras"),
  { key = "auraFilter", type = "select", label = "Show", default = "all", values = Model.AURA_FILTERS,
    hint = "only yours: your buffs on friends and your debuffs on enemies, the other kind in full" },
  { type = "group", label = "On frames", children = {
    { key = "auraPlayer", type = "toggle", label = "Player", default = false, hint = "Blizzard's buff list shows yours already" },
    { key = "auraTarget", type = "toggle", label = "Target", default = true },
    { key = "auraFocus", type = "toggle", label = "Focus", default = true },
    { key = "auraParty", type = "toggle", label = "Party", default = true,
      hint = "a short debuff row per member, the ones you can remove first" },
  } },
  { key = "auraPartyDispel", type = "toggle", label = "Party: only dispellable", default = false,
    hint = "only debuffs you can remove" },
  { key = "auraSize", type = "range", label = "Icon size", min = 14, max = 36, step = 1, default = 20,
    hint = "resize the aura panel in the mover for more or fewer icons" },
  { key = "auraBigMine", type = "toggle", label = "Yours bigger", default = true },
  { key = "auraCountdown", type = "toggle", label = "Time left", default = true, hint = "in the last minute" },
  { key = "auraSwipe", type = "toggle", label = "Cooldown swipe", default = true },

  K.Options.Header("Indicators"),
  { key = "classIcon", type = "toggle", label = "Class icon", default = true, hint = "on players: under the level, or in the name tile" },
  { key = "posClass", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS },
  { key = "combatGlow", type = "toggle", label = "Combat glow", default = true,
    hint = "the frame's edge glows red while the unit is in combat (player, target, focus)" },
  { key = "combatIcon", type = "toggle", label = "Combat and resting icons", default = true, hint = "on the player frame" },
  { key = "posState", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS },
  { key = "factionIcon", type = "select", label = "Faction icon", default = "always", values = Model.FACTION_MODES,
    hint = "Horde or Alliance, on players (player, target, focus)" },
  { key = "posFaction", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS },
  { key = "roleIcon", type = "toggle", label = "Group role", default = true,
    hint = "tank, healer or damage, on party members and on you while in a group: in the name, at its right end" },
  { key = "posRole", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS },
  { key = "leaderIcon", type = "toggle", label = "Group leader", default = true },
  { key = "posLeader", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS },
  { key = "raidIcon", type = "toggle", label = "Raid marker", default = true },
  { key = "posRaid", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS },
  { key = "comboPoints", type = "toggle", label = "Combo points", default = true, hint = "above the target frame" },
  { key = "posCombo", type = "select", widget = "spots", label = "Place", default = "default", values = Model.SPOTS },
  { key = "petHappiness", type = "toggle", label = "Pet happiness", default = true, hint = "on the pet frame" },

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
  { key = "tappedColor", type = "color", label = "Tapped color", default = "8C8C8C" },
  { key = "tileBand", type = "toggle", label = "Tiles: light band", default = true, hint = "a soft light across the top of each tile" },
  { key = "tileEdge", type = "color", label = "Tiles: border color", default = "8A8A8A" },
  { key = "healthTemplate", type = "text", label = "Custom health text", default = Model.TEMPLATE_DEFAULT, mono = true,
    hint = "used when Health text is Custom: {cur} {max} {percent} {missing} and any text; {missing} shows a dash when the game hides the numbers",
    validate = function(v)
      local ok, msg = Model.ParseTemplate(v)
      return ok ~= nil, msg
    end },
  { key = "rangeAlpha", type = "range", label = "Out of range opacity", min = 0.1, max = 0.9, step = 0.05, default = 0.45 },
  { key = "auraGrow", type = "select", label = "Aura rows grow", default = "up",
    values = { { value = "up", text = "Up" }, { value = "down", text = "Down" } },
    hint = "away from the frame: up when the auras sit above it, down when below" },
}

-- Settings replaced by newer ones: the two color toggles became one Health color setting, and "Smooth bars"
-- became the damage trail (the health bar itself always reacts at once). Moved once, on enable.
function P:MigrateSettings()
  local store = K:Internals().Storage:SettingsStore("unit.frames", "profile")
  if store.healthColor == nil and (store.classColors ~= nil or store.reactionColors ~= nil) then
    store.healthColor = Model.MigrateHealthColor(store.classColors, store.reactionColors)
  end
  if store.trail == nil and store.smooth ~= nil then store.trail = store.smooth end
  if store.level == nil and store.showLevel == false then store.level = "off" end
  store.showLevel = nil
  -- The one font size became the name and value sizes of each kind of frame.
  local f = tonumber(store.fontSize)
  if f then
    for kind, d in pairs({ big = 0, party = 0, small = 1 }) do
      if store[Model.KindKey(kind, "nameSize")] == nil then store[Model.KindKey(kind, "nameSize")] = f - d end
      if store[Model.KindKey(kind, "valueSize")] == nil then store[Model.KindKey(kind, "valueSize")] = f - 1 - d end
    end
  end
  store.fontSize = nil
  store.classColors, store.reactionColors, store.smooth = nil, nil, nil
end

-- Colors ------------------------------------------------------------------------------------------------------
local function hexRGB(hex) return K:Internals().Util.HexToRGB(hex) end

local function classColor(unit)
  local _, class = UnitClass(unit)
  if not readable(class) or not class then return nil end
  local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
  local c = colors and colors[class]
  if c then return c.r, c.g, c.b end
end

local function sampleClassColor(class)
  local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
  local c = colors and class and colors[class]
  if c then return c.r, c.g, c.b end
end

local function reactionColor(unit)
  local reaction = UnitReaction(unit, "player")
  if not readable(reaction) or not reaction then return nil end
  local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[reaction]
  if c then return c.r, c.g, c.b end
  c = Model.REACTION[reaction]
  if c then return c[1], c[2], c[3] end
end

-- The health color for the frame's Health color setting (dead, offline and tapped are handled by the caller).
-- Health left: nil (the color rule paints it).
local function healthColor(def, unit)
  local mode = P:Opt(def, "healthColor")
  if mode == "custom" then return hexRGB(P:Opt(def, "healthCustom")) end
  if mode == "gradient" then return nil end
  if mode ~= "theme" then
    local r, g, b
    if mode == "class" and truthy(UnitIsPlayer(unit)) then r, g, b = classColor(unit) end
    if not r and not truthy(UnitIsUnit(unit, "pet")) then r, g, b = reactionColor(unit) end
    if r then return r, g, b end
  end
  return P.ctx:Theme():C("success")
end

local TRAIL_DARK = 0.45 -- the damage trail: the health color at this brightness

-- The frame's color rule for health: points (health left, low health), or nil for a plain color.
local function healthPoints(def, r, g, b)
  local gradient = P:Opt(def, "healthColor") == "gradient"
  local lowAt, low
  if P:Opt(def, "lowHealth") then lowAt, low = P:Opt(def, "lowHealthAt") / 100, { hexRGB(P:Opt(def, "lowHealthColor")) } end
  if not gradient and not lowAt then return nil end
  return Model.ColorPoints((not gradient) and { r, g, b } or nil, lowAt, low)
end

local function powerPoints(def, r, g, b)
  if not P:Opt(def, "lowPower") then return nil end
  return Model.ColorPoints({ r, g, b }, P:Opt(def, "lowPowerAt") / 100, { hexRGB(P:Opt(def, "lowPowerColor")) })
end

-- Color curves for hidden values: the bar's and the trail's (darker), one pair per rule. false: the game has none.
local curves = {}
local function curvesFor(points)
  local key = Model.PointsKey(points)
  local c = curves[key]
  if c ~= nil then return c end
  c = false
  if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
    local ok, bar, dark = pcall(function()
      local n, d = C_CurveUtil.CreateColorCurve(), C_CurveUtil.CreateColorCurve()
      if Enum.LuaCurveType and Enum.LuaCurveType.Linear then
        n:SetType(Enum.LuaCurveType.Linear)
        d:SetType(Enum.LuaCurveType.Linear)
      end
      local k = TRAIL_DARK
      for _, p in ipairs(points) do
        n:AddPoint(p[1], CreateColor(p[2], p[3], p[4], 1))
        d:AddPoint(p[1], CreateColor(p[2] * k, p[3] * k, p[4] * k, 1))
      end
      return n, d
    end)
    if ok then c = { bar, dark } end
  end
  curves[key] = c
  return c
end

-- A color from a percent function given a curve (UnitHealthPercent, UnitPowerPercent); nil when it fails.
local function curveColor(fn, curve)
  local ok, c = pcall(fn, curve)
  if ok and type(c) == "table" and c.GetRGB then return c end
end

local function powerColor(unit)
  local ptype, token = UnitPowerType(unit)
  local colors = PowerBarColor
  local c = colors and readable(token) and token and colors[token]
  if not c and colors and readable(ptype) and ptype then c = colors[ptype] end
  if c then return c.r, c.g, c.b end
  return 0.3, 0.5, 0.9
end

local function levelColor(level)
  local fn = GetCreatureDifficultyColor or GetQuestDifficultyColor
  local c = fn and level and level > 0 and fn(level)
  if c then return c.r, c.g, c.b end
  return 1, 0.2, 0.2 -- skull
end

-- At once: bars react the moment the game reports a change (the damage trail does the animating).
local function setBar(bar, value, maxV)
  if readable(maxV) and (not maxV or maxV <= 0) then
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    return
  end
  bar:SetMinMaxValues(0, maxV)
  bar:SetValue(value)
end

-- Health or power text in a preset. Readable numbers use the shared formats; hidden ones go to the font
-- string as they are, or as the game's own percent (pctFn), or a dash when the preset needs arithmetic.
-- The parsed custom template, kept until the setting changes.
local template = { text = nil, parts = nil }
local function templateParts(text)
  if text ~= template.text then
    template.text = text
    template.parts = Model.ParseTemplate(text) or Model.ParseTemplate(Model.TEMPLATE_DEFAULT)
    template.fmt, template.args = Model.TemplateFormat(template.parts)
  end
  return template
end

local function setTemplateText(fs, cur, maxV, pctFn, text)
  local t = templateParts(text)
  if readable(cur, maxV) then
    fs:SetText(Model.TemplateText(t.parts, cur, maxV))
    return
  end
  local ok = pcall(function()
    local abbr = AbbreviateNumbers or function(v) return v end
    local values = {}
    for i, kind in ipairs(t.args) do
      if kind == "cur" then values[i] = abbr(cur)
      elseif kind == "max" then values[i] = abbr(maxV)
      else values[i] = pctFn() end
    end
    fs:SetFormattedText(t.fmt, unpack(values, 1, #t.args))
  end)
  if not ok then fs:SetText(F.MISSING) end
end

local function setValueText(fs, preset, cur, maxV, pctFn, text)
  if preset == "custom" then return setTemplateText(fs, cur, maxV, pctFn, text) end
  if readable(cur, maxV) then
    fs:SetText(Model.ValueText(preset, cur, maxV))
    return
  end
  local path = Model.HiddenPath(preset)
  local ok = pcall(function()
    local abbr = AbbreviateNumbers or function(v) return v end
    if path == "raw" then
      if preset == "both" then fs:SetFormattedText("%s / %s", abbr(cur), abbr(maxV)) else fs:SetText(abbr(cur)) end
    elseif path == "percent" then
      local pct = pctFn()
      if preset == "curpct" then fs:SetFormattedText("%s  %.0f%%", abbr(cur), pct) else fs:SetFormattedText("%.0f%%", pct) end
    else
      fs:SetText("")
    end
  end)
  if not ok then fs:SetText(F.MISSING) end
end

local function scaleTo100() return CurveConstants and CurveConstants.ScaleTo100 end

-- Building ----------------------------------------------------------------------------------------------------
local function bar(parent, level)
  local b = CreateFrame("StatusBar", nil, parent)
  b:SetFrameLevel(parent:GetFrameLevel() + (level or 1))
  b:SetMinMaxValues(0, 1)
  b.track = b:CreateTexture(nil, "BACKGROUND")
  b.track:SetAllPoints()
  return b
end

local function icon(parent, path, size)
  local t = parent:CreateTexture(nil, "OVERLAY")
  t:SetTexture(path)
  t:SetSize(size, size)
  t:Hide()
  return t
end

-- What shows and hides a frame: the unit watch (shown while its unit exists), or for your own party slot a
-- driver that shows it while you're in a group. Both are secure, so they keep working in combat; set them up
-- and take them down only out of combat.
function P:Watch(b)
  if b.def.self then RegisterAttributeDriver(b, "state-visibility", Model.PARTY_SELF_DRIVER)
  else RegisterUnitWatch(b) end
end

function P:Unwatch(b)
  if b.def.self then UnregisterAttributeDriver(b, "state-visibility")
  else UnregisterUnitWatch(b) end
end

function P:BuildFrame(def, container, ctx)
  local W = ctx:UI()
  local b = CreateFrame("Button", "KeystoneUnitFrame_" .. def.id, container, "SecureUnitButtonTemplate,BackdropTemplate")
  b:SetAllPoints(container)
  b.def, b.unit, b.panelId = def, def.unit, Model.FramePanelId(def)
  b:SetAttribute("unit", def.unit)
  b:SetAttribute("*type1", "target")
  b:SetAttribute("*type2", "togglemenu")
  b:RegisterForClicks("AnyUp")
  W.Backdrop(b, "surface1", "borderSubtle", ctx:Get("bgAlpha"), "bar")

  -- The damage trail sits under the health bar and carries the track; the health bar draws only its fill, and
  -- incoming heals hang off the end of that fill (clipped to the bar).
  b.trail = bar(b, 1)
  b.health = bar(b, 2)
  b.health.track:Hide()
  b.health:SetClipsChildren(true)
  b.heals = { mine = self:HealSegment(b.health), others = self:HealSegment(b.health) }
  b.absorb = self:HealSegment(b.health)
  b.power = bar(b, 1)
  -- Your own power bar: the cost of the spell you're casting, as a shadow over the end of the fill.
  if def.id == "player" then self:BuildCostShadow(b) end
  if def.big then
    b.portrait = b:CreateTexture(nil, "ARTWORK")
    b.portraitBg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
  end

  -- Texts and icons sit above the bars.
  local over = CreateFrame("Frame", nil, b)
  over:SetAllPoints()
  over:SetFrameLevel(b:GetFrameLevel() + 4)
  b.over = over
  b.name = over:CreateFontString(nil, "OVERLAY")
  b.name:SetJustifyH("LEFT")
  b.name:SetWordWrap(false)
  b.hp = over:CreateFontString(nil, "OVERLAY")
  b.hp:SetJustifyH("RIGHT")
  b.tag = over:CreateFontString(nil, "OVERLAY")
  b.pp = over:CreateFontString(nil, "OVERLAY")
  b.pp:SetJustifyH("RIGHT")
  -- Tiles: the health and power percent in their own column.
  b.pct = over:CreateFontString(nil, "OVERLAY")
  b.pct:SetJustifyH("RIGHT")
  b.pct:Hide()
  b.ppct = over:CreateFontString(nil, "OVERLAY")
  b.ppct:SetJustifyH("RIGHT")
  b.ppct:Hide()
  if not def.mini then
    b.cls = over:CreateTexture(nil, "OVERLAY")
    b.cls:SetTexture(CLASS_ICONS)
    b.cls:Hide()
  end
  -- Shields bigger than the missing health: a bright edge at the end of the health bar.
  b.overAbsorb = over:CreateTexture(nil, "OVERLAY")
  b.overAbsorb:SetColorTexture(1, 1, 1, 0.9)
  b.overAbsorb:Hide()
  -- Party members get the level and the leader crown of the big frames, but no faction badge or combat glow
  -- (a party in a fight would glow all over).
  if (def.big or def.party) and not def.mini then
    b.level = over:CreateFontString(nil, "OVERLAY")
    b.leader = icon(over, LEADER_ICON, def.big and 14 or 12)
  end
  if def.big then
    b.faction = icon(over, nil, 24)
    b.faction:SetTexCoord(unpack(Model.FACTION_COORDS))
    self:BuildGlow(b)
  end
  b.raid = icon(over, RAID_ICONS, def.big and 18 or 14)
  -- The group role (tank, healer, damage): party members, and you.
  if (def.party and not def.mini) or def.id == "player" then
    b.role = over:CreateTexture(nil, "OVERLAY")
    b.role:Hide()
  end
  b.raid:SetPoint("CENTER", b, "TOP", 0, 0)
  if def.id == "player" then
    b.state = icon(over, STATE_ICON, 20)
  end
  if def.combo then
    b.pips = CreateFrame("Frame", nil, b)
    b.pips:SetHeight(5)
    b.pips:SetPoint("BOTTOM", b, "TOP", 0, 4)
    b.pips.list = {}
    for i = 1, 5 do b.pips.list[i] = b.pips:CreateTexture(nil, "ARTWORK") end
    b.pips:Hide()
  end
  if def.happiness then
    b.happy = icon(over, HAPPINESS_ICON, 16)
    b.happy:SetPoint("RIGHT", b, "RIGHT", -3, 0)
  end

  b:SetScript("OnEnter", function(self)
    ctx:WakePanel(self.panelId)
    P:ShowTip(self)
  end)
  b:SetScript("OnLeave", function(self) ctx:HideTooltip(self) end)
  ClickCastFrames = ClickCastFrames or {}
  ClickCastFrames[b] = true

  self.buttons[def.id] = b
  b.enabled = true
  b:HookScript("OnSizeChanged", function(self) P:LayoutFrame(self) end)
  b:HookScript("OnShow", function(self) P:UpdateFrame(self) end)
  self:ApplyLook(b)
  self:Watch(b)
  return b
end

-- Look and layout ---------------------------------------------------------------------------------------------
-- Atlases are looked up once: whether the client has them doesn't change in a session.
local atlasSeen = {}
local function atlasInfo(name)
  if not name then return nil end
  local info = atlasSeen[name]
  if info == nil then
    info = (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name)) or false
    atlasSeen[name] = info
  end
  return info or nil
end

-- The unit art is cut in three, which needs the atlas's place in its texture file.
local function sliceable(name)
  local info = atlasInfo(name)
  return info and info.leftTexCoord and info.rightTexCoord and info.topTexCoord and info.bottomTexCoord and true or false
end

local function hasBarArt(W)
  return atlasInfo(W.BAR_ART.frame) ~= nil and atlasInfo(W.BAR_ART.background) ~= nil
end

local function artOf(def) return Model.ART[Model.ART_FOR[def.id] or ""] end

-- What the frame's look draws now (Model.LookPieces), with the client's art checked.
function P:Pieces(b)
  local ctx = self.ctx
  local art = artOf(b.def)
  return Model.LookPieces(self:Opt(b.def, "look"), {
    big = b.def.big, portrait = self:Opt(b.def, "portrait") ~= "off",
    unitArt = art ~= nil and sliceable(art.atlas), barArt = hasBarArt(ctx:UI()),
  })
end

-- Bronze edges: solid fills stacked from the outside in (Model.BRONZE): black, bronze, the light bevel, the dark
-- bevel (shifted so only its bottom and right show), the track.
local BOX_RINGS = { { "outer", 0 }, { "edge", 1 }, { "light", 3 }, { "dark", 3, 1 }, { "track", 4 } }

local function bronzeBox(parent, layer)
  local box = {}
  for i = 1, #BOX_RINGS do
    box[i] = parent:CreateTexture(nil, layer, nil, i - 8)
    box[i]:Hide()
  end
  return box
end

-- Draws the box around region, grown outward by out pixels; the track at trackAlpha.
local function placeBox(box, region, out, trackAlpha)
  local B = Model.BRONZE
  for i, ring in ipairs(BOX_RINGS) do
    local t = box[i]
    local inset, shift = ring[2] - out, ring[3] or 0
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", region, "TOPLEFT", inset + shift, -(inset + shift))
    t:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", -inset, inset)
    local c = B[ring[1]]
    t:SetColorTexture(c[1], c[2], c[3], ring[1] == "track" and trackAlpha or 1)
    t:Show()
  end
end

local function hideBox(box)
  if not box then return end
  for _, t in ipairs(box) do t:Hide() end
end

-- The pieces only some looks draw, made the first time a frame is laid out. Big frames: Blizzard's art in three
-- slices (under the bars, over the portrait), the name plate, the elite dragon and the portrait's round mask.
-- Small frames: the status bar frame (over the bars, as the XP bar draws it) and its track.
function P:LookTextures(b)
  if b.lookArt then return b.lookArt end
  local L = { box = bronzeBox(b, "BACKGROUND") }
  if b.portrait then
    L.portraitBox = bronzeBox(b, "BORDER")
    L.slices = {}
    for i = 1, 3 do
      L.slices[i] = b:CreateTexture(nil, "ARTWORK", nil, 3)
      L.slices[i]:Hide()
    end
    L.plate = b:CreateTexture(nil, "ARTWORK", nil, 1)
    L.plate:Hide()
    L.boss = b:CreateTexture(nil, "OVERLAY")
    L.boss:Hide()
    L.mask = b:CreateMaskTexture()
    L.mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    L.mask:SetAllPoints(b.portrait)
  else
    L.barBg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    L.barBg:SetAllPoints()
    L.barBg:Hide()
    L.barFrame = b.over:CreateTexture(nil, "BACKGROUND")
    L.barFrame:SetAllPoints()
    L.barFrame:Hide()
  end
  b.lookArt = L
  return L
end

-- The round portrait of the Blizzard look (the ring art covers its edge); square in the others.
local function setRing(b, on)
  local L = b.lookArt
  if not L or not L.mask or (b.ringOn or false) == on then return end
  for _, t in ipairs({ b.portrait, b.portraitBg }) do
    if on then t:AddMaskTexture(L.mask) else t:RemoveMaskTexture(L.mask) end
  end
  b.ringOn = on
end

local function cropPortrait(b)
  if b.ringOn then b.portrait:SetTexCoord(0, 1, 0, 1) else b.portrait:SetTexCoord(0.12, 0.88, 0.12, 0.88) end
end

-- Atlas coordinates, mirrored when asked.
local function setAtlas(t, name, info, flip)
  t:SetAtlas(name)
  if flip then t:SetTexCoord(info.rightTexCoord, info.leftTexCoord, info.topTexCoord, info.bottomTexCoord) end
end

-- Shows the pieces of the frame's look and hides every other look's, so a switch leaves nothing behind.
function P:LayoutLook(b, g, p)
  local L = self:LookTextures(b)
  local W = self.ctx:UI()
  local alpha = self.ctx:Get("bgAlpha")
  if p.bevel then placeBox(L.box, b, 0, alpha) else hideBox(L.box) end
  if L.portraitBox then
    if p.bevel and g.portrait then placeBox(L.portraitBox, b.portrait, Model.BRONZE.pad, 1) else hideBox(L.portraitBox) end
  end
  if L.slices then
    local art = artOf(b.def)
    local info = p.art == "unit" and art and g.slices and atlasInfo(art.atlas)
    local artH = info and art.h * g.scale
    for i, t in ipairs(L.slices) do
      local sl = info and g.slices[i]
      if sl and sl.w >= 0.5 then
        local l, r = info.leftTexCoord, info.rightTexCoord
        t:SetAtlas(art.atlas)
        t:SetTexCoord(l + (r - l) * sl.u0, l + (r - l) * sl.u1, info.topTexCoord, info.bottomTexCoord)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", b, "TOPLEFT", sl.x, -g.top)
        t:SetSize(sl.w, artH)
        t:Show()
      else
        t:Hide()
      end
    end
    setRing(b, p.ring and g.portrait ~= nil)
    local plateInfo = info and art.plate and g.name and atlasInfo(art.plate)
    if plateInfo then
      setAtlas(L.plate, art.plate, plateInfo, g.mirrored)
      L.plate:ClearAllPoints()
      L.plate:SetPoint("TOPLEFT", b, "TOPLEFT", g.barX, -g.name.y)
      L.plate:SetSize(g.barW, g.name.h)
      L.plate:Show()
    else
      L.plate:Hide()
    end
  end
  if L.barFrame then
    local on = p.art == "bar"
    if on then
      L.barBg:SetAtlas(W.BAR_ART.background)
      L.barFrame:SetAtlas(W.BAR_ART.frame)
    end
    L.barBg:SetShown(on)
    L.barFrame:SetShown(on)
  end
end

-- The elite dragon (or rare mark) around the portrait in the Blizzard look; classification is a readable value
-- or nil.
function P:UpdateBoss(b, classification)
  local boss = b.lookArt and b.lookArt.boss
  if not boss then return end
  local p, g, art = b.pieces, b.geometry, artOf(b.def)
  local list = p and p.art == "unit" and p.ring and g and g.portrait and art and art.boss and classification
    and Model.BOSS_ART[classification]
  local name, info
  for _, n in ipairs(list or {}) do
    info = atlasInfo(n)
    if info and info.width and info.height then name = n break end
  end
  local box = name and Model.BossPlacement(g, art, self:Side(b.def), info.width, info.height)
  if not box then boss:Hide() return end
  setAtlas(boss, name, info, box.flip)
  boss:ClearAllPoints()
  boss:SetPoint("TOPLEFT", b, "TOPLEFT", box.x, -box.y)
  boss:SetSize(box.w, box.h)
  boss:Show()
end

-- The name plate of the Blizzard look, in the unit's reaction color (hidden when the game won't say).
function P:UpdatePlate(b, r, g, bl)
  local plate = b.lookArt and b.lookArt.plate
  if not plate or not plate:IsShown() then return end
  if not r then r, g, bl = reactionColor(b.unit) end
  if r then
    plate:SetVertexColor(r, g, bl)
    plate:SetAlpha(1)
  else
    plate:SetAlpha(0)
  end
end

function P:LayoutFrame(b)
  if not b then return end
  local ctx, Theme = self.ctx, self.ctx:Theme()
  local def = b.def
  local w, h = b:GetWidth(), b:GetHeight()
  if not w or w <= 0 or not h or h <= 0 then return end
  local p = self:Pieces(b)
  b.pieces = p
  if p.tiles then
    self:LayoutTiles(b, p)
    if def.cast then self:PlaceCast(def.id) end
    return
  end
  self:HideTiles(b)
  b.pct:Hide()
  b.ppct:Hide()
  b.nameArea = nil
  b.name:SetJustifyH("LEFT")
  b.hp:SetJustifyH("RIGHT")
  local side = self:Side(def)
  local g = Model.LookGeometry(p, w, h, { side = side, themePad = Theme:FrameInset("bar") + 1, art = artOf(def) })
  b.geometry = g
  local portrait = g.portrait

  if b.portrait then
    b.portrait:SetShown(portrait ~= nil)
    b.portraitBg:SetShown(portrait ~= nil)
    if portrait then
      b.portrait:ClearAllPoints()
      b.portrait:SetPoint("TOPLEFT", b, "TOPLEFT", portrait.x, -portrait.y)
      b.portrait:SetSize(portrait.size, portrait.size)
      b.portraitBg:SetAllPoints(b.portrait)
    end
  end
  b.health:ClearAllPoints()
  b.health:SetPoint("TOPLEFT", b, "TOPLEFT", g.barX, -g.healthY)
  b.health:SetSize(g.barW, g.healthH)
  b.trail:ClearAllPoints()
  b.trail:SetAllPoints(b.health)
  local mine, others = b.heals.mine, b.heals.others
  mine:ClearAllPoints()
  mine:SetPoint("TOPLEFT", b.health:GetStatusBarTexture(), "TOPRIGHT")
  mine:SetPoint("BOTTOMLEFT", b.health:GetStatusBarTexture(), "BOTTOMRIGHT")
  mine:SetWidth(g.barW)
  others:ClearAllPoints()
  others:SetPoint("TOPLEFT", mine:GetStatusBarTexture(), "TOPRIGHT")
  others:SetPoint("BOTTOMLEFT", mine:GetStatusBarTexture(), "BOTTOMRIGHT")
  others:SetWidth(g.barW)
  b.absorb:ClearAllPoints()
  b.absorb:SetPoint("TOPLEFT", others:GetStatusBarTexture(), "TOPRIGHT")
  b.absorb:SetPoint("BOTTOMLEFT", others:GetStatusBarTexture(), "BOTTOMRIGHT")
  b.absorb:SetWidth(g.barW)
  b.overAbsorb:ClearAllPoints()
  b.overAbsorb:SetPoint("TOPRIGHT", b.health, "TOPRIGHT", 0, 0)
  b.overAbsorb:SetPoint("BOTTOMRIGHT", b.health, "BOTTOMRIGHT", 0, 0)
  b.overAbsorb:SetWidth(2)
  b.power:ClearAllPoints()
  b.power:SetPoint("TOPLEFT", b, "TOPLEFT", g.barX, -g.powerY)
  b.power:SetSize(g.barW, math.max(1, g.powerH))
  b.power:SetShown(g.powerH > 0)

  -- Name on the left of the health bar (after the level), health text on the right, the tapped tag between.
  -- The Blizzard art has a band above the health bar for the name, as the game's own frames do.
  local level = b.level and self:Opt(def, "level") ~= "off"
  local band = p.nameAbove and g.name
  local bandY = band and -(band.y + band.h / 2)
  if b.level then
    b.level:ClearAllPoints()
    if band then b.level:SetPoint("LEFT", b, "TOPLEFT", g.barX + 4, bandY)
    else b.level:SetPoint("LEFT", b.health, "LEFT", 4, 0) end
    b.level:SetShown(level)
  end
  b.hp:ClearAllPoints()
  b.hp:SetPoint("RIGHT", b.health, "RIGHT", -4, 0)
  b.tag:ClearAllPoints()
  b.tag:SetPoint("RIGHT", b.hp, "LEFT", -5, 0)
  b.name:ClearAllPoints()
  if level then b.name:SetPoint("LEFT", b.level, "RIGHT", 4, 0)
  elseif band then b.name:SetPoint("LEFT", b, "TOPLEFT", g.barX + 4, bandY)
  else b.name:SetPoint("LEFT", b.health, "LEFT", 4, 0) end
  if band then b.name:SetPoint("RIGHT", b, "TOPLEFT", g.barX + g.barW - 4, bandY)
  else b.name:SetPoint("RIGHT", b.tag, "LEFT", -4, 0) end
  b.pp:ClearAllPoints()
  b.pp:SetPoint("RIGHT", b.power, "RIGHT", -3, 0)
  b.pp:SetShown(g.powerH >= 9 and self:Opt(def, "powerText") ~= "none")

  -- Faction on the outer top corner (the portrait's side), the leader crown at the start of the health bar. On
  -- Blizzard's ring they sit where the game puts them: the badge low on the ring's outer side, crown and marker on
  -- top of it.
  local ring = p.ring and portrait
  if b.faction then
    b.faction:ClearAllPoints()
    if ring then
      local x = side == "RIGHT" and (portrait.x + portrait.size) or portrait.x
      b.faction:SetPoint("CENTER", b, "TOPLEFT", x, -(portrait.y + portrait.size * 0.75))
    elseif side == "RIGHT" then b.faction:SetPoint("CENTER", b, "TOPRIGHT", -3, -3)
    else b.faction:SetPoint("CENTER", b, "TOPLEFT", 3, -3) end
  end
  if b.leader then
    b.leader:ClearAllPoints()
    if ring then
      local x = portrait.x + portrait.size * (side == "RIGHT" and 0.2 or 0.8)
      b.leader:SetPoint("CENTER", b, "TOPLEFT", x, -(portrait.y + 2))
    elseif band then b.leader:SetPoint("CENTER", b, "TOPLEFT", g.barX + g.barW - 8, -band.y)
    else b.leader:SetPoint("CENTER", b.health, "TOPLEFT", 12, 1) end
  end
  b.raid:ClearAllPoints()
  if ring then b.raid:SetPoint("CENTER", b, "TOPLEFT", portrait.x + portrait.size / 2, -portrait.y)
  else b.raid:SetPoint("CENTER", b, "TOP", 0, 0) end
  if b.state then
    b.state:ClearAllPoints()
    if portrait and side == "LEFT" then
      b.state:SetPoint("CENTER", b, "BOTTOMLEFT", portrait.x + 4, h - portrait.y - portrait.size - g.pad + 4)
    else
      b.state:SetPoint("CENTER", b, "BOTTOMLEFT", 6, 4)
    end
  end
  if b.pips then
    local width = math.max(40, math.floor(g.barW * 0.5))
    b.pips:SetWidth(width)
    b.pips:ClearAllPoints()
    -- Over the bars in the other looks, clear of a portrait's ring and the elite dragon.
    if p.look == "theme" then b.pips:SetPoint("BOTTOM", b, "TOP", 0, 4)
    else b.pips:SetPoint("BOTTOM", b, "TOPLEFT", g.barX + g.barW / 2, 4) end
    for i, pip in ipairs(Model.Pips(5, width, 3)) do
      local t = b.pips.list[i]
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", b.pips, "TOPLEFT", pip.x, 0)
      t:SetSize(math.max(2, pip.w), 5)
    end
  end
  self:LayoutLook(b, g, p)
  self:UpdateBoss(b, b.classification)
  -- Icons moved to a place of their own (the rest stay where the look puts them).
  self:PlaceIcons(b, { side = side, core = { x = 0, y = 0, w = w, h = h } }, false)
  if def.cast then self:PlaceCast(def.id) end
end

-- Track behind the bars: the theme's, Bronze's dark one, a dark one inside Blizzard's art, a faint one in Minimal.
local function trackColor(Theme, track)
  if track == "bronze" then
    local c = Model.BRONZE.track
    return c[1], c[2], c[3], 0.95
  elseif track == "dark" then
    return 0, 0, 0, 0.55
  elseif track == "tiles" then
    return 0.08, 0.08, 0.09, 0.9
  end
  local r, g, b = Theme:C("surface0")
  return r, g, b, track == "faint" and 0.5 or 0.75
end

function P:ApplyLook(b)
  local ctx = self.ctx
  local Theme, W = ctx:Theme(), ctx:UI()
  local p = self:Pieces(b)
  -- Only Match theme (or Blizzard where its art is missing) keeps the theme's frame; the others draw their own.
  if p.backdrop then W.Backdrop(b, "surface1", "borderSubtle", self:Opt(b.def, "bgAlpha"), "bar")
  else W.Backdrop(b, "transparent", nil, nil, "bar") end
  local texture = p.blizzardBars and Model.BLIZZARD_BAR_TEXTURE or Theme:Texture("statusbar")
  local tr, tg, tb, ta = trackColor(Theme, p.track)
  for _, sb in ipairs({ b.trail, b.health, b.power, b.heals.mine, b.heals.others, b.absorb }) do
    sb:SetStatusBarTexture(texture)
    if sb.track then sb.track:SetColorTexture(tr, tg, tb, ta) end
  end
  -- Heal segments above the health fill: yours brighter, others' softer.
  local hr, hg, hb = Theme:C("success")
  b.heals.mine:SetStatusBarColor(hr + (1 - hr) * 0.35, hg + (1 - hg) * 0.35, hb + (1 - hb) * 0.35, 0.75)
  b.heals.others:SetStatusBarColor(hr, hg, hb, 0.45)
  b.absorb:SetStatusBarColor(0.85, 0.92, 1, 0.55)
  if b.glow then self:ColorGlow(b) end
  if b.portraitBg then
    local sr, sg, sb = Theme:C("surface0")
    b.portraitBg:SetColorTexture(sr, sg, sb, 1)
  end

  -- Text on a bar fill: the overlay role (outlined); numbers in the number face. Blizzard: names in the game's
  -- own font and gold.
  local nameSize, valueSize = self:Opt(b.def, "nameSize"), self:Opt(b.def, "valueSize")
  local sizes = { name = nameSize, value = valueSize, power = math.max(8, valueSize - 1), level = math.max(8, nameSize - 1) }
  local opath, _, oflags = Theme:Font("overlay")
  local npath = Theme:Font("number")
  oflags = (oflags and oflags ~= "") and oflags or "OUTLINE"
  local namePath = ((p.look == "blizzard" or p.tiles) and STANDARD_TEXT_FONT) or opath
  if p.tiles then sizes.level = nameSize end
  local style = self:TextStyleOf(b.def)
  Theme:SetFont(b.name, namePath, sizes.name, oflags, style)
  Theme:SetFont(b.tag, opath, sizes.power, oflags, style)
  Theme:SetFont(b.hp, npath, sizes.value, oflags, style)
  Theme:SetFont(b.pp, npath, sizes.power, oflags, style)
  Theme:SetFont(b.pct, npath, sizes.value, oflags, style)
  Theme:SetFont(b.ppct, npath, math.max(8, valueSize - 2), oflags, style)
  if b.level then Theme:SetFont(b.level, namePath, sizes.level, oflags, style) end
  local vr, vg, vb = Theme:Hud("value")
  for _, fs in ipairs({ b.name, b.hp, b.pp, b.pct }) do fs:SetTextColor(vr, vg, vb) end
  b.ppct:SetTextColor(vr * 0.8, vg * 0.8, vb * 0.85)
  if p.look == "blizzard" then b.name:SetTextColor(unpack(BLIZZARD_NAME)) end
  b.tag:SetTextColor(hexRGB(ctx:Get("tappedColor")))

  if b.pips then
    local er, eg, eb = Theme:C("surface0")
    local fr, fg, fb = Theme:C("warning")
    if p.look == "bronze" then
      local B = Model.BRONZE
      er, eg, eb = B.track[1], B.track[2], B.track[3]
      fr, fg, fb = B.light[1], B.light[2], B.light[3]
    elseif p.look == "blizzard" then
      er, eg, eb = 0, 0, 0
      fr, fg, fb = BLIZZARD_NAME[1], BLIZZARD_NAME[2], BLIZZARD_NAME[3]
    end
    b.pips.empty, b.pips.full = { er, eg, eb, 0.9 }, { fr, fg, fb, 1 }
  end
  self:LayoutFrame(b)
  self:UpdateFrame(b)
end

-- Updates -------------------------------------------------------------------------------------------------------
-- Not b:IsShown(): the unit watch shows a frame a moment after the game reports a new unit (a first target
-- after none), and the update must not wait for it. The frame also refreshes itself when it appears.
local function active(b) return b and b.enabled and not b.preview and UnitExists(b.unit) end

-- Which text rules a frame follows (Model.FramePreset).
local function frameKind(def)
  if def.big then return "big" end
  if def.mini then return "small" end
  return def.party and "party" or "small"
end

-- Dead, a ghost, or a player gone offline (readable flags only).
local function lifeless(unit)
  return truthy(UnitIsDeadOrGhost(unit)) or (truthy(UnitIsPlayer(unit)) and not truthy(UnitIsConnected(unit)))
end

function P:UpdateHealth(b)
  if not active(b) then return end
  local unit = b.unit
  local cur, maxV = UnitHealth(unit), UnitHealthMax(unit)
  setBar(b.health, cur, maxV)
  if b.hPoints then self:PaintHealth(b, cur, maxV) end
  self:UpdateTrail(b, cur, maxV)
  self:UpdateHeals(b)
  -- Death and coming back change more than the number: the gray, the power bar, the combat glow.
  local gone = lifeless(unit)
  if gone ~= b.lifeless then
    b.lifeless = gone
    self:UpdateColors(b)
    self:UpdatePower(b)
    self:UpdateCombat(b)
  end
  local word
  if truthy(UnitIsPlayer(unit)) and not truthy(UnitIsConnected(unit)) then word = "Offline"
  elseif truthy(UnitIsGhost(unit)) then word = "Ghost"
  elseif truthy(UnitIsDead(unit)) then word = "Dead" end
  if word then
    b.hp:SetText(word)
    b.pct:SetText("")
    return
  end
  self:SetHealthText(b, cur, maxV, function() return UnitHealthPercent(unit, false, scaleTo100()) end)
end

-- The health text in the frame's preset; with the percent in its own column (Tiles) the bar shows the rest of
-- the preset, and "Percent: off" leaves the percent out.
function P:SetHealthText(b, cur, maxV, pctFn)
  local def = b.def
  local preset = Model.FramePreset(self:Opt(def, "healthText"), frameKind(def))
  local percent = (b.pieces and b.pieces.tiles) and b.tilesPercent or self:Opt(def, "percent")
  if percent == "off" or (percent == "column" and b.pieces and b.pieces.tiles) then
    if preset == "curpct" then preset = percent == "column" and "both" or "current"
    elseif preset == "percent" then preset = "none" end
  end
  setValueText(b.hp, preset, cur, maxV, pctFn, self:Opt(def, "healthTemplate"))
  if b.pct:IsShown() then setValueText(b.pct, "percent", cur, maxV, pctFn) end
end

function P:UpdatePower(b)
  if not active(b) then return end
  local unit = b.unit
  local ptype = UnitPowerType(unit)
  local cur, maxV = UnitPower(unit, ptype), UnitPowerMax(unit, ptype)
  setBar(b.power, cur, maxV)
  self:PaintPower(b, unit, ptype, cur, maxV)
  local function pctFn() return UnitPowerPercent(unit, ptype, false, scaleTo100()) end
  if b.pp:IsShown() then setValueText(b.pp, self:Opt(b.def, "powerText"), cur, maxV, pctFn) end
  if b.ppct:IsShown() then setValueText(b.ppct, "percent", cur, maxV, pctFn) end
end

-- The power bar's color: the frame's Power color, and below the low power threshold its color (readable power
-- worked out here, hidden power through a color curve).
function P:PowerBase(def, unit, token)
  local mode = self:Opt(def, "powerColor")
  if mode == "custom" then return hexRGB(self:Opt(def, "powerCustom")) end
  if mode == "theme" then return self.ctx:Theme():C("info") end
  if mode == "class" and (unit == nil or truthy(UnitIsPlayer(unit))) then
    local r, g, bl
    if unit then r, g, bl = classColor(unit) else r, g, bl = sampleClassColor(token) end
    if r then return r, g, bl end
  end
  return nil
end

function P:PaintPower(b, unit, ptype, cur, maxV)
  local r, g, bl = self:PowerBase(b.def, unit)
  if not r then r, g, bl = powerColor(unit) end
  local points = powerPoints(b.def, r, g, bl)
  if points then
    if readable(cur) and readable(maxV) then
      if maxV and maxV > 0 then r, g, bl = Model.EvalPoints(points, cur / maxV) end
    else
      local cv = curvesFor(points)
      local c = cv and curveColor(function(curve) return UnitPowerPercent(unit, ptype, false, curve) end, cv[1])
      if c then
        b.power:SetStatusBarColor(c:GetRGB())
        return
      end
    end
  end
  b.power:SetStatusBarColor(r, g, bl)
end

-- Paints the health bar and its trail: the base color, or the frame's color rule (health left, low health) at
-- the health now. Readable health is worked out here, hidden health goes through a color curve; a hidden tapped
-- flag picks between the tapped color and that color without being read.
function P:PaintHealth(b, cur, maxV)
  local base = b.hBase
  if not base then return end
  local r, g, bl = base[1], base[2], base[3]
  local d = TRAIL_DARK
  local color, dark
  local points = b.hPoints
  if points then
    local unit = b.unit
    if cur == nil then cur, maxV = UnitHealth(unit), UnitHealthMax(unit) end
    if readable(cur) and readable(maxV) then
      if maxV and maxV > 0 then r, g, bl = Model.EvalPoints(points, cur / maxV) end
    else
      local cv = curvesFor(points)
      if cv then
        local function pct(curve) return UnitHealthPercent(unit, false, curve) end
        color, dark = curveColor(pct, cv[1]), curveColor(pct, cv[2])
        if not (color and dark) then color, dark = nil, nil end
      end
    end
  end
  local tapped = b.hTapped
  if tapped ~= nil then
    local tr, tg, tb = unpack(b.hTappedRGB)
    local ok = pcall(function()
      local c = C_CurveUtil.EvaluateColorFromBoolean(tapped, CreateColor(tr, tg, tb), color or CreateColor(r, g, bl))
      b.health:SetStatusBarColor(c:GetRGB())
      local t = C_CurveUtil.EvaluateColorFromBoolean(tapped, CreateColor(tr * d, tg * d, tb * d), dark or CreateColor(r * d, g * d, bl * d))
      b.trail:SetStatusBarColor(t:GetRGB())
    end)
    if ok then return end
  end
  if color then
    b.health:SetStatusBarColor(color:GetRGB())
    b.trail:SetStatusBarColor(dark:GetRGB())
    return
  end
  b.health:SetStatusBarColor(r, g, bl)
  b.trail:SetStatusBarColor(r * d, g * d, bl * d)
end

-- Health color: gray when dead or offline; class or reaction color; the tapped color for a mob another player
-- hit first (no XP, loot or quest credit). When the game hides the tapped flag, the gray goes through a color
-- curve and the tag through its alpha, so it still works in combat.
function P:UpdateColors(b)
  if not active(b) then return end
  local ctx, unit = self.ctx, b.unit
  local r, g, bl
  local points
  b.lifeless = lifeless(unit)
  if b.lifeless then
    r, g, bl = GRAY[1], GRAY[2], GRAY[3]
  else
    r, g, bl = healthColor(b.def, unit)
    points = healthPoints(b.def, r, g, bl)
    if not r then r, g, bl = Model.EvalPoints(Model.GRADIENT, 1) end
  end
  self:UpdatePlate(b)

  local tr, tg, tb = hexRGB(ctx:Get("tappedColor"))
  local tapped = UnitIsTapDenied and UnitIsTapDenied(unit)
  local tagOn = ctx:Get("tappedTag")
  b.hBase, b.hPoints, b.hTappedRGB = { r, g, bl }, points, { tr, tg, tb }
  if isSecret(tapped) then
    b.tapped = nil
    b.hTapped = tapped
    pcall(function()
      b.name:SetAlphaFromBoolean(tapped, 0.6, 1)
      b.tag:SetText(tagOn and "Tapped" or "")
      b.tag:SetAlphaFromBoolean(tapped, 1, 0)
    end)
    self:PaintHealth(b)
    return
  end
  b.hTapped = nil
  b.tapped = tapped and true or false
  if b.tapped then b.hBase, b.hPoints = { tr, tg, tb }, nil end
  self:PaintHealth(b)
  b.name:SetAlpha(b.tapped and 0.6 or 1)
  b.tag:SetAlpha(1)
  b.tag:SetText((b.tapped and tagOn) and "Tapped" or "")
end

function P:UpdateInfo(b)
  if not active(b) then return end
  local unit = b.unit
  self:SetName(b, UnitName(unit))
  local class = UnitClassification and UnitClassification(unit)
  if b.lookArt and b.lookArt.boss then
    b.classification = readable(class) and class or nil
    self:UpdateBoss(b, b.classification)
  end
  if b.level and b.level:IsShown() then
    local level = UnitLevel(unit)
    if readable(level, class) then
      b.level:SetText(Model.LevelText(level, class))
      if truthy(UnitIsUnit(unit, "player")) then b.level:SetTextColor(self.ctx:Theme():Hud("value"))
      else b.level:SetTextColor(levelColor(level)) end
    else
      b.level:SetText("")
    end
  end
end

function P:UpdatePortrait(b)
  if not active(b) or not b.portrait or not b.portrait:IsShown() then return end
  local unit = b.unit
  local _, class = UnitClass(unit)
  local coords = CLASS_ICON_TCOORDS and readable(class) and class and CLASS_ICON_TCOORDS[class]
  if self.ctx:Get("portrait") == "class" and truthy(UnitIsPlayer(unit)) and coords then
    b.portrait:SetTexture(CLASS_ICONS)
    b.portrait:SetTexCoord(coords[1] + 0.015, coords[2] - 0.015, coords[3] + 0.015, coords[4] - 0.015)
  else
    SetPortraitTexture(b.portrait, unit)
    cropPortrait(b)
  end
end

-- The raid marker of a readable index (1-8), or hidden.
local function setRaidIcon(t, index)
  if readable(index) and index and index > 0 then
    local i = index - 1
    local col, row = i % 4, math.floor(i / 4)
    t:SetTexCoord(col * 0.25, col * 0.25 + 0.25, row * 0.25, row * 0.25 + 0.25)
    t:Show()
  else
    t:Hide()
  end
end

function P:UpdateIcons(b)
  if not active(b) then return end
  local ctx, unit = self.ctx, b.unit
  if b.leader then
    b.leader:SetShown(self:Opt(b.def, "leaderIcon") and IsInGroup() and truthy(UnitIsGroupLeader(unit)))
  end
  setRaidIcon(b.raid, self:Opt(b.def, "raidIcon") and GetRaidTargetIndex(unit) or nil)
  self:UpdateFaction(b)
  self:UpdateCombat(b)
  self:UpdateClassIcon(b)
  self:UpdateRole(b)
  if b.state then
    local combat, resting = UnitAffectingCombat("player"), IsResting()
    if self:Opt(b.def, "combatIcon") and (combat or resting) then
      if combat then b.state:SetTexCoord(0.5, 1, 0, 0.49) else b.state:SetTexCoord(0, 0.5, 0, 0.421875) end
      b.state:Show()
    else
      b.state:Hide()
    end
  end
end

local function comboPoints()
  if GetComboPoints then return GetComboPoints("player", "target") end
  local combo = Enum and Enum.PowerType and Enum.PowerType.ComboPoints
  return combo and UnitPower("player", combo) or 0
end

function P:UpdateCombo(b)
  if not b or not b.pips or b.preview then return end
  local n = 0
  if self:Opt(b.def, "comboPoints") and UnitExists("target") then n = comboPoints() end
  if not readable(n) or not n or n <= 0 then b.pips:Hide() return end
  for i, t in ipairs(b.pips.list) do t:SetColorTexture(unpack(i <= n and b.pips.full or b.pips.empty)) end
  b.pips:Show()
end

local function petHappiness()
  local fn = (C_PetInfo and C_PetInfo.GetPetHappiness) or GetPetHappiness
  if not fn then return nil end
  return fn()
end

function P:UpdateHappiness(b)
  if not b or not b.happy or b.preview then return end
  local happiness
  if self.ctx:Get("petHappiness") and UnitExists("pet") then happiness = petHappiness() end
  local h = readable(happiness) and happiness and Model.HAPPINESS[happiness]
  if h then
    b.happy:SetTexCoord(unpack(h.coords))
    b.happy:Show()
  else
    b.happy:Hide()
  end
end

-- Damage trail -----------------------------------------------------------------------------------------------
-- When health drops, the darker bar under it holds a moment and then slides down to the new value, so a hit is
-- easy to read while the health bar itself shows the truth at once. Gains move it straight along. Hidden
-- numbers can't be compared: there the trail uses the bar's own interpolation where the client has it.
local TRAIL_HOLD, TRAIL_TIME = 0.3, 0.5

function P:ResetTrail(b)
  local t = b and b.trail
  if not t then return end
  t:SetScript("OnUpdate", nil)
  t.anim, t.shown, t.max = nil, nil, nil
end

function P:UpdateTrail(b, cur, maxV)
  local t = b.trail
  if not self.ctx:Get("trail") then
    self:ResetTrail(b)
    t:SetMinMaxValues(0, 1)
    t:SetValue(0)
    return
  end
  if not readable(cur, maxV) then
    self:ResetTrail(b)
    t:SetMinMaxValues(0, maxV)
    if SMOOTH then t:SetValue(cur, SMOOTH) else t:SetValue(cur) end
    return
  end
  if not maxV or maxV <= 0 then
    self:ResetTrail(b)
    t:SetMinMaxValues(0, 1)
    t:SetValue(0)
    return
  end
  t:SetMinMaxValues(0, maxV)
  if not t.shown or t.max ~= maxV or cur >= t.shown or self.ctx:Theme():ReducedMotion() then
    self:ResetTrail(b)
    t.shown, t.max = cur, maxV
    t:SetValue(cur)
    return
  end
  t.goal = cur
  if t.anim then return end -- already sliding: it heads for the new value
  t.anim = true
  local from, elapsed = t.shown, 0
  t:SetScript("OnUpdate", function(self, dt)
    elapsed = elapsed + dt
    if elapsed < TRAIL_HOLD then return end
    local k = math.min(1, (elapsed - TRAIL_HOLD) / TRAIL_TIME)
    k = 1 - (1 - k) * (1 - k)
    self.shown = from + (self.goal - from) * k
    self:SetValue(self.shown)
    if k >= 1 then
      self:SetScript("OnUpdate", nil)
      self.anim = nil
    end
  end)
end

-- Incoming heals ----------------------------------------------------------------------------------------------
-- The game's heal prediction calculator splits heals into yours and everyone else's and keeps them within the
-- missing health; its values may be secret, so they go straight into the two segments. Clients without it:
-- the plain incoming heal totals, clipped by the health bar.
function P:HealSegment(parent)
  local seg = CreateFrame("StatusBar", nil, parent)
  seg:SetFrameLevel(parent:GetFrameLevel() + 1)
  seg:SetMinMaxValues(0, 1)
  seg:SetValue(0)
  seg:Hide()
  return seg
end

local calculator
local function healCalculator()
  if calculator == nil then
    calculator = false
    if CreateUnitHealPredictionCalculator and UnitGetDetailedHealPrediction then
      local ok, c = pcall(CreateUnitHealPredictionCalculator)
      if ok and c then
        pcall(function() c:SetIncomingHealClampMode(Enum.UnitIncomingHealClampMode.MissingHealth) end)
        calculator = c
      end
    end
  end
  return calculator or nil
end

function P:UpdateHeals(b)
  local h = b and b.heals
  if not h or b.preview then return end
  self:UpdateAbsorbs(b)
  if not self.ctx:Get("incomingHeals") or not active(b) then
    -- Zero, not only hidden: the shield segment hangs off the end of these.
    h.mine:SetValue(0)
    h.others:SetValue(0)
    h.mine:Hide()
    h.others:Hide()
    return
  end
  local unit = b.unit
  local c = healCalculator()
  local ok = c and pcall(function()
    UnitGetDetailedHealPrediction(unit, "player", c)
    local maxV = c:GetMaximumHealth()
    local _, mine, others = c:GetIncomingHeals()
    h.mine:SetMinMaxValues(0, maxV)
    h.mine:SetValue(mine)
    h.others:SetMinMaxValues(0, maxV)
    h.others:SetValue(others)
  end)
  if not ok and UnitGetIncomingHeals then
    ok = pcall(function()
      local maxV = UnitHealthMax(unit)
      local all, mine = UnitGetIncomingHeals(unit), UnitGetIncomingHeals(unit, "player")
      h.mine:SetMinMaxValues(0, maxV)
      h.others:SetMinMaxValues(0, maxV)
      if readable(all, mine) then
        all, mine = all or 0, mine or 0
        h.mine:SetValue(mine)
        h.others:SetValue(math.max(0, all - mine))
      else
        h.mine:SetValue(0)
        h.others:SetValue(all)
      end
    end)
  end
  h.mine:SetShown(ok and true or false)
  h.others:SetShown(ok and true or false)
end

-- Shields: damage absorbs from the same calculator (or the plain total), after the incoming heals and clipped by
-- the health bar; the bright edge says the shields are bigger than the missing health. Values may be secret.
function P:UpdateAbsorbs(b)
  local seg, edge = b.absorb, b.overAbsorb
  if not seg or b.preview then return end
  if not self.ctx:Get("absorbs") or not active(b) then
    seg:Hide()
    edge:Hide()
    return
  end
  local unit = b.unit
  local c = healCalculator()
  local over
  local ok = c and pcall(function()
    UnitGetDetailedHealPrediction(unit, "player", c)
    local maxV = c:GetMaximumHealth()
    local amount, more = c:GetDamageAbsorbs()
    seg:SetMinMaxValues(0, maxV)
    seg:SetValue(amount or 0)
    over = more
  end)
  if not ok and UnitGetTotalAbsorbs then
    ok = pcall(function()
      seg:SetMinMaxValues(0, UnitHealthMax(unit))
      seg:SetValue(UnitGetTotalAbsorbs(unit) or 0)
    end)
  end
  seg:SetShown(ok and true or false)
  if ok and over ~= nil then
    edge:Show()
    if isSecret(over) then edge:SetAlphaFromBoolean(over, 1, 0) else edge:SetAlpha(over and 1 or 0) end
  else
    edge:Hide()
  end
end

-- Range ---------------------------------------------------------------------------------------------------------
-- Every frame but the player's fades out of range. The game keeps range hidden from addons, so a hidden answer
-- goes to the frame's alpha as it is.
local spellNames = {}
local function rangeSpells(hostile)
  local key = hostile and "enemy" or "friend"
  if not spellNames[key] then
    local list = {}
    local _, class = UnitClass("player")
    local ids = Model.RANGE_SPELLS[class] and Model.RANGE_SPELLS[class][key] or {}
    for _, id in ipairs(ids) do
      local name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)) or (GetSpellInfo and GetSpellInfo(id))
      if name and not isSecret(name) then list[#list + 1] = name end
    end
    spellNames[key] = list
  end
  return spellNames[key]
end

local function spellInRange(name, unit)
  if not name then return nil end
  local check = (C_Spell and C_Spell.IsSpellInRange) or IsSpellInRange
  if not check then return nil end
  local ok, v = pcall(check, name, unit)
  if ok then return v end
  return nil
end

local function inRange(unit)
  local c = { self = truthy(UnitIsUnit(unit, "player")) }
  if c.self then return true end
  c.group = truthy(UnitIsUnit(unit, "pet")) or truthy(UnitInParty(unit)) or truthy(UnitInRaid(unit))
  if c.group then
    c.range = UnitInRange(unit)
  else
    local names = rangeSpells(truthy(UnitCanAttack("player", unit)))
    c.spells, c.count = {}, #names
    local any = false
    for i, name in ipairs(names) do
      local v = spellInRange(name, unit)
      c.spells[i] = v
      if isSecret(v) or v ~= nil then any = true end
    end
    -- The interact check is for out of combat only: in combat it may be blocked for addons.
    if not any and CheckInteractDistance and not InCombatLockdown() then
      local ok, v = pcall(CheckInteractDistance, unit, 4)
      if ok then c.near = v end
    end
  end
  return Model.InRange(c, isSecret), c
end

-- What the target's range check saw, logged when it changes (a few dozen lines a session at most), for /ks report.
local function shown(v)
  if isSecret(v) then return "hidden" end
  return tostring(v)
end

function P:TraceRange(b, c, r, how)
  if b.unit ~= "target" then return end
  local parts = { "range target:" }
  if c then
    if c.group then parts[#parts + 1] = "group=" .. shown(c.range) end
    local names = c.spells and rangeSpells(truthy(UnitCanAttack("player", b.unit))) or {}
    for i = 1, c.count or 0 do parts[#parts + 1] = (names[i] or "?") .. "=" .. shown(c.spells[i]) end
    if c.count == 0 then parts[#parts + 1] = "no spells" end
    if c.near ~= nil or isSecret(c.near) then parts[#parts + 1] = "near=" .. shown(c.near) end
  end
  parts[#parts + 1] = "result=" .. shown(r)
  parts[#parts + 1] = how
  local line = table.concat(parts, " ")
  if line == self.lastRangeLine then return end
  self.lastRangeLine = line
  self.rangeLines = (self.rangeLines or 0) + 1
  if self.rangeLines <= 40 then self.ctx:Log("INFO", line) end
end

function P:UpdateRange(b)
  -- A preview sets its own opacity (the test party shows one member out of range).
  if not b or b.unit == "player" or b.preview then return end
  if not b.enabled or not self.ctx:Get("rangeFade") or not truthy(UnitExists(b.unit)) then
    b:SetAlpha(1)
    return
  end
  local r, c = inRange(b.unit)
  local out = self.ctx:Get("rangeAlpha")
  local how
  if isSecret(r) then
    local ok, err = pcall(b.SetAlphaFromBoolean, b, r, 1, out)
    if ok then how = "alpha from hidden answer" else
      b:SetAlpha(1)
      how = "alpha from hidden answer failed: " .. tostring(err)
    end
  else
    b:SetAlpha(r and 1 or out)
    how = "alpha " .. tostring(r and 1 or out)
  end
  self:TraceRange(b, c, r, how)
end

-- Faction -----------------------------------------------------------------------------------------------------
-- Horde or Alliance on players: always, or only while flagged for PvP (then free-for-all shows its own icon).
-- A hidden PvP flag shows the icon through its alpha.
function P:UpdateFaction(b)
  local f = b and b.faction
  if not f or b.preview then return end
  self:UpdateFactionIcon(b)
  self:SyncSlotTiles(b)
end

function P:UpdateFactionIcon(b)
  local f = b.faction
  local mode = self:Opt(b.def, "factionIcon")
  local unit = b.unit
  if mode == "off" or not active(b) or not truthy(UnitIsPlayer(unit)) then f:Hide() return end
  local name
  local ffa = UnitIsPVPFreeForAll and UnitIsPVPFreeForAll(unit)
  local faction = UnitFactionGroup(unit)
  if mode == "pvp" and truthy(ffa) then name = "FFA"
  elseif readable(faction) and (faction == "Horde" or faction == "Alliance") then name = faction end
  if not name then f:Hide() return end
  f:SetTexture(Model.FACTION_TEXTURE .. name)
  f:SetAlpha(1)
  if mode == "pvp" and name ~= "FFA" then
    local flagged = UnitIsPVP(unit)
    if isSecret(flagged) then
      f:Show()
      if not pcall(f.SetAlphaFromBoolean, f, flagged, 1, 0) then f:Hide() end
      return
    end
    f:SetShown(flagged and true or false)
    return
  end
  f:Show()
end

-- Combat glow -------------------------------------------------------------------------------------------------
-- A red edge with a soft halo around the frame, breathing slowly while the unit is in combat. The holder takes
-- a hidden combat flag through its alpha; the glow inside it does the breathing.
local GLOW_EDGES = {
  { "TOPLEFT", "TOPRIGHT", nil, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 2 },
  { "TOPLEFT", "BOTTOMLEFT", 2, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 2, nil },
}
-- Halo strips outside each side: the two points they hang from, and whether they run across (height) or down.
local GLOW_HALOS = {
  TOP = { "BOTTOMLEFT", "TOPLEFT", "BOTTOMRIGHT", "TOPRIGHT", true },
  BOTTOM = { "TOPLEFT", "BOTTOMLEFT", "TOPRIGHT", "BOTTOMRIGHT", true },
  LEFT = { "TOPRIGHT", "TOPLEFT", "BOTTOMRIGHT", "BOTTOMLEFT", false },
  RIGHT = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT", false },
}

function P:BuildGlow(b)
  local holder = CreateFrame("Frame", nil, b)
  holder:SetPoint("TOPLEFT", b, "TOPLEFT", -6, 6)
  holder:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 6, -6)
  holder:SetFrameLevel(b:GetFrameLevel() + 5)
  holder:Hide()
  local glow = CreateFrame("Frame", nil, holder)
  glow:SetAllPoints()
  glow.edges, glow.halos = {}, {}
  for _, e in ipairs(GLOW_EDGES) do
    local t = glow:CreateTexture(nil, "OVERLAY")
    t:SetPoint(e[1], b, e[1])
    t:SetPoint(e[2], b, e[2])
    if e[3] then t:SetWidth(e[3]) end
    if e[4] then t:SetHeight(e[4]) end
    glow.edges[#glow.edges + 1] = t
  end
  for side, h in pairs(GLOW_HALOS) do
    local t = glow:CreateTexture(nil, "BACKGROUND")
    t:SetTexture("Interface\\Buttons\\WHITE8X8")
    t:SetPoint(h[1], b, h[2])
    t:SetPoint(h[3], b, h[4])
    if h[5] then t:SetHeight(6) else t:SetWidth(6) end
    t.side = side
    glow.halos[#glow.halos + 1] = t
  end
  local breathe = glow:CreateAnimationGroup()
  breathe:SetLooping("BOUNCE")
  local a = breathe:CreateAnimation("Alpha")
  a:SetFromAlpha(0.35)
  a:SetToAlpha(1)
  a:SetDuration(0.9)
  a:SetSmoothing("IN_OUT")
  b.glowHolder, b.glow, b.glowAnim = holder, glow, breathe
end

function P:ColorGlow(b)
  local r, g, bl = self.ctx:Theme():C("danger")
  for _, t in ipairs(b.glow.edges) do t:SetColorTexture(r, g, bl, 0.9) end
  if not CreateColor then return end
  local on, off = CreateColor(r, g, bl, 0.45), CreateColor(r, g, bl, 0)
  for _, t in ipairs(b.glow.halos) do
    -- Strongest at the frame, fading outward (gradients run bottom to top and left to right).
    if t.side == "TOP" then t:SetGradient("VERTICAL", on, off)
    elseif t.side == "BOTTOM" then t:SetGradient("VERTICAL", off, on)
    elseif t.side == "LEFT" then t:SetGradient("HORIZONTAL", off, on)
    else t:SetGradient("HORIZONTAL", on, off) end
  end
end

function P:UpdateCombat(b)
  local holder = b and b.glowHolder
  if not holder or b.preview then return end
  local function stop()
    b.glowAnim:Stop()
    holder:Hide()
  end
  if not self.ctx:Get("combatGlow") or not active(b) then stop() return end
  local flag = UnitAffectingCombat(b.unit)
  if isSecret(flag) then
    holder:Show()
    if not pcall(holder.SetAlphaFromBoolean, holder, flag, 1, 0) then stop() return end
  elseif flag then
    holder:SetAlpha(1)
    holder:Show()
  else
    stop()
    return
  end
  if self.ctx:Theme():ReducedMotion() then
    b.glowAnim:Stop()
    b.glow:SetAlpha(0.8)
  elseif not b.glowAnim:IsPlaying() then
    b.glowAnim:Play()
  end
end

-- keepTrail: a refresh of the same unit (polled frames); otherwise the unit may have changed and the damage
-- trail starts from the new value instead of sliding from the old unit's.
function P:UpdateFrame(b, keepTrail)
  if not active(b) then return end
  if not keepTrail then self:ResetTrail(b) end
  self:UpdateInfo(b)
  self:UpdateColors(b)
  self:UpdateHealth(b)
  self:UpdatePower(b)
  self:UpdatePortrait(b)
  self:UpdateIcons(b)
  self:UpdateCombo(b)
  self:UpdateHappiness(b)
  self:UpdateRange(b)
end

function P:UpdateUnit(id, keepTrail) self:UpdateFrame(self.buttons[id], keepTrail) end

function P:UpdateAll()
  for _, b in pairs(self.buttons) do self:UpdateFrame(b) end
end

-- Tooltip -------------------------------------------------------------------------------------------------------
function P:ShowTip(b)
  if b.preview then return end
  local tip = self.ctx:Tooltip(b, { unit = b.unit })
  if b.tapped then tip:State("poor", "Tapped by another player: no XP, loot or quest credit for you") end
  if b.happy and b.happy:IsShown() then
    local happiness, damage = petHappiness()
    local h = readable(happiness) and happiness and Model.HAPPINESS[happiness]
    if h then tip:Row("Happiness", h.text, h.role) end
    if damage and readable(damage) then tip:Row("Damage", damage .. "%") end
  end
  tip:Hint("LeftButton", nil, "Target")
  tip:Hint("RightButton", nil, "Open the unit menu")
  tip:Show()
end

-- Cast bars -----------------------------------------------------------------------------------------------------
function P:BuildCast(def, f, ctx)
  local W = ctx:UI()
  local cb = CreateFrame("Frame", nil, f)
  cb:SetAllPoints()
  cb:Hide()
  cb.unit, cb.def = def.unit, def
  cb.icon = cb:CreateTexture(nil, "ARTWORK")
  cb.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  cb.holder = W.StatusBar(cb)
  cb.bar = cb.holder.bar
  -- The bar kit wears the game's bar art when the theme asks for it; here the look decides (cb.look, set by
  -- CastLook): Blizzard always (only chosen when the art exists), Match theme as the theme says, others never.
  local themeLook = cb.holder.BlizzardLook
  cb.holder.BlizzardLook = function(o)
    if cb.look == "blizzard" then return true end
    if cb.look and cb.look ~= "theme" then return false end
    return themeLook(o)
  end
  cb.box = bronzeBox(cb, "BACKGROUND")
  cb.iconBox = bronzeBox(cb, "BACKGROUND")
  local over = CreateFrame("Frame", nil, cb.holder)
  over:SetAllPoints()
  over:SetFrameLevel(cb.holder:GetFrameLevel() + 6)
  cb.text = over:CreateFontString(nil, "OVERLAY")
  cb.text:SetJustifyH("LEFT")
  cb.text:SetWordWrap(false)
  cb.time = over:CreateFontString(nil, "OVERLAY")
  cb.time:SetJustifyH("RIGHT")
  cb.shield = over:CreateTexture(nil, "OVERLAY")
  cb.shield:SetColorTexture(1, 1, 1, 0.35)
  cb.shield:SetHeight(1)
  cb.shield:SetPoint("BOTTOMLEFT", cb.holder, "BOTTOMLEFT", 1, 1)
  cb.shield:SetPoint("BOTTOMRIGHT", cb.holder, "BOTTOMRIGHT", -1, 1)
  self.casts[def.id] = cb
  self:LayoutCast(cb)
end

-- The cast bar's look: its frame, then the bar kit's own restyle (art or theme), then the fill's inset.
function P:CastLook(cb)
  local ctx = self.ctx
  local Theme, W = ctx:Theme(), ctx:UI()
  local look = Model.CastLook(ctx:Get("look"), hasBarArt(W))
  cb.look = look
  local holder = cb.holder
  if look == "bronze" or look == "tiles" then W.Backdrop(holder, "transparent", nil, nil, "bar")
  elseif look == "minimal" then W.Backdrop(holder, "surface0", nil, 0.5, "bar")
  else W.Backdrop(holder, "surface0", "borderSubtle", nil, "bar") end
  Theme:Restyle(holder)
  local inset = (look == "bronze" and Model.BRONZE.pad) or ((look == "minimal" or look == "tiles") and 0) or nil
  if inset then
    cb.bar:ClearAllPoints()
    cb.bar:SetPoint("TOPLEFT", holder, "TOPLEFT", inset, -inset)
    cb.bar:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -inset, inset)
  end
  return look
end

function P:LayoutCast(cb)
  if not cb then return end
  -- Fonts first: texts are set while casting even before the bar has a size.
  local h = cb:GetHeight() or 0
  local Theme = self.ctx:Theme()
  local opath, _, oflags = Theme:Font("overlay")
  local npath = Theme:Font("number")
  oflags = (oflags and oflags ~= "") and oflags or "OUTLINE"
  local size = self:Opt(cb.def, "valueSize")
  if h > 0 then size = math.min(size, h - 3) end
  size = math.max(8, size)
  local style = self:TextStyleOf(cb.def)
  Theme:SetFont(cb.text, opath, size, oflags, style)
  Theme:SetFont(cb.time, npath, size, oflags, style)
  local vr, vg, vb = Theme:Hud("value")
  cb.text:SetTextColor(vr, vg, vb)
  cb.time:SetTextColor(vr, vg, vb)
  local look = self:CastLook(cb)
  if h <= 0 then return end
  -- Bronze: the icon and the bar each in a bronze edge.
  local inset = look == "bronze" and Model.BRONZE.pad or 0
  local showIcon = self:Opt(cb.def, "castIcon")
  cb.icon:ClearAllPoints()
  cb.icon:SetPoint("LEFT", cb, "LEFT", inset, 0)
  cb.icon:SetSize(math.max(1, h - inset * 2), math.max(1, h - inset * 2))
  cb.icon:SetShown(showIcon and true or false)
  cb.time:SetShown(self:Opt(cb.def, "castTime") and true or false)
  cb.holder:ClearAllPoints()
  cb.holder:SetPoint("TOPLEFT", cb, "TOPLEFT", showIcon and (h + 2) or 0, 0)
  cb.holder:SetPoint("BOTTOMRIGHT", cb, "BOTTOMRIGHT", 0, 0)
  if look == "bronze" then
    placeBox(cb.box, cb.holder, 0, 0.95)
    if showIcon then placeBox(cb.iconBox, cb.icon, inset, 1) else hideBox(cb.iconBox) end
  else
    hideBox(cb.box)
    hideBox(cb.iconBox)
  end
  self:CastTiles(cb, look, h, showIcon)
  cb.text:ClearAllPoints()
  cb.text:SetPoint("LEFT", cb.holder, "LEFT", 5, 0)
  cb.text:SetPoint("RIGHT", cb.time, "LEFT", -4, 0)
  cb.time:ClearAllPoints()
  cb.time:SetPoint("RIGHT", cb.holder, "RIGHT", -5, 0)
end

local function castOn(self, id)
  return CAST_KEY[id] and self.ctx:Get(CAST_KEY[id]) and self.ctx:Get(SHOW_KEY[id])
end

function P:CastStop(cb, interrupted)
  if not cb or cb.preview then return end
  cb:SetScript("OnUpdate", nil)
  cb.casting = nil
  if interrupted and cb:IsShown() then
    cb.holder:SetColorToken("danger")
    cb.bar:SetValue(1)
    cb.text:SetText("Interrupted")
    cb.time:SetText("")
    self.ctx:After(0.6, function() if not cb.casting and not cb.preview then cb:Hide() end end)
    return
  end
  cb:Hide()
end

-- Starts or refreshes the cast bar from what the unit is casting now (nothing: hides it).
function P:CastCheck(cb)
  if not cb or cb.preview then return end
  local unit = cb.unit
  if not castOn(self, cb.def.id) or not UnitExists(unit) then self:CastStop(cb) return end
  local channel = false
  local name, _, texture, startMS, endMS, _, _, notInterruptible = UnitCastingInfo(unit)
  if type(name) == "nil" then
    channel = true
    name, _, texture, startMS, endMS, _, notInterruptible = UnitChannelInfo(unit)
  end
  if type(name) == "nil" then self:CastStop(cb) return end
  cb.casting = true
  cb.icon:SetTexture(texture)
  cb.text:SetText(name)

  -- Uninterruptible: the theme's muted color and a line along the bottom.
  if readable(notInterruptible) then
    self:CastColor(cb, notInterruptible and "lockedColor" or (channel and "channelColor" or "castColor"))
    cb.shield:SetShown(notInterruptible and true or false)
  else
    self:CastColor(cb, channel and "channelColor" or "castColor")
    cb.shield:Show()
    if not pcall(cb.shield.SetAlphaFromBoolean, cb.shield, notInterruptible, 1, 0) then cb.shield:Hide() end
  end

  if readable(startMS, endMS) and startMS and endMS and endMS > startMS then
    local start, finish = startMS / 1000, endMS / 1000
    cb.bar:SetMinMaxValues(0, 1)
    cb:SetScript("OnUpdate", function()
      local now = GetTime()
      local t = math.min(1, math.max(0, (now - start) / (finish - start)))
      cb.bar:SetValue(channel and (1 - t) or t)
      cb.time:SetText(Model.CastTime(finish - now))
    end)
  else
    -- Hidden times: the bar runs on the game's own duration object.
    cb:SetScript("OnUpdate", nil)
    cb.time:SetText("")
    local durationFn = channel and UnitChannelDuration or UnitCastingDuration
    local ok = durationFn and cb.bar.SetTimerDuration and pcall(function() cb.bar:SetTimerDuration(durationFn(unit)) end)
    if not ok then cb.bar:SetValue(0.5) end
  end
  cb:Show()
end

-- Blizzard's frames ------------------------------------------------------------------------------------------
-- Hidden by parking them on a hidden parent (their own events still run); put back on their own parent, or on
-- UIParent while that parent is parked, when the option or the frame is turned off. Out of combat only.
local BLIZZARD = {
  player = { "PlayerFrame" }, target = { "TargetFrame", "ComboFrame" }, targettarget = { "TargetFrameToT" },
  focus = { "FocusFrame" }, focustarget = { "FocusFrameToT" }, pet = { "PetFrame" },
}
local BLIZZARD_CAST = { "PlayerCastingBarFrame", "CastingBarFrame" }
-- Party: the Edit Mode party frame (its members are its children), the raid-style party frames, and the old
-- standalone member frames on clients that still have them. Names are checked: a client without one skips it.
local BLIZZARD_PARTY = { "PartyFrame", "CompactPartyFrame", "PartyMemberFrame1", "PartyMemberFrame2", "PartyMemberFrame3",
  "PartyMemberFrame4" }

function P:ApplyBlizzard()
  local ctx = self.ctx
  self.parking = self.parking or CreateFrame("Frame", nil, UIParent)
  self.parking:Hide()
  self.parents = self.parents or {}
  local on = ctx:Get("hideBlizzard")
  local function apply(frame, hide)
    if not frame or not frame.SetParent then return end
    if not self.parents[frame] then
      if not hide then return end
      self.parents[frame] = frame:GetParent() or UIParent
    end
    if hide then
      frame:SetParent(self.parking)
    else
      local parent = self.parents[frame]
      if parent ~= UIParent and parent:GetParent() == self.parking then parent = UIParent end
      frame:SetParent(parent)
    end
  end
  for _, def in ipairs(Model.FRAMES) do
    local hide = on and ctx:Get(SHOW_KEY[def.id])
    for _, name in ipairs(BLIZZARD[def.id]) do apply(_G[name], hide) end
  end
  local hideCast = on and castOn(self, "player")
  for _, name in ipairs(BLIZZARD_CAST) do apply(_G[name], hideCast) end
  local hideParty = on and ctx:Get("showParty")
  local partyFrame = _G.PartyFrame
  for _, name in ipairs(BLIZZARD_PARTY) do
    local frame = _G[name]
    -- Members inside PartyFrame go with it; parking them too would only make restoring harder.
    if frame and (name == "PartyFrame" or not partyFrame or frame:GetParent() ~= partyFrame) then apply(frame, hideParty) end
  end
end

-- Blizzard may make its raid-style party frame only once you join a group: hide it then (out of combat; in combat
-- it waits for the next roster change).
function P:CatchBlizzardParty()
  local ctx = self.ctx
  if InCombatLockdown() or not ctx:Get("hideBlizzard") or not ctx:Get("showParty") then return end
  for _, name in ipairs(BLIZZARD_PARTY) do
    local frame = _G[name]
    if frame and self.parents and not self.parents[frame] and (name == "PartyFrame" or frame:GetParent() ~= _G.PartyFrame) then
      self:ApplyBlizzard()
      return
    end
  end
end

function P:RestoreBlizzard()
  if not self.parents then return end
  for frame, parent in pairs(self.parents) do
    if parent ~= UIParent and parent:GetParent() == self.parking then parent = UIParent end
    frame:SetParent(parent)
  end
  -- Parents first parked, children second: a second pass puts children back on their own (now restored) parent.
  for frame, parent in pairs(self.parents) do frame:SetParent(parent) end
end

-- Mover preview ---------------------------------------------------------------------------------------------
-- In the mover every frame and cast bar shows sample values, so a layout can be set up with nothing targeted.
local SAMPLE = { player = 0.86, target = 0.64, targettarget = 0.42, focus = 0.75, focustarget = 0.3, pet = 0.92 }

function P:FillPreview(b)
  if b.def.party and not b.def.mini then return self:FillPartyMember(b) end
  local ctx = self.ctx
  local share = SAMPLE[b.def.id] or 0.7
  b.health:SetMinMaxValues(0, 1)
  b.health:SetValue(share)
  local r, g, bl = self:SampleHealthColor(b.def, share, nil)
  b.health:SetStatusBarColor(r, g, bl)
  local d = TRAIL_DARK
  self:ResetTrail(b)
  b.trail:SetMinMaxValues(0, 1)
  b.trail:SetValue(ctx:Get("trail") and math.min(1, share + 0.12) or 0)
  b.trail:SetStatusBarColor(r * d, g * d, bl * d)
  local showHeals = ctx:Get("incomingHeals")
  b.heals.mine:SetMinMaxValues(0, 1)
  b.heals.mine:SetValue(0.06)
  b.heals.others:SetMinMaxValues(0, 1)
  b.heals.others:SetValue(0.05)
  b.heals.mine:SetShown(showHeals)
  b.heals.others:SetShown(showHeals)
  if not showHeals then b.heals.mine:SetValue(0) b.heals.others:SetValue(0) end
  b.absorb:SetMinMaxValues(0, 1)
  b.absorb:SetValue(0.07)
  b.absorb:SetShown(ctx:Get("absorbs"))
  b.overAbsorb:Hide()
  b:SetAlpha(1)
  if b.faction then
    local faction = UnitFactionGroup("player")
    if ctx:Get("factionIcon") ~= "off" and readable(faction) and (faction == "Horde" or faction == "Alliance") then
      b.faction:SetTexture(Model.FACTION_TEXTURE .. faction)
      b.faction:SetAlpha(1)
      b.faction:Show()
    else
      b.faction:Hide()
    end
  end
  if b.glowHolder then b.glowHolder:Hide() end
  b.power:SetMinMaxValues(0, 1)
  b.power:SetValue(0.55)
  b.power:SetStatusBarColor(self:SamplePowerColor(b.def, nil, 0.55))
  b.name:SetText(b.def.title)
  b.name:SetAlpha(1)
  b.tag:SetText("")
  self:SetHealthText(b, math.floor(share * 4200), 4200)
  b.pp:SetText(Model.ValueText(self:Opt(b.def, "powerText"), 1650, 3000))
  b.ppct:SetText(Model.ValueText("percent", 1650, 3000))
  self:UpdateClassIcon(b)
  if b.role then self:SetRoleIcon(b, "HEALER") end
  if b.level then
    b.level:SetText(b.def.id == "target" and "61+" or "60")
    b.level:SetTextColor(levelColor(UnitLevel("player")))
  end
  if b.portrait and b.portrait:IsShown() then
    SetPortraitTexture(b.portrait, "player")
    cropPortrait(b)
  end
  -- The Blizzard look's pieces: an elite target (its dragon) and the name plates in sample reactions.
  if b.lookArt and b.lookArt.boss then
    b.classification = b.def.id == "target" and "elite" or nil
    self:UpdateBoss(b, b.classification)
    local c = Model.REACTION[b.def.id == "target" and 2 or 5]
    self:UpdatePlate(b, c[1], c[2], c[3])
  end
  if b.pips then
    for i, t in ipairs(b.pips.list) do t:SetColorTexture(unpack(i <= 3 and b.pips.full or b.pips.empty)) end
    b.pips:SetShown(ctx:Get("comboPoints"))
  end
  if b.happy then
    b.happy:SetTexCoord(unpack(Model.HAPPINESS[3].coords))
    b.happy:SetShown(ctx:Get("petHappiness"))
  end
end

function P:Preview(on)
  local ctx = self.ctx
  for id, b in pairs(self.buttons) do
    -- Party members have their own preview (the test party, also outside the mover).
    if not b.def.party and ctx:Get(SHOW_KEY[id]) then
      if on then
        UnregisterUnitWatch(b)
        b.preview = true
        b:Show()
        self:FillPreview(b)
      else
        b.preview = nil
        RegisterUnitWatch(b)
        self:UpdateFrame(b)
      end
    end
  end
  for id, cb in pairs(self.casts) do
    if on and castOn(self, id) then
      cb.preview = true
      cb:SetScript("OnUpdate", nil)
      cb.icon:SetTexture(136243) -- a generic spell icon
      cb.text:SetText(Model.BY_ID[id].title .. " cast bar")
      cb.time:SetText("1.4")
      self:CastColor(cb, "castColor")
      cb.shield:Hide()
      cb.bar:SetMinMaxValues(0, 1)
      cb.bar:SetValue(0.6)
      cb:Show()
    elseif cb.preview then
      cb.preview = nil
      cb:Hide()
      self:CastCheck(cb)
    end
  end
end

-- Party ---------------------------------------------------------------------------------------------------------
-- Party members are fixed secure unit buttons (party1..party4, optionally you first) in one panel: the game keeps
-- party units packed, so no group header is needed, and each button shows itself through its unit watch. A holder
-- between the panel and the buttons carries the "Hide in raid" driver: the panel belongs to the layout
-- (visibility rules, the mover), and a secure driver on it would fight them. Every change to the buttons, the
-- holder or their drivers runs out of combat (ctx:Secure); the drivers themselves keep working in combat.
function P:BuildParty(f, ctx)
  if self.partyHolder then return end
  local holder = CreateFrame("Frame", nil, f)
  holder:SetAllPoints(f)
  self.partyHolder = holder
  -- Live while the panel is resized in the mover (out of combat only: the members are secure).
  holder:SetScript("OnSizeChanged", function()
    if not InCombatLockdown() then P:LayoutParty() end
  end)
  self.partyList = {}
  for _, def in ipairs(Model.PARTY) do
    local b = self:BuildFrame(def, holder, ctx)
    -- The member's whole slot (with its target and pet): the debuff row sits next to it.
    b.cell = CreateFrame("Frame", nil, holder)
    self.partyList[#self.partyList + 1] = b
  end
  self.partyMinis = {}
  for _, def in ipairs(Model.PARTY_MINIS) do
    local b = self:BuildFrame(def, holder, ctx)
    b.enabled = false
    self:Unwatch(b)
    b:Hide()
    self.partyMinis[#self.partyMinis + 1] = b
  end
end

-- Whether a party pet or target frame is wanted (the party is on and that kind is turned on).
function P:MiniWanted(def)
  local ctx = self.ctx
  if not ctx:Get("showParty") then return false end
  if def.mini == "pet" then return ctx:Get("partyPets") and true or false end
  return ctx:Get("partyTargets") and true or false
end

-- The holder's driver: hidden in a raid when asked; always shown while the test party is up.
function P:PartyDriver()
  local holder = self.partyHolder
  if not holder then return end
  local driver = Model.PartyDriver(self.ctx:Get("partyHideRaid"))
  if driver and not self.partyPreviewOn then
    RegisterAttributeDriver(holder, "state-visibility", driver)
  else
    UnregisterAttributeDriver(holder, "state-visibility")
    holder:Show()
  end
end

-- The members share the panel: each slot gets an equal part of its size (Model.PartySlots). Out of combat.
function P:LayoutParty()
  local holder = self.partyHolder
  if not holder then return end
  local ctx = self.ctx
  -- The panel's own size: it is set outright, while the holder's comes from its anchors.
  local panel = holder:GetParent()
  local w, h = panel:GetWidth(), panel:GetHeight()
  if not w or w <= 0 or not h or h <= 0 then return end
  local ids = Model.PartyIds(ctx:Get("partySelf"))
  if self:PartyTilesOn() then return self:LayoutPartyTiles(ids) end
  local slots = Model.PartySlots(w, h, #ids, ctx:Get("partyLayout"), ctx:Get("partySpacing"))
  local pets, targets = ctx:Get("partyPets"), ctx:Get("partyTargets")
  local function place(f, s, part)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", holder, "TOPLEFT", s.x + part.x, -(s.y + part.y))
    f:SetSize(part.w, part.h)
  end
  for i, id in ipairs(ids) do
    local b, s = self.buttons[id], slots[i]
    if b then
      local cell = Model.PartyCell(s.w, s.h, pets, targets)
      place(b, s, cell.member)
      place(b.cell, s, { x = 0, y = 0, w = s.w, h = s.h })
      if not b.def.self then
        local pet, target = self.buttons["partypet" .. b.def.index], self.buttons[id .. "target"]
        if pet and cell.pet then place(pet, s, cell.pet) end
        if target and cell.target then place(target, s, cell.target) end
      end
    end
  end
  for _, a in pairs(self.partyAuras) do self:ConfigurePartyDebuffs(a) end
end

-- Creates the party panel when it's on, and turns the members on and off. Out of combat (secure frames).
function P:ApplyParty()
  local ctx = self.ctx
  local on = ctx:Get("showParty")
  local pid = Model.PARTY_PANEL
  local rules, fade = self:Visibility()
  -- Sized for every slot; it follows the layout and "Show yourself" until the user places or resizes it.
  local default = Model.PartyDefault(ctx:Get("partyLayout"), ctx:Get("partySelf"), ctx:Get("partySpacing"),
    ctx:Get("partyPets"), ctx:Get("partyTargets"))
  if on then
    self.made[pid] = true
    ctx:Panel(pid, {
      title = "Party", chrome = false, secure = true, resizable = true,
      minSize = { 40, 14 }, maxSize = { 1200, 900 }, default = default,
      visibility = rules, fade = fade,
      build = function(f) P:BuildParty(f, ctx) end,
      onResize = function() ctx:Secure(function() P:LayoutParty() end) end,
      size = function() return P:PartySize() end,
      onSized = function(w) P:PartySized(w) end,
      onMoverClick = function() P:OpenFrameSettings("party") end,
    })
    ctx:SetPanelDefault(pid, default)
  end
  if not self.made[pid] then return end
  ctx:SetPanelHidden(pid, not on)
  local showSelf = ctx:Get("partySelf")
  for _, b in ipairs(self.partyList or {}) do
    local wanted = on and (showSelf or not b.def.self) and true or false
    b.enabled = wanted
    if wanted then
      if not b.preview then self:Watch(b) end
      self:ApplyLook(b)
    else
      self:Unwatch(b)
      b.preview = nil
      b:Hide()
    end
  end
  for _, b in ipairs(self.partyMinis or {}) do
    local wanted = self:MiniWanted(b.def)
    if wanted ~= b.enabled then
      b.enabled = wanted
      if wanted then
        if not b.preview then self:Watch(b) end
      else
        self:Unwatch(b)
        b.preview = nil
        b:Hide()
      end
    end
    if wanted then self:ApplyLook(b) end
  end
  self:PartyDriver()
  self:LayoutParty()
  self:ApplyPartyDebuffs()
  self:SyncPartyPreview()
end

-- A refresh after the roster changed: the unit behind each token may be someone else now.
function P:UpdateParty()
  for _, b in ipairs(self.partyList or {}) do
    self:UpdateFrame(b)
    self:AuraUnit(b.def.id)
  end
  for _, b in ipairs(self.partyMinis or {}) do self:UpdateFrame(b) end
  self:CatchBlizzardParty()
end

-- Test party ----------------------------------------------------------------------------------------------------
-- In the mover, and on "Test party", the members show a made-up party (Model.TEST_PARTY): class colors, health
-- from full to dead, an offline member, incoming heals and a shield, rage, mana and energy, debuffs in their
-- dispel colors. The unit watches are off meanwhile (as in the mover preview of the other frames).
-- Sample colors (the mover and the test party) by the frame's settings: a player of the class (your own when
-- nil), with share of its health or power left. The player and the target show alike for the same settings.
function P:SampleHealthColor(def, share, class)
  local mode = self:Opt(def, "healthColor")
  local r, g, bl
  if mode == "custom" then r, g, bl = hexRGB(self:Opt(def, "healthCustom"))
  elseif mode == "class" then
    if class then r, g, bl = sampleClassColor(class) else r, g, bl = classColor("player") end
  end
  if not r and (mode == "class" or mode == "reaction") then
    local c = Model.REACTION[5]
    r, g, bl = c[1], c[2], c[3]
  end
  if not r and mode ~= "gradient" then r, g, bl = self.ctx:Theme():C("success") end
  local points = healthPoints(def, r, g, bl)
  if points then return Model.EvalPoints(points, share) end
  return r, g, bl
end

function P:SamplePowerColor(def, token, share)
  if not token then
    local _, t = UnitPowerType("player")
    token = readable(t) and t or "MANA"
  end
  local r, g, bl = self:PowerBase(def, nil, token)
  if not r then
    local c = PowerBarColor and PowerBarColor[token]
    if c then r, g, bl = c.r, c.g, c.b
    else
      c = Model.POWER_COLORS[token] or Model.POWER_COLORS.MANA
      r, g, bl = c[1], c[2], c[3]
    end
  end
  local points = powerPoints(def, r, g, bl)
  if points then return Model.EvalPoints(points, share or 1) end
  return r, g, bl
end

-- Your own slot in the test party: your name, class, level and power type.
local function selfSample()
  local _, class = UnitClass("player")
  local level = UnitLevel("player")
  local _, token = UnitPowerType("player")
  local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
  if not readable(role) or role == "NONE" then role = "HEALER" end
  local name, surname = UnitName("player")
  return { name = name, surname = readable(surname) and surname or nil, class = readable(class) and class or "WARRIOR", self = true, role = role,
           level = readable(level) and level or 60, health = 0.9, maxHealth = 3600,
           power = readable(token) and token or "MANA", powerShare = 0.7, maxPower = 3000, debuffs = {} }
end

function P:TestMember(b)
  if b.def.self then return selfSample() end
  return Model.TEST_PARTY[b.def.index]
end

function P:FillPartyMember(b)
  local ctx = self.ctx
  local m = self:TestMember(b)
  if not m then return end
  local gone = m.dead or m.offline
  local share = m.health or 0
  local r, g, bl
  if gone then r, g, bl = GRAY[1], GRAY[2], GRAY[3] else r, g, bl = self:SampleHealthColor(b.def, share, m.class) end
  b.health:SetMinMaxValues(0, 1)
  b.health:SetValue(share)
  b.health:SetStatusBarColor(r, g, bl)
  local d = TRAIL_DARK
  self:ResetTrail(b)
  b.trail:SetMinMaxValues(0, 1)
  b.trail:SetValue((ctx:Get("trail") and m.trail) or 0)
  b.trail:SetStatusBarColor(r * d, g * d, bl * d)
  local heals = not gone and ctx:Get("incomingHeals") and m.heals or nil
  b.heals.mine:SetMinMaxValues(0, 1)
  b.heals.others:SetMinMaxValues(0, 1)
  b.heals.mine:SetValue(heals and heals[1] or 0)
  b.heals.others:SetValue(heals and heals[2] or 0)
  b.heals.mine:SetShown(heals ~= nil)
  b.heals.others:SetShown(heals ~= nil)
  local shield = not gone and ctx:Get("absorbs") and m.shield or nil
  b.absorb:SetMinMaxValues(0, 1)
  b.absorb:SetValue(shield or 0)
  b.absorb:SetShown(shield ~= nil)
  b.overAbsorb:Hide()
  b:SetAlpha((m.far and ctx:Get("rangeFade")) and ctx:Get("rangeAlpha") or 1)
  b.power:SetMinMaxValues(0, 1)
  b.power:SetValue(m.offline and 0 or (m.powerShare or 0))
  b.power:SetStatusBarColor(self:SamplePowerColor(b.def, m.power, m.powerShare or 0))
  self:SetName(b, m.name, m.surname)
  b.name:SetAlpha(1)
  b.tag:SetText("")
  if m.offline then b.hp:SetText("Offline")
  elseif m.dead then b.hp:SetText("Dead")
  else
    self:SetHealthText(b, math.floor(share * m.maxHealth), m.maxHealth)
  end
  if b.pp:IsShown() then
    b.pp:SetText(Model.ValueText(self:Opt(b.def, "powerText"), math.floor((m.powerShare or 0) * m.maxPower), m.maxPower))
  end
  b.ppct:SetText(Model.ValueText("percent", math.floor((m.powerShare or 0) * m.maxPower), m.maxPower))
  if b.cls then
    if b.role then self:SetRoleIcon(b, m.role) end
    local coords = self:ClassCoords(b, m.class)
    b.clsClass = coords and m.class or nil
    if coords and self:Opt(b.def, "classIcon") then b.cls:SetTexCoord(unpack(coords)) b.cls:Show() else b.cls:Hide() end
    self:SyncSlotTiles(b)
  end
  if b.level then
    b.level:SetText(tostring(m.level))
    if m.self then b.level:SetTextColor(ctx:Theme():Hud("value")) else b.level:SetTextColor(levelColor(m.level)) end
  end
  if b.leader then b.leader:SetShown((ctx:Get("leaderIcon") and m.leader) and true or false) end
  setRaidIcon(b.raid, ctx:Get("raidIcon") and m.marker or nil)
end

function P:PartyPreview(on)
  if not self.partyHolder then return end
  on = on and true or false
  self.partyPreviewOn = on
  self:PartyDriver()
  for _, b in ipairs(self.partyList) do
    if on and b.enabled then
      self:Unwatch(b)
      b.preview = true
      b:Show()
      self:FillPartyMember(b)
    elseif b.preview then
      b.preview = nil
      b:SetAlpha(1)
      if b.enabled then
        self:Watch(b)
        self:UpdateFrame(b)
      else
        b:Hide()
      end
    end
  end
  -- Pets and targets show sample values (as the other small frames do in the mover).
  for _, b in ipairs(self.partyMinis or {}) do
    if on and b.enabled then
      self:Unwatch(b)
      b.preview = true
      b:Show()
      self:FillPreview(b)
    elseif b.preview then
      b.preview = nil
      b:SetAlpha(1)
      if b.enabled then
        self:Watch(b)
        self:UpdateFrame(b)
      else
        b:Hide()
      end
    end
  end
  self:PartyDebuffPreview(on)
end

-- The test party is up while the mover is open or "Test party" is on (and the party frames are). Out of combat.
function P:SyncPartyPreview()
  local want = (self.moverOn or self.partyTest) and self.ctx:Get("showParty") and true or false
  if not want and not self.partyPreviewOn then return end
  self:PartyPreview(want)
end

function P:ToggleTestParty()
  local ctx = self.ctx
  if not ctx:Get("showParty") then
    ctx:Feedback("toast", { text = "Party frames are off", sub = "Turn on Party frames to test them", kind = "warning" })
    return
  end
  if InCombatLockdown() then
    ctx:Feedback("toast", { text = "Can't show the test party in combat", kind = "warning" })
    return
  end
  self.partyTest = not self.partyTest
  ctx:Secure(function() P:SyncPartyPreview() end)
  ctx:Feedback("toast", { text = self.partyTest and "Test party on" or "Test party off",
    sub = self.partyTest and "Press Test party again to stop" or nil, kind = "info", priority = "low" })
end

-- Frames on and off -----------------------------------------------------------------------------------------
function P:Visibility()
  local ctx = self.ctx
  return ctx:Get("visibility"), { idleAlpha = ctx:Get("idleAlpha"), delay = 4 }
end

-- Creates the panels of the frames that are on, and hides or shows the rest. Out of combat (secure frames).
function P:ApplyFrames()
  local ctx = self.ctx
  local rules, fade = self:Visibility()
  for _, def in ipairs(Model.FRAMES) do
    local on = ctx:Get(SHOW_KEY[def.id])
    local pid = Model.PanelId(def.id)
    -- Asked again on every pass: a panel made in an earlier session joins this one (Layout re-binds it).
    if on then
      self.made[pid] = true
      ctx:Panel(pid, {
        title = def.title, chrome = false, secure = true, resizable = true,
        minSize = { 60, 14 }, maxSize = { 600, 160 }, default = def.default,
        visibility = rules, fade = fade,
        build = function(f) if not P.buttons[def.id] then P:BuildFrame(def, f, ctx) end end,
        onResize = function() P:LayoutFrame(P.buttons[def.id]) P:UpdateFrame(P.buttons[def.id]) end,
        size = function() return P:FrameSize(def) end,
        onSized = function(w) P:FrameSized(def, w) end,
        onMoverClick = function() P:OpenFrameSettings(def.id) end,
      })
    end
    local b = self.buttons[def.id]
    if self.made[pid] then
      ctx:SetPanelHidden(pid, not on)
      if b then
        b.enabled = on and true or false
        if on then
          if not b.preview then RegisterUnitWatch(b) end
          self:ApplyLook(b)
        else
          UnregisterUnitWatch(b)
          b:Hide()
        end
      end
    end
    if def.cast then
      local cid = Model.CastPanelId(def.id)
      local castWanted = on and ctx:Get(CAST_KEY[def.id])
      if castWanted then
        self.made[cid] = true
        ctx:Panel(cid, {
          title = def.title .. " cast bar", chrome = false, resizable = true,
          minSize = { 60, 8 }, maxSize = { 600, 40 }, default = Model.CastDefault(def.id),
          build = function(f) if not P.casts[def.id] then P:BuildCast(def, f, ctx) end end,
          onResize = function() if P.casts[def.id] and not P.casts[def.id].attached then P:LayoutCast(P.casts[def.id]) end end,
          onMoverClick = function() P:OpenFrameSettings(def.id, "cast") end,
        })
      end
      if self.made[cid] then
        -- The panel shows only when the cast bar is in a panel of its own; otherwise it rides on the frame.
        ctx:SetPanelHidden(cid, not castWanted or self:Opt(def, "castPos") ~= "panel")
        self:PlaceCast(def.id)
        self:CastCheck(self.casts[def.id])
      end
    end
    if def.big then
      local aid = Model.AuraPanelId(def.id)
      local aurasWanted = self:AurasOn(def.id)
      if aurasWanted then
        self.made[aid] = true
        ctx:Panel(aid, {
          title = def.title .. " auras", chrome = false, secure = true, resizable = true,
          minSize = { 40, 14 }, maxSize = { 600, 200 }, default = Model.AuraDefault(def.id),
          visibility = rules, fade = fade,
          build = function(f) if not P.auras[def.id] then P:BuildAuras(def, f) end end,
          onResize = function() ctx:Secure(function() P:ConfigureAuras(P.auras[def.id]) end) end,
          onMoverClick = function() P:OpenFrameSettings(def.id) end,
        })
      end
      if self.made[aid] then
        ctx:SetPanelHidden(aid, not aurasWanted)
        self:ConfigureAuras(self.auras[def.id])
        self:AuraUnit(def.id)
      end
    end
  end
  self:ApplyParty()
  self:ApplyVisibility()
  self:ApplyBlizzard()
  self:RefitAll()
end

function P:ApplyVisibility()
  local ctx = self.ctx
  local rules, fade = self:Visibility()
  for _, def in ipairs(Model.FRAMES) do
    if self.made[Model.PanelId(def.id)] and ctx:Get(SHOW_KEY[def.id]) then
      ctx:SetPanelVisibility(Model.PanelId(def.id), rules, fade)
    end
    if self.made[Model.AuraPanelId(def.id)] and self:AurasOn(def.id) then
      ctx:SetPanelVisibility(Model.AuraPanelId(def.id), rules, fade)
    end
  end
  if self.made[Model.PARTY_PANEL] and ctx:Get("showParty") then
    ctx:SetPanelVisibility(Model.PARTY_PANEL, rules, fade)
  end
end

-- Events --------------------------------------------------------------------------------------------------------
local BASE_UNITS = { "player", "target", "focus", "pet", "party1", "party2", "party3", "party4",
  "partypet1", "partypet2", "partypet3", "partypet4" }

function P:RegisterEvents(ctx)
  -- Your own frame events (the base list) also reach your slot in the party frames.
  local function each(event, fn, units)
    local base = units == nil
    for _, unit in ipairs(units or BASE_UNITS) do
      ctx:RegisterUnitEvent(event, unit, function(_, u)
        fn(P.buttons[u] or P.buttons[unit], u)
        if base and unit == "player" and P.buttons.partyplayer then fn(P.buttons.partyplayer, u) end
      end)
    end
  end
  each("UNIT_HEALTH", function(b) P:UpdateHealth(b) end)
  each("UNIT_MAXHEALTH", function(b) P:UpdateHealth(b) end)
  each("UNIT_POWER_UPDATE", function(b) P:UpdatePower(b) end)
  each("UNIT_POWER_FREQUENT", function(b) P:UpdatePower(b) end, { "player" })
  each("UNIT_MAXPOWER", function(b) P:UpdatePower(b) end)
  each("UNIT_DISPLAYPOWER", function(b) P:UpdatePower(b) end)
  each("UNIT_NAME_UPDATE", function(b) P:UpdateInfo(b) end)
  each("UNIT_LEVEL", function(b) P:UpdateInfo(b) end)
  each("UNIT_CLASSIFICATION_CHANGED", function(b) P:UpdateInfo(b) end)
  for _, ev in ipairs({ "UNIT_FACTION", "UNIT_FLAGS", "UNIT_CONNECTION" }) do
    each(ev, function(b)
      P:UpdateColors(b) P:UpdateHealth(b) P:UpdateFaction(b) P:UpdateCombat(b)
      if b then P:AuraUnit(b.def.id) end
    end)
  end
  each("UNIT_HEAL_PREDICTION", function(b) P:UpdateHeals(b) end)
  for _, ev in ipairs({ "UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_HEAL_ABSORB_AMOUNT_CHANGED" }) do
    if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid(ev) then
      each(ev, function(b) P:UpdateAbsorbs(b) end)
    end
  end
  each("UNIT_PORTRAIT_UPDATE", function(b) P:UpdatePortrait(b) end)
  each("UNIT_MODEL_CHANGED", function(b) P:UpdatePortrait(b) end)
  each("UNIT_TARGET", function(_, u)
    P:UpdateUnit(u == "target" and "targettarget" or "focustarget")
  end, { "target", "focus" })
  each("UNIT_HAPPINESS", function(b) P:UpdateHappiness(b) end, { "pet" })
  each("UNIT_POWER_UPDATE", function() P:UpdateCombo(P.buttons.target) end, { "player" })

  -- Cast bars.
  -- The cost of your own casts on your power bar (channels pay theirs as they start, so they have none pending).
  ctx:RegisterUnitEvent("UNIT_SPELLCAST_START", "player", function(_, _, guid, spellId) P:CostStart(guid, spellId) end)
  ctx:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player", function(_, _, guid) P:CostEnd(guid, true) end)
  for _, ev in ipairs({ "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED",
                        "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_CHANNEL_STOP" }) do
    if ev ~= "UNIT_SPELLCAST_FAILED_QUIET" or (C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid(ev)) then
      ctx:RegisterUnitEvent(ev, "player", function(_, _, guid) P:CostEnd(guid, false, ev == "UNIT_SPELLCAST_CHANNEL_STOP") end)
    end
  end
  for _, unit in ipairs({ "player", "target", "focus" }) do
    local function check() P:CastCheck(P.casts[unit]) end
    for _, ev in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_DELAYED",
                          "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_INTERRUPTIBLE", "UNIT_SPELLCAST_NOT_INTERRUPTIBLE" }) do
      ctx:RegisterUnitEvent(ev, unit, check)
    end
    for _, ev in ipairs({ "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_FAILED" }) do
      ctx:RegisterUnitEvent(ev, unit, function() P:CastStop(P.casts[unit]) end)
    end
    ctx:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", unit, function() P:CastStop(P.casts[unit], true) end)
  end

  ctx:RegisterEvent("PLAYER_TARGET_CHANGED", function()
    P:UpdateUnit("target")
    P:UpdateUnit("targettarget")
    P:CastCheck(P.casts.target)
    P:AuraUnit("target")
  end)
  ctx:RegisterEvent("PLAYER_FOCUS_CHANGED", function()
    P:UpdateUnit("focus")
    P:UpdateUnit("focustarget")
    P:CastCheck(P.casts.focus)
    P:AuraUnit("focus")
  end)
  ctx:RegisterUnitEvent("UNIT_PET", "player", function() ctx:After(0.1, function() P:UpdateUnit("pet") end) end)
  -- Party members' pets and targets (the unit watch shows and hides those frames by itself).
  for i = 1, 4 do
    ctx:RegisterUnitEvent("UNIT_PET", "party" .. i, function()
      ctx:After(0.1, function() P:UpdateUnit("partypet" .. i) end)
    end)
    ctx:RegisterUnitEvent("UNIT_TARGET", "party" .. i, function() P:UpdateUnit("party" .. i .. "target") end)
  end
  ctx:RegisterEvent("PET_UI_UPDATE", function() P:UpdateHappiness(P.buttons.pet) end)
  -- Not on every client (this one reports combo points as player power, heard above).
  if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid("PLAYER_COMBO_POINTS") then
    ctx:RegisterEvent("PLAYER_COMBO_POINTS", function() P:UpdateCombo(P.buttons.target) end)
  end
  ctx:RegisterEvent("RAID_TARGET_UPDATE", function() for _, b in pairs(P.buttons) do P:UpdateIcons(b) end end)
  if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid("PLAYER_ROLES_ASSIGNED") then
    ctx:RegisterEvent("PLAYER_ROLES_ASSIGNED", function() for _, b in pairs(P.buttons) do P:UpdateRole(b) end end, { coalesce = 0.2 })
  end
  for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED" }) do
    ctx:RegisterEvent(ev, function() for _, b in pairs(P.buttons) do P:UpdateIcons(b) end end, { coalesce = 0.2 })
  end
  -- Party members joining, leaving, moving up a slot, or going out of reach of the client and back.
  for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PARTY_MEMBER_ENABLE", "PARTY_MEMBER_DISABLE" }) do
    if ev == "GROUP_ROSTER_UPDATE" or (C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid(ev)) then
      ctx:RegisterEvent(ev, function() P:UpdateParty() end, { coalesce = 0.1 })
    end
  end
  for _, ev in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_UPDATE_RESTING" }) do
    ctx:RegisterEvent(ev, function() P:UpdateIcons(P.buttons.player) end)
  end
  -- The test party is for setting up, not for a fight: it ends as combat starts (this event comes just before
  -- the lockdown; if it is too late, it ends when combat does).
  ctx:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    if P.partyTest then
      P.partyTest = false
      ctx:Secure(function() P:SyncPartyPreview() end)
    end
  end)
  ctx:RegisterEvent("SPELLS_CHANGED", function() wipe(spellNames) end, { coalesce = 0.5 })
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    P:UpdateAll()
    for id in pairs(P.auras) do P:AuraUnit(id) end
  end)
  -- Your own death, release and resurrection.
  for _, ev in ipairs({ "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
    ctx:RegisterEvent(ev, function() P:UpdateAll() end)
  end
  ctx:Listen("KS_MOVER_MODE", function(_, on)
    ctx:Secure(function()
      P.moverOn = on and true or false
      P:Preview(on)
      P:AuraPreview(on)
      P:SyncPartyPreview()
    end)
  end)

  -- Target of target and focus target get no events of their own: polled while shown.
  ctx:Ticker(0.2, function()
    P:UpdateUnit("targettarget", true)
    P:UpdateUnit("focustarget", true)
    for _, b in ipairs(P.partyMinis or {}) do
      if b.def.polled then P:UpdateFrame(b, true) end
    end
    P:AuraSight("target")
    P:AuraSight("focus")
    for _, a in pairs(P.partyAuras) do P:PartyAuraSight(a) end
    for _, b in pairs(P.buttons) do P:UpdateRange(b) end
  end)
  self:RegisterAuraEvents(ctx)
end

-- Lifecycle -------------------------------------------------------------------------------------------------------
function P:OnEnable(ctx)
  self:MigrateSettings()
  self.ctx = ctx
  self.buttons = self.buttons or {}
  self.casts = self.casts or {}
  self.made = self.made or {}
  self.auras = self.auras or {}
  self.partyAuras = self.partyAuras or {}
  self.restyleQueue = {}
  self:RegisterEvents(ctx)
  ctx:Themed(nil, function()
    for _, b in pairs(P.buttons) do P:ApplyLook(b) end
    for _, cb in pairs(P.casts) do P:LayoutCast(cb) end
    for _, a in pairs(P.auras) do P:RestyleAuras(a) end
    for _, a in pairs(P.partyAuras) do P:RestyleAuras(a) end
  end)
  -- What other plugins can hang on these frames.
  ctx:Provide("unit.frames", {
    PowerBar = function(id)
      local b = P.buttons[id or "player"]
      return b and b.enabled and b.power or nil
    end,
  })
  -- Secure frames are made and changed only out of combat; a reload in combat shows them when it ends.
  ctx:Secure(function() P:ApplyFrames() P:UpdateAll() end)
end

function P:OnDisable(ctx)
  local function off()
    for _, b in pairs(P.buttons) do
      P:Unwatch(b)
      b.preview = nil
      b:Hide()
    end
    if P.partyHolder then UnregisterAttributeDriver(P.partyHolder, "state-visibility") end
    P.partyTest, P.partyPreviewOn, P.moverOn = false, false, false
    for _, cb in pairs(P.casts) do
      cb:SetScript("OnUpdate", nil)
      cb:Hide()
    end
    P:AurasOff()
    P:RestoreBlizzard()
  end
  -- Not ctx:Secure: the plugin's queue is dropped on disable, and this must still run after combat.
  K:Internals().Guard:Secure(nil, off)
end

local LOOK_KEYS = { look = true, portrait = true, healthColor = true, healthCustom = true, trail = true, bgAlpha = true,
  lowHealth = true, lowHealthAt = true, lowHealthColor = true, powerColor = true, powerCustom = true,
  lowPower = true, lowPowerAt = true, lowPowerColor = true,
  healthText = true, healthTemplate = true, powerText = true, level = true, incomingHeals = true, absorbs = true, tappedTag = true, tappedColor = true,
  combatGlow = true, combatIcon = true, factionIcon = true, leaderIcon = true, raidIcon = true, comboPoints = true,
  petHappiness = true, portraitSide = true, percent = true, sideColumn = true, tileBand = true, tileEdge = true, classIcon = true,
  posClass = true, posFaction = true, posState = true, posLeader = true, posRaid = true, posCombo = true,
  castIcon = true, castTime = true, castPos = true, textStyle = true, nameFormat = true,
  castColor = true, channelColor = true, lockedColor = true, roleIcon = true, posRole = true,
  width = true, hpH = true, ppH = true, nameSize = true, valueSize = true, iconSize = true, castH = true }

function P:OnSettingChanged(ctx, key)
  key = P.BaseKey(key) -- "player.look", "all-big.width": as the setting they stand for
  if key == "castPos" then
    ctx:Secure(function() P:ApplyFrames() end)
  end
  if LOOK_KEYS[key] then
    for _, b in pairs(self.buttons) do
      self:ApplyLook(b)
      if b.preview then self:FillPreview(b) end
    end
    for id, cb in pairs(self.casts) do
      if cb.attached then self:PlaceCast(id) else self:LayoutCast(cb) end
    end
    self:RefitAll()
    -- The aura icons' edge follows the look (restyled now, or once auras aren't secret).
    if key == "look" then
      ctx:Secure(function()
        for _, a in pairs(P.auras) do P:ConfigureAuras(a) end
        for _, a in pairs(P.partyAuras) do P:ConfigurePartyDebuffs(a) end
      end)
    end
  elseif key == "visibility" or key == "idleAlpha" then
    self:ApplyVisibility()
  elseif key == "rangeFade" or key == "rangeAlpha" then
    for _, b in pairs(self.buttons) do
      if b.preview then self:FillPreview(b) else self:UpdateRange(b) end
    end
  elseif key == "hideBlizzard" or key:find("^cast") or (key:find("^show") and key ~= "showTooltip")
      or key == "auraFilter" or key == "auraPlayer" or key == "auraTarget" or key == "auraFocus" or key == "auraParty"
      or key:find("^party") then
    ctx:Secure(function() P:ApplyFrames() P:UpdateAll() end)
  elseif key:find("^aura") then
    ctx:Secure(function()
      for _, a in pairs(P.auras) do P:ConfigureAuras(a) end
      for _, a in pairs(P.partyAuras) do P:ConfigurePartyDebuffs(a) P:PartyAuraUnit(a) end
    end)
  end
end
