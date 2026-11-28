-- Keystone plugin: status bar. One row of short readings along the screen edge (or floating), rebuilt from
-- the ideas of ForeverPlus's info bar: hearthstone, zone, coordinates, gold across characters, free bag
-- slots, durability, ammunition, currencies, XP per hour and time to level, latency, frame rate, volume and the
-- clock, each with a tooltip and a click. Keystone's own: full width at the top or bottom edge, two groups
-- (left and right of "|" in the order), the XP bar shown inside it when the XP Bar plugin is on, and two element
-- looks (ARCHITECTURE §9.1), picked in the mover's style popover: Match theme (the theme's background with an
-- edge line, or a frame when floating) and Minimal (no background, no edge line), with a background and border of
-- its own under Advanced.
--
-- Clicks that open the client's own windows (world map, stopwatch, calendar) or use the hearthstone go
-- through secure buttons laid over the cells from outside the bar, out of combat only, so nothing of the
-- client's is called in Keystone's name.
--
-- The files, by responsibility: Pack.lua (the pure parts: layout, order, tiers), StatusBar.lua (this one: the
-- plugin, its settings, routes and lifecycle, and when each cell is read), Readings.lua (reading the client: each
-- cell's text and icon), Tooltips.lua (each cell's tooltip), Cells.lua (the bar: building, looks, the row, the XP
-- bar's slot, clicks), Secure.lua (the secure buttons over the cells).
local _, S = ...
local Pack = S.Pack
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("status.bar")
P.title = "Status Bar"
P.globalDefaults = { gold = {} }
S.Plugin = P

-- Items: id, label (options and tooltips), short (label on the bar), on (shown by default).
local ITEMS = {
  { id = "hearth", label = "Hearthstone", short = "Home", on = true },
  { id = "zone", label = "Zone", short = "Zone", on = true },
  { id = "coords", label = "Coordinates", short = "Pos", on = true },
  { id = "gold", label = "Gold", short = "Gold", on = true },
  { id = "bags", label = "Free bag slots", short = "Bags", on = true },
  { id = "durability", label = "Durability", short = "Dur", on = true },
  { id = "ammo", label = "Ammunition", short = "Ammo", on = true },
  { id = "honor", label = "Honor points", short = "Honor", on = false },
  { id = "favor", label = "Merchant's Favor", short = "Favor", on = false },
  { id = "xpRate", label = "XP per hour", short = "XP/h", on = false },
  { id = "xpTime", label = "Time to level", short = "Level in", on = false },
  { id = "latency", label = "Latency", short = "MS", on = true },
  { id = "fps", label = "Frame rate", short = "FPS", on = true },
  { id = "volume", label = "Volume", short = "Vol", on = false },
  { id = "time", label = "Time", short = "Time", on = true },
}
local BY_ID, KNOWN, ORDER_ITEMS = {}, {}, {}
for _, item in ipairs(ITEMS) do
  BY_ID[item.id] = item
  KNOWN[#KNOWN + 1] = item.id
  ORDER_ITEMS[#ORDER_ITEMS + 1] = { value = item.id, text = item.label }
end
S.ITEMS, S.BY_ID, S.KNOWN = ITEMS, BY_ID, KNOWN
S.DEFAULT_ORDER = "hearth, zone, coords | gold, bags, durability, ammo, honor, favor, xpRate, xpTime, latency, fps, volume, time"

-- When each cell is read (A13 of the 2026-11-27 review). The cells that change with time are read on the clock, each
-- every so many seconds; the others when the game says they changed (EVENT_CELLS). A slow refresh reads them all
-- now and then, in case an event never came.
local TIMED = { { "hearth", 1 }, { "fps", 1 }, { "time", 1 }, { "latency", 5 }, { "xpRate", 5 }, { "xpTime", 5 } }
local SAFETY = 15
local COORDS_EVERY = 0.25
local EVENT_CELLS = {
  PLAYER_MONEY = { "gold" },
  BAG_UPDATE_DELAYED = { "bags", "ammo", "hearth" },
  BAG_UPDATE_COOLDOWN = { "hearth" },
  UPDATE_INVENTORY_DURABILITY = { "durability" },
  UNIT_INVENTORY_CHANGED = { "ammo", "durability" },
  -- The coordinates too: their quick clock reads them only while their cell shows, so a cell hidden for want of a
  -- position (no map there) comes back here.
  ZONE_CHANGED = { "zone", "coords" },
  ZONE_CHANGED_INDOORS = { "zone", "coords" },
  ZONE_CHANGED_NEW_AREA = { "zone", "coords" },
  HEARTHSTONE_BOUND = { "hearth" },
  CURRENCY_DISPLAY_UPDATE = { "honor", "favor" },
  CVAR_UPDATE = { "volume" },
}
-- The XP bar can come, go or hide itself (at max level): the status bar takes it in or gives its slot back then.
local XP_EVENTS = { "PLAYER_LEVEL_UP", "ENABLE_XP_GAIN", "DISABLE_XP_GAIN" }

local function itemOn(item) return item.on end

-- What the XP bar's readings and slot need: something that provides xp.display (the XP Bar plugin).
local function noXPBar(ctx)
  return not (ctx and ctx:Has("xp.display")), "turn on the XP Bar plugin first"
end

local function needsStatusColors(_, get)
  return not get("statusColors"), "turn on Status colors first"
end

-- Between the groups along a screen edge the XP bar takes the space left over, so its width setting has no say.
local function fillsBetween(ctx, get)
  local off, why = noXPBar(ctx)
  if off then return off, why end
  return get("xpPlace") == "fill" and get("edge") ~= "off", "set XP bar place to At the start first"
end

-- The show toggles, one per item; they sit in the Order's rows (shows), so the page leaves the group out. The XP
-- readings come from the XP bar.
local SHOWS = K.Options.ItemToggles(ITEMS, "show_", itemOn, { refresh = "cells", hidden = true })
for _, o in ipairs(SHOWS) do
  if o.key == "show_xpRate" or o.key == "show_xpTime" then o.disabled = noXPBar end
end

-- Sections follow the design language (DESIGN-LANGUAGE §9.1): Look, Content, the XP bar, Clicks, Visibility. Rows
-- that follow the readings (a reading's own settings, the clicks) come in the readings' order (ITEMS).
-- refresh: the route a change runs (P.routes, at the end of the file); an option without one is read when used.
P.options = {
  K.Options.Header("Look"),
  K.Options.Element("status.bar"),
  { key = "edge", type = "select", label = "Screen edge", default = "TOP",
    values = { { value = "TOP", text = "Top" }, { value = "BOTTOM", text = "Bottom" }, { value = "off", text = "Off" } },
    hint = "full width along that edge, or drag it there in /ks move; Off: it floats, as wide as its readings",
    refresh = "span" },
  { key = "height", type = "range", label = "Height", min = 16, max = 40, step = 1, default = 22, refresh = "look" },
  K.Options.BackgroundOpacity({ refresh = "look",
    disabled = function()
      if P.look == "minimal" then return true, "Minimal has no background" end
      return P.advanced ~= nil and P.advanced.background ~= nil, "its own background is set: Advanced, in the mover"
    end }),
  { key = "icons", type = "toggle", label = "Icons", default = true, refresh = "look" },
  { key = "labels", type = "toggle", label = "Labels", default = false, hint = "short names before the values",
    refresh = "look" },
  { key = "statusColors", type = "toggle", label = "Status colors", default = true,
    hint = "readings that need a look stand out: latency, durability, ammo, bags, the hearthstone", refresh = "cells" },
  -- The cells' text: the readings and their labels (the labels keep their muted color).
  K.Options.Text("text", { label = "Text", sizeRange = { min = 8, max = 20 }, refresh = "look",
    hints = { size = "8 to 20, to fit the bar", color = "the readings; labels stay muted, status colors stay theirs" } }),

  K.Options.Header("Content"),
  { key = "order", type = "text", widget = "order", label = "Order", default = S.DEFAULT_ORDER, items = ORDER_ITEMS,
    shows = function(v) return "show_" .. v end,
    validate = function(v) return Pack.ValidOrder(v, KNOWN) end,
    hint = "Up and Down move a reading; Left from the bar's start, Right towards its end", refresh = "cells" },
  { type = "group", label = "Shows", children = SHOWS },
  -- Each reading's own settings, in the readings' order; muted while that reading is off.
  { type = "group", label = "Readings", children = {
    { key = "goldScope", type = "select", label = "Gold counts", default = "all",
      values = { { value = "all", text = "All characters" }, { value = "faction", text = "This faction" }, { value = "self", text = "This character" } },
      requires = "show_gold", refresh = "gold" },
    { key = "bagsFormat", type = "select", label = "Bag slots", default = "free",
      values = { { value = "free", text = "Free" }, { value = "both", text = "Free / total" } }, requires = "show_bags",
      refresh = "cells" },
    { key = "ammoWarn", type = "range", label = "Ammunition low below", min = 0, max = 2000, step = 50, default = 200,
      hint = "below this many the count stands out in the warning color",
      requires = "show_ammo", disabled = needsStatusColors, refresh = "cells" },
    { key = "clock", type = "select", label = "Clock", default = "local",
      values = { { value = "local", text = "Local time" }, { value = "realm", text = "Realm time" } }, requires = "show_time",
      refresh = "cells" },
    { key = "clock24", type = "toggle", label = "24-hour clock", default = true, requires = "show_time", refresh = "cells" },
  } },

  K.Options.Header("XP bar"),
  { key = "showXP", type = "toggle", label = "XP bar in the status bar", default = true,
    hint = "the XP Bar plugin's bar, in a slot of this one", disabled = noXPBar, refresh = "xp" },
  { key = "xpPlace", type = "select", label = "XP bar place", default = "fill",
    values = { { value = "fill", text = "Between the groups" }, { value = "start", text = "At the start" }, { value = "end", text = "At the end" } },
    requires = "showXP", disabled = noXPBar, refresh = "look" },
  { key = "xpWidth", type = "range", label = "XP bar width", min = 120, max = 900, step = 10, default = 360,
    requires = "showXP", disabled = fillsBetween, refresh = "look" },

  K.Options.Header("Clicks"),
  { key = "clickHearth", type = "toggle", label = "Hearthstone: use the hearthstone", default = true, requires = "show_hearth",
    refresh = "clicks" },
  { key = "clickMap", type = "toggle", label = "Coordinates: open the world map", default = true, requires = "show_coords",
    refresh = "clicks" },
  { key = "clickReload", type = "toggle", label = "Frame rate: reload the interface", default = false, requires = "show_fps",
    hint = "asks first" },
  { key = "clickMute", type = "toggle", label = "Volume: turn all sound off or on", default = true, requires = "show_volume",
    hint = "wheel: change the volume" },
  { key = "clickClock", type = "toggle", label = "Time: open the stopwatch", default = true, hint = "shift-click: open the calendar",
    requires = "show_time", refresh = "clicks" },

  K.Options.Header("Visibility"),
  K.Options.Visibility("show", { refresh = "visibility" }),
  K.Options.IdleOpacity({ refresh = "visibility" }),
  K.Options.Tooltip(),
  K.Options.TooltipCombat(),
  K.Options.ResetPosition("status.bar"),
}

-- Along a screen edge (full width), or floating.
function P:FullWidth() return self.ctx:Get("edge") ~= "off" end

-- Reading on the clock -----------------------------------------------------------------------------------------
local due = {}
-- The timed cells to read on the n-th second; one list, emptied each time.
local function dueAt(n)
  for i = #due, 1, -1 do due[i] = nil end
  for _, t in ipairs(TIMED) do
    if n % t[2] == 0 then due[#due + 1] = t[1] end
  end
  return due
end

-- The slow refresh: every cell, the XP bar's slot and the secure buttons, in case an event was missed.
function P:Safety()
  if self.frame and self.frame:IsVisible() then self:UpdateCells() end
  self:SyncXP()
  self:PlaceSecure()
end

-- Visibility ------------------------------------------------------------------------------------------------
function P:ApplySpan(ctx)
  ctx:SetPanelSpan("status.bar", self:FullWidth() and ctx:Get("edge") or nil)
  self:ApplyEdges()
  self:Relayout()
  if self.xpEmbedded then self.xpEmbedded.Placed() end
end

-- Lifecycle -------------------------------------------------------------------------------------------------------
function P:OnEnable(ctx)
  self.ctx = ctx
  self.overlays = self.overlays or {}
  self.secureWanted, self.secureTargets = {}, {}
  self.me, self.goldTotal = nil, nil
  ctx.global.gold = type(ctx.global.gold) == "table" and ctx.global.gold or {}

  ctx:Panel("status.bar", {
    title = "Status Bar", chrome = false, strata = "LOW",
    default = { point = "TOP", x = 0, y = -4, w = 600, h = ctx:Get("height") },
    visibility = ctx:Get("visibility"), fade = { idleAlpha = ctx:Get("idleAlpha"), delay = 4 },
    build = function(f) P:Build(f, ctx) end,
    onResize = function() P:Relayout() end,
    onSpanEdge = function(edge) if edge then ctx:Set("edge", edge) end end,
    -- The host draws the look on enable, on every change and theme change; its style popover (click the bar in
    -- /ks move) offers the looks, the quick options and the Advanced background and border, drawn by the shell
    -- (Cells.lua: ApplyLook).
    looks = S.LOOKS, quick = S.QUICK, advanced = { "background", "border" }, advancedArt = true,
    applyLook = function(_, look, advanced) P:SetElementLook(look, advanced) end,
  })
  self:ApplySpan(ctx)
  ctx:ApplyPanelVisibility("status.bar")

  local seconds = 0
  ctx:Ticker(1, function()
    seconds = seconds + 1
    if seconds % SAFETY == 0 then return P:Safety() end
    -- Hidden: nothing to read (the bar's OnShow refreshes at once).
    if P.frame and P.frame:IsVisible() then P:UpdateCells(false, dueAt(seconds)) end
  end)
  -- Coordinates change faster than the clock. Only while their cell can be seen: it is hidden when turned off,
  -- empty or left out of a narrow row, and not visible while the bar is hidden (OnShow catches up).
  ctx:Ticker(COORDS_EVERY, function()
    if P.cells and P.cells.coords:IsVisible() then P:UpdateCoords() end
  end)
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", function(_, initialLogin)
    if initialLogin or not K.Num(ctx.char.goldStart) then ctx.char.goldStart = K.Num(K.SafeCall(GetMoney)) end
    P:RecordGold()
    P:UpdateCells(true)
    P:SyncXP()
  end)
  for ev, ids in pairs(EVENT_CELLS) do
    if K.EventValid(ev) ~= false then
      ctx:RegisterEvent(ev, function()
        if ev == "PLAYER_MONEY" then P:RecordGold() end
        P:UpdateCells(false, ids)
        if ev == "BAG_UPDATE_DELAYED" then P:PlaceSecure() end -- the hearthstone may have come or gone
      end, { coalesce = 0.2 })
    end
  end
  for _, ev in ipairs(XP_EVENTS) do
    if K.EventValid(ev) ~= false then ctx:RegisterEvent(ev, function() P:SyncXP() end, { coalesce = 0.5 }) end
  end
  ctx:RegisterEvent("PLAYER_REGEN_ENABLED", function() P:PlaceSecure() end)
  -- The overlays can't be hidden in combat, and the lockdown starts only after this event: when the rules
  -- may hide the bar in combat, put them away now. PLAYER_REGEN_ENABLED places them again.
  ctx:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    if not InCombatLockdown() and ctx:RulesMayHide(ctx:Get("visibility"), "combat") then P:HideSecure() end
  end)
  -- Another provider of the XP bar, or none any more: the old one has given its bar back (or is gone).
  ctx:Listen("KS_PROVIDER_CHANGED", function(_, cap, id)
    if cap ~= "xp.display" then return end
    if id == nil then P.xpEmbedded = nil end
    ctx:After(0, function() P:SyncXP() P:Relayout() end)
  end)
  -- The XP bar hides itself at max level: take its slot back or give it again.
  ctx:Listen("KS_SETTING_CHANGED", function(_, pluginId, key)
    if pluginId == "xp.bar" and key == "hideAtMax" then P:SyncXP() end
  end)
  ctx:Listen("KS_MOVER_MODE", function(_, on)
    if on then P:HideSecure() else P:PlaceSecure() end
  end)
  self:RecordGold()
  self:UpdateCells(true)
  self:SyncXP()
end

function P:OnDisable(ctx)
  if self.xpEmbedded then
    local xp = self.xpEmbedded
    self.xpEmbedded = nil
    xp.Release()
  end
  ctx:SetPanelSpan("status.bar", nil)
  if InCombatLockdown() then ctx:Secure(function() P:HideSecure() end) else self:HideSecure() end
end

-- Setting changes ---------------------------------------------------------------------------------------------------
-- The host runs the route an option's refresh names (ARCHITECTURE §3.8).
P.routes = {
  span = function(self, ctx) self:ApplySpan(ctx) end,
  visibility = function(_, ctx) ctx:ApplyPanelVisibility("status.bar") end,
  xp = function(self) self:SyncXP() end,
  look = function(self) self:ApplyLook() end,
  cells = function(self) self:UpdateCells(true) end,
  gold = function(self)
    self:CountGold()
    self:UpdateCells(false, EVENT_CELLS.PLAYER_MONEY)
  end,
  clicks = function(self) self:PlaceSecure() end,
}
