-- Keystone: lifecycle orchestration.
-- discover -> resolve -> load -> initialize -> enable <-> disable, plus reload plans for third-party addons.
local _, ns = ...
local Util, Compat, Manifest, Registry, Resolver = ns.Util, ns.Compat, ns.Manifest, ns.Registry, ns.Resolver
local Storage, Telemetry, Guard, Bus, Context, Semver = ns.Storage, ns.Telemetry, ns.Guard, ns.Bus, ns.Context, ns.Semver

local L = {
  addons = {},        -- scan results
  addonByName = {},
  nodes = {},         -- current node list (input to the resolver)
  nodeById = {},
  plan = nil,
  contexts = {},      -- id -> ctx
  active = {},        -- id -> true while enabled
  activeOrder = {},
  failed = {},        -- id -> reason (load/init failures this session)
  faulted = {},       -- id -> reason (error budget exceeded this session)
  virtual = {},       -- id -> node (dev/test plugins without an addon folder)
  safeMode = false,
}
ns.Lifecycle = L

-- Discovery ------------------------------------------------------------------------------
function L:Discover()
  self.addons = Manifest.Scan(Compat)
  self.addonByName = {}
  for _, a in ipairs(self.addons) do self.addonByName[a.name] = a end
end

function L:RefreshAddonStates()
  local player = Compat.PlayerName()
  for _, a in ipairs(self.addons) do
    a.loaded = Compat.IsAddOnLoaded(a.name) and true or false
    a.enabled = (Compat.GetAddOnEnableState(a.name, player) or 0) > 0
  end
end

-- Adapter bundles (X-Keystone-Role: adapters) are loaded before resolving so their adapters exist.
function L:LoadAdapterBundles()
  for _, a in ipairs(self.addons) do
    local m = a.manifest
    if m and m.role == "adapters" and a.enabled and not a.loaded then
      local ok, reason = Compat.LoadAddOn(a.name)
      a.loaded = ok and true or false
      if not ok then
        Telemetry:Log("WARN", "core", "Adapter bundle " .. a.name .. " failed to load: " .. tostring(reason))
      end
    end
  end
end

local function reasonText(reason)
  if not reason then return nil end
  local text = _G["ADDON_" .. reason]
  return text or reason
end

