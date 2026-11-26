-- Offline-only: contracts, the capability proxy and contracts plugins define, on the offline host (tests/host.lua).
local root = debug.getinfo(1, "S").source:match("^@(.-)Keystone[/\\]tests[/\\]specs[/\\][^/\\]+%.lua$") or ""
local Host = assert(loadfile(root .. "Keystone/tests/host.lua"))(root)

-- The error K:DefineContract raised, or nil.
local function defineError(h, name, def)
  local ok, err = pcall(function() h.K:DefineContract(name, def) end)
  return not ok and tostring(err) or nil
end

KeystoneSpec("Contracts: K:DefineContract checks the definition", function(T)
  local h = Host.New()
  local function refused(name, def, text)
    local err = defineError(h, name, def)
    T.ok(err and err:find(text, 1, true), ("%s: expected an error with %q, got %s"):format(tostring(name), text, tostring(err)))
  end
  refused("bad name!", { methods = {} }, "capability name")
  refused(nil, { methods = {} }, "capability name")
  refused("map.pins", nil, "needs a definition table")
  refused("map.pins", { major = 1, methods = {} }, "unknown field 'major'")
  refused("map.pins", { events = {}, methods = {} }, "unknown field 'events'")
  refused("map.pins", { exclusive = "yes" }, "exclusive must be a boolean")
  refused("map.pins", { methods = "AddPin" }, "methods must be a table")
  refused("map.pins", { methods = { "AddPin", x = "RemovePin" } }, "methods must be a list")
  refused("map.pins", { methods = { "Add Pin" } }, "is not a Lua name")
  refused("map.pins", { methods = { "AddPin", "AddPin" } }, "listed twice")
  refused("chat.frame", { exclusive = true, methods = { "AddModifier", "RemoveModifier", "Print", "GetName" } }, "built into Keystone")
  T.eq(h.R.contracts["map.pins"], nil, "nothing refused was stored")

  local gen = h.R.contractGen
  local def = { exclusive = true, methods = { "AddPin", "RemovePin" }, description = "Map pins." }
  T.eq(defineError(h, "map.pins", def), nil, "a valid definition")
  T.eq(h.R.contractGen, gen + 1)
  def.methods[3] = "Changed"
  T.eq(h.R.contracts["map.pins"].methods, { "AddPin", "RemovePin" }, "the registry keeps its own copy")
  T.eq(defineError(h, "map.pins", { exclusive = true, methods = { "RemovePin", "AddPin" }, description = "Map pins." }), nil,
    "the same definition again (another provider) is fine")
  T.eq(h.R.contractGen, gen + 1, "and changes nothing")
  refused("map.pins", { exclusive = false, methods = { "AddPin", "RemovePin" }, description = "Map pins." }, "already defined differently")
  refused("map.pins", { exclusive = true, methods = { "AddPin" }, description = "Map pins." }, "already defined differently")
  T.ok(h.R.contracts["map.pins"].exclusive)

  -- The error points at the plugin's line, not at the API.
  local err = defineError(h, "x", { bogus = true })
  T.ok(err:find("tests[/\\]specs[/\\]Contracts%.lua:%d+:"), err)
end)

KeystoneSpec("Contracts: the built-in contracts", function(T)
  local h = Host.New()
  for _, name in ipairs({ "chat.frame", "quest.db", "xp.display", "media.pack" }) do
    local c = h.R.contracts[name]
    T.ok(c and c.builtin, name .. " is built in")
    T.eq(c.major, nil, name .. " has no major")
    T.eq(c.events, nil, name .. " has no events")
  end
  T.ok(h.R.contracts["chat.frame"].exclusive and h.R.contracts["quest.db"].exclusive)
  T.ok(not h.R.contracts["xp.display"].exclusive and not h.R.contracts["media.pack"].exclusive)
end)

-- A provider of test.cap (contract: Ping) with an extra method, and a consumer that runs what the spec gives it.
local function capHost()
  local h = Host.New()
  h.K:DefineContract("test.cap", { methods = { "Ping" } })
  local provider = h.K:NewPlugin("test.provider")
  function provider:OnEnable(ctx)
    ctx:Provide("test.cap", { Ping = function(_, x) return "pong " .. tostring(x) end, Extra = function() return "extra" end })
  end
  local consumer = h.K:NewPlugin("test.consumer")
  function consumer:OnEnable(ctx) if consumer.run then consumer.run(ctx) end end
  h.L:AddVirtual({ id = "test.provider", version = "1.0.0", provides = { { name = "test.cap", spec = "1" } } })
  h.L:AddVirtual({ id = "test.consumer", version = "1.0.0", requires = { { name = "test.cap", spec = "^1" } } })
  return h, consumer
end

