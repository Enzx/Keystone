-- Keystone status bar: reading the client. Some values come back "secret" on this client and raise on the first
-- comparison: every number goes through K.Num, every string through K.Str, and every call through K.SafeCall. GET
-- gives each cell's bar text and icon (a file id or a path), or nil to hide the cell; S.Read holds what the
-- tooltips read too.
local _, S = ...
local Pack, P = S.Pack, S.Plugin
local K = LibStub("Keystone-1.0")
local F = K.Format
local num, str, call = K.Num, K.Str, K.SafeCall

local HEARTHSTONE = 6948
local GLOBAL_COOLDOWN = 2
local CURRENCY = { honor = 1792, favor = 3402 }
local Read = { HEARTHSTONE = HEARTHSTONE, CURRENCY = CURRENCY }
S.Read = Read

local color = F.Color

-- A reading in its status color (good, fair, poor) while Status colors is on; the word or number says it too.
function P:Status(tier, text)
  if not tier or not self.ctx:Get("statusColors") then return text end
  return color(self.ctx:Theme():StatusHex(tier), text)
end

local function itemIcon(id)
  local get = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
  return num(call(get, id))
end

-- Hearthstone -----------------------------------------------------------------------------------------------
function Read.HearthCount()
  return num(call((C_Item and C_Item.GetItemCount) or GetItemCount, HEARTHSTONE)) or 0
end

-- Seconds until it's ready, 0 when ready. The global cooldown (every cast puts the stone on ~1.5 s) is no wait.
function Read.HearthWait()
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

-- This character's gold into the account's records (saved variables), when it changes: at login and on
-- PLAYER_MONEY, never on the clock. Then the total under the Gold counts scope.
function P:RecordGold()
  local copper = num(call(GetMoney))
  if not copper then return nil end
  local me = self.me or self:Me()
  self.me = me
  local gold = self.ctx.global.gold
  local entry = gold[me.key] or {}
  gold[me.key] = entry
  entry.copper, entry.name, entry.class, entry.faction, entry.seen = copper, me.name, me.class, me.faction, time()
  self:CountGold()
  return copper
end

-- The total the gold cell shows (cached until the gold or the scope changes).
function P:CountGold()
  local me, scope = self.me or self:Me(), self.ctx:Get("goldScope")
  local total = 0
  for key, entry in pairs(self.ctx.global.gold) do
    if type(entry) == "table" and num(entry.copper) and Pack.CountsGold({ key = key, faction = entry.faction }, scope, me) then
      total = total + entry.copper
    end
  end
  self.goldTotal = total
  return total
end

-- Every record, richest first, for the tooltip.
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

function Read.RepairCost()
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

