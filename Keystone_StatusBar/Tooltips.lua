-- Keystone status bar: each cell's tooltip, built with the shared tooltip (ctx:Tooltip): rows, state lines, and
-- mouse hints last (docs/DESIGN-LANGUAGE.md §6), a hint only for a click that is on.
local _, S = ...
local Pack, P, Read, BY_ID = S.Pack, S.Plugin, S.Read, S.BY_ID
local K = LibStub("Keystone-1.0")
local F = K.Format
local num, str, call = K.Num, K.Str, K.SafeCall
local color = F.Color

local TIP = {}

function TIP.hearth(self, tip)
  if Read.HearthCount() <= 0 then tip:State("poor", "No hearthstone in your bags") return end
  tip:Row("Bound to", str(call(GetBindLocation)) or F.MISSING)
  local wait = Read.HearthWait()
  if wait == 0 then tip:Row("Ready", "now", "good")
  else tip:Row("Ready", wait and ("in " .. F.Countdown(wait)) or F.MISSING) end
  if self.secureWanted.hearth then tip:Hint("LeftButton", nil, "Use the hearthstone") end
end

function TIP.zone(_, tip)
  local kind, faction = Read.Territory()
  local text
  if (kind == "friendly" or kind == "hostile") and faction and FACTION_CONTROLLED_TERRITORY then
    text = FACTION_CONTROLLED_TERRITORY:format(faction)
  elseif kind == "sanctuary" then text = SANCTUARY_TERRITORY
  elseif kind == "contested" then text = CONTESTED_TERRITORY
  elseif kind == "arena" then text = FREE_FOR_ALL_TERRITORY
  elseif kind == "combat" then text = COMBAT_ZONE end
  text = str(text)
  if text then tip:Line(text, Read.ZONE_COLORS[kind] or "value") end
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
  local cost = Read.RepairCost()
  if cost and cost > 0 then tip:Row("Repair cost", F.Money(cost)) end
  local scope = self.ctx:Get("goldScope")
  if scope ~= "all" then tip:Line(scope == "self" and "Counting this character only" or "Counting this faction only", "hint") end
end

function TIP.bags(_, tip)
  local free, total, special = Read.BagSlots()
  tip:Row("Bags", free .. " / " .. total .. " free")
  for _, b in ipairs(special) do tip:Row(Read.BagName(b.bag), b.free .. " / " .. b.total .. " free") end
end

function TIP.durability(_, tip)
  local pieces = Read.WornPieces()
  table.sort(pieces, function(a, b) return a.share < b.share end)
  local shown = 0
  for _, piece in ipairs(pieces) do
    if piece.share < 1 then
      local link = str(call(GetInventoryItemLink, "player", piece.slot)) or ("Slot " .. piece.slot)
      local status = Read.AlertStatus(piece.slot)
      tip:Row(link, F.Percent(piece.share * 100), status == 2 and "poor" or (status == 1 and "fair" or "value"))
      shown = shown + 1
    end
  end
  if shown == 0 then tip:State("good", "Nothing is damaged") end
  local cost = Read.RepairCost()
  if cost and cost > 0 then
    tip:Gap()
    tip:Row("Repair cost", F.Money(cost))
  end
end

function TIP.ammo(self, tip)
  local link = str(call(GetInventoryItemLink, "player", 0))
  if link then tip:Line(link) end
  tip:Row("In your bags", F.Number(num(call(GetInventoryItemCount, "player", 0)) or 0))
  if self.ctx:Get("statusColors") then tip:Line(("Low below %s"):format(F.Number(self.ctx:Get("ammoWarn"))), "hint") end
end

local function currencyTip(id)
  return function(_, tip)
    local info = Read.Currency(id)
    if not info then return end
    local max = num(info.maxQuantity)
    if max and max > 0 then tip:Row("Maximum", F.Number(max)) end
  end
end
TIP.honor = currencyTip(Read.CURRENCY.honor)
TIP.favor = currencyTip(Read.CURRENCY.favor)

function TIP.xpRate(self, tip)
  local s = self:XPSnapshot()
  if not s then return end
  tip:Row("This session", F.Delta(s.gained) .. "  (" .. F.Duration(s.active) .. " active)")
  if s.rate then tip:Row("XP per hour", F.Number(s.rate * 3600)) end
  if s.ttl then tip:Row("Time to level", F.Approx(F.Duration(s.ttl))) end
  tip:Line("Measured by the XP bar on active time", "hint")
end
TIP.xpTime = TIP.xpRate

function TIP.latency(_, tip)
  local home, world = Read.Latency()
  if home then tip:Row("Home", home .. " ms", Pack.LatencyTier(home)) end
  if world then tip:Row("World", world .. " ms", Pack.LatencyTier(world)) end
end

function TIP.fps(self, tip)
  if self.ctx:Get("clickReload") then tip:Hint("LeftButton", nil, "Reload the interface") end
end

function TIP.volume(self, tip)
  local muted = Read.Muted()
  tip:Row("Master volume", F.Percent(Read.MasterVolume() * 100))
  if muted then tip:State("poor", "All sound is off") end
  if self.ctx:Get("clickMute") then
    tip:Hint("LeftButton", nil, muted and "Turn all sound on" or "Turn all sound off")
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
