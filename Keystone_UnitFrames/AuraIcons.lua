-- Keystone unit frames: the aura icons, for the frames' rows (Auras.lua) and the party's (PartyAuras.lua). Each
-- icon is made by the client's aura container; Keystone builds its parts as the container makes it (the host's
-- W.SetupAuraIcon) and styles it from the frame's settings: its size, edge, swipe, the time left (a number format and
-- a color curve the game applies, so it works while aura data is hidden) and the stack count. Icons already made
-- can't be restyled while auras are secret, so a restyle then waits until they aren't (RestyleWaiting).
local _, U = ...
local Model = U.Model
local P = U.Plugin
local K = LibStub("Keystone-1.0")

local isSecret = U.Shared.isSecret
local truthy = U.Shared.truthy
local AURA = Model.AURA_ICON
local KINDS = { "buffs", "debuffs" }


local function aurasSecret()
  if C_Secrets and C_Secrets.ShouldAurasBeSecret then return truthy(C_Secrets.ShouldAurasBeSecret()) end
  return false
end

-- Whether a unit is out of sight: it can't say whose an aura is then. A hidden answer counts as in sight.
local function outOfSight(unit)
  local visible = UnitIsVisible(unit)
  return truthy(UnitExists(unit)) and not isSecret(visible) and not visible or false
end

local function dispelColor(t)
  local c = DebuffTypeColor and DebuffTypeColor[t]
  if c then return c.r, c.g, c.b end
  local f = Model.DISPEL_COLORS[t] or Model.DISPEL_COLORS.none
  return f[1], f[2], f[3]
end

-- The time left's color by the seconds left (a step curve): the chosen color, the theme's warning red in the last
-- seconds when that is on, and invisible until the time shows (Model.AuraTimeSteps). One curve per combination.
local curves = {}
local function timeCurve(color, from, warn)
  local Theme = P.ctx:Theme()
  local red = warn and Theme:HudHex("poor") or ""
  local key = color .. "|" .. from .. "|" .. red
  local curve = curves[key]
  if curve == nil then
    curve = false
    if C_CurveUtil and C_CurveUtil.CreateColorCurve and Enum.LuaCurveType then
      local r, g, b = K.HexToRGB(color)
      local wr, wg, wb = K.HexToRGB(red)
      curve = C_CurveUtil.CreateColorCurve()
      curve:SetType(Enum.LuaCurveType.Step)
      for _, step in ipairs(Model.AuraTimeSteps(from, warn)) do
        if step.color == "warn" then curve:AddPoint(step.at, CreateColor(wr, wg, wb, 1))
        else curve:AddPoint(step.at, CreateColor(r, g, b, step.color == "hidden" and 0 or 1)) end
      end
    end
    curves[key] = curve
  end
  return curve
end

-- The number formats for the time left (Model.AuraTimeRules), each made once: "long" with minutes and hours, and
-- "short" in seconds only. The long one's rules divide the seconds through a rule's components; a client that
-- doesn't keep the components would write the seconds with an "m" after them, so the rules are read back, and
-- when the components are gone the long format counts as unavailable (false).
local formatters = {}
local function timeFormatter(long)
  local key = long and "long" or "short"
  local f = formatters[key]
  if f ~= nil then return f end
  f = false
  if C_StringUtil and C_StringUtil.CreateNumericRuleFormatter and Enum.NumericRuleFormatRounding then
    local ok, made = pcall(C_StringUtil.CreateNumericRuleFormatter)
    if ok and made then
      local set = pcall(made.SetBreakpoints, made, Model.AuraTimeRules(long, Enum.NumericRuleFormatRounding.Down))
      if set and long then
        set = false
        local read, got = pcall(made.GetBreakpoints, made)
        for _, rule in ipairs(read and type(got) == "table" and got or {}) do
          if type(rule.components) == "table" and rule.components[1] then set = true end
        end
      end
      if set then f = made end
    end
  end
  formatters[key] = f
  return f
end

-- Whether the time can be written in minutes and hours on this client.
function P:AuraTimeLong()
  return timeFormatter(true) and true or false
end

-- From how many seconds the time shows on this client: without the long format nothing shows above five minutes
-- (Always would write half an hour as 1800).
local SHORT_MAX = 300
local function timeFrom(from)
  if from and from > SHORT_MAX and not timeFormatter(true) then return SHORT_MAX end
  return from
end

-- The time left on an icon: the number format, and its color by the seconds left when the color changes (hidden
-- until the time shows, red in the last seconds). A time that always shows in one color needs no curve: the font
-- string's own color does it.
local function countdownOptions(style)
  local from = timeFrom(style.timeFrom) or math.huge
  local opts = {}
  local f = from > 60 and timeFormatter(true) or timeFormatter(false)
  if f then opts.textFormatter = f end
  if from < math.huge or style.timeWarn then
    local curve = timeCurve(style.timeColor or P.ctx:Theme():HudHex("value"), from, style.timeWarn)
    if curve and Enum.DurationTextBindingProperty then
      opts.textColor = { curve = curve, property = Enum.DurationTextBindingProperty.RemainingDuration }
    end
  end
  return opts
end

-- Icons ------------------------------------------------------------------------------------------------------
-- The texts on an icon: the time left's and the stack count's text blocks (Options.lua: auraTime, auraStack) for
-- Theme:ApplyText, in the number face, outlined over the icon. read: the frame's own settings, or those for all
-- frames for the party's rows.
local function auraTexts(read)
  local opts = { get = read, role = "number", over = true }
  return P.ctx:TextValues("auraTime", opts), P.ctx:TextValues("auraStack", opts)
