-- Keystone: declarative plugin settings. Stores hold overrides only; nil = inherited
-- (from the option's default, or from a theme token when `theme` is set).
local _, ns = ...
local Util, Storage, Registry, Bus, Guard, Theme = ns.Util, ns.Storage, ns.Registry, ns.Bus, ns.Guard, ns.Theme
local Settings = { pendingReload = {} }
ns.Settings = Settings

-- Option fields: key, type, label, hint, default, theme, scope (profile|character|global),
-- min/max/step (range), values (select: list of strings, {value,text} or function), mediatype (media),
-- validate(value) -> ok, message, requiresReload, children (group), func (execute), disabled(ctx),
-- hidden (stored and checked like any other, but not on the plugin's page; shown by the plugin itself),
-- widget = "spots" (select: a 3x3 grid of places around a frame instead of a dropdown),
-- inherit() -> value (unset, the option takes this value from elsewhere, e.g. the setting for all frames;
-- inheritLabel says from where)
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

-- After a bulk change (import, undo): tell active plugins about every key whose value changed.
-- before: { pluginId = { key = value } } as the profile store looked before the change.
function Settings:NotifyAll(before)
  local now = Storage.profile.settings
  local ids = {}
  for id in pairs(before) do ids[id] = true end
  for id in pairs(now) do ids[id] = true end
  for id in pairs(ids) do
    local old, new = before[id] or {}, now[id] or {}
    local keys = {}
    for k in pairs(old) do keys[k] = true end
    for k in pairs(new) do keys[k] = true end
    local plugin = Registry.plugins[id]
    local ctx = plugin and plugin.ctx
    for key in pairs(keys) do
      if old[key] ~= new[key] then
        local opt = self:Find(id, key)
        if opt and opt.requiresReload then self.pendingReload[id .. "." .. key] = true end
        local after = self:Get(id, key)
        if plugin and plugin.OnSettingChanged and ctx and ctx.active then
          Guard:Try(ctx, "OnSettingChanged", plugin.OnSettingChanged, plugin, ctx, key, after)
        end
        Bus:Send("KS_SETTING_CHANGED", id, key, after)
      end
    end
  end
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
