-- Keystone XP bar: hiding Blizzard's own XP bar. Its alpha is held at 0 (the game sets it back at runtime) by hooks
-- on the bar and on the container that draws its frame; the container stays, so the action bar layout doesn't shift.
-- Applied at PLAYER_ENTERING_WORLD and when the setting changes; from then on the hooks hold it. Undone when the
-- option or the plugin is turned off.
local _, X = ...
local P = X.Plugin

local BAR_NAMES = { "MainMenuExpBar", "ExhaustionTick" }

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
  for _, name in ipairs(BAR_NAMES) do
    if _G[name] then list[#list + 1] = _G[name] end
  end
  return list
end

-- The game's status bar containers: each draws its own frame art around the bar it shows (XP or reputation), so a
-- container is held at alpha 0 while the bar it shows is the XP bar, and given back when it switches to another bar.
local function containers()
  local list, seen = {}, {}
  local function add(c)
    if c and not seen[c] then seen[c] = true list[#list + 1] = c end
  end
  local manager = rawget(_G, "StatusTrackingBarManager")
  for _, c in ipairs(manager and manager.barContainers or {}) do add(c) end
  add(rawget(_G, "MainStatusTrackingBarContainer"))
  add(rawget(_G, "SecondaryStatusTrackingBarContainer"))
  return list
end

local function showsXP(c)
  local info = rawget(_G, "StatusTrackingBarInfo")
  local enum = info and info.BarsEnum
  return enum ~= nil and enum.Experience ~= nil and c.shownBarIndex == enum.Experience
end

function P:DimContainer(c)
  local dim = self.hidingBlizzard and showsXP(c)
  if dim then
    self.dimmed[c] = true
    if c:GetAlpha() > 0 then c:SetAlpha(0) end
  elseif self.dimmed[c] then
    self.dimmed[c] = nil
    c:SetAlpha(1)
  end
end

function P:ApplyContainers(ctx)
  for _, c in ipairs(containers()) do
    if not self.silenced[c] then
      self.silenced[c] = true
      ctx:Hook(c, "SetAlpha", function(f, alpha)
        if P.dimmed[f] and alpha and alpha > 0 and P.hidingBlizzard then f:SetAlpha(0) end
      end)
      ctx:HookScript(c, "OnShow", function(f) P:DimContainer(f) end)
      if c.SetShownBar then ctx:Hook(c, "SetShownBar", function(f) P:DimContainer(f) end) end
    end
    self:DimContainer(c)
  end
end

-- While not hiding, the bars are left alone (another addon may manage them); they are given back once,
-- when hiding stops.
function P:ApplyBlizzardBar(ctx)
  local hide = ctx.active and ctx:Get("hideBlizzard")
  local wasHiding = self.hidingBlizzard
  self.hidingBlizzard = hide
  self:ApplyContainers(ctx)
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

-- The plugin turning off: everything it held hidden is given back.
function P:GiveBlizzardBack()
  if self.hidingBlizzard then
    for _, frame in ipairs(self:BlizzardBars()) do
      frame:SetAlpha(1)
      if frame.EnableMouse then frame:EnableMouse(true) end
    end
  end
  self.hidingBlizzard = false
  for c in pairs(self.dimmed) do c:SetAlpha(1) end
  self.dimmed = setmetatable({}, { __mode = "k" })
end
