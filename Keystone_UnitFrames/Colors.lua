-- Keystone unit frames: hidden-value tests, the colors (class, reaction, health and power, their color
-- curves), the health and power bar paint, and the value and name texts.
local _, U = ...
local Model, P = U.Model, U.Plugin
local K = LibStub("Keystone-1.0")
local F = K.Format

local isSecret = issecretvalue or function() return false end
local function readable(...)
  for i = 1, select("#", ...) do
    if isSecret((select(i, ...))) then return false end
  end
  return true
end
-- A flag the game may hide: hidden counts as false (callers that care use the secret path themselves).
local function truthy(v)
  if isSecret(v) then return false end
  return v and true or false
end

local GRAY = { 0.5, 0.5, 0.5 }

-- Colors ------------------------------------------------------------------------------------------------------
local function hexRGB(hex) return K.HexToRGB(hex) end

local function classColor(unit)
  local _, class = UnitClass(unit)
  if not readable(class) or not class then return nil end
  local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
  local c = colors and colors[class]
  if c then return c.r, c.g, c.b end
end

local function sampleClassColor(class)
  local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
  local c = colors and class and colors[class]
  if c then return c.r, c.g, c.b end
end

local function reactionColor(unit)
  local reaction = UnitReaction(unit, "player")
  if not readable(reaction) or not reaction then return nil end
  local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[reaction]
  if c then return c.r, c.g, c.b end
  c = Model.REACTION[reaction]
  if c then return c[1], c[2], c[3] end
end

-- The health color for the frame's Health color setting (dead, offline and tapped are handled by the caller).
-- Health left: nil (the color rule paints it).
local function healthColor(def, unit)
  local mode = P:Opt(def, "healthColor")
  if mode == "custom" then return hexRGB(P:Opt(def, "healthCustom")) end
  if mode == "gradient" then return nil end
  if mode ~= "theme" then
    local r, g, b
    if mode == "class" and truthy(UnitIsPlayer(unit)) then r, g, b = classColor(unit) end
    if not r and not truthy(UnitIsUnit(unit, "pet")) then r, g, b = reactionColor(unit) end
    if r then return r, g, b end
  end
  return P.ctx:Theme():C("success")
end

local TRAIL_DARK = 0.45 -- the damage trail: the health color at this brightness

-- The frame's color rule for health: points (health left, low health), or nil for a plain color.
local function healthPoints(def, r, g, b)
  local gradient = P:Opt(def, "healthColor") == "gradient"
  local lowAt, low
  if P:Opt(def, "lowHealth") then lowAt, low = P:Opt(def, "lowHealthAt") / 100, { hexRGB(P:Opt(def, "lowHealthColor")) } end
  if not gradient and not lowAt then return nil end
  return Model.ColorPoints((not gradient) and { r, g, b } or nil, lowAt, low)
end

local function powerPoints(def, r, g, b)
  if not P:Opt(def, "lowPower") then return nil end
  return Model.ColorPoints({ r, g, b }, P:Opt(def, "lowPowerAt") / 100, { hexRGB(P:Opt(def, "lowPowerColor")) })
end

-- Color curves for hidden values: the bar's and the trail's (darker), one pair per rule. false: the game has none.
local curves = {}
local function curvesFor(points)
  local key = Model.PointsKey(points)
  local c = curves[key]
  if c ~= nil then return c end
  c = false
  if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
    local ok, bar, dark = pcall(function()
      local n, d = C_CurveUtil.CreateColorCurve(), C_CurveUtil.CreateColorCurve()
      if Enum.LuaCurveType and Enum.LuaCurveType.Linear then
        n:SetType(Enum.LuaCurveType.Linear)
        d:SetType(Enum.LuaCurveType.Linear)
      end
      local k = TRAIL_DARK
      for _, p in ipairs(points) do
        n:AddPoint(p[1], CreateColor(p[2], p[3], p[4], 1))
        d:AddPoint(p[1], CreateColor(p[2] * k, p[3] * k, p[4] * k, 1))
      end
      return n, d
    end)
    if ok then c = { bar, dark } end
  end
  curves[key] = c
  return c
end

