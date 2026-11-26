-- Offline-only: the adapters in Keystone_Adapters (default chat, Prat-3.0, Chattynator, Questie), loaded from their
-- TOC on the offline host (tests/host.lua) with stubbed third-party globals, and run through the real lifecycle.
local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""
local Host = assert(loadfile(root .. "Keystone/tests/host.lua"))(root)

local function stamp(text) return "[t] " .. text end

-- ChatFrame1..n that keep the lines they are given; ChatFrame1 is DEFAULT_CHAT_FRAME.
local function chatFrames(env, n)
  local frames = {}
  env.NUM_CHAT_WINDOWS = n
  for i = 1, n do
    local f = { lines = {} }
    function f:AddMessage(text) self.lines[#self.lines + 1] = text end
    function f:Last() return self.lines[#self.lines] end
    env["ChatFrame" .. i] = f
    frames[i] = f
  end
  env.DEFAULT_CHAT_FRAME = frames[1]
  return frames
end

-- Prat.Addon with two modules (Timestamps on, Fading off).
local function pratStub(env)
  local modules = {}
  local function module(name, on)
    local m = { on = on, db = { profile = { on = on } } }
    function m:IsEnabled() return self.on end
    function m:Enable() self.on = true end
    function m:Disable() self.on = false end
    modules[name] = m
  end
  module("Prat_Timestamps", true)
  module("Prat_Fading", false)
  env.Prat = { Addon = { IterateModules = function() return pairs(modules) end }, db = { profile = { modules = {} } } }
  return modules
end

-- Chattynator.API keeping its modifiers and printed lines; show(text) runs the modifiers over a line.
local function chattyStub(env)
  local api = { modifiers = {}, printed = {} }
  function api.AddModifier(fn) api.modifiers[#api.modifiers + 1] = fn end
  function api.RemoveModifier(fn)
    for i = #api.modifiers, 1, -1 do if api.modifiers[i] == fn then table.remove(api.modifiers, i) end end
  end
  function api.AddMessageToWindowAndTab(window, tab, text) api.printed[#api.printed + 1] = { window, tab, text } end
  function api.show(text)
    local data = { text = text }
    for _, m in ipairs(api.modifiers) do m(data) end
    return data.text
  end
  env.Chattynator = { API = api }
  return api
end

-- Questie.API and Questie.db, the tracker modules the skin refreshes, and fireUpdate / fireReady for Questie's
-- own callbacks.
local function questieStub(env)
  local q = { updates = {}, ready = {}, refreshed = 0 }
  q.API = { isReady = false }
  function q.API.RegisterForQuestUpdates(fn) q.updates[#q.updates + 1] = fn end
  function q.API.RegisterOnReady(fn) q.ready[#q.ready + 1] = fn end
  function q.API.GetQuestObjectiveIconForUnit(guid) return guid == "Creature-1" and "icon" or nil end
  q.db = { profile = {
    trackerFontHeader = "Friz", trackerFontZone = "Friz", trackerFontQuest = "Arial", trackerFontObjective = "Arial",
    trackerBackdropEnabled = false, currentBackdropEnabled = false, trackerBorderEnabled = true,
    currentBorderEnabled = true, trackerBackdropColor = { r = 0, g = 0, b = 0, a = 1 },
  } }
  function q.fireUpdate(...) for _, fn in ipairs(q.updates) do fn(...) end end
  function q.fireReady()
    q.API.isReady = true
    for _, fn in ipairs(q.ready) do fn() end
  end
  local base = {}
  function base:SetBackdropColor(...) self.color = { ... } end
  function base:SetBackdropBorderColor(...) self.border = { ... } end
  q.base = base
  local tracker = { UpdateFormatting = function() q.refreshed = q.refreshed + 1 end, Update = function() end }
  env.QuestieLoader = {
    ImportModule = function(_, name) return name == "TrackerBaseFrame" and { baseFrame = base } or tracker end,
  }
  env.Questie = q
  return q
end

local function host(addons, opts)
  opts = opts or {}
  local list = { Host.Toc("Keystone_Adapters") }
  for _, a in ipairs(addons or {}) do list[#list + 1] = a end
  opts.addons = list
  return Host.New(opts)
end

KeystoneSpec("Adapters: default chat", function(T)
  local h = host()
  local frames = chatFrames(h.env, 3)
  h:Boot()
  T.ok(h.L.active["adapter.blizzardchat"], "the default chat provides chat.frame")
  T.eq(h.L.plan.nodes["adapter.prat"].reason, "Prat-3.0 is not installed")
  local impl = h.R:GetImpl("chat.frame")
  T.ok(h.R:Validate("chat.frame", impl), "the contract's methods")
  T.eq(impl:GetName(), "Default chat")

  impl:AddModifier(stamp)
  impl:AddModifier(stamp)
  frames[1]:AddMessage("hello")
  T.eq(frames[1]:Last(), "[t] hello", "one modifier, added once")
  frames[3]:AddMessage("hi")
  T.eq(frames[3]:Last(), "[t] hi")
  frames[2]:AddMessage("hit")
  T.eq(frames[2]:Last(), "hit", "ChatFrame2 (the combat log) is left alone")
  local wrapper = frames[1].AddMessage
  impl:AddModifier(function() error("boom") end)
  impl:AddModifier(function() return 5 end)
  T.eq(frames[1].AddMessage, wrapper, "a frame is wrapped once")
  frames[1]:AddMessage("a")
  T.eq(frames[1]:Last(), "[t] a", "a failing modifier or one returning no text is skipped")
  impl:RemoveModifier(stamp)
  frames[1]:AddMessage("b")
  T.eq(frames[1]:Last(), "b")
  impl:Print("note")
  T.eq(frames[1]:Last(), "note", "Print writes to the default chat frame")

  impl:AddModifier(stamp)
  h.L:DisableNode("adapter.blizzardchat", "spec")
  frames[1]:AddMessage("after")
  T.eq(frames[1]:Last(), "after", "disabling the adapter drops every modifier")
  T.ok(not h.R:Has("chat.frame"))
  T.eq(h.errors, {})
end)

KeystoneSpec("Adapters: Prat-3.0", function(T)
  local h = host({ { name = "Prat-3.0", version = "3.9.117" } })
  local frames = chatFrames(h.env, 1)
  local modules = pratStub(h.env)
  h:Boot()
  T.eq(h.L.plan.providers["chat.frame"].primary, "adapter.prat")
  T.eq(h.L.plan.nodes["adapter.blizzardchat"].state, "suppressed", "Prat's priority beats the default chat")
  local impl = h.R:GetImpl("chat.frame")
  T.ok(h.R:Validate("chat.frame", impl))
  T.eq(impl:GetName(), "Prat-3.0")
  impl:AddModifier(stamp)
  frames[1]:AddMessage("hi")
  T.eq(frames[1]:Last(), "[t] hi", "Prat draws into the default chat frames")

  local features = h.L:GetFeatures("adapter.prat")
  T.eq(features.Prat_Timestamps.label, "Timestamps")
  T.eq(features.Prat_Fading.label, "Fading")
  T.ok(features.Prat_Timestamps.get())
  T.ok(h.L:SetFeature("adapter.prat", "Prat_Timestamps", false))
  T.ok(not modules.Prat_Timestamps.on, "the module is disabled")
  T.eq(h.env.Prat.db.profile.modules.Prat_Timestamps, 2, "as Prat's own options store it")
  T.eq(modules.Prat_Timestamps.db.profile.on, false)
  T.eq(h.ns.Storage.profile.adapterFeatures["adapter.prat"], { Prat_Timestamps = false })

  modules.Prat_Timestamps.on = true
  h.L:DisableNode("adapter.prat", "spec")
  frames[1]:AddMessage("plain")
  T.eq(frames[1]:Last(), "plain", "disabling drops the modifiers")
  h.L:Apply()
  T.ok(h.L.active["adapter.prat"])
  T.ok(not modules.Prat_Timestamps.on, "the stored choice is applied again on enable")
  T.eq(h.errors, {})
end)

KeystoneSpec("Adapters: Prat-3.0 out of range or without its API", function(T)
  local h = host({ { name = "Prat-3.0", version = "4.0.0" } })
  chatFrames(h.env, 1)
  pratStub(h.env)
  h:Boot()
  local st = h.L.plan.nodes["adapter.prat"]
  T.eq(st.state, "blocked")
  T.ok(st.reason:find("outside the supported range >=3.9 <4", 1, true), st.reason)
  T.ok(h.L.active["adapter.blizzardchat"], "the default chat takes over")

  h = host({ { name = "Prat-3.0", version = "3.9.117" } })
  chatFrames(h.env, 1)
  h:Boot()
  st = h.L.plan.nodes["adapter.prat"]
  T.eq(st.state, "inactive")
  T.eq(st.reason, "Detection found no usable API")
end)

KeystoneSpec("Adapters: Chattynator", function(T)
  local h = host({ { name = "Chattynator", version = "241" } })
  chatFrames(h.env, 1)
  local api = chattyStub(h.env)
  h:Boot()
  T.eq(h.L.plan.providers["chat.frame"].primary, "adapter.chattynator")
  local impl = h.R:GetImpl("chat.frame")
  T.ok(h.R:Validate("chat.frame", impl))
  T.eq(impl:GetName(), "Chattynator")
  impl:AddModifier(stamp)
  impl:AddModifier(stamp)
  T.eq(#api.modifiers, 1, "one Chattynator modifier per function")
  T.eq(api.show("hi"), "[t] hi")
  impl:AddModifier(function() error("boom") end)
  T.eq(api.show("hi"), "[t] hi", "a failing modifier leaves the line as it is")
  impl:RemoveModifier(stamp)
  T.eq(#api.modifiers, 1)
  T.eq(api.show("hi"), "hi")
  impl:Print("note")
  T.eq(api.printed, { { 1, 1, "note" } }, "Print goes to Chattynator's first window and tab")
  impl:AddModifier(stamp)
  h.L:DisableNode("adapter.chattynator", "spec")
  T.eq(#api.modifiers, 0, "disabling removes every modifier from Chattynator")

  h = host({ { name = "Chattynator", version = "241" } })
  chatFrames(h.env, 1)
  chattyStub(h.env).RemoveModifier = nil
  h:Boot()
  T.eq(h.L.plan.nodes["adapter.chattynator"].state, "inactive", "detect needs both modifier functions")
  h = host({ { name = "Chattynator", version = "199" } })
  chatFrames(h.env, 1)
  chattyStub(h.env)
  h:Boot()
  T.eq(h.L.plan.nodes["adapter.chattynator"].state, "blocked", "older than the supported range")
end)

KeystoneSpec("Adapters: Prat-3.0 and Chattynator together", function(T)
  local h = host({ { name = "Prat-3.0", version = "3.9.117" }, { name = "Chattynator", version = "241" } })
  chatFrames(h.env, 1)
  pratStub(h.env)
  chattyStub(h.env)
  h:Boot()
  T.eq(h.L.plan.providers["chat.frame"].primary, "adapter.chattynator", "same priority: the id decides")
  T.eq(h.L.plan.nodes["adapter.prat"].state, "suppressed")
  local issue
  for _, i in ipairs(h.L.plan.issues) do if i.kind == "exclusive" then issue = i end end
  T.ok(issue, "the known conflict is reported")
  T.eq(issue.keep, "Chattynator")
  T.eq(issue.fix[1].addon, "Prat-3.0")
  h.L:Pin("chat.frame", "adapter.prat")
  T.eq(h.L.plan.providers["chat.frame"].primary, "adapter.prat", "a pin wins")
  T.ok(h.L.active["adapter.prat"] and not h.L.active["adapter.chattynator"])
  T.eq(h.R:GetImpl("chat.frame"):GetName(), "Prat-3.0")
  T.eq(h.errors, {})
end)

KeystoneSpec("Adapters: Questie", function(T)
  local h = host({ { name = "Questie", version = "12.12.0" } }, { fontFace = "Keystone" })
  chatFrames(h.env, 1)
  local q = questieStub(h.env)
  h:Boot()
  T.ok(h.L.active["adapter.questie"])
  local impl = h.R:GetImpl("quest.db")
  T.ok(h.R:Validate("quest.db", impl))
  T.eq(impl:GetName(), "Questie")
  T.eq(#q.updates, 1)
  T.eq(#q.ready, 1)

  local got = {}
  local token = impl:OnQuestUpdate(function(...) got[#got + 1] = { ... } end)
  impl:OnQuestUpdate(function() error("boom") end)
  q.fireUpdate(42, 1, "progress")
  T.eq(got, { { 42, 1, "progress" } }, "a listener hears Questie's update; a failing one stops nothing")
  impl:Off(token)
  q.fireUpdate(43, 1, "progress")
  T.eq(#got, 1, "Off removes it")

  T.ok(not impl:IsReady())
  local ready = 0
  T.ok(impl:OnReady(function() ready = ready + 1 end) ~= nil, "a token while Questie is not ready")
  q.fireReady()
  T.eq(ready, 1)
  T.ok(impl:IsReady())
  q.fireReady()
  T.eq(ready, 1, "a ready listener is called once")
  T.eq(impl:OnReady(function() ready = ready + 10 end), nil, "once ready, no token")
  T.eq(ready, 11, "and the listener runs at once")
  T.eq(impl:GetObjectiveIconForUnit("Creature-1"), "icon")

  local db = q.db.profile
  T.eq(db.trackerFontHeader, "Keystone title", "the skin sets the tracker fonts")
  T.eq(db.trackerFontObjective, "Keystone body")
  T.eq(db.trackerBorderEnabled, false)
  T.eq(db.trackerBackdropColor, { r = 0.1, g = 0.11, b = 0.12, a = 0.8 })
  T.ok(q.refreshed >= 1, "and refreshes the tracker")
  T.eq(q.base.color, { 0.1, 0.11, 0.12, 0.8 })

  impl:OnQuestUpdate(function() got[#got + 1] = "late" end)
  h.L:DisableNode("adapter.questie", "spec")
  q.fireUpdate(44, 1, "progress")
  T.eq(#got, 1, "disabling drops the listeners")
  T.eq(db.trackerFontHeader, "Friz", "and writes Questie's own settings back")
  T.eq(db.trackerBorderEnabled, true)
  T.eq(db.trackerBackdropColor, { r = 0, g = 0, b = 0, a = 1 })
  h.L:Apply()
  T.ok(h.L.active["adapter.questie"])
  T.eq(#q.updates, 1, "enabling again adds no second callback to Questie")
  T.eq(h.errors, {})
end)

KeystoneSpec("Adapters: Questie's version range", function(T)
  for version, want in pairs({ ["9.5.0"] = "blocked", ["10.0.0"] = "active", ["12.12.0"] = "active", ["13.0.0"] = "blocked" }) do
    local h = host({ { name = "Questie", version = version } })
    chatFrames(h.env, 1)
    questieStub(h.env)
    h:Boot()
    T.eq(h.L.plan.nodes["adapter.questie"].state, want, "Questie " .. version)
  end
end)
