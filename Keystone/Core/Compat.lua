-- Keystone: client API shims (C_AddOns vs legacy globals, Settings vs InterfaceOptions, flavors).
local _, ns = ...
local Compat = {}
ns.Compat = Compat

local C_AddOns = C_AddOns
local function pick(modern, legacy) return modern or legacy end

Compat.GetNumAddOns = pick(C_AddOns and C_AddOns.GetNumAddOns, GetNumAddOns)
Compat.GetAddOnInfo = pick(C_AddOns and C_AddOns.GetAddOnInfo, GetAddOnInfo)
Compat.GetAddOnMetadata = pick(C_AddOns and C_AddOns.GetAddOnMetadata, GetAddOnMetadata)
Compat.IsAddOnLoaded = pick(C_AddOns and C_AddOns.IsAddOnLoaded, IsAddOnLoaded)
Compat.IsAddOnLoadOnDemand = pick(C_AddOns and C_AddOns.IsAddOnLoadOnDemand, IsAddOnLoadOnDemand)
Compat.LoadAddOn = pick(C_AddOns and C_AddOns.LoadAddOn, LoadAddOn)
Compat.EnableAddOn = pick(C_AddOns and C_AddOns.EnableAddOn, EnableAddOn)
Compat.DisableAddOn = pick(C_AddOns and C_AddOns.DisableAddOn, DisableAddOn)

-- Argument order differs: C_AddOns(name, character) vs legacy (character, name).
function Compat.GetAddOnEnableState(name, character)
  if C_AddOns and C_AddOns.GetAddOnEnableState then
    return C_AddOns.GetAddOnEnableState(name, character) or 0
  elseif GetAddOnEnableState then
    return GetAddOnEnableState(character, name) or 0
  end
  return 2
end

function Compat.PlayerName()
  return (UnitName("player"))
end

function Compat.PlayerClass()
  return select(2, UnitClass("player"))
end

function Compat.ClassColor()
  local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
  local c = colors and colors[Compat.PlayerClass() or ""]
  if c then return c.r, c.g, c.b end
  return 1, 1, 1
end

-- Client flavor: "retail", "classic" (era), "tbc", "wrath", "cata", "mists", or "unknown".
do
  local id = WOW_PROJECT_ID
  local map = {}
  if WOW_PROJECT_MAINLINE then map[WOW_PROJECT_MAINLINE] = "retail" end
  if WOW_PROJECT_CLASSIC then map[WOW_PROJECT_CLASSIC] = "classic" end
  if WOW_PROJECT_BURNING_CRUSADE_CLASSIC then map[WOW_PROJECT_BURNING_CRUSADE_CLASSIC] = "tbc" end
  if WOW_PROJECT_WRATH_CLASSIC then map[WOW_PROJECT_WRATH_CLASSIC] = "wrath" end
  if WOW_PROJECT_CATACLYSM_CLASSIC then map[WOW_PROJECT_CATACLYSM_CLASSIC] = "cata" end
  if WOW_PROJECT_MISTS_CLASSIC then map[WOW_PROJECT_MISTS_CLASSIC] = "mists" end
  Compat.interface = select(4, GetBuildInfo())
  Compat.flavor = id and map[id]
  -- Some clients (e.g. 16001) report a project id with no matching constant: fall back to the interface number.
  if not Compat.flavor then
    local toc = tonumber(Compat.interface) or 0
    if toc >= 100000 then Compat.flavor = "retail"
    elseif toc >= 50000 then Compat.flavor = "mists"
    elseif toc >= 40000 then Compat.flavor = "cata"
    elseif toc >= 30000 then Compat.flavor = "wrath"
    elseif toc >= 20000 then Compat.flavor = "tbc"
    elseif toc >= 10000 then Compat.flavor = "classic"
    else Compat.flavor = "unknown" end
  end
end

Compat.After = C_Timer.After
Compat.NewTimer = C_Timer.NewTimer
Compat.NewTicker = C_Timer.NewTicker
Compat.ProfileStop = debugprofilestop

function Compat.InCombat()
  return InCombatLockdown() or false
end

-- Register a canvas frame in the game's Settings / Interface Options. Returns a handle.
function Compat.RegisterSettingsCanvas(frame, name)
  if Settings and Settings.RegisterCanvasLayoutCategory then
    local category = Settings.RegisterCanvasLayoutCategory(frame, name)
    Settings.RegisterAddOnCategory(category)
    return category
  elseif InterfaceOptions_AddCategory then
    frame.name = name
    InterfaceOptions_AddCategory(frame)
    return frame
  end
end

function Compat.OpenSettings(handle)
  if not handle then return end
  if Settings and Settings.OpenToCategory and handle.GetID then
    Settings.OpenToCategory(handle:GetID())
  elseif InterfaceOptionsFrame_OpenToCategory then
    InterfaceOptionsFrame_OpenToCategory(handle)
  end
end

-- Resize bounds: SetResizeBounds (modern) vs SetMinResize/SetMaxResize (legacy).
function Compat.SetResizeBounds(frame, minW, minH, maxW, maxH)
  if frame.SetResizeBounds then
    frame:SetResizeBounds(minW, minH, maxW, maxH)
  else
    if frame.SetMinResize then frame:SetMinResize(minW, minH) end
    if frame.SetMaxResize and maxW then frame:SetMaxResize(maxW, maxH) end
  end
end

-- Color picker: SetupColorPickerAndShow (modern) vs legacy fields.
function Compat.OpenColorPicker(r, g, b, onChange, onCancel)
  local cp = ColorPickerFrame
  if not cp then return end
  if cp.SetupColorPickerAndShow then
    cp:SetupColorPickerAndShow({
      r = r, g = g, b = b, hasOpacity = false,
      swatchFunc = function() onChange(cp:GetColorRGB()) end,
      cancelFunc = function(prev)
        if prev and prev.r then onCancel(prev.r, prev.g, prev.b) else onCancel(r, g, b) end
      end,
    })
  else
    cp.hasOpacity = false
    cp.previousValues = { r, g, b }
    cp.func = function() onChange(cp:GetColorRGB()) end
    cp.cancelFunc = function() onCancel(r, g, b) end
    cp:SetColorRGB(r, g, b)
    cp:Hide()
    cp:Show()
  end
end
