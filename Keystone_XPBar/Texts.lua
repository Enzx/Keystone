-- Keystone XP bar: the texts. The level, the side text, the percent and the bar text on the bar (one text block,
-- "text"), the info line (its own panel and text block, "info"), which of them shows when, the resting "Zzz" and
-- glow, and the tooltip.
local _, X = ...
local P = X.Plugin
local K = LibStub("Keystone-1.0")
local F = K.Format

local TEXT_FADE = 0.15
local fmt, duration, pct = F.Number, F.Duration, X.pct

-- The bar's text block, after the widgets' own theme styling, so the chosen sizes win over the theme's. Its font
-- is for the words: the figures keep the number font, as with the Appearance font. Each text keeps its role's
-- color until a color is picked.
function P:ApplyFonts(ctx)
  local Theme = ctx:Theme()
  local t = ctx:TextValues("text")
  local size, font = math.max(8, t.size), t.font
  if ctx:GetStored("textColor") == nil then t.color = nil end
  t.size, t.role = size, "body"
  Theme:ApplyText(t, self.level)
  t.role, t.font = "number", nil
  Theme:ApplyText(t, self.num)
  t.role, t.font, t.size = "small", font, math.max(8, size - 1)
  Theme:ApplyText(t, self.barText)
  t.role, t.size = "overlay", size
  Theme:ApplyText(t, self.percent)
  self:ApplyInfoFont()
end

-- The info line ----------------------------------------------------------------------------------------------------
function P:BuildInfo(f, ctx)
  local W = ctx:UI()
  self.infoFrame = f
  self.infoText = W.Text(f, "body", "text")
  self.infoText:SetPoint("CENTER")
end

-- The info line's text block (infoFont, infoSize, infoStyle, infoColor).
function P:ApplyInfoFont()
  if not self.infoText then return end
  self.ctx:ApplyText("info", { role = "body" }, self.infoText)
end

-- Texts -------------------------------------------------------------------------------------------------------
function P:SideText(cur, max)
  local mode = self.ctx:Get("text")
  if mode == "pct" then return pct(cur / max * 100)
  elseif mode == "left" then return fmt(max - cur) .. " to go" end
  return fmt(cur) .. " / " .. fmt(max)
end

function P:RefreshTexts()
  if not self.bar then return end
  local s = self:Snapshot()
  self.percent:SetText(pct(s.xp / s.max * 100))
  self.percent:SetShown(self.ctx:Get("showPercent"))
  self.barText:SetText(self:BuildText("bar", s))
  if self.infoText then
    local line = self:BuildText("info", s)
    self.infoText:SetText(line)
    self.infoFrame:SetSize(math.max(40, self.infoText:GetStringWidth() + 16), math.max(14, self.ctx:Get("infoSize") + 6))
  end
end

-- Bar text on mouseover / always / never; the percentage and the Zzz fade the opposite way.
function P:UpdateTextVisibility(instant)
  if not self.texts then return end
  local mode = self.ctx:Get("barText")
  local hasItems = self:BuildText("bar", self:Snapshot()) ~= ""
  local target = (hasItems and (mode == "always" or (mode == "hover" and self.hovered))) and 1 or 0
  local function apply(a)
    self.texts:SetAlpha(a)
    self.percent:SetAlpha(1 - a)
    self.restIcon:SetAlpha(1 - a)
  end
  if instant or self.ctx:Theme():ReducedMotion() then
    self.texts:SetScript("OnUpdate", nil)
    apply(target)
    return
  end
  self.texts:SetScript("OnUpdate", function(frame, dt)
    local a, step = frame:GetAlpha(), dt / TEXT_FADE
    a = target > a and math.min(a + step, target) or math.max(a - step, target)
    apply(a)
    if a == target then frame:SetScript("OnUpdate", nil) end
  end)
end

-- Resting ---------------------------------------------------------------------------------------------------------
function P:UpdateResting()
  if not self.restIcon then return end
  local resting = IsResting()
  local icon = resting and self.ctx:Get("restIcon")
  local glow = resting and self.ctx:Get("restGlow")
  self.restIcon:SetShown(icon)
  if self.restAnim then if icon then self.restAnim:Play() else self.restAnim:Stop() end end
  self.glow:SetShown(glow)
  if glow and not self.ctx:Theme():ReducedMotion() then
    self.glowAnim:Play()
  else
    self.glowAnim:Stop()
    self.glow:SetAlpha(0.3)
  end
end

-- Tooltip -----------------------------------------------------------------------------------------------------
-- The shared tooltip (ctx:Tooltip): rows, state lines in the fill colors, mouse hints last, only for the clicks
-- that are on (Clicks).
function P:ShowTooltip(frame)
  local s = self:Snapshot()
  local ctx = self.ctx
  local quest, rested = ctx:Get("questColor"), ctx:Get("restedColor")
  local tip = ctx:Tooltip(frame)
  tip:Title("Experience")
  if s.questXP > 0 and s.xp + s.questXP >= s.max then tip:Line("Turning in your completed quests levels you up", quest, true) end
  if IsResting() then tip:Line("Resting: rested XP is building up", rested, true) end
  tip:Row("XP", ("%s / %s  (%s)"):format(fmt(s.xp), fmt(s.max), pct(s.xp / s.max * 100)))
  tip:Row("Remaining", fmt(s.max - s.xp))
  if s.questXP > 0 then tip:Row(("Completed quests (%d)"):format(s.questCount), "+" .. fmt(s.questXP), quest) end
  if s.rested > 0 then tip:Row("Rested", "+" .. fmt(s.rested), rested) end
  tip:Gap()
  tip:Row("Session", ("%s  (%s active)"):format(F.Delta(s.gained), duration(s.active)))
  if s.rate then tip:Row("XP per hour", fmt(s.rate * 3600)) end
  if s.ttl then tip:Row("Time to level", F.Approx(duration(s.ttl))) end
  if s.kills then tip:Row("Kills to level", F.Approx(fmt(s.kills))) end
  if ctx:Get("clickInfo") then tip:Hint("LeftButton", nil, "Show or hide the info line") end
  if ctx:Get("clickReset") then tip:Hint("LeftButton", "Ctrl", "Reset session") end
  tip:Hint("RightButton", nil, "Settings")
  tip:Show()
end
