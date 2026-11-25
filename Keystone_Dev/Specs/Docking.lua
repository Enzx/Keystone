-- Docking: where a dropped panel attaches (pure part of UI/Layout.lua).
local function rect(l, t, w, h) return { l = l, r = l + w, t = t, b = t - h } end

KeystoneSpec("Docking: below, left edges aligned", function(T, ns)
  local L = ns.Layout
  local c = L.DockCandidate(rect(105, 196, 200, 20), { bar = rect(100, 200, 300, 4) })
  T.eq(c, { point = "TOPLEFT", rel = "bar", relPoint = "BOTTOMLEFT", side = "below", x = 0, y = 0 })
end)

KeystoneSpec("Docking: above keeps a horizontal offset", function(T, ns)
  local L = ns.Layout
  local c = L.DockCandidate(rect(160, 224, 100, 20), { bar = rect(100, 200, 300, 20) })
  T.eq(c, { point = "BOTTOMLEFT", rel = "bar", relPoint = "TOPLEFT", side = "above", x = 60, y = 0 })
end)

KeystoneSpec("Docking: right edges aligned dock by the right corner", function(T, ns)
  local L = ns.Layout
  local c = L.DockCandidate(rect(302, 180, 100, 20), { bar = rect(100, 200, 300, 20) })
  T.eq({ c.point, c.relPoint, c.x }, { "TOPRIGHT", "BOTTOMRIGHT", 0 })
end)

KeystoneSpec("Docking: side by side, nearest edge wins", function(T, ns)
  local L = ns.Layout
  local others = { a = rect(0, 100, 100, 100), b = rect(300, 100, 100, 100) }
  local c = L.DockCandidate(rect(103, 95, 50, 50), others)
  T.eq({ c.rel, c.side, c.point, c.relPoint, c.x, c.y }, { "a", "right", "TOPLEFT", "TOPRIGHT", 0, 0 }, "tops within 12 px snap")
  c = L.DockCandidate(rect(245, 60, 50, 20), others)
  T.eq({ c.rel, c.side, c.y }, { "b", "left", -40 })
end)

KeystoneSpec("Docking: too far, or no overlap, means no dock", function(T, ns)
  local L = ns.Layout
  T.eq(L.DockCandidate(rect(100, 170, 100, 20), { bar = rect(100, 200, 300, 4) }), nil, "26 px away")
  T.eq(L.DockCandidate(rect(500, 196, 100, 20), { bar = rect(100, 200, 300, 4) }), nil, "beside, not below")
end)

KeystoneSpec("Docking: offsets are in the panel's own scale", function(T, ns)
  local c = ns.Layout.DockCandidate(rect(160, 224, 100, 20), { bar = rect(100, 200, 300, 20) }, 2)
  T.eq(c.x, 30)
end)

KeystoneSpec("Docking: anchor chains and cycles", function(T, ns)
  local A = ns.Layout.AnchoredTo
  local layout = { b = { rel = "a" }, c = { rel = "b" }, a = { rel = "UIParent" } }
  T.ok(A(layout, "c", "a"), "c hangs off a through b")
  T.ok(not A(layout, "a", "c"), "a is free")
  T.ok(A(layout, "a", "a"), "itself")
  T.ok(A({ x = { rel = "y" }, y = { rel = "x" } }, "x", "z"), "a loop counts as anchored")
end)

KeystoneSpec("Full-width panels go to the nearer screen edge", function(T, ns)
  local L = ns.Layout
  T.eq(L.SpanEdge(700, 1000), "TOP")
  T.eq(L.SpanEdge(500, 1000), "TOP", "the middle counts as the top")
  T.eq(L.SpanEdge(120, 1000), "BOTTOM")
end)

KeystoneSpec("Docking: default docks count, so a panel never docks to one hanging from it", function(T, ns)
  local L = ns.Layout
  local defaults = { ["unit.target.cast"] = { rel = "unit.target" }, ["unit.pet"] = { rel = "unit.player" } }
  local layout = L.WithDefaults({ ["unit.pet"] = { rel = "UIParent" } }, defaults)
  T.eq(layout["unit.target.cast"].rel, "unit.target", "unplaced panels keep their default dock")
  T.eq(layout["unit.pet"].rel, "UIParent", "a saved position wins over the default")
  T.ok(L.Loops(layout, "unit.target", "unit.target.cast"), "the target can't dock to its own cast bar")
  T.ok(not L.Loops(layout, "unit.player", "unit.pet"), "the pet was moved away: docking to it is fine")
  T.ok(not L.Loops(layout, "unit.target", "UIParent"))
end)
