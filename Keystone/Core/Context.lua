-- Keystone: per-plugin context (ctx). Everything a plugin registers goes through ctx,
-- so disabling the plugin undoes it: events, messages, timers, jobs, providers, panels, theme bindings.
-- Hooks cannot be removed in WoW; ctx hooks are gated (they do nothing while the plugin is disabled)
-- and are installed only once per (object, method, function), so re-enabling never stacks them.
local _, ns = ...
local Bus, Guard, Registry, Jobs, Telemetry = ns.Bus, ns.Guard, ns.Registry, ns.Jobs, ns.Telemetry

local Context = {}
Context.__index = Context
ns.Context = Context

function Context.New(node)
  local ctx = setmetatable({
    id = node.id,
    title = node.title or node.id,
    node = node,
    active = false,
    timers = {},
    proxies = {},
    provided = {},
    hooked = {},
  }, Context)
  return ctx
end

-- Events & messages ------------------------------------------------------------
function Context:RegisterEvent(event, fn, opts) return Bus:RegisterEvent(self, event, fn, opts) end
function Context:UnregisterEvent(event, fn) Bus:UnregisterEvent(self, event, fn) end
function Context:RegisterUnitEvent(event, units, fn) return Bus:RegisterUnitEvent(self, event, units, fn) end
function Context:Listen(msg, fn) Bus:Listen(self, msg, fn) end
function Context:Unlisten(msg, fn) Bus:Unlisten(self, msg, fn) end
function Context:Send(msg, ...) Bus:Send(msg, ...) end

-- Capabilities -------------------------------------------------------------------
-- ctx:Use(cap) is a proxy to whichever provider is current. It answers the methods cap's contract declares; any
-- other name raises an error in the plugin (Guard reports it). With no provider a declared method does nothing and
-- is logged once. ctx:Has(cap) says whether there is a provider; ctx:HasMethod(cap, method) whether it has a
-- method the contract does not declare, which the plugin then calls on ctx:UseRaw(cap), the provider's own table.
function Context:Use(cap)
  local p = self.proxies[cap]
  if not p then
    local id = self.id
    p = Registry:Proxy(cap, function(c, method)
      Telemetry:Log("WARN", id, ("called %s:%s() but nothing provides %s"):format(c, method, c))
    end)
    self.proxies[cap] = p
  end
  return p
end

function Context:UseRaw(cap) return (Registry:GetImpl(cap)) end
function Context:Has(cap) return Registry:Has(cap) end
function Context:HasMethod(cap, method) return Registry:HasMethod(cap, method) end

function Context:Provide(cap, impl)
  local declared = false
  for _, p in ipairs(self.node.provides or {}) do
    if p.name == cap then declared = true break end
  end
  if not declared then
    error(("'%s' provides %s but does not declare it in X-Keystone-Provides"):format(self.id, cap), 2)
  end
  local ok, missing = Registry:Validate(cap, impl)
  if not ok then
    error(("%s implementation from '%s' is missing: %s"):format(cap, self.id, table.concat(missing, ", ")), 2)
  end
  Registry:AddProvider(cap, self.id, impl)
  local plan = ns.Lifecycle and ns.Lifecycle.plan
  local entry = plan and plan.providers[cap]
  if entry and entry.primary == self.id then Registry:SetPrimary(cap, self.id) end
  self.provided[cap] = true
end

-- Hooks (gated, never stacked) ---------------------------------------------------
-- One real hook per (object, method) per plugin; it calls the functions registered since the last
-- enable. Teardown empties those lists, so fresh closures on every OnEnable never accumulate.
local function hookEntry(self, obj, key)
  local byObj = self.hooked[obj]
  if not byObj then byObj = {} self.hooked[obj] = byObj end
  local e = byObj[key]
  if not e then e = { fns = {} } byObj[key] = e end
  return e
end

local function runHooks(ctx, e, label, ...)
  if not ctx.active then return end
  local fns = e.fns
  for i = 1, #fns do Guard:Call(ctx, label, fns[i], ...) end
end

