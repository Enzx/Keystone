-- Offline-only: the leak test on the offline host (tests/host.lua). A sandbox plugin registers one of each thing
-- plugins register through ctx, and the real plugins and adapters that can load offline are toggled the way the
-- in-game leak test (Keystone_Dev/Sandbox.lua) toggles every running one.
--
-- What loads offline: Keystone_Adapters (the default chat, Prat-3.0, Chattynator and Questie adapters, with stubbed
-- target addons) with a chat consumer from tests/fixtures/ChatProbe.lua. Keystone_XPBar, Keystone_StatusBar, Keystone_UnitFrames,
-- Keystone_ClassicExtras and Keystone_RaidFrames build frames, textures, fonts and secure headers when they enable,
-- which the host does not stub, so they are skipped here: /ks selftest toggles them in the game.
local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""
local Host = assert(loadfile(root .. "Keystone/tests/host.lua"))(root)

local function sandbox(h)
  local P = h.K:NewPlugin("dev.sandbox")
  P.hookCalls, P.scriptCalls, P.cleanups = 0, 0, 0
  local function noop() end
  h.env.ToggleGameMenu = noop
  function P:OnEnable(ctx)
    ctx:RegisterEvent("PLAYER_TARGET_CHANGED", noop)
    ctx:RegisterEvent("BAG_UPDATE", noop, { coalesce = 0.1 })
    ctx:RegisterUnitEvent("UNIT_HEALTH", "player", noop)
    ctx:Listen("KS_DEV_PING", noop)
    ctx:After(60, noop)
    ctx:Ticker(60, noop)
    ctx:Job(function(job) for _ = 1, 10 do job:Check() end end, { label = "sandbox job" })
    ctx:Hook("ToggleGameMenu", function() P.hookCalls = P.hookCalls + 1 end)
    P.probe = P.probe or h.env.CreateFrame("Frame")
    ctx:HookScript(P.probe, "OnShow", function() P.scriptCalls = P.scriptCalls + 1 end)
    ctx:Themed(nil, noop)
    ctx:Provide("dev.sandbox.cap", { Ping = function() return "pong" end })
  end
  function P:OnDisable(ctx)
    ctx:Secure(function() P.cleanups = P.cleanups + 1 end)
  end
  h.L:AddVirtual({ id = "dev.sandbox", version = "1.0.0", provides = { { name = "dev.sandbox.cap", spec = "1" } } })
  return P
end

KeystoneSpec("Leaks: a sandbox plugin toggled 100 times, in and out of combat", function(T)
  local h = Host.New()
  local P = sandbox(h)
  h.L:Rebuild()
  local ctx = h:Ctx("dev.sandbox")
  T.ok(ctx and ctx.active, "sandbox enabled")
  local first = ctx:Counts()
  T.eq(first, {
    listeners = 4, timers = 2, jobs = 1, provided = 1, hooks = 2, hooksInstalled = 2, themed = 1, panelsShown = 0,
    secureQueued = 0, commands = 0,
  }, "two events, a unit event, a message, a timer, a ticker, a job, two hooks, a binding, a capability")
  KeystoneDevRunner.ToggleNodes(T, h.L, { "dev.sandbox" }, 100)
  T.eq(h.game.hooksInstalled, 2, "two real hooks in the game, each installed once")
  T.eq(P.cleanups, 100, "the secure work queued by OnDisable ran on every disable")
  h.env.ToggleGameMenu()
  T.eq(P.hookCalls, 1, "the function hook runs once per call")
  P.probe:Hide()
  P.probe:Show()
  T.eq(P.scriptCalls, 1, "the script hook runs once per show")

  -- Disabled in combat: its cleanup waits for combat to end and survives the teardown.
  h.game.combat = true
  h.L:DisableNode("dev.sandbox", "spec")
  T.eq(ctx:Counts().secureQueued, 1, "the cleanup waits for combat to end")
  T.eq(ctx:Counts().listeners, 0)
  h.game.combat = false
  h.ns.Guard:FlushQueue()
  T.eq(P.cleanups, 101, "and runs when it ends")
  T.eq(ctx:Counts().secureQueued, 0)

  T.eq(h:PendingTimers(), 0, "no timer left to fire")
  h.env.ToggleGameMenu()
  P.probe:Hide()
  P.probe:Show()
  T.eq(P.hookCalls + P.scriptCalls, 2, "hooks do nothing while the plugin is disabled")
  h:Advance(120)
  T.eq(h.errors, {})
end)

