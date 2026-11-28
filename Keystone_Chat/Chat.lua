-- Keystone plugin: Chat. Chat that sorts itself and reads at a glance: views with counts, a stripe and a chip in
-- the game's chat colors, class icons, link icons, repeats and channel noise folded, the game's own messages made
-- short, mentions and whisper conversations (docs/CHAT.md).
--
-- Where the lines come from (Sources.lua): the game's own chat windows keep running, hidden, so every line the
-- game would show (its formatting, filters, ignore list, channels, other addons' prints) reaches Keystone through
-- them, with its chat type and the event's arguments. Where the game hides chat from addons (a dungeon, a raid, an
-- encounter: the chat messaging lockdown), a line is shown as the game gave it and nothing in it is read.
--
-- Files: Model.lua (pure: categories, folding, views, tags, mentions, history), Chat.lua (this: the plugin,
-- settings, routes, commands, chat.frame), Sources.lua (the game's chat windows, the lockdown, the input box),
-- Lines.lua (one line's look, links and tooltips), Panel.lua (the panel, views, scrolling, whispers, the fold bar),
-- Tabs.lua (the player's own tabs and their editor), Sample.lua (sample lines to judge the look by).
local _, C = ...
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("chat")
P.title = "Chat"
P.defaults = { view = "all" } -- ctx.db: the view open; ctx.db.tabs: the player's own tabs (Model.TabStore)
C.Plugin = P
C.PANEL = "chat"

local LOCKED = "the game hides chat text in this instance"
local function readsText() return P.restricted == true, LOCKED end
local function needs(key, label)
  return function(_, get) return not get(key), "turn on " .. label .. " first" end
end

local SECONDS = function(list)
  local values = {}
  for _, n in ipairs(list) do values[#values + 1] = { value = n, text = n .. " s" } end
  values[#values + 1] = { value = 0, text = "Off" }
  return values
end

-- The views a player can leave out (All is always there).
local VIEW_TOGGLES = {
  { id = "talk", label = "Talk" }, { id = "guild", label = "Guild" }, { id = "whispers", label = "Whispers" },
  { id = "channels", label = "Channels" },
  { id = "game", label = "Game" }, { id = "mentions", label = "Mentions", hint = "shown only while there are any" },
}
local viewToggles = {}
for _, v in ipairs(VIEW_TOGGLES) do
  viewToggles[#viewToggles + 1] = { key = "view_" .. v.id, type = "toggle", label = v.label, default = true,
    hint = v.hint or C.Model.VIEW_HINT[v.id], refresh = "layout" }
end

-- Sections (DESIGN-LANGUAGE §9.1): Look (the look, line spacing, the message text and its color), Content (which
-- lines, and what each line shows), then the chat's own: Tabs and Input box (the two bars around the lines, whose
-- places meet), Reading and Mentions (what reads the text, muted in lockdown), then Clicks, Visibility, Advanced.
P.options = {
  K.Options.Header("Look"),
  K.Options.Element(C.PANEL),
  { key = "density", type = "select", label = "Line spacing", default = "compact",
    values = { { value = "compact", text = "Compact" }, { value = "cozy", text = "Cozy" } },
    hint = "Cozy: more room between lines and groups of lines", refresh = "layout" },
  K.Options.Text("msg", { label = "Message text", fields = { "font", "size", "style" }, defaults = { size = 13 },
    sizeRange = { min = 8, max = 24 }, refresh = "layout", hints = { size = "8 to 24" } }),
  { key = "textColor", type = "select", label = "Text color", default = "soft",
    values = { { value = "soft", text = "Soft" }, { value = "channel", text = "Channel" }, { value = "theme", text = "Theme" } },
    hint = "Soft: the chat color toward a grey; Channel: the game's look; the stripe and chip keep the full color",
    refresh = "redraw" },
  { key = "softWhite", type = "range", label = "Soft white", min = 50, max = 100, step = 1, default = 70, percent = true,
    hint = "how bright white chat (Say) is with Soft text; the other chats follow",
    disabled = function(_, get) return get("textColor") ~= "soft", "set Text color to Soft first" end,
    refresh = "redraw" },

  K.Options.Header("Content"),
  { key = "quiet", type = "toggle", label = "Channels quiet in a group", default = true,
    hint = "in a party, raid or instance, All counts public channels in one bar instead of showing them", refresh = "redraw" },
  { key = "notices", type = "toggle", label = "Channel notices", default = false,
    hint = "joining and leaving channels, and their changes", refresh = "options" },
  { key = "presence", type = "toggle", label = "Online and offline folded", default = true,
    hint = "people coming online within half a minute become one line", refresh = "redraw" },
  { key = "gameIn", type = "select", label = "Loot, money and XP shown in", default = "split",
    values = { { value = "split", text = "Combat Log in a fight" }, { value = "chat", text = "Chat too" },
      { value = "log", text = "Combat Log only" } },
    hint = "Combat Log in a fight: lines that come while you fight are the Combat Log's, the rest are here",
    disabled = function() return not K:IsActive("combat.log"), "turn on the Combat Log plugin first" end, refresh = "options" },
  { type = "group", label = "On each line", children = {
    { key = "time", type = "select", label = "Time", default = "gaps",
      values = { { value = "gaps", text = "On gaps" }, { value = "every", text = "On every line" }, { value = "off", text = "Off" } },
      hint = "On gaps: a divider with the clock at the top, after five quiet minutes and at least every ten minutes",
      refresh = "redraw" },
    { key = "chips", type = "select", label = "Chips", default = "short",
      values = { { value = "short", text = "Short" }, { value = "words", text = "Words" }, { value = "off", text = "Off" } },
      hint = "Short: S, Y, P, G, W and a channel's number (1, 2); Words: Say, Party, Guild, Trade; Off: the stripe only",
      refresh = "redraw" },
    { key = "chipLabels", type = "text", label = "Own chip labels", default = "", width = 300,
      validate = function(v) local ok, why = C.Model.ParseLabels(v) return ok ~= nil, why end,
      disabled = function(_, get) return get("chips") == "off", "set Chips to Short or Words first" end,
      hint = "name=label, by commas: Say=S, Trade=T, General=Gen, Officer=Of; an empty label (Yell=) takes that chip away",
      refresh = "redraw" },
    { key = "classIcons", type = "toggle", label = "Class icons", default = true, hint = "before the names of players", refresh = "redraw" },
    { key = "linkIcons", type = "toggle", label = "Link icons", default = true, hint = "an item's or spell's icon before its link",
      refresh = "redraw" },
  } },

  K.Options.Header("Tabs"),
  { key = "tabsPlace", type = "select", label = "Tabs place", default = "top",
    values = { { value = "top", text = "Top, inside" }, { value = "bottom", text = "Bottom, inside" },
      { value = "above", text = "Above the chat" }, { value = "below", text = "Below the chat" } },
    hint = "inside the chat's box or outside it; an input box on the same side stays outermost", refresh = "layout" },
  { key = "tabAlerts", type = "select", label = "Tab alerts", default = "count",
    values = { { value = "count", text = "Numbers" }, { value = "badge", text = "Badge only" }, { value = "off", text = "Off" } },
    hint = "for lines you haven't seen: Numbers: a count; Badge only: a dot, yellow for a whisper or a mention",
    note = function() return "right-click a tab to mute that tab alone" end, refresh = "redraw" },
  { type = "group", label = "Views", children = viewToggles },
  { key = "newTab", type = "execute", label = "Your own tabs", buttonText = "New tab",
    hint = "a tab with the chats and channels you pick; + by the tabs does the same; right-click one of yours to change it",
    func = function() P:OpenTabEditor() end },

  K.Options.Header("Input box"),
  { key = "inputPlace", type = "select", label = "Input box place", default = "below",
    values = { { value = "below", text = "Below the chat" }, { value = "above", text = "Above the chat" },
      { value = "inside", text = "Inside the chat" } },
    hint = "the game's own input box; Inside: at the chat's foot, the lines make room while you type",
    requires = "hideGame", refresh = "game" },
  { key = "inputLook", type = "select", label = "Input box look", default = "flat",
    values = { { value = "flat", text = "Match the chat" }, { value = "game", text = "Blizzard" }, { value = "minimal", text = "Minimal" } },
    hint = "Match the chat: a flat box whose edge takes the color of what you're typing in; Minimal: a line under the text",
    requires = "hideGame", refresh = "game" },
  { key = "inputHeight", type = "range", label = "Input box height", min = 18, max = 40, step = 1, default = 26,
    requires = "hideGame", refresh = "game" },
  K.Options.Text("input", { label = "Input text", fields = { "font", "size", "style" }, defaults = { size = 13 },
    sizeRange = { min = 8, max = 24 }, requires = "hideGame", refresh = "game", hints = { size = "8 to 24" } }),

  K.Options.Header("Reading"),
  { key = "grouping", type = "toggle", label = "Grouping by sender", default = true, disabled = readsText,
    hint = "lines from one person within two minutes share one name", refresh = "redraw" },
  { key = "repeats", type = "toggle", label = "Repeats folded", default = true, disabled = readsText,
    hint = "the same text from the same person within ten minutes becomes one line with ×n", refresh = "redraw" },
  { key = "tags", type = "toggle", label = "Trade tags", default = true, disabled = readsText,
    hint = "Selling, Buying and Group (with the dungeon) on public channel lines; the Channels view filters by them",
    refresh = "redraw" },
  { key = "urls", type = "toggle", label = "Web addresses", default = true, disabled = readsText,
    hint = "a click shows the address to copy", refresh = "redraw" },

  K.Options.Header("Mentions"),
  { key = "mentionName", type = "toggle", label = "Your name", default = true, disabled = readsText,
    hint = "a line with your name is marked and lands in Mentions", refresh = "words" },
  { key = "keywords", type = "text", label = "Keywords", default = "", width = 300, disabled = readsText,
    hint = "words that count as mentioning you, separated by commas", refresh = "words" },
  { key = "mentionSound", type = "toggle", label = "Mention sound", default = true,
    hint = "a sound when a line mentions you", refresh = "options" },
  { key = "toasts", type = "toggle", label = "Whisper and mention toasts", default = true,
    hint = "a whisper or a mention while the chat is hidden or faded, with Reply", refresh = "options" },

  K.Options.Header("Clicks"),
  { key = "clickCopy", type = "toggle", label = "Ctrl-click: copy the line", default = true,
    hint = "the line's text in a box, ready for Ctrl+C", refresh = "options" },

  K.Options.Header("Visibility"),
  K.Options.Visibility("show", { refresh = "visibility" }),
  K.Options.IdleOpacity({ refresh = "visibility" }),
  { key = "fadeAfter", type = "select", label = "Fade old lines", default = 0, values = SECONDS({ 30, 60, 120, 300 }),
    hint = "older lines fade away until the mouse is over the chat", refresh = "redraw" },
  K.Options.Tooltip({ hint = "names and links; hold Shift to see them anyway" }),
  K.Options.TooltipCombat(),
  { key = "lineTips", type = "toggle", label = "Line tooltips", default = false,
    hint = "a line's time and clicks under the mouse; hold Shift to see them anyway", refresh = "options" },
  { key = "hideGame", type = "toggle", label = "Hide Blizzard's chat", default = true,
    hint = "the game's chat windows stay hidden while Keystone Chat runs; their settings are kept", refresh = "game" },
  K.Options.ResetPosition(C.PANEL),

  K.Options.Header("Advanced"),
  { key = "history", type = "toggle", label = "History across reloads", default = true,
    hint = "the newest plain lines are kept for this character; lines the game hid never are", refresh = "options" },
  { key = "historySize", type = "range", label = "History size", min = 50, max = 500, step = 50, default = 300,
    requires = "history", hint = "lines" },
  { key = "keep", type = "range", label = "Lines kept", min = 200, max = 3000, step = 100, default = 1000,
    hint = "in this session; older ones are dropped", refresh = "keep" },
  { key = "gameSettings", type = "execute", label = "The game's chat settings", buttonText = "Open",
    hint = "which channels and kinds of line reach the chat", func = function() P:OpenGameSettings() end },
  { key = "probe", type = "execute", label = "What this client gives", buttonText = "Print to chat",
    hint = "the chat restriction here, and what came hidden this session", func = function() P:PrintProbe() end },
}

-- Settings read on every line and every draw, kept in a table (read again on each change).
function P:ReadOptions()
  local ctx = self.ctx
  local o = self.opts or {}
  for _, key in ipairs({ "density", "textColor", "time", "classIcons", "linkIcons", "quiet", "gameIn", "presence",
    "notices", "grouping", "repeats", "tags", "urls", "mentionName", "mentionSound", "toasts", "clickCopy", "lineTips",
    "hideGame", "inputPlace", "inputLook", "history", "chips", "tabsPlace", "tabAlerts" }) do
    o[key] = ctx:Get(key)
  end
  o.fadeAfter = tonumber(ctx:Get("fadeAfter")) or 0
  o.softWhite = tonumber(ctx:Get("softWhite")) or 70
  o.labels = C.Model.ParseLabels(ctx:Get("chipLabels") or "") or {}
  o.views = o.views or {}
  for _, v in ipairs(VIEW_TOGGLES) do o.views[v.id] = ctx:Get("view_" .. v.id) and true or false end
  o.views.all = true
  self.opts = o
  self:ReadWords()
  return o
end

-- The words that mention you: your name (and its first part) and the keywords.
function P:ReadWords()
  local words = C.Model.Words(self.ctx:Get("keywords") or "")
  if self.opts.mentionName and self.me and self.me.short then
    words[#words + 1] = self.me.short:lower()
    local first = self.me.short:match("^(%S+)%s")
    if first then words[#words + 1] = first:lower() end
  end
  self.words = words
end

-- Lifecycle -------------------------------------------------------------------------------------------------------
function P:OnEnable(ctx)
  self.ctx = ctx
  self.modifiers = self.modifiers or {}
  self.state = C.Model.New(ctx:Get("keep"))
  self.lastRead, self.newAt, self.convRead = {}, {}, {}
  self:LoadTabs()
  self:ReadMe()
  self:ReadOptions()
  if self.opts.history and ctx.char then
    C.Model.Unpack(self.state, ctx.char.history)
    for _, view in ipairs(C.Model.VIEWS) do self.lastRead[view] = self.state.serial end
    for view in pairs(C.Model.tabs) do self.lastRead[view] = self.state.serial end
  end
  self:BuildPanel(ctx)
  self:SourcesEnable(ctx)
  ctx:Provide("chat.frame", self:ChatFrameImpl())
  ctx:RegisterEvent("PLAYER_LOGOUT", function() P:SaveHistory() end)
end

function P:OnDisable()
  self:SaveHistory()
  self:SampleStop()
  self:CloseTabEditor()
  self:SourcesDisable()
end

function P:SaveHistory()
  local ctx = self.ctx
  if not (ctx and ctx.char and self.state) then return end
  if ctx:Get("history") then
    ctx.char.history = C.Model.Pack(self.state, ctx:Get("historySize") or 300)
  else
    ctx.char.history = nil
  end
end

-- You, for "mine" and mentions.
function P:ReadMe()
  local name = K.Str(K.SafeCall(UnitName, "player"))
  self.me = { name = name, short = name and C.Short(name) or nil }
end

-- Setting changes (the option's refresh names the route).
P.routes = {
  layout = function(self) self:ReadOptions() self:Layout() end,
  redraw = function(self) self:ReadOptions() self:Restyle() end,
  words = function(self) self:ReadOptions() end,
  options = function(self) self:ReadOptions() end,
  visibility = function(_, ctx) ctx:ApplyPanelVisibility(C.PANEL) end,
  game = function(self)
    self:ReadOptions()
    self:ApplyGameChat()
    self:Redraw()
  end,
  keep = function(self, ctx)
    self.state.max = ctx:Get("keep")
    C.Model.Trim(self.state)
    self:Redraw()
  end,
}

-- /ks chat probe | test | clear
P.commands = {
  probe = function() P:PrintProbe() end,
  test = function() P:SampleStart() end,
  clear = function() P:Clear() end,
}

-- chat.frame for other plugins: modifiers change a plain message's text before it is shown; Print adds a line.
function P:ChatFrameImpl()
  local impl = {}
  local mods = self.modifiers
  function impl:AddModifier(fn)
    for i = 1, #mods do if mods[i] == fn then return end end
    mods[#mods + 1] = fn
  end
  function impl:RemoveModifier(fn)
    for i = #mods, 1, -1 do if mods[i] == fn then table.remove(mods, i) end end
  end
  function impl:Print(text, r, g, b)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(text, r, g, b) end
  end
  function impl:GetName() return "Keystone Chat" end
  return impl
end

-- A plain message through the modifiers other plugins registered.
function P:Modify(text)
  local mods = self.modifiers
  for i = 1, #mods do
    local ok, out = pcall(mods[i], text)
    if ok and type(out) == "string" then text = out end
  end
  return text
end

-- One line to the chat, as the host's own commands print.
function P:Print(text)
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff5b8cffKeystone|r Chat: " .. text) end
end
