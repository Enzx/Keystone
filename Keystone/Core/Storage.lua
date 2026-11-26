-- Keystone: SavedVariables (KeystoneDB): profiles, per-character data, per-plugin namespaces.
local _, ns = ...
local Util = ns.Util
local Storage = {}
ns.Storage = Storage

Storage.PROFILE_DEFAULTS = {
  plugins = {},          -- id -> false when disabled by the user (nil = default on)
  pins = {},             -- capability -> provider id
  thirdParty = {},       -- addon name -> true/false (desired state for characters on this profile)
  adapterFeatures = {},  -- adapter id -> { feature -> bool }
  skins = {},            -- adapter id -> false to skip theming that addon
  data = {},             -- plugin id -> free-form plugin data (defaults merged)
  settings = {},         -- plugin id -> option overrides (nil = inherited)
  layout = {},           -- panel id -> { point, rel, relPoint, x, y, w, h, scale }
  layoutPresets = {},    -- name -> { layout = <copy of layout>, saved = time() }
  elements = {},         -- panel id -> { look = key, advanced = { statusbar, font, background, border } } (UI/Elements.lua)
  ui = {
    theme = "Modern Dark",
    accentMode = "theme",  -- theme | class | custom
    accent = "5B8CFF",
    density = "comfortable",
    intensity = "normal",  -- off | subtle | normal | expressive
    alpha = 0.94,
    fontScale = 1,
    reducedMotion = false,
    sound = false,
    colorblind = false,
  },
}

-- Key of this character's slot in KeystoneDB.chars.
-- WoW: Forever (regional unique names) has no realms: a character is its name and surname, unique per
-- region, and GetRealmName() is empty or names whichever server is behind the megaserver. Elsewhere the
-- key is name-realm. Pure, so the specs can cover it.
function Storage.CharKey(name, surname, uniqueNames, realm)
  name = name or "?"
  if uniqueNames then
    return (surname and surname ~= "") and (name .. "-" .. surname) or name
  end
  return name .. "-" .. ((realm and realm ~= "") and realm or "?")
end

local function currentCharKey()
  local name, surname = (UnitNameUnmodified or UnitName)("player")
  local unique = RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() or false
  local realm = GetNormalizedRealmName and GetNormalizedRealmName() or GetRealmName()
  return Storage.CharKey(name, surname, unique, realm)
end

function Storage:Init()
  if type(KeystoneDB) ~= "table" then KeystoneDB = {} end
  local db = KeystoneDB
  db.profiles = db.profiles or {}
  db.chars = db.chars or {}
  db.global = db.global or {}
  db.global.data = db.global.data or {}
  db.global.settings = db.global.settings or {}
  self.db = db
  self.charKey = currentCharKey()
  db.chars[self.charKey] = db.chars[self.charKey] or {}
  self.char = db.chars[self.charKey]
  self.char.profile = self.char.profile or "Default"
  self.char.data = self.char.data or {}
  self.char.settings = self.char.settings or {}
  self:UseProfile(self.char.profile)
end

function Storage:UseProfile(name)
  local db = self.db
  db.profiles[name] = db.profiles[name] or {}
  Util.MergeDefaults(db.profiles[name], self.PROFILE_DEFAULTS)
  self.profileName = name
  self.profile = db.profiles[name]
end

function Storage:ListProfiles()
  return Util.SortedKeys(self.db.profiles)
end

-- Switch this character to another profile (created by copying the current one when new).
-- Returns true when a reload is needed to apply it.
-- Naming the profile in use undoes a switch chosen earlier but not yet applied by a reload (Cancel).
function Storage:SetProfile(name, copyCurrent)
  if name == self.profileName then
    self.char.profile = name
    return false
  end
  if not self.db.profiles[name] and copyCurrent then
    self.db.profiles[name] = Util.DeepCopy(self.profile)
  end
  self.char.profile = name
  return true
end

-- Removes a profile; characters that used it go back to Default. Not the one in use, nor Default. Appearance ->
-- Delete profile calls it after a confirmation.
function Storage:DeleteProfile(name)
  if name == self.profileName or name == "Default" then return false end
  self.db.profiles[name] = nil
  for _, c in pairs(self.db.chars) do
    if c.profile == name then c.profile = "Default" end
  end
  return true
end

-- A plugin's table in one of the data roots, its missing keys filled from defaults.
local function pluginTable(root, id, defaults)
  root[id] = root[id] or {}
  return Util.MergeDefaults(root[id], defaults)
end

-- Profile-scoped plugin data (ctx.db).
function Storage:PluginData(id, defaults) return pluginTable(self.profile.data, id, defaults) end

-- This character's plugin data (ctx.char).
function Storage:CharData(id, defaults) return pluginTable(self.char.data, id, defaults) end

-- Account-wide plugin data (every character and profile): facts about the account, like each character's gold.
function Storage:GlobalData(id, defaults) return pluginTable(self.db.global.data, id, defaults) end

-- Option override stores by scope.
function Storage:SettingsStore(id, scope)
  local root
  if scope == "character" then root = self.char.settings
  elseif scope == "global" then root = self.db.global.settings
  else root = self.profile.settings end
  root[id] = root[id] or {}
  return root[id]
end
