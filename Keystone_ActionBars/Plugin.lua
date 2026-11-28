-- Keystone plugin: action bars (docs/ACTIONBARS.md). This file makes the plugin and the namespace every other file of
-- it works through; Main.lua assembles the options, the routes and the commands and runs the lifecycle over the areas
-- registered here.
--
-- The namespace contract (local _, AB = ...), for every file of this addon (§5.1):
--
-- Loading
--   * Every file runs at load with only LibStub, K (LibStub("Keystone-1.0"): K.Options, K:NewPlugin) and this table:
--     no game API at file scope (the specs load all of them offline, Keystone/tests/specs/ActionBars.lua and
--     Routes.lua). Options are declared at load; frames, events and game calls happen in an area's Enable or later;
--     K.Num, K.IsSecret and the host's other helpers are called at run time only.
--   * AB.Model, AB.PagingModel, AB.ButtonModel, AB.OtherModel: the pure files (each sets its own: ns.Model = Model).
--   * AB.Plugin (P), AB.K (K), AB.LAB (LibActionButton-1.0, nil offline), AB.ctx (set in OnEnable, kept after).
--
-- Options
--   * AB.Parts = { look, content, buttons, arrangement, keys, clicks, visibility, advanced, hidden }: lists of options.
--     AB:Add(part, list, after) appends the list to a part, or puts it right after the option keyed `after` (looked
--     for at the part's top level and in its groups) when there is one. Main.lua puts a header before each part that
--     isn't empty, in that order ("Look" ... "Advanced", Model.PARTS), and the hidden list last (every option in it is
--     made hidden). Options are added at load, in TOC order.
--   * AB.OPT: the per-bar option builders every bar's popover rows are made of; an entry's field becomes the key
--     <id>_<field> (AB.BarKeys). The action bars (Bars.lua) and the other bars (OtherBars.lua) use the same ones.
--   * AB.LookRows: the group "Bar looks" at the top of Look, one K.Options.Element row per bar with looks (Bars.lua
--     adds the action bars', AB.Other.Register the other bars').
--   * AB.Muted[id] = fn(ctx, get) -> disabled, reason: why an other bar's toggle can't be had here (OtherBars.lua).
--   * The game's settings are `cvar` options (lock, grid, keyDown): the host shows the game's value while unset,
--     writes a change out of combat and puts the game's value back when the plugin turns off.
--
-- Routes and commands
--   * Every option's refresh names a route: AB.Routes[name] = function(ctx, key), declared at load by the file that
--     owns it; Main.lua hands them to the host as P.routes (the host calls the route of the changed key). Routes:
--     layout, buttons, config, alpha, clicks, visibility, bars, arrangement (Bars.lua); paging, targets, modclick
--     (Paging.lua); texts (Looks.lua); pet, stance, totem, bags, micro, queue (each other bar's, OtherBars.lua).
--   * "bars" (the <id>_on toggles): an action bar's is the foundation's; for another bar it runs AB.Routes[<id>]
--     (route "pet" for pet_on) and then the foundation's default places and the game's bars (AB:ApplyBlizzard).
--   * AB.Commands[sub] = fn(ctx, rest): /ks bars <sub> (Main.lua: P.commands; the TOC's X-Keystone-Slash gives
--     /ks bars, which opens the settings page): keys and lock (Keys.lua).
--
-- Areas (lifecycle)
--   * AB:Area(name, { Enable = fn(ctx), Disable = fn(ctx), Mover = fn(on), Shown = fn(on) }): run in TOC order on
--     enable, in reverse on disable; registering a name again replaces it. Each runs protected (an error is reported
--     and the other areas still run). Mover(on) follows the mover (KS_MOVER_MODE); Shown(on) follows "the bars are
--     shown as in the mover" (the mover or the binding mode: AB:Reveal). Both run through ctx:Secure, so out of
--     combat (later, if the change came in combat). Disable runs with ctx.disabling set: work it queues with
--     ctx:Secure or AB:Secure in combat still runs when combat ends.
--
-- Bars and buttons
--   * AB.Bars[id] for every bar that exists: { def (Model.Def(id)), id, panelId (Model.PanelId), panel (the panel's
--     frame), header (its secure header, nil for a bar without one), buttons (list), native (a button's own size),
--     on (shown now; the owner keeps it), visPrefix (macro clauses its visibility driver starts with, e.g.
--     "[nopet] hide"), size = fn() -> w, h (optional: its size, for the default places), alphaFrame (optional: what
--     its Opacity sets, default the header), refresh = fn(route) (optional: an other bar hears "config", "clicks",
--     "alpha" or "layout" when a setting for all bars of that route changes), look, advanced (its element look, from
--     applyLook), driver (its visibility driver now) }. The foundation makes the 13 action bars; AB.Other
--     (OtherBars.lua) makes the other bars from their files' definitions (O.Register) and puts them here.
--   * AB:RegisterButton(button, { bar = id, index = i, label = "Bar 2, button 5", target = fn() -> the binding
--     name or "CLICK <name>:Keybind", kind = "lab" | "pet" | "stance" | "totem" | "game" }): every button the binding
--     mode can bind (registering again updates it); AB:ButtonsOf(bar) -> list of { button, bar, index, label,
--     target, kind } in index order; AB.ButtonInfo[button] -> that entry; AB.Buttons: every entry.
--   * AB:IsOn(id): the bar's <id>_on setting. AB:Value(id, field): <id>_<field>, or the setting for all bars when the
--     bar has no such key. AB:LabConfig(id): LibActionButton's config for a bar from the settings (Model.LabConfig,
--     with AB.Text's texts), without a binding target.
--   * AB:Layout(id), AB:ApplyStates(id), AB:Configure(id, quiet), AB:ConfigureAll(quiet), AB:ApplyClicks(id),
--     AB:ApplyAlpha(id), AB:ApplyVisibility(id, quiet), AB:RefreshVisibility(quiet), AB:ApplyBlizzard(),
--     AB:UpdateDefaults(): redo one part (Bars.lua, Blizzard.lua). Layout, states, configuration (LibActionButton's
--     UpdateConfig sets an attribute), clicks, visibility drivers and the game's bars go through AB:Secure; alpha runs
--     at once. quiet: no combat toast, for a change that waits only in part (a text or a look: the looks draw the
--     buttons' regions at once, the configuration follows after combat). ApplyVisibility works for any bar: with a
--     header it splits the rule (Model.SecureVisibility) into the header's driver and the panel's fade; without one
--     the panel gets the rule as it is. AB:ApplyDriver(bar) (protected) registers a header's driver, or sets it aside
--     while the bars are revealed or the bar is off: for an other bar's header.
--   * AB:Actions(id, keys): a bar's popover actions ("Key bindings" when keys, then "Turn off"); AB:TurnOff(id).
--   * LibActionButton callbacks: register with a table of your own file as owner (AB.LAB.RegisterCallback(AB.Look,
--     "OnButtonUpdate", fn)), never with AB (the foundation's) or anonymously, and unregister in your area's Disable.
--
-- Helpers
--   * AB:Secure(label, fn, quiet): fn now, or once after combat (the last fn given under one label wins), through
--     ctx:Secure. Unless quiet, the first one queued in a fight shows "Action bar changes wait for combat to end".
--   * AB:Reveal(reason, on), AB:Revealed(): while any reason is on ("mover", "keys"), every bar that is on shows with
--     its empty buttons at full opacity, its visibility driver set aside (out of combat); areas hear Shown(on).
--   * AB.FromAll(key): an inherit that reads the setting for all bars ("from all bars").
--   * AB:Toast(text, opts): a toast (opts: sub, kind, action).
--
-- What the files give each other (Main.lua asserts at load that every one is there, so a missing one fails the specs):
--   * AB.VisibilityPrefix(id) -> macro clauses or nil (Paging.lua: the paging editor's "Hide this bar" entries),
--     put before the bar's own visibility in its driver.
--   * AB.Paging.Apply(id) (Paging.lua): after a bar is made, its buttons change (count, First button) or it turns on
--     or off (bar.on); the page driver is the paging file's (the header's "page" state, ChildUpdate("state")).
--   * AB.PagingEditor = { label, Build = fn(parent, id) -> frame, Refresh = fn(frame, id) } (PagingEditor.lua): the
--     popover's Paging section of an action bar.
--   * AB.Text(id, config) (Looks.lua): fills config.text (the text blocks; the bar's Advanced font is bar.advanced.font).
--   * AB.Look = { LOOKS = { host look entries }, Apply = fn(buttons, look, kind, advanced, bar), Refresh = fn(button) }
--     (Looks.lua): the looks the bars' panels offer, the button art for one, and a button drawn again after the
--     game's template redrew it; the foundation's applyLook keeps bar.look and bar.advanced, draws the panel's
--     Advanced background and border, calls Apply and configures the bar again.
--   * AB.Keys = { Reassign = fn(), Start = fn(barId), Hotkey = fn(button) -> short key or nil } (Keys.lua): the
--     override bindings again after buttons change or bars turn on or off; the binding mode from a bar's popover
--     ("Key bindings"); a button's hotkey text.
--   * AB.Other (OtherBars.lua): the other bars' framework (Register, Declare, Spec, Adopt, GiveBack, ...).
local _, AB = ...
AB.Muted = {} -- id -> fn(ctx, get) -> disabled, reason: why an other bar can't be had here
local Model = AB.Model
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("action.bars")
P.title = "Action Bars"
AB.Plugin, AB.K = P, K
AB.LAB = LibStub("LibActionButton-1.0", true)

-- Per-bar options (§4.13) ------------------------------------------------------------------------------------------------
-- A per-bar setting's value while unset: the setting for all bars.
function AB.FromAll(key)
  return function() return AB.ctx and AB.ctx:Get(key) end
end

-- A key's value as the page shows it (get: the page's values; else the settings).
local function read(ctx, get, key)
  if get then return get(key) end
  return ctx and ctx.Get and ctx:Get(key) or nil
end

-- The builders of every bar's popover rows. Each gives an option without its key: field (the key is <id>_<field>,
-- AB.BarKeys) and kind (what a change redoes on an action bar: its route; the other bars route by field).
local OPT = {}
AB.OPT = OPT
function OPT.Header(field, label) return { field = field, type = "header", label = label } end
function OPT.Buttons()
  return { field = "buttons", kind = "layout", type = "range", label = "Buttons", min = 1, max = 12, step = 1, default = 12 }
end
function OPT.PerRow(max, default)
  return { field = "perRow", kind = "layout", type = "range", label = "Buttons per row", min = 1, max = max, step = 1,
    default = default, hint = "or drag the bar's corner in /ks move" }
end
-- Button size and Spacing: a fixed default, or (nil) the setting for all bars while unset.
function OPT.Size(default)
  local o = { field = "size", kind = "layout", type = "range", label = "Button size", min = 20, max = 64, step = 1,
    default = default or 36 }
  if default == nil then o.inherit, o.inheritLabel = AB.FromAll("size"), "from all bars" end
  return o
end
function OPT.Spacing(default)
  local o = { field = "spacing", kind = "layout", type = "range", label = "Spacing", min = 0, max = 20, step = 1,
    default = default or 2 }
  if default == nil then o.inherit, o.inheritLabel = AB.FromAll("spacing"), "from all bars" end
  return o
end
-- A share of the game's own size, in percent (the bag bar, the micro menu, the eye).
function OPT.Scale(label)
  return { field = "scale", kind = "layout", type = "range", label = label or "Button scale", min = 50, max = 150,
    step = 5, default = 100, percent = true, hint = "of the game's own size" }
end
function OPT.Alpha()
  return { field = "alpha", kind = "alpha", type = "range", label = "Opacity", min = 0.1, max = 1, step = 0.05, default = 1,
    inherit = AB.FromAll("alpha"), inheritLabel = "from all bars" }
end
-- A show toggle: a fixed default, or (nil) the setting for all bars while unset.
local function shows(field, label, default, hint)
  local o = { field = field, kind = "config", type = "toggle", label = label, default = default == nil or default, hint = hint }
  if default == nil then o.inherit, o.inheritLabel = AB.FromAll(field), "from all bars" end
  return o
end
function OPT.Hotkeys(default) return shows("hotkeys", "Hotkeys", default) end
function OPT.Macros() return shows("macros", "Macro names") end
function OPT.Equipped() return shows("equipped", "Equipped border") end
function OPT.Grid()
  local o = shows("grid", "Empty buttons")
  o.default = false
  return o
end
function OPT.Order(values)
  return { field = "order", kind = "layout", type = "select", label = "Order", default = "ltr", values = values }
end
function OPT.FirstRow(values)
  return { field = "firstRow", kind = "layout", type = "select", label = "First row", default = "top", values = values }
end
function OPT.Mouseover()
  return { field = "mouseover", kind = "targets", type = "toggle", label = "Mouseover casting", default = false,
    hint = "spells go to the unit under the mouse, if there is one" }
end
function OPT.Assist()
  return { field = "assist", kind = "targets", type = "toggle", label = "Auto-assist", default = false,
    hint = "a spell that can't go to your target goes to your target's target" }
end
function OPT.ClickThrough()
  return { field = "clickThrough", kind = "clicks", type = "toggle", label = "Clicks pass through", default = false,
    inherit = AB.FromAll("clickThrough"), inheritLabel = "from all bars", hint = "the buttons take no clicks; their keys still work" }
end
function OPT.Offset()
  return { field = "offset", kind = "buttons", type = "range", label = "First button", min = 1, max = 12, step = 1,
    default = 1, hint = "which of the page's 12 actions the bar starts with" }
end
function OPT.Flyout(values)
  return { field = "flyout", kind = "config", type = "select", label = "Flyout direction", default = "UP", values = values,
    inherit = AB.FromAll("flyout"), inheritLabel = "from all bars" }
end
-- The bar's Show, muted while its Visibility macro is set (the macro is used instead).
function OPT.Visibility(id, hint)
  local macro = Model.Key(id, "visMacro")
  return K.Options.Visibility("show", { field = "visibility", kind = "visibility", inherit = AB.FromAll("visibility"),
    inheritLabel = "from all bars", hint = hint,
    disabled = function(ctx, get)
      local v = read(ctx, get, macro)
      return type(v) == "string" and v:match("%S") ~= nil, "clear the Visibility macro first"
    end })
end
function OPT.VisMacro(hint)
  return { field = "visMacro", kind = "visibility", type = "text", label = "Visibility macro", default = "", width = 420,
    validate = Model.ValidMacro, hint = hint or "macro conditions such as [combat] show; hide; used instead of Show when set" }
end

-- Gives a bar's rows their keys (<id>_<field>) and refresh (route, or each row's kind), and returns their keys in
-- order (the popover's quick list).
function AB.BarKeys(id, list, route)
  local keys = {}
  for i, o in ipairs(list) do
    if o.field then
      o.key = Model.Key(id, o.field)
      o.field = nil
    end
    if o.type ~= "header" then o.refresh = route or o.kind end
    o.kind = nil
    keys[i] = o.key
  end
  return keys
end

-- The group at the top of Look: each bar's look (K.Options.Element), opening the mover at its style popover.
AB.LookRows = { type = "group", label = "Bar looks", children = {} }
function AB:AddLookRow(id)
  local def = Model.Def(id)
  local rows = self.LookRows.children
  rows[#rows + 1] = K.Options.Element(Model.PanelId(id), { label = def and def.label or id,
    hint = "its look and its own settings, in its popover in the mover" })
end

-- Options -------------------------------------------------------------------------------------------------------------
AB.Parts = { hidden = {} }
for _, part in ipairs(Model.PARTS) do AB.Parts[part.key] = {} end

local function findIn(list, key)
  for i, o in ipairs(list) do
    if o.key == key then return list, i end
    if o.type == "group" then
      local l, j = findIn(o.children or {}, key)
      if l then return l, j end
    end
  end
  return nil
end

function AB:Add(part, list, after)
  local target = self.Parts[part]
  if not target then error("Keystone_ActionBars: no part '" .. tostring(part) .. "'", 2) end
  local into, at = nil, nil
  if after then into, at = findIn(target, after) end
  if not into then into, at = target, #target end
  for i, o in ipairs(list) do table.insert(into, at + i, o) end
end

AB.Routes = {}

-- Areas ---------------------------------------------------------------------------------------------------------------
AB.Areas = {}
function AB:Area(name, def)
  def.name = name
  for i, a in ipairs(self.Areas) do
    if a.name == name then self.Areas[i] = def return end
  end
  self.Areas[#self.Areas + 1] = def
end

-- Runs one hook of every area (Enable, Disable, Mover, Shown), protected: an error is reported and the rest run.
function AB:RunAreas(hook, reverse, ...)
  local from, to, step = 1, #self.Areas, 1
  if reverse then from, to, step = #self.Areas, 1, -1 end
  for i = from, to, step do
    local area = self.Areas[i]
    local fn = area[hook]
    if fn then
      local ok, err = pcall(fn, ...)
      if not ok then
        local handler = geterrorhandler and geterrorhandler()
        local msg = "Keystone Action Bars (" .. area.name .. " " .. hook .. "): " .. tostring(err)
        if handler then handler(msg) end
        if self.ctx then self.ctx:Log("error", msg) end
      end
    end
  end
end

-- Bars and buttons ------------------------------------------------------------------------------------------------------
AB.Bars = {}
AB.Buttons = {}
AB.ButtonInfo = setmetatable({}, { __mode = "k" })

function AB:RegisterButton(button, info)
  local entry = self.ButtonInfo[button]
  if not entry then
    entry = { button = button }
    self.ButtonInfo[button] = entry
    self.Buttons[#self.Buttons + 1] = entry
  end
  for k, v in pairs(info) do entry[k] = v end
  entry.button = button
  return entry
end

function AB:ButtonsOf(bar)
  local out = {}
  for _, e in ipairs(self.Buttons) do
    if e.bar == bar then out[#out + 1] = e end
  end
  table.sort(out, function(a, b) return (a.index or 0) < (b.index or 0) end)
  return out
end

function AB:Get(key) return self.ctx and self.ctx:Get(key) end

function AB:IsOn(id) return self:Get(Model.Key(id, "on")) and true or false end

function AB:Value(id, field)
  local v = self:Get(Model.Key(id, field))
  if v == nil then v = self:Get(field) end
  return v
end

-- Helpers ---------------------------------------------------------------------------------------------------------------
AB.Commands = {}

function AB:Toast(text, opts)
  if not self.ctx then return end
  opts = opts or {}
  self.ctx:Feedback("toast", { text = text, sub = opts.sub, kind = opts.kind or "info", action = opts.action,
    priority = opts.priority })
end

-- Work that touches protected frames: now, or once after combat. Several asks under one label in a fight run once,
-- with the last fn given.
AB.pending = {}
function AB:Secure(label, fn, quiet)
  local ctx = self.ctx
  if not ctx then return end
  if not InCombatLockdown() then
    self.pending[label] = nil
    ctx:Secure(fn)
    return true
  end
  if not quiet and not self.told then
    self.told = true
    self:Toast("Action bar changes wait for combat to end", { kind = "info", priority = "high" })
  end
  local queued = self.pending[label] ~= nil
  self.pending[label] = fn
  if not queued then
    ctx:Secure(function()
      local f = AB.pending[label]
      AB.pending[label] = nil
      if f then f() end
    end)
  end
  return false
end

-- Queued work of an enable that ended is dropped by the host (but what a disable queues); forget its labels too.
function AB:ResetSecure()
  self.pending = {}
  self.told = false
end

-- Shown as in the mover: the mover, the binding mode.
AB.revealed = {}
function AB:Revealed() return next(self.revealed) ~= nil end

function AB:Reveal(reason, on)
  local was = self:Revealed()
  self.revealed[reason] = on and true or nil
  local now = self:Revealed()
  if was == now then return end
  self:Secure("reveal", function()
    local shown = AB:Revealed()
    if AB.RevealBars then AB:RevealBars(shown) end
    AB:RunAreas("Shown", false, shown)
  end, true)
end