function L:BuildNodes()
  local nodes, policy = {}, Storage.profile
  for _, a in ipairs(self.addons) do
    local m = a.manifest
    if m and m.role == "plugin" then
      local n = {
        id = m.id, kind = "plugin", addon = a.name, title = a.title, version = m.version, api = m.api,
        provides = m.provides, requires = m.requires, optional = m.optional, conflicts = m.conflicts,
        priority = m.priority, category = m.category,
        manifestErrors = m.errors,
      }
      n.enabled = policy.plugins[n.id] ~= false
      if not a.enabled then
        n.available, n.unavailableReason = false, "AddOn is turned off in the AddOns list"
      elseif not a.available then
        n.available, n.unavailableState = false, "failed"
        n.unavailableReason = "Cannot load: " .. (reasonText(a.reason) or "unknown reason")
      end
      nodes[#nodes + 1] = n
    end
  end
  for _, v in pairs(self.virtual) do
    local n = Util.DeepCopy(v) -- fresh copy: failure marks below must not stick to the stored definition
    n.enabled = policy.plugins[n.id] ~= false
    nodes[#nodes + 1] = n
  end
  for _, id in ipairs(Util.SortedKeys(Registry.adapters)) do
    local def = Registry.adapters[id]
    local n = {
      id = id, kind = "adapter", title = def.title or id, version = def.version or "1.0.0",
      provides = def.providesParsed, requires = def.requiresParsed, priority = def.priority,
      conflicts = {}, category = "Adapters",
    }
    n.enabled = policy.plugins[id] ~= false
    if def.target then
      local tgt = self.addonByName[def.target]
      n.target = {
        addon = def.target, installed = tgt ~= nil,
        loaded = tgt and Compat.IsAddOnLoaded(def.target) and true or false,
        enabled = tgt and tgt.enabled, version = tgt and tgt.version,
      }
      if not n.target.installed then
        n.available, n.unavailableReason = false, def.target .. " is not installed"
      elseif not n.target.loaded then
        n.available, n.unavailableReason = false, def.target .. " is not loaded" .. (tgt.enabled and "" or " (turned off)")
      elseif def.versions and not Semver.Satisfies(n.target.version, def.versions) then
        n.available, n.unavailableState = false, "blocked"
        n.unavailableReason = ("%s %s is outside the supported range %s"):format(def.target, tostring(n.target.version), def.versions)
      end
    end
    if n.available ~= false and def.detect then
      local ok, res = pcall(def.detect)
      if not ok or not res then
        n.available, n.unavailableState = false, ok and "inactive" or "failed"
        n.unavailableReason = ok and "Detection found no usable API" or ("Detection error: " .. tostring(res))
      end
    end
    nodes[#nodes + 1] = n
  end
  for _, n in ipairs(nodes) do
    if self.faulted[n.id] then
      n.available, n.unavailableState, n.unavailableReason = false, "errored", self.faulted[n.id]
    elseif self.failed[n.id] then
      n.available, n.unavailableState, n.unavailableReason = false, "failed", self.failed[n.id]
    end
  end
  self.nodes = nodes
  self.nodeById = {}
  for _, n in ipairs(nodes) do self.nodeById[n.id] = n end
  return nodes
end

-- Resolve ---------------------------------------------------------------------------------
function L:Resolve()
  local loaded, enabled = {}, {}
  for _, a in ipairs(self.addons) do
    if a.loaded then loaded[a.name] = true end
    if a.enabled then enabled[a.name] = true end
  end
  local plan = Resolver.Resolve({
    nodes = self.nodes, pins = Storage.profile.pins, contracts = Registry.contracts,
    coreVersion = ns.API_VERSION, safeMode = self.safeMode,
    loadedAddons = loaded, enabledAddons = enabled, knownConflicts = ns.KnownConflicts,
  })
  self.resolvedContracts = Registry.contractGen
  -- Third-party addon policy for this profile -> reload actions.
  for _, name in ipairs(Util.SortedKeys(Storage.profile.thirdParty)) do
    local want = Storage.profile.thirdParty[name]
    local a = self.addonByName[name]
    if a and a.enabled ~= want then
      local dup = false
      for _, r in ipairs(plan.reloadActions) do if r.addon == name then dup = true break end end
      if not dup then
        plan.reloadActions[#plan.reloadActions + 1] = {
          op = want and "enable" or "disable", addon = name, reason = "Third-party setting in profile " .. Storage.profileName,
        }
      end
    end
  end
  self.plan = plan
  Telemetry:SetPlan(plan)
  return plan
end

-- Enable / disable ---------------------------------------------------------------------------
function L:Fingerprint(id)
  local deps = self.plan and self.plan.deps[id] or {}
  return table.concat(deps, ",")
end

function L:MarkFailed(id, reason)
  self.failed[id] = reason
  self.needsRebuild = true
  Telemetry:Log("ERROR", id, reason)
  return false
end

-- First line of the error Guard just recorded, so the failure reason (and /ks explain) says what broke.
local function lastErrorLine()
  local err = Guard.lastError
  return (err and err.msg or "?"):match("[^\n]*")
end

-- OnDisable (plugin) or deactivate (adapter), protected. ctx.disabling tells Guard:Secure that work queued
-- from here is cleanup to keep through teardown.
local function runOnDisable(ctx)
  ctx.disabling = true
  if ctx.plugin and ctx.plugin.OnDisable then
    Guard:Try(ctx, "OnDisable", ctx.plugin.OnDisable, ctx.plugin, ctx)
  elseif ctx.def and ctx.def.deactivate then
    Guard:Try(ctx, "deactivate", ctx.def.deactivate, ctx)
  end
  ctx.disabling = nil
end

-- Undoes a node that got partway through enabling: its own OnDisable/deactivate first (what it did outside ctx,
-- such as registrations on capabilities), then everything it registered through ctx.
local function failEnable(self, ctx, id, reason)
  runOnDisable(ctx)
  ctx:Teardown()
  return self:MarkFailed(id, reason)
end

-- The first capability the node declares, has a contract for, and did not hand over; nil when it provided them
-- all. Dependents are wired to this node by the plan and would otherwise call into nothing. A capability with no
-- contract (unit.frames) is a label: the resolver orders and conflicts by it, and with no methods to hold an
-- implementation to, the host does not ask for one.
local function unprovided(node, ctx)
  for _, p in ipairs(node.provides or {}) do
    if Registry.contracts[p.name] and not ctx.provided[p.name] then return p.name .. "@" .. (p.spec or "1") end
  end
end

function L:EnableNode(id)
  local node = self.nodeById[id]
  if not node or self.active[id] then return true end
  local ctx = self.contexts[id]
  if not ctx then
    ctx = Context.New(node)
    self.contexts[id] = ctx
  end
  ctx.node = node
  ctx.deps = self.plan.deps[id] or {}

  if node.kind == "adapter" then
    local def = Registry.adapters[id]
    ctx.def = def
    ctx.active = true
    local impls = {}
    if def.activate then
      local ok, res = Guard:Try(ctx, "activate", def.activate, ctx)
      -- Like a failed OnEnable: deactivate undoes what activate did before the throw (hooks on the target addon,
      -- modifiers). The adapters' deactivate functions only clear what is there, so a half-done activate is safe.
      if not ok then return failEnable(self, ctx, id, "activate() raised an error: " .. lastErrorLine()) end
      impls = res or {}
    end
    for _, p in ipairs(node.provides or {}) do
      local impl = impls[p.name]
      if impl then
        local ok, err = pcall(ctx.Provide, ctx, p.name, impl)
        if not ok then return failEnable(self, ctx, id, tostring(err)) end
      end
    end
    local missing = unprovided(node, ctx)
    if missing then
      return failEnable(self, ctx, id, ("adapter %s declares %s but activate() returned no implementation of it"):format(id, missing))
    end
    self:ApplyAdapterFeatures(id)
    if def.skin then
      if Storage.profile.skins[id] ~= false then
        ctx:Themed(nil, function(theme) ns.Skins:Run(ctx, def.skin, theme) end)
      else
        ns.Skins:Revert(ctx, def.skin) -- skin was switched off (possibly on another profile or session)
      end
    end
  else
    local plugin = Registry.plugins[id]
    if not plugin and node.addon then
      if not Compat.IsAddOnLoaded(node.addon) then
        local ok, reason = Compat.LoadAddOn(node.addon)
        if not ok then return self:MarkFailed(id, "LoadAddOn failed: " .. (reasonText(reason) or "?")) end
      end
      plugin = Registry.plugins[id]
      if self:ContractsChanged() then return false end
    end
    if not plugin then
      return self:MarkFailed(id, ("%s did not call K:NewPlugin(%q)"):format(node.addon or "?", id))
    end
    ctx.plugin = plugin
    plugin.ctx = ctx
    ctx.title = plugin.title or node.title or id
    if not ctx.initialized then
      ns.Settings:SanitizeStored(id)
      ctx.db = Storage:PluginData(id, plugin.defaults)
      ctx.char = Storage:CharData(id, plugin.charDefaults)
      ctx.global = Storage:GlobalData(id, plugin.globalDefaults)
      if plugin.OnInitialize then
        local ok = Guard:Try(ctx, "OnInitialize", plugin.OnInitialize, plugin, ctx)
        -- No OnDisable here: it undoes OnEnable, which never ran, and may expect state OnEnable builds. What
        -- OnInitialize registered through ctx goes with the teardown; it should register nothing else.
        if not ok then ctx:Teardown() return self:MarkFailed(id, "OnInitialize raised an error: " .. lastErrorLine()) end
      end
      ctx.initialized = true
    end
    ctx.active = true
    if plugin.OnEnable then
      local ok = Guard:Try(ctx, "OnEnable", plugin.OnEnable, plugin, ctx)
      -- Registrations made on capabilities before the throw are not ctx-owned; OnDisable undoes them.
      if not ok then return failEnable(self, ctx, id, "OnEnable raised an error: " .. lastErrorLine()) end
    end
    local missing = unprovided(node, ctx)
    if missing then
      return failEnable(self, ctx, id, ("plugin %s declares %s in X-Keystone-Provides but did not ctx:Provide it in OnEnable"):format(id, missing))
    end
  end
  self.active[id] = true
  ctx.fingerprint = self:Fingerprint(id)
  Bus:Send("KS_NODE_STATE", id, "enabled")
  return true
end

function L:DisableNode(id, why)
  local ctx = self.contexts[id]
  if not self.active[id] or not ctx then self.active[id] = nil return end
  -- Dependents first.
  for otherId in pairs(self.active) do
    local octx = self.contexts[otherId]
    if otherId ~= id and octx and octx.deps and Util.IndexOf(octx.deps, id) then
      self:DisableNode(otherId, "dependency " .. id .. " stopped")
    end
  end
  runOnDisable(ctx)
  -- The target addon keeps running without its adapter: hand its settings back.
  if ctx.def and ctx.def.skin then ns.Skins:Revert(ctx, ctx.def.skin) end
  ctx:Teardown()
  self.active[id] = nil
  Bus:Send("KS_NODE_STATE", id, "disabled", why)
end

-- Whether a contract was defined since the plan was resolved (an addon that just loaded called K:DefineContract).
-- Who runs may change with it (an exclusive capability gets one provider), so nothing more is enabled in this pass
-- and the next one resolves again with the contract.
function L:ContractsChanged()
  if Registry.contractGen == self.resolvedContracts then return false end
  self.needsRebuild = true
  return true
end

-- Bring the running set in line with the current plan.
function L:Apply()
  local plan = self.plan
  for i = #self.activeOrder, 1, -1 do
    local id = self.activeOrder[i]
    local st = plan.nodes[id]
    local ctx = self.contexts[id]
    if self.active[id] and (not st or st.state ~= "active" or (ctx and ctx.fingerprint ~= self:Fingerprint(id))) then
      self:DisableNode(id, "plan changed")
    end
  end
  -- A node whose provider failed (or was skipped) in this pass waits: MarkFailed asks for another pass,
  -- which re-resolves without the failed provider, instead of the dependent failing and staying failed. After a
  -- new contract every node waits for the next pass (ContractsChanged).
  local skipped = {}
  for _, id in ipairs(plan.order) do
    if not self.active[id] then
      local wait = self:ContractsChanged()
      for _, dep in ipairs(plan.deps[id] or {}) do
        if skipped[dep] then wait = true break end
      end
      if wait or not self:EnableNode(id) then skipped[id] = true end
    end
  end
  for cap, entry in pairs(plan.providers) do Registry:SetPrimary(cap, entry.primary) end
  self.activeOrder = {}
  for _, id in ipairs(plan.order) do
    if self.active[id] then self.activeOrder[#self.activeOrder + 1] = id end
  end
end

-- A pass that failed a node or met a new contract asks for another. Each such pass settles a failure or a contract
-- for the session, so the passes run out; the cap is a guard.
function L:Rebuild()
  for _ = 1, 20 do
    self.needsRebuild = false
    self:RefreshAddonStates()
    self:BuildNodes()
    self:Resolve()
    self:Apply()
    if not self.needsRebuild then break end
  end
  Bus:Send("KS_PLAN_CHANGED", self.plan)
end

-- Public operations ------------------------------------------------------------------------------
function L:SetEnabled(id, on)
  if not self.nodeById[id] then return false, "unknown id " .. tostring(id) end
  if on then Storage.profile.plugins[id] = nil else Storage.profile.plugins[id] = false end
  if on then self.failed[id], self.faulted[id] = nil, nil end
  self:Rebuild()
  return true
end

function L:Pin(cap, id)
  Storage.profile.pins[cap] = id
  self:Rebuild()
end

-- Deferred one frame: Fault can be reached from inside a dispatch or an Apply.
function L:Fault(id, reason)
  if self.faulted[id] then return end
  self.faulted[id] = reason
  C_Timer.After(0, function()
    self:DisableNode(id, "errored")
    self:Rebuild()
  end)
end

function L:SetThirdParty(addon, want)
  local a = self.addonByName[addon]
  if not a then return false end
  if want == nil or want == a.enabled then
    Storage.profile.thirdParty[addon] = nil
  else
    Storage.profile.thirdParty[addon] = want
  end
  self:Rebuild()
  return true
end

function L:DiscardReloadPlan()
  Util.Wipe(Storage.profile.thirdParty)
  for cap, id in pairs(Storage.profile.pins) do
    local st = self.plan and self.plan.nodes[id]
    if st and st.state == "reload" then Storage.profile.pins[cap] = nil end
  end
  self:Rebuild()
end

-- Applies addon enable/disable for this character, then reloads. Must run from a user action.
function L:ApplyReload(actions)
  actions = actions or (self.plan and self.plan.reloadActions) or {}
  local player = Compat.PlayerName()
  for _, a in ipairs(actions) do
    if a.op == "enable" then Compat.EnableAddOn(a.addon, player) else Compat.DisableAddOn(a.addon, player) end
    if Storage.profile.thirdParty[a.addon] ~= nil then Storage.profile.thirdParty[a.addon] = nil end
  end
  ReloadUI()
end

function L:ApplyAdapterFeatures(id)
  local def = Registry.adapters[id]
  local saved = Storage.profile.adapterFeatures[id]
  if not def or not saved then return end
  local features = self:GetFeatures(id)
  for key, value in pairs(saved) do
    local f = features[key]
    if f and f.set then Guard:Try(self.contexts[id], "feature " .. key, f.set, value) end
  end
end

function L:GetFeatures(id)
  local def = Registry.adapters[id]
  if not def or not def.features then return {} end
  if type(def.features) == "function" then
    local ok, res = pcall(def.features)
    return ok and type(res) == "table" and res or {}
  end
  return def.features
end

function L:SetFeature(id, key, value)
  local f = self:GetFeatures(id)[key]
  if not f or not self.active[id] then return false end
  Storage.profile.adapterFeatures[id] = Storage.profile.adapterFeatures[id] or {}
  Storage.profile.adapterFeatures[id][key] = value
  return Guard:Try(self.contexts[id], "feature " .. key, f.set, value)
end

-- Dev/test: a plugin defined in Lua only (no addon folder).
function L:AddVirtual(manifest)
  local n = Util.DeepCopy(manifest)
  n.kind = "plugin"
  n.provides, n.requires, n.optional, n.conflicts = n.provides or {}, n.requires or {}, n.optional or {}, n.conflicts or {}
  self.virtual[n.id] = n
end

function L:RemoveVirtual(id)
  self:DisableNode(id, "removed")
  self.virtual[id] = nil
  self:Rebuild()
end

-- Explain ---------------------------------------------------------------------------------------
function L:Explain(id)
  local node, st = self.nodeById[id], self.plan and self.plan.nodes[id]
  if not node or not st then return { "Unknown id: " .. tostring(id) } end
  local out = {}
  out[#out + 1] = ("%s  %s  v%s"):format(id, st.state:upper(), tostring(node.version))
  if st.reason then out[#out + 1] = "  " .. st.reason end
  if node.target then
    out[#out + 1] = ("  wraps %s %s"):format(node.target.addon, tostring(node.target.version or ""))
  end
  for _, p in ipairs(node.provides or {}) do
    local entry = self.plan.providers[p.name]
    local role = entry and (entry.primary == id and "selected" or "available") or "not active"
    out[#out + 1] = ("  provides %s@%s  (%s)"):format(p.name, p.spec or "1", role)
  end
  -- The provider a requirement is wired to, by title.
  local function providerOf(cap)
    local entry = self.plan.providers[cap]
    if not entry then return "none" end
    local p = self.nodeById[entry.primary]
    return p and p.title or entry.primary
  end
  for _, r in ipairs(node.requires or {}) do
    out[#out + 1] = ("  requires %s%s  -> %s"):format(r.name, r.spec and ("@" .. r.spec) or "", providerOf(r.name))
  end
  for _, r in ipairs(node.optional or {}) do
    out[#out + 1] = ("  optional %s  -> %s"):format(r.name, providerOf(r.name))
  end
  if st.fix then out[#out + 1] = "  fix: " .. st.fix end
  return out
end

-- Boot --------------------------------------------------------------------------------------------
function L:Boot()
  self.safeMode = Storage.db.safeModeNext and true or false
  Storage.db.safeModeNext = nil
  self:Discover()
  Telemetry:Mark("discover")
  self:LoadAdapterBundles()
  Telemetry:Mark("adapter bundles")
  self:Rebuild()
  Telemetry:Mark("resolve + enable")
  -- Re-resolve when an adapter's target addon loads later (load-on-demand third-party addons).
  local targets = {}
  for _, def in pairs(Registry.adapters) do if def.target then targets[def.target] = true end end
  Bus:RegisterEvent(nil, "ADDON_LOADED", function(_, name)
    if targets[name] then
      for _, a in ipairs(self.addons) do if a.name == name then a.loaded = true end end
      self:Rebuild()
    end
  end)
end

function L:Counts()
  local c = { active = 0, total = 0, problems = 0 }
  for _, n in ipairs(self.nodes) do
    c.total = c.total + 1
    local st = self.plan and self.plan.nodes[n.id]
    if self.active[n.id] then c.active = c.active + 1 end
    if st and (st.state == "blocked" or st.state == "failed" or st.state == "errored") then c.problems = c.problems + 1 end
  end
  return c
end
