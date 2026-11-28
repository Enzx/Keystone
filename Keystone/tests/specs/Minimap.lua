-- Minimap: the pure parts (Keystone_Minimap/Model.lua). Offline-only: the plugin loads on demand in-game.
local function near(a, b) return math.abs(a - b) < 1e-6 end

KeystoneSpec("Minimap: the shape follows the look, and what GetMinimapShape answers", function(T, ns)
  local M = ns.MinimapModel
  T.eq(M.Shape(nil, "square"), "square")
  T.eq(M.Shape(nil, "round"), "round")
  T.eq(M.Shape(nil, nil), "round", "round by default")
  T.eq(M.Shape("blizzard", "square"), "round", "the game's frame art is a ring")
  T.eq(M.Shape("bronze", "square"), "square")
  T.eq(M.Shape("minimal", "square"), "square")
  T.eq(M.ShapeName("square"), "SQUARE")
  T.eq(M.ShapeName("round"), "ROUND")
end)

KeystoneSpec("Minimap: the grip's size becomes the map's, square and within bounds", function(T, ns)
  local M = ns.MinimapModel
  T.eq(M.SizeFromGrip(200, 260, 1), 200, "the smaller side wins")
  T.eq(M.SizeFromGrip(300, 300, 1.5), 200, "the panel is the map times its scale")
  T.eq(M.SizeFromGrip(20, 20, 1), M.SIZE_MIN)
  T.eq(M.SizeFromGrip(2000, 2000, 1), M.SIZE_MAX)
  T.eq(M.SizeFromGrip(180, 180, 0), 180, "a scale of 0 counts as 1")
end)

KeystoneSpec("Minimap: wheel zoom stays within the client's levels", function(T, ns)
  local M = ns.MinimapModel
  T.eq(M.NextZoom(0, 1, 6), 1)
  T.eq(M.NextZoom(5, 1, 6), 5, "no further in than the last level")
  T.eq(M.NextZoom(0, -1, 6), 0, "no further out than 0")
  T.eq(M.NextZoom(3, -3, 6), 2, "one step per wheel turn, whatever the delta")
  T.eq(M.NextZoom(2, 0, 6), 2)
  T.eq(M.NextZoom(0, 1, 0), 0, "a client without levels stays at 0")
end)

KeystoneSpec("Minimap: view radius from the client's zoom steps", function(T, ns)
  local M = ns.MinimapModel
  T.eq(M.ViewRadius(0, false), (466 + 2 / 3) / 2)
  T.eq(M.ViewRadius(5, true), 25)
  T.eq(M.ViewRadius(2, true), 90)
  T.eq(M.ViewRadius(9, false), nil, "a zoom the table doesn't know")
end)

