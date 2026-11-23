-- Keystone plugin: XP bar.
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("xp.bar")
P.title = "XP Bar"

local function validVisibility(v)
  local Layout = K:Internals().Layout
  return Layout.ValidateVisibility(v)
end

P.options = {
  { type = "header", label = "Display" },
  { key = "text", type = "select", label = "Text", default = "cur",
    values = { { value = "cur", text = "Current / max" }, { value = "pct", text = "Percent" },
               { value = "left", text = "Remaining" }, { value = "none", text = "Hidden" } } },
  { key = "showLevel", type = "toggle", label = "Show level", default = true },
  { key = "showRested", type = "toggle", label = "Show rested XP", default = true },
  { key = "color", type = "color", label = "Bar color", theme = "color.accent" },
  { type = "header", label = "Feedback" },
  { key = "deltas", type = "toggle", label = "XP gain badges", default = true,
    hint = "bursts within 0.5 s merge into one badge" },
  { key = "levelToast", type = "toggle", label = "Level-up toast", default = true },
  { type = "header", label = "Visibility" },
  { key = "hideAtMax", type = "toggle", label = "Hide at max level", default = true },
  { key = "visibility", type = "text", label = "Rules", default = "[combat] show; [mod:alt] show; fade", width = 300,
    validate = validVisibility, hint = "combat, group, raid, instance, resting, mounted, target, mod:alt, mouseover" },
  { key = "idleAlpha", type = "range", label = "Idle opacity", min = 0, max = 1, step = 0.05, default = 0.3 },
  { key = "reset", type = "execute", label = "Position", buttonText = "Reset position",
    func = function() K:Internals().Layout:ResetPosition("xp.bar") end },
}

