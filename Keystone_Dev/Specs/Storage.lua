-- Character keys (pure part of Core/Storage.lua).
KeystoneSpec("Storage: character key on WoW: Forever is name-surname", function(T, ns)
  local K = ns.Storage.CharKey
  T.eq(K("Nx", "Priest", true, ""), "Nx-Priest")
  T.eq(K("Nx", "Priest", true, "CAMWOW US1 Realm 5 PvE"), "Nx-Priest", "the server name is ignored")
  T.eq(K("Nx", nil, true, ""), "Nx", "no surname")
end)

KeystoneSpec("Storage: character key elsewhere is name-realm", function(T, ns)
  local K = ns.Storage.CharKey
  T.eq(K("Nx", nil, false, "ArgentDawn"), "Nx-ArgentDawn")
  T.eq(K("Nx", nil, false, ""), "Nx-?", "an empty realm never gives a key ending in '-'")
end)

KeystoneSpec("Storage: 0.1.0 character records move to the new key once", function(T, ns)
  local S = ns.Storage
  T.eq(S.LegacyCharKeys("Nx", ""), { "Nx-" })
  T.eq(S.LegacyCharKeys("Nx", "Argent Dawn"), { "Nx-Argent Dawn", "Nx-" })
  local old = { profile = "Default", skinState = { a = {} } }
  local chars = { ["Nx-"] = old }
  T.eq(S.MigrateCharKey(chars, "Nx-Priest", S.LegacyCharKeys("Nx", "")), "Nx-")
  T.ok(chars["Nx-Priest"] == old and chars["Nx-"] == nil, "moved, not copied")
  T.eq(S.MigrateCharKey(chars, "Nx-Priest", { "Nx-" }), nil, "nothing left to move")
  chars = { ["Nx-"] = { profile = "Old" }, ["Nx-Priest"] = { profile = "New" } }
  T.eq(S.MigrateCharKey(chars, "Nx-Priest", { "Nx-" }), nil, "never overwrites an existing record")
  T.eq(chars["Nx-"].profile, "Old")
end)
