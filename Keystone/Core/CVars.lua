-- Keystone: game settings (CVars) as plugin options. An option with cvar = "<name>" stands for that game setting:
--   * unset, it shows the game's value (Settings:Default reads it here; its default is used when the client has no
--     such setting or won't say);
--   * a change (a row, ctx:Set, import, Undo, Reset) writes the value out of combat, queued through the secure queue
--     in combat (Guard:Secure);
--   * the plugin enabling writes the values the player set (the game may have changed them meanwhile);
--   * the plugin turning off, or the option being reset, puts back the value the game had before the plugin first
--     wrote it. That value is kept in the saved variables per character (KeystoneDB.chars[<character>].cvars: name ->
--     { owner, value }; many game settings are the character's own, so one character's value must never be put back
--     on another), so a reload in between doesn't lose it; it is taken when the first write runs, so a write queued
--     behind a restore still finds the game's own value.
-- CVars.FromGame and CVars.ToGame are pure: the conversions between the game's text and an option's value.
local _, ns = ...
local Guard, Storage = ns.Guard, ns.Storage
local CVars = {}
ns.CVars = CVars

local function getter() return (C_CVar and C_CVar.GetCVar) or GetCVar end
local function setter() return (C_CVar and C_CVar.SetCVar) or SetCVar end

-- The game's value of a setting as text, or nil when the client has none (or refuses).
function CVars.Read(name)
  local get = getter()
  if type(get) ~= "function" or type(name) ~= "string" then return nil end
  local ok, v = pcall(get, name)
  if not ok or v == nil or (ns.Util.IsSecret and ns.Util.IsSecret(v)) then return nil end
  return tostring(v)
end

local function write(name, text)
  local set = setter()
  if type(set) ~= "function" then return false end
  local ok, res = pcall(set, name, text)
  return ok and res ~= false
end

-- The game's text as the option's value: toggles "1"/"0" (and "true"/"false"), ranges numbers, selects the choice
-- whose value reads the same, text as it is. nil when it doesn't fit the option.
function CVars.FromGame(opt, text)
  if text == nil then return nil end
  local t = opt.type
  if t == "toggle" then
    local s = tostring(text):lower()
    if s == "1" or s == "true" then return true end
    if s == "0" or s == "false" or s == "" then return false end
    local n = tonumber(s)
    if n then return n ~= 0 end
    return nil
  elseif t == "range" then
    return tonumber(text)
  elseif t == "select" then
    local values = opt.values
    if type(values) == "function" then
      local ok, list = pcall(values)
      values = ok and list or nil
    end
    for _, v in ipairs(type(values) == "table" and values or {}) do
      local value = type(v) == "table" and v.value or v
      if tostring(value) == tostring(text) or (tonumber(value) and tonumber(value) == tonumber(text)) then return value end
    end
    return nil
  end
  return tostring(text)
end

-- An option's value as the game's text: toggles "1"/"0", numbers without a needless ".0".
function CVars.ToGame(opt, value)
  if value == nil then return nil end
  if opt.type == "toggle" or type(value) == "boolean" then return value and "1" or "0" end
  if type(value) == "number" and value == math.floor(value) then return ("%d"):format(value) end
  return tostring(value)
end

-- The game's value of an option's setting, as the option's value; nil when unknown.
function CVars:Value(opt)
  return CVars.FromGame(opt, CVars.Read(opt.cvar))
end

-- name -> { owner = plugin id, value = the game's text before the first write }, this character's.
function CVars:Records()
  local char = Storage.char
  if not char then
    self.offline = self.offline or {}
    return self.offline
  end
  char.cvars = char.cvars or {}
  return char.cvars
end

-- Writes text to the setting for owner (out of combat): the game's value is kept first, unless a record has it.
local function put(owner, name, text)
  local records = CVars:Records()
  local now = CVars.Read(name)
  if now == nil or now == text then return end
  if not records[name] then records[name] = { owner = owner.id, value = now } end
  write(name, text)
end

-- Puts back what the game had before owner wrote it, and forgets the record.
local function restore(owner, name)
  local records = CVars:Records()
  local rec = records[name]
  if not rec or rec.owner ~= owner.id then return end
  records[name] = nil
  write(name, rec.value)
end

-- A setting changed while its plugin runs: stored is the stored value (nil: reset, so the game's own goes back).
function CVars:Changed(ctx, opt, stored)
  local name, text = opt.cvar, CVars.ToGame(opt, stored)
  if stored == nil then
    Guard:Secure(ctx, function() restore(ctx, name) end)
  elseif text ~= nil then
    Guard:Secure(ctx, function() put(ctx, name, text) end)
  end
end

local function walk(options, fn)
  for _, opt in ipairs(options or {}) do
    if opt.type == "group" then walk(opt.children, fn) elseif opt.key and opt.cvar then fn(opt) end
  end
end

-- The plugin enabled: the values the player set for its game settings are written.
function CVars:Apply(ctx)
  local plugin = ctx and ctx.plugin
  if not plugin then return end
  walk(plugin.options, function(opt)
    local stored = Storage:SettingsStore(ctx.id, opt.scope or "profile")[opt.key]
    if stored ~= nil then
      local name, text = opt.cvar, CVars.ToGame(opt, stored)
      Guard:Secure(ctx, function() put(ctx, name, text) end)
    end
  end)
end

-- The plugin turns off: every setting it wrote goes back to the game's value. Called while ctx.disabling is set, so
-- in combat the work is kept through teardown and runs when combat ends.
function CVars:Restore(ctx)
  if not ctx then return end
  local names = {}
  for name, rec in pairs(self:Records()) do
    if rec.owner == ctx.id then names[#names + 1] = name end
  end
  table.sort(names)
  for _, name in ipairs(names) do Guard:Secure(ctx, function() restore(ctx, name) end) end
end
