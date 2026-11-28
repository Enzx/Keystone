-- Keystone: one tooltip shape for every element (docs/DESIGN-LANGUAGE.md §6).
--
--   local tip = ctx:Tooltip(owner)
--   tip:Title("Experience")
--   tip:State("info", "Resting: rested XP is building up")
--   tip:Row("XP per hour", "12,400")
--   tip:Gap()
--   tip:Hint("LeftButton", nil, "Show or hide the info line")
--   tip:Hint("RightButton", nil, "Settings")
--   tip:Show()
--
-- Lines are collected first and drawn by Show, so hints always come last, in a fixed order (left, modified
-- left, middle, wheel, right), with one gap before them. Colors come from the theme's tooltip roles; plugins
-- never write RGB numbers into tooltips. The anchor faces away from the screen edge the owner is near.
local _, ns = ...
local Tooltip = {}
ns.Tooltip = Tooltip

Tooltip.MOUSE_ATLAS = {
  LeftButton = "newplayertutorial-icon-mouse-leftbutton",
  RightButton = "newplayertutorial-icon-mouse-rightbutton",
  MiddleButton = "newplayertutorial-icon-mouse-middlebutton",
}
Tooltip.BUTTON_TEXT = { LeftButton = "Left-click", RightButton = "Right-click", MiddleButton = "Middle-click", Wheel = "Wheel" }
local BUTTON_ORDER = { LeftButton = 1, MiddleButton = 3, Wheel = 4, RightButton = 5 }
local MODIFIER_ORDER = { Shift = 1, Ctrl = 2, Alt = 3 }
Tooltip.ICON_SIZE = 16

-- Pure helpers ---------------------------------------------------------------------------------------------------

-- Sort key of a hint: buttons in BUTTON_ORDER; a modified left click sits between left and middle.
function Tooltip.HintRank(button, modifiers)
  local rank = (BUTTON_ORDER[button] or 6) * 10
  if modifiers and modifiers ~= "" then
    local m = MODIFIER_ORDER[modifiers] or 4
    if button == "LeftButton" then return 20 + m end
    return rank + m
  end
  return rank
end

-- "Ctrl + [icon]  Reset session", or "Ctrl + Left-click: Reset session" when no icon is given.
-- icon: the button's texture markup, or nil.
function Tooltip.HintText(button, modifiers, action, icon)
  local prefix = (modifiers and modifiers ~= "") and (modifiers .. " + ") or ""
  if icon then return prefix .. icon .. "  " .. action end
  return prefix .. (Tooltip.BUTTON_TEXT[button] or button) .. ": " .. action
end

-- Where the tooltip goes, from the owner's center and the screen size: "below" when the owner is in the top
-- half of the screen, else "above"; "left"/"right" for owners hugging a side edge in the middle band.
function Tooltip.Side(cx, cy, screenW, screenH)
  local edge = screenW * 0.12
  if cy < screenH * 0.75 and cy > screenH * 0.25 then
    if cx < edge then return "right" end
    if cx > screenW - edge then return "left" end
  end
  return cy > screenH / 2 and "below" or "above"
end

