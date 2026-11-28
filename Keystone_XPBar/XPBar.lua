-- Keystone plugin: XP bar.
-- Features ported from XPForever (MIT, by Palanim), rebuilt the Keystone way: quest XP ahead of the fill,
-- rested XP after it (own colors and opacity), segments, shaded fill, a glide with a level-up sequence, a
-- flash on gains, the bar text (chosen items: on mouseover, always or never) with a percentage that makes room
-- for it, the resting "Zzz" and a breathing golden glow, an info line (its own panel, docked above the bar),
-- session statistics on an active clock (XP per hour, time and kills to level), click actions, and hiding
-- Blizzard's own XP bar. Keystone's own: gain badges, count-up, level-up toast, visibility rules, idle fade,
-- and the element looks (ARCHITECTURE §9.1): Match theme (the theme's frame and bar, the Blizzard bar art on
-- Blizzard themes), Blizzard (the game's bar art on every theme), Bronze (WoW: Forever's action-bar style) and
-- Minimal (a thin line, no frame), picked in the mover's style popover with the bar's quick options.
--
-- The files, by responsibility: Stats.lua (the session statistics, pure), XPBar.lua (this one: the plugin, its
-- settings, routes, commands, visibility, the status bar's slot and the lifecycle), Session.lua (the session, the
-- quests and the readings), Bar.lua (the bar: building, looks, layout, fills and the glide), Texts.lua (the texts
-- on and around the bar, resting and the tooltip), Blizzard.lua (hiding the game's own XP bar).
local _, X = ...
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("xp.bar")
P.title = "XP Bar"
X.Plugin = P

local TICK = 5

-- Text items: shown on the bar (prefix "bar") and in the info line (prefix "info"). label: the settings' name;
-- short: the name on the screen, where space is tight (DESIGN-LANGUAGE §9.4: "XP/h" only there).
local ITEMS = {
  { id = "Level", label = "Level" },
  { id = "XP", label = "XP" },
  { id = "Remaining", label = "Remaining" },
  { id = "Percent", label = "Percent" },
  { id = "Quests", label = "Quests", color = "questColor" },
  { id = "Rested", label = "Rested", color = "restedColor" },
  { id = "Rate", label = "XP per hour", short = "XP/h" },
  { id = "Time", label = "Time to level", short = "Level in" },
  { id = "Kills", label = "Kills to level", short = "Kills" },
  { id = "Session", label = "Session" },
}
X.ITEMS = ITEMS
local BAR_ON = { Level = true, XP = true, Remaining = true, Rate = true, Time = true }
local INFO_ON = { Quests = true, Rested = true, Rate = true, Time = true, Kills = true }

local function barOn(item) return BAR_ON[item.id] end
local function infoOn(item) return INFO_ON[item.id] end

-- Inside the status bar the bar takes the status bar's rules, fade and place; the XP bar's own then reach only
-- the info line, so with the info line off they do nothing.
local function embeddedAlone(_, get)
  return P.embedded ~= nil and not get("infoEnabled"), "turn on Info line first: the bar follows the Status Bar's"
end

-- Sections follow the design language (DESIGN-LANGUAGE §9.1): Look, Content, the bar's own (Info line, Statistics,
-- Feedback), Clicks, Visibility. Each fill's color and opacity sit under the toggle that shows it, as a text's block
-- does. refresh: the route a change runs (P.routes, at the end of the file); an option without one redraws nothing
-- (it is read when it is used).
P.options = {
  K.Options.Header("Look"),
  K.Options.Element("xp.bar"),
  { key = "color", type = "color", label = "XP color", theme = "color.accent", refresh = "look" },
  { key = "showSegments", type = "toggle", label = "Segments", default = true, hint = "20 parts, like the default bar",
    refresh = "look" },
  { key = "lineThickness", type = "range", label = "Line thickness", min = 1, max = 8, step = 1, default = 3,
    hint = "the bar's height as a line", disabled = function() return P.look ~= "minimal", "set Look to Minimal first" end,
    refresh = "look" },
  { key = "shadedFill", type = "toggle", label = "Shaded fill", default = true, hint = "a shadow along the bottom of the fill",
    disabled = function() return P.blizzardLook, "Blizzard's bar art has its own shading" end, refresh = "look" },
  -- The bar's texts: the level, the side text, the percent and the bar text (one size smaller). Each keeps its own
  -- color until one is picked; the figures keep the number font.
  K.Options.Text("text", { label = "Text", sizeRange = { min = 8, max = 20 }, refresh = "look",
    hints = { font = "the words; the figures keep the number font", size = "level, side text and the text on the bar; 8 to 20" },
    over = { color = { inheritLabel = "each text's own" } } }),

  K.Options.Header("Content"),
  -- The fills ahead of the XP, each with its color and opacity (the color also writes Quests and Rested in the
  -- texts, so it stays live while the fill is off).
  { key = "showQuestXP", type = "toggle", label = "Quest XP", default = true, hint = "completed quests in your log",
    refresh = "fills" },
  { key = "questColor", type = "color", label = "Quest color", default = "FFB32E", hint = "the fill and the Quests reading",
    refresh = "look" },
  { key = "questAlpha", type = "range", label = "Quest opacity", min = 0.1, max = 1, step = 0.05, default = 0.45,
    requires = "showQuestXP", refresh = "look" },
  { key = "showRested", type = "toggle", label = "Rested XP", default = true, refresh = "fills" },
  { key = "restedColor", type = "color", label = "Rested color", default = "3894FF", hint = "the fill and the Rested reading",
    refresh = "look" },
  { key = "restedAlpha", type = "range", label = "Rested opacity", min = 0.1, max = 1, step = 0.05, default = 0.3,
    requires = "showRested", refresh = "look" },
  -- The texts around and on the bar.
  { key = "showLevel", type = "toggle", label = "Level", default = true, hint = "\"Lv 23\" to the left of the bar",
    refresh = "layout" },
  { key = "text", type = "select", label = "Side text", default = "cur",
    values = { { value = "cur", text = "Current / max" }, { value = "pct", text = "Percent" },
               { value = "left", text = "Remaining" }, { value = "none", text = "Off" } },
    hint = "the figures to the right of the bar", refresh = "layout" },
  { key = "showPercent", type = "toggle", label = "Percent on the bar", default = false,
    hint = "in the middle of the fill; gives way to the bar text", refresh = "texts" },
  { key = "barText", type = "select", label = "Bar text", default = "hover",
    values = { { value = "hover", text = "On mouseover" }, { value = "always", text = "Always" }, { value = "never", text = "Never" } },
    hint = "a line of the readings below, written over the bar", refresh = "barText" },
  { type = "group", label = "Bar text shows", children = K.Options.ItemToggles(ITEMS, "bar", barOn,
    { requires = { key = "barText", isNot = "never", reason = "set Bar text to On mouseover first" }, refresh = "barText" }) },
  { type = "group", label = "Resting", children = {
    { key = "restIcon", type = "toggle", label = "Zzz while resting", default = true, refresh = "resting" },
    { key = "restGlow", type = "toggle", label = "Golden glow while resting", default = true, refresh = "resting" },
  } },

  K.Options.Header("Info line"),
  { key = "infoEnabled", type = "toggle", label = "Info line", default = true,
    hint = "a line of readings above the bar, its own panel in the mover", refresh = "visibility" },
  K.Options.Text("info", { label = "Info line text", sizeRange = { min = 9, max = 20 }, requires = "infoEnabled",
    hints = { size = "9 to 20" }, refresh = "look" }),
  { type = "group", label = "Info line shows", children = K.Options.ItemToggles(ITEMS, "info", infoOn,
    { requires = "infoEnabled", refresh = "texts" }) },

  K.Options.Header("Statistics"),
  { key = "rateWindow", type = "select", label = "XP per hour over", default = 600,
    values = { { value = 300, text = "Last 5 minutes" }, { value = 600, text = "Last 10 minutes" },
               { value = 1800, text = "Last 30 minutes" }, { value = 0, text = "Whole session" } },
    hint = "active time only: idle time doesn't count", refresh = "texts" },
  { key = "resetSession", type = "execute", label = "Session", buttonText = "Reset session",
    func = function(ctx) P:ResetSession(ctx) end, hint = "with an Undo on the toast; /ks xp reset does the same" },

  -- What moves when XP comes in.
  K.Options.Header("Feedback"),
  { key = "animate", type = "toggle", label = "Animations", default = true, hint = "the fill glides and flashes on gains",
    refresh = "fills" },
  { key = "deltas", type = "toggle", label = "XP gain badges", default = true,
    hint = "\"+1,240 XP\" over the bar for each gain; quick gains add up in one" },
  { key = "badgePlace", type = "select", label = "Badge place", default = "fill",
    values = { { value = "fill", text = "At the fill's edge" }, { value = "start", text = "Start of the bar" },
               { value = "middle", text = "Middle of the bar" }, { value = "end", text = "End of the bar" } },
    hint = "where along the bar the badge appears", requires = "deltas" },
  { key = "levelToast", type = "toggle", label = "Level-up toast", default = true },

  K.Options.Header("Clicks"),
  { key = "clickInfo", type = "toggle", label = "Click: show or hide the info line", default = true },
  { key = "clickReset", type = "toggle", label = "Ctrl-click: reset session", default = true,
    hint = "with an Undo on the toast" },

  -- The fixed rows (DESIGN-LANGUAGE §9.1); Hide at max level, a condition on showing, sits after Idle opacity, where
  -- an element with range fading has it.
  K.Options.Header("Visibility"),
  K.Options.Visibility("show", { disabled = embeddedAlone, refresh = "visibility" }),
  K.Options.IdleOpacity({ disabled = embeddedAlone, refresh = "visibility" }),
  { key = "hideAtMax", type = "toggle", label = "Hide at max level", default = true,
    hint = "the bar and its info line, inside the status bar too", refresh = "maxLevel" },
  K.Options.Tooltip(),
  K.Options.TooltipCombat(),
  { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's XP bar", default = true,
    hint = "its frame too, while it shows XP; the game's reputation bar stays", refresh = "blizzard" },
  K.Options.ResetPosition("xp.bar", "xp.info", { disabled = embeddedAlone }),
}

