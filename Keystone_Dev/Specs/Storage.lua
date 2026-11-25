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

KeystoneSpec("Storage: choosing the profile in use again cancels a pending switch", function(T, ns)
  local S = setmetatable({
    db = { profiles = { Default = { pins = {} } } },
    char = { profile = "Default" },
    profileName = "Default",
    profile = { pins = {} },
  }, { __index = ns.Storage })
  T.eq(S:SetProfile("Raid", true), true, "a new profile needs a reload")
  T.eq(S.char.profile, "Raid")
  T.ok(S.db.profiles.Raid ~= nil, "created by copying the current one")
  T.eq(S:SetProfile("Default"), false, "the profile in use needs no reload")
  T.eq(S.char.profile, "Default", "the next reload stays on the profile in use")
  S.profileName, S.char.profile = "Ghost", "Raid"
  T.eq(S:SetProfile("Ghost", true), false)
  T.eq(S.char.profile, "Ghost")
  T.eq(S.db.profiles.Ghost, nil, "no profile is created for the one in use")
end)

-- Renamed settings (Storage.MoveKeys, behind ctx:MoveStored).
KeystoneSpec("Storage: renamed settings move once and never overwrite a value", function(T, ns)
  local move = ns.Storage.MoveKeys
  local renamed = { textSize = "fontSize", infoSize = "infoFontSize" }
  local store = { textSize = 14, infoSize = 10, infoFontSize = 12, width = 300 }
  move(store, renamed)
  T.eq(store, { fontSize = 14, infoFontSize = 12, width = 300 }, "moved; a value already set kept; old keys cleared")
  move(store, renamed)
  T.eq(store, { fontSize = 14, infoFontSize = 12, width = 300 }, "running again moves nothing")
  store = { textSize = false }
  move(store, renamed)
  T.eq(store, { fontSize = false }, "false is a value and moves")
end)

KeystoneSpec("Storage: a setting can become others, read from the store as it was", function(T, ns)
  local move = ns.Storage.MoveKeys
  local function both(a, b) return { color = tostring(a) .. "/" .. tostring(b) } end
  local moves = {
    a = function(v, stored) return both(v, stored("b")) end,
    b = function(v, stored) return both(stored("a"), v) end,
    show = function(v) if v == false then return { mode = "off" } end end,
    size = function(v) return { big = v, small = v - 1 } end,
  }
  local store = { a = 1, b = 2, show = true, size = 12, small = 9 }
  move(store, moves)
  T.eq(store, { color = "1/2", big = 12, small = 9 }, "both inputs read before either is cleared; small kept")
  store = { b = 2, show = false }
  move(store, moves)
  T.eq(store, { color = "nil/2", mode = "off" }, "only the keys present move; nil from the function moves nothing")
end)
