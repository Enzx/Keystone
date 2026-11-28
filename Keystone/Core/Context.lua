-- Keystone: per-plugin context (ctx). Everything a plugin registers goes through ctx,
-- so disabling the plugin undoes it: events, messages, timers, jobs, providers, panels, theme bindings.
-- Hooks cannot be removed in WoW; ctx hooks are gated (they do nothing while the plugin is disabled)
-- and are installed only once per (object, method, function), so re-enabling never stacks them.
-- ctx.id is the plugin's id, stable for the session (the TOC's X-Keystone-Id). One failure convention for every
-- method that can refuse: nil or false, then the reason (a sentence the caller may show or log).
-- docs/ARCHITECTURE.md §3.8 is the reference for every method.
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

-- Whether the plugin is running now (between a successful enable and its disable).
function Context:IsActive() return self.active == true end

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
-- Checks a value for one of this plugin's settings without storing it: ok and the value as it would be stored
-- (normalized), or false and why not. For values a plugin keeps elsewhere, such as a layout's own values.
function Context:CheckSetting(key, value)
  local opt = ns.Settings:Find(self.id, key)
  if not opt then return false, "unknown setting " .. tostring(key) end
  return ns.Settings:Check(opt, value, self.id)
end

-- The scope a setting is stored in: its option's (profile, character or global); profile for a key no option has.
local SCOPES = { "profile", "character", "global" }
local function scopeOf(ctx, key)
  local opt = ns.Settings and ns.Settings:Find(ctx.id, key)
  return opt and opt.scope or "profile"
end

-- What is stored for one of this plugin's settings (in its option's scope), with no default filled in: nil means
-- the player never set it, or reset it. For settings that mean something else when unset, like a frame's own size
-- falling back to its kind's. Read-only: writes go through ctx:Set.
function Context:GetStored(key) return ns.Storage:SettingsStore(self.id, scopeOf(self, key))[key] end

