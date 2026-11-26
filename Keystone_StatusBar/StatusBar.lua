-- Keystone plugin: status bar. One row of short readings along the screen edge (or floating), rebuilt from
-- the ideas of ForeverPlus's info bar: hearthstone, zone, coordinates, gold across characters, free bag
-- slots, durability, ammunition, currencies, XP/h and time to level, latency, frame rate, volume and the
-- clock, each with a tooltip and a click. Keystone's own: full width at the top or bottom edge, two groups
-- (left and right of "|" in the order), the XP bar shown inside it when the XP Bar plugin is on, and two element
-- looks (ARCHITECTURE §9.1), picked in the mover's style popover: Match theme (the theme's background with an
-- edge line, or a frame when floating) and Minimal (no background, no edge line).
--
-- Clicks that open the client's own windows (world map, stopwatch, calendar) or use the hearthstone go
-- through secure buttons laid over the cells from outside the bar, out of combat only, so nothing of the
-- client's is called in Keystone's name.
local _, S = ...
local Pack = S.Pack
local K = LibStub("Keystone-1.0")
local F = K.Format
local P = K:NewPlugin("status.bar")
P.title = "Status Bar"
P.globalDefaults = { gold = {} }

local HEARTHSTONE = 6948
local GLOBAL_COOLDOWN = 2
local CURRENCY = { honor = 1792, favor = 3402 }
local TICK = 1
local CELL_ROUND = 4 -- cell widths grow in steps of this, so ticking numbers don't shake the row
local ICON_CROP = { 0.08, 0.92, 0.08, 0.92 }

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
local BY_ID, KNOWN = {}, {}
for _, item in ipairs(ITEMS) do BY_ID[item.id] = item KNOWN[#KNOWN + 1] = item.id end
local DEFAULT_ORDER = "hearth, zone, coords | gold, bags, durability, ammo, honor, favor, xpRate, xpTime, latency, fps, volume, time"

local function itemOn(item) return item.on end

-- Options that hang on another option besides the one in their requires.
local function needsStatusColors(ctx)
  return ctx ~= nil and not ctx:Get("statusColors"), "turn on Status colors first"
end

-- The XP bar section has nothing to carry while the XP Bar plugin is off.
local function noXPBar()
  return not K:IsActive("xp.bar"), "turn on the XP Bar plugin first"
end

-- Between the groups at full width the XP bar takes the space left over, so its width setting has no say.
local function fillsBetween(ctx)
  if noXPBar() then return noXPBar() end
  return ctx ~= nil and ctx:Get("xpPlace") == "fill" and ctx:Get("fullWidth"),
    "used at the start or end, or when the bar isn't full width"
end

-- Sections follow the design language: Look, Content, the XP bar, Clicks, Visibility. refresh: what a change redoes
-- (ROUTES, at the end of the file).
P.options = {
  K.Options.Header("Look"),
  { key = "fullWidth", type = "toggle", label = "Full width", default = true, hint = "along the top or bottom edge of the screen",
    refresh = "span" },
  { key = "edge", type = "select", label = "Screen edge", default = "TOP",
    values = { { value = "TOP", text = "Top" }, { value = "BOTTOM", text = "Bottom" } }, hint = "or drag it in /ks move",
    requires = "fullWidth", refresh = "span" },
  { key = "height", type = "range", label = "Height", min = 16, max = 40, step = 1, default = 22, refresh = "look" },
  K.Options.FontSize({ refresh = "look" }),
  { key = "icons", type = "toggle", label = "Icons", default = true, refresh = "look" },
  { key = "labels", type = "toggle", label = "Labels", default = false, hint = "short names before the values",
    refresh = "look" },
  { key = "statusColors", type = "toggle", label = "Status colors", default = true, hint = "green, yellow and red for latency, durability, ammo and the hearthstone",
    refresh = "look" },
  K.Options.BackgroundOpacity({ disabled = function() return P.look == "minimal", "Minimal has no background" end,
    refresh = "look" }),

  K.Options.Header("Content"),
  { key = "order", type = "text", label = "Order", default = DEFAULT_ORDER, width = 460,
    validate = function(v) return Pack.ValidOrder(v, KNOWN) end,
    hint = "these names, commas between: " .. table.concat(KNOWN, ", ")
      .. "; those before | sit on the left, after it on the right; names left out go at the end", refresh = "look" },
  { type = "group", label = "Shows", children = K.Options.ItemToggles(ITEMS, "show_", itemOn, { refresh = "look" }) },
  { key = "clock", type = "select", label = "Clock", default = "local",
    values = { { value = "local", text = "Local time" }, { value = "realm", text = "Realm time" } }, requires = "show_time",
    refresh = "look" },
  { key = "clock24", type = "toggle", label = "24-hour clock", default = true, requires = "show_time",
    refresh = "look" },
  { key = "goldScope", type = "select", label = "Gold counts", default = "all",
    values = { { value = "all", text = "All characters" }, { value = "faction", text = "This faction" }, { value = "self", text = "This character" } },
    requires = "show_gold", refresh = "look" },
  { key = "bagsFormat", type = "select", label = "Bag slots", default = "free",
    values = { { value = "free", text = "Free" }, { value = "both", text = "Free / total" } }, requires = "show_bags",
    refresh = "look" },
  { key = "ammoWarn", type = "range", label = "Ammo warning below", min = 0, max = 2000, step = 50, default = 200,
    requires = "show_ammo", disabled = needsStatusColors, refresh = "look" },

  K.Options.Header("XP bar"),
  { key = "showXP", type = "toggle", label = "XP bar in the status bar", default = true,
    hint = "the XP Bar plugin's bar, in a slot of this one", disabled = noXPBar, refresh = "xp" },
  { key = "xpPlace", type = "select", label = "XP bar place", default = "fill",
    values = { { value = "fill", text = "Between the groups" }, { value = "start", text = "At the start" }, { value = "end", text = "At the end" } },
    requires = "showXP", disabled = noXPBar, refresh = "look" },
  { key = "xpWidth", type = "range", label = "Width", min = 120, max = 900, step = 10, default = 360,
    requires = "showXP", disabled = fillsBetween, refresh = "look" },

  K.Options.Header("Clicks"),
  { key = "clickMap", type = "toggle", label = "Coordinates open the world map", default = true, requires = "show_coords" },
  { key = "clickClock", type = "toggle", label = "Time opens the stopwatch", default = true, hint = "shift-click: calendar",
    requires = "show_time" },
  { key = "clickHearth", type = "toggle", label = "Hearthstone: click to use", default = true, requires = "show_hearth" },
  { key = "clickReload", type = "toggle", label = "Frame rate: click to reload the UI", default = false, requires = "show_fps" },
  { key = "clickMute", type = "toggle", label = "Volume: click mutes, wheel changes", default = true, requires = "show_volume" },

  K.Options.Header("Visibility"),
  K.Options.Tooltip(),
  K.Options.Visibility("show", { refresh = "visibility" }),
  K.Options.IdleOpacity({ refresh = "visibility" }),
  K.Options.ResetPosition("status.bar"),
}

-- Reading the client ------------------------------------------------------------------------------------------
-- Some values come back "secret" on this client and raise on the first comparison: every number is
-- checked before use (K.IsSecret), and every call is protected.
local function num(v)
  if type(v) ~= "number" or K.IsSecret(v) then return nil end
  return v
end

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d = pcall(fn, ...)
  if not ok then return nil end
  return a, b, c, d
end

local function str(v)
  if type(v) ~= "string" or K.IsSecret(v) then return nil end
  return v ~= "" and v or nil
end

local color = F.Color

function P:Status(tier, text)
  if not self.ctx:Get("statusColors") or not tier then return text end
  local token = ({ good = "success", fair = "warning", poor = "danger" })[tier]
  return color(self.ctx:Theme():Hex(token), text)
end

local function itemIcon(id)
  local get = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
  return num(call(get, id))
end

-- Hearthstone -----------------------------------------------------------------------------------------------
local function hearthCount()
  return num(call((C_Item and C_Item.GetItemCount) or GetItemCount, HEARTHSTONE)) or 0
end

-- Seconds until it's ready, 0 when ready. The global cooldown (every cast puts the stone on ~1.5 s) is no wait.
local function hearthWait()
  local start, dur = call((C_Container and C_Container.GetItemCooldown) or GetItemCooldown, HEARTHSTONE)
  start, dur = num(start), num(dur)
  if not (start and dur) then return nil end
  if start <= 0 or dur <= GLOBAL_COOLDOWN then return 0 end
  return math.max(0, start + dur - GetTime())
end

-- Gold across characters --------------------------------------------------------------------------------
function P:Me()
  local name, surname = call(UnitNameUnmodified or UnitName, "player")
  local _, class = call(UnitClass, "player")
  return {
    key = K:CharKey(), name = (str(surname) and (name .. " " .. surname)) or str(name) or "?",
    class = str(class), faction = str((call(UnitFactionGroup, "player"))),
  }
end

function P:RecordGold()
  local copper = num(call(GetMoney))
  if not copper then return nil end
  local me = self.me or self:Me()
  self.me = me
  local gold = self.ctx.global.gold
  local entry = gold[me.key] or {}
  gold[me.key] = entry
  entry.copper, entry.name, entry.class, entry.faction, entry.seen = copper, me.name, me.class, me.faction, time()
  return copper
end

function P:GoldRecords()
  local me, scope = self.me or self:Me(), self.ctx:Get("goldScope")
  local list, total = {}, 0
  for key, entry in pairs(self.ctx.global.gold) do
    if type(entry) == "table" and num(entry.copper) then
      local r = { key = key, copper = entry.copper, name = entry.name or key, class = entry.class, faction = entry.faction }
      r.counted = Pack.CountsGold(r, scope, me)
      if r.counted then total = total + r.copper end
      list[#list + 1] = r
    end
  end
  table.sort(list, function(a, b) return a.copper > b.copper end)
  return list, total
end

local function repairCost()
  local get = C_TooltipInfo and C_TooltipInfo.GetInventoryItem
  if type(get) ~= "function" then return nil end
  local total, seen = 0, false
  for slot = 1, 18 do
    local data = call(get, "player", slot)
    local cost = type(data) == "table" and num(data.repairCost)
    if cost then seen, total = true, total + cost end
  end
  return seen and total or nil
end

-- Durability ------------------------------------------------------------------------------------------------
-- INVENTORY_ALERT_STATUS_SLOTS order: GetInventoryAlertStatus counts the pieces of the armor figure.
local ALERT_INDEX = { [1] = 1, [3] = 2, [5] = 3, [6] = 4, [7] = 5, [8] = 6, [9] = 7, [10] = 8, [16] = 9, [17] = 10, [18] = 11 }

local function wornPieces()
  local pieces = {}
  for slot = 1, 18 do
    local cur, max = call(GetInventoryItemDurability, slot)
    cur, max = num(cur), num(max)
    if cur and max and max > 0 then pieces[#pieces + 1] = { slot = slot, cur = cur, max = max, share = cur / max } end
  end
  return pieces
end

-- The game's own verdict: 0 fine, 1 damaged, 2 broken (its thresholds, not ours).
local function alertStatus(slot)
  local index = ALERT_INDEX[slot]
  return index and num(call(GetInventoryAlertStatus, index)) or 0
end

local ALERT_TIER = { [1] = "fair", [2] = "poor" }

-- Bags ------------------------------------------------------------------------------------------------------
local function bagSlots()
  local C = C_Container
  local numSlots = (C and C.GetContainerNumSlots) or GetContainerNumSlots
  local numFree = (C and C.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
  local free, total, special = 0, 0, {}
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local slots = num(call(numSlots, bag)) or 0
    if slots > 0 then
      local f, bagType = call(numFree, bag)
      f, bagType = num(f) or 0, num(bagType) or 0
      if bagType == 0 then
        free, total = free + f, total + slots
      else
        special[#special + 1] = { bag = bag, free = f, total = slots }
      end
    end
  end
  return free, total, special
end

local function bagName(bag)
  local toInv = (C_Container and C_Container.ContainerIDToInventoryID) or ContainerIDToInventoryID
  local slot = num(call(toInv, bag))
  local link = slot and str(call(GetInventoryItemLink, "player", slot))
  return link or ("Bag " .. bag)
end

-- Currencies ---------------------------------------------------------------------------------------------------
local function currency(id)
  local get = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo
  local info = call(get, id)
  if type(info) ~= "table" then return nil end
  return info
end

-- Zone ------------------------------------------------------------------------------------------------------
local ZONE_COLORS = { sanctuary = "68CCEF", arena = "FF1A1A", friendly = "1AFF1A", hostile = "FF1A1A", contested = "FFB300", combat = "FF1A1A" }

local function territory()
  local kind, _, faction = call((C_PvP and C_PvP.GetZonePVPInfo) or GetZonePVPInfo)
  return str(kind), str(faction)
end

-- Coordinates -------------------------------------------------------------------------------------------------
local function coords()
  local map = num(call(C_Map and C_Map.GetBestMapForUnit, "player"))
  if not map then return nil end
  local pos = call(C_Map.GetPlayerMapPosition, map, "player")
  if not pos then return nil end
  local x, y = call(pos.GetXY, pos)
  x, y = num(x), num(y)
  if not (x and y) or (x == 0 and y == 0) then return nil end
  return x * 100, y * 100
end

-- Volume ------------------------------------------------------------------------------------------------------
local function cvar(name) return (C_CVar and C_CVar.GetCVar or GetCVar)(name) end
local function setCVar(name, v) return (C_CVar and C_CVar.SetCVar or SetCVar)(name, v) end

local function masterVolume() return tonumber(cvar("Sound_MasterVolume")) or 1 end
local function muted() return cvar("Sound_EnableAllSound") == "0" end

-- The items: get() returns the bar text and an icon (file id or path), or nil to hide the cell -----
local ICONS = {
  zone = "Interface\\Icons\\INV_Misc_Map_01",
  coords = "Interface\\Icons\\Ability_Hunter_Pathfinding",
  gold = "Interface\\MoneyFrame\\UI-GoldIcon",
  bags = "Interface\\Icons\\INV_Misc_Bag_08",
  durability = "Interface\\Icons\\Trade_BlackSmithing",
  ammo = "Interface\\Icons\\INV_Ammo_Arrow_02",
  xpRate = "Interface\\Icons\\INV_Misc_Book_09",
  xpTime = "Interface\\Icons\\INV_Misc_PocketWatch_02",
  latency = "Interface\\Icons\\Spell_Nature_Lightning",
  fps = "Interface\\Icons\\INV_Misc_EngGizmos_20",
  volume = "Interface\\Icons\\INV_Misc_Bell_01",
  time = "Interface\\Icons\\INV_Misc_PocketWatch_01",
  hearth = "Interface\\Icons\\INV_Misc_Rune_01",
}

local GET = {}

function GET.hearth(self)
  if hearthCount() <= 0 then return self:Status("poor", "No hearthstone"), ICONS.hearth end
  local place = str(call(GetBindLocation)) or F.MISSING
  local wait = hearthWait()
  local icon = itemIcon(HEARTHSTONE) or ICONS.hearth
  if wait == 0 then return self:Status("good", place), icon end
  if not wait then return place, icon end
  return place .. " " .. F.Countdown(wait), icon
end

function GET.zone()
  local zone = str(call(GetZoneText))
  if not zone then return nil end
  local area = str(call(GetSubZoneText))
  local text = (area and area ~= zone) and (zone .. ": " .. area) or zone
  local hex = ZONE_COLORS[territory() or ""]
  return hex and color(hex, text) or text, ICONS.zone
end

function GET.coords()
  local x, y = coords()
  if not x then return nil end
  return ("%.1f, %.1f"):format(x, y), ICONS.coords
end

function GET.gold(self)
  if not self:RecordGold() then return nil end
  local _, total = self:GoldRecords()
  return F.Money(total, true), ICONS.gold
end

function GET.bags(self)
  local free, total = bagSlots()
  if total == 0 then return nil end
  local tier = free == 0 and "poor" or (free <= 4 and "fair" or nil)
  local text = self.ctx:Get("bagsFormat") == "both" and (free .. "/" .. total) or tostring(free)
  return self:Status(tier, text), ICONS.bags
end

function GET.durability(self)
  local worst, status = nil, 0
  for _, piece in ipairs(wornPieces()) do
    if not worst or piece.share < worst then worst = piece.share end
    status = math.max(status, alertStatus(piece.slot))
  end
  if not worst then return nil end
  return self:Status(ALERT_TIER[status], F.Percent(worst * 100)), ICONS.durability
end

function GET.ammo(self)
  if not num(call(GetInventoryItemID, "player", 0)) then return nil end
  local count = num(call(GetInventoryItemCount, "player", 0)) or 0
  local warn = self.ctx:Get("ammoWarn")
  local tier = count == 0 and "poor" or (count < warn and "fair" or nil)
  return self:Status(tier, F.Number(count)), num(call(GetInventoryItemTexture, "player", 0)) or ICONS.ammo
end

local function currencyGet(id)
  return function(self)
    local info = currency(id)
    local held = info and num(info.quantity)
    if not held then return nil end
    local max = num(info.maxQuantity)
    local text = F.Number(held)
    if max and max > 0 and held >= max then text = self:Status("poor", text) end
    return text, num(info.iconFileID)
  end
end
GET.honor = currencyGet(CURRENCY.honor)
GET.favor = currencyGet(CURRENCY.favor)

-- Asked only while something provides xp.display: the proxy would log every call made without a provider.
function P:XPSnapshot()
  local ctx = self.ctx
  return ctx:Has("xp.display") and ctx:Use("xp.display"):Snapshot() or nil
end

function GET.xpRate(self)
  local s = self:XPSnapshot()
  if not s then return nil end
  return s.rate and F.Short(s.rate * 3600) or F.MISSING, ICONS.xpRate
end

function GET.xpTime(self)
  local s = self:XPSnapshot()
  if not s then return nil end
  return s.ttl and F.Duration(s.ttl) or F.MISSING, ICONS.xpTime
end

function GET.latency(self)
  local _, _, home, world = call(GetNetStats)
  local ms = num(world) or num(home)
  if not ms then return nil end
  return self:Status(Pack.LatencyTier(ms), ms .. " ms"), ICONS.latency
end

function GET.fps()
  local fps = num(call(GetFramerate))
  return fps and (math.floor(fps + 0.5) .. " fps") or nil, ICONS.fps
end

function GET.volume(self)
  if muted() then return self:Status("poor", "off"), ICONS.volume end
  return F.Percent(masterVolume() * 100), ICONS.volume
end

function P:ClockParts(source)
  if source == "realm" then
    local h, m = call(GetGameTime)
    return num(h) or 0, num(m) or 0
  end
  local t = date("*t")
  return t.hour, t.min
end

function GET.time(self)
  local h, m = self:ClockParts(self.ctx:Get("clock"))
  return F.Clock(h, m, self.ctx:Get("clock24"), false), ICONS.time
end

-- Tooltips ------------------------------------------------------------------------------------------------------
-- Built with the shared tooltip (ctx:Tooltip): rows, state lines, and mouse hints last (docs/DESIGN-LANGUAGE.md).
local TIP = {}

function TIP.hearth(self, tip)
  if hearthCount() <= 0 then tip:State("poor", "No hearthstone in your bags") return end
  tip:Row("Bound to", str(call(GetBindLocation)) or F.MISSING)
  local wait = hearthWait()
  if wait == 0 then tip:Row("Ready", "now", "good")
  else tip:Row("Ready", wait and ("in " .. F.Countdown(wait)) or F.MISSING) end
  if self.secureWanted.hearth then tip:Hint("LeftButton", nil, "Use the hearthstone") end
end

function TIP.zone(_, tip)
  local kind, faction = territory()
  local text
  if (kind == "friendly" or kind == "hostile") and faction and FACTION_CONTROLLED_TERRITORY then
    text = FACTION_CONTROLLED_TERRITORY:format(faction)
  elseif kind == "sanctuary" then text = SANCTUARY_TERRITORY
  elseif kind == "contested" then text = CONTESTED_TERRITORY
  elseif kind == "arena" then text = FREE_FOR_ALL_TERRITORY
  elseif kind == "combat" then text = COMBAT_ZONE end
  text = str(text)
  if text then tip:Line(text, ZONE_COLORS[kind] or "value") end
end

function TIP.coords(self, tip)
  if self.secureWanted.coords then tip:Hint("LeftButton", nil, "Open the world map") end
end

function TIP.gold(self, tip)
  local list, total = self:GoldRecords()
  local me = self.me or self:Me()
  local you = "  " .. color(self.ctx:Theme():HudHex("hint"), "(you)")
  for _, r in ipairs(list) do
    if r.counted or r.key == me.key then
      local c = r.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[r.class]
      local name = c and color(c.colorStr and c.colorStr:sub(3) or "FFFFFF", r.name) or r.name
      tip:Row(name .. (r.key == me.key and you or ""), F.Money(r.copper))
    end
  end
  tip:Gap()
  tip:Row("Total", F.Money(total))
  local start = num(self.ctx.char.goldStart)
  local copper = num(call(GetMoney))
  if start and copper then
    local change = copper - start
    tip:Row("This session", (change < 0 and F.MINUS or "+") .. F.Money(math.abs(change)), change < 0 and "poor" or (change > 0 and "good" or "value"))
  end
  local cost = repairCost()
  if cost and cost > 0 then tip:Row("Repair cost", F.Money(cost)) end
  local scope = self.ctx:Get("goldScope")
  if scope ~= "all" then tip:Line(scope == "self" and "Counting this character only" or "Counting this faction only", "hint") end
end

function TIP.bags(_, tip)
  local free, total, special = bagSlots()
  tip:Row("Bags", free .. " / " .. total .. " free")
  for _, b in ipairs(special) do tip:Row(bagName(b.bag), b.free .. " / " .. b.total .. " free") end
end

function TIP.durability(_, tip)
  local pieces = wornPieces()
  table.sort(pieces, function(a, b) return a.share < b.share end)
  local shown = 0
  for _, piece in ipairs(pieces) do
    if piece.share < 1 then
      local link = str(call(GetInventoryItemLink, "player", piece.slot)) or ("Slot " .. piece.slot)
      local status = alertStatus(piece.slot)
      tip:Row(link, F.Percent(piece.share * 100), status == 2 and "poor" or (status == 1 and "fair" or "value"))
      shown = shown + 1
    end
  end
  if shown == 0 then tip:State("good", "Nothing is damaged") end
  local cost = repairCost()
  if cost and cost > 0 then
    tip:Gap()
    tip:Row("Repair cost", F.Money(cost))
  end
end

function TIP.ammo(self, tip)
  local link = str(call(GetInventoryItemLink, "player", 0))
  if link then tip:Line(link) end
  tip:Row("In your bags", F.Number(num(call(GetInventoryItemCount, "player", 0)) or 0))
  tip:Line(("Yellow below %s"):format(F.Number(self.ctx:Get("ammoWarn"))), "hint")
end

local function currencyTip(id)
  return function(_, tip)
    local info = currency(id)
    if not info then return end
    local max = num(info.maxQuantity)
    if max and max > 0 then tip:Row("Maximum", F.Number(max)) end
  end
end
TIP.honor = currencyTip(CURRENCY.honor)
TIP.favor = currencyTip(CURRENCY.favor)

function TIP.xpRate(self, tip)
  local s = self:XPSnapshot()
  if not s then return end
  tip:Row("This session", F.Delta(s.gained) .. "  (" .. F.Duration(s.active) .. " active)")
  if s.rate then tip:Row("XP per hour", F.Number(s.rate * 3600)) end
  if s.ttl then tip:Row("Level in", F.Approx(F.Duration(s.ttl))) end
  tip:Line("Measured by the XP bar on active time", "hint")
end
TIP.xpTime = TIP.xpRate

function TIP.latency(_, tip)
  local _, _, home, world = call(GetNetStats)
  if num(home) then tip:Row("Home", num(home) .. " ms", Pack.LatencyTier(num(home))) end
  if num(world) then tip:Row("World", num(world) .. " ms", Pack.LatencyTier(num(world))) end
end

function TIP.fps(self, tip)
  if self.ctx:Get("clickReload") then tip:Hint("LeftButton", nil, "Reload the interface") end
end

function TIP.volume(self, tip)
  tip:Row("Master volume", F.Percent(masterVolume() * 100))
  if muted() then tip:State("poor", "All sound is off") end
  if self.ctx:Get("clickMute") then
    tip:Hint("LeftButton", nil, muted() and "Turn sound on" or "Turn all sound off")
    tip:Hint("Wheel", nil, "Change the volume")
  end
end

function TIP.time(self, tip)
  local use24 = self.ctx:Get("clock24")
  local lh, lm = self:ClockParts("local")
  local rh, rm = self:ClockParts("realm")
  tip:Row("Local time", F.Clock(lh, lm, use24, true))
  tip:Row("Realm time", F.Clock(rh, rm, use24, true))
  local clicks = self.secureWanted.time and self.secureTargets.time
  if clicks and clicks[""] then
    tip:Hint("LeftButton", nil, clicks[""] == self:StopwatchButton() and "Open the stopwatch" or "Open the clock")
  end
  if clicks and clicks["shift-"] then tip:Hint("LeftButton", "Shift", "Open the calendar") end
end

function P:ShowTip(cell)
  local item = BY_ID[cell.id]
  local tip = self.ctx:Tooltip(cell)
  tip:Title(item.label)
  if TIP[cell.id] then TIP[cell.id](self, tip) end
  tip:Hint("RightButton", nil, "Settings")
  tip:Show()
end

-- Building ---------------------------------------------------------------------------------------------------
function P:Build(f, ctx)
  local W = ctx:UI()
  self.frame = f
  f:SetClipsChildren(false)
  self.bg = W.Fill(f, "surface1", "BACKGROUND", ctx:Get("bgAlpha"))
  self.bg:SetAllPoints()
  self.edges = {}
  for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
    local t = W.Fill(f, "borderSubtle", "BORDER")
    if side == "TOP" or side == "BOTTOM" then
      t:SetPoint(side .. "LEFT")
      t:SetPoint(side .. "RIGHT")
      t:SetHeight(1)
    else
      t:SetPoint("TOP" .. side)
      t:SetPoint("BOTTOM" .. side)
      t:SetWidth(1)
    end
    self.edges[side] = t
  end
  self.xpSlot = CreateFrame("Frame", nil, f)
  self.xpSlot:SetFrameLevel(f:GetFrameLevel() + 1)
  self.xpSlot:Hide()
  self.cells = {}
  for _, item in ipairs(ITEMS) do self.cells[item.id] = self:Cell(f, item, W) end
  -- Full width follows the screen (resolution, UI scale).
  local lastW
  f:HookScript("OnSizeChanged", function(frame, w)
    if P.ctx:Get("fullWidth") and w ~= lastW then lastW = w P:Relayout() end
  end)
  -- The tick skips the cells while the bar is hidden: catch up as soon as it shows.
  f:HookScript("OnShow", function() P:UpdateCells() P:PlaceSecure() end)
end

function P:Cell(f, item, W)
  local cell = CreateFrame("Button", nil, f)
  cell.id = item.id
  cell:SetFrameLevel(f:GetFrameLevel() + 3)
  cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  cell.icon = cell:CreateTexture(nil, "ARTWORK")
  cell.icon:SetTexCoord(ICON_CROP[1], ICON_CROP[2], ICON_CROP[3], ICON_CROP[4])
  cell.label = W.Text(cell, "body", "text2")
  cell.text = W.Text(cell, "body", "text")
  cell.w = 0
  cell:Hide()
  cell:SetScript("OnEnter", function(c) P.ctx:WakePanel("status.bar") P:ShowTip(c) end)
  cell:SetScript("OnLeave", function(c) P.ctx:HideTooltip(c) end)
  cell:SetScript("OnClick", function(c, button) P:Click(c, button) end)
  if item.id == "volume" then
    cell:EnableMouseWheel(true)
    cell:SetScript("OnMouseWheel", function(c, delta)
      if not P.ctx:Get("clickMute") then return end
      local v = math.max(0, math.min(1, masterVolume() + delta * 0.05))
      setCVar("Sound_MasterVolume", ("%.2f"):format(v))
      P:UpdateCells()
      P:ShowTip(c)
    end)
  end
  return cell
end

function P:OpenSettings() self.ctx:OpenSettings() end

function P:Click(cell, button)
  if button == "RightButton" then return self:OpenSettings() end
  local ctx = self.ctx
  if cell.id == "fps" and ctx:Get("clickReload") then
    if InCombatLockdown() then
      ctx:Feedback("toast", { text = "Can't reload in combat", kind = "warning" })
    else
      ctx:Feedback("toast", { text = "Reload the interface?", kind = "info", priority = "high",
        action = { label = "Reload", fn = function() if not InCombatLockdown() then ReloadUI() end end } })
    end
  elseif cell.id == "volume" and ctx:Get("clickMute") then
    setCVar("Sound_EnableAllSound", muted() and "1" or "0")
    self:UpdateCells()
    self:ShowTip(cell)
  end
end

-- Look --------------------------------------------------------------------------------------------------------
-- The element looks the host's style popover offers after Match theme, and the bar's few real options there.
local LOOKS = { { key = "minimal", label = "Minimal", hint = "the readings alone: no background, no edge line" } }
local QUICK = { "fullWidth", "height", "fontSize", "icons", "labels", "bgAlpha", "showXP" }

-- Called by the host with the look in use (nil: Match theme) and the element's Advanced choices.
function P:SetElementLook(look, advanced)
  self.look, self.advanced = look, advanced or {}
  self:ApplyLook()
end

function P:ApplyLook()
  if not self.frame then return end
  local ctx = self.ctx
  local W = ctx:UI()
  W.SetFill(self.bg, "surface1", ctx:Get("bgAlpha"))
  self.bg:SetShown(self.look ~= "minimal")
  local Theme = ctx:Theme()
  local font = K:FontPath(self.advanced and self.advanced.font)
  local size = ctx:Get("fontSize")
  for _, cell in pairs(self.cells) do Theme:ApplyFont("body", size, font, false, nil, cell.text, cell.label) end
  self:ApplyEdges()
  self:UpdateCells(true)
end

-- Full width: one line on the inner edge; floating: a frame all round; Minimal: none.
function P:ApplyEdges()
  local full = self.ctx:Get("fullWidth")
  local edge = self.ctx:Get("edge")
  local minimal = self.look == "minimal"
  for side, t in pairs(self.edges) do
    if minimal then t:Hide()
    elseif full then t:SetShown(side == (edge == "TOP" and "BOTTOM" or "TOP")) else t:SetShown(true) end
  end
end

-- Cells and layout ------------------------------------------------------------------------------------------
function P:Groups()
  local left, right = Pack.ParseOrder(self.ctx:Get("order"), KNOWN)
  if not left then left, right = Pack.ParseOrder(DEFAULT_ORDER, KNOWN) end
  return left, right
end

-- Refreshes every cell's text; relayouts when a width or the set of cells changed (or force).
function P:UpdateCells(force)
  if not self.frame then return end
  local ctx = self.ctx
  local icons, labels = ctx:Get("icons"), ctx:Get("labels")
  local height = ctx:Get("height")
  local iconSize = math.max(10, height - 8)
  local changed = force
  for _, item in ipairs(ITEMS) do
    local cell = self.cells[item.id]
    local text, icon
    if ctx:Get("show_" .. item.id) then
      local ok, t, i = pcall(GET[item.id], self)
      if ok then text, icon = t, i end
    end
    local shown = text ~= nil
    if shown ~= cell.on then cell.on, changed = shown, true end
    if shown then
      cell.text:SetText(text)
      cell.label:SetText(labels and item.short or "")
      cell.label:SetShown(labels)
      if icon and cell.iconPath ~= icon then
        cell.iconPath = icon
        cell.iconOk = cell.icon:SetTexture(icon) ~= false -- false: the file isn't on this client
      end
      local hasIcon = icons and icon ~= nil and cell.iconOk
      if hasIcon ~= cell.icon:IsShown() then changed = true end
      cell.icon:SetShown(hasIcon)
      cell.icon:SetSize(iconSize, iconSize)
      if self:Measure(cell, iconSize) then changed = true end
    end
    cell:SetShown(shown and not cell.dropped)
  end
  if changed then self:Relayout() end
end

-- Stores the cell's width; true when it changed. Widths grow at once and shrink only by a clear step, so
-- a clock or fps figure doesn't make the row twitch.
function P:Measure(cell, iconSize)
  local w = (cell.icon:IsShown() and (iconSize + 4) or 0) + (cell.label:IsShown() and (cell.label:GetStringWidth() + 4) or 0)
    + cell.text:GetStringWidth()
  w = math.ceil(w / CELL_ROUND) * CELL_ROUND
  if w > cell.w or w < cell.w - 2 * CELL_ROUND then
    cell.w = w
    return true
  end
  return false
end

function P:Relayout()
  local f = self.frame
  if not f or not self.cells then return end
  local ctx = self.ctx
  local height = ctx:Get("height")
  f:SetHeight(height)
  local leftIds, rightIds = self:Groups()
  local function widths(ids, out)
    local list = {}
    for _, id in ipairs(ids) do
      local cell = self.cells[id]
      if cell.on then list[#list + 1] = cell.w out[#out + 1] = cell end
    end
    return list
  end
  local leftCells, rightCells = {}, {}
  local lw, rw = widths(leftIds, leftCells), widths(rightIds, rightCells)
  local full = ctx:Get("fullWidth")
  local xp
  if self.xpEmbedded then
    local place = ctx:Get("xpPlace")
    xp = { place = place, width = ctx:Get("xpWidth") }
  end
  local gap = math.floor(height * 0.6 + 0.5)
  local out = Pack.Layout({ left = lw, right = rw, gap = gap, pad = 8, width = full and f:GetWidth() or nil, xp = xp })
  if not full then f:SetWidth(out.width) end
  local iconSize = math.max(10, height - 8)
  local function placeCells(cells, slots)
    for i, cell in ipairs(cells) do
      local slot = slots[i]
      -- No slot: the row is too narrow for this cell (Pack.Layout left it out).
      cell.dropped = slot == nil
      if not slot then
        cell:Hide()
      else
        cell:Show()
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", f, "TOPLEFT", slot.x, 0)
        cell:SetSize(slot.w, height)
        cell.icon:ClearAllPoints()
        cell.icon:SetPoint("LEFT", cell, "LEFT", 0, 0)
        cell.label:ClearAllPoints()
        cell.label:SetPoint("LEFT", cell, "LEFT", cell.icon:IsShown() and (iconSize + 4) or 0, 0)
        cell.text:ClearAllPoints()
        if cell.label:IsShown() then cell.text:SetPoint("LEFT", cell.label, "RIGHT", 4, 0)
        else cell.text:SetPoint("LEFT", cell, "LEFT", cell.icon:IsShown() and (iconSize + 4) or 0, 0) end
      end
    end
  end
  placeCells(leftCells, out.left)
  placeCells(rightCells, out.right)
  local slot = self.xpSlot
  if out.xp then
    slot:ClearAllPoints()
    slot:SetPoint("TOPLEFT", f, "TOPLEFT", out.xp.x, -1)
    slot:SetSize(out.xp.w, height - 2)
    slot:Show()
  else
    slot:Hide()
  end
  self:PlaceSecure()
end

-- The XP bar inside the status bar --------------------------------------------------------------------------
-- The provider itself, not the proxy: SyncXP tells by identity when another one took over. Every method used here
-- is in the xp.display contract, which ctx:Provide checks.
function P:XPImpl()
  if not self.ctx:Get("showXP") then return nil end
  return self.ctx:UseRaw("xp.display")
end

function P:SyncXP()
  if not self.frame then return end
  local xp = self:XPImpl()
  local want = xp and xp.Visible()
  if want and self.xpEmbedded ~= xp then
    if self.xpEmbedded then self.xpEmbedded.Release() end
    self.xpEmbedded = xp
    self:Relayout()
    xp.Embed(self.xpSlot)
  elseif not want and self.xpEmbedded then
    local old = self.xpEmbedded
    self.xpEmbedded = nil
    old.Release()
    self:Relayout()
  end
end

-- Secure click-through ------------------------------------------------------------------------------------
-- Buttons on UIParent laid over a cell, out of combat only (a protected frame can't move in combat, and
-- neither can what it's anchored to, while the bar relays its cells). They take the release, never the press.
function P:StopwatchButton() return rawget(_G, "TimeManagerStopwatchCheck") end

function P:SecureTargets()
  local ctx = self.ctx
  local targets = {}
  if ctx:Get("clickMap") then
    local cluster = rawget(_G, "MinimapCluster")
    local zoneButton = (type(cluster) == "table" and cluster.ZoneTextButton) or rawget(_G, "MinimapZoneTextButton")
    if zoneButton then targets.coords = { [""] = zoneButton } end
  end
  if ctx:Get("clickClock") then
    local clock = self:StopwatchButton() or rawget(_G, "TimeManagerClockButton")
    local calendar = rawget(_G, "GameTimeFrame")
    if clock or calendar then targets.time = { [""] = clock, ["shift-"] = calendar } end
  end
  return targets
end

local MODIFIERS = { "", "shift-" }

function P:Overlay(id)
  local b = self.overlays[id]
  if b then return b end
  if InCombatLockdown() then return nil end
  b = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
  -- The overlay covers the cell, so it takes the right button too: no type2 attribute is set, so the secure
  -- handler does nothing for it, and the hook opens the settings as the cell would.
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetAttribute("useOnKeyDown", false)
  if id == "hearth" then
    b:SetAttribute("type1", "item")
    b:SetAttribute("item1", "item:" .. HEARTHSTONE)
  end
  b:HookScript("OnEnter", function() local cell = P.cells and P.cells[id] if cell then P:ShowTip(cell) end end)
  b:HookScript("OnLeave", function() local cell = P.cells and P.cells[id] if cell then P.ctx:HideTooltip(cell) end end)
  b:HookScript("OnClick", function(_, button) if button == "RightButton" then P:OpenSettings() end end)
  b:Hide()
  self.overlays[id] = b
  return b
end

local function setClicks(b, clicks)
  local none = rawget(_G, "ATTRIBUTE_NOOP") or ""
  for _, prefix in ipairs(MODIFIERS) do
    local target = clicks and clicks[prefix]
    local kind = target and "click" or none
    if b:GetAttribute(prefix .. "type1") ~= kind then b:SetAttribute(prefix .. "type1", kind) end
    if b:GetAttribute(prefix .. "clickbutton1") ~= target then b:SetAttribute(prefix .. "clickbutton1", target) end
  end
end

function P:PlaceSecure()
  if not self.overlays or InCombatLockdown() then return end
  local ctx = self.ctx
  local active = ctx.active and not ctx:InMoverMode()
  local targets = active and self:SecureTargets() or {}
  self.secureTargets = targets
  local wanted = {
    hearth = active and ctx:Get("clickHearth") and hearthCount() > 0 or false,
    coords = targets.coords ~= nil, time = targets.time ~= nil,
  }
  self.secureWanted = wanted
  for id, want in pairs(wanted) do
    local cell = self.cells and self.cells[id]
    local b = self.overlays[id]
    if want and cell and cell:IsVisible() then
      b = self:Overlay(id)
      local left, bottom, width, height = cell:GetRect()
      if b and left then
        if id ~= "hearth" then setClicks(b, targets[id]) end
        local scale = cell:GetEffectiveScale() / UIParent:GetEffectiveScale()
        b:ClearAllPoints()
        b:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, bottom * scale)
        b:SetSize(width * scale, height * scale)
        b:SetFrameStrata(self.frame:GetFrameStrata())
        b:SetFrameLevel(self.frame:GetFrameLevel() + 10)
        b:Show()
      elseif b then
        b:Hide()
      end
    elseif b then
      b:Hide()
    end
  end
end

function P:HideSecure()
  for _, b in pairs(self.overlays or {}) do b:Hide() end
end

-- Visibility ------------------------------------------------------------------------------------------------
function P:ApplySpan(ctx)
  ctx:SetPanelSpan("status.bar", ctx:Get("fullWidth") and ctx:Get("edge") or nil)
  self:ApplyEdges()
  self:Relayout()
  if self.xpEmbedded then self.xpEmbedded.Placed() end
end

-- Lifecycle -------------------------------------------------------------------------------------------------------
function P:OnEnable(ctx)
  self.ctx = ctx
  self.overlays = self.overlays or {}
  self.secureWanted, self.secureTargets = {}, {}
  self.me = nil
  ctx.global.gold = type(ctx.global.gold) == "table" and ctx.global.gold or {}

  ctx:Panel("status.bar", {
    title = "Status Bar", chrome = false, strata = "LOW",
    default = { point = "TOP", x = 0, y = -4, w = 600, h = ctx:Get("height") },
    visibility = ctx:Get("visibility"), fade = { idleAlpha = ctx:Get("idleAlpha"), delay = 4 },
    build = function(f) P:Build(f, ctx) end,
    onResize = function() P:Relayout() end,
    onSpanEdge = function(edge) ctx:Set("edge", edge) end,
    -- The host draws the look on enable, on every change and theme change; its style popover (click the bar in
    -- /ks move) offers the looks and quick options.
    looks = LOOKS, quick = QUICK, advanced = { "font" },
    applyLook = function(_, look, advanced) P:SetElementLook(look, advanced) end,
  })
  self:ApplySpan(ctx)
  ctx:ApplyPanelVisibility("status.bar")

  local function cells() P:UpdateCells() end
  ctx:Ticker(TICK, function()
    -- Hidden: nothing to read (the bar's OnShow refreshes at once). PlaceSecure still runs: it puts the
    -- overlays away when the bar has been hidden.
    if P.frame and P.frame:IsVisible() then P:UpdateCells() end
    P:SyncXP()
    P:PlaceSecure()
  end)
  -- Coordinates change faster than the clock. Only while their cell can be seen: it is hidden when turned off,
  -- empty or left out of a narrow row, and not visible while the bar is hidden (OnShow catches up).
  ctx:Ticker(0.25, function()
    if P.cells and P.cells.coords:IsVisible() then
      local text = GET.coords()
      if text then
        P.cells.coords.text:SetText(text)
        if P:Measure(P.cells.coords, math.max(10, ctx:Get("height") - 8)) then P:Relayout() end
      end
    end
  end)
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", function(_, initialLogin)
    if initialLogin or not num(ctx.char.goldStart) then ctx.char.goldStart = num(call(GetMoney)) end
    P:UpdateCells(true)
    P:SyncXP()
  end)
  for _, ev in ipairs({ "PLAYER_MONEY", "BAG_UPDATE_DELAYED", "UPDATE_INVENTORY_DURABILITY", "ZONE_CHANGED",
                        "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "HEARTHSTONE_BOUND", "UNIT_INVENTORY_CHANGED",
                        "CURRENCY_DISPLAY_UPDATE", "CVAR_UPDATE" }) do
    ctx:RegisterEvent(ev, cells, { coalesce = 0.2 }) -- an event this client lacks is skipped (and logged)
  end
  ctx:RegisterEvent("PLAYER_REGEN_ENABLED", function() P:PlaceSecure() end)
  -- The overlays can't be hidden in combat, and the lockdown starts only after this event: when the rules
  -- may hide the bar in combat, put them away now. PLAYER_REGEN_ENABLED places them again.
  ctx:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    if not InCombatLockdown() and Pack.HidesInCombat(ctx:Get("visibility")) then P:HideSecure() end
  end)
  ctx:Listen("KS_NODE_STATE", function(_, id)
    if id == "xp.bar" then
      if P.xpEmbedded and not K:IsActive("xp.bar") then P.xpEmbedded = nil end
      ctx:After(0, function() P:SyncXP() P:Relayout() end)
    end
  end)
  ctx:Listen("KS_MOVER_MODE", function(_, on)
    if on then P:HideSecure() else P:PlaceSecure() end
  end)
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
-- What each option's change redoes, from its refresh field (P.options); an option without one (the clicks, say) or a
-- key that is no option lays the secure click buttons over the cells again.
local REFRESH = K.Options.Collect(P.options, "refresh")
local ROUTES = {
  span = function(self, ctx) self:ApplySpan(ctx) end,
  visibility = function(_, ctx) ctx:ApplyPanelVisibility("status.bar") end,
  xp = function(self) self:SyncXP() end,
  look = function(self) self:ApplyLook() end,
  clicks = function(self) self:PlaceSecure() end,
}

function P:OnSettingChanged(ctx, key)
  ROUTES[REFRESH[key] or "clicks"](self, ctx)
end