-- The lines in drawing order: body as added, then a gap and the sorted hints.
function Tooltip.Order(body, hints)
  local out = {}
  for _, line in ipairs(body) do out[#out + 1] = line end
  if #hints > 0 then
    if #out > 0 and out[#out].kind ~= "gap" then out[#out + 1] = { kind = "gap" } end
    local sorted = {}
    for i, h in ipairs(hints) do sorted[i] = h end
    table.sort(sorted, function(a, b)
      if a.rank ~= b.rank then return a.rank < b.rank end
      return a.seq < b.seq
    end)
    for _, h in ipairs(sorted) do out[#out + 1] = h end
  end
  while out[#out] and out[#out].kind == "gap" do out[#out] = nil end
  return out
end

-- Builder --------------------------------------------------------------------------------------------------------
local Builder = {}
Builder.__index = Builder

-- owner: the frame the tooltip belongs to. opts.suppressed: Show draws nothing unless Shift is held (ctx:Tooltip
-- sets it from the plugin's Tooltip and Tooltips in combat settings, ctx:TooltipSuppressed). opts.anchor: force "above" / "below" / "left" / "right" / "cursor".
-- opts.unit: start with the game's own tooltip for that unit (unit frames); the builder's lines follow it.
function Tooltip:New(owner, opts)
  opts = opts or {}
  return setmetatable({ owner = owner, body = {}, hints = {}, seq = 0, suppressed = opts.suppressed, anchor = opts.anchor,
    unit = opts.unit }, Builder)
end

local function add(self, line) self.body[#self.body + 1] = line return self end

function Builder:Title(text) return add(self, { kind = "title", text = text }) end
-- kind: good, fair, poor or info.
function Builder:State(kind, text) return add(self, { kind = "line", text = text, role = kind, wrap = true }) end
-- role: a tooltip role for the value (default "value"), or a color: hex string or { r, g, b }.
function Builder:Row(label, value, role) return add(self, { kind = "row", label = label, value = value, role = role or "value" }) end
function Builder:Line(text, role, wrap) return add(self, { kind = "line", text = text, role = role or "value", wrap = wrap }) end
function Builder:Gap()
  if #self.body > 0 and self.body[#self.body].kind ~= "gap" then add(self, { kind = "gap" }) end
  return self
end
-- button: LeftButton, RightButton, MiddleButton or Wheel; modifiers: nil, "Shift", "Ctrl" or "Alt".
function Builder:Hint(button, modifiers, action)
  self.seq = self.seq + 1
  self.hints[#self.hints + 1] = { kind = "hint", button = button, modifiers = modifiers, text = action,
    rank = Tooltip.HintRank(button, modifiers), seq = self.seq }
  return self
end

function Builder:Lines() return Tooltip.Order(self.body, self.hints) end

-- Drawing --------------------------------------------------------------------------------------------------------
local function iconFor(button)
  local atlas = Tooltip.MOUSE_ATLAS[button]
  if not (atlas and CreateAtlasMarkup and C_Texture and C_Texture.GetAtlasInfo) then return nil end
  local info = C_Texture.GetAtlasInfo(atlas)
  if not info or not info.height or info.height == 0 then return nil end
  local h = Tooltip.ICON_SIZE
  return CreateAtlasMarkup(atlas, math.floor(h * info.width / info.height + 0.5), h)
end
Tooltip.IconFor = iconFor

local function rgb(role)
  if type(role) == "table" then return role[1], role[2], role[3] end
  if type(role) == "string" and ns.Util.IsHex(role) and #role:gsub("#", "") == 6 then return ns.Util.HexToRGB(role) end
  return ns.Theme:Hud(role or "value")
end

function Tooltip.Place(tt, owner, side)
  if side == "cursor" then tt:SetOwner(owner, "ANCHOR_CURSOR") return end
  tt:SetOwner(owner, "ANCHOR_NONE")
  tt:ClearAllPoints()
  if not side then
    local cx, cy = owner:GetCenter()
    if not cx then tt:SetOwner(owner, "ANCHOR_TOP") return end
    local s = owner:GetEffectiveScale() / UIParent:GetEffectiveScale()
    side = Tooltip.Side(cx * s, cy * s, UIParent:GetWidth(), UIParent:GetHeight())
  end
  if side == "below" then tt:SetPoint("TOP", owner, "BOTTOM", 0, -4)
  elseif side == "left" then tt:SetPoint("RIGHT", owner, "LEFT", -4, 0)
  elseif side == "right" then tt:SetPoint("LEFT", owner, "RIGHT", 4, 0)
  else tt:SetPoint("BOTTOM", owner, "TOP", 0, 4) end
end

function Builder:Show()
  if self.suppressed and not (IsShiftKeyDown and IsShiftKeyDown()) then return false end
  local tt = GameTooltip
  Tooltip.Place(tt, self.owner, self.anchor)
  if self.unit and tt.SetUnit then
    tt:SetUnit(self.unit)
    if #self.body > 0 or #self.hints > 0 then tt:AddLine(" ") end
  end
  for _, line in ipairs(self:Lines()) do
    if line.kind == "gap" then
      tt:AddLine(" ")
    elseif line.kind == "title" then
      local r, g, b = rgb("title")
      tt:AddLine(line.text, r, g, b)
    elseif line.kind == "row" then
      local lr, lg, lb = rgb("label")
      local vr, vg, vb = rgb(line.role)
      tt:AddDoubleLine(line.label, line.value, lr, lg, lb, vr, vg, vb)
    elseif line.kind == "hint" then
      local r, g, b = rgb("hint")
      tt:AddLine(Tooltip.HintText(line.button, line.modifiers, line.text, iconFor(line.button)), r, g, b)
    else
      local r, g, b = rgb(line.role)
      tt:AddLine(line.text, r, g, b, line.wrap and true or false)
    end
  end
  tt:Show()
  return true
end

-- Hides GameTooltip if this owner has it.
function Tooltip.Hide(owner)
  if GameTooltip:GetOwner() == owner then GameTooltip:Hide() end
end
