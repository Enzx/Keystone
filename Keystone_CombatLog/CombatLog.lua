-- Keystone plugin: Combat Log. An on-screen log of the fight that reads at a glance: one line per thing that
-- happened, the game's icons and colors, repeats and ticks folded, a summary when the fight ends and a recap when
-- you die (docs/COMBATLOG.md).
--
-- What the log can show depends on what this client gives addons, which a probe finds out at login and on every
-- zone change (Sources.lua): the full combat log where it isn't restricted (Full mode), else your own events and
-- your target's (Player events mode). Nothing the client hides is guessed: lines simply have fewer parts.
--
-- Files: Model.lua (pure: lines, merging, totals, recap, the game's messages), CombatLog.lua (this: the plugin,
-- settings, routes, commands), Sources.lua (the probe and the events of each mode), Panel.lua (the panel, header,
-- scrolling, clicks, recap card), Lines.lua (one line's look and tooltip), Sample.lua (a sample fight to judge the
-- look by).
local _, C = ...
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("combat.log")
P.title = "Combat Log"
P.defaults = { filter = "all" } -- ctx.db: the header's filter tab
C.Plugin = P
C.PANEL = "combat.log"

local FULL_ONLY = "this client has no full combat log here"
local function fullOnly() return P.mode == "player", FULL_ONLY end
local function playerOnly() return P.mode == "full", "the full combat log shows each spell on its hit" end
local function needsAmounts() return P:AmountsHidden(), "the game hides the amounts here" end

-- Off when the toggle under key is off.
local function needs(key, label)
  return function(_, get) return not get(key), "turn on " .. label .. " first" end
end

-- A note for rows that show less in Player events mode.
local function playerNote(text)
  return function() if P.mode == "player" then return text end end
end

-- "What it shows": one toggle per kind of line (Model.Category).
local SHOWS = {
  { id = "done", label = "Your damage", hint = "your hits and your pet's", note = "here: hits on your target, with no attacker" },
  { id = "taken", label = "Damage you take", note = "here: with no attacker or spell" },
  { id = "heal", label = "Healing", hint = "on you, and yours on others", note = "here: healing on you, with no healer" },
  { id = "miss", label = "Misses and avoids", hint = "dodge, parry, block, resist, immune" },
  { id = "casts", label = "Your casts", hint = "a line when a cast of yours goes off", disabled = playerOnly },
  { id = "group", label = "The group's fights", hint = "others' hits and heals, dimmed", default = true, disabled = fullOnly },
  { id = "interrupts", label = "Interrupts", note = "here: your target's casts that were stopped, not by whom" },
  { id = "deaths", label = "Deaths", note = "here: yours only" },
  { id = "kills", label = "Kills and XP" },
  { id = "loot", label = "Loot and money", hint = "yours, after the fight" },
  { id = "rep", label = "Reputation and skill", default = false },
}
C.SHOWS = SHOWS

local showToggles = {}
for _, item in ipairs(SHOWS) do
  showToggles[#showToggles + 1] = { key = "show_" .. item.id, type = "toggle", label = item.label,
    default = item.default ~= false, hint = item.hint, disabled = item.disabled,
    note = item.note and playerNote(item.note) or nil, refresh = "redraw" }
end

