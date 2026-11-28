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

KeystoneSpec("Edge panels: the nearest of the four edges", function(T, ns)
  local L = ns.Layout
  T.eq(L.NearestEdge(960, 1000, 1920, 1080), "TOP")
  T.eq(L.NearestEdge(960, 60, 1920, 1080), "BOTTOM")
  T.eq(L.NearestEdge(40, 540, 1920, 1080), "LEFT")
  T.eq(L.NearestEdge(1880, 300, 1920, 1080), "RIGHT")
  T.eq(L.NearestEdge(540, 540, 1080, 1080), "TOP", "a tie goes to the top or bottom")
  T.eq(L.NearestEdge(20, 20, 1920, 1080), "BOTTOM", "in a corner, the nearer edge: equal, so the bottom")
  T.eq(L.NearestEdge(10, 30, 1920, 1080), "LEFT")
end)

KeystoneSpec("Attaching: dropped inside a holder, the front one wins", function(T, ns)
  local L = ns.Layout
  local holders = { { id = "panes.2", rect = rect(200, 600, 300, 300) }, { id = "panes.1", rect = rect(100, 700, 800, 600) } }
  T.eq(L.AttachCandidate(rect(220, 580, 100, 20), holders),
    { point = "TOPLEFT", rel = "panes.2", relPoint = "TOPLEFT", x = 20, y = -20 }, "the first holder listed is in front")
  T.eq(L.AttachCandidate(rect(600, 680, 100, 20), holders).rel, "panes.1", "only the big one holds it")
  T.eq(L.AttachCandidate(rect(1000, 680, 100, 20), holders), nil, "outside every holder")
  T.eq(L.AttachCandidate(rect(40, 680, 100, 20), holders), nil, "its centre decides: overlapping the edge isn't enough")
  T.eq(L.AttachCandidate(rect(220, 580, 100, 20), holders, 2).x, 10, "offsets in the panel's own scale")
end)

KeystoneSpec("Attaching: an attachment is TOPLEFT to TOPLEFT on a holder", function(T, ns)
  local L = ns.Layout
  local holds = function(id) return id == "panes.1" end
  T.ok(L.IsAttachment({ point = "TOPLEFT", rel = "panes.1", relPoint = "TOPLEFT", x = 5, y = -5 }, holds))
  T.ok(not L.IsAttachment({ point = "TOPLEFT", rel = "panes.1", relPoint = "BOTTOMLEFT" }, holds), "docked below it")
  T.ok(not L.IsAttachment({ point = "TOPLEFT", rel = "xp.bar", relPoint = "TOPLEFT" }, holds), "not a holder")
  T.ok(not L.IsAttachment({ point = "TOPLEFT", rel = "UIParent", relPoint = "TOPLEFT" }, holds))
  T.ok(not L.IsAttachment(nil, holds))
  T.eq(L.ChildrenOf({ a = { rel = "panes.1" }, b = { rel = "UIParent" }, c = { rel = "panes.1" }, ["panes.1"] = { rel = "x" } }, "panes.1"),
    { "a", "c" }, "the panels hanging directly from one, sorted")
end)

KeystoneSpec("Secure panels lock what they hang from", function(T, ns)
  local S = ns.Layout.SecureHolders
  local layout = {
    ["unit.player"] = { rel = "panes.2" }, ["panes.2"] = { rel = "panes.1" }, ["panes.1"] = { rel = "UIParent" },
    ["xp.bar"] = { rel = "panes.1" }, ["panes.3"] = { rel = "UIParent" },
  }
  T.eq(S(layout, { ["unit.player"] = true }), { ["panes.1"] = true, ["panes.2"] = true }, "the chain up to the screen")
  T.eq(S(layout, {}), {}, "nothing secure, nothing locked")
  T.eq(S({ a = { rel = "b" }, b = { rel = "a" } }, { a = true }), { b = true }, "a loop ends")
  T.eq(S({ a = { rel = "gone" } }, { a = true }), { gone = true }, "a holder not made yet still counts")
end)

KeystoneSpec("Drawing a rectangle: snapped, kept on the screen, a click is nothing", function(T, ns)
  local D = ns.Layout.DrawnRect
  T.eq(D(100, 500, 400, 200, 1920, 1080, 1), { l = 100, r = 400, t = 500, b = 200 }, "any two corners")
  T.eq(D(103, 205, 397, 498, 1920, 1080, 8), { l = 104, r = 400, t = 496, b = 208 }, "edges on the grid")
  T.eq(D(-50, -20, 300, 2000, 1920, 1080, 1), { l = 0, r = 300, t = 1080, b = 0 }, "kept on the screen")
  T.eq(D(100, 100, 110, 300, 1920, 1080, 1), nil, "narrower than 16")
  T.eq(D(100, 100, 100, 100, 1920, 1080, 8), nil, "a click")
  T.eq(D(100, 100, 130, 130, 1920, 1080, 1, 40), nil, "a minimum of the caller's")
end)