KeystoneSpec("Minimap: coordinates as the game writes them", function(T, ns)
  local M = ns.MinimapModel
  -- The host's format (K.Format.Coords), for each of the minimap's decimals choices.
  local F = ns.Format
  T.eq(M.Coords, nil, "the minimap has no format of its own")
  T.eq(#M.DECIMALS, 3)
  T.eq(F.Coords(0.4521, 0.6789, 1), "45.2, 67.9")
  T.eq(F.Coords(0.4521, 0.6789, 0), "45, 68")
  T.eq(F.Coords(0.4521, 0.6789, 2), "45.21, 67.89")
  T.eq(F.Coords(nil, 0.5, 1), nil)
end)

KeystoneSpec("Minimap: the cursor's place on the zone map, north up and turning", function(T, ns)
  local M = ns.MinimapModel
  -- A 1000 x 500 yard zone, the player in the middle, 100 yards to the map's edge, the map 80 px across (half 40).
  local x, y = M.CursorPosition(0, 0, 40, 100, nil, 0.5, 0.5, 1000, 500)
  T.ok(near(x, 0.5) and near(y, 0.5), "the centre is the player")
  x, y = M.CursorPosition(40, 0, 40, 100, nil, 0.5, 0.5, 1000, 500)
  T.ok(near(x, 0.6) and near(y, 0.5), "the right edge is 100 yards east")
  x, y = M.CursorPosition(0, 20, 40, 100, nil, 0.5, 0.5, 1000, 500)
  T.ok(near(x, 0.5) and near(y, 0.4), "up is north: a smaller y on the zone map")
  -- Facing west (pi/2): the map's top is west, its right is north.
  x, y = M.CursorPosition(0, 40, 40, 100, math.pi / 2, 0.5, 0.5, 1000, 500)
  T.ok(near(x, 0.4) and near(y, 0.5), "the top of a turned map is where the player faces")
  x, y = M.CursorPosition(40, 0, 40, 100, math.pi / 2, 0.5, 0.5, 1000, 500)
  T.ok(near(x, 0.5) and near(y, 0.3), "its right is north")
  T.eq(M.CursorPosition(40, 0, 40, 100, nil, 0.95, 0.5, 1000, 500), nil, "off the zone map")
  T.eq(M.CursorPosition(1, 1, 40, nil, nil, 0.5, 0.5, 1000, 500), nil, "no radius, no place")
  T.eq(M.CursorPosition(1, 1, 40, 100, nil, 0.5, 0.5, 0, 500), nil, "no zone size, no place")
end)

KeystoneSpec("Minimap: inside the shape, the edge point and north", function(T, ns)
  local M = ns.MinimapModel
  T.eq(M.Inside(30, 30, 40, "round"), false, "a round map's corner is off it")
  T.eq(M.Inside(30, 30, 40, "square"), true)
  T.eq(M.Inside(0, 41, 40, "square"), false)
  local x, y = M.EdgePoint(1, 1, 50, "round", 0)
  T.ok(near(x, 50 / math.sqrt(2)) and near(y, 50 / math.sqrt(2)), "on the circle")
  x, y = M.EdgePoint(1, 1, 50, "square", 0)
  T.ok(near(x, 50) and near(y, 50), "a square's corner")
  x, y = M.EdgePoint(2, 1, 50, "square", 10)
  T.ok(near(x, 40) and near(y, 20), "on the side, inset")
  x, y = M.EdgePoint(0, 0, 50, "round", 0)
  T.ok(x == 0 and y == 50, "no direction: the top")
  local nx, ny = M.NorthDirection(0)
  T.ok(near(nx, 0) and near(ny, 1), "facing north: north is up")
  nx, ny = M.NorthDirection(math.pi / 2)
  T.ok(near(nx, 1) and near(ny, 0), "facing west: north is to the right")
end)

KeystoneSpec("Minimap: things sharing a place line up along the edge", function(T, ns)
  local M = ns.MinimapModel
  local two = { { w = 20, h = 10 }, { w = 30, h = 10 } }
  local out = M.Stack("tl", two, 2, 3)
  T.eq(out[1].point, "TOPLEFT")
  T.eq(out[1].x, 3)
  T.eq(out[1].y, -3)
  T.eq(out[2].x, 25, "the next one after the first and the gap")
  out = M.Stack("br", two, 2, 3)
  T.eq(out[1].x, -3)
  T.eq(out[1].y, 3)
  T.eq(out[2].x, -25, "corners on the right run leftwards")
  out = M.Stack("t", two, 2, 3)
  T.eq(out[1].x, -16, "centred side by side: total 52, the first's middle at -26 + 10")
  T.eq(out[2].x, 11)
  T.eq(out[1].y, -3)
  out = M.Stack("l", { { w = 10, h = 10 }, { w = 10, h = 20 } }, 2, 3)
  T.eq(out[1].x, 3)
  T.eq(out[1].y, 11, "centred one above the other: total 32, the first's middle at 16 - 5")
  T.eq(out[2].y, -6)
  out = M.Stack("r", { { w = 10, h = 10 } }, 2, 3)
  T.eq(out[1].point, "RIGHT")
  T.eq(out[1].x, -3)
  T.eq(out[1].y, 0)
end)

KeystoneSpec("Minimap: every shown thing gets a place, grouped by place in order", function(T, ns)
  local M = ns.MinimapModel
  local places = M.Places({
    { key = "zone", spot = "t", w = 40, h = 12 },
    { key = "mail", spot = "tr", w = 20, h = 20 },
    { key = "clock", spot = "tr", w = 30, h = 12 },
    { key = "odd", spot = "middle", w = 10, h = 10 },
  }, 2, 3)
  T.eq(places.zone.point, "TOP")
  T.eq(places.zone.x, 0, "alone at the top: centred")
  T.eq(places.mail.x, -3, "first at the corner")
  T.eq(places.clock.x, -25, "second after it")
  T.eq(places.odd.point, "BOTTOM", "an unknown place falls back to the bottom")
end)

KeystoneSpec("Minimap: text widths grow at once and shrink by a clear step", function(T, ns)
  local M = ns.MinimapModel
  T.eq(M.StepWidth(nil, 41, 4), 44)
  T.eq(M.StepWidth(44, 46, 4), 48, "grows at once")
  T.eq(M.StepWidth(48, 41, 4), 48, "a small shrink is ignored")
  T.eq(M.StepWidth(48, 30, 4), 32, "a big one is taken")
end)

KeystoneSpec("Minimap: the game's buttons show always, on mouseover or never", function(T, ns)
  local M = ns.MinimapModel
  T.eq(M.PieceAlpha("always", false), 1)
  T.eq(M.PieceAlpha("mouseover", false), 0)
  T.eq(M.PieceAlpha("mouseover", true), 1)
  T.eq(M.PieceAlpha("off", true), 0)
  local ids, modes = {}, {}
  for _, p in ipairs(M.PIECES) do ids[p.id] = true end
  for _, m in ipairs(M.PIECE_MODES) do modes[m.value] = m.text end
  T.ok(ids.tracking and ids.mail and ids.calendar and ids.compartment and ids.diel)
  T.eq(modes.off, "Never", "a timing choice says Never")
  local spots = {}
  for _, s in ipairs(ns.Util.Spots()) do spots[s.value] = true end
  for _, p in ipairs(M.PIECES) do T.ok(spots[p.spot], p.id .. " starts on an outer place of the grid (K.Spots())") end
end)

KeystoneSpec("Minimap: which minimap buttons belong to other addons", function(T, ns)
  local M = ns.MinimapModel
  T.eq(M.ButtonKind("LibDBIcon10_Questie", nil, nil), "ldb", "LibDBIcon's by name, whatever the size")
  T.eq(M.ButtonKind("OpenMapMinimapButton", 31, 31), "loose")
  T.eq(M.ButtonKind("XPerl_MinimapButton_Frame", 32, 32), "loose")
  T.eq(M.ButtonKind("SomeAddonMiniMapIcon", 24, 25), "loose", "case and icon count too")
  T.eq(M.ButtonKind("QuestieFrame12", 24, 24), nil, "map pins aren't buttons")
  T.eq(M.ButtonKind("OpenMapMinimapButton", 80, 80), nil, "too big")
  T.eq(M.ButtonKind("OpenMapMinimapButton", 30, 20), nil, "not square")
  T.eq(M.ButtonKind("OpenMapMinimapButton", nil, 30), nil, "an unreadable size")
  T.eq(M.ButtonKind("GameTimeFrame", 30, 30), nil, "the game's own")
  T.eq(M.ButtonKind("MiniMapBattlefieldFrame", 32, 32), nil, "the game's own, though its name says minimap")
  T.eq(M.ButtonKind("OpenMapMinimapButton", 31, 31, { OpenMapMinimapButton = true }), nil, "left out by the player")
  T.eq(M.ButtonKind(nil, 31, 31), nil, "a frame without a name")
end)

KeystoneSpec("Minimap: names left out are frame names", function(T, ns)
  local M = ns.MinimapModel
  local set, list = M.ParseNames("A, b c,,A")
  T.ok(set.A and set.b and set.c)
  T.eq(#list, 3, "each once")
  T.eq(M.ValidNames("LibDBIcon10_Questie, XPerl_MinimapButton_Frame"), true)
  T.eq(M.ValidNames(""), true)
  T.eq(M.ValidNames("Bad(name)"), false)
  T.eq(select(2, M.ValidNames("ok, Bad(name)")), "'Bad(name)' isn't a frame name", "the message names it")
end)

KeystoneSpec("Minimap: the button grid", function(T, ns)
  local M = ns.MinimapModel
  local cells, w, h = M.Grid(5, 3, 20, 4, 2)
  T.eq(#cells, 5)
  T.eq(cells[1].x, 12)
  T.eq(cells[1].y, 12)
  T.eq(cells[3].x, 60, "third in the first row")
  T.eq(cells[4].x, 12, "the fourth starts the second row")
  T.eq(cells[4].y, 36)
  T.eq(w, 2 * 2 + 3 * 20 + 2 * 4)
  T.eq(h, 2 * 2 + 2 * 20 + 4)
  cells, w, h = M.Grid(0, 3, 20, 4, 2)
  T.eq(#cells, 0)
  T.eq(w, 0)
  T.eq(h, 0)
  cells, w = M.Grid(2, 6, 20, 4, 2)
  T.eq(w, 2 * 2 + 2 * 20 + 4, "a short row is only as wide as its buttons")
end)

KeystoneSpec("Minimap: the drawer opens away from the screen edge", function(T, ns)
  local M = ns.MinimapModel
  T.eq(M.DrawerSide(1800, 1000, 1920, 1080), "LEFT", "a map at the right opens leftwards")
  T.eq(M.DrawerSide(100, 1000, 1920, 1080), "RIGHT")
  T.eq(M.DrawerSide(960, 1000, 1920, 1080), "BOTTOM", "in the middle at the top: below")
  T.eq(M.DrawerSide(960, 100, 1920, 1080), "TOP")
  T.eq(M.DrawerSide(nil, nil, 1920, 1080), "LEFT", "an unplaced map")
end)

KeystoneSpec("Minimap: the instance line", function(T, ns)
  local M = ns.MinimapModel
  T.eq(M.InstanceText("none", "", 0), nil, "outside instances")
  T.eq(M.InstanceText("party", "Normal", 5), "Dungeon")
  T.eq(M.InstanceText("raid", "Normal", 40), "Raid 40")
  T.eq(M.InstanceText("party", "Heroic", 5), "Dungeon (Heroic)")
  T.eq(M.InstanceText("pvp", nil, nil), "Battleground")
  T.eq(M.InstanceText("arena", "", 0), "Arena")
  T.eq(M.InstanceText(nil), nil)
end)

KeystoneSpec("Minimap: the Custom look's bands, outward from the map's edge", function(T, ns)
  local M = ns.MinimapModel
  T.eq(M.Shape("custom", "square"), "square", "Custom draws either shape")
  T.eq(M.Shape("custom", "round"), "round")
  local b = M.BorderBands({ inner = 1, thickness = 4, outer = 2, edge = 11, shadow = 8 }, "round")
  T.eq(b.inner, 1)
  T.eq(b.fill, 5, "the fill after the inner line")
  T.eq(b.outer, 7)
  T.eq(b.edge, 7, "a round map has no frame edge")
  T.eq(b.width, 7)
  T.eq(b.shadow, 15)
  b = M.BorderBands({ inner = 1, thickness = 4, outer = 2, edge = 11, shadow = 8 }, "square")
  T.eq(b.edge, 18, "a square map's frame edge around the outer line")
  T.eq(b.width, 18)
  T.eq(b.shadow, 26)
  b = M.BorderBands({ inner = 0, thickness = 6, outer = -3 }, "square")
  T.eq(b.inner, 0, "a line of 0 is off")
  T.eq(b.outer, 6, "a width below 0 counts as 0")
  T.eq(b.width, 6)
  T.eq(M.BorderBands(nil, "round").width, 0)
end)

KeystoneSpec("Minimap: the shadow fades out in bands", function(T, ns)
  local M = ns.MinimapModel
  local bands = M.ShadowBands(10, 12, 0.6, 6)
  T.eq(#bands, 6)
  T.eq(bands[1].inner, 10, "from the border's outer edge")
  T.eq(bands[1].outer, 12)
  T.eq(bands[6].outer, 22)
  T.ok(near(bands[1].alpha, 0.6), "full opacity at its inner side")
  T.ok(near(bands[6].alpha, 0.1), "fading to a sixth at its outer side")
  T.eq(#M.ShadowBands(0, 3, 0.5, 6), 3, "at most one band per px")
  T.eq(#M.ShadowBands(0, 0, 0.5, 6), 0, "a shadow of 0 is off")
  T.eq(#M.ShadowBands(0, 8, 0, 6), 0, "and one of no opacity")
  T.ok(near(M.ShadowBands(0, 6, 3, 6)[1].alpha, 1), "opacity at most 1")
end)

KeystoneSpec("Minimap: discs stacked from the outermost in show each band at its opacity", function(T, ns)
  local M = ns.MinimapModel
  local want = { 0.5, 0.4, 0.25, 0.1 }
  local discs = M.StackAlphas(want)
  T.eq(#discs, 4)
  T.ok(near(discs[4], 0.1), "the outermost disc shows alone")
  for j = 1, #want do
    -- band j shows discs j..n over each other
    local through = 1
    for k = j, #want do through = through * (1 - discs[k]) end
    T.ok(near(1 - through, want[j]), "band " .. j)
  end
  T.eq(#M.StackAlphas({}), 0)
end)

KeystoneSpec("Minimap: a square's outline is four strips that don't overlap", function(T, ns)
  local M = ns.MinimapModel
  local s = M.Outline(100, 5, 2)
  T.eq(s[1], { x = -5, y = -5, w = 110, h = 2 }, "the top, full width, its outer edge 5 px out")
  T.eq(s[2], { x = -5, y = 103, w = 110, h = 2 }, "the bottom")
  T.eq(s[3], { x = -5, y = -3, w = 2, h = 106 }, "the left, between them")
  T.eq(s[4], { x = 103, y = -3, w = 2, h = 106 }, "the right")
  local area = 0
  for _, r in ipairs(s) do area = area + r.w * r.h end
  T.eq(area, 110 * 110 - 106 * 106, "the strips cover the ring once")
  s = M.Outline(100, 1, 1)
  T.eq(s[1].y, -1, "a line just outside the map")
  T.eq(s[3].h, 100)
end)

KeystoneSpec("Minimap: on a round map the corners sit past the Custom look's border", function(T, ns)
  local M = ns.MinimapModel
  local e = M.EdgeInsets("round", 3, 10)
  T.eq(e.side, 3, "the edges' middles stay on the map")
  T.eq(e.corner, -7, "the corners sit 10 px further out")
  e = M.EdgeInsets("square", 3, 10)
  T.eq(e.corner, 3, "a square map's border is all outside it")
  T.eq(M.EdgeInsets("round", 3, nil).corner, 3, "no border, as before")
  local two = { { w = 20, h = 10 }, { w = 30, h = 10 } }
  local out = M.Stack("tl", two, 2, M.EdgeInsets("round", 3, 10))
  T.eq(out[1].x, -7)
  T.eq(out[1].y, 7)
  T.eq(out[2].x, 15, "the next one along the edge from the moved corner")
  out = M.Stack("t", two, 2, M.EdgeInsets("round", 3, 10))
  T.eq(out[1].y, -3, "the top middle stays in")
  local places = M.Places({ { key = "a", spot = "br", w = 10, h = 10 }, { key = "b", spot = "r", w = 10, h = 10 } }, 2,
    M.EdgeInsets("round", 3, 10))
  T.eq(places.a.x, 7)
  T.eq(places.a.y, -7)
  T.eq(places.b.x, -3)
end)
