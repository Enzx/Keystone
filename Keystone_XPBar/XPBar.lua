-- Keystone plugin: XP bar.
-- Features ported from XPForever (MIT, by Palanim), rebuilt the Keystone way: quest XP ahead of the fill,
-- rested XP after it (own colors and opacity), segments, shaded fill, a glide with a level-up sequence, a
-- flash on gains, the bar text (chosen items: on hover, always or never) with a percentage that makes room
-- for it, the resting "Zzz" and a breathing golden glow, an info line (its own panel, docked above the bar),
-- session statistics on an active clock (XP/h, time and kills to level), click actions, and hiding
-- Blizzard's own XP bar. Keystone's own: gain badges, count-up, level-up toast, visibility rules, idle fade,
-- and the element looks (ARCHITECTURE §9.1): Match theme (the theme's frame and bar, the Blizzard bar art on
-- Blizzard themes), Blizzard (the game's bar art on every theme), Bronze (WoW: Forever's action-bar style) and
-- Minimal (a thin line, no frame), picked in the mover's style popover with the bar's quick options.
local _, X = ...
local Stats = X.Stats
local K = LibStub("Keystone-1.0")
local F = K.Format
local P = K:NewPlugin("xp.bar")
P.title = "XP Bar"

local GLIDE, FLASH, TEXT_FADE = 0.4, 0.8, 0.15
local TICK = 5
local CLASSIFY_DELAY, QUEST_MATCH_WINDOW, TURNED_IN_MEMORY = 0.5, 2, 10
local REST_GOLD = { 1.0, 0.82, 0.35 }
local REST_ICON_ATLAS = "UI-HUD-UnitFrame-Player-Rest-Flipbook"

-- Text items: shown on the bar (prefix "bar") and in the info line (prefix "info").
local ITEMS = {
  { id = "Level", label = "Level" },
  { id = "XP", label = "XP" },
  { id = "Remaining", label = "Remaining" },
  { id = "Percent", label = "Percent" },
  { id = "Quests", label = "Quests", color = "questColor" },
  { id = "Rested", label = "Rested", color = "restedColor" },
  { id = "Rate", label = "XP/h" },
  { id = "Time", label = "Level in" },
  { id = "Kills", label = "Kills" },
  { id = "Session", label = "Session" },
}
local BAR_ON = { Level = true, XP = true, Remaining = true, Rate = true, Time = true }
local INFO_ON = { Quests = true, Rested = true, Rate = true, Time = true, Kills = true }

local function barOn(item) return BAR_ON[item.id] end
local function infoOn(item) return INFO_ON[item.id] end

-- Inside the status bar the bar takes the status bar's rules, fade and place; the XP bar's own then reach only
-- the info line, so with the info line off they do nothing.
local function embeddedAlone(ctx)
  return P.embedded ~= nil and not (ctx and ctx:Get("infoEnabled")), "in the status bar now: set it on the Status Bar page"
end

