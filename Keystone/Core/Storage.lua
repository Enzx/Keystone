-- Keystone: SavedVariables (KeystoneDB): profiles, per-character data, per-plugin namespaces, migrations.
local _, ns = ...
local Util = ns.Util
local Storage = {}
ns.Storage = Storage

local DB_SCHEMA = 1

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

-- Keys written by Keystone 0.1.0 before CharKey existed: name-GetRealmName(), which is "name-" here.
function Storage.LegacyCharKeys(name, realm)
  local keys = { (name or "?") .. "-" .. (realm or "?") }
  if realm ~= "" then keys[#keys + 1] = (name or "?") .. "-" end
  return keys
end

-- Moves a 0.1.0 record to the new key once (never over an existing record). Returns the key it moved from.
function Storage.MigrateCharKey(chars, key, legacyKeys)
  if chars[key] then return nil end
  for _, old in ipairs(legacyKeys) do
    if old ~= key and chars[old] then
      chars[key], chars[old] = chars[old], nil
      return old
    end
  end
end

-- Renamed settings: moves: old key -> new key, or old key -> function(value, stored) returning { newKey = value }
-- for a setting that became others (stored(key) reads the store as it was before any move). An old key with a
-- value moves to its new keys, each only if it has no value yet; the old key is cleared in every case. Running it
-- again moves nothing. Pure, so the specs can cover it.
function Storage.MoveKeys(store, moves)
  local before = {}
  for k, v in pairs(store) do before[k] = v end
  local function stored(key) return before[key] end
  for old, new in pairs(moves) do
    local v = before[old]
    if v ~= nil then
      local to
      if type(new) == "function" then to = new(v, stored) else to = { [new] = v } end
      for key, value in pairs(to or {}) do
        if store[key] == nil then store[key] = value end
      end
    end
    store[old] = nil
  end
end

local function currentCharKey()
  local name, surname = (UnitNameUnmodified or UnitName)("player")
  local unique = RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() or false
  local realm = GetNormalizedRealmName and GetNormalizedRealmName() or GetRealmName()
  return Storage.CharKey(name, surname, unique, realm), Storage.LegacyCharKeys(UnitName("player"), GetRealmName())
end

function Storage:Init()
  if type(KeystoneDB) ~= "table" then KeystoneDB = {} end
  local db = KeystoneDB
  db.schema = db.schema or DB_SCHEMA
  db.profiles = db.profiles or {}
  db.chars = db.chars or {}
  db.global = db.global or {}
  db.global.data = db.global.data or {}
  db.global.settings = db.global.settings or {}
  self.db = db
  local legacy
  self.charKey, legacy = currentCharKey()
  self.migratedFrom = Storage.MigrateCharKey(db.chars, self.charKey, legacy)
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

-- Removes a profile; characters that used it go back to Default. Not the one in use, nor Default. No caller
-- yet: the Appearance page has no control for it.
function Storage:DeleteProfile(name)
  if name == self.profileName or name == "Default" then return false end
  self.db.profiles[name] = nil
  for _, c in pairs(self.db.chars) do
    if c.profile == name then c.profile = "Default" end
  end
  return true
end

-- Run migrations on a copy; commit only if all succeed. On failure keep defaults and a backup.
function Storage:Migrate(t, schema, migrations)
  schema = schema or 1
  if next(t) == nil then t._schema = schema return true end
  local cur = t._schema or 1
  if cur >= schema then t._schema = cur return true end
  local copy = Util.DeepCopy(t)
  local ok, err = pcall(function()
    for v = cur + 1, schema do
      local m = migrations and migrations[v]
      if m then m(copy) end
      copy._schema = v
    end
  end)
  if ok then
    Util.Wipe(t)
    for k, v in pairs(copy) do t[k] = v end
    return true
  end
  local backup = Util.DeepCopy(t)
  Util.Wipe(t)
  t._backup = backup
  t._schema = schema
  return false, err
end

-- Profile-scoped plugin data with defaults + migrations.
function Storage:PluginData(id, defaults, schema, migrations)
  local data = self.profile.data
  data[id] = data[id] or {}
  local ok, err = self:Migrate(data[id], schema, migrations)
  Util.MergeDefaults(data[id], defaults)
  return data[id], ok, err
end

function Storage:CharData(id, defaults)
  local data = self.char.data
  data[id] = data[id] or {}
  Util.MergeDefaults(data[id], defaults)
  return data[id]
end

-- Account-wide plugin data (every character and profile): facts about the account, like each character's gold.
function Storage:GlobalData(id, defaults)
  local data = self.db.global.data
  data[id] = data[id] or {}
  Util.MergeDefaults(data[id], defaults)
  return data[id]
end

-- Option override stores by scope.
function Storage:SettingsStore(id, scope)
  local root
  if scope == "character" then root = self.char.settings
  elseif scope == "global" then root = self.db.global.settings
  else root = self.profile.settings end
  root[id] = root[id] or {}
  return root[id]
end
