-- Keystone: contracts, plugin objects, adapter definitions and capability providers.
local _, ns = ...
local Util, Manifest = ns.Util, ns.Manifest
local Registry = {
  contracts = {},   -- name -> { name, exclusive, methods = { names }, declared = { name -> true }, description, builtin }
  plugins = {},     -- id -> plugin object (Lua side, created by K:NewPlugin)
  adapters = {},    -- id -> adapter definition
  providers = {},   -- cap -> { primary = id, byId = { id -> impl } }
  gen = 0,          -- bumped whenever a provider or a contract changes (invalidates proxy caches)
  contractGen = 0,  -- bumped whenever a contract is defined or changed (Lifecycle resolves again)
}
ns.Registry = Registry

local type, ipairs, pairs, tostring, setmetatable, next = type, ipairs, pairs, tostring, setmetatable, next

local CONTRACT_FIELDS = { exclusive = "boolean", methods = "table", description = "string" }

-- What is wrong with a contract definition, or nil when it is valid. The name is a capability name as a TOC
-- writes it ("map.pins"); fields: exclusive (one provider runs), methods (the names every provider must have and
-- the only ones ctx:Use answers), description (shown on the capability's page).
function Registry.CheckContract(name, def)
  if type(name) ~= "string" or not name:match("^[%w%._%-]+$") then
    return "contract name must be a capability name such as \"map.pins\", got " .. tostring(name)
  end
  if type(def) ~= "table" then return "contract " .. name .. " needs a definition table" end
  for k, v in pairs(def) do
    local want = CONTRACT_FIELDS[k]
    if not want then
      return ("contract %s: unknown field '%s' (fields: exclusive, methods, description)"):format(name, tostring(k))
    end
    if type(v) ~= want then return ("contract %s: %s must be a %s"):format(name, k, want) end
  end
  local methods, seen = def.methods or {}, {}
  if Util.Count(methods) ~= #methods then return "contract " .. name .. ": methods must be a list of names" end
  for _, m in ipairs(methods) do
    if type(m) ~= "string" or not m:match("^[%a_][%w_]*$") then
      return ("contract %s: method name %s is not a Lua name"):format(name, tostring(m))
    end
    if seen[m] then return ("contract %s: method %s is listed twice"):format(name, m) end
    seen[m] = true
  end
end

local function sameContract(a, b)
  if a.exclusive ~= b.exclusive or a.description ~= b.description or #a.methods ~= #b.methods then return false end
  for m in pairs(b.declared) do if not a.declared[m] then return false end end
  return true
end

-- Defines a contract from a copy of def. Returns the contract, or nil and what is wrong. builtin marks the core's
-- own (Compat/Contracts.lua): nothing else may replace one. Defining a contract again with the same definition
-- returns the one there (every provider of a capability may define its contract); a different definition is
-- refused.
function Registry:DefineContract(name, def, builtin)
  local problem = Registry.CheckContract(name, def)
  if problem then return nil, problem end
  local c = { name = name, exclusive = def.exclusive == true, methods = {}, declared = {}, description = def.description }
  for i, m in ipairs(def.methods or {}) do
    c.methods[i] = m
    c.declared[m] = true
  end
  local old = self.contracts[name]
  if old then
    if old.builtin then return nil, "contract " .. name .. " is built into Keystone and can't be redefined" end
    if sameContract(old, c) then return old end
    if not builtin then return nil, "contract " .. name .. " is already defined differently" end
  end
  c.builtin = builtin and true or nil
  self.contracts[name] = c
  self.contractGen = self.contractGen + 1
  self.gen = self.gen + 1
  return c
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
  p = { id = id }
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

-- The primary (the provider ctx:Use reaches) is chosen only by the plan: Lifecycle names it with SetPrimary after
-- each resolve, and ctx:Provide when the plan already names this provider. A provider that leaves takes the primary
-- with it until the next plan names another. Every change sends KS_PROVIDER_CHANGED(cap, id or nil).
local function primaryChanged(self, cap, id)
  self.gen = self.gen + 1
  if ns.Bus then ns.Bus:Send("KS_PROVIDER_CHANGED", cap, id) end
end

function Registry:AddProvider(cap, id, impl)
  local p = self.providers[cap]
  if not p then p = { byId = {} } self.providers[cap] = p end
  p.byId[id] = impl
  self.gen = self.gen + 1
end

-- Makes id the provider of cap, as the plan chose it; an id that hasn't provided cap leaves it with none.
function Registry:SetPrimary(cap, id)
  local p = self.providers[cap]
  if not p then return end
  local want = id ~= nil and p.byId[id] ~= nil and id or nil
  if p.primary == want then return end
  p.primary = want
  primaryChanged(self, cap, want)
end

function Registry:RemoveProvider(cap, id)
  local p = self.providers[cap]
  if not p or not p.byId[id] then return end
  p.byId[id] = nil
  local was = p.primary
  if was == id then p.primary = nil end
  if next(p.byId) == nil then self.providers[cap] = nil end
  self.gen = self.gen + 1
  if was == id then primaryChanged(self, cap, nil) end
end

function Registry:GetImpl(cap)
  local p = self.providers[cap]
  return p and p.primary and p.byId[p.primary], p and p.primary
end

function Registry:Has(cap)
  return self:GetImpl(cap) ~= nil
end

-- Whether the current provider of cap has method, for a method its contract does not declare: such a method is
-- called on ctx:UseRaw(cap), as the proxy answers only the declared ones.
function Registry:HasMethod(cap, method)
  local impl = self:GetImpl(cap)
  return impl ~= nil and type(impl[method]) == "function"
end

-- Proxy for ctx:Use(cap). It answers only the methods cap's contract declares, bound to the current provider and
-- cached until a provider or contract changes. Any other name, or a capability with no contract, raises an error
-- in the caller, which Guard reports against its plugin. A declared method with no provider behind it does
-- nothing (onMissing is told once per method).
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
      if f then return f end
      local c = registry.contracts[cap]
      if not c then
        error(("%s has no contract, so its proxy has no %s; use ctx:UseRaw"):format(cap, tostring(method)), 2)
      end
      if not c.declared[method] then
        error(("%s is not a method of the %s contract; ask ctx:HasMethod and call it on ctx:UseRaw"):format(tostring(method), cap), 2)
      end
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
      return f
    end,
    __newindex = function() error("capability proxies are read-only", 2) end,
  })
end