-- A copy of this plugin's stored settings, key -> value, each from its option's scope (a key no option has: the
-- profile's); with prefix, only the keys starting with it. To count, list or snapshot what the player has set;
-- changing the copy changes nothing.
function Context:CopyStored(prefix)
  local out = {}
  for _, scope in ipairs(SCOPES) do
    for k, v in pairs(ns.Storage:SettingsStore(self.id, scope)) do
      if (not prefix or (type(k) == "string" and k:sub(1, #prefix) == prefix)) and scopeOf(self, k) == scope then
        out[k] = v
      end
    end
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

-- Every method that changes a panel checks first that the panel is this plugin's: it returns nil and the reason
-- ("no panel <id>", "<id> is not this plugin's panel") instead of touching another plugin's. On success it returns
-- what the layout answers, or true.
local function owned(ctx, id)
  local p = ns.Layout.panels[id]
  if not p then return nil, "no panel " .. tostring(id) end
  if p.ctx ~= ctx then return nil, tostring(id) .. " is not this plugin's panel" end
  return p
end
local function done(v, ...)
  if v == nil then return true end
  return v, ...
end

function Context:SetPanelVisibility(id, visibility, fade)
  local p, why = owned(self, id)
  if not p then return nil, why end
  return ns.Layout:SetVisibility(id, visibility, fade)
end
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
function Context:WakePanel(id)
  local p, why = owned(self, id)
  if not p then return nil, why end
  return done(ns.Layout:Wake(id))
end
function Context:SetPanelHidden(id, hidden)
  local p, why = owned(self, id)
  if not p then return nil, why end
  return done(ns.Layout:SetHidden(id, hidden))
end
function Context:SetPanelDefault(id, default)
  local p, why = owned(self, id)
  if not p then return nil, why end
  return done(ns.Layout:SetDefault(id, default))
end
function Context:RefitPanel(id)
  local p, why = owned(self, id)
  if not p then return nil, why end
  return done(ns.Layout:Refit(id))
end
-- edge: "TOP" or "BOTTOM" (full width), "LEFT" or "RIGHT" (full height, a panel with spanEdges = "all"), nil: free.
function Context:SetPanelSpan(id, edge)
  local p, why = owned(self, id)
  if not p then return nil, why end
  return done(ns.Layout:SetSpan(id, edge))
end
function Context:EmbedPanel(id, host)
  local p, why = owned(self, id)
  if not p then return nil, why end
  local ok = ns.Layout:Embed(id, host)
  if not ok then return false, "no frame to embed it in" end
  return true
end
function Context:ReleasePanel(id)
  local p, why = owned(self, id)
  if not p then return nil, why end
  return done(ns.Layout:Release(id))
end
-- The frame of a panel this plugin made with ctx:Panel; nil if it isn't made yet or is another plugin's.
function Context:PanelFrame(id)
  local p = ns.Layout.panels[id]
  return p and p.ctx == self and p.frame or nil
end
-- Panels a plugin makes and removes while it runs (a pane drawn in the mover, then deleted) ------------------------
-- ctx:ForgetPanel(id) drops one of this plugin's panels' saved place and element style and lets go of the panels
-- hanging from it where they are; it returns a record for ctx:RememberPanel(record) (Undo, after the panel was made
-- again), or nil and a reason when it can't now (it holds a secure panel in combat). Hide the panel itself with
-- ctx:SetPanelHidden.
-- A panel not made (any more) can be forgotten too: its saved place and style go.
function Context:ForgetPanel(id)
  if ns.Layout.panels[id] then
    local p, why = owned(self, id)
    if not p then return nil, why end
  end
  return ns.Layout:Forget(id)
end
function Context:RememberPanel(record)
  if type(record) ~= "table" then return nil, "not a record from ctx:ForgetPanel" end
  local p, why = owned(self, record.id)
  if not p then return nil, why end
  return done(ns.Layout:Remember(record))
end
-- Attaching (a panel inside a pane moves with it, ARCHITECTURE §7.6). ctx:AttachPanel(id, toId) attaches one of this
-- plugin's panels to a panel that holds others (spec.holds) where it is now; ctx:PanelHolder(id) is the holder a panel
-- is attached to (nil: none); ctx:PanelChildren(id) the panels docked or attached to one; ctx:DetachPanels(id) lets
-- go of them where they are, returning their ids; ctx:HolderAt(rect) the topmost holder a screen rect's centre is in.
function Context:AttachPanel(id, toId)
  local p, why = owned(self, id)
  if not p then return nil, why end
  if not ns.Layout:Attach(id, toId) then return false, "it can't attach there" end
  return true
end
function Context:PanelHolder(id) return ns.Layout:HolderOf(id) end
function Context:PanelChildren(id) return ns.Layout:Children(id) end
function Context:DetachPanels(id)
  local p, why = owned(self, id)
  if not p then return nil, why end
  return ns.Layout:Detach(id)
end
function Context:HolderAt(rect) return ns.Layout:HolderAt(rect) end
-- Where one of this plugin's panels is on the screen: { l, r, t, b } in UIParent units (y up), or nil.
function Context:PanelRect(id)
  local p = ns.Layout.panels[id]
  if not p or p.ctx ~= self then return nil end
  return (ns.Layout:Rect(p.frame))
end
-- One of this plugin's panels' frame level (its mover stays above it): the stacking order of panes.
function Context:SetPanelLevel(id, level)
  local p, why = owned(self, id)
  if not p then return nil, why end
  if type(level) ~= "number" then return false, "level must be a number" end
  return done(ns.Layout:SetLevel(id, level))
end
-- A panel's element style as stored (look and Advanced choices, UI/Elements.lua): a copy, or nil for Match theme;
-- ctx:SetPanelStyle(id, entry) stores one for this plugin's panel and draws it (a duplicated pane takes its source's).
function Context:PanelStyle(id)
  local entry = ns.Elements:Entry(id)
  return entry and ns.Util.DeepCopy(entry) or nil
end
function Context:SetPanelStyle(id, entry)
  local p, why = owned(self, id)
  if not p then return nil, why end
  return done(ns.Elements:Set(id, entry))
end
-- The mover's style popover on one of this plugin's panels (in the mover only, out of combat).
function Context:OpenPanelStyle(id)
  local p, why = owned(self, id)
  if not p then return nil, why end
  if not ns.StylePopover then return false, "no style popover" end
  return done(ns.StylePopover:Open(id))
end
-- In the mover, asks the player to drag out a rectangle; fn(rect) gets it ({ l, r, t, b }, UIParent units, y up).
-- Returns false when it can't start (the mover is off, or combat). A right click or Escape stops it.
function Context:DrawRect(fn) return ns.Layout:DrawRect(self, fn) end
-- Buttons on the mover's hint bar: { label = "Panes", tools = { { label, hint, run = fn }, ... } }, nil to remove
-- them; teardown removes them too.
function Context:SetMoverTools(group) ns.Layout:SetMoverTools(self, group) end
-- The media registry (UI/Media.lua): Fetch, List, the client art checks ArtAvailable and ApplyArt, KNOWN_ART,
-- COSMETIC_ART and MapArt (a world map's tiles), and the texture values' helpers (ParseTexture, EncodeTexture,
-- TextureLabel, TexturePath, TextureRatio, FitGeometry, MapCoords, BorderPlan, ApplyBorder). Read-only use; register
-- media with K:RegisterMedia.
function Context:Media() return ns.Media end

-- Settings blocks (K.Options.Text, Texture, Border; ARCHITECTURE §7.9) ---------------------------------------------------
-- Each reads a block's values by its prefix (only the fields the plugin declared) and draws them. opts.get(key), when
-- given, reads the values instead of the settings (a set of values the plugin keeps itself, as for ctx:OptionList's
-- store).
local function reader(ctx, opts)
  local get = opts and opts.get
  return function(key)
    if not ns.Settings:Find(ctx.id, key) then return nil, false end
    if get then return get(key), true end
    return ctx:Get(key), true
  end
end

-- A text block's values for Theme:ApplyText: font, size (percent when the block's size is a share), style, color,
-- place, justify, plus opts.role, opts.over and opts.base (the usual size a share is of).
function Context:TextValues(prefix, opts)
  opts = opts or {}
  local read = reader(self, opts)
  local t = { role = opts.role, over = opts.over, base = opts.base }
  for field, key in pairs(ns.Presets.Keys("text", prefix)) do
    local v, declared = read(key)
    t[field] = v
    if declared and field == "size" and ns.Settings:Find(self.id, key).percent then t.percent = true end
  end
  if t.place ~= nil then t.point = ns.Presets.SpotPoint(t.place) end
  return t
end

-- Applies a text block to font strings: ctx:ApplyText("name", { role = "overlay", over = true }, f.name, f.level).
-- Returns the values it applied (place and point for the caller to anchor by).
function Context:ApplyText(prefix, opts, ...)
  local t = self:TextValues(prefix, opts)
  ns.Theme:ApplyText(t, ...)
  return t
end

-- Draws a texture block on a texture region (Media:ApplyArt): its picture, tint, opacity and fit. opts: within (the
-- frame a fitted picture is placed in), tile, get. Returns whether it drew (false: Off, or nothing the client has;
-- the region is left as it was).
function Context:ApplyTexture(prefix, tex, opts)
  opts = opts or {}
  local read = reader(self, opts)
  local keys = ns.Presets.Keys("texture", prefix)
  local value = read(keys.texture)
  local o = ns.Settings:Find(self.id, keys.texture)
  local alpha = read(keys.alpha)
  return ns.Media:ApplyArt(tex, value, { kind = o and o.kind or "background", color = read(keys.color),
    alpha = alpha or 1, fit = read(keys.fit), within = opts.within, tile = opts.tile })
end

-- Draws a border block on a frame (Media:ApplyBorder): the border, its color, opacity and edge size. opts: themeKind,
-- level, get. Returns the room it takes inside the frame: l, t, r, b.
function Context:ApplyBorder(prefix, frame, opts)
  opts = opts or {}
  local read = reader(self, opts)
  local keys = ns.Presets.Keys("border", prefix)
  return ns.Media:ApplyBorder(frame, read(keys.texture), { color = read(keys.color), alpha = read(keys.alpha),
    size = read(keys.size), themeKind = opts.themeKind, level = opts.level })
end

-- The art browser for a picker of the plugin's own (a texture option's row opens it by itself): opts = { title, kind,
-- sources, none, value, tab, onPick(value) } (UI/ArtBrowser.lua, Art:Choose); onPick runs through Guard.
function Context:ChooseTexture(opts)
  opts = opts or {}
  if not ns.ArtBrowser then return end
  ns.ArtBrowser:Choose({ title = opts.title, kind = opts.kind, sources = opts.sources, none = opts.none, value = opts.value,
    tab = opts.tab, onPick = opts.onPick, ctx = self })
end

-- Whether Keystone's mover is on (the player is placing panels).
function Context:InMoverMode() return ns.Layout.moving end
-- Turns the mover on, as the settings window's button does; in combat the player is told it has to wait.
function Context:OpenMover()
  if not ns.Layout.moving then ns.Layout:SetMoverMode(true) end
end
-- Turns the mover off as its Done button does (the places are kept), for an editor of the plugin's own that needs
-- the panels without their mover boxes.
function Context:CloseMover()
  if ns.Layout.moving then ns.Layout:SetMoverMode(false) end
end
-- While on, this plugin's panels show at full opacity whatever their visibility rules, as in the mover (an editor
-- of its own showing its elements). Out of combat only; teardown turns it off.
function Context:ShowPanels(on)
  self.panelsShown = on and true or nil
  ns.Layout:EvaluateAll()
end
-- The host's conditions (the visibility rule language's, UI/Layout.lua), for a plugin's own rules: "combat",
-- "nogroup", "instance:dungeon", "role:healer". Unknown names are false; "mouseover" is a panel's, so false here.
function Context:Condition(name) return ns.Layout.Condition(name) end
-- The role you play: the group's assigned role for you when it has one, else the one you picked for this
-- character (ctx:SetPlayerRole, /ks role). "tank", "healer", "damage" or nil; the second value says which ("group"
-- or "picked"). The "role:" conditions read it.
function Context:PlayerRole() return ns.Layout.PlayerRole() end
function Context:PickedRole() return ns.Layout.PickedRole() end
-- Picks this character's role ("tank", "healer", "damage", or nil for none). Sends KS_ROLE_CHANGED(role).
function Context:SetPlayerRole(role) ns.Layout:SetPickedRole(role) end
-- A /ks command of this plugin's own: /ks <name> runs fn(...) with the words after it; help is its line in
-- /ks help. A name the host uses is refused (false). Teardown removes it.
function Context:SlashCommand(name, help, fn)
  if not ns.Slash then return false, "no slash commands" end
  if not ns.Slash:Add(self, name, help, fn) then return false, "/ks " .. tostring(name) .. " is taken" end
  return true
