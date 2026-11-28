-- In-game leak test: a sandbox plugin registers one of each thing plugins register through ctx (events, a unit
-- event, a message, timers, a job, both kinds of hook, a panel with a visibility rule, a theme binding, a provided
-- capability) and queues secure work from OnDisable. Toggling it 100 times must leave nothing behind, must not
-- stack hooks and must not grow memory noticeably. Then every real plugin and adapter running in this session is
-- toggled the same way (KeystoneDevRunner.ToggleNodes). Run it out of combat: secure work then runs at once.
-- Offline, Keystone/tests/specs/Leaks.lua runs the same checks on the plugins and adapters that load there.
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("dev.sandbox")
P.title = "Dev sandbox"
P.hookCalls = 0
P.scriptCalls = 0
P.cleanups = 0

local function noop() end

function P:OnEnable(ctx)
  ctx:RegisterEvent("PLAYER_TARGET_CHANGED", noop)
  ctx:RegisterEvent("BAG_UPDATE", noop, { coalesce = 0.1 })
  ctx:RegisterUnitEvent("UNIT_HEALTH", "player", noop)
  ctx:Listen("KS_DEV_PING", noop)
  ctx:After(60, noop)
  ctx:Ticker(60, noop)
  ctx:Job(function(job) for _ = 1, 10 do job:Check() end end, { label = "sandbox job" })
  ctx:Hook("ToggleGameMenu", function() P.hookCalls = P.hookCalls + 1 end)
  -- A frame of the plugin's own, made once: the hook on it must be installed once however often the plugin enables.
  P.probe = P.probe or CreateFrame("Frame")
  ctx:HookScript(P.probe, "OnShow", function() P.scriptCalls = P.scriptCalls + 1 end)
  ctx:Panel("dev.sandbox", { title = "Dev sandbox", chrome = false, default = { point = "CENTER", x = 0, y = 0, w = 1, h = 1 } })
  ctx:SetPanelVisibility("dev.sandbox", "[combat] hide; show")
  ctx:Themed(nil, noop)
  ctx:Provide("dev.sandbox.cap", { Ping = function() return "pong" end })
end

function P:OnDisable(ctx)
  ctx:Secure(function() P.cleanups = P.cleanups + 1 end)
end

KeystoneSpec("Leak test: toggle a plugin 100 times", function(T, ns)
  T.ok(not InCombatLockdown(), "run the self-test out of combat")
  local L = ns.Lifecycle
  L:AddVirtual({ id = "dev.sandbox", title = "Dev sandbox", version = "1.0.0", provides = { { name = "dev.sandbox.cap", spec = "1" } } })
  L:Rebuild()
  T.eq(L.plan.nodes["dev.sandbox"].state, "active", "sandbox resolves")
  local ctx = L.contexts["dev.sandbox"]
  T.ok(ctx and ctx.active, "sandbox enabled")
  local first = ctx:Counts()
  T.eq(first.listeners, 4, "two events, a unit event and a message")
  T.eq(first.timers, 2, "a timer and a ticker")
  T.eq(first.jobs, 1)
  T.eq(first.provided, 1)
  T.eq(first.hooks, 2, "a function hook and a script hook")
  T.eq(first.panelsShown, 1, "the panel is on screen")
  T.eq(first.themed, 1)
  T.eq(ctx:UseRaw("dev.sandbox.cap"):Ping(), "pong")
  T.ok(ctx:HasMethod("dev.sandbox.cap", "Ping") and not ctx:HasMethod("dev.sandbox.cap", "Pong"), "HasMethod")

  local cleanups = P.cleanups
  collectgarbage("collect")
  local mem0 = collectgarbage("count")
  for _ = 1, 100 do
    L:DisableNode("dev.sandbox", "leak test")
    L:EnableNode("dev.sandbox")
  end
  local again = ctx:Counts()
  T.eq(again, first, "same resources after 100 re-enables (nothing stacked)")
  T.eq(again.hooksInstalled, 2, "two real hooks, each installed once")
  P.probe:Hide()
  local calls = P.scriptCalls
  P.probe:Show()
  T.eq(P.scriptCalls, calls + 1, "the script hook runs once per show, not once per enable")
  L:DisableNode("dev.sandbox", "leak test")
  T.eq(P.cleanups, cleanups + 101, "the secure work queued by OnDisable ran on every disable")
  local after = ctx:Counts()
  T.eq(after, {
    listeners = 0, timers = 0, jobs = 0, provided = 0, hooks = 0, hooksInstalled = 2, themed = 0,
    panelsShown = 0, secureQueued = 0, commands = 0,
  }, "nothing left after disable")
  T.ok(not ns.Registry:Has("dev.sandbox.cap"), "provider removed")
  P.probe:Hide()
  calls = P.scriptCalls
  P.probe:Show()
  T.eq(P.scriptCalls, calls, "the script hook does nothing while the plugin is disabled")
  P.probe:Hide()
  collectgarbage("collect")
  local growthKB = collectgarbage("count") - mem0
  T.ok(growthKB < 256, ("memory grew %.0f KB over 100 toggles"):format(growthKB))
  L:RemoveVirtual("dev.sandbox")
end, { ingame = true })