function Read.WornPieces()
  local pieces = {}
  for slot = 1, 18 do
    local cur, max = call(GetInventoryItemDurability, slot)
    cur, max = num(cur), num(max)
    if cur and max and max > 0 then pieces[#pieces + 1] = { slot = slot, cur = cur, max = max, share = cur / max } end
  end
  return pieces
end

-- The game's own verdict: 0 fine, 1 damaged, 2 broken (its thresholds, not ours).
function Read.AlertStatus(slot)
  local index = ALERT_INDEX[slot]
  return index and num(call(GetInventoryAlertStatus, index)) or 0
end

local ALERT_TIER = { [1] = "fair", [2] = "poor" }

-- Bags ------------------------------------------------------------------------------------------------------
function Read.BagSlots()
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

function Read.BagName(bag)
  local toInv = (C_Container and C_Container.ContainerIDToInventoryID) or ContainerIDToInventoryID
  local slot = num(call(toInv, bag))
  local link = slot and str(call(GetInventoryItemLink, "player", slot))
  return link or ("Bag " .. bag)
end

-- Currencies ---------------------------------------------------------------------------------------------------
function Read.Currency(id)
  local get = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo
  local info = call(get, id)
  if type(info) ~= "table" then return nil end
  return info
end

-- Zone ------------------------------------------------------------------------------------------------------
-- The game's territory colors (DESIGN-LANGUAGE §2: the game's meanings stay the game's).
Read.ZONE_COLORS = { sanctuary = "68CCEF", arena = "FF1A1A", friendly = "1AFF1A", hostile = "FF1A1A", contested = "FFB300", combat = "FF1A1A" }

function Read.Territory()
  local kind, _, faction = call((C_PvP and C_PvP.GetZonePVPInfo) or GetZonePVPInfo)
  return str(kind), str(faction)
end

-- Volume ------------------------------------------------------------------------------------------------------
local function cvar(name) return (C_CVar and C_CVar.GetCVar or GetCVar)(name) end
function Read.SetCVar(name, v) return (C_CVar and C_CVar.SetCVar or SetCVar)(name, v) end
function Read.MasterVolume() return tonumber(cvar("Sound_MasterVolume")) or 1 end
function Read.Muted() return cvar("Sound_EnableAllSound") == "0" end

-- Network -----------------------------------------------------------------------------------------------------
function Read.Latency()
  local _, _, home, world = call(GetNetStats)
  return num(home), num(world)
end

-- The clock ---------------------------------------------------------------------------------------------------
function P:ClockParts(source)
  if source == "realm" then
    local h, m = call(GetGameTime)
    return num(h) or 0, num(m) or 0
  end
  return tonumber(date("%H")) or 0, tonumber(date("%M")) or 0
end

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
S.GET = GET

function GET.hearth(self)
  if Read.HearthCount() <= 0 then return self:Status("poor", "No hearthstone"), ICONS.hearth end
  local place = str(call(GetBindLocation)) or F.MISSING
  local wait = Read.HearthWait()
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
  local hex = Read.ZONE_COLORS[Read.Territory() or ""]
  return hex and color(hex, text) or text, ICONS.zone
end

function GET.coords()
  local x, y = K.PlayerMapPosition()
  local text = F.Coords(x, y, 1)
  if not text then return nil end
  return text, ICONS.coords
end

function GET.gold(self)
  local total = self.goldTotal
  if not total then
    if not self:RecordGold() then return nil end
    total = self.goldTotal
  end
  return F.Money(total, true), ICONS.gold
end

function GET.bags(self)
  local free, total = Read.BagSlots()
  if total == 0 then return nil end
  local tier = free == 0 and "poor" or (free <= 4 and "fair" or nil)
  local text = self.ctx:Get("bagsFormat") == "both" and (free .. "/" .. total) or tostring(free)
  return self:Status(tier, text), ICONS.bags
end

function GET.durability(self)
  local worst, status = nil, 0
  for _, piece in ipairs(Read.WornPieces()) do
    if not worst or piece.share < worst then worst = piece.share end
    status = math.max(status, Read.AlertStatus(piece.slot))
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
    local info = Read.Currency(id)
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

-- An estimate, so with "~" (DESIGN-LANGUAGE §5), as the XP bar writes it.
function GET.xpTime(self)
  local s = self:XPSnapshot()
  if not s then return nil end
  return s.ttl and F.Approx(F.Duration(s.ttl)) or F.MISSING, ICONS.xpTime
end

function GET.latency(self)
  local home, world = Read.Latency()
  local ms = world or home
  if not ms then return nil end
  return self:Status(Pack.LatencyTier(ms), ms .. " ms"), ICONS.latency
end

function GET.fps()
  local fps = num(call(GetFramerate))
  return fps and (math.floor(fps + 0.5) .. " fps") or nil, ICONS.fps
end

function GET.volume(self)
  if Read.Muted() then return self:Status("poor", "off"), ICONS.volume end
  return F.Percent(Read.MasterVolume() * 100), ICONS.volume
end

function GET.time(self)
  local h, m = self:ClockParts(self.ctx:Get("clock"))
  return F.Clock(h, m, self.ctx:Get("clock24"), false), ICONS.time
end
