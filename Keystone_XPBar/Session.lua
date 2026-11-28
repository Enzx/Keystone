-- Keystone XP bar: the session and the readings. The session statistics (Stats.lua) run on an active clock fed by
-- moving, fighting and gains; completed quests in the log are counted ahead of the fill; a gain is held back a
-- moment so a quest turn-in can be taken out of it before the rest counts as a kill. Snapshot gives every reading
-- at once, for the bar's texts, the tooltip and the status bar (xp.display).
local _, X = ...
local Stats, P = X.Stats, X.Plugin
local K = LibStub("Keystone-1.0")
local F = K.Format

local CLASSIFY_DELAY, QUEST_MATCH_WINDOW, TURNED_IN_MEMORY = 0.5, 2, 10
local SEPARATOR = "  |cff808080\194\183|r  " -- the middle dot between items

local fmt, duration = F.Number, F.Duration
local function pct(v) return F.Percent(v, 1) end
X.pct = pct

-- The session ----------------------------------------------------------------------------------------------------
function P:Reading() return { xp = UnitXP("player"), max = math.max(1, UnitXPMax("player")), level = UnitLevel("player") } end

function P:StartSession(ctx, fresh)
  if fresh or not Stats.Valid(ctx.char.session) then ctx.char.session = Stats.NewSession(time()) end
  self.session = ctx.char.session
  self.clock = Stats.NewClock(GetTime())
end

-- A new session, with an Undo on the toast (DESIGN-LANGUAGE §7: ctrl-click resets, with Undo). Undo puts the old
-- session back with what the new one counted since; only while the new one is still the one in use.
function P:ResetSession(ctx)
  ctx = ctx or self.ctx
  local before = ctx.char.session
  self:StartSession(ctx, true)
  local fresh = ctx.char.session
  self:RefreshTexts()
  local undo = Stats.Valid(before) and {
    label = "Undo",
    fn = function()
      if not ctx.active or ctx.char.session ~= fresh then return end
      ctx.char.session = Stats.Merge(before, fresh)
      P.session = ctx.char.session
      P:RefreshTexts()
      ctx:Feedback("toast", { text = "XP session back", kind = "info", priority = "low" })
    end,
  } or nil
  ctx:Feedback("toast", { text = "XP session reset", kind = "info", priority = "low", action = undo })
end

function P:TickClock(busy)
  if self.session then Stats.Tick(self.session, self.clock, GetTime(), busy or self.moving or UnitAffectingCombat("player")) end
end

-- Completed quests in the log and their XP (turned-in quests can linger in the log for a moment).
function P:ScanQuests()
  local total, count = 0, 0
  local log = C_QuestLog
  if log and log.GetNumQuestLogEntries and log.GetInfo and log.IsComplete and GetQuestLogRewardXP then
    for i = 1, log.GetNumQuestLogEntries() do
      local info = log.GetInfo(i)
      local id = info and not info.isHeader and info.questID
      if id and not self.turnedIn[id] and log.IsComplete(id) then
        total = total + (GetQuestLogRewardXP(id) or 0)
        count = count + 1
      end
    end
  end
  self.questXP, self.questCount = total, count
end

-- A gain is held back briefly: a quest turn-in arriving meanwhile is taken out; the rest may be a kill.
function P:OnGain(ctx, gain, max, restedBefore)
  self:TickClock(true)
  Stats.Record(self.session, gain)
  ctx:After(CLASSIFY_DELAY, function()
    -- Taken from the turn-ins in order, so each one knows how much of its XP is still unmatched.
    local questPart = 0
    for _, pending in ipairs(self.recentQuestXP) do
      local take = math.min(gain - questPart, pending.xp)
      pending.xp = pending.xp - take
      questPart = questPart + take
    end
    local kill = Stats.KillXP(gain, questPart, restedBefore, max)
    if kill then Stats.AddKill(self.session, kill) end
    self:RefreshTexts()
  end)
end

function P:OnQuestTurnedIn(ctx, questID, xpReward)
  if questID then
    self.turnedIn[questID] = true
    ctx:After(TURNED_IN_MEMORY, function() self.turnedIn[questID] = nil end)
  end
  local pending = { xp = xpReward or 0 }
  table.insert(self.recentQuestXP, pending)
  -- Unmatched quest XP is dropped after a moment, so later kills aren't swallowed. Only this turn-in's
  -- own rest goes: a second turn-in close behind keeps its XP.
  ctx:After(QUEST_MATCH_WINDOW, function()
    for i, p in ipairs(self.recentQuestXP) do
      if p == pending then table.remove(self.recentQuestXP, i) break end
    end
  end)
  self:ScanQuests()
  self:Refresh(ctx)
