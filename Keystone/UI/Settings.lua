-- Keystone: declarative plugin settings. Stores hold overrides only; nil = inherited
-- (from the option's default, or from a theme token when `theme` is set).
local _, ns = ...
local Util, Storage, Registry, Bus, Guard, Theme = ns.Util, ns.Storage, ns.Registry, ns.Bus, ns.Guard, ns.Theme
local Settings = { pendingReload = {} }
ns.Settings = Settings

-- Option fields: key, type, label, hint, default, theme, scope (profile|character|global),
-- min/max/step (range), values (select: list of strings, {value,text} or function), mediatype (media),
-- validate(value) -> ok, message, requiresReload, children (group), func (execute),
-- hidden (stored and checked like any other, but not on the plugin's page; shown by the plugin itself),
-- widget = "spots" (select: a 3x3 grid of places around a frame instead of a dropdown), widget = "visibility"
-- (text holding a visibility rule: the visibility picker, K.Options.Visibility),
-- inherit() -> value (unset, the option takes this value from elsewhere, e.g. the setting for all frames;
-- inheritLabel says from where).
-- An option that only matters while another one allows it is drawn muted on the page and its control doesn't
-- respond; its stored value is kept. Either field, or both (then both must allow it):
--   requires = "otherKey"                          on while that setting is on (truthy); the page then says
--                                                  "turn on <its label> first" when the other one is a toggle
--   requires = { key = "otherKey", is = value }    on while that setting equals value
--   requires = { key = "otherKey", isNot = value } on while it differs from value
--     (a table may add reason = "..." for the page to show in place of the hint while it is off)
--   disabled(ctx) -> off, reason                   off when it returns true; a reason string replaces the hint.
--                                                  Called protected: an error counts as on, and is logged once.
local function walk(options, fn)
  for _, opt in ipairs(options or {}) do
    if opt.type == "group" then walk(opt.children, fn) elseif opt.key then fn(opt) end
  end
end

function Settings:Options(pluginId)
  local plugin = Registry.plugins[pluginId]
  return plugin and plugin.options or nil
end

-- Options by key, built once per options table (plugins with generated options have hundreds); rebuilt if the
-- table grows.
local index = setmetatable({}, { __mode = "k" })
function Settings:Find(pluginId, key)
  local options = self:Options(pluginId)
  if not options then return nil end
  local map = index[options]
  if not map or map[options] ~= #options then
    map = { [options] = #options }
    walk(options, function(opt) map[opt.key] = opt end)
    index[options] = map
  end
  return map[key]
end

function Settings:Store(pluginId, opt)
  return Storage:SettingsStore(pluginId, opt and opt.scope or "profile")
end

function Settings:Default(opt)
  if opt.inherit then
    local ok, v = pcall(opt.inherit)
    if ok and v ~= nil then return v end
  end
  if opt.theme then
    local v = Theme:TokenValue(opt.theme)
    if v ~= nil then return v end
  end
  return opt.default
end

function Settings:IsInherited(pluginId, key)
  local opt = self:Find(pluginId, key)
  return not opt or self:Store(pluginId, opt)[key] == nil
end

function Settings:Get(pluginId, key)
  local opt = self:Find(pluginId, key)
  if not opt then return nil end
  local v = self:Store(pluginId, opt)[key]
  if v == nil then return self:Default(opt) end
  return v
end

-- Normalize/validate. Returns ok, value or ok=false, message.
function Settings:Check(opt, value)
  if value == nil then return true, nil end
  local t = opt.type
  if t == "toggle" then
    if type(value) == "string" then
      local s = value:lower()
      if s == "on" or s == "true" or s == "1" or s == "yes" then value = true
      elseif s == "off" or s == "false" or s == "0" or s == "no" then value = false
      else return false, "expected on/off" end
    end
    value = value and true or false
  elseif t == "range" then
    value = tonumber(value)
    if not value then return false, "expected a number" end
    value = Util.Clamp(value, opt.min or value, opt.max or value)
    if opt.step then value = Util.Round(value, opt.step) end
  elseif t == "select" or t == "media" then
    local ok = false
    for _, item in ipairs(self:Values(opt)) do
      if tostring(item.value) == tostring(value) then value, ok = item.value, true break end
    end
    if not ok then return false, "not one of the choices" end
  elseif t == "color" then
    if not Util.IsHex(value) then return false, "expected a hex color like 5B8CFF" end
    value = value:gsub("#", ""):upper()
  elseif t == "text" then
    value = tostring(value)
  end
  if opt.validate then
    local ok, msg = opt.validate(value)
    if not ok then return false, msg or "invalid value" end
  end
  return true, value
end

function Settings:Values(opt)
  local values = opt.values
  if opt.type == "media" then values = ns.Media:List(opt.mediatype or "font") end
  if type(values) == "function" then values = values() end
  local out = {}
  for _, v in ipairs(values or {}) do
    if type(v) == "table" then out[#out + 1] = { value = v.value, text = v.text or tostring(v.value) }
    else out[#out + 1] = { value = v, text = tostring(v) } end
  end
  return out
end

-- Set (nil resets to inherited). Returns ok, message.
function Settings:Set(pluginId, key, value)
  local opt = self:Find(pluginId, key)
  if not opt then return false, "unknown setting " .. pluginId .. "." .. tostring(key) end
  local ok, v = self:Check(opt, value)
  if not ok then return false, v end
  local store = self:Store(pluginId, opt)
  local before = self:Get(pluginId, key)
  -- The default (or what it would inherit) is stored as nothing; toggles keep an explicit choice unless they inherit.
  if v ~= nil and v == self:Default(opt) and (opt.type ~= "toggle" or opt.inherit) then v = nil end
  store[key] = v
  local after = self:Get(pluginId, key)
  if opt.requiresReload and before ~= after then self.pendingReload[pluginId .. "." .. key] = true end
  local plugin = Registry.plugins[pluginId]
  local ctx = plugin and plugin.ctx
  if plugin and plugin.OnSettingChanged and ctx and ctx.active then
    Guard:Try(ctx, "OnSettingChanged", plugin.OnSettingChanged, plugin, ctx, key, after)
  end
  Bus:Send("KS_SETTING_CHANGED", pluginId, key, after)
  return true
end

-- Every { pluginId, key } whose stored value differs between two stores ({ pluginId = { key = value } }). Pure.
function Settings.ChangedKeys(before, now)
  local out, ids = {}, {}
  for id in pairs(before) do ids[id] = true end
  for id in pairs(now) do ids[id] = true end
  for id in pairs(ids) do
    local old, new = before[id] or {}, now[id] or {}
    local keys = {}
    for k in pairs(old) do keys[k] = true end
    for k in pairs(new) do keys[k] = true end
    for key in pairs(keys) do
      if old[key] ~= new[key] then out[#out + 1] = { id = id, key = key } end
    end
  end
  return out
end

-- After a bulk change (import, undo, Reset everything): tell active plugins about every key whose value changed.
-- before: { pluginId = { key = value } } as the profile store looked before the change; charBefore, when given,
-- the same for this character's own store (Reset everything clears both).
function Settings:NotifyAll(before, charBefore)
  local changed = Settings.ChangedKeys(before, Storage.profile.settings)
  if charBefore then
    for _, e in ipairs(Settings.ChangedKeys(charBefore, Storage.char.settings)) do changed[#changed + 1] = e end
  end
  local told = {}
  for _, e in ipairs(changed) do
    local id, key = e.id, e.key
    if not told[id .. "." .. key] then
      told[id .. "." .. key] = true
      local opt = self:Find(id, key)
      if opt and opt.requiresReload then self.pendingReload[id .. "." .. key] = true end
      local after = self:Get(id, key)
      local plugin = Registry.plugins[id]
      local ctx = plugin and plugin.ctx
      if plugin and plugin.OnSettingChanged and ctx and ctx.active then
        Guard:Try(ctx, "OnSettingChanged", plugin.OnSettingChanged, plugin, ctx, key, after)
      end
      Bus:Send("KS_SETTING_CHANGED", id, key, after)
    end
  end
end

-- "Reset all settings" on a plugin's page clears these scopes: the profile's values and this character's own.
-- Values kept for all profiles (scope global) are shared with every other profile and character, so a reset made
-- on one profile leaves them; each still has its own Reset on the page.
Settings.RESET_SCOPES = { profile = true, character = true }

-- Every option with a stored value in the given scopes, as { key, value, scope } sorted by key. Pure: options is
-- the plugin's declaration (groups and hidden options included), stores maps a scope to its key -> value table,
-- scopes a scope to true. Stored keys no option declares (a newer version's) are left out, as Set can't clear them.
function Settings.ResetList(options, stores, scopes)
  local out = {}
  walk(options, function(opt)
    local scope = opt.scope or "profile"
    local store = scopes[scope] and stores[scope]
    if store and store[opt.key] ~= nil then out[#out + 1] = { key = opt.key, value = store[opt.key], scope = scope } end
  end)
  table.sort(out, function(a, b) return tostring(a.key) < tostring(b.key) end)
  return out
end

-- What "Reset all settings" would clear for a plugin now.
function Settings:StoredList(pluginId)
  local options = self:Options(pluginId)
  if not options then return {} end
  local stores = {}
  for scope in pairs(self.RESET_SCOPES) do stores[scope] = Storage:SettingsStore(pluginId, scope) end
  return Settings.ResetList(options, stores, self.RESET_SCOPES)
end

-- Clears them one by one through Set, as a single reset does: the plugin's OnSettingChanged and
-- KS_SETTING_CHANGED for each. Returns what was cleared, for Restore (Undo).
function Settings:ResetAll(pluginId)
  local cleared = self:StoredList(pluginId)
  for _, e in ipairs(cleared) do self:Set(pluginId, e.key, nil) end
  return cleared
end

function Settings:Restore(pluginId, cleared)
  for _, e in ipairs(cleared or {}) do self:Set(pluginId, e.key, e.value) end
end

-- Called when a plugin loads: stored values that fail its option checks are reset to inherited.
-- Unknown keys are kept (they may belong to a newer version of the plugin) and are never read.
function Settings:SanitizeStored(pluginId)
  if not self:Options(pluginId) then return end
  for _, scope in ipairs({ "profile", "character", "global" }) do
    local store = Storage:SettingsStore(pluginId, scope)
    for key, value in pairs(store) do
      local opt = self:Find(pluginId, key)
      if opt and (opt.scope or "profile") == scope then
        local ok, v = self:Check(opt, value)
        if ok then
          store[key] = v
        else
          store[key] = nil
          ns.Telemetry:Log("WARN", pluginId, ("setting %s reset (%s)"):format(key, tostring(v)))
        end
      end
    end
  end
end

-- Whether an option is off because of another one (see the fields above). Pure: values maps a key to its current
-- value (stored or inherited), options maps a key to its option, ctx goes to disabled(). Returns off, reason,
-- and a message when the declaration is broken or disabled() failed (the option then counts as on).
function Settings.Disabled(opt, values, options, ctx)
  local req = opt.requires
  if req ~= nil then
    local key = type(req) == "table" and req.key or req
    if type(key) ~= "string" or not options[key] then
      return false, nil, "requires names no option (" .. tostring(key) .. ")"
    end
    local v, met, reason = values[key]
    if type(req) == "string" then
      met = v and true or false
      local other = options[key]
      if other.type == "toggle" then reason = "turn on " .. tostring(other.label or key) .. " first" end
    else
      if req.is ~= nil then met = v == req.is
      elseif req.isNot ~= nil then met = v ~= req.isNot
      else met = v and true or false end
      reason = type(req.reason) == "string" and req.reason or nil
    end
    if not met then return true, reason end
  end
  if type(opt.disabled) == "function" then
    local ok, off, reason = pcall(opt.disabled, ctx)
    if not ok then return false, nil, "disabled() failed: " .. tostring(off) end
    if off then return true, type(reason) == "string" and reason or nil end
  end
  return false
end

-- "plugin.key" of options whose requires/disabled is broken, so the warning is logged once.
local warnedDisabled = {}

-- Disabled for a plugin's option, with its current values and its ctx.
function Settings:IsDisabled(pluginId, opt)
  if opt.requires == nil and type(opt.disabled) ~= "function" then return false end
  local values = setmetatable({}, { __index = function(_, k) return self:Get(pluginId, k) end })
  local options = setmetatable({}, { __index = function(_, k) return self:Find(pluginId, k) end })
  local plugin = Registry.plugins[pluginId]
  local off, reason, problem = Settings.Disabled(opt, values, options, plugin and plugin.ctx)
  if problem then
    local wkey = pluginId .. "." .. tostring(opt.key or opt.label)
    if not warnedDisabled[wkey] then
      warnedDisabled[wkey] = true
      ns.Telemetry:Log("WARN", pluginId, ("option %s: %s"):format(tostring(opt.key or opt.label), problem))
    end
  end
  return off, reason
end

function Settings:NeedsReload(pluginId, key) return self.pendingReload[pluginId .. "." .. key] == true end

-- "xp.bar.width" -> "xp.bar", "width" (longest plugin id prefix wins)
function Settings:SplitPath(path)
  local best
  for id in pairs(Registry.plugins) do
    if path:sub(1, #id + 1) == id .. "." and (not best or #id > #best) then best = id end
  end
  if not best then return nil end
  return best, path:sub(#best + 2)
end