end

-- A text block's values at an icon's scale: base, its usual size there (the size setting is a share of it).
local function atScale(t, base, scale)
  t.base = base * scale
  return t
end

-- The style of a group's icons from a frame's settings (read, as above): size in icon units (bigger for your own
-- when big), swipe, time left, stack count, and both texts.
local function iconStyle(style, read, big, look)
  style.size = big and math.floor(AURA * (1 + read("auraBigBy") / 100) + 0.5) or AURA
  style.swipe = read("auraSwipe")
  style.timeFrom = Model.AuraTimeFrom(read("auraTimeShown"))
  style.timeWarn = read("auraTimeWarn")
  style.timeText, style.stackText = auraTexts(read)
  style.timeColor = style.timeText.color
  style.stacks = read("auraStacks")
  style.edge = { Model.AuraEdge(look) }
end

-- Sizes, swipe, time left and stack count of one icon. Only while auras aren't secret (see RestyleAuras).
function P:StyleAuraButton(button, style)
  if not (style.timeText and style.stackText) then
    style.timeText, style.stackText = auraTexts(function(key) return P:Get(key) end)
  end
  button:SetSize(style.size, style.size)
  -- The edge in the look's color (debuffs draw their dispel color over it).
  if button.Edge and style.edge then button.Edge:SetColorTexture(unpack(style.edge)) end
  local cd = button.Cooldown
  button.CooldownHolder:SetAlpha(style.swipe and 1 or 0)
  cd:SetDrawSwipe(style.swipe and true or false)
  local Theme = self.ctx:Theme()
  local scale = style.size / AURA
  Theme:ApplyText(atScale(style.stackText, Model.AURA_STACK_TEXT, scale), button.Count)
  local corner = Model.AuraTextPoint(style.stackText.place, "br")
  button.Count:ClearAllPoints()
  button.Count:SetPoint(corner.point, corner.x, corner.y)
  button.Count:SetJustifyH(corner.justify)
  -- The container keeps setting the count; hiding its holder hides it whatever the count.
  button.TextHolder:SetAlpha(style.stacks == false and 0 or 1)
  Theme:ApplyText(atScale(style.timeText, Model.AURA_TIME_TEXT, scale), button.Countdown)
  local at = Model.AuraTextPoint(style.timeText.place, "t")
  button.Countdown:ClearAllPoints()
  button.Countdown:SetPoint(at.point, at.x, at.y)
  button.Countdown:SetJustifyH(at.justify)
  if style.timeFrom then
    button:SetDurationText(button.Countdown, countdownOptions(style))
    button.CountdownHolder:SetAlpha(1)
  else
    button:ClearDurationText()
    button.CountdownHolder:SetAlpha(0)
  end
end

-- Runs once per icon as the container makes it, before the game locks the icon away from addon code.
-- Runs once per icon as the container makes it, before the game locks the icon away from addon code: the host's
-- icon parts (edge, icon, the dispel color on debuffs, the swipe, the stack count and the time left in the number
-- face), then what only the unit frames have.
local function initButton(button, kind, style, a)
  P.ctx:UI().SetupAuraIcon(button, { dispel = kind == "debuffs", count = Model.AURA_STACK_TEXT,
    countdown = Model.AURA_TIME_TEXT })
  if kind == "buffs" and a.def.id == "player" then button:SetCancelAuraButtons("RightButtonUp") end
  button:SetTooltipAnchorPoint(a.def.id == "target" and "ANCHOR_TOPRIGHT" or "ANCHOR_TOPLEFT")
  P:StyleAuraButton(button, style)
end


-- The client couldn't make a row (no aura containers, or a group refused): logged, told once, and no rows are made
-- again this session.
local function aurasUnavailable(message)
  P.ctx:Log("WARN", message)
  P.ctx:Feedback("toast", { text = "Unit Frames: auras unavailable", sub = "See /ks diag", kind = "warning", priority = "low" })
  P.aurasUnsupported = true
end


-- Icons are off limits while auras are secret: a restyle waits for the restriction to end.
function P:RestyleAuras(a)
  if aurasSecret() then
    self.restyleQueue[a] = true
    return
  end
  self.restyleQueue[a] = nil
  for _, kind in ipairs(KINDS) do
    local c = a[kind] -- party rows have debuffs only
    for group, style in pairs(c and a.style[kind] or {}) do
      for i = 1, c:GetAuraGroupFrameCount(group) do
        local button = c:GetAuraGroupFrame(group, i)
        if button and button.Cooldown then self:StyleAuraButton(button, style) end
      end
    end
  end
end

function P:RestyleWaiting()
  if aurasSecret() then return end
  for a in pairs(self.restyleQueue) do self:RestyleAuras(a) end
end

function P:RegisterAuraEvents(ctx)
  ctx:RegisterEvent("PLAYER_REGEN_ENABLED", function() P:RestyleWaiting() end)
  if K.EventValid("ADDON_RESTRICTION_STATE_CHANGED") ~= false then
    ctx:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED", function() P:RestyleWaiting() end)
  end
end

-- For Auras.lua and PartyAuras.lua.
U.Shared.aurasSecret = aurasSecret
U.Shared.outOfSight = outOfSight
U.Shared.dispelColor = dispelColor
U.Shared.timeFrom = timeFrom
U.Shared.timeFormatter = timeFormatter
U.Shared.auraTexts = auraTexts
U.Shared.atScale = atScale
U.Shared.iconStyle = iconStyle
U.Shared.initAuraButton = initButton
U.Shared.aurasUnavailable = aurasUnavailable
