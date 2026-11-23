-- In-game leak test: a sandbox plugin registers one of everything; toggling it 100 times must leave
-- no listeners, timers, providers or theme bindings behind and must not grow memory noticeably.
local K = LibStub("Keystone-1.0")
local P = K:NewPlugin("dev.sandbox")
P.title = "Dev sandbox"
P.hookCalls = 0

local function noop() end

function P:OnEnable(ctx)
  ctx:RegisterEvent("PLAYER_TARGET_CHANGED", noop)
  ctx:RegisterEvent("BAG_UPDATE", noop, { coalesce = 0.1 })
  ctx:RegisterUnitEvent("UNIT_HEALTH", "player", noop)
  ctx:Listen("KS_DEV_PING", noop)
  ctx:After(60, noop)
  ctx:Ticker(60, noop)
  ctx:Hook("ToggleGameMenu", function() P.hookCalls = P.hookCalls + 1 end)
  ctx:Themed(nil, noop)
  ctx:Provide("dev.sandbox.cap", { Ping = function() return "pong" end })
end

KeystoneSpec("Leak test: toggle a plugin 100 times", function(T, ns)
  local L = ns.Lifecycle
  L:AddVirtual({ id = "dev.sandbox", title = "Dev sandbox", version = "1.0.0", provides = { { name = "dev.sandbox.cap", spec = "1" } } })
  L:Rebuild()
  T.eq(L.plan.nodes["dev.sandbox"].state, "active", "sandbox resolves")
  local ctx = L.contexts["dev.sandbox"]
  T.ok(ctx and ctx.active, "sandbox enabled")
  local first = ctx:Counts()
  T.ok(first.listeners >= 4, "listeners registered")
  T.eq(first.provided, 1)
  T.eq(ctx:UseRaw("dev.sandbox.cap"):Ping(), "pong")

  T.eq(first.hooks, 1)

  collectgarbage("collect")
  local mem0 = collectgarbage("count")
  for _ = 1, 100 do
    L:DisableNode("dev.sandbox", "leak test")
    L:EnableNode("dev.sandbox")
  end
  local again = ctx:Counts()
  T.eq(again, first, "same resources after 100 re-enables (nothing stacked)")
  T.eq(again.hooksInstalled, 1, "one real hook, installed once")
  L:DisableNode("dev.sandbox", "leak test")
  local after = ctx:Counts()
  T.eq(after, { listeners = 0, timers = 0, provided = 0, hooks = 0, hooksInstalled = 1, themed = 0 }, "nothing left after disable")
  T.ok(not ns.Registry:Has("dev.sandbox.cap"), "provider removed")
  collectgarbage("collect")
  local growthKB = collectgarbage("count") - mem0
  T.ok(growthKB < 256, ("memory grew %.0f KB over 100 toggles"):format(growthKB))
  L:RemoveVirtual("dev.sandbox")
end, { ingame = true })