local SECONDS = function(list)
  local values = {}
  for _, n in ipairs(list) do values[#values + 1] = { value = n, text = n .. " s" } end
  values[#values + 1] = { value = 0, text = "Off" }
  return values
end

-- Sections (DESIGN-LANGUAGE §9.1): Look (the look, layout, spacing, each text with its color), Content (what it
-- shows, the time, the filter tabs), Reading (what is merged, folded and made to stand out), then Clicks,
-- Visibility, Advanced.
P.options = {
  K.Options.Header("Look"),
  K.Options.Element(C.PANEL),
  { key = "layout", type = "select", label = "Layout", default = "one",
    values = { { value = "one", text = "One list" }, { value = "two", text = "Two columns" } },
    hint = "Two columns: what you do on the left, what you take on the right", refresh = "layout" },
  { key = "lineHeight", type = "select", label = "Line height", default = "comfortable",
    values = { { value = "compact", text = "Compact" }, { value = "comfortable", text = "Comfortable" }, { value = "roomy", text = "Roomy" } },
    hint = "how many lines fit is the panel's height: size it in the mover", refresh = "layout" },
  -- Names and spells; the amounts have their own block, drawn in the number face so digits don't jump. Each text's
  -- color sits right under its block.
  K.Options.Text("name", { label = "Name text", defaults = { size = 12 }, sizeRange = { min = 8, max = 20 }, refresh = "layout",
    hints = { size = "8 to 20" } }),
  { key = "classNames", type = "toggle", label = "Names in class colors", default = true,
    hint = "players in their class colors; creatures in the game's reaction colors either way", refresh = "redraw" },
  K.Options.Text("amount", { label = "Amount text", fields = { "font", "size", "style" }, defaults = { size = 12 },
    sizeRange = { min = 8, max = 20 }, refresh = "layout", hints = { font = "the number face unless you pick one" } }),
  { key = "amountColor", type = "select", label = "Amount color", default = "school",
    values = { { value = "school", text = "School" }, { value = "direction", text = "Direction" }, { value = "white", text = "White" } },
    hint = "School: the game's spell school colors; Direction: the line's stripe color", refresh = "redraw" },

  K.Options.Header("Content"),
  { type = "group", label = "What it shows", children = showToggles },
  { key = "time", type = "select", label = "Time", default = "fight",
    values = { { value = "fight", text = "Fight time" }, { value = "clock", text = "Clock" }, { value = "off", text = "Off" } },
    hint = "Fight time: since the fight began (0:12); Clock: the time of day (14:05)", refresh = "layout" },
  { key = "tabs", type = "toggle", label = "Filter tabs", default = true,
    hint = "All, Done, Taken, Healing and Key in the log's header", refresh = "layout" },

  K.Options.Header("Reading"),
  { key = "merge", type = "toggle", label = "Merge repeats", default = true,
    hint = "the same spell on the same target within the merge window becomes one line with ×n", refresh = "redraw" },
  { key = "fold", type = "toggle", label = "Fold periodic ticks", default = true, disabled = fullOnly,
    hint = "a damage or healing over time becomes one line that counts up", refresh = "redraw" },
  { key = "crits", type = "select", label = "Crits", default = "star",
    values = { { value = "star", text = "Star and larger" }, { value = "larger", text = "Larger" }, { value = "off", text = "Off" } },
    hint = "Star and larger: a star before a crit's amount, drawn 2 points larger; Larger: no star", refresh = "redraw" },
  { key = "bigHits", type = "toggle", label = "Big hits", default = true, disabled = needsAmounts,
    hint = "an amount almost twice the fight's average is drawn larger", refresh = "redraw" },
  { key = "bars", type = "toggle", label = "Amount bars", default = true, disabled = needsAmounts,
    hint = "a faint bar behind the line: its share of the fight's biggest hit", refresh = "redraw" },
  { key = "summary", type = "toggle", label = "Fight summary", default = true,
    hint = "a line when a fight ends: its length, done, taken and healed",
    note = function()
      if P:AmountsHidden() then return "here: the fight's length only; the game hides the amounts" end
      if P.mode == "player" then return "here: without Done; the game doesn't say who hit your target" end
    end, refresh = "redraw" },
  { key = "recap", type = "toggle", label = "Death recap", default = true,
    hint = "when you die, the hits of the last seconds; it opens again from the death line", refresh = "redraw" },

  K.Options.Header("Clicks"),
  { key = "clickPause", type = "toggle", label = "Left-click: pause the log", default = true,
    hint = "the lines stay where they are until you click again; a count shows what came meanwhile", refresh = "redraw" },
  { key = "clickLink", type = "toggle", label = "Shift-click: link the line to chat", default = true,
    hint = "the line's text into the chat's input box", refresh = "redraw" },
  { key = "clickClear", type = "toggle", label = "Ctrl-click: clear the log", default = true, hint = "with Undo", refresh = "redraw" },

  K.Options.Header("Visibility"),
  K.Options.Visibility("show", { refresh = "visibility" }),
  K.Options.IdleOpacity({ refresh = "visibility" }),
  -- Off by default: fading is something the player turns on (DESIGN-LANGUAGE §9.1; owner, 2026-11-27).
  { key = "fadeAfter", type = "select", label = "Fade lines after", default = 0, values = SECONDS({ 10, 15, 30, 60 }),
    hint = "out of combat, older lines fade away until the mouse is over the log", refresh = "redraw" },
  K.Options.Tooltip(),
  K.Options.TooltipCombat(),
  K.Options.ResetPosition(C.PANEL),

  K.Options.Header("Advanced"),
  { key = "history", type = "range", label = "History kept", min = 100, max = 2000, step = 100, default = 500,
    hint = "lines; older ones are dropped", refresh = "history" },
  { key = "mergeWindow", type = "range", label = "Merge window", min = 1, max = 5, step = 0.5, default = 2.5,
    hint = "seconds between two hits that still merge", requires = "merge", refresh = "redraw" },
  { key = "sources", type = "execute", label = "What this client gives", buttonText = "Print to chat",
    hint = "the log's sources here, from the last probe", func = function() P:PrintProbe() end },
}

-- Whether the game hides the amounts of the hits on you here (Player events mode), from what arrived this session, or
-- before the first one, from the last session's probe. Totals, big hits and amount bars need them plain.
function P:AmountsHidden()
  if self.mode ~= "player" then return false end
  local function hidden(seen)
    local uc = seen and seen.unitCombat
    if not uc then return nil end
    local plain, secret = uc["player:plain"] or 0, uc["player:secret"] or 0
    if plain + secret == 0 then return nil end
    return plain == 0
  end
  local now = hidden(self.seen)
  if now ~= nil then return now end
  return hidden(self.lastSeen) or false
end

-- Settings read on every event and every line drawn, kept in a table (Options read once per change).
function P:ReadOptions()
  local ctx = self.ctx
  local o = self.opts or {}
  o.merge, o.fold = ctx:Get("merge"), ctx:Get("fold") and self.mode ~= "player"
  o.window, o.foldWindow = ctx:Get("mergeWindow") or 2.5, 4
  o.bigHits, o.bars, o.recap = ctx:Get("bigHits"), ctx:Get("bars"), ctx:Get("recap")
  o.amountColor, o.classNames, o.crits = ctx:Get("amountColor"), ctx:Get("classNames"), ctx:Get("crits")
  o.time, o.tabs, o.two = ctx:Get("time"), ctx:Get("tabs"), ctx:Get("layout") == "two"
  o.fadeAfter = tonumber(ctx:Get("fadeAfter")) or 0
  o.clickPause, o.clickLink, o.clickClear = ctx:Get("clickPause"), ctx:Get("clickLink"), ctx:Get("clickClear")
  local show = o.show or {}
  for _, item in ipairs(SHOWS) do show[item.id] = ctx:Get("show_" .. item.id) and true or false end
  -- In Full mode your casts are on their hits; in Player events mode the group's fights aren't there.
  if self.mode == "full" then show.casts = false end
  show.summary = ctx:Get("summary") and true or false
  o.show = show
  self.opts = o
  return o
end

-- Lifecycle -------------------------------------------------------------------------------------------------------
function P:OnEnable(ctx)
  self.ctx = ctx
  self.state = C.Model.New(ctx:Get("history"))
  self.paused = false
  self:ReadOptions()
  self:BuildPanel(ctx)
  self:SourcesEnable(ctx)
  self:ReadOptions()
  self:Restyle()
end

function P:OnDisable()
  self:SampleStop()
  self:SourcesDisable()
  self.mode = nil
end

-- Setting changes (the option's refresh names the route).
P.routes = {
  layout = function(self) self:ReadOptions() self:Layout() end,
  redraw = function(self) self:ReadOptions() self:Restyle() end,
  visibility = function(_, ctx) ctx:ApplyPanelVisibility(C.PANEL) end,
  history = function(self, ctx)
    self.state.max = ctx:Get("history")
    C.Model.Trim(self.state)
    self:Redraw()
  end,
}

-- /ks combat probe | test | clear
P.commands = {
  probe = function() P:Reprobe() P:PrintProbe() end,
  test = function() P:SampleStart() end,
  clear = function() P:Clear() end,
}

-- One line to the chat frame, as the host's own commands print.
function P:Print(text)
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff5b8cffKeystone|r Combat Log: " .. text) end
end
