-- Keystone: declarative plugin settings. Stores hold overrides only; nil = inherited
-- (from the option's default, or from a theme token when `theme` is set).
local _, ns = ...
local Util, Storage, Registry, Bus, Guard, Theme = ns.Util, ns.Storage, ns.Registry, ns.Bus, ns.Guard, ns.Theme
local Telemetry = ns.Telemetry
local Settings = { pendingReload = {} }
ns.Settings = Settings

-- Option fields: key, type, label, hint, default, theme, scope (profile|character|global),
-- min/max/step (range), values (select: list of strings, {value,text} or function), mediatype (media: a
-- LibSharedMedia name; while the option has no default its first choice is "Theme default", stored as nothing),
-- kind, sources and none (texture: a texture value, Media.ParseTexture, picked in the art browser; kind is
-- "statusbar", "background", "art" or "border", sources fewer of the kind's sources, none = false no Off),
-- validate(value) -> ok, message, requiresReload, children (group), func (execute),
-- hidden (stored and checked like any other, but not on the plugin's page; shown by the plugin itself),
-- widget = "spots" (select: a 3x3 grid of places around a frame instead of a dropdown), widget = "visibility"
-- (text holding a visibility rule: the visibility picker, K.Options.Visibility),
-- inherit() -> value (unset, the option takes this value from elsewhere, e.g. the setting for all frames;
-- inheritLabel says from where), note(ctx, get) -> text|nil (a line under the row on every page),
-- refresh = "<name>" (the plugin's route P.routes[name](P, ctx, key) runs after OnSettingChanged when it changes),
-- cvar = "<name>" (the option stands for a game setting, Core/CVars.lua: unset it shows the game's value, a change
-- writes it out of combat, and the plugin turning off puts back the value the game had before the plugin wrote it).
-- Every callback a plugin gives (validate, values, inherit, clean, disabled, note) runs protected (Settings:Run):
-- an error is logged once per plugin, key and callback, and counts as an invalid value (disabled: as on).
-- type = "data": a structured value (a table of plain values, for the plugin's own sets such as the unit frames'
-- layouts), always hidden (no row draws it). clean(value, check) -> a new, checked table: check(key, v) runs this
-- plugin's option check on one of its other settings' values (ok, value). Stored tables are replaced, never changed
-- in place: a plugin builds a new table and sets it, so Undo and Reset can keep the old one.
-- An option that only matters while another one allows it is drawn muted on the page and its control doesn't
-- respond; its stored value is kept. Either field, or both (then both must allow it):
--   requires = "otherKey"                          on while that setting is on (truthy); the page then says
--                                                  "turn on <its label> first" when the other one is a toggle
--   requires = { key = "otherKey", is = value }    on while that setting equals value
--   requires = { key = "otherKey", isNot = value } on while it differs from value
--     (a table may add reason = "..." for the page to show in place of the hint while it is off)
--   disabled(ctx, get) -> off, reason              off when it returns true; a reason string replaces the hint.
--                                                  get(key) reads the values the page shows (a store page's own).
--                                                  Called protected: an error counts as on, and is logged once.
local function walk(options, fn)
  for _, opt in ipairs(options or {}) do
    if opt.type == "group" then walk(opt.children, fn) elseif opt.key then fn(opt) end
  end
end

-- Plugin callbacks on options ---------------------------------------------------------------------------------------
-- "plugin.key.field" of callbacks that threw, so each is logged once.
local warnedCallback = {}

local function ran(pluginId, opt, field, ok, ...)
  if ok then return true, ... end
  local err = ...
  local wkey = tostring(pluginId) .. "." .. tostring(opt.key or opt.label) .. "." .. field
  if not warnedCallback[wkey] then
    warnedCallback[wkey] = true
    local msg = ("option %s: %s() raised an error: %s"):format(tostring(opt.key or opt.label), field, tostring(err))
    Telemetry:Error(tostring(pluginId or "?"), msg, "", InCombatLockdown and InCombatLockdown() or false)
    Telemetry:Log("WARN", tostring(pluginId or "?"), msg)
  end
  return false, tostring(err)
end

-- Runs one of an option's callbacks (opt[field]: validate, values, inherit, clean, disabled, note) protected: true and
-- its results, or false and the error (logged once per plugin, key and field). pluginId may be nil (then the
-- warning names no plugin).
function Settings:Run(pluginId, opt, field, ...)
  local fn = opt[field]
  if type(fn) ~= "function" then return false, field .. " is not a function" end
  return ran(pluginId, opt, field, pcall(fn, ...))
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

-- What an unset option shows: its inherit() value, the game setting it stands for (cvar), its theme token, its
-- default, the first one that has a value.
function Settings:Default(opt, pluginId)
  if opt.inherit then
    local ok, v = self:Run(pluginId, opt, "inherit")
    if ok and v ~= nil then return v end
  end
  if opt.cvar and ns.CVars then
    local v = ns.CVars:Value(opt)
    if v ~= nil then return v end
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
  if v == nil then return self:Default(opt, pluginId) end
  return v
end

-- Normalize/validate. Returns ok, value or ok=false, message. pluginId: whose option it is (a data option's clean
-- checks the plugin's other settings through it).
function Settings:Check(opt, value, pluginId)
  if value == nil then return true, nil end
  local t = opt.type
  if type(value) == "table" and t ~= "data" then return false, "expected a single value" end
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
  elseif t == "texture" then
    local ok, v = ns.Media.CheckTexture(value, opt.kind, opt.sources, opt.none)
    if not ok then return false, v end
    if v == nil then return true, nil end -- the theme's: stored as nothing
    value = v
  elseif t == "select" or t == "media" then
    if t == "media" and value == "" then return true, nil end -- "Theme default"
    local ok = false
    for _, item in ipairs(self:Values(opt, pluginId)) do
      if tostring(item.value) == tostring(value) then value, ok = item.value, true break end
    end
    if not ok then return false, "not one of the choices" end
  elseif t == "color" then
    if not Util.IsHex(value) then return false, "expected a hex color like 5B8CFF" end
    value = value:gsub("#", ""):upper()
  elseif t == "text" then
    value = tostring(value)
  elseif t == "data" then
    if type(value) ~= "table" then return false, "expected a set of values" end
    if opt.clean then
      local check = function(key, v)
        local other = pluginId and self:Find(pluginId, key)
        if not other or other.type == "data" or other.type == "execute" or other.type == "header" then
          return false, "unknown setting"
        end
        return self:Check(other, v, pluginId)
      end
      local ok, cleaned = self:Run(pluginId, opt, "clean", value, check)
      if not ok or type(cleaned) ~= "table" then return false, "unreadable values" end
      value = cleaned
    end
  end
  if opt.validate then
    local done, ok, msg = self:Run(pluginId, opt, "validate", value)
    if not done then return false, "the check failed: " .. tostring(ok) end
    if not ok then return false, msg or "invalid value" end
  end
  return true, value
end

-- A select's or media option's choices as { value, text }. A values() function runs protected (pluginId names whose
-- it is in the warning); one that throws or gives no list offers nothing.
function Settings:Values(opt, pluginId)
  local values = opt.values
  if opt.type == "media" then values = ns.Media:List(opt.mediatype or "font") end
  if type(values) == "function" then
    local ok, list = self:Run(pluginId, opt, "values")
    values = ok and list or nil
  end
  if type(values) ~= "table" then values = nil end
  local out = {}
  if opt.type == "media" and opt.default == nil then out[1] = { value = "", text = "Theme default" } end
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
  local ok, v = self:Check(opt, value, pluginId)
  if not ok then return false, v end
  local store = self:Store(pluginId, opt)
  local before = self:Get(pluginId, key)
  -- The default (or what it would inherit) is stored as nothing; toggles keep an explicit choice unless they inherit.
  if v ~= nil and v == self:Default(opt, pluginId) and (opt.type ~= "toggle" or opt.inherit) then v = nil end
  store[key] = v
  local after = self:Get(pluginId, key)
  if opt.requiresReload and before ~= after then self.pendingReload[pluginId .. "." .. key] = true end
  self:Changed(pluginId, key, after)
  return true
end

-- "plugin.route" of routes an option names that the plugin doesn't have, so each is logged once.
local warnedRoute = {}

-- The one way a plugin hears that one of its settings changed (a row, ctx:Set, /ks set, import, Undo, Reset): while
-- it runs, the game setting the option stands for is written (cvar), then P:OnSettingChanged(ctx, key, value), then
-- the route the option's refresh names (P.routes[refresh](P, ctx, key)); then KS_SETTING_CHANGED(pluginId, key,
-- value) goes out to everyone.
function Settings:Changed(pluginId, key, after)
  local opt = self:Find(pluginId, key)
  local plugin = Registry.plugins[pluginId]
  local ctx = plugin and plugin.ctx
  if ctx and ctx.active then
    if opt and opt.cvar and ns.CVars then ns.CVars:Changed(ctx, opt, self:Store(pluginId, opt)[key]) end
    if plugin.OnSettingChanged then
      Guard:Try(ctx, "OnSettingChanged", plugin.OnSettingChanged, plugin, ctx, key, after)
    end
    local name = opt and opt.refresh
    if type(name) == "string" and type(plugin.routes) == "table" then
      local route = plugin.routes[name]
      if type(route) == "function" then
        Guard:Try(ctx, "route " .. name, route, plugin, ctx, key)
      elseif not warnedRoute[pluginId .. "." .. name] then
        warnedRoute[pluginId .. "." .. name] = true
        Telemetry:Log("WARN", pluginId, ("option %s names the route %s, which P.routes lacks"):format(tostring(key), name))
      end
    end
  end
  Bus:Send("KS_SETTING_CHANGED", pluginId, key, after)
end

-- The routes an option list names (refresh) that routes lacks, as sorted "key: name" lines; {} when routes is nil
-- (a plugin that dispatches by itself). Pure: the generic spec walks every plugin with it.
function Settings.MissingRoutes(options, routes)
  local out = {}
  if type(routes) ~= "table" then return out end
  walk(options, function(opt)
    if type(opt.refresh) == "string" and type(routes[opt.refresh]) ~= "function" then
      out[#out + 1] = tostring(opt.key) .. ": " .. opt.refresh
    end
  end)
  table.sort(out)
  return out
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
      self:Changed(id, key, self:Get(id, key))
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

-- Called when a plugin loads: stored values that fail its option checks are reset to inherited (a check that throws
-- counts as failing). Unknown keys are kept (they may belong to a newer version of the plugin) and are never read.
-- Lifecycle runs it through Guard: anything else that goes wrong fails that plugin only.
function Settings:SanitizeStored(pluginId)
  if not self:Options(pluginId) then return end
  for _, scope in ipairs({ "profile", "character", "global" }) do
    local store = Storage:SettingsStore(pluginId, scope)
    for key, value in pairs(store) do
      local opt = self:Find(pluginId, key)
      if opt and (opt.scope or "profile") == scope then
        local ok, v = self:Check(opt, value, pluginId)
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

-- Whether an option is off because of another one (see the fields above): off, reason, and a message when the
-- declaration is broken or disabled() failed (the option then counts as on; the message is logged once).
--   get(key)  the value the page shows for a key: a store page passes store.Get, a plugin page the settings (nil:
--             ctx's settings). Both the requires test and disabled(ctx, get) read through it.
--   ctx       the plugin's ctx: disabled's first argument; its id finds the options a requires names.
local warnedDisabled = {}

-- The test itself: find(key) gives the option a requires names, logId names whose option it is in the warning.
local function disabledWith(opt, get, ctx, find, logId)
  local off, reason, problem = false, nil, nil
  local req = opt.requires
  if req ~= nil then
    local key = type(req) == "table" and req.key or req
    local other = type(key) == "string" and find(key) or nil
    if not other then
      problem = "requires names no option (" .. tostring(key) .. ")"
    else
      local v, met = get(key), nil
      if type(req) == "string" then
        met = v and true or false
        if other.type == "toggle" then reason = "turn on " .. tostring(other.label or key) .. " first" end
      else
        if req.is ~= nil then met = v == req.is
        elseif req.isNot ~= nil then met = v ~= req.isNot
        else met = v and true or false end
        reason = type(req.reason) == "string" and req.reason or nil
      end
      if met then reason = nil else off = true end
    end
  end
  if not off and not problem and type(opt.disabled) == "function" then
    local ok, o, why = pcall(opt.disabled, ctx, get)
    if not ok then
      problem = "disabled() failed: " .. tostring(o)
    elseif o then
      off, reason = true, type(why) == "string" and why or nil
    end
  end
  if problem then
    if logId then
      local wkey = tostring(logId) .. "." .. tostring(opt.key or opt.label)
      if not warnedDisabled[wkey] then
        warnedDisabled[wkey] = true
        Telemetry:Log("WARN", tostring(logId), ("option %s: %s"):format(tostring(opt.key or opt.label), problem))
      end
    end
    return false, nil, problem
  end
  if off then return true, reason end
  return false
end

function Settings.Disabled(opt, get, ctx)
  local id = type(ctx) == "table" and ctx.id or nil
  if type(get) ~= "function" then get = function(k) if id then return Settings:Get(id, k) end end end
  return disabledWith(opt, get, ctx, function(k) return id and Settings:Find(id, k) or nil end, id)
end

-- Disabled for a plugin's option, with its ctx; get: the values the page shows (nil: the plugin's settings).
function Settings:IsDisabled(pluginId, opt, get)
  if opt.requires == nil and type(opt.disabled) ~= "function" then return false end
  local plugin = Registry.plugins[pluginId]
  local off, reason = disabledWith(opt, get or function(k) return self:Get(pluginId, k) end, plugin and plugin.ctx,
    function(k) return self:Find(pluginId, k) end, pluginId)
  return off, reason
end

-- The line under an option's row (opt.note(ctx, get) -> text or nil), protected; nil when it has none, throws or
-- gives no text. get: the values the page shows (nil: the plugin's settings).
function Settings:Note(pluginId, opt, get)
  if type(opt.note) ~= "function" then return nil end
  local plugin = Registry.plugins[pluginId]
  local ok, text = self:Run(pluginId, opt, "note", plugin and plugin.ctx, get or function(k) return self:Get(pluginId, k) end)
  if ok and type(text) == "string" and text ~= "" then return text end
  return nil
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