local function atMaxLevel()
  if IsPlayerAtEffectiveMaxLevel then return IsPlayerAtEffectiveMaxLevel() end
  local maxLevel = (GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion())
    or (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60
  return UnitLevel("player") >= maxLevel
end

local function hexToRGB(hex)
  hex = (hex or "5B8CFF"):gsub("#", "")
  return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

local function fmt(n)
  local s = tostring(math.floor(n + 0.5))
  return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

function P:Build(f, ctx)
  local W = ctx:UI()
  self.frame = f
  self.level = W.Text(f, "body", "text2")
  self.num = W.Text(f, "number", "text")
  self.num:SetJustifyH("RIGHT")
  self.bar = W.StatusBar(f)
  local rested = self.bar.bar:CreateTexture(nil, "ARTWORK", nil, 1)
  rested:SetPoint("TOPLEFT", self.bar.bar:GetStatusBarTexture(), "TOPRIGHT")
  rested:SetPoint("BOTTOMLEFT", self.bar.bar:GetStatusBarTexture(), "BOTTOMRIGHT")
  self.rested = rested
  f:EnableMouse(true)
  f:SetScript("OnEnter", function(frame) P:ShowTooltip(frame) end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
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
  if showText then self.bar:SetPoint("RIGHT", f, "RIGHT", -136, 0) else self.bar:SetPoint("RIGHT", f, "RIGHT", -8, 0) end
  self.bar:SetHeight(math.max(4, f:GetHeight() - 14))
end

function P:ApplyColor(ctx)
  if not self.bar then return end
  local r, g, b = hexToRGB(ctx:Get("color"))
  self.bar:SetColor(r, g, b)
  -- With the Blizzard bar look, rested XP uses Blizzard's own prediction fill, as the default bar does.
  local art = ctx:UI().BAR_ART
  if self.bar.BlizzardLook and self.bar:BlizzardLook() and art and C_Texture and C_Texture.GetAtlasInfo(art.prediction) then
    self.rested:SetAtlas(art.prediction)
    self.rested:SetVertexColor(1, 1, 1, 1)
  else
    local ir, ig, ib = ctx:Theme():C("info")
    self.rested:SetColorTexture(ir, ig, ib, 0.35)
  end
end

function P:ApplyVisibility(ctx)
  local rules = ctx:Get("visibility")
  if ctx:Get("hideAtMax") and atMaxLevel() then rules = "hide" end
  ctx:SetPanelVisibility("xp.bar", rules, { idleAlpha = ctx:Get("idleAlpha"), delay = 4 })
end

function P:Text(cur, max)
  local mode = self.ctx:Get("text")
  if mode == "pct" then return ("%.1f%%"):format(cur / max * 100)
  elseif mode == "left" then return fmt(max - cur) .. " to go" end
  return fmt(cur) .. " / " .. fmt(max)
end

function P:Update(ctx)
  if not self.bar then return end
  local cur, max, lvl = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
  if not max or max <= 0 then max = 1 end
  local leveled = self.lastLevel and lvl > self.lastLevel
  if self.lastXP then
    local gain = leveled and ((self.lastMax - self.lastXP) + cur) or (cur - self.lastXP)
    if gain ~= 0 and ctx:Get("deltas") then
      ctx:Feedback("changed", { key = "xp", delta = gain, target = self.num:IsShown() and self.num or self.bar, suffix = " XP" })
    end
    if gain ~= 0 then ctx:WakePanel("xp.bar") end
  end
  if leveled then
    self.bar:SetValueNow(0)
    ctx:Feedback("attention", { target = self.frame, key = "xp.levelup" })
    if ctx:Get("levelToast") then
      ctx:Feedback("toast", { text = "Level " .. lvl .. "!", kind = "success", priority = "high" })
    end
    self:ApplyVisibility(ctx)
  end
  self.bar:SetSmooth(cur / max)
  local restedXP = ctx:Get("showRested") and (GetXPExhaustion() or 0) or 0
  local barW = self.bar.bar:GetWidth()
  local restW = math.min(restedXP, max - cur) / max * barW
  self.rested:SetWidth(math.max(0.01, restW))
  self.rested:SetShown(restW >= 1)
  self.level:SetText("Lv " .. lvl)
  local fromText = self.lastXP and not leveled and self.lastXP or cur
  if self.ctx:Get("text") == "cur" and fromText ~= cur then
    ctx:Feedback("count", { target = self.num, from = fromText, to = cur, format = function(v) return P:Text(v, max) end })
  else
    self.num:SetText(self:Text(cur, max))
  end
  self.lastXP, self.lastMax, self.lastLevel = cur, max, lvl
end

function P:ShowTooltip(frame)
  local cur, max = UnitXP("player"), math.max(1, UnitXPMax("player"))
  local rested = GetXPExhaustion() or 0
  GameTooltip:SetOwner(frame, "ANCHOR_TOP")
  GameTooltip:AddLine("Experience", 1, 1, 1)
  GameTooltip:AddDoubleLine("Current", ("%s / %s (%.1f%%)"):format(fmt(cur), fmt(max), cur / max * 100), 0.64, 0.66, 0.71, 1, 1, 1)
  GameTooltip:AddDoubleLine("Remaining", fmt(max - cur), 0.64, 0.66, 0.71, 1, 1, 1)
  if rested > 0 then GameTooltip:AddDoubleLine("Rested", fmt(rested), 0.64, 0.66, 0.71, 0.36, 0.78, 1) end
  GameTooltip:Show()
end

function P:OnEnable(ctx)
  self.ctx = ctx
  ctx:Panel("xp.bar", {
    title = "XP Bar", chrome = "bare", resizable = true, minSize = { 160, 16 }, maxSize = { 2400, 48 },
    default = { point = "BOTTOM", x = 0, y = 4, w = 560, h = 26 },
    visibility = ctx:Get("visibility"), fade = { idleAlpha = ctx:Get("idleAlpha"), delay = 4 },
    build = function(f) P:Build(f, ctx) end,
    onResize = function() P:Layout() P:Update(ctx) end,
  })
  self:Layout()
  self:ApplyVisibility(ctx)
  ctx:Themed(nil, function() P:ApplyColor(ctx) end)
  ctx:Provide("xp.display", { Wake = function() ctx:WakePanel("xp.bar") end })
  local function update() P:Update(ctx) end
  ctx:RegisterEvent("PLAYER_XP_UPDATE", update)
  ctx:RegisterEvent("PLAYER_LEVEL_UP", function() ctx:After(0.2, update) end)
  ctx:RegisterEvent("UPDATE_EXHAUSTION", update, { coalesce = 0.2 })
  ctx:RegisterEvent("PLAYER_ENTERING_WORLD", update)
  self.lastXP, self.lastLevel = nil, nil
  update()
end

function P:OnDisable()
  self.lastXP, self.lastLevel = nil, nil
end

function P:OnSettingChanged(ctx, key)
  if key == "color" then self:ApplyColor(ctx)
  elseif key == "visibility" or key == "idleAlpha" or key == "hideAtMax" then self:ApplyVisibility(ctx)
  else
    self:Layout()
    self.lastXP = nil
    self:Update(ctx)
  end
end