-- ctx:Hook("GlobalFunction", fn) or ctx:Hook(table, "Method", fn). Post-hook via hooksecurefunc.
function Context:Hook(obj, method, fn)
  if type(obj) == "string" then fn, method, obj = method, obj, _G end
  local e = hookEntry(self, obj, method)
  e.fns[#e.fns + 1] = fn
  if e.installed then return end
  e.installed = true
  local ctx, label = self, "hook " .. method
  if obj == _G then
    hooksecurefunc(method, function(...) runHooks(ctx, e, label, ...) end)
  else
    hooksecurefunc(obj, method, function(...) runHooks(ctx, e, label, ...) end)
  end
end

function Context:HookScript(frame, script, fn)
  local e = hookEntry(self, frame, "script:" .. script)
  e.fns[#e.fns + 1] = fn
  if e.installed then return end
  e.installed = true
  local ctx = self
  frame:HookScript(script, function(...) runHooks(ctx, e, script, ...) end)
end

-- Timers & jobs ----------------------------------------------------------------------
function Context:After(seconds, fn)
  local ctx = self
  local timer
  timer = C_Timer.NewTimer(seconds, function()
    ctx.timers[timer] = nil
    if ctx.active then Guard:Call(ctx, "timer", fn) end
  end)
  self.timers[timer] = true
  return timer
end

function Context:Ticker(seconds, fn, iterations)
  local ctx = self
  local ticker
  local left = iterations
  ticker = C_Timer.NewTicker(seconds, function()
    -- A finite ticker is done after its last call: forget it like a fired After.
    if left then
      left = left - 1
      if left <= 0 then ctx.timers[ticker] = nil end
    end
    if ctx.active then Guard:Call(ctx, "ticker", fn) end
  end, iterations)
  self.timers[ticker] = true
  return ticker
end

function Context:CancelTimer(timer)
  if timer and self.timers[timer] then
    timer:Cancel()
    self.timers[timer] = nil
  end
end

-- Runs fn(job) as a time-sliced job (Core/Jobs.lua): the way to do work that can take longer than a frame's
-- budget, such as scanning the bags or the quest log, building a long list or parsing an import string. fn calls
-- job:Check() between items, never inside pcall; job:SetProgress(p, text) reports progress. opts: label,
-- onProgress(job, p, text), onDone(job). Returns the job (job:Cancel()); disabling the plugin cancels its jobs.
function Context:Job(fn, opts) return Jobs:Start(self, fn, opts) end

function Context:Secure(fn) return Guard:Secure(self, fn) end

-- Settings, storage, logging ---------------------------------------------------------
function Context:Get(key) return ns.Settings:Get(self.id, key) end
function Context:Set(key, value) return ns.Settings:Set(self.id, key, value) end

-- What is stored for one of this plugin's settings (profile scope), with no default filled in: nil means the
-- player never set it, or reset it. For settings that mean something else when unset, like a frame's own size
-- falling back to its kind's. Read-only: writes go through ctx:Set.
function Context:GetStored(key) return ns.Storage:SettingsStore(self.id, "profile")[key] end

-- A copy of this plugin's stored settings (profile scope), key -> value; with prefix, only the keys starting with
-- it. To count, list or snapshot what the player has set; changing the copy changes nothing.
function Context:CopyStored(prefix)
  local out = {}
  for k, v in pairs(ns.Storage:SettingsStore(self.id, "profile")) do
    if not prefix or (type(k) == "string" and k:sub(1, #prefix) == prefix) then out[k] = v end
  end
  return out
end

function Context:Log(level, ...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
  Telemetry:Log(level, self.id, table.concat(parts, " "))
end

-- UI ------------------------------------------------------------------------------------
function Context:UI() return ns.Widgets end
function Context:Theme() return ns.Theme end
function Context:Panel(id, spec) return ns.Layout:CreatePanel(self, id, spec) end
function Context:Themed(frame, fn) return ns.Theme:Bind(self, frame, fn) end
function Context:SetPanelVisibility(id, visibility, fade) return ns.Layout:SetVisibility(id, visibility, fade) end
-- Gives a panel the visibility rules and idle fade in this plugin's settings: the rule text under opts.visibility
-- and the idle opacity under opts.idleAlpha (keys; default "visibility" and "idleAlpha", the K.Options.Visibility
-- and K.Options.IdleOpacity presets' keys), fading after 4 seconds. opts.rules, when given, is used in place of
-- the stored rule text (a panel the plugin hides or shows for a reason of its own). A plugin with no idle opacity
-- setting leaves the panel's fade as it is. Call it on enable and whenever either setting changes; returns what
-- ctx:SetPanelVisibility returns.
function Context:ApplyPanelVisibility(id, opts)
  opts = opts or {}
  local idle = self:Get(opts.idleAlpha or "idleAlpha")
  local fade = idle ~= nil and { idleAlpha = idle, delay = 4 } or nil
  return self:SetPanelVisibility(id, opts.rules or self:Get(opts.visibility or "visibility"), fade)
end
function Context:WakePanel(id) ns.Layout:Wake(id) end
function Context:SetPanelHidden(id, hidden) ns.Layout:SetHidden(id, hidden) end
function Context:SetPanelDefault(id, default) ns.Layout:SetDefault(id, default) end
function Context:RefitPanel(id) ns.Layout:Refit(id) end
function Context:SetPanelSpan(id, edge) ns.Layout:SetSpan(id, edge) end
function Context:EmbedPanel(id, host) return ns.Layout:Embed(id, host) end
function Context:ReleasePanel(id) ns.Layout:Release(id) end
-- The frame of a panel this plugin made with ctx:Panel; nil if it isn't made yet or is another plugin's.
function Context:PanelFrame(id)
  local p = ns.Layout.panels[id]
  return p and p.ctx == self and p.frame or nil
end
-- Whether Keystone's mover is on (the player is placing panels).
function Context:InMoverMode() return ns.Layout.moving end
-- Turns the mover on, as the settings window's button does; in combat the player is told it has to wait.
function Context:OpenMover()
  if not ns.Layout.moving then ns.Layout:SetMoverMode(true) end
end
-- Opens Keystone's settings window on this plugin's page, or turns the open window to it.
function Context:OpenSettings()
  local M = ns.Manager
  M.selected = self.id
  M:Create()
  if not M.frame:IsShown() then M:Toggle("plugins") else M:ShowTab("plugins") end
end
-- A page of this plugin's options with these keys, in this order (hidden ones included, unknown keys skipped),
-- drawn in parent: the settings for one element, in the plugin's own frame. Returns the same page object the
-- settings window uses (Show, Hide, Refresh, GetHeight); the caller keeps and reuses it.
function Context:OptionList(parent, keys)
  local opts = {}
  for _, key in ipairs(keys) do
    local o = ns.Settings:Find(self.id, key)
    if o then opts[#opts + 1] = o end
  end
  return ns.OptionsGen:List(parent, self.id, opts)
end
function Context:Feedback(kind, opts) return ns.Feedback:Fire(kind, opts or {}, self) end
-- A tooltip builder for owner (UI/Tooltip.lua). Drawn only when the plugin's "showTooltip" setting is on (or
-- it has none), or while Shift is held.
function Context:Tooltip(owner, opts)
  opts = opts or {}
  if opts.suppressed == nil then opts.suppressed = self:Get("showTooltip") == false end
  return ns.Tooltip:New(owner, opts)
end
function Context:HideTooltip(owner) ns.Tooltip.Hide(owner) end

-- Teardown (called by Lifecycle on disable) ------------------------------------------------
function Context:Teardown()
  self.active = false
  Bus:UnregisterAll(self)
  for timer in pairs(self.timers) do timer:Cancel() end
  self.timers = {}
  Jobs:CancelAll(self)
  Guard:DropQueued(self)
  for cap in pairs(self.provided) do Registry:RemoveProvider(cap, self.id) end
  self.provided = {}
  for _, byObj in pairs(self.hooked) do
    for _, e in pairs(byObj) do
      for i = #e.fns, 1, -1 do e.fns[i] = nil end
    end
  end
  if ns.Theme then ns.Theme:Unbind(self) end
  if ns.Layout then ns.Layout:HideOwned(self) end
end

-- Resource counts for the leak test. jobs leaves out cancelled jobs (the scheduler drops them on its next
-- frame); panelsShown counts this plugin's panels on screen; secureQueued its work waiting for combat to end.
function Context:Counts()
  local timers = 0
  for _ in pairs(self.timers) do timers = timers + 1 end
  local provided = 0
  for _ in pairs(self.provided) do provided = provided + 1 end
  local hooks, installed = 0, 0
  for _, byObj in pairs(self.hooked) do
    for _, e in pairs(byObj) do
      hooks = hooks + #e.fns
      if e.installed then installed = installed + 1 end
    end
  end
  local panelsShown = 0
  for _, p in pairs(ns.Layout and ns.Layout.panels or {}) do
    if p.ctx == self and p.frame:IsShown() then panelsShown = panelsShown + 1 end
  end
  local secureQueued = 0
  for _, item in ipairs(Guard.queue) do
    if item.owner == self then secureQueued = secureQueued + 1 end
  end
  return {
    listeners = Bus:Count(self),
    timers = timers,
    provided = provided,
    hooks = hooks,
    hooksInstalled = installed,
    themed = ns.Theme and ns.Theme:CountBindings(self) or 0,
    jobs = Jobs:Count(self),
    panelsShown = panelsShown,
    secureQueued = secureQueued,
  }
end
