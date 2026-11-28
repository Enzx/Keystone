-- Keystone minimap: farm mode. The map leaves the panel for a big see-through holder in the middle of the screen,
-- clicks pass through it (the world under it stays clickable), and the panel shows a small "Farm mode" tab in its place
-- that ends it. Started by a shift-click on the map or the Farm mode setting; ends by the tab, the setting, or combat
-- when "Farm mode ends in combat" is on.
local _, M = ...
local P = M.Plugin

local function g(name) return rawget(_G, name) end

function P:BuildFarm(W)
  local holder = CreateFrame("Frame", nil, UIParent)
  holder:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  holder:SetFrameStrata("LOW")
  holder.Layout = function() end
  holder:Hide()
  self.farmHolder = holder

  local tab = CreateFrame("Button", nil, self.frame)
  tab:SetAllPoints()
  tab:SetFrameLevel(self.overlay:GetFrameLevel() + 2)
  tab:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local fill = W.Fill(tab, "surface1", "BACKGROUND", 0.6)
  fill:SetAllPoints()
  local text = P.FontString(tab, W)
  text:SetPoint("CENTER")
  text:SetText("Farm mode")
  self.texts.farm = text
  tab:SetScript("OnClick", function(_, button)
    if button == "RightButton" then return P.ctx:OpenSettings() end
    P.ctx:Set("farm", false)
  end)
  tab:SetScript("OnEnter", function(b)
    local tip = P:Tip(b)
    tip:Title("Farm mode")
    tip:State("info", "The map is in the middle of the screen; clicks pass through it")
    tip:Hint("LeftButton", nil, "End farm mode")
    tip:Hint("RightButton", nil, "Settings")
    tip:Show()
  end)
  tab:SetScript("OnLeave", function(b) P.ctx:HideTooltip(b) end)
  tab:Hide()
  self.farmTab = tab
end

function P:ApplyFarm()
  self:SetFarmShown(self.taken and self.ctx:Get("farm"))
end

function P:SetFarmShown(on)
  on = on and true or false
  local mm = g("Minimap")
  if not (mm and self.farmHolder) then return end
  if on == (self.farming or false) then
    if on then self:PlaceFarm() end
    return
  end
  self.farming = on
  if on then
    self:CloseDrawer()
    self.farmHolder:Show()
    mm:SetParent(self.farmHolder)
    self:PlaceFarm()
  else
    self.farmHolder:Hide()
    self:PlaceMap()
  end
  for _, layer in ipairs({ self.back, self.front, self.overlay }) do layer:SetShown(not on) end
  self.farmTab:SetShown(on)
  self:ApplyClicks()
  self:CursorTicker()
  self:NorthTicker()
  self:UpdateTexts()
  if self.taken then self:RefreshMap() end
end

function P:PlaceFarm()
  local mm, holder = g("Minimap"), self.farmHolder
  local ctx = self.ctx
  local size = ctx:Get("farmSize")
  holder:SetSize(size, size)
  holder:SetAlpha(ctx:Get("farmAlpha"))
  mm:SetScale(1)
  mm:SetSize(size, size)
  mm:ClearAllPoints()
  mm:SetPoint("CENTER", holder, "CENTER", 0, 0)
  self.lastSize = nil
end
