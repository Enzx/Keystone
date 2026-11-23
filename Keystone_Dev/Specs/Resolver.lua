-- Resolver scenarios: manifests + policy in, expected plan out.
local function node(id, t)
  t = t or {}
  t.id = id
  t.kind = t.kind or "plugin"
  t.provides = t.provides or {}
  t.requires = t.requires or {}
  t.optional = t.optional or {}
  t.conflicts = t.conflicts or {}
  return t
end
local function cap(name, spec) return { name = name, spec = spec } end
local function resolve(ns, nodes, extra)
  local input = { nodes = nodes, pins = {}, contracts = {}, coreVersion = "1.0.0", flavor = "classic" }
  for k, v in pairs(extra or {}) do input[k] = v end
  return ns.Resolver.Resolve(input)
end
local function state(plan, id) return plan.nodes[id] and plan.nodes[id].state end

KeystoneSpec("Resolver: dependency order", function(T, ns)
  local plan = resolve(ns, {
    node("ui", { requires = { cap("core.data", "^1") } }),
    node("data", { provides = { cap("core.data", "1") } }),
    node("extra", { optional = { cap("ui.thing") } }),
  })
  T.eq(plan.order, { "data", "extra", "ui" })
  T.eq(plan.deps.ui, { "data" })
end)

KeystoneSpec("Resolver: missing requirement blocks transitively", function(T, ns)
  local plan = resolve(ns, {
    node("a", { requires = { cap("missing", "^1") }, provides = { cap("a.cap", "1") } }),
    node("b", { requires = { cap("a.cap", "^1") } }),
    node("c"),
  })
  T.eq(state(plan, "a"), "blocked")
  T.eq(state(plan, "b"), "blocked")
  T.eq(state(plan, "c"), "active")
  T.ok(plan.nodes.a.reason:find("nothing provides"), plan.nodes.a.reason)
end)

KeystoneSpec("Resolver: version mismatch", function(T, ns)
  local plan = resolve(ns, {
    node("helper", { requires = { cap("map.pins", "^2") } }),
    node("map", { provides = { cap("map.pins", "1") } }),
  })
  T.eq(state(plan, "helper"), "blocked")
  T.ok(plan.nodes.helper.reason:find("available: map"), plan.nodes.helper.reason)
end)

KeystoneSpec("Resolver: exclusive by priority, then pin", function(T, ns)
  local contracts = { ["chat.frame"] = { exclusive = true } }
  local nodes = {
    node("adapter.blizz", { kind = "adapter", priority = 10, provides = { cap("chat.frame", "1") } }),
    node("adapter.prat", { kind = "adapter", priority = 60, provides = { cap("chat.frame", "1") } }),
    node("adapter.chatty", { kind = "adapter", priority = 60, provides = { cap("chat.frame", "1") } }),
    node("stamps", { requires = { cap("chat.frame", "^1") } }),
  }
  local plan = resolve(ns, nodes, { contracts = contracts })
  T.eq(plan.providers["chat.frame"].primary, "adapter.chatty", "tie broken alphabetically")
  T.eq(state(plan, "adapter.prat"), "suppressed")
  T.eq(state(plan, "adapter.blizz"), "suppressed")
  T.eq(state(plan, "stamps"), "active")
  plan = resolve(ns, nodes, { contracts = contracts, pins = { ["chat.frame"] = "adapter.prat" } })
  T.eq(plan.providers["chat.frame"].primary, "adapter.prat")
  T.ok(plan.nodes["adapter.chatty"].reason:find("your pin"))
end)

KeystoneSpec("Resolver: cycles", function(T, ns)
  local plan = resolve(ns, {
    node("x", { provides = { cap("x", "1") }, requires = { cap("y", "^1") } }),
    node("y", { provides = { cap("y", "1") }, requires = { cap("x", "^1") } }),
    node("z", { requires = { cap("x", "^1") } }),
  })
  T.eq(state(plan, "x"), "blocked")
  T.eq(state(plan, "y"), "blocked")
  T.eq(state(plan, "z"), "blocked", "dependents of a cycle are blocked too")
  T.ok(plan.nodes.x.reason:find("cycle"))
end)

