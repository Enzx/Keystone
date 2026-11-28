-- Keystone status bar: the secure buttons over the cells. Clicks that open the client's own windows (world map,
-- stopwatch, calendar) or use the hearthstone go through buttons on UIParent laid over a cell, made and moved out of
-- combat only (a protected frame can't move in combat, and neither can what it's anchored to, while the bar relays
-- its cells). They take the release, never the press. When the rules may hide the bar in combat they are put away
-- before the fight starts (StatusBar.lua: PLAYER_REGEN_DISABLED, ctx:RulesMayHide) and placed again after it.
local _, S = ...
local P, Read = S.Plugin, S.Read

local MODIFIERS = { "", "shift-" }

function P:StopwatchButton() return rawget(_G, "TimeManagerStopwatchCheck") end

-- What each click-through cell clicks now: id -> { [modifier prefix] = the client's button }.
function P:SecureTargets()
  local ctx = self.ctx
  local targets = {}
  if ctx:Get("clickMap") then
    local cluster = rawget(_G, "MinimapCluster")
    local zoneButton = (type(cluster) == "table" and cluster.ZoneTextButton) or rawget(_G, "MinimapZoneTextButton")
    if zoneButton then targets.coords = { [""] = zoneButton } end
  end
  if ctx:Get("clickClock") then
    local clock = self:StopwatchButton() or rawget(_G, "TimeManagerClockButton")
    local calendar = rawget(_G, "GameTimeFrame")
    if clock or calendar then targets.time = { [""] = clock, ["shift-"] = calendar } end
  end
  return targets
end

function P:Overlay(id)
  local b = self.overlays[id]
  if b then return b end
  if InCombatLockdown() then return nil end
  b = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
  -- The overlay covers the cell, so it takes the right button too: no type2 attribute is set, so the secure
  -- handler does nothing for it, and the hook opens the settings as the cell would.
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetAttribute("useOnKeyDown", false)
  if id == "hearth" then
    b:SetAttribute("type1", "item")
    b:SetAttribute("item1", "item:" .. Read.HEARTHSTONE)
  end
  b:HookScript("OnEnter", function() local cell = P.cells and P.cells[id] if cell then P:ShowTip(cell) end end)
  b:HookScript("OnLeave", function() local cell = P.cells and P.cells[id] if cell then P.ctx:HideTooltip(cell) end end)
  b:HookScript("OnClick", function(_, button) if button == "RightButton" then P:OpenSettings() end end)
  b:Hide()
  self.overlays[id] = b
  return b
end

local function setClicks(b, clicks)
  local none = rawget(_G, "ATTRIBUTE_NOOP") or ""
  for _, prefix in ipairs(MODIFIERS) do
    local target = clicks and clicks[prefix]
    local kind = target and "click" or none
    if b:GetAttribute(prefix .. "type1") ~= kind then b:SetAttribute(prefix .. "type1", kind) end
    if b:GetAttribute(prefix .. "clickbutton1") ~= target then b:SetAttribute(prefix .. "clickbutton1", target) end
  end
end

-- Lays the wanted buttons over their cells, out of combat; the others are hidden.
function P:PlaceSecure()
  if not self.overlays or InCombatLockdown() then return end
  local ctx = self.ctx
  local active = ctx.active and not ctx:InMoverMode()
  local targets = active and self:SecureTargets() or {}
  self.secureTargets = targets
  local wanted = {
    hearth = active and ctx:Get("clickHearth") and Read.HearthCount() > 0 or false,
    coords = targets.coords ~= nil, time = targets.time ~= nil,
  }
  self.secureWanted = wanted
  for id, want in pairs(wanted) do
    local cell = self.cells and self.cells[id]
    local b = self.overlays[id]
    if want and cell and cell:IsVisible() then
      b = self:Overlay(id)
      local left, bottom, width, height = cell:GetRect()
      if b and left then
        if id ~= "hearth" then setClicks(b, targets[id]) end
        local scale = cell:GetEffectiveScale() / UIParent:GetEffectiveScale()
        b:ClearAllPoints()
        b:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, bottom * scale)
        b:SetSize(width * scale, height * scale)
        b:SetFrameStrata(self.frame:GetFrameStrata())
        b:SetFrameLevel(self.frame:GetFrameLevel() + 10)
        b:Show()
      elseif b then
        b:Hide()
      end
    elseif b then
      b:Hide()
    end
  end
end

function P:HideSecure()
  for _, b in pairs(self.overlays or {}) do b:Hide() end
end