end

-- Readings -------------------------------------------------------------------------------------------------------
-- Current values of every text item.
function P:Snapshot()
  local r = self.reading or self:Reading()
  local window = self.ctx:Get("rateWindow")
  local rested = GetXPExhaustion() or 0
  local rate = self.session and Stats.Rate(self.session, window)
  return {
    xp = r.xp, max = r.max, level = r.level, rested = rested,
    questXP = self.questXP or 0, questCount = self.questCount or 0,
    rate = rate, ttl = self.session and Stats.TimeToLevel(self.session, window, r.xp, r.max),
    kills = self.session and Stats.KillsToLevel(self.session, r.xp, r.max, rested),
    gained = self.session and self.session.gained or 0, active = self.session and self.session.active or 0,
  }
end

function P:ItemValue(id, s)
  if id == "Level" then return tostring(s.level)
  elseif id == "XP" then return fmt(s.xp) .. " / " .. fmt(s.max)
  elseif id == "Remaining" then return fmt(s.max - s.xp)
  elseif id == "Percent" then return pct(s.xp / s.max * 100)
  elseif id == "Quests" then return s.questXP > 0 and ("+" .. fmt(s.questXP)) or nil
  elseif id == "Rested" then return s.rested > 0 and ("+" .. fmt(s.rested)) or nil
  elseif id == "Rate" then return s.rate and F.Short(s.rate * 3600) or F.MISSING
  elseif id == "Time" then return s.ttl and F.Approx(duration(s.ttl)) or F.MISSING
  elseif id == "Kills" then return s.kills and F.Approx(fmt(s.kills)) or F.MISSING
  elseif id == "Session" then return "+" .. fmt(s.gained) end
end

-- One line of the enabled items: labels in the title color, values in text color or their fill color. On the
-- screen the items go by their short names where they have one (the settings use the full ones).
function P:BuildText(prefix, s)
  local Theme = self.ctx:Theme()
  local labelHex, valueHex = Theme:Hex("title"), Theme:Hex("text")
  local parts = {}
  for _, item in ipairs(X.ITEMS) do
    if self.ctx:Get(prefix .. item.id) then
      local v = self:ItemValue(item.id, s)
      if v then
        local vh = item.color and self.ctx:Get(item.color) or valueHex
        parts[#parts + 1] = F.Color(labelHex, item.short or item.label) .. " " .. F.Color(vh, v)
      end
    end
  end
  return table.concat(parts, SEPARATOR)
end

-- The XP events: the reading, the gain (badge, session, kill), a level-up (attention, toast), the side text.
local function placeBadge(width, height, scale) return P:PlaceBadge(width, height, scale) end

function P:Update(ctx)
  if not self.bar then return end
  local before = self.reading
  local restedBefore = self.restedBefore or 0
  local r = self:Reading()
  local rested = GetXPExhaustion() or 0
  local gain = Stats.Gain(before, r)
  self.reading = r
  -- Rested XP only drops through XP gains: remember the highest pool since the last gain.
  self.restedBefore = (gain > 0 or not before) and rested or math.max(restedBefore, rested)
  local leveled = before and r.level > before.level
  if gain > 0 and self.session then self:OnGain(ctx, gain, before.max, restedBefore) end
  if before and gain ~= 0 then
    if ctx:Get("deltas") then
      ctx:Feedback("changed", { key = "xp", delta = gain, target = self.bar.bar, place = placeBadge, suffix = " XP" })
    end
    ctx:WakePanel("xp.bar")
  end
  if leveled then
    ctx:Feedback("attention", { target = self.frame, key = "xp.levelup" })
    if ctx:Get("levelToast") then
      ctx:Feedback("toast", { text = "Level " .. r.level .. "!", kind = "success", priority = "high" })
    end
    self:ApplyVisibility(ctx)
  end
  self.level:SetText("Lv " .. r.level)
  local fromText = before and not leveled and before.xp or r.xp
  if ctx:Get("text") == "cur" and fromText ~= r.xp then
    ctx:Feedback("count", { target = self.num, from = fromText, to = r.xp, format = function(v) return P:SideText(v, r.max) end })
  else
    self.num:SetText(self:SideText(r.xp, r.max))
  end
  self:Refresh(ctx)
end