-- A plugin that declares a capability with a contract and never provides it fails like a plugin whose OnEnable
-- threw: OnDisable runs, its registrations are torn down, and nothing is wired to it.
local S = K:NewPlugin("dev.sandbox.strict")
S.title = "Dev sandbox (strict)"
S.disables = 0
function S:OnEnable(ctx) ctx:RegisterEvent("PLAYER_TARGET_CHANGED", noop) end
function S:OnDisable() S.disables = S.disables + 1 end

KeystoneSpec("A declared capability with a contract must be provided", function(T, ns)
  local L, R, id = ns.Lifecycle, ns.Registry, "dev.sandbox.strict"
  R:DefineContract("dev.sandbox.strict", { methods = { "Ping" } })
  local disables = S.disables
  L:AddVirtual({ id = id, title = S.title, version = "1.0.0", provides = { { name = "dev.sandbox.strict", spec = "1" } } })
  -- The failure is logged, as it should be; the test keeps that line out of the player's log (and the report).
  local Telemetry, heard = ns.Telemetry, 0
  local log = Telemetry.Log
  Telemetry.Log = function(self, level, source, msg, ...)
    if source == id then heard = heard + 1 return end
    return log(self, level, source, msg, ...)
  end
  local ok, err = pcall(L.Rebuild, L)
  Telemetry.Log = log
  assert(ok, err)
  T.ok(heard > 0, "the failure is logged")
  T.eq(L.plan.nodes[id].state, "failed", "the node failed")
  T.ok(L.failed[id] and L.failed[id]:find("dev.sandbox.strict@1", 1, true), "the reason names the capability")
  T.eq(S.disables, disables + 1, "OnDisable ran once to undo OnEnable")
  T.eq(L.contexts[id]:Counts().listeners, 0, "its event was unregistered")
  T.ok(not R:Has("dev.sandbox.strict"), "nothing provides it")
  L.failed[id] = nil
  R.contracts["dev.sandbox.strict"] = nil
  L:RemoveVirtual(id)
end, { ingame = true })

-- The real plugins and adapters as they run in this session (the dev sandboxes left out): each one is disabled and
-- enabled three times, must leave nothing behind and must stack nothing. Afterwards the same ones run as before.
KeystoneSpec("Leak test: toggle every running plugin and adapter", function(T, ns)
  T.ok(not InCombatLockdown(), "run the self-test out of combat")
  local L = ns.Lifecycle
  local ids = {}
  for _, id in ipairs(L.activeOrder) do
    if not id:find("^dev%.") then ids[#ids + 1] = id end
  end
  T.ok(#ids > 0, "something runs")
  KeystoneDevRunner.ToggleNodes(T, L, ids, 3)
  for _, id in ipairs(ids) do T.ok(L.active[id], id .. " runs again") end
end, { ingame = true })