-- /ks xp reset: the session starts over (with Undo), as the Reset session button and a ctrl-click do.
P.commands = {
  reset = function(ctx) P:ResetSession(ctx) end,
}

-- Visibility ------------------------------------------------------------------------------------------------
local function atMaxLevel()
  if IsPlayerAtEffectiveMaxLevel then return IsPlayerAtEffectiveMaxLevel() end
  local maxLevel = (GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion())
    or (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60
  return UnitLevel("player") >= maxLevel
end

local function xpDisabled() return IsXPUserDisabled and IsXPUserDisabled() or false end

function P:Hidden(ctx) return (ctx:Get("hideAtMax") and atMaxLevel()) or xpDisabled() end

-- Hidden at max level: quest XP, the clock and the texts can't matter until "Hide at max level" is turned off.
function P:Dormant(ctx) return ctx:Get("hideAtMax") and atMaxLevel() end

function P:ApplyVisibility(ctx)
  local hidden = self:Hidden(ctx)
  -- Embedded: the status bar's own rules and fade apply. Otherwise both panels follow the stored rules.
  ctx:ApplyPanelVisibility("xp.bar", { rules = hidden and "hide" or (self.embedded and "show" or nil) })
  ctx:ApplyPanelVisibility("xp.info", { rules = (hidden or not ctx:Get("infoEnabled")) and "hide" or nil })
end

-- Inside another panel (the status bar) -----------------------------------------------------------------
-- The bar fills the host's slot; its own position is kept for when it's released. The info line stays its
-- own panel: while the user hasn't placed it, it goes below the bar when the host is in the upper half
-- of the screen (a status bar along the top edge) and above it otherwise.
local INFO_ABOVE = { point = "BOTTOM", rel = "xp.bar", relPoint = "TOP", x = 0, y = 2, w = 300, h = 18 }
local INFO_BELOW = { point = "TOP", rel = "xp.bar", relPoint = "BOTTOM", x = 0, y = -4, w = 300, h = 18 }

function P:PlaceInfo(ctx)
  local below = false
  local host = self.embedded
  if host then
    local _, cy = host:GetCenter()
    below = cy and cy * host:GetEffectiveScale() > UIParent:GetHeight() * UIParent:GetEffectiveScale() / 2 or false
  end
  ctx:SetPanelDefault("xp.info", below and INFO_BELOW or INFO_ABOVE)
end

function P:Embed(ctx, host)
  self.embedded = host
  ctx:EmbedPanel("xp.bar", host)
  self:ApplyVisibility(ctx)
  self:Layout()
  self:PlaceInfo(ctx)
  self:Refresh(ctx)
end

function P:Release(ctx)
  if not self.embedded then return end
  self.embedded = nil
  ctx:ReleasePanel("xp.bar")
  self:ApplyVisibility(ctx)
  self:Layout()
  self:PlaceInfo(ctx)
  self:Refresh(ctx)
end

-- Lifecycle -------------------------------------------------------------------------------------------------------
function P:OnEnable(ctx)
  self.ctx = ctx
  -- Fresh on every enable: teardown emptied the hook lists, so each frame's hooks are added again.
  self.silenced = setmetatable({}, { __mode = "k" })
  self.dimmed = self.dimmed or setmetatable({}, { __mode = "k" })
  self.turnedIn, self.recentQuestXP, self.questXP, self.questCount = {}, {}, 0, 0
  self.reading, self.display, self.restedBefore = nil, nil, nil
  self.embedded = nil
  -- Moving events from before the disable are gone; a stale true would run the active clock while standing.
  self.moving = false
  self:StartSession(ctx, false)

  -- The host draws the look on enable, on every change and theme change (applyLook), and its style popover
  -- (click the bar in /ks move) offers the looks and quick options.
  ctx:Panel("xp.bar", {
    title = "XP Bar", chrome = "bare", resizable = true, minSize = { 160, 16 }, maxSize = { 2400, 48 },
    default = { point = "BOTTOM", x = 0, y = 4, w = 560, h = 26 },
    visibility = ctx:Get("visibility"), fade = { idleAlpha = ctx:Get("idleAlpha"), delay = 4 },
    build = function(f) P:Build(f, ctx) end,
    onResize = function() P:Layout() P:Refresh(ctx) end,
    -- advancedArt: its background and border are texture values (pictures, Off, the game's frames, a thin line),
    -- which W.SetShell draws (ApplyLook).
    looks = X.LOOKS, quick = X.QUICK, advanced = { "statusbar", "background", "border" }, advancedArt = true,
    applyLook = function(_, look, advanced) P:SetElementLook(look, advanced) end,
  })
  -- The info line is its own panel: docked above the bar by default, movable in the mover.
  ctx:Panel("xp.info", {
    title = "XP Info", chrome = false,
    default = INFO_ABOVE,
    build = function(f) P:BuildInfo(f, ctx) end,
    quick = X.INFO_QUICK,
    applyLook = function() P:ApplyInfoFont() end,
  })
  self:Layout()
  -- Embed/Release/Visible/Placed: hosts like the status bar; Snapshot: the readings (XP per hour, time to level).
  ctx:Provide("xp.display", {
    Wake = function() ctx:WakePanel("xp.bar") end,
    Embed = function(host) P:Embed(ctx, host) end,
    Release = function() P:Release(ctx) end,
    Placed = function() P:PlaceInfo(ctx) end,
    Visible = function() return not P:Hidden(ctx) end,
    Snapshot = function() return P.bar and P:Snapshot() or nil end,
  })

  local function update() P:Update(ctx) end
  ctx:RegisterEvent("PLAYER_XP_UPDATE", update)
  ctx:RegisterEvent("PLAYER_LEVEL_UP", function() ctx:After(0.2, update) end)
  ctx:RegisterEvent("UPDATE_EXHAUSTION", function() P:Refresh(ctx) end, { coalesce = 0.2 })
  ctx:RegisterEvent("ENABLE_XP_GAIN", function() P:ApplyVisibility(ctx) update() end)
  ctx:RegisterEvent("DISABLE_XP_GAIN", function() P:ApplyVisibility(ctx) end)
  -- The game's bars are there by now; their hooks hold them hidden from then on, so no timer needs to look again.
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", function(_, initialLogin)
    if initialLogin then self:StartSession(ctx, true) end
    P:ScanQuests()
    P:ApplyBlizzardBar(ctx)
    update()
  end)
  ctx:RegisterEvent("QUEST_LOG_UPDATE", function()
    if P:Dormant(ctx) then return end
    P:ScanQuests()
    P:Refresh(ctx)
  end, { coalesce = 0.5 })
  ctx:RegisterEvent("QUEST_TURNED_IN", function(_, questID, xpReward) P:OnQuestTurnedIn(ctx, questID, xpReward) end)
  ctx:RegisterEvent("PLAYER_STARTED_MOVING", function() P.moving = true P:TickClock(true) end)
  ctx:RegisterEvent("PLAYER_STOPPED_MOVING", function() P.moving = false P:TickClock(true) end)
  ctx:RegisterEvent("PLAYER_REGEN_DISABLED", function() P:TickClock(true) end)
  ctx:RegisterEvent("PLAYER_UPDATE_RESTING", function() P:UpdateResting() end)
  -- Time-based texts (XP per hour, time to level) and the active clock.
  ctx:Ticker(TICK, function()
    if not P:Dormant(ctx) then
      P:TickClock()
      P:RefreshTexts()
    end
  end)

  self:ScanQuests()
  self:ApplyVisibility(ctx)
  self:ApplyBlizzardBar(ctx)
  update()
  self:UpdateTextVisibility(true)
end

function P:OnDisable(ctx)
  self:Release(ctx)
  self:StopGlide()
  self:GiveBlizzardBack()
  self.reading, self.display = nil, nil
end

-- Setting changes ---------------------------------------------------------------------------------------------------
-- The host runs the route an option's refresh names (ARCHITECTURE §3.8).
P.routes = {
  look = function(self, ctx)
    self:ApplyLook(ctx)
    self:RefreshTexts()
  end,
  visibility = function(self, ctx) self:ApplyVisibility(ctx) end,
  -- Shown again at max level: catch up on what was skipped while dormant.
  maxLevel = function(self, ctx)
    self:ApplyVisibility(ctx)
    self:ScanQuests()
    self:Refresh(ctx)
  end,
  blizzard = function(self, ctx) self:ApplyBlizzardBar(ctx) end,
  resting = function(self) self:UpdateResting() end,
  barText = function(self)
    self:RefreshTexts()
    self:UpdateTextVisibility()
  end,
  texts = function(self) self:RefreshTexts() end,
  fills = function(self, ctx) self:Refresh(ctx) end,
  layout = function(self, ctx)
    self:Layout()
    self:Update(ctx)
  end,
}
