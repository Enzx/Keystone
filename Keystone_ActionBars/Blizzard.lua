-- Keystone_ActionBars: the game's own bars (§4.9). While the plugin runs, the main bar and the seven multi bars are
-- parked on a hidden frame, their buttons hidden and their events cut (the keys go to Keystone's bars, whatever bars
-- are on). The stance, pet, multi-cast (totem), bags bar and micro menu frames are parked (their events kept) only
-- while Keystone's counterpart exists and is on, and given back at once when it is turned off. The game's XP and
-- reputation bars are not this plugin's (the XP bar plugin hides the game's XP bar), and the possess bar and the
-- override bar are left to the game (decisions 8, 9 and 12). Turning the plugin off gives every frame back to its
-- parent; the cut events only come back with a reload, which a toast offers. Out of combat only (AB:Secure). No
-- setting has a route here: the foundation and the other bars call AB:ApplyBlizzard() themselves.
local _, AB = ...
local Model = AB.Model

-- Frame names, as this client (12.x engine) and the one before it call them; a missing one is skipped.
local MAIN = { "MainMenuBar", "MainActionBar" }
local MULTI = { "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarLeft", "MultiBarRight", "MultiBar5", "MultiBar6",
  "MultiBar7" }
local BUTTON_PREFIXES = { "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton", "MultiBarRightButton",
  "MultiBarLeftButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button" }
-- The main bar's events that would show it again (combat, the grid while an action is dragged).
local MAIN_EVENTS = { "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "ACTIONBAR_SHOWGRID", "ACTIONBAR_HIDEGRID" }
-- Parked while Keystone's bar of that id exists and is on.
local COUNTERPARTS = {
  { id = "stance", names = { "StanceBar" } },
  { id = "pet", names = { "PetActionBar" } },
  { id = "totem", names = { "MultiCastActionBarFrame" } },
  { id = "bags", names = { "BagsBar" } },
  { id = "micro", names = { "MicroMenuContainer", "MicroMenu" } },
}
-- The game's XP and reputation bars are left alone: hiding the game's XP bar is the XP bar plugin's (Keystone_XPBar,
-- "Hide Blizzard's XP bar").

-- Kept across enables: the frames' own parents, from the first time they were parked.
local parents = {}
local parked = {}
local shownAtPark = {} -- whether the frame was shown when it was parked (a bar the game's settings hide stays hidden)
local hider

local function frame(name) return rawget(_G, name) end

-- Edit Mode keeps a shown flag on its systems and puts the frame back when it is set; the flag is taken away through
-- the game's own mixin, which clears a key without tainting it, where the client has it.
local function forgetShown(f)
  if not f.system then return end
  local mixin = rawget(_G, "TextureLoadingGroupMixin")
  if mixin and mixin.RemoveTexture then pcall(mixin.RemoveTexture, { textures = f }, "isShownExternal") end
end

local function park(f, cutEvents)
  if not f or parked[f] then return end
  if parents[f] == nil then parents[f] = f:GetParent() or UIParent end
  shownAtPark[f] = f:IsShown() and true or false
  if cutEvents then f:UnregisterAllEvents() end
  forgetShown(f)
  -- Edit Mode replaces Hide on its systems; its own base Hide doesn't go through that.
  if f.HideBase then f:HideBase() else f:Hide() end
  f:SetParent(hider)
  parked[f] = true
end

local function unpark(f)
  if not f or not parked[f] then return end
  parked[f] = nil
  f:SetParent(parents[f] or UIParent)
  if shownAtPark[f] == false then return end
  if f.ShowBase then f:ShowBase() else f:Show() end
end

local function eachButton(fn)
  for _, prefix in ipairs(BUTTON_PREFIXES) do
    for i = 1, Model.BUTTONS do
      local b = frame(prefix .. i)
      if b then fn(b) end
    end
  end
end

-- The main and multi bars, and their buttons: hidden for good while the plugin runs.
local function takeBars()
  if AB.barsTaken then return end
  AB.barsTaken = true
  AB.barsTakenEver = true
  for _, name in ipairs(MAIN) do
    local f = frame(name)
    if f then
      for _, ev in ipairs(MAIN_EVENTS) do f:UnregisterEvent(ev) end
      park(f, false)
    end
  end
  for _, name in ipairs(MULTI) do park(frame(name), true) end
  eachButton(function(b)
    b:Hide()
    b:UnregisterAllEvents()
    b:SetAttribute("statehidden", true)
  end)
end

local function giveBars()
  if not AB.barsTaken then return end
  AB.barsTaken = false
  eachButton(function(b)
    b:SetAttribute("statehidden", nil)
    b:Show()
  end)
  for _, name in ipairs(MULTI) do unpark(frame(name)) end
  for _, name in ipairs(MAIN) do unpark(frame(name)) end
end

-- The tutorials that look for the game's action buttons (new characters), where the client has them.
local TUTORIALS = { "AddSpellToActionBar", "AddClassSpellToActionBar", "Intro_CombatTactics" }
local function quietTutorials()
  local tutorials = rawget(_G, "Tutorials")
  if type(tutorials) ~= "table" then return end
  for _, name in ipairs(TUTORIALS) do
    local t = tutorials[name]
    if type(t) == "table" and t.Disable then pcall(t.Disable, t) end
  end
end

-- What should be parked now: the main and multi bars always; the counterparts of Keystone's bars that are on.
function AB:ApplyBlizzard()
  self:Secure("blizzard", function()
    local ctx = AB.ctx
    if not (ctx and ctx.active) then return end
    hider = hider or CreateFrame("Frame", nil, UIParent)
    hider:Hide()
    takeBars()
    for _, c in ipairs(COUNTERPARTS) do
      local want = AB.Bars[c.id] ~= nil and AB:IsOn(c.id)
      for _, name in ipairs(c.names) do
        if want then park(frame(name), false) else unpark(frame(name)) end
      end
    end
    -- The old combined frame holds both: parked only while both are Keystone's.
    local both = AB.Bars.bags ~= nil and AB:IsOn("bags") and AB.Bars.micro ~= nil and AB:IsOn("micro")
    if both then park(frame("MicroButtonAndBagsBar"), false) else unpark(frame("MicroButtonAndBagsBar")) end
    quietTutorials()
  end, true)
end

AB:Area("blizzard", {
  Enable = function(ctx)
    ctx:RegisterEvent("ADDON_LOADED", function(_, name)
      if name == "Blizzard_NewPlayerExperience" then AB:Secure("tutorials", quietTutorials, true) end
    end)
    AB:ApplyBlizzard()
  end,
  Disable = function(ctx)
    local hadBars = AB.barsTaken
    ctx:Secure(function()
      giveBars()
      for f in pairs(parked) do unpark(f) end
    end)
    if hadBars then
      AB:Toast("The game's action bars come back fully after a reload", { kind = "info",
        sub = "until then they may miss some updates",
        action = { label = "Reload", fn = function() ReloadUI() end } })
    end
  end,
})

AB.KnownBlizzard = { MAIN = MAIN, MULTI = MULTI, COUNTERPARTS = COUNTERPARTS,
  -- Whether a frame is the hidden frame the game's bars are parked in.
  IsParking = function(f) return f ~= nil and f == hider end }