-- A color from a percent function given a curve (UnitHealthPercent, UnitPowerPercent); nil when it fails.
local function curveColor(fn, curve)
  local ok, c = pcall(fn, curve)
  if ok and type(c) == "table" and c.GetRGB then return c end
end

local function powerColor(unit)
  local ptype, token = UnitPowerType(unit)
  local colors = PowerBarColor
  local c = colors and readable(token) and token and colors[token]
  if not c and colors and readable(ptype) and ptype then c = colors[ptype] end
  if c then return c.r, c.g, c.b end
  return 0.3, 0.5, 0.9
end

local function levelColor(level)
  local fn = GetCreatureDifficultyColor or GetQuestDifficultyColor
  local c = fn and level and level > 0 and fn(level)
  if c then return c.r, c.g, c.b end
  return 1, 0.2, 0.2 -- skull
end

-- At once: bars react the moment the game reports a change (the damage trail does the animating).
local function setBar(bar, value, maxV)
  if readable(maxV) and (not maxV or maxV <= 0) then
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    return
  end
  bar:SetMinMaxValues(0, maxV)
  bar:SetValue(value)
end

-- Health or power text in a preset. Readable numbers use the shared formats; hidden ones go to the font
-- string as they are, or as the game's own percent (pctFn), or a dash when the preset needs arithmetic.
-- The parsed custom template, kept until the setting changes.
local template = { text = nil, parts = nil }
local function templateParts(text)
  if text ~= template.text then
    template.text = text
    template.parts = Model.ParseTemplate(text) or Model.ParseTemplate(Model.TEMPLATE_DEFAULT)
    template.fmt, template.args = Model.TemplateFormat(template.parts)
  end
  return template
end

