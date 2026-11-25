-- Character keys and profile switching (Core/Storage.lua).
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
