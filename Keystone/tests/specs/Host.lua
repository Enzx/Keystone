-- Offline-only: the host core's conventions on the offline host (tests/host.lua): Guard's results, the bus, who picks
-- a capability's provider, the ctx panel methods' ownership check and failure convention, stored settings by scope,
-- routes, plugin callbacks on options run protected, game settings (cvar options), the profile keys and their one
-- re-apply path, the presets and the shared helpers.
local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""
local Host = assert(loadfile(root .. "Keystone/tests/host.lua"))(root)

-- How many log lines (any level) contain text.
local function logged(h, text)
  local n = 0
  for _, e in ipairs(h.ns.Telemetry.logs) do if e.msg:find(text, 1, true) then n = n + 1 end end
  return n
end

-- A virtual plugin with options, enabled.
local function plugin(h, id, options, fields)
  local P = h.K:NewPlugin(id)
  P.options = options or {}
  for k, v in pairs(fields or {}) do P[k] = v end
  h.L:AddVirtual({ id = id, version = "1.0.0" })
  return P
end

KeystoneSpec("Host: Guard:Try passes every result, or false and the error", function(T)
  local h = Host.New()
  local G = h.ns.Guard
  T.eq({ G:Try(nil, "five", function(...) return ... end, 1, 2, 3, 4, 5, 6) }, { true, 1, 2, 3, 4, 5, 6 }, "more than four results")
  T.eq({ G:Try(nil, "nil in the middle", function() return 1, nil, 3 end) }, { true, 1, nil, 3 })
  local ok, err = G:Try(nil, "boom", function() error("broken here", 0) end)
  T.eq(ok, false)
  T.eq(err, "broken here", "the error's message comes back")
  T.eq({ G:Call(nil, "call", function() return "a", "b" end) }, { "a", "b" })
  T.eq(select("#", G:Call(nil, "call fails", function() error("x") end)), 0, "Call gives nothing when it failed")
  G.profile, G.sampleEvery, G.sampleN = true, 1, 0
  T.eq({ G:Try(nil, "sampled", function() return 7, 8, 9, 10, 11 end) }, { true, 7, 8, 9, 10, 11 }, "a sampled call too")
end)