KeystoneSpec("Resolver: eligibility", function(T, ns)
  local plan = resolve(ns, {
    node("off", { enabled = false }),
    node("retailonly", { flavors = { retail = true } }),
    node("newapi", { api = "^2" }),
    node("gone", { available = false, unavailableReason = "Foo is not loaded" }),
    node("broken", { manifestErrors = { "bad id" } }),
    node("essential", { essential = true }),
  }, { safeMode = false })
  T.eq(state(plan, "off"), "disabled")
  T.eq(state(plan, "retailonly"), "blocked")
  T.eq(state(plan, "newapi"), "blocked")
  T.eq(state(plan, "gone"), "inactive")
  T.eq(state(plan, "broken"), "failed")
  plan = resolve(ns, { node("normal"), node("essential", { essential = true }) }, { safeMode = true })
  T.eq(state(plan, "normal"), "disabled")
  T.eq(state(plan, "essential"), "active")
end)

KeystoneSpec("Resolver: declared conflicts", function(T, ns)
  local plan = resolve(ns, {
    node("a", { priority = 70, conflicts = { { kind = "plugin", target = "b" } } }),
    node("b", { priority = 50 }),
    node("c", { conflicts = { { kind = "addon", target = "SomeAddon" } } }),
  }, { loadedAddons = { SomeAddon = true } })
  T.eq(state(plan, "a"), "active")
  T.eq(state(plan, "b"), "suppressed")
  T.eq(state(plan, "c"), "blocked")
end)

KeystoneSpec("Resolver: pin to an unloaded addon makes a reload plan", function(T, ns)
  local contracts = { ["chat.frame"] = { exclusive = true } }
  local plan = resolve(ns, {
    node("adapter.prat", { kind = "adapter", priority = 60, provides = { cap("chat.frame", "1") }, available = false,
      unavailableReason = "not loaded", target = { addon = "Prat-3.0", installed = true, loaded = false } }),
    node("adapter.chatty", { kind = "adapter", priority = 60, provides = { cap("chat.frame", "1") },
      target = { addon = "Chattynator", installed = true, loaded = true } }),
  }, { contracts = contracts, pins = { ["chat.frame"] = "adapter.prat" } })
  T.eq(state(plan, "adapter.prat"), "reload")
  T.eq(state(plan, "adapter.chatty"), "active", "keeps working until the reload")
  T.eq(plan.reloadActions, {
    { op = "enable", addon = "Prat-3.0", reason = "Pinned provider of chat.frame" },
    { op = "disable", addon = "Chattynator", reason = "Replaced by Prat-3.0 for chat.frame" },
  })
end)

KeystoneSpec("Resolver: known conflicts suggest a fix", function(T, ns)
  local contracts = { ["chat.frame"] = { exclusive = true } }
  local plan = resolve(ns, {
    node("adapter.prat", { kind = "adapter", priority = 60, provides = { cap("chat.frame", "1") },
      target = { addon = "Prat-3.0", installed = true, loaded = true } }),
    node("adapter.chatty", { kind = "adapter", priority = 60, provides = { cap("chat.frame", "1") },
      target = { addon = "Chattynator", installed = true, loaded = true } }),
  }, {
    contracts = contracts, pins = { ["chat.frame"] = "adapter.chatty" },
    loadedAddons = { ["Prat-3.0"] = true, Chattynator = true },
    knownConflicts = { { kind = "exclusive", capability = "chat.frame", addons = { "Prat-3.0", "Chattynator" }, note = "both replace chat" } },
  })
  T.eq(#plan.issues, 1)
  T.eq(plan.issues[1].keep, "Chattynator")
  T.eq(plan.issues[1].fix[1].addon, "Prat-3.0")
end)

KeystoneSpec("Resolver: duplicate ids fail", function(T, ns)
  local plan = resolve(ns, { node("dup", { addon = "A" }), node("dup", { addon = "B" }) })
  T.eq(state(plan, "dup"), "failed")
end)

KeystoneSpec("Resolver: optional edges never block, and yield on loops", function(T, ns)
  local plan = resolve(ns, {
    node("a", { provides = { cap("a.cap", "1") }, optional = { cap("b.cap") } }),
    node("b", { provides = { cap("b.cap", "1") }, requires = { cap("a.cap", "^1") } }),
  })
  T.eq(state(plan, "a"), "active")
  T.eq(state(plan, "b"), "active")
  T.eq(plan.order, { "a", "b" }, "hard requirement decides the order")
end)
