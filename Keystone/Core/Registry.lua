-- Keystone: contracts, plugin objects, adapter definitions and capability providers.
local _, ns = ...
local Util, Manifest = ns.Util, ns.Manifest
local Registry = {
  contracts = {},   -- name -> { name, major, exclusive, methods, events, description }
  plugins = {},     -- id -> plugin object (Lua side, created by K:NewPlugin)
  adapters = {},    -- id -> adapter definition
  providers = {},   -- cap -> { primary = id, byId = { id -> impl } }
  gen = 0,          -- bumped whenever a provider changes (invalidates proxy caches)
}
ns.Registry = Registry

local type, ipairs, setmetatable = type, ipairs, setmetatable

function Registry:DefineContract(name, def)
  assert(type(name) == "string" and name ~= "", "contract name required")
  def = def or {}
  def.name = name
  def.major = def.major or 1
  def.methods = def.methods or {}
  def.events = def.events or {}
  def.exclusive = def.exclusive and true or false
  self.contracts[name] = def
  return def
end

-- Check an implementation against its contract. Returns ok, missingMethods.
function Registry:Validate(cap, impl)
  local c = self.contracts[cap]
  if type(impl) ~= "table" then return false, { "implementation is not a table" } end
  if not c then return true, {} end
  local missing = {}
  for _, m in ipairs(c.methods) do
    if type(impl[m]) ~= "function" then missing[#missing + 1] = m end
  end
  return #missing == 0, missing
end

function Registry:NewPlugin(id)
  assert(type(id) == "string" and id ~= "", "plugin id required")
  local p = self.plugins[id]
  if p then return p end
  p = { id = id, _isKeystonePlugin = true }
  self.plugins[id] = p
  return p
end

-- Adapter definition fields:
--   title, target (addon name), versions (range for target ## Version), priority,
--   provides = { "chat.frame@1" }, requires = { "x@^1" },
--   detect() -> bool, activate(ctx) -> { [cap] = impl }, deactivate(ctx),
--   features = table or function() -> { key = { label, get(), set(on) } },
--   skin = { entries(theme, ctx) -> { { key, get(), set(v), want } }, refresh(ctx) }  (see UI/Skins.lua)
--          or skin(theme, ctx) for frame styling that can't be reverted without a reload
function Registry:NewAdapter(id, def)
  assert(type(id) == "string" and id ~= "", "adapter id required")
  assert(type(def) == "table", "adapter definition required")
  def.id = id
  def.priority = def.priority or 50
  def.providesParsed = Manifest.ParseCapList(table.concat(def.provides or {}, ","))
  for _, p in ipairs(def.providesParsed) do p.spec = p.spec or "1" end
  def.requiresParsed = Manifest.ParseCapList(table.concat(def.requires or {}, ","))
  self.adapters[id] = def
  return def
end

function Registry:AddProvider(cap, id, impl)
  local p = self.providers[cap]
  if not p then p = { byId = {} } self.providers[cap] = p end
  p.byId[id] = impl
  if not p.primary then p.primary = id end
  self.gen = self.gen + 1
end

function Registry:SetPrimary(cap, id)
  local p = self.providers[cap]
  if p and p.primary ~= id and p.byId[id] then
    p.primary = id
    self.gen = self.gen + 1
  end
end

function Registry:RemoveProvider(cap, id)
  local p = self.providers[cap]
  if not p or not p.byId[id] then return end
  p.byId[id] = nil
  if p.primary == id then p.primary = next(p.byId) end
  if not p.primary then self.providers[cap] = nil end
  self.gen = self.gen + 1
end

function Registry:GetImpl(cap)
  local p = self.providers[cap]
  return p and p.primary and p.byId[p.primary], p and p.primary
end

function Registry:Has(cap)
  return self:GetImpl(cap) ~= nil
end

-- Whether the current provider of cap has method: the proxy answers every name, so this is how a consumer
-- asks about a method the contract does not require.
function Registry:HasMethod(cap, method)
  local impl = self:GetImpl(cap)
  return impl ~= nil and type(impl[method]) == "function"
end

-- Proxy for ctx:Use(cap). Caches bound methods; cache is dropped when providers change.
-- Calls on a missing provider are no-ops (onMissing is told once per method).
function Registry:Proxy(cap, onMissing)
  local cache, cacheGen = {}, -1
  local registry = self
  local proxy = {}
  return setmetatable(proxy, {
    __index = function(_, method)
      if cacheGen ~= registry.gen then
        Util.Wipe(cache)
        cacheGen = registry.gen
      end
      local f = cache[method]
      if f == nil then
        local impl = registry:GetImpl(cap)
        local m = impl and impl[method]
        if type(m) == "function" then
          f = function(_, ...) return m(impl, ...) end
        else
          local told = false
          f = function()
            if not told and onMissing then told = true onMissing(cap, method) end
          end
        end
        cache[method] = f
      end
      return f
    end,
    __newindex = function() error("capability proxies are read-only", 2) end,
  })
end