KeystoneSpec("Contracts: the proxy answers only declared methods", function(T)
  local h, consumer = capHost()
  local seen
  consumer.run = function(ctx) seen = ctx:Use("test.cap"):Ping(7) end
  h.L:Rebuild()
  T.eq(seen, "pong 7", "a declared method reaches the provider")
  T.ok(h.L.active["test.consumer"])
  local ctx = h:Ctx("test.consumer")
  local proxy = ctx:Use("test.cap")
  local ok, err = pcall(function() return proxy:Extra() end)
  T.ok(not ok and tostring(err):find("Extra is not a method of the test.cap contract", 1, true), tostring(err))
  T.ok(not pcall(function() return proxy.Pong end), "reading an undeclared name raises too")
  T.ok(ctx:HasMethod("test.cap", "Extra"), "HasMethod sees the provider's extra method")
  T.ok(not ctx:HasMethod("test.cap", "Pong"))
  T.eq(ctx:UseRaw("test.cap"):Extra(), "extra", "which is called on UseRaw")
  T.fails(function() proxy.Ping = nil end, "the proxy is read-only")
end)

KeystoneSpec("Contracts: an undeclared method fails the plugin through Guard", function(T)
  local h, consumer = capHost()
  consumer.run = function(ctx) ctx:Use("test.cap"):Extra() end
  h.L:Rebuild()
  T.eq(h.L.plan.nodes["test.consumer"].state, "failed")
  T.ok(h.L.failed["test.consumer"]:find("OnEnable raised an error", 1, true), h.L.failed["test.consumer"])
  T.ok(h.L.failed["test.consumer"]:find("Extra is not a method", 1, true), "the reason says which method")
  local reported = false
  for _, e in ipairs(h.errors) do if e:find("Keystone[test.consumer]", 1, true) then reported = true end end
  T.ok(reported, "reported to the error handler with the plugin's id")
  T.ok(h.L.active["test.provider"], "the provider keeps running")
end)

KeystoneSpec("Contracts: no contract, no provider", function(T)
  local h = Host.New()
  local p = h.K:NewPlugin("test.lone")
  p.OnEnable = function() end
  h.L:AddVirtual({ id = "test.lone", version = "1.0.0" })
  h.L:Rebuild()
  local ctx = h:Ctx("test.lone")
  local ok, err = pcall(function() return ctx:Use("unit.frames"):Anything() end)
  T.ok(not ok and tostring(err):find("unit.frames has no contract", 1, true), tostring(err))
  -- A declared method with nothing providing the capability does nothing and is logged once.
  local logs = #h.ns.Telemetry.logs
  T.eq(ctx:Use("chat.frame"):Print("hi"), nil)
  ctx:Use("chat.frame"):Print("again")
  T.eq(#h.ns.Telemetry.logs, logs + 1, "one warning")
  T.ok(h.ns.Telemetry.logs[#h.ns.Telemetry.logs].msg:find("nothing provides chat.frame", 1, true))
end)

-- Two load-on-demand plugins bring an exclusive capability whose contract only they define, and a third requires
-- it. The first resolve can't know it is exclusive; loading the first provider defines the contract, and the next
-- pass gives the capability one provider before the other one ever enables.
KeystoneSpec("Contracts: a plugin defines an exclusive contract", function(T)
  local enabled = {}
  local function provider(id, priority)
    local addon = "Test_" .. id
    return {
      name = addon, version = "1.0.0", enabled = true,
      meta = { ["X-Keystone-Id"] = id, ["X-Keystone-Version"] = "1.0.0", ["X-Keystone-Provides"] = "test.pins@1",
        ["X-Keystone-Priority"] = tostring(priority) },
      load = function(h)
        h.K:DefineContract("test.pins", { exclusive = true, methods = { "Add" }, description = "Pins." })
        local P = h.K:NewPlugin(id)
        function P:OnEnable(ctx)
          enabled[id] = (enabled[id] or 0) + 1
          ctx:Provide("test.pins", { Add = function() return id end })
        end
      end,
    }
  end
  local used
  local h = Host.New({ addons = {
    provider("test.a", 40), provider("test.b", 60),
    { name = "Test_c", version = "1.0.0",
      meta = { ["X-Keystone-Id"] = "test.c", ["X-Keystone-Version"] = "1.0.0", ["X-Keystone-Requires"] = "test.pins@^1" },
      load = function(hh)
        local P = hh.K:NewPlugin("test.c")
        function P:OnEnable(ctx) used = ctx:Use("test.pins"):Add() end
      end },
  } })
  h:Boot()
  T.ok(h.R.contracts["test.pins"] and h.R.contracts["test.pins"].exclusive, "the contract is defined")
  T.eq(h.L.plan.nodes["test.a"].state, "suppressed", "the lower priority provider is suppressed")
  T.eq(h.L.plan.nodes["test.b"].state, "active")
  T.eq(enabled, { ["test.b"] = 1 }, "the suppressed provider never enabled")
  T.eq(used, "test.b", "the consumer uses the one provider")
  T.ok(h.L.active["test.c"])
  T.eq(h.errors, {})
end)
