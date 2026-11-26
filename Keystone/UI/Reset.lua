-- Keystone: Reset everything. Puts the profile in use back to its defaults in one step: every plugin's settings
-- (the profile's and this character's own), panel places and sizes, element styles, the theme and every
-- Appearance choice. It asks first (Manager:ConfirmResetEverything, from Appearance > Profile and layout or
-- /ks reset) and offers Undo after.
--
-- Kept: which plugins and third-party addons are on and their pins, adapter features and skins, layout presets
-- (saved by name, like profiles), plugin data, settings marked ALL PROFILES (shared with every other profile, as
-- the per-plugin "Reset all settings" keeps them), and the Keystone window's own place and size.
--
-- The pure part (Count, Describe, Apply, Restore) takes plain tables, so the specs can cover it offline.
local _, ns = ...
local Util = ns.Util
local Reset = {}
ns.Reset = Reset

-- The profile's parts a reset puts back to their defaults (Storage.PROFILE_DEFAULTS).
Reset.KEYS = { "settings", "layout", "elements", "ui" }
-- Layout entries a reset keeps: the Keystone window's place is not a panel on the game screen.
Reset.KEEP_LAYOUT = { ["keystone.manager"] = true }

-- Pure ------------------------------------------------------------------------------------------------------------
local function leaves(v, prefix, out)
  if type(v) == "table" then
    for k, x in pairs(v) do leaves(x, prefix .. "." .. tostring(k), out) end
  elseif v ~= nil then
    out[prefix] = v
  end
  return out
end

-- How many leaf values differ between two tables.
local function differing(a, b)
  local x, y, n = leaves(a, "", {}), leaves(b, "", {}), 0
  for k, v in pairs(x) do if y[k] ~= v then n = n + 1 end end
  for k in pairs(y) do if x[k] == nil then n = n + 1 end end
  return n
end

-- What a reset would change, by part: settings (stored values, the profile's and the character's), layout (panel
-- places), elements (element styles), ui (Appearance values that differ from the defaults), and total.
-- profile: the profile table; defaults: Storage.PROFILE_DEFAULTS; charSettings: this character's own settings
-- ({ pluginId = { key = value } }).
function Reset.Count(profile, defaults, charSettings)
  local c = {
    settings = differing(profile.settings or {}, {}) + differing(charSettings or {}, {}),
    layout = 0,
    elements = Util.Count(profile.elements or {}),
    ui = differing(profile.ui or {}, defaults.ui or {}),
  }
  for id in pairs(profile.layout or {}) do
    if not Reset.KEEP_LAYOUT[id] then c.layout = c.layout + 1 end
  end
  c.total = c.settings + c.layout + c.elements + c.ui
  return c
end

local PART_WORDS = {
  { "settings", "setting", "settings" },
  { "layout", "panel place", "panel places" },
  { "elements", "element style", "element styles" },
  { "ui", "Appearance choice", "Appearance choices" },
}

-- "3 settings, 1 panel place and 2 Appearance choices" for Count's result; parts at zero are left out. "" for none.
function Reset.Describe(counts)
  local parts = {}
  for _, w in ipairs(PART_WORDS) do
    local n = counts[w[1]] or 0
    if n > 0 then parts[#parts + 1] = n .. " " .. (n == 1 and w[2] or w[3]) end
  end
  if #parts <= 1 then return parts[1] or "" end
  return table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
end

-- Puts the parts back to fresh copies of their defaults and clears the character's own settings, in place.
-- Returns the snapshot Restore takes: { profile = { key = the table it replaced }, char = a copy of the
-- character's settings }.
function Reset.Apply(profile, defaults, charSettings)
  local snap = { profile = {}, char = Util.DeepCopy(charSettings or {}) }
  for _, key in ipairs(Reset.KEYS) do
    snap.profile[key] = profile[key]
    profile[key] = Util.DeepCopy(defaults[key] or {})
  end
  local oldLayout = snap.profile.layout or {}
  for id in pairs(Reset.KEEP_LAYOUT) do
    if oldLayout[id] ~= nil then profile.layout[id] = Util.DeepCopy(oldLayout[id]) end
  end
  if charSettings then Util.Wipe(charSettings) end
  return snap
end

-- Undoes Apply: the parts it replaced come back, and the character's own settings. Places kept through the reset
-- (the Keystone window, moved since) keep where they are now.
function Reset.Restore(profile, charSettings, snap)
  local now = profile.layout or {}
  for key, v in pairs(snap.profile) do profile[key] = v end
  if type(profile.layout) == "table" then
    for id in pairs(Reset.KEEP_LAYOUT) do profile.layout[id] = now[id] end
  end
  if charSettings then
    Util.Wipe(charSettings)
    for id, t in pairs(snap.char or {}) do charSettings[id] = t end
  end
end

-- In game ---------------------------------------------------------------------------------------------------------
function Reset:Counts()
  local Storage = ns.Storage
  return Reset.Count(Storage.profile, Storage.PROFILE_DEFAULTS, Storage.char.settings)
end

-- Everything that reads the replaced parts draws again: the theme, every widget and the element looks (they
-- follow KS_THEME_CHANGED), the panels (a secure panel moves when combat ends, and the player is told so), and each
-- plugin hears every setting that changed. settingsBefore/charBefore: the settings stores as they were, for
-- Settings:NotifyAll.
function Reset:Refresh(settingsBefore, charBefore)
  ns.Theme:Changed()
  ns.Layout:ApplyAll(true)
  ns.Settings:NotifyAll(settingsBefore or {}, charBefore or {})
  local Manager = ns.Manager
  if Manager and Manager.frame and Manager.frame:IsShown() then Manager:Refresh() end
end

-- Resets the profile in use. Returns the snapshot for Undo.
function Reset:Everything()
  local Storage = ns.Storage
  -- Mover mode ends first, keeping what was moved: its Cancel would otherwise put back the places from before.
  if ns.Layout.moving then ns.Layout:SetMoverMode(false) end
  local snap = Reset.Apply(Storage.profile, Storage.PROFILE_DEFAULTS, Storage.char.settings)
  self:Refresh(snap.profile.settings, snap.char)
  return snap
end

function Reset:Undo(snap)
  local Storage = ns.Storage
  local settingsBefore, charBefore = Storage.profile.settings, Util.DeepCopy(Storage.char.settings)
  Reset.Restore(Storage.profile, Storage.char.settings, snap)
  self:Refresh(settingsBefore, charBefore)
end