end
-- Whether a visibility rule (the rule language's text) may hide the element while a condition holds: "combat" for
-- "can it be hidden in combat". The host's reading of the rules (Layout.MayApply), so no plugin parses them itself.
function Context:RulesMayHide(rule, cond)
  local f = ns.Layout and ns.Layout.MayApply
  if not f then return nil, "the layout can't read rules here" end
  return f(rule, "hide", cond)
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
-- store, when given, holds the values the rows show and change in place of the plugin's settings (OptionsGen:List
-- describes it: Get, Set, IsInherited, InheritLabel, IsDisabled).
-- A key no option has is left out and logged once.
function Context:OptionList(parent, keys, store)
  local opts = {}
  for _, key in ipairs(keys) do
    local o = ns.Settings:Find(self.id, key)
    if o then
      opts[#opts + 1] = o
    else
      self.unknownKeys = self.unknownKeys or {}
      if not self.unknownKeys[key] then
        self.unknownKeys[key] = true
        Telemetry:Log("WARN", self.id, "ctx:OptionList: no option " .. tostring(key))
      end
    end
  end
  return ns.OptionsGen:List(parent, self.id, opts, store)
end
-- Pages of this plugin's options in holder, one shown at a time (UI/OptionsGen.lua, OptionsGen:Pages): returns
-- { Show = fn(self, sig, keys, store), Drop = fn(self, sig), Release = fn(self) }. A page is made once per signature
-- sig and kept; showing one hides the others, and onHeight(h) follows the shown one's height. Drop(sig) releases one
-- page (sig a function(sig) -> bool: every page it picks). Their listeners are this plugin's, so teardown removes
-- them.
function Context:OptionPages(holder, onHeight)
  if not (ns.OptionsGen and ns.OptionsGen.Pages) then return nil, "no option pages here" end
  return ns.OptionsGen:Pages(self, holder, onHeight)
end
function Context:Feedback(kind, opts) return ns.Feedback:Fire(kind, opts or {}, self) end
-- Whether this plugin's tooltips are off now: its Tooltip setting ("showTooltip", K.Options.Tooltip) is off, or it is in
-- combat and its Tooltips in combat setting ("tooltipCombat", K.Options.TooltipCombat) is off. A plugin that declares
-- neither shows them. The one rule: ctx:Tooltip applies it, and a plugin drawing the game's own tooltips asks it.
function Context:TooltipSuppressed()
  if self:Get("showTooltip") == false then return true end
  return self:Get("tooltipCombat") == false and InCombatLockdown() and true or false
end
-- A tooltip builder for owner (UI/Tooltip.lua). Drawn unless ctx:TooltipSuppressed() (opts.suppressed overrides it),
-- or while Shift is held.
function Context:Tooltip(owner, opts)
  opts = opts or {}
  if opts.suppressed == nil then opts.suppressed = self:TooltipSuppressed() end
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
  if self.panelsShown then self.panelsShown = nil end
  if ns.Layout then ns.Layout:HideOwned(self) end
  if ns.Slash and ns.Slash.Drop then ns.Slash:Drop(self) end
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
    commands = ns.Slash and ns.Slash.Count and ns.Slash:Count(self) or 0,
  }
end
