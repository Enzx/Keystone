KeystoneSpec("Manifest: capability lists", function(T, ns)
  local M = ns.Manifest
  T.eq(M.ParseCapList("chat.frame@^1, ui.skin@^1"), { { name = "chat.frame", spec = "^1" }, { name = "ui.skin", spec = "^1" } })
  T.eq(M.ParseCapList("a.b"), { { name = "a.b" } })
  T.eq(M.ParseCapList(">=3 <4"), {}, "a bare range is not a capability")
  T.eq(M.ParseCapList(nil), {})
  T.eq(M.ParseCapList("x@>=1 <2"), { { name = "x", spec = ">=1 <2" } })
end)

KeystoneSpec("Manifest: conflicts", function(T, ns)
  local M = ns.Manifest
  T.eq(M.ParseConflicts("addon:Prat-3.0, plugin:a.b, c.d"), {
    { kind = "addon", target = "Prat-3.0" }, { kind = "plugin", target = "a.b" }, { kind = "plugin", target = "c.d" },
  })
end)

local function getter(fields)
  return function(f) return fields[f] end
end

KeystoneSpec("Manifest: build", function(T, ns)
  local M = ns.Manifest
  T.eq(M.Build("Foo", getter({}), "1.0"), nil, "not a Keystone addon")
  local m = M.Build("Keystone_XP", getter({
    Id = "xp.bar", Version = "0.1.0", Api = "^1.0", Provides = "xp.display@1", Requires = "a@^1",
    Priority = "70", Conflicts = "addon:XPForever",
  }))
  T.eq(m.id, "xp.bar")
  T.eq(m.role, "plugin")
  T.eq(m.priority, 70)
  T.eq(m.provides, { { name = "xp.display", spec = "1" } })
  T.eq(m.conflicts, { { kind = "addon", target = "XPForever" } })
  T.eq(m.category, "General")
  T.eq(#m.errors, 0)
  T.eq(M.Build("Keystone_Plain", getter({ Id = "plain" })).priority, 50, "priority defaults to 50")
end)

KeystoneSpec("Manifest: errors", function(T, ns)
  local M = ns.Manifest
  local m = M.Build("Bad", getter({ Id = "9bad", Api = ">>1", Requires = "x@!!", Role = "weird" }))
  T.eq(#m.errors, 4, "role, id, api and requires errors")
  local adapters = M.Build("Keystone_Adapters", getter({ Role = "adapters" }))
  T.eq(adapters.id, "Keystone_Adapters")
  T.eq(adapters.role, "adapters")
end)