-- A plugin that needs chat.frame, so the chat adapters run with a consumer.
-- (a fresh entry per host: the host marks the entries it loaded)
local function probe() return { name = "Keystone_ChatProbe", files = { "Keystone/tests/fixtures/ChatProbe.lua" }, version = "0.1.0",
  meta = { Version = "0.1.0", Dependencies = "Keystone", ["X-Keystone-Id"] = "dev.chatprobe",
    ["X-Keystone-Version"] = "0.1.0", ["X-Keystone-Api"] = "^1.0", ["X-Keystone-Requires"] = "chat.frame@^1" } } end

local CHAT_ADDONS = {
  { label = "default chat" },
  { label = "Prat-3.0", addon = { name = "Prat-3.0", version = "3.9.117" } },
  { label = "Chattynator", addon = { name = "Chattynator", version = "241" } },
}

KeystoneSpec("Leaks: the real plugins and adapters that load offline", function(T)
  for _, chat in ipairs(CHAT_ADDONS) do
    local addons = { Host.Toc("Keystone_Adapters"), probe(), { name = "Questie", version = "12.12.0" } }
    addons[#addons + 1] = chat.addon
    local h = Host.New({ addons = addons, fontFace = "Keystone" })
    local env = h.env
    local lines = {}
    env.NUM_CHAT_WINDOWS = 1
    env.ChatFrame1 = { AddMessage = function(_, text) lines[#lines + 1] = text end }
    env.DEFAULT_CHAT_FRAME = env.ChatFrame1
    local modifiers = {}
    env.Prat = { Addon = { IterateModules = function() return pairs({}) end } }
    env.Chattynator = { API = {
      AddModifier = function(fn) modifiers[#modifiers + 1] = fn end,
      RemoveModifier = function(fn)
        for i = #modifiers, 1, -1 do if modifiers[i] == fn then table.remove(modifiers, i) end end
      end,
    } }
    local updates = 0
    env.Questie = {
      API = { RegisterForQuestUpdates = function() updates = updates + 1 end, RegisterOnReady = function() end },
      db = { profile = { trackerBackdropColor = { r = 0, g = 0, b = 0, a = 1 } } },
    }
    local tracker = { UpdateFormatting = function() end, Update = function() end }
    env.QuestieLoader = { ImportModule = function() return tracker end }
    h:Boot()

    local ids = {}
    for i, id in ipairs(h.L.activeOrder) do ids[i] = id end
    T.ok(h.L.active["dev.chatprobe"], chat.label .. ": the chat consumer runs")
    T.ok(h.L.active["adapter.questie"], chat.label .. ": the Questie adapter runs")
    KeystoneDevRunner.ToggleNodes(T, h.L, ids, 10)
    for _, id in ipairs(ids) do T.ok(h.L.active[id], chat.label .. ": " .. id .. " runs again") end

    -- What the plugins registered outside ctx doesn't stack either: one tag per line, one Questie callback.
    local line
    if chat.addon and chat.addon.name == "Chattynator" then
      T.eq(#modifiers, 1, "one Chattynator modifier")
      local data = { text = "x" }
      modifiers[1](data)
      line = data.text
    else
      env.ChatFrame1:AddMessage("x")
      line = lines[#lines]
    end
    local _, tags = line:gsub("%[probe%]", "")
    T.eq(tags, 1, chat.label .. ": one tag on a line, got " .. line)
    T.eq(updates, 1, "Questie's update callback registered once")
    T.eq(h.errors, {}, chat.label)
  end
end)
