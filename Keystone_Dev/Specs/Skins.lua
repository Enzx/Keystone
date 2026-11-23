-- Settings skins: apply/revert bookkeeping (pure part of UI/Skins.lua).
KeystoneSpec("Skins: first apply records the original", function(T, ns)
  local action, rec, value = ns.Skins.Plan(nil, "Friz", "Keystone Sans")
  T.eq(action, "set")
  T.eq(value, "Keystone Sans")
  T.eq(rec, { original = "Friz", applied = "Keystone Sans" })
end)

KeystoneSpec("Skins: already matching values are recorded but not written", function(T, ns)
  local action, rec = ns.Skins.Plan(nil, false, false)
  T.eq(action, "none")
  T.eq(rec, { original = false, applied = false })
end)

KeystoneSpec("Skins: theme change re-applies, keeping the first original", function(T, ns)
  local color1, color2 = { r = 0.1, g = 0.1, b = 0.1 }, { r = 0.2, g = 0.2, b = 0.2 }
  local _, rec = ns.Skins.Plan(nil, { r = 0, g = 0, b = 0 }, color1)
  local action, rec2, value = ns.Skins.Plan(rec, { r = 0.1, g = 0.1, b = 0.1 }, color2)
  T.eq(action, "set")
  T.eq(value, color2)
  T.eq(rec2.original, { r = 0, g = 0, b = 0 })
  T.ok(rec2.applied ~= color2, "stores a copy")
end)

KeystoneSpec("Skins: an original of false survives re-applying", function(T, ns)
  local S = ns.Skins
  local _, rec = S.Plan(nil, false, true)
  local action, rec2 = S.Plan(rec, true, true) -- theme refresh: already applied
  T.eq(action, "none")
  T.eq(rec2, { original = false, applied = true })
  T.eq({ S.RevertPlan(rec2, true) }, { "restore", false })
end)

KeystoneSpec("Skins: a value changed in the target becomes the user's", function(T, ns)
  local S = ns.Skins
  local _, rec = S.Plan(nil, "Friz", "Keystone Sans")
  local action, rec2 = S.Plan(rec, "Arial", "Keystone Sans")
  T.eq(action, "none")
  T.eq(rec2, { original = "Friz", user = true })
  T.eq((S.Plan(rec2, "Arial", "Keystone Sans")), "none", "stays theirs")
  T.eq((S.RevertPlan(rec2, "Arial")), "none", "not reverted either")
end)

KeystoneSpec("Skins: nothing to apply puts the original back", function(T, ns)
  local S = ns.Skins
  local _, rec = S.Plan(nil, "Friz", "Keystone Sans")
  local action, rec2, value = S.Plan(rec, "Keystone Sans", nil)
  T.eq(action, "restore")
  T.eq(rec2, nil)
  T.eq(value, "Friz")
  T.eq((S.Plan(nil, "Friz", nil)), "none", "unmanaged and nothing to apply")
end)

KeystoneSpec("Skins: revert restores only untouched values", function(T, ns)
  local S = ns.Skins
  local _, rec = S.Plan(nil, { r = 0, a = 1 }, { r = 0.1, a = 0.8 })
  local action, value = S.RevertPlan(rec, { r = 0.1, a = 0.8 })
  T.eq(action, "restore")
  T.eq(value, { r = 0, a = 1 })
  T.eq((S.RevertPlan(rec, { r = 0.5, a = 0.8 })), "none", "changed since: leave it")
  T.eq((S.RevertPlan(nil, "x")), "none")
end)
