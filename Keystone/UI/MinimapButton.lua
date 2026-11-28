-- Keystone: the minimap button. Left-click opens or closes the Keystone window (/ks), right-click turns the mover on or
-- off (/ks move), dragging moves it around the map's edge (a round map: a circle; any other shape: a square). Drawn
-- from the game's own minimap button art and Keystone's icon (the game's INV_Misc_Rune_01), so it sits among the other
-- addons' buttons. Appearance > Minimap button turns it off; its angle is kept with the profile (ui.minimapAngle).
-- It is named like other minimap buttons, so a button collector (Keystone's Minimap drawer too) can take it; once
-- something else parents it, it no longer places itself.
local _, ns = ...
local Theme = ns.Theme
local MB = {}
ns.MinimapButton = MB

local NAME = "KeystoneMinimapButton"
local ICON = "Interface\\Icons\\INV_Misc_Rune_01"
local DEFAULT_ANGLE = 225

local function ui() return Theme:UI() end

-- Where the button sits for an angle (degrees, 0 = right, counter-clockwise) on a map of half-size r: on a circle, or
-- pushed out to the square around it for any other shape.
function MB.Offset(angle, r, round)
  local a = math.rad(angle)
  local x, y = math.cos(a), math.sin(a)
  if not round then
    local m = math.max(math.abs(x), math.abs(y))
    if m > 0 then x, y = x / m, y / m end
  end
  return x * r, y * r
end

local function isRound()
  local shape = GetMinimapShape and GetMinimapShape()
  return shape == nil or shape == "ROUND"
end

function MB:Place()
  local b = self.button
  if not b or b:GetParent() ~= Minimap then return end
  local angle = tonumber(ui().minimapAngle) or DEFAULT_ANGLE
  local r = (Minimap:GetWidth() or 140) / 2 + 5
  local x, y = MB.Offset(angle, r, isRound())
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

-- The angle from the map's centre to the cursor, while dragging.
local function follow()
  local mx, my = Minimap:GetCenter()
  if not mx then return end
  local scale = Minimap:GetEffectiveScale()
  local cx, cy = GetCursorPosition()
  cx, cy = cx / scale, cy / scale
  ui().minimapAngle = math.floor(math.deg(math.atan2(cy - my, cx - mx)) % 360 + 0.5)
  MB:Place()
end

local function tooltip(b)
  local tip = ns.Tooltip:New(b)
  tip:Title("Keystone")
  tip:Line("drag to move it around the map", "hint", true)
  tip:Hint("LeftButton", nil, "Keystone window")
  tip:Hint("RightButton", nil, "Mover mode")
  tip:Show()
end

function MB:Build()
  if self.button then return self.button end
  local b = CreateFrame("Button", NAME, Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(Minimap:GetFrameLevel() + 8)
  b:RegisterForClicks("AnyUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetSize(20, 20)
  bg:SetPoint("TOPLEFT", 7, -5)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(ICON)
  icon:SetSize(17, 17)
  icon:SetPoint("TOPLEFT", 7, -6)
  icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
  local mask = b:CreateMaskTexture()
  mask:SetTexture(ns.Media.CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  mask:SetAllPoints(icon)
  icon:AddMaskTexture(mask)
  b.icon = icon
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(50, 50)
  border:SetPoint("TOPLEFT")

  b:SetScript("OnClick", function(_, mouse)
    ns.Tooltip.Hide(b)
    if mouse == "RightButton" then
      ns.Layout:SetMoverMode(not ns.Layout.moving)
    else
      ns.Manager:Toggle()
    end
  end)
  b:SetScript("OnMouseDown", function() icon:SetPoint("TOPLEFT", 8, -7) end)
  b:SetScript("OnMouseUp", function() icon:SetPoint("TOPLEFT", 7, -6) end)
  b:SetScript("OnDragStart", function(self)
    if self:GetParent() ~= Minimap then return end
    ns.Tooltip.Hide(self)
    self:LockHighlight()
    self:SetScript("OnUpdate", follow)
  end)
  b:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    self:UnlockHighlight()
    icon:SetPoint("TOPLEFT", 7, -6)
  end)
  b:SetScript("OnEnter", tooltip)
  b:SetScript("OnLeave", function(self) ns.Tooltip.Hide(self) end)
  self.button = b
  return b
end

-- Shown or hidden as Appearance > Minimap button says, and placed.
function MB:Apply()
  if not Minimap then return end
  local on = ui().minimapButton ~= false
  if not on then
    if self.button then self.button:Hide() end
    return
  end
  self:Build():Show()
  self:Place()
end

-- At login (Core/Boot.lua): built and placed; again on every Appearance change (the toggle) and when the map's size
-- changes (a minimap plugin resizing it).
function MB:Init()
  if self.ready or not Minimap then return end
  self.ready = true
  self:Apply()
  ns.Bus:Listen(nil, "KS_THEME_CHANGED", function() MB:Apply() end)
  Minimap:HookScript("OnSizeChanged", function() MB:Place() end)
end