local function setTemplateText(fs, cur, maxV, pctFn, text)
  local t = templateParts(text)
  if readable(cur, maxV) then
    fs:SetText(Model.TemplateText(t.parts, cur, maxV))
    return
  end
  local ok = pcall(function()
    local abbr = AbbreviateNumbers or function(v) return v end
    local values = {}
    for i, kind in ipairs(t.args) do
      if kind == "cur" then values[i] = abbr(cur)
      elseif kind == "max" then values[i] = abbr(maxV)
      else values[i] = pctFn() end
    end
    fs:SetFormattedText(t.fmt, unpack(values, 1, #t.args))
  end)
  if not ok then fs:SetText(F.MISSING) end
end

local function setValueText(fs, preset, cur, maxV, pctFn, text)
  if preset == "custom" then return setTemplateText(fs, cur, maxV, pctFn, text) end
  if readable(cur, maxV) then
    fs:SetText(Model.ValueText(preset, cur, maxV))
    return
  end
  local path = Model.HiddenPath(preset)
  local ok = pcall(function()
    local abbr = AbbreviateNumbers or function(v) return v end
    if path == "raw" then
      if preset == "both" then fs:SetFormattedText("%s / %s", abbr(cur), abbr(maxV)) else fs:SetText(abbr(cur)) end
    elseif path == "percent" then
      local pct = pctFn()
      if preset == "curpct" then fs:SetFormattedText("%s  %.0f%%", abbr(cur), pct) else fs:SetFormattedText("%.0f%%", pct) end
    else
      fs:SetText("")
    end
  end)
  if not ok then fs:SetText(F.MISSING) end
end

local function scaleTo100() return CurveConstants and CurveConstants.ScaleTo100 end

-- The power bar's color: the frame's Power color, and below the low power threshold its color (readable power
-- worked out here, hidden power through a color curve).
function P:PowerBase(def, unit, token)
  local mode = self:Opt(def, "powerColor")
  if mode == "custom" then return hexRGB(self:Opt(def, "powerCustom")) end
  if mode == "theme" then return self.ctx:Theme():C("info") end
  if mode == "class" and (unit == nil or truthy(UnitIsPlayer(unit))) then
    local r, g, bl
    if unit then r, g, bl = classColor(unit) else r, g, bl = sampleClassColor(token) end
    if r then return r, g, bl end
  end
  return nil
end

function P:PaintPower(b, unit, ptype, cur, maxV)
  local r, g, bl = self:PowerBase(b.def, unit)
  if not r then r, g, bl = powerColor(unit) end
  local points = powerPoints(b.def, r, g, bl)
  if points then
    if readable(cur) and readable(maxV) then
      if maxV and maxV > 0 then r, g, bl = Model.EvalPoints(points, cur / maxV) end
    else
      local cv = curvesFor(points)
      local c = cv and curveColor(function(curve) return UnitPowerPercent(unit, ptype, false, curve) end, cv[1])
      if c then
        b.power:SetStatusBarColor(c:GetRGB())
        return
      end
    end
  end
  b.power:SetStatusBarColor(r, g, bl)
end

-- Paints the health bar and its trail: the base color, or the frame's color rule (health left, low health) at
-- the health now. Readable health is worked out here, hidden health goes through a color curve; a hidden tapped
-- flag picks between the tapped color and that color without being read.
function P:PaintHealth(b, cur, maxV)
  local base = b.hBase
  if not base then return end
  local r, g, bl = base[1], base[2], base[3]
  local d = TRAIL_DARK
  local color, dark
  local points = b.hPoints
  if points then
    local unit = b.unit
    if type(cur) == "nil" then cur, maxV = UnitHealth(unit), UnitHealthMax(unit) end
    if readable(cur) and readable(maxV) then
      if maxV and maxV > 0 then r, g, bl = Model.EvalPoints(points, cur / maxV) end
    else
      local cv = curvesFor(points)
      if cv then
        local function pct(curve) return UnitHealthPercent(unit, false, curve) end
        color, dark = curveColor(pct, cv[1]), curveColor(pct, cv[2])
        if not (color and dark) then color, dark = nil, nil end
      end
    end
  end
  local tapped = b.hTapped
  if tapped ~= nil then
    local tr, tg, tb = unpack(b.hTappedRGB)
    local ok = pcall(function()
      local c = C_CurveUtil.EvaluateColorFromBoolean(tapped, CreateColor(tr, tg, tb), color or CreateColor(r, g, bl))
      b.health:SetStatusBarColor(c:GetRGB())
      local t = C_CurveUtil.EvaluateColorFromBoolean(tapped, CreateColor(tr * d, tg * d, tb * d), dark or CreateColor(r * d, g * d, bl * d))
      b.trail:SetStatusBarColor(t:GetRGB())
    end)
    if ok then return end
  end
  if color then
    b.health:SetStatusBarColor(color:GetRGB())
    b.trail:SetStatusBarColor(dark:GetRGB())
    return
  end
  b.health:SetStatusBarColor(r, g, bl)
  b.trail:SetStatusBarColor(r * d, g * d, bl * d)
end

-- Names --------------------------------------------------------------------------------------------------------------
-- The unit's name in the frame's Name setting. A surname the game hides still reaches the text (as it is); only
-- the initial needs to read it, so a hidden one shows whole. Without regional unique names the second value is a
-- realm, not a surname: the first name only.
local uniqueNames
function P:SetName(b, name, surname)
  if uniqueNames == nil then uniqueNames = RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() or false end
  local format = self:Opt(b.def, "nameFormat")
  if format == "first" or not uniqueNames or type(surname) == "nil" then
    b.name:SetText(name)
    return
  end
  if isSecret(name) or isSecret(surname) then
    b.name:SetFormattedText("%s %s", name, surname)
    return
  end
  b.name:SetText(Model.NameText(format, name, surname))
end

U.Shared.isSecret = isSecret
U.Shared.readable = readable
U.Shared.truthy = truthy
U.Shared.GRAY = GRAY
U.Shared.hexRGB = hexRGB
U.Shared.classColor = classColor
U.Shared.sampleClassColor = sampleClassColor
U.Shared.reactionColor = reactionColor
U.Shared.healthColor = healthColor
U.Shared.TRAIL_DARK = TRAIL_DARK
U.Shared.healthPoints = healthPoints
U.Shared.powerPoints = powerPoints
U.Shared.levelColor = levelColor
U.Shared.setBar = setBar
U.Shared.setValueText = setValueText
U.Shared.scaleTo100 = scaleTo100
