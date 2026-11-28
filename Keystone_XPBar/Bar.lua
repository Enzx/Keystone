-- Keystone XP bar: the bar itself. Building its parts (the fill, quest and rested fills, shade, flash, the texts
-- over it, the resting "Zzz" and glow), the element looks the style popover offers, the layout, and the fills with
-- their glide and level-up sequence. The gain badge's place along the bar is here too.
local _, X = ...
local Stats, P = X.Stats, X.Plugin
local K = LibStub("Keystone-1.0")

local GLIDE, FLASH = 0.4, 0.8
local REST_GOLD = { 1.0, 0.82, 0.35 }
X.REST_GOLD = REST_GOLD
local REST_ICON_ATLAS = "UI-HUD-UnitFrame-Player-Rest-Flipbook"
local BADGE_GAP, BADGE_RISE = 4, 10
local EDGES = { { "TOPLEFT", "TOPRIGHT", nil, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 2 },
                { "TOPLEFT", "BOTTOMLEFT", 2, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 2, nil } }
local HALO_SIDES = { "TOP", "BOTTOM" }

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
  local info = C_Texture and K.SafeCall(C_Texture.GetAtlasInfo, atlas)
  if not info then return false end
  tex:SetAtlas(atlas)
  tex:SetVertexColor(1, 1, 1, 1)
  tex.atlasInfo = info
  return true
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
  if K.HasAtlas(REST_ICON_ATLAS) then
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
  for _, e in ipairs(EDGES) do
    local t = glow:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(r, g, b, 1)
    t:SetPoint(e[1])
    t:SetPoint(e[2])
    if e[3] then t:SetWidth(e[3]) end
    if e[4] then t:SetHeight(e[4]) end
    glow.pieces[#glow.pieces + 1] = t
  end
  if CreateColor then
    for _, side in ipairs(HALO_SIDES) do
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
  -- The clicks (DESIGN-LANGUAGE §7), each as its Clicks setting allows; right-click is always the settings.
  f:SetScript("OnMouseUp", function(_, button)
    if button == "LeftButton" and IsControlKeyDown() then
      if ctx:Get("clickReset") then P:ResetSession(ctx) end
    elseif button == "LeftButton" then
      if ctx:Get("clickInfo") then ctx:Set("infoEnabled", not ctx:Get("infoEnabled")) end
    elseif button == "RightButton" then
      ctx:OpenSettings()
    end
  end)
  area:HookScript("OnSizeChanged", function() P:Draw(P.display or P:Target()) end)
  f:HookScript("OnSizeChanged", function() P:Layout() end)
end

-- Look ---------------------------------------------------------------------------------------------------------
-- The element looks the host's style popover offers (Match theme is the host's own first card). Blizzard needs the
-- game's bar art; without it on the client the bar is drawn in Match theme.
X.LOOKS = {
  { key = "blizzard", label = "Blizzard", hint = "the game's own XP bar art, on every theme",
    available = function()
      local art = P.ctx and P.ctx:UI().BAR_ART
      return art ~= nil and K.HasAtlas(art.frame) and K.HasAtlas(art.background)
    end },
  { key = "bronze", label = "Bronze", hint = "WoW: Forever's action-bar style: bronze edge, dark track" },
  { key = "minimal", label = "Minimal", hint = "a thin line, no frame" },
}
-- The bar's few real options, shown in the popover; the info line's own.
X.QUICK = { "textFont", "textSize", "showLevel", "text", "barText", "showSegments", "lineThickness", "infoEnabled" }
X.INFO_QUICK = { "infoEnabled", "infoFont", "infoSize" }
for _, item in ipairs(X.ITEMS) do X.INFO_QUICK[#X.INFO_QUICK + 1] = "info" .. item.id end

-- Called by the host with the look in use (nil: Match theme) and the element's Advanced choices.
function P:SetElementLook(look, advanced)
  self.look, self.advanced = look, advanced or {}
  self:ApplyLook(self.ctx)
end

-- Rested XP keeps Blizzard's own prediction fill in the Blizzard look while neither its color nor its opacity was set.
local function customRested(ctx)
  return ctx:GetStored("restedColor") ~= nil or ctx:GetStored("restedAlpha") ~= nil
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
  local art = ctx:UI().BAR_ART
  if not (blizzard and not customRested(ctx) and art and useAtlas(self.restedFill, art.prediction)) then
    local rr, rg, rb = K.HexToRGB(ctx:Get("restedColor"))
    useColor(self.restedFill, rr, rg, rb, ctx:Get("restedAlpha"))
  end
  local xr, xg, xb = K.HexToRGB(ctx:Get("color"))
  self.flashTex:SetColorTexture(xr + (1 - xr) * 0.5, xg + (1 - xg) * 0.5, xb + (1 - xb) * 0.5, 1)

  -- Rest glow follows the look: the frame art in gold, or edges and halo.
  local glowArt = blizzard and art and K.HasAtlas(art.frame)
  if glowArt then
    self.glow.art:SetAtlas(art.frame)
    self.glow.art:SetVertexColor(REST_GOLD[1], REST_GOLD[2], REST_GOLD[3])
  end
  self.glow.art:SetShown(glowArt and true or false)
  for _, piece in ipairs(self.glow.pieces) do piece:SetShown(not glowArt) end

  self:ApplyFonts(ctx)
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
  local sideWidth = math.max(136, math.floor(self.ctx:Get("textSize") * 11 + 0.5))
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

-- The gain badge ------------------------------------------------------------------------------------------------
-- Where the badge goes on the fill area (Feedback.lua asks when it shows; gains within half a second share one):
-- along the bar at the "Badge place", over the bar and on the screen (Stats.BadgeX), above the bar, or below
-- it when there's no room above (a status bar along the top edge). The fill's edge is the target's, not the
-- glide's, so the badge marks where the gain took the bar. Sizes arrive in the badge's units; the bar's and the
-- screen's are turned into them.
function P:PlaceBadge(width, height, scale)
  local area = self.bar and self.bar.bar
  if not area then return nil end
  local left, top, w = area:GetLeft(), area:GetTop(), area:GetWidth()
  if not (left and top and w and w > 0 and scale and scale > 0) then return nil end
  local k, ui = area:GetEffectiveScale() / scale, UIParent:GetEffectiveScale() / scale
  local x = Stats.BadgeX(self.ctx:Get("badgePlace"), self:Target().xp, w * k, width, left * k, UIParent:GetWidth() * ui)
  if Stats.BadgeBelow(UIParent:GetHeight() * ui - top * k, height + BADGE_GAP + BADGE_RISE) then
    return "TOPLEFT", "BOTTOMLEFT", x, -BADGE_GAP, true
  end
  return "BOTTOMLEFT", "TOPLEFT", x, BADGE_GAP, false
end