KeystoneSpec("Host: the bus coalesces bursts without a table per event, and logs a refused unit event", function(T)
  local h = Host.New()
  local seen = {}
  local P = plugin(h, "test.bus")
  function P:OnEnable(ctx)
    ctx:RegisterEvent("BAG_UPDATE", function(_, ...) seen[#seen + 1] = { ... } end, { coalesce = 0.1 })
  end
  h.L:Rebuild()
  local l = h.ns.Bus.events.BAG_UPDATE[1]
  local args = l.args
  h:Fire("BAG_UPDATE", 1, "a", 3)
  h:Fire("BAG_UPDATE", 2)
  T.ok(l.args == args, "the arguments go into the listener's own table")
  T.eq(#seen, 0, "nothing before the window ends")
  h:Advance(0.2)
  T.eq(seen, { { 2 } }, "one call, with the last arguments (none left over from the longer first burst)")

  local ctx = h:Ctx("test.bus")
  local bad = h.env.CreateFrame()
  function bad:RegisterUnitEvent() error("no such event") end
  h.ns.Bus.pool[#h.ns.Bus.pool + 1] = bad
  local ok, why = ctx:RegisterUnitEvent("UNIT_NOPE", "player", function() end)
  T.eq(ok, false)
  T.ok(why and why:find("no such event", 1, true), tostring(why))
  T.eq(logged(h, "RegisterUnitEvent UNIT_NOPE"), 1, "and it is logged")
end)

KeystoneSpec("Host: an unknown event is refused and logged, unless the plugin is only probing for it", function(T)
  local h = Host.New()
  local P = plugin(h, "test.probe")
  local results = {}
  function P:OnEnable(ctx)
    results.plain = { ctx:RegisterEvent("NOPE_PLAIN", function() end) }
    results.probe = { ctx:RegisterEvent("NOPE_PROBE", function() end, { probe = true }) }
  end
  h.L:Rebuild()
  T.eq(results.plain[1], false, "refused")
  T.eq(results.probe[1], false, "refused when probing too")
  T.eq(logged(h, "Unknown event NOPE_PLAIN"), 1, "logged")
  T.eq(logged(h, "Unknown event NOPE_PROBE"), 0, "a probe stays quiet")
end)

KeystoneSpec("Host: the plan alone picks a provider, and KS_PROVIDER_CHANGED says so", function(T)
  local h = Host.New()
  h.K:DefineContract("test.cap", { methods = { "Ping" } })
  local heard = {}
  local listener = plugin(h, "test.listener")
  function listener:OnEnable(ctx) ctx:Listen("KS_PROVIDER_CHANGED", function(_, cap, id) heard[#heard + 1] = { cap, id } end) end
  for _, id in ipairs({ "test.a", "test.b" }) do
    local P = plugin(h, id)
    function P:OnEnable(ctx) ctx:Provide("test.cap", { Ping = function() return id end }) end
  end
  h.L.virtual["test.a"].provides = { { name = "test.cap", spec = "1" } }
  h.L.virtual["test.b"].provides = { { name = "test.cap", spec = "1" } }
  h.L.virtual["test.b"].priority = 60
  h.L:Rebuild()
  T.eq(h.L.plan.providers["test.cap"].primary, "test.b", "priority decides")
  T.eq(h:Ctx("test.listener"):UseRaw("test.cap"):Ping(), "test.b", "the plan's pick, whichever enabled first")
  heard = {}
  h.L:SetEnabled("test.b", false)
  T.eq(h:Ctx("test.listener"):UseRaw("test.cap"):Ping(), "test.a", "the next plan picks the other one")
  T.eq(heard, { { "test.cap" }, { "test.cap", "test.a" } }, "gone, then the new one")
  local R = h.R
  R:RemoveProvider("test.cap", "test.a")
  T.eq(R:GetImpl("test.cap"), nil, "a provider that leaves takes the pick with it, none is guessed")
end)

KeystoneSpec("Host: ctx panel methods check ownership, one failure convention, IsActive", function(T)
  local h = Host.New()
  local calls = {}
  local Layout = h.ns.Layout
  for _, m in ipairs({ "SetVisibility", "Wake", "SetHidden", "SetDefault", "Refit", "SetSpan", "Embed", "Release", "Attach",
    "Detach", "SetLevel", "Forget", "Remember" }) do
    Layout[m] = function(_, id) calls[#calls + 1] = m .. " " .. tostring(id) if m == "Embed" or m == "Attach" then return true end end
  end
  Layout.Detach = function(_, id) calls[#calls + 1] = "Detach " .. id return { "child" } end
  local mine = plugin(h, "test.mine")
  local other = plugin(h, "test.other")
  h.L:Rebuild()
  local a, b = h:Ctx("test.mine"), h:Ctx("test.other")
  T.ok(a:IsActive() and b:IsActive())
  Layout.panels["mine.bar"] = { ctx = a, frame = h.env.CreateFrame() }
  Layout.panels["other.bar"] = { ctx = b, frame = h.env.CreateFrame() }
  local changers = {
    { "SetPanelVisibility", "show" }, { "ApplyPanelVisibility" }, { "WakePanel" }, { "SetPanelHidden", true },
    { "SetPanelDefault", {} }, { "RefitPanel" }, { "SetPanelSpan", "TOP" }, { "EmbedPanel", {} }, { "ReleasePanel" },
    { "AttachPanel", "x" }, { "DetachPanels" }, { "SetPanelLevel", 5 }, { "SetPanelStyle", {} }, { "OpenPanelStyle" },
  }
  for _, c in ipairs(changers) do
    local v, why = a[c[1]](a, "other.bar", c[2])
    T.ok(not v and why == "other.bar is not this plugin's panel", c[1] .. ": another plugin's panel is refused (" .. tostring(why) .. ")")
    v, why = a[c[1]](a, "nope", c[2])
    T.ok(not v and why == "no panel nope", c[1] .. ": no such panel")
  end
  T.eq(calls, {}, "nothing reached the layout")
  T.ok(a:SetPanelHidden("mine.bar", true), "its own panel: true")
  T.ok(a:EmbedPanel("mine.bar", {}))
  T.eq(a:DetachPanels("mine.bar"), { "child" }, "what the layout answers")
  T.eq({ a:RememberPanel("junk") }, { nil, "not a record from ctx:ForgetPanel" })
  T.eq({ a:SetPanelLevel("mine.bar", "high") }, { false, "level must be a number" })
  T.eq(calls, { "SetHidden mine.bar", "Embed mine.bar", "Detach mine.bar" })
  h.L:SetEnabled("test.mine", false)
  T.ok(not a:IsActive(), "IsActive: false once disabled")
end)

KeystoneSpec("Host: stored settings by scope, and OptionList's unknown keys", function(T)
  local h = Host.New()
  plugin(h, "test.store", {
    { key = "p", type = "toggle", default = false },
    { key = "c", type = "toggle", default = false, scope = "character" },
    { key = "g", type = "range", min = 0, max = 10, default = 1, scope = "global" },
  })
  h.L:Rebuild()
  local ctx = h:Ctx("test.store")
  ctx:Set("p", true)
  ctx:Set("c", true)
  ctx:Set("g", 4)
  local S = h.ns.Storage
  T.eq(S:SettingsStore("test.store", "character").c, true, "stored in the option's scope")
  T.eq({ ctx:GetStored("p"), ctx:GetStored("c"), ctx:GetStored("g") }, { true, true, 4 }, "GetStored reads each from its scope")
  S:SettingsStore("test.store", "profile").c = "stale"
  T.eq(ctx:GetStored("c"), true, "not from the profile for a character setting")
  S:SettingsStore("test.store", "profile").old = 1
  T.eq(ctx:CopyStored(), { p = true, c = true, g = 4, old = 1 }, "CopyStored: each from its scope, unknown keys from the profile")
  T.eq(ctx:CopyStored("g"), { g = 4 })

  local got
  h.ns.OptionsGen = { List = function(_, _, id, opts) got = opts return opts end }
  ctx:OptionList({}, { "p", "missing", "g", "missing" })
  T.eq(#got, 2, "unknown keys are left out")
  ctx:OptionList({}, { "missing" })
  T.eq(logged(h, "ctx:OptionList: no option missing"), 1, "and logged once")
end)

KeystoneSpec("Host: a setting's change reaches OnSettingChanged, then its route", function(T)
  local h = Host.New()
  local order = {}
  local P = plugin(h, "test.routes", {
    { key = "size", type = "range", min = 1, max = 9, default = 2, refresh = "layout" },
    { key = "color", type = "color", default = "FFFFFF", refresh = "paint" },
    { key = "other", type = "toggle", default = false, refresh = "nowhere" },
  })
  function P:OnSettingChanged(_, key) order[#order + 1] = "changed " .. key end
  P.routes = {
    layout = function(self, ctx, key) order[#order + 1] = "layout " .. key .. " " .. tostring(self == P and ctx.id) end,
    paint = function(_, _, key) order[#order + 1] = "paint " .. key end,
  }
  h.L:Rebuild()
  local ctx = h:Ctx("test.routes")
  ctx:Set("size", 5)
  T.eq(order, { "changed size", "layout size test.routes" }, "OnSettingChanged first, then the route, with (P, ctx, key)")
  order = {}
  local before = h.ns.Util.DeepCopy(h.ns.Storage.profile.settings)
  h.ns.Storage.profile.settings["test.routes"].color = "FF0000"
  h.ns.Settings:NotifyAll(before)
  T.eq(order, { "changed color", "paint color" }, "a bulk change (import, Undo, Reset) takes the same path")
  ctx:Set("other", true)
  ctx:Set("other", false)
  T.eq(logged(h, "names the route nowhere"), 1, "a route P.routes lacks is logged once")
  T.eq(h.ns.Settings.MissingRoutes(P.options, P.routes), { "other: nowhere" })
end)

KeystoneSpec("Host: plugin callbacks on options run protected", function(T)
  local h = Host.New()
  local P = plugin(h, "test.callbacks", {
    { key = "checked", type = "text", validate = function() error("validate broke") end },
    { key = "choice", type = "select", values = function() error("values broke") end },
    { key = "inherited", type = "range", min = 0, max = 10, default = 3, inherit = function() error("inherit broke") end },
    { key = "muted", type = "toggle", disabled = function() error("disabled broke") end },
    { key = "noted", type = "toggle", note = function() error("note broke") end },
    { key = "fine", type = "toggle", default = false, note = function(ctx, get) return ctx.id .. " " .. tostring(get("fine")) end },
  })
  h.L:Rebuild()
  local ctx = h:Ctx("test.callbacks")
  T.ok(ctx.active, "the plugin runs")
  local ok, why = ctx:Set("checked", "x")
  T.eq(ok, false, "a check that throws refuses the value")
  T.ok(why:find("validate broke", 1, true), why)
  ctx:Set("checked", "y")
  T.eq(logged(h, "checked: validate() raised an error"), 1, "logged once per plugin, key and callback")
  T.eq(ctx:Set("choice", "a"), false, "values() that throws: nothing to pick")
  T.eq(ctx:Get("inherited"), 3, "inherit() that throws: the default")
  local S = h.ns.Settings
  T.eq({ S:IsDisabled("test.callbacks", S:Find("test.callbacks", "muted")) }, { false }, "disabled() that throws: on")
  T.eq(S:Note("test.callbacks", S:Find("test.callbacks", "noted")), nil, "note() that throws: no note")
  T.eq(S:Note("test.callbacks", S:Find("test.callbacks", "fine")), "test.callbacks false", "note(ctx, get)")
  T.eq(S:Note("test.callbacks", S:Find("test.callbacks", "fine"), function() return "store" end), "test.callbacks store",
    "a store page's getter")
  T.ok(P.ctx == ctx)

  -- The stored values are checked when the plugin loads; a check that throws resets the value, and anything else
  -- going wrong fails that plugin only.
  local h2 = Host.New()
  h2.ns.Storage:SettingsStore("test.sane", "profile").checked = "kept?"
  h2.ns.Storage:SettingsStore("test.broken", "profile").x = 1
  plugin(h2, "test.sane", { { key = "checked", type = "text", validate = function() error("no") end } })
  plugin(h2, "test.broken", { { type = "group", label = "Broken", children = 5 } })
  plugin(h2, "test.bystander", { { key = "a", type = "toggle" } })
  h2.L:Rebuild()
  T.ok(h2.L.active["test.sane"], "a throwing check doesn't stop the plugin")
  T.eq(h2.ns.Storage:SettingsStore("test.sane", "profile").checked, nil, "it counts as an invalid value")
  T.eq(h2.L.plan.nodes["test.broken"].state, "failed", "a broken option list fails its plugin")
  T.ok(h2.L.failed["test.broken"]:find("stored settings could not be checked", 1, true), h2.L.failed["test.broken"])
  T.ok(h2.L.active["test.bystander"] and not h2.L.safeMode, "and only it")
end)

KeystoneSpec("Host: Settings.Disabled reads the page's values through get", function(T)
  local h = Host.New()
  local seen
  plugin(h, "test.deps", {
    { key = "on", type = "toggle", label = "Thing", default = false },
    { key = "dep", type = "toggle", requires = "on" },
    { key = "fn", type = "toggle", disabled = function(ctx, get) seen = ctx.id return get("on") ~= true, "needs it" end },
    h.K.Options.Texture("bg", { fit = true, flat = true })[4],
  })
  h.L:Rebuild()
  local S = h.ns.Settings
  local ctx = h:Ctx("test.deps")
  local store = { on = true, bgTexture = "atlas:Some" }
  local get = function(k) return store[k] end
  T.eq({ S.Disabled(S:Find("test.deps", "dep"), nil, ctx) }, { true, "turn on Thing first" }, "no getter: the settings")
  T.eq({ S.Disabled(S:Find("test.deps", "dep"), get, ctx) }, { false }, "a store's values")
  T.eq({ S.Disabled(S:Find("test.deps", "fn"), get, ctx) }, { false })
  T.eq(seen, "test.deps", "disabled(ctx, get)")
  T.eq({ S:IsDisabled("test.deps", S:Find("test.deps", "fn")) }, { true, "needs it" })
  T.eq({ S.Disabled(S:Find("test.deps", "bgFit"), nil, ctx) }, { true, "pick a picture first" }, "a block's own dependency")
  h.ns.Media = { ParseTexture = function(v) return v == "atlas:Some" and { source = "atlas" } or nil end }
  T.eq({ S.Disabled(S:Find("test.deps", "bgFit"), get, ctx) }, { false }, "reads the store too")
end)

KeystoneSpec("Host: an option for a game setting (cvar)", function(T)
  local h = Host.New({ cvars = { testSound = "0", testScale = "1.5" } })
  plugin(h, "test.cvar", {
    { key = "sound", type = "toggle", cvar = "testSound", default = true },
    { key = "scale", type = "range", min = 1, max = 2, step = 0.1, cvar = "testScale" },
    { key = "gone", type = "toggle", cvar = "noSuchVar", default = true },
  })
  h.L:Rebuild()
  local ctx = h:Ctx("test.cvar")
  local cv = h.game.cvars
  T.eq({ ctx:Get("sound"), ctx:Get("scale"), ctx:Get("gone") }, { false, 1.5, true }, "unset: the game's value (or the default)")
  ctx:Set("sound", true)
  T.eq(cv.testSound, "1", "a change writes it")
  T.eq(h.ns.Storage.char.cvars.testSound, { owner = "test.cvar", value = "0" }, "the game's own value is kept")
  ctx:Set("scale", 1.8)
  T.eq(cv.testScale, "1.8")
  h.game.combat = true
  ctx:Set("scale", 1.2)
  T.eq(cv.testScale, "1.8", "in combat it waits")
  h.game.combat = false
  h.ns.Guard:FlushQueue()
  T.eq(cv.testScale, "1.2", "and is written when combat ends")
  ctx:Set("scale", nil)
  T.eq(cv.testScale, "1.5", "a reset puts the game's own value back")
  T.eq(ctx:Get("scale"), 1.5)
  cv.testSound = "0" -- the game changed it while the plugin ran (another addon, the game's options)
  h.L:SetEnabled("test.cvar", false)
  T.eq(cv.testSound, "0", "turning the plugin off puts back the value from before its first write")
  T.eq(h.ns.Storage.char.cvars.testSound, nil, "and forgets it")
  h.L:SetEnabled("test.cvar", true)
  T.eq(cv.testSound, "1", "enabling writes the value the player set")
  h.game.combat = true
  h.L:SetEnabled("test.cvar", false)
  T.eq(cv.testSound, "1", "turned off in combat: waits")
  h.game.combat = false
  h.ns.Guard:FlushQueue()
  T.eq(cv.testSound, "0", "and is put back when combat ends")
  local C = h.ns.CVars
  T.eq({ C.FromGame({ type = "toggle" }, "1"), C.FromGame({ type = "range" }, "2.5"), C.FromGame({ type = "select", values = { 1, 2 } }, "2") },
    { true, 2.5, 2 })
  T.eq({ C.ToGame({ type = "toggle" }, false), C.ToGame({ type = "range" }, 3), C.ToGame({ type = "range" }, 0.25) }, { "0", "3", "0.25" })
end)

KeystoneSpec("Host: the profile keys, described once", function(T)
  local h = Host.New()
  local Profile, Storage = h.ns.Profile, h.ns.Storage
  local defaults = Profile.Defaults()
  for _, k in ipairs(Profile.KEYS) do
    T.ok(defaults[k.key] ~= nil, k.key .. " has a default")
    if k.part then T.ok(k.check ~= nil, k.key .. ": a key in a part has an import check") end
  end
  T.eq(Storage.PROFILE_DEFAULTS, defaults, "Storage's defaults are these")
  T.eq(Profile.ResetKeys(), { "settings", "layout", "elements", "ui" })
  local parts = {}
  for _, p in ipairs(Profile.Parts()) do parts[p.id] = p.keys end
  T.eq(parts.plugins, { "plugins", "pins", "adapterFeatures", "skins" })
  T.eq(parts.appearance, { "ui" })
  T.eq(Profile.Steps({ skins = true, ui = true }), { skins = true, rebuild = true, theme = true })

  -- One re-apply path: what each key needs, in order; the plan waits for combat to end.
  local done = {}
  h.ns.Theme.Changed = function() done[#done + 1] = "theme" end
  h.ns.Layout.ApplyAll = function(_, asked) done[#done + 1] = "layout " .. tostring(asked) end
  h.ns.Elements = { ApplyAll = function() done[#done + 1] = "elements" end }
  local rebuild = h.L.Rebuild
  h.L.Rebuild = function(self) done[#done + 1] = "rebuild" return rebuild(self) end
  Profile:Reapply({ ui = true, layout = true, elements = true, settings = true }, { settings = {} })
  T.eq(done, { "theme", "layout true", "elements" })
  done = {}
  h.game.combat = true
  Profile:Reapply({ plugins = true }, {})
  T.eq(done, {}, "in combat the plan waits")
  h.game.combat = false
  h.ns.Guard:FlushQueue()
  T.eq(done, { "rebuild" }, "and is made when combat ends")
end)

KeystoneSpec("Host: presets, the K.Options export and the version", function(T)
  local h = Host.New({ addons = { { name = "Keystone", version = "9.8.7" } } })
  local O = h.K.Options
  T.eq(h.ns.VERSION, "9.8.7", "the version is the TOC's")
  T.eq(h.K.version, "9.8.7")
  for _, name in ipairs({ "Header", "Text", "Texture", "Border", "Element", "Tooltip", "TooltipCombat", "BackgroundOpacity",
    "Visibility", "IdleOpacity", "HoverLight", "ResetPosition", "ItemToggles", "Collect" }) do
    T.ok(type(O[name]) == "function", "K.Options." .. name)
  end
  T.eq(O.BLOCK_FIELDS, nil, "the host's own helpers stay inside")
  T.eq(O.SECTIONS, nil)
  local e = O.Element("xp.bar")
  T.eq({ e.type, e.panel, e.label, e.key }, { "element", "xp.bar", "Look" }, "stores nothing")
  h.game.combat = true
  T.eq({ e.disabled() }, { true, "not in combat" })
  h.game.combat = false
  T.fails(function() O.Element() end, "a panel id is needed")
  -- A panel id from the settings, and the plugin's own reason after the combat check (not in its place).
  local own = O.Element(function(_, get) return get("per") and "a.group1" or "a.one" end,
    { disabled = function(_, get) return get("off") == true, "set Thing to On first" end })
  T.eq(type(own.panel), "function")
  T.eq(own.panel(nil, function(k) return k == "per" end), "a.group1")
  T.eq({ own.disabled(nil, function(k) return k == "off" end) }, { true, "set Thing to On first" }, "the plugin's reason")
  T.eq((own.disabled(nil, function() return false end)), false)
  h.game.combat = true
  T.eq({ own.disabled(nil, function() return false end) }, { true, "not in combat" }, "combat first")
  h.game.combat = false
  T.eq(h.K.Spots("c"), h.ns.Util.Spots("c"))
  T.eq(h.K.Spots("c")[5], { value = "c", text = "Middle" }, "K.Spots: the middle cell in the grid's middle")
  T.eq(#h.K.Spots(), 8, "no middle: the eight outer cells")
  T.eq(h.K.Spots({ value = "fill", text = "The whole area" })[5].text, "The whole area")
  local tc = O.TooltipCombat()
  T.eq({ tc.key, tc.type, tc.default, tc.requires, tc.label }, { "tooltipCombat", "toggle", true, "showTooltip", "Tooltips in combat" })
  local hl = O.HoverLight()
  T.eq({ hl[1].key, hl[2].key, hl[3].key }, { "hoverLight", "hoverStrength", "hoverColor" })
  T.eq({ hl[2].requires, hl[3].requires, hl[2].max }, { "hoverLight", "hoverLight", 1 }, "a share: shown as a percent")
  T.eq(O.HoverLight("hl", { flat = false, refresh = "hover" }).children[1].refresh, "hover")
  T.eq(h.ns.Presets.Keys("hover", "hl"), { on = "hlLight", strength = "hlStrength", color = "hlColor" })
end)

KeystoneSpec("Host: ctx:Tooltip applies Tooltip and Tooltips in combat", function(T)
  local h = Host.New()
  plugin(h, "test.tips", { h.K.Options.Tooltip(), h.K.Options.TooltipCombat() })
  plugin(h, "test.notips", { { key = "x", type = "toggle", default = true } })
  h.L:Rebuild()
  local ctx, other = h:Ctx("test.tips"), h:Ctx("test.notips")
  T.eq(ctx:TooltipSuppressed(), false, "both on")
  h.game.combat = true
  T.eq(ctx:TooltipSuppressed(), false, "in combat with Tooltips in combat on")
  ctx:Set("tooltipCombat", false)
  T.eq(ctx:TooltipSuppressed(), true, "in combat with it off")
  T.eq(other:TooltipSuppressed(), false, "a plugin without the settings shows them")
  h.game.combat = false
  T.eq(ctx:TooltipSuppressed(), false, "out of combat")
  ctx:Set("showTooltip", false)
  T.eq(ctx:TooltipSuppressed(), true, "Tooltip off")
end)

KeystoneSpec("Host: shared helpers for reading the game", function(T)
  local h = Host.New()
  local K, env = h.K, h.env
  T.eq({ K.Num(3), K.Num("3"), K.Str("a"), K.Str(""), K.Str(5) }, { 3, nil, "a", nil, nil })
  T.eq({ K.SafeCall(function(a, b) return b, a, 3, 4, 5 end, 1, 2) }, { 2, 1, 3, 4, 5 })
  T.eq(select("#", K.SafeCall(function() error("x") end)), 0)
  T.eq(K.SafeCall(nil), nil)
  env.C_Texture = { GetAtlasInfo = function(name) if name == "Yes" then return {} end end }
  T.eq({ K.HasAtlas("Yes"), K.HasAtlas("No") }, { true, false })
  env.C_Map = {
    GetBestMapForUnit = function() return 1429 end,
    GetPlayerMapPosition = function() return { GetXY = function() return 0.452, 0.678 end } end,
  }
  T.eq({ K.PlayerMapPosition() }, { 0.452, 0.678, 1429 })
  T.eq(K.Format.Coords(0.452, 0.678), "45.2, 67.8")
  T.eq(K.Format.Coords(0.452, 0.678, 0), "45, 68")
  T.eq(K.Format.Coords(nil, 1), nil)
  env.C_Map.GetBestMapForUnit = function() return nil end
  T.eq(K.PlayerMapPosition(), nil)
  env.RAID_CLASS_COLORS = { PRIEST = { r = 1, g = 1, b = 1 } }
  env.UnitClass = function(unit) if unit == "player" then return "Priest", "PRIEST" end end
  T.eq({ K.ClassColor("player") }, { 1, 1, 1 })
  T.eq({ K.ClassColor("PRIEST") }, { 1, 1, 1 }, "a class file name too")
  T.eq(K.ClassColor("target"), nil)
  T.eq(K.EventValid("X"), nil, "no C_EventUtils: can't say")
  env.C_EventUtils = { IsEventValid = function(ev) return ev == "PLAYER_LOGIN" end }
  T.eq({ K.EventValid("PLAYER_LOGIN"), K.EventValid("NOPE") }, { true, false })
  env.UnitHealthMax = function() return 100 end
  env.UnitGetIncomingHeals = function(_, who) return who and 10 or 25 end
  env.UnitGetTotalAbsorbs = function() return 7 end
  T.eq({ K.HealPrediction("party1") }, { 10, 15, 7, 100 }, "mine, others, absorb, max (the plain totals)")
  env.UnitHealthPercent = function() return 42.4 end
  T.eq({ K.HiddenHealthText("party1", "percent") }, { "%.0f%%", 42.4 })
  T.eq(K.HiddenHealthText("party1", "nope"), nil)
end)

KeystoneSpec("Host: an adapter's implementations and features go through Guard", function(T)
  local h = Host.New()
  h.K:DefineContract("test.cap", { methods = { "Ping" } })
  h.K:NewAdapter("adapter.half", { provides = { "test.cap@1" }, activate = function() return { ["test.cap"] = {} } end })
  h.K:NewAdapter("adapter.feat", {
    features = function() error("features broke") end,
  })
  h.L:Rebuild()
  T.eq(h.L.plan.nodes["adapter.half"].state, "failed")
  T.ok(h.L.failed["adapter.half"]:find("missing: Ping", 1, true), h.L.failed["adapter.half"])
  T.ok(h.L.active["adapter.feat"])
  T.eq(h.L:GetFeatures("adapter.feat"), {}, "features that throw: none")
  local reported = false
  for _, e in ipairs(h.errors) do if e:find("Keystone[adapter.feat] features", 1, true) then reported = true end end
  T.ok(reported, "reported against the adapter")
  T.eq({ h.L:SetFeature("adapter.feat", "x", true) }, { false, "no feature x" })
end)