-- Sections follow the design language: Look, Content, the bar's own (Resting, Info line, Statistics, Feedback),
-- Visibility. refresh: what a change redoes (ROUTES, at the end of the file).
P.options = {
  K.Options.Header("Look"),
  K.Options.FontSize({ hint = "level, side text and the text on the bar", refresh = "look" }),
  { key = "color", type = "color", label = "XP color", theme = "color.accent", refresh = "look" },
  { key = "questColor", type = "color", label = "Quest color", default = "FFB32E", refresh = "look" },
  { key = "questAlpha", type = "range", label = "Quest opacity", min = 0.1, max = 1, step = 0.05, default = 0.45,
    requires = "showQuestXP", refresh = "look" },
  { key = "restedColor", type = "color", label = "Rested color", default = "3894FF", refresh = "look" },
  { key = "restedAlpha", type = "range", label = "Rested opacity", min = 0.1, max = 1, step = 0.05, default = 0.3,
    requires = "showRested", refresh = "look" },
  { key = "showSegments", type = "toggle", label = "Segments", default = true, hint = "20 parts, like the default bar",
    refresh = "look" },
  { key = "lineThickness", type = "range", label = "Line thickness", min = 1, max = 8, step = 1, default = 3,
    hint = "the bar's height as a line", disabled = function() return P.look ~= "minimal", "pick the Minimal look first" end,
    refresh = "look" },
  { key = "shadedFill", type = "toggle", label = "Shaded fill", default = true, hint = "a shadow along the bottom of the fill",
    disabled = function() return P.blizzardLook, "Blizzard's bar art has its own shading" end, refresh = "look" },
  { key = "animate", type = "toggle", label = "Animate changes", default = true, hint = "glide and flash on gains",
    refresh = "fills" },

  K.Options.Header("Content"),
  { key = "text", type = "select", label = "Side text", default = "cur",
    values = { { value = "cur", text = "Current / max" }, { value = "pct", text = "Percent" },
               { value = "left", text = "Remaining" }, { value = "none", text = "Off" } },
    hint = "the figures to the right of the bar", refresh = "layout" },
  { key = "showLevel", type = "toggle", label = "Level", default = true, hint = "\"Lv 23\" to the left of the bar",
    refresh = "layout" },
  { key = "showPercent", type = "toggle", label = "Percent on the bar", default = false,
    hint = "in the middle of the fill; gives way to the bar text", refresh = "texts" },
  { key = "showQuestXP", type = "toggle", label = "Quest XP", default = true, hint = "completed quests in your log",
    refresh = "fills" },
  { key = "showRested", type = "toggle", label = "Rested XP", default = true, refresh = "fills" },
  { key = "barText", type = "select", label = "Bar text", default = "hover",
    values = { { value = "hover", text = "On mouseover" }, { value = "always", text = "Always" }, { value = "never", text = "Never" } },
    hint = "a line of the readings below, written over the bar", refresh = "barText" },
  { type = "group", label = "Bar text shows", children = K.Options.ItemToggles(ITEMS, "bar", barOn,
    { requires = { key = "barText", isNot = "never", reason = "Bar text is set to Never" }, refresh = "barText" }) },

  K.Options.Header("Resting"),
  { key = "restIcon", type = "toggle", label = "Zzz while resting", default = true, refresh = "resting" },
  { key = "restGlow", type = "toggle", label = "Golden glow while resting", default = true, refresh = "resting" },

  K.Options.Header("Info line"),
  { key = "infoEnabled", type = "toggle", label = "Info line", default = true, hint = "left-click the bar to toggle",
    refresh = "visibility" },
  K.Options.FontSize({ key = "infoFontSize", min = 9, requires = "infoEnabled", refresh = "look" }),
  { type = "group", label = "Info line shows", children = K.Options.ItemToggles(ITEMS, "info", infoOn,
    { requires = "infoEnabled", refresh = "texts" }) },

  K.Options.Header("Statistics"),
  { key = "rateWindow", type = "select", label = "XP/h over", default = 600,
    values = { { value = 300, text = "Last 5 minutes" }, { value = 600, text = "Last 10 minutes" },
               { value = 1800, text = "Last 30 minutes" }, { value = 0, text = "Whole session" } },
    hint = "active time only: idle time doesn't count", refresh = "texts" },
  { key = "resetSession", type = "execute", label = "Session", buttonText = "Reset session",
    func = function(ctx) P:ResetSession(ctx) end, hint = "or ctrl-click the bar" },

  K.Options.Header("Feedback"),
  { key = "deltas", type = "toggle", label = "XP gain badges", default = true,
    hint = "\"+1,240 XP\" over the bar for each gain; quick gains add up in one" },
  { key = "deltaAt", type = "select", label = "Badge place", default = "fill",
    values = { { value = "fill", text = "At the fill's edge" }, { value = "start", text = "Start of the bar" },
               { value = "middle", text = "Middle of the bar" }, { value = "end", text = "End of the bar" } },
    hint = "where along the bar the badge appears", requires = "deltas" },
  { key = "levelToast", type = "toggle", label = "Level-up toast", default = true },

  K.Options.Header("Visibility"),
  K.Options.Tooltip(),
  { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's XP bar", default = true, refresh = "blizzard" },
  { key = "hideAtMax", type = "toggle", label = "Hide at max level", default = true, refresh = "maxLevel" },
  K.Options.Visibility("[combat] show; [mod:alt] show; fade", { disabled = embeddedAlone, refresh = "visibility" }),
  K.Options.IdleOpacity({ disabled = embeddedAlone, refresh = "visibility" }),
  K.Options.ResetPosition("xp.bar", "xp.info", { disabled = embeddedAlone }),
}

-- Helpers -------------------------------------------------------------------------------------------------------
local fmt, duration = F.Number, F.Duration
local function pct(v) return F.Percent(v, 1) end

local function hasAtlas(name) return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil end

local function atMaxLevel()
  if IsPlayerAtEffectiveMaxLevel then return IsPlayerAtEffectiveMaxLevel() end
  local maxLevel = (GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion())
    or (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60
  return UnitLevel("player") >= maxLevel
end

local function xpDisabled() return IsXPUserDisabled and IsXPUserDisabled() or false end

-- Stretches a texture over [from, to] (fractions) of the fill area; atlases are cropped, not squashed.
local function span(tex, area, from, to)
  local w = area:GetWidth()
  from, to = math.max(0, math.min(from, 1)), math.max(0, math.min(to, 1))
  if to <= from or not w or w <= 0 then tex:Hide() return end
  tex:ClearAllPoints()
  tex:SetPoint("TOPLEFT", area, "TOPLEFT", from * w, 0)
  tex:SetPoint("BOTTOMLEFT", area, "BOTTOMLEFT", from * w, 0)
  tex:SetWidth(math.max(1, (to - from) * w))
  local info = tex.atlasInfo
  if info then
    local l, r = info.leftTexCoord, info.rightTexCoord
    tex:SetTexCoord(l + (r - l) * from, l + (r - l) * to, info.topTexCoord, info.bottomTexCoord)
  end
  tex:Show()
end

local function useColor(tex, r, g, b, a)
  tex.atlasInfo = nil
  tex:SetColorTexture(r, g, b, a)
end

local function useAtlas(tex, atlas)
  local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
  if not info then return false end
  tex:SetAtlas(atlas)
  tex:SetVertexColor(1, 1, 1, 1)
  tex.atlasInfo = info
  return true
end

-- Session statistics ---------------------------------------------------------------------------------------
function P:Reading() return { xp = UnitXP("player"), max = math.max(1, UnitXPMax("player")), level = UnitLevel("player") } end

function P:StartSession(ctx, fresh)
  if fresh or not Stats.Valid(ctx.char.session) then ctx.char.session = Stats.NewSession(time()) end
  self.session = ctx.char.session
  self.clock = Stats.NewClock(GetTime())
end

function P:ResetSession(ctx)
  ctx = ctx or self.ctx
  self:StartSession(ctx, true)
  self:RefreshTexts()
  ctx:Feedback("toast", { text = "XP session reset", kind = "info", priority = "low" })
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

-- One line of the enabled items: labels in the title color, values in text color or their fill color.
function P:BuildText(prefix, s)
  local Theme = self.ctx:Theme()
  local labelHex, valueHex = Theme:Hex("title"), Theme:Hex("text")
  local parts = {}
  for _, item in ipairs(ITEMS) do
    if self.ctx:Get(prefix .. item.id) then
      local v = self:ItemValue(item.id, s)
      if v then
        local vh = item.color and self.ctx:Get(item.color) or valueHex
        parts[#parts + 1] = F.Color(labelHex, item.label) .. " " .. F.Color(vh, v)
      end
    end
  end
  return table.concat(parts, "  |cff808080·|r  ")
end

-- Building ---------------------------------------------------------------------------------------------------
function P:Build(f, ctx)
  local W = ctx:UI()
  self.frame = f
  self.level = W.Text(f, "body", "text2")
  self.num = W.Text(f, "number", "text")
  self.num:SetJustifyH("RIGHT")
  self.bar = W.StatusBar(f)
  local area = self.bar.bar -- the fill area (StatusBar frame)

  self.questFill = area:CreateTexture(nil, "ARTWORK", nil, 1)
  self.restedFill = area:CreateTexture(nil, "ARTWORK", nil, 2)
  self.shade = area:CreateTexture(nil, "ARTWORK", nil, 3)
  self.shade:SetTexture("Interface\\Buttons\\WHITE8X8")
  self.shade:SetPoint("TOPLEFT", area:GetStatusBarTexture(), "TOPLEFT")
  self.shade:SetPoint("BOTTOMRIGHT", area:GetStatusBarTexture(), "BOTTOMRIGHT")
  if CreateColor then self.shade:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0.45), CreateColor(0, 0, 0, 0)) end

  -- Flash: the newly gained section lights up and fades.
  local flashFrame = CreateFrame("Frame", nil, area)
  flashFrame:SetAllPoints()
  flashFrame:Hide()
  self.flashTex = flashFrame:CreateTexture(nil, "OVERLAY")
  local flash = flashFrame:CreateAnimationGroup()
  local fade = flash:CreateAnimation("Alpha")
  fade:SetFromAlpha(0.9)
  fade:SetToAlpha(0)
  fade:SetDuration(FLASH)
  fade:SetSmoothing("OUT")
  flash:SetScript("OnFinished", function() flashFrame:Hide() end)
  self.flashFrame, self.flashAnim = flashFrame, flash

  -- Texts over the bar: the percentage and the "Zzz" make room for the bar text (opposite fades).
  local over = CreateFrame("Frame", nil, self.bar)
  over:SetAllPoints()
  over:SetFrameLevel(self.bar:GetFrameLevel() + 6)
  self.over = over
  self.percent = W.Text(over, "overlay", "title")
  self.percent:SetPoint("CENTER", 0, 0)
  local texts = CreateFrame("Frame", nil, over)
  texts:SetAllPoints()
  texts:SetAlpha(0)
  self.texts = texts
  self.barText = W.Text(texts, "small", "text")
  self.barText:SetPoint("LEFT", 6, 0)
  self.barText:SetPoint("RIGHT", -6, 0)
  self.barText:SetJustifyH("CENTER")

  -- "Zzz" while resting (the portrait's own flipbook art), at the bar's right end.
  local rest = CreateFrame("Frame", nil, over)
  rest:SetSize(20, 20)
  rest:SetPoint("RIGHT", -4, 1)
  rest:Hide()
  if hasAtlas(REST_ICON_ATLAS) then
    local tex = rest:CreateTexture(nil, "ARTWORK")
    tex:SetAtlas(REST_ICON_ATLAS)
    tex:SetSize(22, 22)
    tex:SetPoint("CENTER")
    local anim = rest:CreateAnimationGroup()
    anim:SetLooping("REPEAT")
    local ok, book = pcall(anim.CreateAnimation, anim, "FlipBook")
    if ok and book then
      book:SetTarget(tex)
      book:SetDuration(1.5)
      book:SetFlipBookRows(7)
      book:SetFlipBookColumns(6)
      book:SetFlipBookFrames(42)
      book:SetFlipBookFrameWidth(0)
      book:SetFlipBookFrameHeight(0)
      self.restAnim = anim
    end
  end
  self.restIcon = rest

  -- Golden glow while resting: Blizzard's frame art in gold (Blizzard look), else edges and a soft halo.
  local glow = CreateFrame("Frame", nil, self.bar)
  glow:SetAllPoints()
  glow:SetFrameLevel(self.bar:GetFrameLevel() + 5)
  glow:Hide()
  glow.art = glow:CreateTexture(nil, "OVERLAY")
  glow.art:SetAllPoints()
  glow.art:SetBlendMode("ADD")
  glow.pieces = {}
  local r, g, b = REST_GOLD[1], REST_GOLD[2], REST_GOLD[3]
  for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 2 },
                       { "TOPLEFT", "BOTTOMLEFT", 2, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 2, nil } }) do
    local t = glow:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(r, g, b, 1)
    t:SetPoint(e[1])
    t:SetPoint(e[2])
    if e[3] then t:SetWidth(e[3]) end
    if e[4] then t:SetHeight(e[4]) end
    glow.pieces[#glow.pieces + 1] = t
  end
  if CreateColor then
    for _, side in ipairs({ "TOP", "BOTTOM" }) do
      local halo = glow:CreateTexture(nil, "BACKGROUND")
      halo:SetTexture("Interface\\Buttons\\WHITE8X8")
      halo:SetHeight(6)
      if side == "TOP" then
        halo:SetPoint("BOTTOMLEFT", glow, "TOPLEFT")
        halo:SetPoint("BOTTOMRIGHT", glow, "TOPRIGHT")
        halo:SetGradient("VERTICAL", CreateColor(r, g, b, 0.25), CreateColor(r, g, b, 0))
      else
        halo:SetPoint("TOPLEFT", glow, "BOTTOMLEFT")
        halo:SetPoint("TOPRIGHT", glow, "BOTTOMRIGHT")
        halo:SetGradient("VERTICAL", CreateColor(r, g, b, 0), CreateColor(r, g, b, 0.25))
      end
      glow.pieces[#glow.pieces + 1] = halo
    end
  end
  local breathe = glow:CreateAnimationGroup()
  breathe:SetLooping("BOUNCE")
  local a = breathe:CreateAnimation("Alpha")
  a:SetFromAlpha(0.15)
  a:SetToAlpha(0.45)
  a:SetDuration(2)
  a:SetSmoothing("IN_OUT")
  self.glow, self.glowAnim = glow, breathe

  -- Drives the glide; OnUpdate only while it runs.
  self.animator = CreateFrame("Frame", nil, f)

  f:EnableMouse(true)
  f:SetScript("OnEnter", function(frame)
    P.hovered = true
    P:UpdateTextVisibility()
    P:ShowTooltip(frame)
  end)
  f:SetScript("OnLeave", function(frame)
    P.hovered = false
    P:UpdateTextVisibility()
    ctx:HideTooltip(frame)
  end)
  f:SetScript("OnMouseUp", function(_, button)
    if button == "LeftButton" and IsControlKeyDown() then
      P:ResetSession(ctx)
    elseif button == "LeftButton" then
      ctx:Set("infoEnabled", not ctx:Get("infoEnabled"))
    elseif button == "RightButton" then
      ctx:OpenSettings()
    end
  end)
  area:HookScript("OnSizeChanged", function() P:Draw(P.display or P:Target()) end)
  f:HookScript("OnSizeChanged", function() P:Layout() end)
end

function P:BuildInfo(f, ctx)
  local W = ctx:UI()
  self.infoFrame = f
  self.infoText = W.Text(f, "body", "text")
  self.infoText:SetPoint("CENTER")
end

-- Look ---------------------------------------------------------------------------------------------------------
-- The element looks the host's style popover offers (Match theme is the host's own first card). Blizzard needs the
-- game's bar art; without it on the client the bar is drawn in Match theme.
local LOOKS = {
  { key = "blizzard", label = "Blizzard", hint = "the game's own XP bar art, on every theme",
    available = function()
      local art = P.ctx and P.ctx:UI().BAR_ART
      return art ~= nil and hasAtlas(art.frame) and hasAtlas(art.background)
    end },
  { key = "bronze", label = "Bronze", hint = "WoW: Forever's action-bar style: bronze edge, dark track" },
  { key = "minimal", label = "Minimal", hint = "a thin line, no frame" },
}
-- The bar's few real options, shown in the popover; the info line's own.
local QUICK = { "fontSize", "showLevel", "text", "barText", "showSegments", "lineThickness", "infoEnabled" }
local INFO_QUICK = { "infoEnabled", "infoFontSize" }
for _, item in ipairs(ITEMS) do INFO_QUICK[#INFO_QUICK + 1] = "info" .. item.id end

-- Called by the host with the look in use (nil: Match theme) and the element's Advanced choices.
function P:SetElementLook(look, advanced)
  self.look, self.advanced = look, advanced or {}
  self:ApplyLook(self.ctx)
end

function P:SetInfoLook(advanced)
  self.infoAdvanced = advanced or {}
  self:ApplyInfoFont()
end

function P:ApplyInfoFont()
  if not self.infoText then return end
  local font = K:FontPath(self.infoAdvanced and self.infoAdvanced.font)
  self.ctx:Theme():ApplyFont("body", self.ctx:Get("infoFontSize"), font, false, nil, self.infoText)
end

function P:ApplyLook(ctx)
  if not self.bar then return end
  local adv = self.advanced or {}
  -- The bar's look; the panel draws no frame of its own under a look that brings one (or none), unless the
  -- element has its own background or border.
  self.bar:SetLook(self.look, adv.statusbar)
  ctx:UI().SetShell(self.frame, { frameless = self.look ~= nil, background = adv.background, border = adv.border })
  local blizzard = self.bar.BlizzardLook and self.bar:BlizzardLook()
  self.blizzardLook = blizzard
  self.bar:SetColor(K.HexToRGB(ctx:Get("color")))
  self.bar:SetSegments(ctx:Get("showSegments") and 20 or 0)
  self.shade:SetShown(ctx:Get("shadedFill") and not blizzard)

  local qr, qg, qb = K.HexToRGB(ctx:Get("questColor"))
  useColor(self.questFill, qr, qg, qb, ctx:Get("questAlpha"))
  -- Rested: Blizzard's own prediction fill in the Blizzard look while the color is the default.
  local art = ctx:UI().BAR_ART
  local customRested = ctx:Get("restedColor") ~= "3894FF" or ctx:Get("restedAlpha") ~= 0.3
  if not (blizzard and not customRested and art and useAtlas(self.restedFill, art.prediction)) then
    local rr, rg, rb = K.HexToRGB(ctx:Get("restedColor"))
    useColor(self.restedFill, rr, rg, rb, ctx:Get("restedAlpha"))
  end
  local xr, xg, xb = K.HexToRGB(ctx:Get("color"))
  self.flashTex:SetColorTexture(xr + (1 - xr) * 0.5, xg + (1 - xg) * 0.5, xb + (1 - xb) * 0.5, 1)

  -- Rest glow follows the look: the frame art in gold, or edges and halo.
  local glowArt = blizzard and art and hasAtlas(art.frame)
  if glowArt then
    self.glow.art:SetAtlas(art.frame)
    self.glow.art:SetVertexColor(REST_GOLD[1], REST_GOLD[2], REST_GOLD[3])
  end
  self.glow.art:SetShown(glowArt and true or false)
  for _, piece in ipairs(self.glow.pieces) do piece:SetShown(not glowArt) end

  -- Runs after the widgets' own theme styling, so the chosen sizes win over the theme's. The element's own font
  -- (Advanced) is for the words: the figures keep the number font, as with the Appearance font.
  local Theme = ctx:Theme()
  local size = math.max(8, ctx:Get("fontSize"))
  local font = K:FontPath(adv.font)
  Theme:ApplyFont("body", size, font, false, nil, self.level)
  Theme:ApplyFont("number", size, nil, false, nil, self.num)
  Theme:ApplyFont("small", math.max(8, size - 1), font, false, nil, self.barText)
  Theme:ApplyFont("overlay", size, font, false, nil, self.percent)
  self:ApplyInfoFont()
  self:Layout()
  self:Draw(self.display or self:Target())
  self:UpdateResting()
end

function P:Layout()
  local f = self.frame
  if not f then return end
  local showLevel = self.ctx:Get("showLevel")
  local showText = self.ctx:Get("text") ~= "none"
  self.level:ClearAllPoints()
  self.level:SetPoint("LEFT", f, "LEFT", 10, 0)
  self.level:SetShown(showLevel)
  self.num:ClearAllPoints()
  self.num:SetPoint("RIGHT", f, "RIGHT", -10, 0)
  self.num:SetShown(showText)
  self.bar:ClearAllPoints()
  if showLevel then self.bar:SetPoint("LEFT", self.level, "RIGHT", 8, 0) else self.bar:SetPoint("LEFT", f, "LEFT", 8, 0) end
  -- Room for "123,456 / 234,567" at the chosen font size.
  local sideWidth = math.max(136, math.floor(self.ctx:Get("fontSize") * 11 + 0.5))
  if showText then self.bar:SetPoint("RIGHT", f, "RIGHT", -sideWidth, 0) else self.bar:SetPoint("RIGHT", f, "RIGHT", -8, 0) end
  -- The bar's height: Minimal is a line of its own thickness; Bronze takes most of the panel (its edge and bevel
  -- sit inside); the others leave room around it. Embedded in the status bar the slot is short: the bar takes most
  -- of it.
  local h = f:GetHeight()
  if self.look == "minimal" then
    self.bar:SetHeight(math.max(1, math.min(self.ctx:Get("lineThickness"), h)))
  elseif self.look == "bronze" then
    self.bar:SetHeight(math.max(10, h - (self.embedded and 2 or 6)))
  else
    self.bar:SetHeight(math.max(4, h - (self.embedded and 6 or 14)))
  end
end

-- Fills and the glide ----------------------------------------------------------------------------------------
-- Target as fractions of the level: end of XP, of quest XP and of rested XP. Its level is the one the bar is
-- drawn at (Stats.ShownLevel): a level-up counted early starts the level-up sequence at once.
function P:Target()
  local r = self.reading or self:Reading()
  local quest = self.ctx:Get("showQuestXP") and (self.questXP or 0) or 0
  local rested = self.ctx:Get("showRested") and (GetXPExhaustion() or 0) or 0
  return { xp = r.xp / r.max, quest = (r.xp + quest) / r.max, rested = (r.xp + quest + rested) / r.max,
    level = Stats.ShownLevel(r) }
end

function P:Draw(d)
  if not self.bar or not d then return end
  local area = self.bar.bar
  area:SetValue(math.min(d.xp, 1))
  span(self.questFill, area, d.xp, d.quest)
  span(self.restedFill, area, d.quest, d.rested)
end

local function same(a, b)
  return a.level == b.level and math.abs(a.xp - b.xp) < 1e-6 and math.abs(a.quest - b.quest) < 1e-6
    and math.abs(a.rested - b.rested) < 1e-6
end

function P:Flash(from, to)
  if to <= from or self.ctx:Theme():Intensity() == "off" then return end
  self.flashFrame:Show()
  span(self.flashTex, self.bar.bar, from, to)
  self.flashAnim:Stop()
  self.flashAnim:Play()
end

local RESET = {}
local GLIDE_KEYS = { "xp", "quest", "rested" }
function P:Play(steps)
  self.steps, self.goal = steps, steps[#steps]
  self:NextStep()
end

function P:NextStep()
  local step = table.remove(self.steps, 1)
  if not step then
    self.animator:SetScript("OnUpdate", nil)
    self.goal = nil
    return
  end
  if step == RESET then
    self.display = { xp = 0, quest = 0, rested = 0, level = self.goal.level }
    return self:NextStep()
  end
  local from, elapsed = { xp = self.display.xp, quest = self.display.quest, rested = self.display.rested }, 0
  self.animator:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    local t = math.min(elapsed / GLIDE, 1)
    local k = 1 - (1 - t) ^ 3
    for _, key in ipairs(GLIDE_KEYS) do
      self.display[key] = from[key] + (step[key] - from[key]) * k
    end
    self.display.level = step.level
    self:Draw(self.display)
    if t >= 1 then self:NextStep() end
  end)
end

function P:StopGlide()
  if self.animator then self.animator:SetScript("OnUpdate", nil) end
  self.steps, self.goal = nil, nil
end

function P:Refresh(ctx)
  ctx = ctx or self.ctx
  if not self.bar then return end
  local target = self:Target()
  local d = self.display
  local animate = ctx:Get("animate") and not ctx:Theme():ReducedMotion() and self.frame:IsVisible()
  if not d or not animate then
    self:StopGlide()
    self.display = target
    self:Draw(target)
  elseif target.level > d.level then
    -- Level-up: fill to the end, start over, glide to the new value.
    self:Flash(d.xp, 1)
    self:Play({ { xp = 1, quest = 1, rested = 1, level = d.level }, RESET, target })
  elseif not same(target, self.goal or d) then
    if target.xp > d.xp then self:Flash(d.xp, target.xp) end
    self:Play({ target })
  elseif not self.goal then
    self:Draw(d)
  end
  self:RefreshTexts()
end

-- Texts ---------------------------------------------------------------------------------------------------------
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
    self.infoFrame:SetSize(math.max(40, self.infoText:GetStringWidth() + 16), math.max(14, self.ctx:Get("infoFontSize") + 6))
  end
end

-- Bar text on hover / always / never; the percentage and the Zzz fade the opposite way.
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

-- Hiding Blizzard's XP bar ------------------------------------------------------------------------------
-- Its alpha is held at 0 (the game sets it back at runtime); its container stays, so the action bar
-- layout doesn't shift. Undone when the option or the plugin is turned off.
function P:BlizzardBars()
  local list = {}
  if StatusTrackingBarManager and StatusTrackingBarInfo and StatusTrackingBarInfo.BarsEnum then
    local idx = StatusTrackingBarInfo.BarsEnum.Experience
    for _, container in ipairs(StatusTrackingBarManager.barContainers or {}) do
      local bar = container.bars and container.bars[idx]
      if bar then
        list[#list + 1] = bar
        if bar.ExhaustionTick then list[#list + 1] = bar.ExhaustionTick end
      end
    end
  end
  for _, name in ipairs({ "MainMenuExpBar", "ExhaustionTick" }) do
    if _G[name] then list[#list + 1] = _G[name] end
  end
  return list
end

-- While not hiding, the bars are left alone (another addon may manage them); they are given back once,
-- when hiding stops.
function P:ApplyBlizzardBar(ctx)
  local hide = ctx.active and ctx:Get("hideBlizzard")
  local wasHiding = self.hidingBlizzard
  self.hidingBlizzard = hide
  for _, frame in ipairs(self:BlizzardBars()) do
    if not self.silenced[frame] then
      self.silenced[frame] = true
      ctx:Hook(frame, "SetAlpha", function(f, alpha)
        if P.hidingBlizzard and alpha and alpha > 0 then f:SetAlpha(0) end
      end)
      ctx:HookScript(frame, "OnShow", function(f) if P.hidingBlizzard then f:SetAlpha(0) end end)
    end
    if hide then
      frame:SetAlpha(0)
      if frame.EnableMouse then frame:EnableMouse(false) end
    elseif wasHiding then
      frame:SetAlpha(1)
      if frame.EnableMouse then frame:EnableMouse(true) end
    end
  end
end

-- Tooltip -----------------------------------------------------------------------------------------------------
-- The shared tooltip (ctx:Tooltip): rows, state lines in the fill colors, mouse hints last.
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
  if s.ttl then tip:Row("Level in", F.Approx(duration(s.ttl))) end
  if s.kills then tip:Row("Kills to level", F.Approx(fmt(s.kills))) end
  tip:Hint("LeftButton", nil, "Show or hide the info line")
  tip:Hint("LeftButton", "Ctrl", "Reset session")
  tip:Hint("RightButton", nil, "Settings")
  tip:Show()
end

-- Visibility ------------------------------------------------------------------------------------------------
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

-- The gain badge ------------------------------------------------------------------------------------------------
-- Where the badge goes on the fill area (Feedback.lua asks when it shows; gains within half a second share one):
-- along the bar at the "Badge place", over the bar and on the screen (Stats.BadgeX), above the bar, or below
-- it when there's no room above (a status bar along the top edge). The fill's edge is the target's, not the
-- glide's, so the badge marks where the gain took the bar. Sizes arrive in the badge's units; the bar's and the
-- screen's are turned into them.
local BADGE_GAP, BADGE_RISE = 4, 10

function P:PlaceBadge(width, height, scale)
  local area = self.bar and self.bar.bar
  if not area then return nil end
  local left, top, w = area:GetLeft(), area:GetTop(), area:GetWidth()
  if not (left and top and w and w > 0 and scale and scale > 0) then return nil end
  local k, ui = area:GetEffectiveScale() / scale, UIParent:GetEffectiveScale() / scale
  local x = Stats.BadgeX(self.ctx:Get("deltaAt"), self:Target().xp, w * k, width, left * k, UIParent:GetWidth() * ui)
  if Stats.BadgeBelow(UIParent:GetHeight() * ui - top * k, height + BADGE_GAP + BADGE_RISE) then
    return "TOPLEFT", "BOTTOMLEFT", x, -BADGE_GAP, true
  end
  return "BOTTOMLEFT", "TOPLEFT", x, BADGE_GAP, false
end

local function placeBadge(width, height, scale) return P:PlaceBadge(width, height, scale) end

-- Updates -------------------------------------------------------------------------------------------------------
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

-- Lifecycle -------------------------------------------------------------------------------------------------------
function P:OnEnable(ctx)
  self.ctx = ctx
  -- Fresh on every enable: teardown emptied the hook lists, so each frame's hooks are added again.
  self.silenced = setmetatable({}, { __mode = "k" })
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
    looks = LOOKS, quick = QUICK, advanced = { "statusbar", "font", "background", "border" },
    applyLook = function(_, look, advanced) P:SetElementLook(look, advanced) end,
  })
  -- The info line is its own panel: docked above the bar by default, movable in the mover.
  ctx:Panel("xp.info", {
    title = "XP Info", chrome = false,
    default = INFO_ABOVE,
    build = function(f) P:BuildInfo(f, ctx) end,
    quick = INFO_QUICK, advanced = { "font" },
    applyLook = function(_, _, advanced) P:SetInfoLook(advanced) end,
  })
  self:Layout()
  -- Embed/Release/Visible/Placed: hosts like the status bar; Snapshot: the readings (XP/h, time to level).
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
  -- Time-based texts (XP/h, time to level) and the active clock.
  ctx:Ticker(TICK, function()
    if not P:Dormant(ctx) then
      P:TickClock()
      P:RefreshTexts()
    end
    P:ApplyBlizzardBar(ctx)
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
  if self.hidingBlizzard then
    for _, frame in ipairs(self:BlizzardBars()) do
      frame:SetAlpha(1)
      if frame.EnableMouse then frame:EnableMouse(true) end
    end
  end
  self.hidingBlizzard = false
  self.reading, self.display = nil, nil
end

-- Setting changes ---------------------------------------------------------------------------------------------------
-- What each option's change redoes, from its refresh field (P.options); an option without one (or a key that is no
-- option) lays the bar out and updates it.
local REFRESH = K.Options.Collect(P.options, "refresh")
local ROUTES = {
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

function P:OnSettingChanged(ctx, key)
  ROUTES[REFRESH[key] or "layout"](self, ctx)
end
